import http.server
import socketserver
import json
import sys
import datetime
import os
import time
import threading
import re
import hashlib
import base64
import struct
import subprocess
import uuid

PORT = 8088
_LOBBY_LOCK = threading.Lock()
_LOBBY_VERSION = 1
_LAST_PATCHED_TEAMS = None
LOG_FILE = 'state_capture_log.jsonl'
LOG_LOCK = threading.Lock()
REQUEST_TIMEOUT = 10.0

_GID_TO_SHEET_FILE = {
    "0": "Index.csv",
    "1749923926": "Features.csv",
    "1734200732": "Weapons.csv",
    "379674270": "Attributes.csv",
    "511676998": "Movement.csv",
    "1113459776": "Value.csv",
    "66591972": "Vector.csv",
    "1812987757": "String.csv",
    "406861775": "Tiers.csv",
    "227898765": "Generic.csv",
    "1072636917": "Matchmaking.csv",
    "928566557": "MatchStateDefinition.csv",
}
_LIVE_CONFIG_CACHE = {}
_WS_LOCK = threading.Lock()
_ACTIVE_WS_CLIENTS = []
_WS_MAGIC = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def _broadcast_ds_ready(session_id, ds_server):
    def _send():
        time.sleep(3.0)
        now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        notif_payload = {
            "gameServer": ds_server,
            "sessionId": session_id,
            "sessionID": session_id,
            "isOK": True,
            "error": "",
            "message": "",
            "session": {
                "id": session_id,
                "namespace": "genpop",
                "isActive": True,
                "version": 2,
                "status": "ACTIVE",
                "statusV2": "ACTIVE",
                "leaderID": "00000000000000000000000000000001",
                "members": [{"id": "00000000000000000000000000000001", "status": "JOINED", "statusV2": "JOINED"}],
                "configuration": {
                    "name": "DefaultGameSession",
                    "type": "DS",
                    "minPlayers": 1,
                    "maxPlayers": 6,
                    "joinability": "OPEN",
                    "inviteTimeout": 60,
                    "inactiveTimeout": 600
                },
                "DSInformation": {
                    "RequestedAt": now_iso,
                    "Status": "AVAILABLE",
                    "StatusV2": "AVAILABLE",
                    "Server": ds_server
                }
            }
        }
        b64 = base64.b64encode(json.dumps(notif_payload).encode('utf-8')).decode('utf-8')
        seq_id = int(time.time())
        msg = (
            "type: messageSessionNotif\n"
            f"id: {seq_id}\n"
            "from: session\n"
            "to: 00000000000000000000000000000001\n"
            "topic: OnDSStatusChanged\n"
            f"payload: {b64}\n"
            f"sentAt: {now_iso}\n"
            f"sequenceID: {seq_id}\n"
            "sequenceNumber: 1\n"
        )
        frame = _ws_encode_frame(msg.encode('utf-8'), opcode=0x1)
        with _WS_LOCK:
            dead = []
            for sock in _ACTIVE_WS_CLIENTS:
                try:
                    sock.sendall(frame)
                except Exception:
                    dead.append(sock)
            for sock in dead:
                if sock in _ACTIVE_WS_CLIENTS:
                    _ACTIVE_WS_CLIENTS.remove(sock)
    threading.Thread(target=_send, daemon=True).start()


def _ws_encode_frame(payload_bytes, opcode=0x1):
    length = len(payload_bytes)
    header = bytearray([0x80 | (opcode & 0x0F)])
    if length < 126:
        header.append(length)
    elif length < 65536:
        header.append(126)
        header.extend(struct.pack("!H", length))
    else:
        header.append(127)
        header.extend(struct.pack("!Q", length))
    return bytes(header) + payload_bytes


MAX_WS_FRAME_BYTES = 1_048_576


def _ws_recv_exact(sock, n: int):
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            return None
        buf.extend(chunk)
    return bytes(buf)


def _ws_read_frame(sock):
    try:
        hdr = _ws_recv_exact(sock, 2)
        if not hdr:
            return None, None
        b1, b2 = hdr[0], hdr[1]
        opcode = b1 & 0x0F
        masked = (b2 & 0x80) != 0
        length = b2 & 0x7F
        if length == 126:
            ext = _ws_recv_exact(sock, 2)
            if not ext:
                return None, None
            length = struct.unpack("!H", ext)[0]
        elif length == 127:
            ext = _ws_recv_exact(sock, 8)
            if not ext:
                return None, None
            length = struct.unpack("!Q", ext)[0]
        if length < 0 or length > MAX_WS_FRAME_BYTES:
            return None, None
        mask_key = _ws_recv_exact(sock, 4) if masked else b""
        if masked and not mask_key:
            return None, None
        raw = _ws_recv_exact(sock, length) if length > 0 else b""
        if raw is None:
            return None, None
        data = bytearray(raw)
        if masked and len(mask_key) == 4:
            for i in range(len(data)):
                data[i] ^= mask_key[i % 4]
        return opcode, bytes(data)
    except (struct.error, OSError, ValueError):
        return None, None

_HERO_ENTITLEMENTS = [
    {"id": "ent_basil", "itemNamespace": "genpop", "itemId": "hero_basil", "itemType": "HERO", "sku": "hero_basil", "name": "Basil", "status": "ACTIVE"},
    {"id": "ent_calico", "itemNamespace": "genpop", "itemId": "hero_calico", "itemType": "HERO", "sku": "hero_calico", "name": "Calico", "status": "ACTIVE"},
    {"id": "ent_knight", "itemNamespace": "genpop", "itemId": "hero_knight", "itemType": "HERO", "sku": "hero_knight", "name": "Knight", "status": "ACTIVE"},
    {"id": "ent_scanner", "itemNamespace": "genpop", "itemId": "hero_scanner", "itemType": "HERO", "sku": "hero_scanner", "name": "Scanner", "status": "ACTIVE"},
    {"id": "ent_operator", "itemNamespace": "genpop", "itemId": "hero_operator", "itemType": "HERO", "sku": "hero_operator", "name": "Operator", "status": "ACTIVE"},
    {"id": "ent_toxic", "itemNamespace": "genpop", "itemId": "hero_toxic", "itemType": "HERO", "sku": "hero_toxic", "name": "Toxic", "status": "ACTIVE"},
    {"id": "ent_selector", "itemNamespace": "genpop", "itemId": "hero_selector", "itemType": "HERO", "sku": "hero_selector", "name": "Selector", "status": "ACTIVE"},
    {"id": "ent_arms", "itemNamespace": "genpop", "itemId": "hero_arms", "itemType": "HERO", "sku": "hero_arms", "name": "Arms", "status": "ACTIVE"},
    {"id": "ent_buster", "itemNamespace": "genpop", "itemId": "hero_buster", "itemType": "HERO", "sku": "hero_buster", "name": "Buster", "status": "ACTIVE"},
    {"id": "ent_anise", "itemNamespace": "genpop", "itemId": "hero_anise", "itemType": "HERO", "sku": "hero_anise", "name": "Anise", "status": "ACTIVE"},
    {"id": "ent_marker", "itemNamespace": "genpop", "itemId": "hero_marker", "itemType": "HERO", "sku": "hero_marker", "name": "Marker", "status": "ACTIVE"},
    {"id": "ent_glutton", "itemNamespace": "genpop", "itemId": "hero_glutton", "itemType": "HERO", "sku": "hero_glutton", "name": "Glutton", "status": "ACTIVE"},
]


