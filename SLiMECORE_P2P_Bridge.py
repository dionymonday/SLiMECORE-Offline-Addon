#!/usr/bin/env python3
"""
SLiMECORE_P2P_Bridge.py
External black-box P2P sidecar bridge for SLiMECORE (zero binary recompilation).

Features:
- Unique 10-hex peerId per session/instance (collision-safe even with identical Display Names)
- Canonical trimmed + UPPERCASE Room Code normalization (e.g. SLIMECITY)
- 3-Tier Transport:
    Tier 1: Direct Unicast UDP (:7779 Host star/direct peer relay)
    Tier 2: LAN Multicast/Broadcast (239.255.77.78:7778)
    Tier 3: Deterministic MQTT 3.1.1 Room Relay (:1883 NAT traversal fallback)
- Zero-disk Win32 Named Pipes (\\.\pipe\slimecore_tx_<peerId> & slimecore_rx_<peerId>)
  with automatic file fallback (local_state.txt / remote_state.txt)
- Writes TEAM=-1 at launch (no early team/rule lock) and dynamically picks up
  live in-game Hero + Team changes from OnlineSync/local_meta.txt
"""

import argparse
import ctypes
from ctypes import wintypes
import hashlib
import os
import re
import socket
import struct
import sys
import threading
import time
import uuid


LAN_PORT = 7778
DIRECT_UDP_PORT = 7779
MCAST_GRP = "239.255.77.78"
SIO_UDP_CONNRESET = 0x9800000C


def sanitize_token(raw: str, max_len: int = 24, fallback: str = "Player") -> str:
    if not raw:
        return fallback
    cleaned = re.sub(r"[^A-Za-z0-9 _.\-]", "", str(raw)).strip()
    cleaned = re.sub(r"\s+", " ", cleaned)[:max_len].strip()
    return cleaned if cleaned else fallback


def normalize_room_code(raw: str) -> str:
    if not raw:
        return "SLIMECITY"
    cleaned = re.sub(r"[^A-Za-z0-9_\-]", "", str(raw).strip()).upper()[:32]
    return cleaned if cleaned else "SLIMECITY"


def sanitize_map_path(raw: str) -> str:
    if not raw:
        return ""
    cleaned = re.sub(r"[^A-Za-z0-9_/\-.\s]", "", str(raw).strip())
    return cleaned[:160].strip()


def compute_room_hash(norm_room: str) -> str:
    digest = hashlib.sha256(("SLIMECORE_ROOM_V1:" + norm_room).encode("utf-8")).digest()
    return "".join(f"{b:02x}" for b in digest[:8])


def normalize_state_csv(payload: str) -> str:
    if not payload or not payload.strip():
        return "0,0,0,0,0,0,0,0,0"
    parts = re.split(r"[|,]", payload.strip())
    if len(parts) >= 9:
        return ",".join(p.strip() or "0" for p in parts[:9])
    return "0,0,0,0,0,0,0,0,0"


def parse_host_target(raw_target: str):
    """
    Returns (direct_endpoint_or_None, host_identity_filter_or_None).
    - 'AUTO' or '' -> (None, None)
    - '192.168.1.50' or 'host.example.com:7779' -> ((resolved_ip, port), None)
    - 'HostNameOrPeerTag' (not a resolvable IP/host:port) -> (None, filter_str)
    """
    if not raw_target:
        return None, None
    t = raw_target.strip()
    if not t or t.upper() == "AUTO":
        return None, None

    host_part = t
    port_part = DIRECT_UDP_PORT
    has_port = False
    if ":" in t and not t.startswith("["):
        h, p = t.rsplit(":", 1)
        if p.strip().isdigit():
            host_part = h.strip()
            port_part = int(p.strip())
            has_port = True

    looks_like_addr = has_port or ("." in host_part) or (host_part.lower() == "localhost")
    if looks_like_addr:
        try:
            infos = socket.getaddrinfo(host_part, port_part, socket.AF_INET, socket.SOCK_DGRAM)
            if infos:
                ip = infos[0][4][0]
                return (ip, port_part), None
        except Exception as exc:
            print(f"[P2PBridge] Notice: Could not resolve Host Target '{t}' as IP/DNS ({exc}); falling back to LAN/MQTT discovery.", flush=True)
            return None, None

    return None, t.lstrip("#").strip()


def disable_udp_connreset(sock: socket.socket):
    if os.name == "nt":
        try:
            sock.ioctl(SIO_UDP_CONNRESET, False)
        except Exception:
            pass