def _get_live_config_sheets_directory():
    base = os.path.dirname(os.path.abspath(__file__))
    candidates = [
        os.path.join(base, "SLIMECORE Playtest", "LiveConfig_Sheets"),
        os.path.join(base, "LiveConfig_Sheets"),
        os.path.join("F:\\Slime core core files", "SLIMECORE Playtest", "LiveConfig_Sheets"),
        os.path.join("F:\\Slime core core files", "LiveConfig_Sheets"),
    ]
    for d in candidates:
        try:
            if os.path.isdir(d):
                return d
        except Exception:
            pass
    return ""


def _get_save_directory():
    base = os.path.dirname(os.path.abspath(__file__))
    if os.path.isdir(os.path.join(base, "GASShooter", "Binaries")):
        d = os.path.join(base, "GASShooter", "Saved", "SaveGames")
        os.makedirs(d, exist_ok=True)
        return d
    if os.path.isdir(os.path.join(base, "SLIMECORE Playtest", "GASShooter", "Binaries")):
        d = os.path.join(base, "SLIMECORE Playtest", "GASShooter", "Saved", "SaveGames")
        os.makedirs(d, exist_ok=True)
        return d
    candidates = [
        os.path.join(base, "GASShooter", "Saved", "SaveGames"),
        os.path.join(base, "Saved", "SaveGames"),
    ]
    for d in candidates:
        try:
            os.makedirs(d, exist_ok=True)
            return d
        except Exception:
            pass
    return base


def _get_assets_directory():
    base = os.path.dirname(os.path.abspath(__file__))
    candidates = [
        os.path.join(base, "CorehunterStudio_Assets"),
        os.path.join(base, "SLIMECORE Playtest", "CorehunterStudio_Assets"),
        os.path.join("F:\\Slime core core files", "SLIMECORE Playtest", "CorehunterStudio_Assets"),
        os.path.join("F:\\Slime core core files", "CorehunterStudio_Assets"),
    ]
    for d in candidates:
        try:
            if os.path.isdir(d):
                return d
        except Exception:
            pass
    return ""


def _get_player_display_name():
    try:
        name_file = os.path.join(_get_save_directory(), "PlayerName.txt")
        if os.path.exists(name_file):
            with open(name_file, 'r', encoding='utf-8', errors='replace') as f:
                name = f.read().strip()
                if name:
                    return name
        else:
            with open(name_file, 'w', encoding='utf-8') as f:
                f.write("CoreHunter")
    except Exception:
        pass
    return "CoreHunter"


def _get_online_sync_directory():
    save_dir = _get_save_directory()
    parent = os.path.dirname(save_dir)
    sync_dir = os.path.join(parent, "OnlineSync")
    try:
        os.makedirs(sync_dir, exist_ok=True)
    except Exception:
        pass
    return sync_dir


def _get_online_sync_status():
    enabled = False
    room_code = "SLIMECITY"
    team = -1
    is_host = True
    client_id = "0000000001"
    player_name = ""
    sync_dir = _get_online_sync_directory()
    cfg_path = os.path.join(sync_dir, "sync_config.txt")
    try:
        if os.path.exists(cfg_path):
            with open(cfg_path, 'r', encoding='utf-8', errors='replace') as f:
                for raw in f:
                    if '=' not in raw:
                        continue
                    k, v = raw.split('=', 1)
                    k = k.strip()
                    v = v.strip()
                    if k == "ENABLED" and v == "1":
                        enabled = True
                    elif k == "ROOM" and v:
                        room_code = v.upper()
                    elif k == "TEAM":
                        try:
                            team = int(v)
                        except ValueError:
                            team = -1
                    elif k == "ROLE":
                        is_host = (v.upper() != "JOIN")
                    elif k == "CLIENT_ID" and v:
                        client_id = v
                    elif k == "PLAYER_NAME" and v:
                        player_name = v
    except Exception:
        pass
    meta_path = os.path.join(sync_dir, "local_meta.txt")
    try:
        if enabled and os.path.exists(meta_path):
            with open(meta_path, 'r', encoding='utf-8', errors='replace') as mf:
                for raw in mf:
                    if '=' not in raw:
                        continue
                    k, v = raw.split('=', 1)
                    if k.strip() == "TEAM":
                        t = int(v.strip())
                        if t in (0, 1, 2):
                            team = t
    except Exception:
        pass
    return {
        "enabled": enabled,
        "room": room_code,
        "team": team,
        "is_host": is_host,
        "client_id": client_id,
        "player_name": player_name,
    }


def _get_effective_local_display_name():
    st = _get_online_sync_status()
    if st["enabled"] and st["player_name"]:
        return st["player_name"]
    return _get_player_display_name()


def _sanitize_p2p_name(raw: str, fallback: str = "Player") -> str:
    if not raw:
        return fallback
    cleaned = re.sub(r"[^A-Za-z0-9 _.\-]", "", str(raw)).strip()
    cleaned = re.sub(r"\s+", " ", cleaned)[:20].strip()
    return cleaned if cleaned else fallback


def _is_bridge_pid_alive(sync_dir: str) -> bool:
    pid_path = os.path.join(sync_dir, "bridge_pid.txt")
    if not os.path.exists(pid_path):
        return True
    try:
        raw = open(pid_path, "r", encoding="utf-8", errors="ignore").read().strip()
        if not raw.isdigit() or int(raw) <= 0:
            return True
        pid = int(raw)
        if os.name == "nt":
            import ctypes
            from ctypes import wintypes
            k32 = ctypes.WinDLL("kernel32", use_last_error=True)
            h = k32.OpenProcess(0x1000, False, pid)
            if not h:
                return False
            code = wintypes.DWORD(0)
            ok = k32.GetExitCodeProcess(h, ctypes.byref(code))
            k32.CloseHandle(h)
            return bool(ok and code.value == 259)
        os.kill(pid, 0)
        return True
    except OSError:
        return False
    except Exception:
        return True