# =========================================================================
# Minimal Zero-Dependency MQTT 3.1.1 Pub/Sub Client (TCP/1883 NAT Fallback)
# =========================================================================
class SimpleMqttClient:
    def __init__(self, brokers, port: int, client_id: str, topic: str, on_message):
        self.brokers = list(brokers)
        self.port = port
        self.client_id = client_id
        self.topic = topic
        self.on_message = on_message
        self._stop = False
        self._lock = threading.Lock()
        self._sock = None
        self._connected = False
        self._last_ping = 0.0
        self.active_broker = ""

    @staticmethod
    def _enc_utf8(s: str) -> bytes:
        b = s.encode("utf-8")
        return struct.pack("!H", len(b)) + b

    @staticmethod
    def _enc_rem_len(length: int) -> bytes:
        out = bytearray()
        while True:
            digit = length % 128
            length //= 128
            if length > 0:
                digit |= 0x80
            out.append(digit)
            if length <= 0:
                break
        return bytes(out)

    @staticmethod
    def _recv_exact(sock: socket.socket, count: int):
        buf = bytearray()
        while len(buf) < count:
            chunk = sock.recv(count - len(buf))
            if not chunk:
                return None
            buf.extend(chunk)
        return bytes(buf)

    def start(self):
        t = threading.Thread(target=self._run_loop, daemon=True)
        t.start()

    def stop(self):
        self._stop = True
        self._close_sock()

    def _close_sock(self):
        with self._lock:
            self._connected = False
            s = self._sock
            self._sock = None
        if s is not None:
            try:
                s.close()
            except Exception:
                pass

    def publish(self, message: str):
        if not self._connected:
            return
        try:
            topic_b = self._enc_utf8(self.topic)
            pay_b = message.encode("utf-8")
            rem = self._enc_rem_len(len(topic_b) + len(pay_b))
            pkt = b"\x30" + rem + topic_b + pay_b
            ping_pkt = None
            now = time.time()
            if (now - self._last_ping) >= 15.0:
                self._last_ping = now
                ping_pkt = b"\xC0\x00"
            with self._lock:
                if self._sock and self._connected:
                    self._sock.sendall(pkt)
                    if ping_pkt:
                        self._sock.sendall(ping_pkt)
        except Exception:
            self._close_sock()

    def _run_loop(self):
        idx = 0
        while not self._stop:
            host = self.brokers[idx % len(self.brokers)]
            idx += 1
            sock = None
            try:
                sock = socket.create_connection((host, self.port), timeout=4.0)
                sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                sock.settimeout(35.0)

                var_pay = (
                    self._enc_utf8("MQTT")
                    + b"\x04\x02\x00\x28"
                    + self._enc_utf8(self.client_id)
                )
                sock.sendall(b"\x10" + self._enc_rem_len(len(var_pay)) + var_pay)
                ack = self._recv_exact(sock, 4)
                if not ack or ack[0] != 0x20 or ack[3] != 0x00:
                    sock.close()
                    time.sleep(1.0)
                    continue

                sub_body = b"\x00\x01" + self._enc_utf8(self.topic) + b"\x00"
                sock.sendall(b"\x82" + self._enc_rem_len(len(sub_body)) + sub_body)

                with self._lock:
                    self._sock = sock
                    self._connected = True
                    self._last_ping = time.time()
                self.active_broker = host
                connected_at = time.time()
                is_fallback = (host.lower() != self.brokers[0].lower())
                role_tag = "fallback - will retry primary" if is_fallback else "primary"
                print(f"[P2PBridge] Connected to NAT Room Relay: {host}:{self.port} ({role_tag})", flush=True)

                while not self._stop and self._connected:
                    if is_fallback and (time.time() - connected_at) > 45.0:
                        idx = 0
                        break
                    hdr_b = self._recv_exact(sock, 1)
                    if not hdr_b:
                        break
                    hdr = hdr_b[0]
                    mult = 1
                    rem_len = 0
                    ok_len = True
                    for _ in range(4):
                        eb = self._recv_exact(sock, 1)
                        if not eb:
                            ok_len = False
                            break
                        enc = eb[0]
                        rem_len += (enc & 127) * mult
                        mult *= 128
                        if (enc & 128) == 0:
                            break
                    if not ok_len:
                        break
                    body = self._recv_exact(sock, rem_len) if rem_len > 0 else b""
                    if body is None:
                        break
                    pkt_type = hdr & 0xF0
                    if pkt_type == 0x30 and len(body) >= 2:
                        t_len = struct.unpack("!H", body[:2])[0]
                        pos = 2 + t_len
                        qos = (hdr >> 1) & 0x03
                        if qos > 0:
                            pos += 2
                        if pos <= len(body):
                            msg_str = body[pos:].decode("utf-8", errors="ignore")
                            try:
                                self.on_message(msg_str)
                            except Exception:
                                pass
            except Exception:
                pass
            finally:
                self._close_sock()
                if sock is not None:
                    try:
                        sock.close()
                    except Exception:
                        pass
            if not self._stop:
                time.sleep(1.5)