def _get_online_sync_peers_and_names():
    """Return (local_display, local_tag, disambiguated_peers_list, st)."""
    st = _get_online_sync_status()
    raw_local = st["player_name"] if (st["enabled"] and st["player_name"]) else _get_player_display_name()
    base_local = _sanitize_p2p_name(raw_local, "CoreHunter")
    local_tag = (st["client_id"] or "0001")[:4].upper()
    peers = []
    if st["enabled"]:
        sync_dir = _get_online_sync_directory()
        roster_path = os.path.join(sync_dir, "lobby_roster.txt")
        try:
            if (
                os.path.exists(roster_path)
                and (time.time() - os.path.getmtime(roster_path)) <= 12.0
                and _is_bridge_pid_alive(sync_dir)
            ):
                with open(roster_path, 'r', encoding='utf-8', errors='replace') as rf:
                    for line in rf:
                        line = line.strip()
                        if not line:
                            continue
                        parts = line.split('|')
                        if len(parts) >= 4 and len(parts[0]) == 32:
                            try:
                                pt = int(parts[2])
                            except ValueError:
                                pt = -1
                            uid = parts[0]
                            raw_name = _sanitize_p2p_name(parts[1], "Player")
                            peer_tag = uid[22:26].upper()
                            peers.append({
                                "userId": uid,
                                "rawName": raw_name,
                                "tag": peer_tag,
                                "team": pt,
                                "hero": _sanitize_p2p_name(parts[3], "Basil"),
                                "isHost": (len(parts) >= 5 and parts[4].strip() == "1"),
                            })
        except Exception:
            pass

    counts = {}
    low_local = base_local.strip().lower()
    counts[low_local] = counts.get(low_local, 0) + 1
    for p in peers:
        lk = p["rawName"].lower()
        counts[lk] = counts.get(lk, 0) + 1

    local_display = f"{base_local} #{local_tag}" if counts.get(low_local, 0) > 1 else base_local
    for p in peers:
        lk = p["rawName"].lower()
        p["displayName"] = f"{p['rawName']} #{p['tag']}" if counts.get(lk, 0) > 1 else p["rawName"]

    return local_display, local_tag, peers, st


def _build_dynamic_lobby_session_obj():
    global _LOBBY_VERSION
    _, _, peers, st = _get_online_sync_peers_and_names()
    room = st["room"] or "SLIMECITY"
    my_team = st["team"]
    my_is_host = st["is_host"]

    leader_id = "00000000000000000000000000000001"
    if not my_is_host:
        for p in peers:
            if p["isHost"]:
                leader_id = p["userId"]
                break

    team0_ids = []
    team1_ids = []
    if my_team == 1:
        team1_ids.append("00000000000000000000000000000001")
    else:
        team0_ids.append("00000000000000000000000000000001")

    members = [{"id": "00000000000000000000000000000001", "status": "JOINED", "statusV2": "JOINED"}]
    for p in peers:
        if p["team"] == 2:
            continue
        members.append({"id": p["userId"], "status": "JOINED", "statusV2": "JOINED"})
        if p["team"] == 1:
            team1_ids.append(p["userId"])
        elif p["team"] == 0:
            team0_ids.append(p["userId"])
        else:
            if len(team1_ids) < len(team0_ids):
                team1_ids.append(p["userId"])
            else:
                team0_ids.append(p["userId"])

    def _make_team(ids, tid_str):
        parties = []
        for uid in ids:
            pid = "00000000000000000000000000000003" if uid == "00000000000000000000000000000001" else ("0000000000000000000009" + uid[22:])
            parties.append({"partyID": pid, "userIDs": [uid]})
        return {"teamID": tid_str, "parties": parties, "userIDs": list(ids)}

    teams_obj = [_make_team(team0_ids, "0"), _make_team(team1_ids, "1")]
    with _LOBBY_LOCK:
        patched = _LAST_PATCHED_TEAMS
        ver = _LOBBY_VERSION
    if isinstance(patched, list) and patched:
        patched_str = json.dumps(patched)
        all_present = ("00000000000000000000000000000001" in patched_str)
        for p in peers:
            if p["team"] != 2 and p["userId"] not in patched_str:
                all_present = False
                break
        if all_present:
            teams_obj = patched

    return {
        "id": "00000000000000000000000000000006",
        "namespace": "genpop",
        "isActive": True,
        "version": ver,
        "status": "ACTIVE",
        "statusV2": "ACTIVE",
        "leaderID": leader_id,
        "attributes": {"SESSION_NAME": room, "SERVER_NAME": room, "RoomCode": room},
        "members": members,
        "configuration": {
            "name": "LobbySession",
            "type": "NONE",
            "minPlayers": 1,
            "maxPlayers": 6,
            "joinability": "OPEN",
            "inviteTimeout": 60,
            "inactiveTimeout": 600,
        },
        "teams": teams_obj,
        "data": [],
    }


def _broadcast_lobby_session_update():
    try:
        sess_json = json.dumps(_build_dynamic_lobby_session_obj())
        b64 = base64.b64encode(sess_json.encode("utf-8")).decode("ascii")
        now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        msg = (
            "type: messageSessionNotif\n"
            "topic: OnSessionUpdated\n"
            "from: session\n"
            f"id: {uuid.uuid4().hex}\n"
            f"payload: {b64}\n"
            f"sentAt: {now_iso}"
        )
        frame = _ws_encode_frame(msg.encode("utf-8"), opcode=0x1)
        with _WS_LOCK:
            dead = []
            for ws in _ACTIVE_WS_CLIENTS:
                try:
                    ws.sendall(frame)
                except Exception:
                    dead.append(ws)
            for ws in dead:
                if ws in _ACTIVE_WS_CLIENTS:
                    _ACTIVE_WS_CLIENTS.remove(ws)
    except Exception:
        pass


def _start_lobby_roster_watcher():
    def _watch():
        global _LOBBY_VERSION
        last_sig = None
        while True:
            time.sleep(1.0)
            try:
                sync_dir = _get_online_sync_directory()
                roster_p = os.path.join(sync_dir, "lobby_roster.txt")
                cfg_p = os.path.join(sync_dir, "sync_config.txt")
                r_txt = ""
                if os.path.exists(roster_p) and (time.time() - os.path.getmtime(roster_p)) <= 12.0:
                    with open(roster_p, "r", encoding="utf-8", errors="replace") as rf:
                        r_txt = rf.read()
                c_txt = ""
                if os.path.exists(cfg_p):
                    with open(cfg_p, "r", encoding="utf-8", errors="replace") as cf:
                        c_txt = cf.read()
                sig = f"{c_txt}||{r_txt}"
                if last_sig is not None and sig != last_sig:
                    with _LOBBY_LOCK:
                        _LOBBY_VERSION += 1
                    _broadcast_lobby_session_update()
                last_sig = sig
            except Exception:
                pass

    t = threading.Thread(target=_watch, daemon=True)
    t.start()


def _try_serve_static_asset(raw_url):
    if not raw_url:
        return None
    clean_path = raw_url.split('?')[0].strip()
    lower = clean_path.lower()
    assets_dir = _get_assets_directory()
    base_dir = os.path.dirname(os.path.abspath(__file__))

    if lower == "/current_match.json" or lower.endswith("/current_match.json"):
        for candidate in [
            os.path.join(assets_dir, "current_match.json") if assets_dir else "",
            os.path.join(base_dir, "current_match.json"),
        ]:
            if candidate and os.path.isfile(candidate):
                try:
                    with open(candidate, 'rb') as f:
                        return f.read(), "application/json; charset=utf-8"
                except Exception:
                    pass
        return b'{"status":"IDLE"}', "application/json; charset=utf-8"

    if not assets_dir:
        return None

    file_name = None
    if lower in ("/overlay", "/stream_overlay.html") or lower.endswith("/stream_overlay.html"):
        file_name = "stream_overlay.html"
    elif lower == "/index.html" or lower.endswith("/index.html"):
        file_name = "index.html"
    elif (
        lower.startswith("/corehunterstudio_assets/")
        or lower.startswith("/portraits/")
        or lower.endswith(".png")
        or lower.endswith(".jpg")
        or lower.endswith(".jpeg")
        or lower.endswith(".dds")
    ):
        rel = clean_path.lstrip("/")
        if rel.lower().startswith("corehunterstudio_assets/"):
            rel = rel[len("corehunterstudio_assets/"):]
        elif rel.lower().startswith("portraits/"):
            rel = rel[len("portraits/"):]
        if ".." not in rel:
            file_name = os.path.basename(rel)

    if not file_name:
        return None

    full_path = os.path.join(assets_dir, file_name)
    if not os.path.isfile(full_path):
        return None

    ext = os.path.splitext(full_path)[1].lower()
    mime_map = {
        ".html": "text/html; charset=utf-8",
        ".json": "application/json; charset=utf-8",
        ".png": "image/png",
        ".jpg": "image/jpeg",
        ".jpeg": "image/jpeg",
        ".css": "text/css; charset=utf-8",
        ".js": "application/javascript; charset=utf-8",
    }
    content_type = mime_map.get(ext, "application/octet-stream")
    try:
        with open(full_path, 'rb') as f:
            return f.read(), content_type
    except Exception:
        return None


def _parse_gid(raw_url):
    gid = "0"
    if not raw_url:
        return gid
    m = re.search(r'[?&]gid=([^&\s]+)', raw_url, re.IGNORECASE)
    if m:
        raw_gid = m.group(1).strip()
        try:
            gid = str(int(round(float(raw_gid))))
        except ValueError:
            gid = raw_gid
    return gid


def _get_live_config_sheet(raw_url):
    gid = _parse_gid(raw_url)
    file_name = _GID_TO_SHEET_FILE.get(gid, "Index.csv")
    sheets_dir = _get_live_config_sheets_directory()
    if sheets_dir:
        full_path = os.path.join(sheets_dir, file_name)
        if os.path.exists(full_path):
            try:
                with open(full_path, 'r', encoding='utf-8', errors='replace') as f:
                    return f.read()
            except Exception:
                pass
    if gid == "0":
        return "p,GID\r\nIndex,0\r\nFeatures,1749923926\r\n"
    critical_features = [
        "UI.PlayerStatusBarV2", "UI.PlayerOverheadV2", "HUD.Enabled", "HUD.VerticalHealthbar",
        "HUD.Items", "HUD.StatusEffects", "HUD.AttributeList", "HUD.TeamIndicators",
        "UI.HUDPlayerMeters", "UI.HUDPlayerMetersSafetyReset", "UI.ArenaStatusV2",
        "UI.EscapeMenuv2", "UI.AnalogCursor", "Augments", "Cheats",
        "AllowClassSwaps", "LowHealthIndicationSound", "LowHealthOverlay",
    ]
    lines = [",bEnabled"] + [f"{c},True" for c in critical_features]
    return "\r\n".join(lines) + "\r\n"


def log_request(method, path, status, matched_fallback, latency_ms):
    try:
        entry = {
            'timestamp': datetime.datetime.now(datetime.timezone.utc).isoformat().replace('+00:00', 'Z'),
            'method': method,
            'path': path,
            'status': status,
            'latency_ms': latency_ms,
            'matched_fallback': matched_fallback
        }
        with LOG_LOCK:
            with open(LOG_FILE, 'a', encoding='utf-8') as f:
                f.write(json.dumps(entry) + '\n')
    except Exception:
        pass