# =========================================================================
# Win32 Named Pipe Server (Zero-Disk IPC with SLiMECORE_OnlineSync Lua)
# =========================================================================
PIPE_ACCESS_INBOUND = 0x00000001
PIPE_ACCESS_OUTBOUND = 0x00000002
PIPE_TYPE_BYTE = 0x00000000
PIPE_READMODE_BYTE = 0x00000000
PIPE_WAIT = 0x00000000
INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value
ERROR_PIPE_CONNECTED = 535


def start_win32_pipe_server(client_id: str, state_box: dict, state_lock: threading.Lock, stop_flag):
    if os.name != "nt":
        return

    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.CreateNamedPipeW.argtypes = [
        wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD,
        wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p,
    ]
    k32.CreateNamedPipeW.restype = wintypes.HANDLE
    k32.ConnectNamedPipe.argtypes = [wintypes.HANDLE, ctypes.c_void_p]
    k32.ConnectNamedPipe.restype = wintypes.BOOL
    k32.ReadFile.argtypes = [
        wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD,
        ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p,
    ]
    k32.ReadFile.restype = wintypes.BOOL
    k32.WriteFile.argtypes = [
        wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD,
        ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p,
    ]
    k32.WriteFile.restype = wintypes.BOOL
    k32.DisconnectNamedPipe.argtypes = [wintypes.HANDLE]
    k32.CloseHandle.argtypes = [wintypes.HANDLE]

    tx_name = rf"\\.\pipe\slimecore_tx_{client_id}"
    rx_name = rf"\\.\pipe\slimecore_rx_{client_id}"

    def _connect_pipe(handle) -> bool:
        ok = k32.ConnectNamedPipe(handle, None)
        if ok:
            return True
        err = ctypes.get_last_error()
        return err == ERROR_PIPE_CONNECTED

    def _pipe_worker():
        read_buf = ctypes.create_string_buffer(4096)
        bytes_read = wintypes.DWORD(0)
        bytes_written = wintypes.DWORD(0)

        while not stop_flag["stop"]:
            h_tx = None
            h_rx = None
            try:
                h_tx = k32.CreateNamedPipeW(
                    tx_name, PIPE_ACCESS_INBOUND,
                    PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
                    1, 4096, 4096, 0, None,
                )
                h_rx = k32.CreateNamedPipeW(
                    rx_name, PIPE_ACCESS_OUTBOUND,
                    PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
                    1, 8192, 8192, 0, None,
                )
                if not h_tx or h_tx == INVALID_HANDLE_VALUE or not h_rx or h_rx == INVALID_HANDLE_VALUE:
                    time.sleep(0.5)
                    continue

                if not _connect_pipe(h_tx) or not _connect_pipe(h_rx):
                    time.sleep(0.25)
                    continue

                with state_lock:
                    state_box["pipe_active"] = True
                print(f"[P2PBridge] Zero-disk RAM Named Pipe connected to UE4SS Lua (peerId={client_id})!", flush=True)

                pending = bytearray()
                while not stop_flag["stop"]:
                    ok = k32.ReadFile(h_tx, read_buf, 4096, ctypes.byref(bytes_read), None)
                    if not ok or bytes_read.value == 0:
                        break
                    pending.extend(read_buf.raw[: bytes_read.value])
                    while b"\n" in pending:
                        raw_line, _, rest = pending.partition(b"\n")
                        pending = bytearray(rest)
                        line = raw_line.decode("utf-8", errors="ignore").strip("\r")
                        lp = line.split("|")
                        with state_lock:
                            if len(lp) >= 9:
                                state_box["latest_local"] = "|".join(lp[:9])
                            if len(lp) >= 10 and lp[9].strip():
                                for ev in lp[9].split(";"):
                                    ev = ev.strip()
                                    if ev:
                                        state_box["out_events"].append([ev, 3])
                            ev_out = ";".join(state_box["in_events"]) if state_box["in_events"] else ""
                            state_box["in_events"].clear()
                            reply = f"{state_box['my_slot']}|{state_box['room']}|{state_box['remote_list']}|{ev_out}\n"

                        rep_bytes = reply.encode("utf-8")
                        wok = k32.WriteFile(h_rx, rep_bytes, len(rep_bytes), ctypes.byref(bytes_written), None)
                        if not wok:
                            pending.clear()
                            break
                    if not wok:
                        break
            except Exception:
                pass
            finally:
                with state_lock:
                    state_box["pipe_active"] = False
                for h in (h_tx, h_rx):
                    if h and h != INVALID_HANDLE_VALUE:
                        try:
                            k32.DisconnectNamedPipe(h)
                        except Exception:
                            pass
                        try:
                            k32.CloseHandle(h)
                        except Exception:
                            pass
            if not stop_flag["stop"]:
                time.sleep(0.25)

    t = threading.Thread(target=_pipe_worker, daemon=True)
    t.start()


# =========================================================================
# Main P2P Bridge Loop
# =========================================================================
class PeerEntry:
    def __init__(self, peer_id: str):
        self.peer_id = peer_id
        self.name = "Player"
        self.team = -1
        self.hero = "Basil"
        self.state_csv = "0,0,0,0,0,0,0,0,0"
        self.is_host = False
        self.current_map = ""
        self.last_seq = 0
        self.last_seen = 0.0
        self.last_fast_seen = 0.0
        self.direct_ep = None


def is_pid_running(pid: int) -> bool:
    if pid <= 0:
        return False
    if os.name == "nt":
        PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
        STILL_ACTIVE = 259
        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        h = k32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, int(pid))
        if not h:
            return False
        code = wintypes.DWORD(0)
        ok = k32.GetExitCodeProcess(h, ctypes.byref(code))
        k32.CloseHandle(h)
        return bool(ok and code.value == STILL_ACTIVE)
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def main():
    parser = argparse.ArgumentParser(description="SLiMECORE Black-Box P2P Sidecar Bridge")
    parser.add_argument("--role", default="host", choices=["host", "join", "HOST", "JOIN"])
    parser.add_argument("--room", default="SLIMECITY")
    parser.add_argument("--name", default="Player")
    parser.add_argument("--target", default="AUTO")
    parser.add_argument("--peer-id", default="")
    parser.add_argument("--udp-port", type=int, default=DIRECT_UDP_PORT)
    parser.add_argument("--team", type=int, default=-1)
    parser.add_argument("--hero", default="Basil")
    parser.add_argument("--dir", default="")
    parser.add_argument("--pid", type=int, default=0)
    args = parser.parse_args()

    is_host = args.role.strip().lower() == "host"
    norm_room = normalize_room_code(args.room)
    safe_name = sanitize_token(args.name, max_len=20, fallback="Player")
    safe_hero = sanitize_token((args.hero or "Basil").split()[0], max_len=20, fallback="Basil")
    my_team = args.team if args.team in (0, 1, 2) else -1

    raw_pid_hex = re.sub(r"[^0-9a-fA-F]", "", args.peer_id or "").lower()
    client_id = raw_pid_hex[:10].ljust(10, "0") if len(raw_pid_hex) >= 6 else uuid.uuid4().hex[:10]

    script_dir = os.path.dirname(os.path.abspath(__file__))
    sync_dir = args.dir.strip() if args.dir else os.path.join(script_dir, "GASShooter", "Saved", "OnlineSync")
    os.makedirs(sync_dir, exist_ok=True)
    saved_dir = os.path.dirname(sync_dir)
    save_games_dir = os.path.join(saved_dir, "SaveGames")
    os.makedirs(save_games_dir, exist_ok=True)

    config_path = os.path.join(sync_dir, "sync_config.txt")
    local_state_path = os.path.join(sync_dir, "local_state.txt")
    remote_state_path = os.path.join(sync_dir, "remote_state.txt")
    remote_tmp_path = os.path.join(sync_dir, "remote_state.tmp")
    local_meta_path = os.path.join(sync_dir, "local_meta.txt")
    game_pid_path = os.path.join(sync_dir, "game_pid.txt")
    outgoing_travel_path = os.path.join(sync_dir, "outgoing_travel.txt")
    current_map_path = os.path.join(sync_dir, "current_map.txt")
    lobby_roster_path = os.path.join(sync_dir, "lobby_roster.txt")
    incoming_travel_path = os.path.join(save_games_dir, "pending_match_travel.txt")

    for stale in (game_pid_path, outgoing_travel_path, current_map_path, lobby_roster_path, local_meta_path):
        try:
            if os.path.exists(stale):
                os.remove(stale)
        except Exception:
            pass

    direct_target_ep, host_filter = parse_host_target(args.target)
    room_hash = compute_room_hash(norm_room)
    mqtt_topic = f"slimecore/v1/r/{room_hash}"

    target_desc = f"{direct_target_ep[0]}:{direct_target_ep[1]}" if direct_target_ep else (f"FILTER:{host_filter}" if host_filter else "AUTO")
    with open(config_path, "w", encoding="utf-8") as cf:
        cf.write(
            f"ENABLED=1\n"
            f"CLIENT_ID={client_id}\n"
            f"PIPE_ID={client_id}\n"
            f"ROLE={'HOST' if is_host else 'JOIN'}\n"
            f"ROOM={norm_room}\n"
            f"PLAYER_NAME={safe_name}\n"
            f"TEAM={my_team}\n"
            f"HERO={safe_hero}\n"
            f"HOST_TARGET={target_desc}\n"
            f"SERVER=P2P:{norm_room}\n"
        )

    if os.name == "nt":
        try:
            ctypes.windll.kernel32.SetConsoleTitleW(f"SLiMECORE P2P Bridge | Room: {norm_room} | {safe_name} ({'HOST' if is_host else 'JOIN'})")
        except Exception:
            pass

    print("======================================================================", flush=True)
    print(f"  SLiMECORE P2P BRIDGE  |  ROOM: {norm_room}  |  ROLE: {'HOST' if is_host else 'JOIN'}", flush=True)
    print("======================================================================", flush=True)
    print(f"  Player : {safe_name} (peerId={client_id}) | Team={my_team} (Main Menu Authored)", flush=True)
    print(f"  Target : {target_desc}", flush=True)
    print("  Tiers  : Direct UDP (:7779) -> LAN Multicast (:7778) -> MQTT (:1883)", flush=True)
    print("======================================================================", flush=True)

    stop_flag = {"stop": False}
    peers_lock = threading.Lock()
    peers = {}  # peer_id -> PeerEntry

    ipc_lock = threading.Lock()
    ipc_box = {
        "pipe_active": False,
        "latest_local": None,
        "my_slot": 1,
        "room": norm_room,
        "remote_list": "",
        "out_events": [],   # list of [payload, sends_remaining]
        "in_events": [],    # list of payload strings for Lua
    }
    seen_event_ids = set()
    seen_event_queue = []

    # 1. Start Tier 1 Direct Unicast UDP socket (:7779 for Host, ephemeral for Join)
    direct_sock = None
    bound_direct_port = 0
    try:
        direct_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        disable_udp_connreset(direct_sock)
        bind_port = args.udp_port if is_host else 0
        try:
            direct_sock.bind(("0.0.0.0", bind_port))
        except OSError:
            direct_sock.bind(("0.0.0.0", 0))
        direct_sock.setblocking(False)
        bound_direct_port = direct_sock.getsockname()[1]
        print(f"[P2PBridge] Tier 1 Direct UDP active on 0.0.0.0:{bound_direct_port}", flush=True)
    except Exception as exc:
        print(f"[P2PBridge] Tier 1 Direct UDP unavailable ({exc}); relying on Tier 2/3.", flush=True)
        direct_sock = None

    # 2. Start Tier 2 LAN Multicast + Broadcast socket (:7778)
    lan_sock = None
    try:
        lan_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        lan_sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        lan_sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        disable_udp_connreset(lan_sock)
        try:
            lan_sock.bind(("0.0.0.0", LAN_PORT))
        except OSError:
            lan_sock.bind(("0.0.0.0", 0))
        try:
            mreq = struct.pack("4s4s", socket.inet_aton(MCAST_GRP), socket.inet_aton("0.0.0.0"))
            lan_sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
            lan_sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_LOOP, 1)
        except Exception:
            pass
        lan_sock.setblocking(False)
    except Exception:
        lan_sock = None

    def forward_direct_to_other_joiners(raw_bytes: bytes, origin_peer_id: str):
        if not is_host or not direct_sock:
            return
        targets = []
        with peers_lock:
            for pid, pe in peers.items():
                if pid != origin_peer_id and pe.direct_ep is not None:
                    targets.append(pe.direct_ep)
        for ep in targets:
            try:
                direct_sock.sendto(raw_bytes, ep)
            except Exception:
                pass

    def handle_incoming(msg: str, is_fast_udp: bool, sender_direct_ep=None):
        if not msg or not msg.strip():
            return
        parts = msg.strip().split("|")
        if len(parts) < 3:
            return
        tag, msg_hash, peer_id = parts[0], parts[1], parts[2].strip().lower()
        if msg_hash.lower() != room_hash.lower():
            return
        if not peer_id or peer_id == client_id.lower():
            return

        if tag == "BYE":
            with peers_lock:
                peers.pop(peer_id, None)
            if sender_direct_ep is not None:
                forward_direct_to_other_joiners(msg.encode("utf-8"), peer_id)
            return

        if tag == "TRV" and len(parts) >= 4:
            map_path = sanitize_map_path(parts[3])
            if map_path:
                allow_trv = True
                if host_filter and not is_host:
                    with peers_lock:
                        hp = peers.get(peer_id)
                    if hp and host_filter.lower() not in (hp.name.lower(), hp.peer_id.lower(), hp.peer_id[:4].lower()):
                        allow_trv = False
                if allow_trv:
                    print(f"[Room:{norm_room}] Host started match -> traveling to {map_path}", flush=True)
                    try:
                        with open(incoming_travel_path, "w", encoding="utf-8") as tf:
                            tf.write(map_path)
                    except Exception:
                        pass
            if sender_direct_ep is not None:
                forward_direct_to_other_joiners(msg.encode("utf-8"), peer_id)
            return

        if tag == "EVT" and len(parts) >= 4:
            ev_body = parts[3].strip()
            ef = ev_body.split(",")
            if len(ef) >= 4:
                ev_id = ef[1]
                target_cid = ef[2].strip().lower()
                with ipc_lock:
                    if ev_id not in seen_event_ids:
                        seen_event_ids.add(ev_id)
                        seen_event_queue.append(ev_id)
                        while len(seen_event_queue) > 512:
                            seen_event_ids.discard(seen_event_queue.pop(0))
                        if target_cid == "*" or target_cid == client_id.lower():
                            ipc_box["in_events"].append(ev_body)
            if sender_direct_ep is not None:
                forward_direct_to_other_joiners(msg.encode("utf-8"), peer_id)
            return

        if tag == "ST" and len(parts) >= 7:
            try:
                p_team = int(parts[4])
            except ValueError:
                p_team = -1
            p_is_host = (len(parts) >= 8 and parts[7] == "1")
            p_map = sanitize_map_path(parts[8]) if len(parts) >= 9 else ""
            p_seq = 0
            if len(parts) >= 10:
                try:
                    p_seq = int(parts[9])
                except ValueError:
                    p_seq = 0
            now = time.time()

            should_forward = False
            with peers_lock:
                pe = peers.get(peer_id)
                if pe is None:
                    pe = PeerEntry(peer_id)
                    peers[peer_id] = pe
                    role_lbl = ", HOST" if p_is_host else ""
                    print(f"[Room:{norm_room}] Player joined: {parts[3]} (#{peer_id[:4].upper()}, {parts[5]}{role_lbl})", flush=True)
                else:
                    if p_seq > 0 and pe.last_seq > 0 and p_seq <= pe.last_seq and (now - pe.last_seen) < 3.0:
                        if is_fast_udp:
                            pe.last_fast_seen = now
                        if sender_direct_ep is not None:
                            pe.direct_ep = sender_direct_ep
                        return
                    if not is_fast_udp and (now - pe.last_fast_seen) < 2.0:
                        return

                pe.name = sanitize_token(parts[3], max_len=20, fallback="Player")
                pe.team = p_team
                pe.hero = sanitize_token(parts[5], max_len=20, fallback="Basil")
                pe.state_csv = parts[6]
                pe.is_host = p_is_host
                pe.current_map = p_map
                if p_seq > 0:
                    pe.last_seq = p_seq
                pe.last_seen = now
                if is_fast_udp:
                    pe.last_fast_seen = now
                if sender_direct_ep is not None:
                    pe.direct_ep = sender_direct_ep
                    should_forward = True

            if should_forward:
                forward_direct_to_other_joiners(msg.encode("utf-8"), peer_id)

    # 0. Start Win32 Named Pipe Server
    start_win32_pipe_server(client_id, ipc_box, ipc_lock, stop_flag)

    # 3. Start Tier 3 MQTT NAT Fallback Client
    primary_choice = int(room_hash[:2], 16) % 2
    primary_broker = "broker.emqx.io" if primary_choice == 0 else "broker.hivemq.com"
    secondary_broker = "broker.hivemq.com" if primary_choice == 0 else "broker.emqx.io"
    brokers = [primary_broker, primary_broker, secondary_broker, "test.mosquitto.org"]
    mqtt = SimpleMqttClient(brokers, 1883, f"sc_{client_id}", mqtt_topic, lambda m: handle_incoming(m, False, None))
    mqtt.start()

    def send_fast_udp(payload_str: str):
        b = payload_str.encode("utf-8")
        # Tier 1: Direct Unicast UDP
        if direct_sock is not None:
            unicast_eps = set()
            if direct_target_ep is not None:
                unicast_eps.add(direct_target_ep)
            with peers_lock:
                for pe in peers.values():
                    if pe.direct_ep is not None:
                        unicast_eps.add(pe.direct_ep)
            for ep in unicast_eps:
                try:
                    direct_sock.sendto(b, ep)
                except Exception:
                    pass
        # Tier 2: LAN Multicast + Broadcast
        if lan_sock is not None:
            try:
                lan_sock.sendto(b, (MCAST_GRP, LAN_PORT))
            except Exception:
                pass
            try:
                lan_sock.sendto(b, ("255.255.255.255", LAN_PORT))
            except Exception:
                pass

    def drain_udp_sockets():
        if direct_sock is not None:
            while True:
                try:
                    data, addr = direct_sock.recvfrom(8192)
                    if data:
                        handle_incoming(data.decode("utf-8", errors="ignore"), True, addr)
                except (BlockingIOError, OSError):
                    break
        if lan_sock is not None:
            while True:
                try:
                    data, _ = lan_sock.recvfrom(8192)
                    if data:
                        handle_incoming(data.decode("utf-8", errors="ignore"), True, None)
                except (BlockingIOError, OSError):
                    break

    parent_pid = args.pid
    parent_ever_seen = is_pid_running(parent_pid) if parent_pid > 0 else False
    last_local_payload = "0|0|0|0|0|0|0|0|2" if my_team == 2 else "0|0|0|0|0|0|0|0|0"
    my_current_map = ""
    last_followed_map = ""
    last_follow_time = 0.0
    last_roster_snapshot = None
    local_seq = 1
    tick = 0

    try:
        while not stop_flag["stop"]:
            tick += 1

            # Track game PID lifecycle so bridge exits cleanly when SLiMECORE closes
            if parent_pid == 0 and tick % 20 == 0 and os.path.exists(game_pid_path):
                try:
                    raw_pid = open(game_pid_path, "r", encoding="utf-8").read().strip()
                    if raw_pid.isdigit() and int(raw_pid) > 0:
                        parent_pid = int(raw_pid)
                except Exception:
                    pass

            if parent_pid > 0 and tick % 30 == 0:
                alive = is_pid_running(parent_pid)
                if alive:
                    parent_ever_seen = True
                elif parent_ever_seen:
                    print("[P2PBridge] Game process exited; shutting down P2P bridge.", flush=True)
                    break

            # Read live Hero + Team detected in-game by SLiMECORE_OnlineSync Lua
            if tick % 10 == 0 and os.path.exists(local_meta_path):
                try:
                    with open(local_meta_path, "r", encoding="utf-8", errors="replace") as mf:
                        for raw in mf:
                            if "=" not in raw:
                                continue
                            k, v = raw.split("=", 1)
                            k = k.strip()
                            v = v.strip()
                            if k == "TEAM":
                                t = int(v)
                                if t in (-1, 0, 1, 2):
                                    my_team = t
                            elif k == "HERO" and v:
                                safe_hero = sanitize_token(v.split()[0], max_len=20, fallback=safe_hero)
                except Exception:
                    pass

            drain_udp_sockets()

            events_now = []
            with ipc_lock:
                pipe_live = ipc_box["pipe_active"]
                pipe_local = ipc_box["latest_local"]
                if ipc_box["out_events"]:
                    for i in range(len(ipc_box["out_events"]) - 1, -1, -1):
                        ev_pay, rem = ipc_box["out_events"][i]
                        events_now.append(ev_pay)
                        if rem <= 1:
                            ipc_box["out_events"].pop(i)
                        else:
                            ipc_box["out_events"][i][1] = rem - 1

            if pipe_local:
                last_local_payload = pipe_local
            elif not pipe_live and os.path.exists(local_state_path):
                try:
                    with open(local_state_path, "r", encoding="utf-8", errors="ignore") as lf:
                        line = lf.readline().strip()
                        if line:
                            last_local_payload = line
                except Exception:
                    pass

            if tick % 8 == 0 and os.path.exists(current_map_path):
                try:
                    cm = open(current_map_path, "r", encoding="utf-8", errors="ignore").read().strip()
                    if cm:
                        my_current_map = sanitize_map_path(cm)
                except Exception:
                    pass

            # Broadcast match travel when Host starts a match from Main Menu Custom Lobby
            if tick % 6 == 0 and os.path.exists(outgoing_travel_path):
                try:
                    map_path = sanitize_map_path(open(outgoing_travel_path, "r", encoding="utf-8", errors="ignore").read())
                    os.remove(outgoing_travel_path)
                    if map_path:
                        my_current_map = map_path
                        trv_msg = f"TRV|{room_hash}|{client_id}|{map_path}"
                        print(f"[Room:{norm_room}] Broadcasting match start -> {map_path}", flush=True)
                        send_fast_udp(trv_msg)
                        mqtt.publish(trv_msg)
                except Exception:
                    pass

            state_csv = normalize_state_csv(last_local_payload)
            seq_now = local_seq
            local_seq += 1
            wire_msg = (
                f"ST|{room_hash}|{client_id}|{safe_name}|{my_team}|{safe_hero}|"
                f"{state_csv}|{'1' if is_host else '0'}|{my_current_map}|{seq_now}"
            )

            for ev_pay in events_now:
                ev_wire = f"EVT|{room_hash}|{client_id}|{ev_pay}"
                send_fast_udp(ev_wire)
                mqtt.publish(ev_wire)

            send_fast_udp(wire_msg)
            drain_udp_sockets()

            # Throttle Tier 3 MQTT to 1 Hz keepalive when all peers are live on Tier 1/2 UDP (<2.5s)
            all_peers_fast = False
            now = time.time()
            with peers_lock:
                if peers:
                    all_peers_fast = all((now - pe.last_fast_seen) <= 2.5 for pe in peers.values())
            if all_peers_fast:
                if tick % 28 == 0:
                    mqtt.publish(wire_msg)
            else:
                if tick % 2 == 0:
                    mqtt.publish(wire_msg)

            # Prune stale peers, disambiguate duplicate names, update lobby_roster.txt & remote_state
            with peers_lock:
                stale_ids = [pid for pid, pe in peers.items() if (now - pe.last_seen) > 8.0]
                for pid in stale_ids:
                    print(f"[Room:{norm_room}] Player left: {peers[pid].name} (#{pid[:4].upper()})", flush=True)
                    peers.pop(pid, None)

                all_ids = sorted([client_id.lower()] + list(peers.keys()))
                slot_map = {pid: idx + 1 for idx, pid in enumerate(all_ids)}
                my_slot = slot_map.get(client_id.lower(), 1)

                name_counts = {safe_name.lower(): 1}
                for pe in peers.values():
                    lk = pe.name.lower()
                    name_counts[lk] = name_counts.get(lk, 0) + 1

                remote_chunks = []
                roster_lines = []
                host_arena_map = ""

                for pid in sorted(peers.keys()):
                    pe = peers[pid]
                    peer_uid = "0000000000000000000000" + pid[:10].ljust(10, "0")
                    roster_lines.append(
                        f"{peer_uid}|{pe.name}|{pe.team}|{pe.hero}|{'1' if pe.is_host else '0'}|{pe.current_map}\n"
                    )

                    if pe.current_map and pe.current_map.lower().startswith("/game/") and "mainmenu" not in pe.current_map.lower():
                        matches_filter = True
                        if host_filter and host_filter.lower() not in (pe.name.lower(), pe.peer_id.lower(), pe.peer_id[:4].lower()):
                            matches_filter = False
                        if matches_filter and (pe.is_host or not host_arena_map):
                            host_arena_map = pe.current_map

                    if pe.team == 2:
                        continue
                    disp_name = f"{pe.name} #{pid[:4].upper()}" if name_counts.get(pe.name.lower(), 0) > 1 else pe.name
                    eff_team = pe.team if pe.team in (0, 1) else (1 if (slot_map.get(pid, 2) % 2 == 0) else 0)
                    remote_chunks.append(
                        f"{pid},{slot_map.get(pid, 2)},{disp_name},{eff_team},{pe.hero},{pe.state_csv}"
                    )

                remote_list = ";".join(remote_chunks)
                new_roster = "".join(roster_lines)
                if new_roster != last_roster_snapshot or tick % 40 == 0:
                    last_roster_snapshot = new_roster
                    try:
                        with open(lobby_roster_path, "w", encoding="utf-8") as rf:
                            rf.write(new_roster)
                    except Exception:
                        pass

                # Continuous Follow-the-Host for Joiners when Host enters an Arena from Main Menu
                if not is_host and host_arena_map:
                    already_there = bool(my_current_map and my_current_map.lower() == host_arena_map.lower())
                    recently_triggered = (last_followed_map.lower() == host_arena_map.lower()) and ((now - last_follow_time) < 15.0)
                    if not already_there and not recently_triggered:
                        last_followed_map = host_arena_map
                        last_follow_time = now
                        print(f"[Room:{norm_room}] Following Host into arena -> {host_arena_map}", flush=True)
                        try:
                            with open(incoming_travel_path, "w", encoding="utf-8") as tf:
                                tf.write(host_arena_map)
                        except Exception:
                            pass

            with ipc_lock:
                ipc_box["my_slot"] = my_slot
                ipc_box["remote_list"] = remote_list
                pipe_live_now = ipc_box["pipe_active"]

            if not pipe_live_now:
                content = f"{my_slot}\n{remote_list}\n{norm_room}\n"
                try:
                    with open(remote_tmp_path, "w", encoding="utf-8") as tf:
                        tf.write(content)
                    os.replace(remote_tmp_path, remote_state_path)
                except Exception:
                    try:
                        with open(remote_state_path, "w", encoding="utf-8") as rf:
                            rf.write(content)
                    except Exception:
                        pass

            time.sleep(0.035)
    except KeyboardInterrupt:
        pass
    finally:
        stop_flag["stop"] = True
        bye_msg = f"BYE|{room_hash}|{client_id}"
        try:
            send_fast_udp(bye_msg)
        except Exception:
            pass
        try:
            mqtt.publish(bye_msg)
        except Exception:
            pass
        mqtt.stop()
        for s in (direct_sock, lan_sock):
            if s is not None:
                try:
                    s.close()
                except Exception:
                    pass


if __name__ == "__main__":
    main()