class AccelByteMockHandler(http.server.BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        try:
            self.connection.settimeout(REQUEST_TIMEOUT)
        except Exception:
            pass

    def send_response(self, code, message=None):
        self._last_status = code
        super().send_response(code, message)

    def log_message(self, format, *args):
        print(f"[{self.command}] {self.path} - {format % args}", flush=True)

    def _send_json(self, data, status=200):
        raw = data.encode('utf-8') if isinstance(data, str) else json.dumps(data).encode('utf-8')
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Content-Length', str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_OPTIONS(self):
        self.send_response(200)
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, PUT, PATCH, DELETE, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', '*')
        self.end_headers()

    def do_GET(self):
        self.handle_endpoint('GET')

    def do_POST(self):
        self.handle_endpoint('POST')

    def do_PUT(self):
        self.handle_endpoint('PUT')

    def do_PATCH(self):
        self.handle_endpoint('PATCH')

    def do_DELETE(self):
        self.handle_endpoint('DELETE')

    def handle_endpoint(self, method):
        started = time.time()
        self._last_status = None
        matched_fallback = False
        try:
            try:
                content_len = int(self.headers.get('Content-Length', 0))
            except (ValueError, TypeError):
                content_len = 0
            content_len = max(0, content_len)
            body = self.rfile.read(content_len).decode('utf-8', errors='ignore') if content_len > 0 else ""
            print(f"{method} {self.path}\nBody: len={len(body)}", flush=True)

            path = self.path
            lower_path = path.lower()
            save_dir = _get_save_directory()

            # 0. WebSocket upgrade for /lobby
            if method == 'GET' and 'lobby' in lower_path and self.headers.get('Upgrade', '').lower() == 'websocket':
                ws_key = self.headers.get('Sec-WebSocket-Key', '')
                if ws_key:
                    accept = base64.b64encode(hashlib.sha1((ws_key + _WS_MAGIC).encode('utf-8')).digest()).decode('utf-8')
                    resp_hdr = (
                        "HTTP/1.1 101 Switching Protocols\r\n"
                        "Upgrade: websocket\r\n"
                        "Connection: Upgrade\r\n"
                        f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
                    )
                    self._last_status = 101
                    self.connection.sendall(resp_hdr.encode('utf-8'))
                    connect_notif = (
                        "type: connectNotif\n"
                        "loginType: NewRegister\n"
                        "reconnectFromCode: 5000\n"
                        "lobbySessionID: 00000000000000000000000000000004\n"
                    )
                    self.connection.sendall(_ws_encode_frame(connect_notif.encode('utf-8'), opcode=0x1))
                    with _WS_LOCK:
                        _ACTIVE_WS_CLIENTS.append(self.connection)
                    self.connection.settimeout(60.0)
                    try:
                        while True:
                            opcode, payload = _ws_read_frame(self.connection)
                            if opcode is None or opcode == 0x8:
                                break
                            if opcode == 0x9:
                                self.connection.sendall(_ws_encode_frame(payload or b"", opcode=0xA))
                    except Exception:
                        pass
                    finally:
                        with _WS_LOCK:
                            if self.connection in _ACTIVE_WS_CLIENTS:
                                _ACTIVE_WS_CLIENTS.remove(self.connection)
                    return

            # 0b. Static assets & overlay (GET)
            if method == 'GET':
                static_res = _try_serve_static_asset(path)
                if static_res is not None:
                    content_bytes, content_type = static_res
                    self.send_response(200)
                    self.send_header('Content-Type', content_type)
                    self.send_header('Access-Control-Allow-Origin', '*')
                    self.send_header('Content-Length', str(len(content_bytes)))
                    self.end_headers()
                    self.wfile.write(content_bytes)
                    return

            # 1. Favicon & SLiMECORE Mock Health Probe
            clean_qpath = lower_path.split('?')[0]
            if clean_qpath == '/slimecore/healthz':
                _, _, peers, st = _get_online_sync_peers_and_names()
                self._send_json({
                    "ok": True,
                    "service": "slimecore_mock_accelbyte",
                    "port": PORT,
                    "room": st["room"],
                    "syncEnabled": st["enabled"],
                    "peerCount": len(peers),
                })
                return
            if clean_qpath == '/favicon.ico':
                self.send_response(200)
                self.send_header('Content-Type', 'image/x-icon')
                self.send_header('Access-Control-Allow-Origin', '*')
                self.send_header('Content-Length', '0')
                self.end_headers()
                return

            # 2. Time
            if 'misc/time' in lower_path or lower_path.endswith('/time') or 'time?' in lower_path:
                data = {"currentTime": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"}
                self._send_json(data)
                return

            # 3. LiveConfig CSV sheets
            if 'spreadsheets/' in lower_path or '/export?' in lower_path:
                csv_text = _get_live_config_sheet(path)
                raw = csv_text.encode('utf-8')
                self.send_response(200)
                self.send_header('Content-Type', 'text/csv')
                self.send_header('Access-Control-Allow-Origin', '*')
                self.send_header('Content-Length', str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)
                return

            if 'liveconfig' in lower_path:
                csv_path = os.path.join(os.path.dirname(__file__), 'GASShooter', 'Config', 'DefaultLiveConfigCache.ini')
                features = [
                    "UI.PlayerStatusBarV2", "UI.PlayerOverheadV2", "HUD.Enabled", "HUD.Items",
                    "HUD.StatusEffects", "HUD.AttributeList", "HUD.TeamIndicators",
                    "UI.HUDPlayerMeters", "UI.HUDPlayerMetersSafetyReset", "UI.ArenaStatusV2",
                    "UI.EscapeMenuv2", "Augments", "Cheats", "AllowClassSwaps"
                ]
                if os.path.exists(csv_path):
                    try:
                        with open(csv_path, 'r', encoding='utf-8', errors='replace') as cf:
                            m = re.findall(r'\("([^"]+)",\s*\(bEnabled=True\)\)', cf.read())
                            features = list(dict.fromkeys(features + m))
                    except Exception:
                        pass
                csv_body = "Feature,Enabled\r\n" + "\r\n".join(f"{feat},True" for feat in features) + "\r\n"
                raw = csv_body.encode('utf-8')
                self.send_response(200)
                self.send_header('Content-Type', 'text/csv')
                self.send_header('Access-Control-Allow-Origin', '*')
                self.send_header('Content-Length', str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)
                return

            # 4. QoS
            if 'ams-qosm' in lower_path or 'qos' in lower_path:
                self._send_json({
                    "servers": [{
                        "alias": "local",
                        "region": "us-east-1",
                        "ip": "127.0.0.1",
                        "port": 7777,
                        "last_update": "2026-10-25T00:00:00Z",
                        "status": "ACTIVE"
                    }]
                })
                return

            # 5. Game Telemetry & Logout (explicit handlers)
            if 'game-telemetry' in lower_path or '/telemetry' in lower_path:
                self._send_json({"status": "success", "code": 0})
                return

            if '/logout' in lower_path:
                self._send_json({"status": "success", "code": 0})
                return

            # 6. CloudSave (MUST precede oauth/token so records/unread-tokens routes here)
            if 'cloudsave' in lower_path or '/records/' in lower_path or 'record' in lower_path:
                record_key = "default"
                rec_idx = path.find("/records/")
                if rec_idx >= 0:
                    record_key = path[rec_idx + len("/records/"):].split('?')[0].strip('/')
                if not record_key:
                    record_key = "default"
                record_key = re.sub(r'[^a-zA-Z0-9_\-\.]', '_', record_key)
                record_file = os.path.join(save_dir, f"CloudSave_{record_key}.json")

                if method in ('POST', 'PUT') and body.strip():
                    try:
                        with open(record_file, 'w', encoding='utf-8') as f:
                            f.write(body)
                    except Exception:
                        pass
                    try:
                        val_obj = json.loads(body) if body.strip().startswith('{') else {}
                    except Exception:
                        val_obj = {}
                    self._send_json({
                        "key": record_key,
                        "namespace": "genpop",
                        "userId": "00000000000000000000000000000001",
                        "user_id": "00000000000000000000000000000001",
                        "is_public": True,
                        "created_at": "2026-10-25T00:00:00.000Z",
                        "updated_at": "2026-10-25T00:00:00.000Z",
                        "set_by": "CLIENT",
                        "value": val_obj
                    })
                else:
                    val_obj = {}
                    if os.path.exists(record_file):
                        try:
                            with open(record_file, 'r', encoding='utf-8', errors='replace') as f:
                                saved = f.read().strip()
                            if saved.startswith('{'):
                                val_obj = json.loads(saved)
                        except Exception:
                            val_obj = {}
                    entry = {
                        "key": record_key,
                        "namespace": "genpop",
                        "userId": "00000000000000000000000000000001",
                        "user_id": "00000000000000000000000000000001",
                        "is_public": True,
                        "created_at": "2026-10-25T00:00:00.000Z",
                        "updated_at": "2026-10-25T00:00:00.000Z",
                        "set_by": "CLIENT",
                        "value": val_obj
                    }
                    self._send_json({**entry, "data": [entry]})
                return

            # 7. OAuth / Token
            if 'oauth' in lower_path or 'token' in lower_path:
                p_name, _, _, _ = _get_online_sync_peers_and_names()
                self._send_json({
                    "access_token": "mock_offline_access_token_abc123",
                    "refresh_token": "mock_offline_refresh_token_abc123",
                    "token_type": "Bearer",
                    "expires_in": 864000,
                    "refresh_expires_in": 864000,
                    "user_id": "00000000000000000000000000000001",
                    "userId": "00000000000000000000000000000001",
                    "display_name": p_name,
                    "displayName": p_name,
                    "namespace": "genpop",
                    "is_operator": True,
                    "roles": ["admin"],
                    "permissions": [],
                    "bans": []
                })
                return

            # 8. Entitlements (MUST precede users/me)
            if 'entitlement' in lower_path:
                self._send_json({"data": _HERO_ENTITLEMENTS, "total": len(_HERO_ENTITLEMENTS)})
                return

            # 9. Profiles & customAttributes (MUST precede generic attributes & users/me)
            if 'profiles' in lower_path:
                prof_file = os.path.join(save_dir, "Profile_CustomAttributes.json")
                if method == 'PUT' and 'customattributes' in lower_path and body.strip():
                    try:
                        with open(prof_file, 'w', encoding='utf-8') as f:
                            f.write(body)
                    except Exception:
                        pass
                    self._send_json(body if body.strip().startswith('{') else {"customAttributes": {}})
                elif 'customattributes' in lower_path:
                    custom_attr = "{}"
                    if os.path.exists(prof_file):
                        try:
                            with open(prof_file, 'r', encoding='utf-8', errors='replace') as f:
                                custom_attr = f.read().strip() or "{}"
                        except Exception:
                            custom_attr = "{}"
                    self._send_json(custom_attr if custom_attr.startswith('{') else {"customAttributes": {}})
                else:
                    custom_obj = {}
                    if os.path.exists(prof_file):
                        try:
                            with open(prof_file, 'r', encoding='utf-8', errors='replace') as f:
                                saved = f.read().strip()
                            if saved.startswith('{'):
                                custom_obj = json.loads(saved)
                        except Exception:
                            custom_obj = {}
                    p_name, _, peers, _ = _get_online_sync_peers_and_names()
                    profiles = [{
                        "userId": "00000000000000000000000000000001",
                        "namespace": "genpop",
                        "language": "en",
                        "publicId": "CORE01",
                        "userStatus": "ONLINE",
                        "displayName": p_name,
                        "customAttributes": custom_obj
                    }]
                    for idx, rp in enumerate(peers, start=2):
                        profiles.append({
                            "userId": rp["userId"],
                            "namespace": "genpop",
                            "language": "en",
                            "publicId": f"CORE{idx:02d}",
                            "userStatus": "ONLINE",
                            "displayName": rp["displayName"],
                            "customAttributes": {}
                        })
                    self._send_json(profiles)
                return

            # 10. User / Session Attributes (MUST precede session & users/me)
            if '/attributes' in lower_path or lower_path.endswith('attributes'):
                self._send_json({"attributes": {}, "data": [], "total": 0})
                return

            # 11. Parties (MUST precede session)
            if 'party' in lower_path or 'parties' in lower_path:
                if method == 'GET' and 'users/me/parties' in lower_path:
                    self._send_json({"data": []})
                else:
                    self._send_json({
                        "id": "00000000000000000000000000000003",
                        "namespace": "genpop",
                        "status": "ACTIVE",
                        "leaderID": "00000000000000000000000000000001",
                        "members": [{"id": "00000000000000000000000000000001", "status": "JOINED"}],
                        "data": []
                    })
                return

            # 12. Game Sessions
            if 'session' in lower_path or 'gamesession' in lower_path:
                global _LAST_PATCHED_TEAMS, _LOBBY_VERSION
                clean_sess_path = lower_path.split('?')[0].rstrip('/')
                if method == 'GET' and 'users/me/gamesessions' in lower_path:
                    self._send_json({"data": []})
                elif method == 'POST' and clean_sess_path.endswith('/gamesessions'):
                    st = _get_online_sync_status()
                    if st["enabled"]:
                        self._send_json({"data": [_build_dynamic_lobby_session_obj()], "paging": {}})
                    else:
                        self._send_json({"data": [], "paging": {}})
                else:
                    body_lower = body.lower()
                    cfg_name = ""
                    try:
                        parsed_body = json.loads(body) if body.strip().startswith('{') else {}
                        cfg_name = str(parsed_body.get("configurationName", "")).lower()
                    except Exception:
                        parsed_body = {}
                    is_lobby_session = ('lobby' in cfg_name) or ('00000000000000000000000000000006' in lower_path)
                    ds_server = {
                        "ip": "127.0.0.1",
                        "port": 7777,
                        "status": "READY",
                        "namespace": "genpop",
                        "session_id": "00000000000000000000000000000002",
                        "protocol": "UDP",
                        "deployment": "local",
                        "region": "us-east-1",
                        "pod_name": "local-slimecore-ds",
                        "is_override_game_version": False
                    }
                    if is_lobby_session:
                        if method == 'POST' and not clean_sess_path.endswith('/join'):
                            with _LOBBY_LOCK:
                                _LAST_PATCHED_TEAMS = None
                                _LOBBY_VERSION = 1
                        elif method == 'PATCH' and isinstance(parsed_body, dict) and isinstance(parsed_body.get("teams"), list):
                            with _LOBBY_LOCK:
                                _LAST_PATCHED_TEAMS = parsed_body["teams"]
                                _LOBBY_VERSION += 1
                            _broadcast_lobby_session_update()
                        self._send_json(_build_dynamic_lobby_session_obj())
                    else:
                        _, _, gs_peers, gs_st = _get_online_sync_peers_and_names()
                        gs_leader_id = "00000000000000000000000000000001"
                        if gs_st["enabled"] and not gs_st["is_host"]:
                            for gp in gs_peers:
                                if gp["isHost"]:
                                    gs_leader_id = gp["userId"]
                                    break
                        if method == 'POST' and clean_sess_path.endswith('/gamesession'):
                            map_path = "/Game/Maps/Assault/Meta_Assault_AI"
                            if "shooting" in body_lower:
                                map_path = "/Game/Maps/SET_Training/ShootingRange/ShootingRange_P"
                            elif "3lane" in body_lower:
                                map_path = "/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map"
                            elif "siege_ai" in body_lower:
                                map_path = "/Game/Maps/Modes/Meta_MTRB_Siege_AI"
                            try:
                                trigger_file = os.path.join(save_dir, "pending_match_travel.txt")
                                with open(trigger_file, 'w', encoding='utf-8') as tf:
                                    tf.write(map_path)
                                # Only Host (or offline solo) broadcasts room-wide travel trigger
                                if (not gs_st["enabled"]) or gs_st["is_host"]:
                                    sync_dir = os.path.join(os.path.dirname(save_dir), "OnlineSync")
                                    os.makedirs(sync_dir, exist_ok=True)
                                    with open(os.path.join(sync_dir, "outgoing_travel.txt"), 'w', encoding='utf-8') as otf:
                                        otf.write(map_path)
                                    print(f"[LobbyPlay] Triggered local + room match travel -> {map_path}", flush=True)
                                else:
                                    print(f"[LobbyPlay] Triggered local joiner travel -> {map_path}", flush=True)
                            except Exception as e:
                                print(f"[LobbyPlay] Failed to write travel trigger: {e}", flush=True)
                        # Keep DS status PREPARING so Unreal does not attempt ClientTravel to non-existent 127.0.0.1:7777
                        # (SLiMECORE_LobbyPlay handles local map travel cleanly without 'Server connection timed out')
                        ds_info = {
                            "RequestedAt": "2026-10-25T00:00:00Z",
                            "Status": "PREPARING",
                            "StatusV2": "PREPARING"
                        }
                        sess_version = 1 if method == 'POST' else 2
                        gs_members = [{"id": "00000000000000000000000000000001", "status": "JOINED", "statusV2": "JOINED"}]
                        for gp in gs_peers:
                            gs_members.append({"id": gp["userId"], "status": "JOINED", "statusV2": "JOINED"})
                        self._send_json({
                            "id": "00000000000000000000000000000002",
                            "namespace": "genpop",
                            "isActive": True,
                            "version": sess_version,
                            "status": "ACTIVE",
                            "statusV2": "ACTIVE",
                            "server": ds_server,
                            "DSInformation": ds_info,
                            "leaderID": gs_leader_id,
                            "members": gs_members,
                            "configuration": {
                                "name": "DefaultGameSession",
                                "type": "DS",
                                "minPlayers": 1,
                                "maxPlayers": 6,
                                "joinability": "OPEN",
                                "inviteTimeout": 60,
                                "inactiveTimeout": 600
                            },
                            "teams": [{"parties": [{"partyID": "00000000000000000000000000000003", "userIDs": ["00000000000000000000000000000001"]}], "userIDs": ["00000000000000000000000000000001"]}],
                            "data": []
                        })
                return

            # 13. Lobby
            if 'lobby' in lower_path:
                if 'messages' in lower_path:
                    self._send_json([])
                else:
                    self._send_json({"status": "success", "code": 0, "data": {"id": "00000000000000000000000000000004"}})
                return

            # 14. Users/me (tightened)
            if (
                'users/me' in lower_path
                and 'attributes' not in lower_path
                and 'profiles' not in lower_path
                and 'entitlement' not in lower_path
                and 'parties' not in lower_path
                and 'gamesessions' not in lower_path
                and method == 'GET'
            ):
                p_name, _, _, _ = _get_online_sync_peers_and_names()
                self._send_json({
                    "userId": "00000000000000000000000000000001",
                    "displayName": p_name,
                    "namespace": "genpop",
                    "emailAddress": "player@offline.local",
                    "authType": "DEVICEID",
                    "country": "US",
                    "dateOfBirth": "2000-01-01",
                    "roles": ["admin"],
                    "permissions": [],
                    "bans": [],
                    "authenticators": [],
                    "crossPlayEnabled": False,
                    "completedTutorial": True,
                    "bHasCompletedTutorial": True,
                    "ndaSigned": True
                })
                return

            # 15. Legal / NDA
            if 'legal' in lower_path or 'agreement' in lower_path or 'document' in lower_path or 'nda' in lower_path:
                self._send_json({
                    "isSigned": True,
                    "signed": True,
                    "agreements": [{"id": "nda", "isSigned": True, "signed": True}]
                })
                return

            # 16. Platforms
            if 'platforms' in lower_path:
                local_name, local_tag, peers, _ = _get_online_sync_peers_and_names()
                data_list = [{
                    "userId": "00000000000000000000000000000001",
                    "displayName": local_name,
                    "uniqueDisplayName": f"{local_name}#{local_tag}",
                    "username": local_name,
                    "platformId": "steam",
                    "platformName": "steam",
                    "platformUserId": "76561198000000001",
                    "platformDisplayName": local_name,
                    "platformInfos": [{
                        "platformName": "steam",
                        "platformId": "steam",
                        "platformUserId": "76561198000000001",
                        "platformDisplayName": local_name,
                        "linkedAt": "2026-10-25T00:00:00Z",
                    }],
                }]
                user_ids = {
                    "00000000000000000000000000000001": {
                        "justice": "00000000000000000000000000000001",
                        "steam": "76561198000000001",
                    }
                }
                for idx, rp in enumerate(peers, start=2):
                    steam_id = f"765611980000000{idx:02d}"
                    p_disp = rp["displayName"]
                    data_list.append({
                        "userId": rp["userId"],
                        "displayName": p_disp,
                        "uniqueDisplayName": f"{rp['rawName']}#{rp['tag']}",
                        "username": p_disp,
                        "platformId": "steam",
                        "platformName": "steam",
                        "platformUserId": steam_id,
                        "platformDisplayName": p_disp,
                        "platformInfos": [{
                            "platformName": "steam",
                            "platformId": "steam",
                            "platformUserId": steam_id,
                            "platformDisplayName": p_disp,
                            "linkedAt": "2026-10-25T00:00:00Z",
                        }],
                    })
                    user_ids[rp["userId"]] = {
                        "justice": rp["userId"],
                        "steam": steam_id,
                    }
                self._send_json({"data": data_list, "userIds": user_ids})
                return

            # 17. UGC / Hero Builds
            if 'ugc' in lower_path or 'contents' in lower_path or 'customgame' in lower_path or 'build' in lower_path:
                build_file = os.path.join(save_dir, "HeroBuilds.json")
                if method in ('POST', 'PUT') and body.strip():
                    try:
                        with open(build_file, 'w', encoding='utf-8') as f:
                            f.write(body)
                    except Exception:
                        pass
                    self._send_json({"id": "mock_build_123", "status": "SUCCESS", "data": []})
                else:
                    resp_str = None
                    if os.path.exists(build_file):
                        try:
                            with open(build_file, 'r', encoding='utf-8', errors='replace') as f:
                                saved = f.read().strip()
                            if saved.startswith('{'):
                                resp_str = saved if '"data"' in saved else '{"data":[' + saved + '],"total":1}'
                        except Exception:
                            pass
                    self._send_json(resp_str if resp_str else {"data": [], "total": 0})
                return

            # 18. Cosmetics
            if 'cosmetic' in lower_path:
                cos_file = os.path.join(save_dir, "Cosmetics_Loadout.json")
                if method in ('POST', 'PUT', 'PATCH') and body.strip():
                    try:
                        with open(cos_file, 'w', encoding='utf-8') as f:
                            f.write(body)
                    except Exception:
                        pass
                    self._send_json(body if body.strip().startswith('{') else {"status": "success"})
                else:
                    resp_str = None
                    if os.path.exists(cos_file):
                        try:
                            with open(cos_file, 'r', encoding='utf-8', errors='replace') as f:
                                saved = f.read().strip()
                            if saved.startswith('{'):
                                resp_str = saved
                        except Exception:
                            pass
                    self._send_json(resp_str if resp_str else {
                        "userId": "00000000000000000000000000000001",
                        "equipped": {},
                        "owned": [],
                        "data": [],
                        "total": 0
                    })
                return

            # 19. Achievements
            if 'achievement' in lower_path:
                ach_file = os.path.join(save_dir, "Achievements.json")
                if method in ('POST', 'PUT') and body.strip():
                    try:
                        with open(ach_file, 'w', encoding='utf-8') as f:
                            f.write(body)
                    except Exception:
                        pass
                    self._send_json({"status": "success", "data": []})
                else:
                    self._send_json({"data": [], "paging": {}, "total": 0})
                return

            # 20. Friends / Presence
            if 'friend' in lower_path or 'presence' in lower_path:
                self._send_json({
                    "friendsId": [],
                    "data": [],
                    "total": 0,
                    "availability": "online",
                    "activity": "Offline Mode"
                })
                return

            # 21. Challenges
            if 'challenge' in lower_path:
                self._send_json({"data": [], "total": 0})
                return

            # 22. Inventory
            if 'inventor' in lower_path:
                self._send_json({"data": [], "total": 0})
                return

            # 23. Wallet / Currency
            if 'wallet' in lower_path or 'currenc' in lower_path:
                wallet_file = os.path.join(save_dir, "Wallet.json")
                resp_str = None
                if os.path.exists(wallet_file):
                    try:
                        with open(wallet_file, 'r', encoding='utf-8', errors='replace') as f:
                            saved = f.read().strip()
                        if saved.startswith('{'):
                            resp_str = saved
                    except Exception:
                        pass
                if not resp_str:
                    default_wallet = {
                        "data": [
                            {"balance": 999999, "currencyCode": "USB", "currencySymbol": "$"},
                            {"balance": 999999, "currencyCode": "FLOPPY", "currencySymbol": "$"}
                        ],
                        "balance": 999999,
                        "currencyCode": "USB",
                        "currencySymbol": "$"
                    }
                    resp_str = json.dumps(default_wallet)
                    try:
                        with open(wallet_file, 'w', encoding='utf-8') as f:
                            f.write(resp_str)
                    except Exception:
                        pass
                self._send_json(resp_str)
                return

            # 24. Season Pass
            if 'season' in lower_path:
                self._send_json({
                    "id": "season1",
                    "name": "Season 1",
                    "tier": 1,
                    "exp": 0,
                    "requiredExp": 1000,
                    "status": "ACTIVE",
                    "data": []
                })
                return

            # 25. Matchmaking
            if 'matchmaking' in lower_path or 'match2' in lower_path:
                self._send_json({
                    "matchTicketID": "00000000000000000000000000000005",
                    "ticketId": "00000000000000000000000000000005",
                    "matchId": "00000000000000000000000000000002",
                    "queueTime": 1,
                    "status": "MATCHED",
                    "server": {"ip": "127.0.0.1", "port": 7777}
                })
                return

            # 26. Stats / Leaderboard / Social
            if 'stat' in lower_path or 'leaderboard' in lower_path or 'social' in lower_path:
                stats_file = os.path.join(save_dir, "PlayerStats.json")
                if method in ('POST', 'PUT') and body.strip():
                    try:
                        with open(stats_file, 'w', encoding='utf-8') as f:
                            f.write(body)
                    except Exception:
                        pass
                    self._send_json({"status": "success", "data": [], "total": 0})
                else:
                    self._send_json({
                        "data": [{
                            "statCode": "mmr",
                            "value": 1200,
                            "userId": "00000000000000000000000000000001",
                            "namespace": "genpop"
                        }],
                        "paging": {},
                        "total": 1
                    })
                return

            # Fallback
            matched_fallback = True
            self._send_json({
                "status": "success",
                "code": 0,
                "data": [],
                "total": 0,
                "userId": "00000000000000000000000000000001",
                "user_id": "00000000000000000000000000000001",
                "key": "default",
                "namespace": "genpop",
                "is_public": True,
                "created_at": "2026-10-25T00:00:00.000Z",
                "updated_at": "2026-10-25T00:00:00.000Z",
                "set_by": "CLIENT",
                "value": {}
            })
            return

        finally:
            try:
                latency_ms = int((time.time() - started) * 1000)
                status = self._last_status if self._last_status is not None else 500
                log_request(method, self.path, status, matched_fallback, latency_ms)
            except Exception:
                pass


if __name__ == '__main__':
    for idx, arg in enumerate(sys.argv[1:]):
        if arg == '--port' and idx + 2 <= len(sys.argv) - 1:
            try:
                PORT = int(sys.argv[idx + 2])
            except ValueError:
                pass
        elif arg.startswith('--port='):
            try:
                PORT = int(arg.split('=', 1)[1])
            except ValueError:
                pass

    _start_lobby_roster_watcher()

    class ThreadingTCPServer(socketserver.ThreadingTCPServer):
        allow_reuse_address = True
        daemon_threads = True

    with ThreadingTCPServer(("127.0.0.1", PORT), AccelByteMockHandler) as httpd:
        print(f"Mock AccelByte Server listening on http://127.0.0.1:{PORT}...", flush=True)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            print("\nShutting down.")
