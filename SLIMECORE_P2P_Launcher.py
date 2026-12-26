#!/usr/bin/env python3
"""
SLIMECORE_P2P_Launcher.py
Double-Click Black-Box P2P Launcher for SLiMECORE (zero binary recompilation).

Prompts for:
1. Player Display Name (sanitized, saved as default, collision-safe with unique 10-hex peerId)
2. Role (Host or Join)
3. Host Identity / Target (AUTO room discovery or direct IP:7779 / Host tag)
4. Special Room Code (trimmed + UPPERCASED, e.g. SLIMECITY)

Boots directly into /Game/Maps/SET_MainMenu/MainMenu with zero early team/rule locks.
"""

import argparse
import json
import os
import random
import re
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

try:
    import tkinter as tk
    from tkinter import ttk, messagebox
    HAS_TK = True
except Exception:
    HAS_TK = False


_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if os.path.isdir(os.path.join(_SCRIPT_DIR, "GASShooter")):
    GAME_ROOT = _SCRIPT_DIR
elif os.path.isdir(os.path.join(_SCRIPT_DIR, "SLIMECORE Playtest", "GASShooter")):
    GAME_ROOT = os.path.join(_SCRIPT_DIR, "SLIMECORE Playtest")
else:
    GAME_ROOT = _SCRIPT_DIR

BINARIES_DIR = os.path.join(GAME_ROOT, "GASShooter", "Binaries", "Win64")
EXE_PATH = os.path.join(BINARIES_DIR, "GASShooterClient-Win64-Test.exe")
CONFIG_PATH = os.path.join(GAME_ROOT, "GASShooter", "Config", "DefaultEngine.ini")
SAVED_DIR = os.path.join(GAME_ROOT, "GASShooter", "Saved")
SAVE_GAMES_DIR = os.path.join(SAVED_DIR, "SaveGames")
SYNC_DIR = os.path.join(SAVED_DIR, "OnlineSync")
PROFILE_PATH = os.path.join(SAVE_GAMES_DIR, "p2p_profile.json")
PLAYER_NAME_PATH = os.path.join(SAVE_GAMES_DIR, "PlayerName.txt")
VERSION_FILE_PATH = os.path.join(SAVE_GAMES_DIR, "addon_version.txt")
UPDATER_PS1 = os.path.join(GAME_ROOT, "SteamPatch", "Update_SLiMECORE_Addon.ps1")
MOCK_BACKEND_PY = os.path.join(GAME_ROOT, "mock_accelbyte.py")
BRIDGE_PY = os.path.join(GAME_ROOT, "SLiMECORE_P2P_Bridge.py")


def get_installed_build_tag() -> str:
    for cand in (
        VERSION_FILE_PATH,
        os.path.join(_SCRIPT_DIR, "GASShooter", "Saved", "SaveGames", "addon_version.txt"),
    ):
        if os.path.exists(cand):
            try:
                line = open(cand, "r", encoding="utf-8", errors="ignore").readline().strip()
                if len(line) >= 7:
                    return line[:7]
            except Exception:
                pass
    return "local"

MOCK_PORT = 8088
DIRECT_UDP_PORT = 7779


def sanitize_display_name(raw: str, fallback: str = "CoreHunter") -> str:
    if not raw:
        return fallback
    cleaned = re.sub(r"[^A-Za-z0-9 _.\-]", "", str(raw)).strip()
    cleaned = re.sub(r"\s+", " ", cleaned)[:20].strip()
    return cleaned if cleaned else fallback


def normalize_room_code(raw: str, fallback: str = "SLIMECITY") -> str:
    if not raw:
        return fallback
    cleaned = re.sub(r"[^A-Za-z0-9_\-]", "", str(raw).strip()).upper()[:32]
    return cleaned if cleaned else fallback


def sanitize_host_target(raw: str) -> str:
    if not raw:
        return "AUTO"
    cleaned = re.sub(r"[^A-Za-z0-9_.\-:#]", "", str(raw).strip())[:64]
    if not cleaned or cleaned.upper() == "AUTO":
        return "AUTO"
    return cleaned


def get_local_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def load_profile() -> dict:
    os.makedirs(SAVE_GAMES_DIR, exist_ok=True)
    default_name = ""
    if os.path.exists(PLAYER_NAME_PATH):
        try:
            default_name = open(PLAYER_NAME_PATH, "r", encoding="utf-8", errors="ignore").read().strip()
        except Exception:
            pass
    if not default_name:
        default_name = os.environ.get("USERNAME", "CoreHunter")

    cur_machine = socket.gethostname().strip().upper()
    prof = {
        "machine_id": cur_machine,
        "display_name": sanitize_display_name(default_name, "CoreHunter"),
        "peer_id": uuid.uuid4().hex[:10],
        "role": "host",
        "host_target": "AUTO",
        "room_code": "SLIMECITY",
        "windowed": True,
        "resolution": "1920x1080",
    }
    if os.path.exists(PROFILE_PATH):
        try:
            loaded = json.loads(open(PROFILE_PATH, "r", encoding="utf-8").read())
            if isinstance(loaded, dict):
                saved_machine = str(loaded.get("machine_id", "")).strip().upper()
                same_machine = bool(saved_machine and saved_machine == cur_machine)
                if loaded.get("room_code"):
                    prof["room_code"] = normalize_room_code(loaded["room_code"])
                if isinstance(loaded.get("windowed"), bool):
                    prof["windowed"] = loaded["windowed"]
                if isinstance(loaded.get("resolution"), str) and "x" in loaded["resolution"]:
                    prof["resolution"] = loaded["resolution"]
                if same_machine:
                    if loaded.get("display_name"):
                        prof["display_name"] = sanitize_display_name(loaded["display_name"], prof["display_name"])
                    raw_pid = re.sub(r"[^0-9a-fA-F]", "", str(loaded.get("peer_id", ""))).lower()
                    if len(raw_pid) >= 10:
                        prof["peer_id"] = raw_pid[:10]
                    if str(loaded.get("role", "")).lower() in ("host", "join"):
                        prof["role"] = str(loaded["role"]).lower()
                    if loaded.get("host_target"):
                        prof["host_target"] = sanitize_host_target(loaded["host_target"])
                else:
                    # Copied folder onto a new PC -> mint fresh peerId & default to JOIN + PC's local username!
                    prof["display_name"] = sanitize_display_name(os.environ.get("USERNAME", "CoreHunter"), "CoreHunter")
                    prof["peer_id"] = uuid.uuid4().hex[:10]
                    prof["role"] = "join"
                    prof["host_target"] = "AUTO"
        except Exception:
            pass
    return prof


def save_profile(prof: dict):
    os.makedirs(SAVE_GAMES_DIR, exist_ok=True)
    prof["machine_id"] = socket.gethostname().strip().upper()
    clean_name = sanitize_display_name(prof.get("display_name", ""), "CoreHunter")
    prof["display_name"] = clean_name
    prof["room_code"] = normalize_room_code(prof.get("room_code", "SLIMECITY"))
    prof["host_target"] = sanitize_host_target(prof.get("host_target", "AUTO"))
    with open(PROFILE_PATH, "w", encoding="utf-8") as f:
        json.dump(prof, f, indent=2)
    with open(PLAYER_NAME_PATH, "w", encoding="utf-8") as nf:
        nf.write(clean_name)


def is_pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    if os.name == "nt":
        import ctypes
        from ctypes import wintypes
        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        h = k32.OpenProcess(0x1000, False, int(pid))
        if not h:
            return False
        code = wintypes.DWORD(0)
        ok = k32.GetExitCodeProcess(h, ctypes.byref(code))
        k32.CloseHandle(h)
        return bool(ok and code.value == 259)
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def choose_session_peer_id(saved_peer_id: str) -> str:
    """
    Reuses the player's saved 10-hex peerId normally, or mints an ephemeral
    10-hex peerId if another local game instance is already active on this PC
    (allowing 2-instance single-PC testing with zero collision).
    """
    game_pid_file = os.path.join(SYNC_DIR, "game_pid.txt")
    if os.path.exists(game_pid_file):
        try:
            existing_pid = int(open(game_pid_file, "r", encoding="utf-8").read().strip() or "0")
            if is_pid_alive(existing_pid):
                return uuid.uuid4().hex[:10]
        except Exception:
            pass
    return saved_peer_id


def ensure_offline_config():
    if not os.path.exists(CONFIG_PATH):
        return
    try:
        with open(CONFIG_PATH, "r", encoding="utf-8", errors="ignore") as f:
            content = f.read()
        updated = content
        for old_host in ("https://dev.genpop.accelbyte.io", "https://prod.genpop.accelbyte.io"):
            updated = updated.replace(old_host, f"http://127.0.0.1:{MOCK_PORT}")
        for old_ws in ("wss://dev.genpop.accelbyte.io", "wss://prod.genpop.accelbyte.io"):
            updated = updated.replace(old_ws, f"ws://127.0.0.1:{MOCK_PORT}")
        updated = updated.replace("127.0.0.1:8080", f"127.0.0.1:{MOCK_PORT}")
        if updated != content:
            with open(CONFIG_PATH, "w", encoding="utf-8") as f:
                f.write(updated)
            print(f"[Config] Updated DefaultEngine.ini endpoints to 127.0.0.1:{MOCK_PORT}", flush=True)
    except Exception as exc:
        print(f"[Config] Warning updating DefaultEngine.ini: {exc}", flush=True)


def probe_mock_health(port: int = MOCK_PORT) -> bool:
    url = f"http://127.0.0.1:{port}/slimecore/healthz"
    try:
        req = urllib.request.Request(url, method="GET")
        with urllib.request.urlopen(req, timeout=0.6) as resp:
            if resp.status != 200:
                return False
            data = json.loads(resp.read().decode("utf-8", errors="ignore"))
            return isinstance(data, dict) and data.get("service") == "slimecore_mock_accelbyte"
    except Exception:
        return False


def ensure_mock_backend() -> tuple[bool, str]:
    if probe_mock_health(MOCK_PORT):
        return True, f"Verified active SLiMECORE mock backend on 127.0.0.1:{MOCK_PORT}"

    if not os.path.exists(MOCK_BACKEND_PY):
        return False, f"mock_accelbyte.py not found at {MOCK_BACKEND_PY}"

    creation_flags = 0x08000000 if os.name == "nt" else 0  # CREATE_NO_WINDOW
    try:
        subprocess.Popen(
            [sys.executable, MOCK_BACKEND_PY, "--port", str(MOCK_PORT)],
            cwd=GAME_ROOT,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            close_fds=True,
            creationflags=creation_flags,
        )
    except Exception as exc:
        return False, f"Failed to spawn mock_accelbyte.py: {exc}"

    deadline = time.time() + 6.0
    while time.time() < deadline:
        if probe_mock_health(MOCK_PORT):
            return True, f"Started mock_accelbyte.py on 127.0.0.1:{MOCK_PORT}"
        time.sleep(0.15)

    return False, (
        f"Port 127.0.0.1:{MOCK_PORT} did not answer /slimecore/healthz within 6s. "
        f"Check if another program is holding port {MOCK_PORT}."
    )


def cleanup_stale_bridges_and_triggers():
    os.makedirs(SYNC_DIR, exist_ok=True)
    os.makedirs(SAVE_GAMES_DIR, exist_ok=True)

    # Stop stale legacy SyncBridge.exe if running so it cannot overwrite sync_config.txt with TEAM=0
    if os.name == "nt":
        subprocess.run(
            ["taskkill", "/f", "/im", "SLiMECORE_SyncBridge.exe"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    # Stop previous Python bridge only if its paired game process is no longer alive
    bridge_pid_file = os.path.join(SYNC_DIR, "bridge_pid.txt")
    game_pid_file = os.path.join(SYNC_DIR, "game_pid.txt")
    active_game = False
    if os.path.exists(game_pid_file):
        try:
            gpid = int(open(game_pid_file, "r", encoding="utf-8").read().strip() or "0")
            active_game = is_pid_alive(gpid)
        except Exception:
            active_game = False

    if not active_game and os.path.exists(bridge_pid_file):
        try:
            bpid = int(open(bridge_pid_file, "r", encoding="utf-8").read().strip() or "0")
            if bpid > 0 and is_pid_alive(bpid) and os.name == "nt":
                subprocess.run(
                    ["taskkill", "/f", "/pid", str(bpid)],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
        except Exception:
            pass

    # Clear any stale travel files so launching ALWAYS lands cleanly in Main Menu
    for stale in (
        os.path.join(SAVE_GAMES_DIR, "pending_solo_boot_travel.txt"),
        os.path.join(SAVE_GAMES_DIR, "pending_match_travel.txt"),
        os.path.join(SYNC_DIR, "outgoing_travel.txt"),
    ):
        try:
            if os.path.exists(stale):
                os.remove(stale)
        except Exception:
            pass


def execute_p2p_launch(prof: dict, dry_run: bool = False) -> tuple[bool, str]:
    save_profile(prof)
    ensure_offline_config()
    cleanup_stale_bridges_and_triggers()

    ok_mock, mock_msg = ensure_mock_backend()
    if not ok_mock:
        return False, mock_msg

    if not dry_run and not os.path.exists(EXE_PATH):
        return False, f"SLiMECORE game executable not found:\n{EXE_PATH}"
    if not os.path.exists(BRIDGE_PY):
        return False, f"SLiMECORE_P2P_Bridge.py not found:\n{BRIDGE_PY}"

    peer_id = choose_session_peer_id(prof["peer_id"])
    role = "host" if str(prof.get("role", "host")).lower() == "host" else "join"
    room_code = normalize_room_code(prof.get("room_code", "SLIMECITY"))
    display_name = sanitize_display_name(prof.get("display_name", "CoreHunter"))
    host_target = "AUTO" if role == "host" else sanitize_host_target(prof.get("host_target", "AUTO"))

    res_parts = str(prof.get("resolution", "1920x1080")).split("x")
    res_x = res_parts[0] if len(res_parts) == 2 and res_parts[0].isdigit() else "1920"
    res_y = res_parts[1] if len(res_parts) == 2 and res_parts[1].isdigit() else "1080"

    game_args = [
        EXE_PATH,
        "/Game/Maps/SET_MainMenu/MainMenu",
        "-game",
        "-windowed" if prof.get("windowed", True) else "-fullscreen",
        f"-ResX={res_x}",
        f"-ResY={res_y}",
    ]
    if not os.path.exists(os.path.join(BINARIES_DIR, "steam_appid.txt")):
        game_args.append("-nosteam")

    bridge_args = [
        sys.executable,
        BRIDGE_PY,
        "--role", role,
        "--room", room_code,
        "--name", display_name,
        "--target", host_target,
        "--peer-id", peer_id,
        "--team", "-1",
        "--dir", SYNC_DIR,
    ]

    if dry_run:
        return True, json.dumps({
            "mock_backend": mock_msg,
            "role": role,
            "display_name": display_name,
            "peer_id": peer_id,
            "room_code": room_code,
            "host_target": host_target,
            "game_args": game_args,
            "bridge_args": bridge_args,
        }, indent=2)

    # 1. Start P2P Bridge sidecar first so Named Pipes & sync_config.txt (TEAM=-1) are ready before UE4SS initializes
    creation_new_console = 0x00000010 if os.name == "nt" else 0
    bridge_proc = subprocess.Popen(
        bridge_args,
        cwd=GAME_ROOT,
        creationflags=creation_new_console,
    )
    try:
        with open(os.path.join(SYNC_DIR, "bridge_pid.txt"), "w", encoding="utf-8") as bf:
            bf.write(f"{bridge_proc.pid}\n")
    except Exception:
        pass

    time.sleep(0.45)

    # 2. Launch SLiMECORE directly into Main Menu (no launch-time CHEAT_SetTeam or early locks)
    env = os.environ.copy()
    env["SLIMECORE_SYNC_DIR"] = SYNC_DIR
    game_proc = subprocess.Popen(game_args, cwd=BINARIES_DIR, env=env)
    try:
        with open(os.path.join(SYNC_DIR, "game_pid.txt"), "w", encoding="utf-8") as gf:
            gf.write(f"{game_proc.pid}\n")
    except Exception:
        pass

    return True, (
        f"Launched SLiMECORE Main Menu!\n\n"
        f"• Player : {display_name} (#{peer_id[:4].upper()})\n"
        f"• Role   : {role.upper()}\n"
        f"• Room   : {room_code}\n"
        f"• Target : {host_target}\n\n"
        f"Configure map & teams inside the Main Menu Custom Lobby.\n"
        f"In-game Buy Phase stays open until Ready Up (X) or Host F2 skip."
    )


# =========================================================================
# Tkinter Double-Click Launcher UI
# =========================================================================
class SLiMECOREP2PLauncherUI:
    def __init__(self, root: "tk.Tk", profile: dict):
        self.root = root
        self.profile = profile
        self.local_ip = get_local_ip()

        self.bg = "#0B0F14"
        self.card = "#151C24"
        self.input_bg = "#0D1117"
        self.green = "#00FF9D"
        self.cyan = "#00D2FF"
        self.text = "#E6F1FF"
        self.muted = "#8892B0"

        self.root.title("SLiMECORE — Double-Click P2P Launcher")
        self.root.geometry("640x560")
        self.root.resizable(False, False)
        self.root.configure(bg=self.bg)

        self._build_widgets()
        self._refresh_role_state()

    def _build_widgets(self):
        hdr = tk.Frame(self.root, bg="#111822", padx=22, pady=14)
        hdr.pack(fill="x")
        tk.Label(hdr, text="SLiMECORE P2P", font=("Impact", 24), fg=self.green, bg="#111822").pack(anchor="w")
        tk.Label(
            hdr,
            text="DOUBLE-CLICK P2P LAUNCHER  •  MAIN MENU LOBBY SETUP  •  NO EARLY LOCKS",
            font=("Segoe UI", 8, "bold"),
            fg=self.cyan,
            bg="#111822",
        ).pack(anchor="w")
        peer_tag = self.profile["peer_id"][:4].upper()
        build_tag = get_installed_build_tag()
        tk.Label(
            hdr,
            text=f"Your Direct Endpoint: {self.local_ip}:{DIRECT_UDP_PORT}   |   Peer ID: #{peer_tag}   |   GitHub Build: {build_tag}",
            font=("Segoe UI", 9),
            fg="#CCD6F6",
            bg="#111822",
        ).pack(anchor="w", pady=(6, 0))

        body = tk.Frame(self.root, bg=self.bg, padx=22, pady=14)
        body.pack(fill="both", expand=True)

        # 1. Player Display Name
        f_name = tk.LabelFrame(
            body, text=" 1. PLAYER DISPLAY NAME ", font=("Segoe UI", 9, "bold"),
            fg=self.green, bg=self.card, padx=14, pady=10, relief="solid", bd=1,
        )
        f_name.pack(fill="x", pady=(0, 10))
        self.name_var = tk.StringVar(value=self.profile["display_name"])
        tk.Entry(
            f_name, textvariable=self.name_var, font=("Segoe UI", 11, "bold"),
            bg=self.input_bg, fg=self.text, insertbackground=self.green, relief="flat", width=32,
        ).pack(side="left", padx=(0, 10), ipady=3)
        tk.Label(
            f_name, text="Saved automatically • Collision-safe via Peer ID",
            font=("Segoe UI", 8), fg=self.muted, bg=self.card,
        ).pack(side="left")

        # 2. Role (Host / Join)
        f_role = tk.LabelFrame(
            body, text=" 2. SESSION ROLE ", font=("Segoe UI", 9, "bold"),
            fg=self.green, bg=self.card, padx=14, pady=10, relief="solid", bd=1,
        )
        f_role.pack(fill="x", pady=(0, 10))
        self.role_var = tk.StringVar(value=self.profile["role"])
        tk.Radiobutton(
            f_role, text="HOST Match (Author Map & Rules in Main Menu Custom Lobby)",
            variable=self.role_var, value="host", command=self._refresh_role_state,
            font=("Segoe UI", 9, "bold"), fg=self.text, bg=self.card,
            activebackground=self.card, activeforeground=self.green, selectcolor=self.input_bg,
        ).pack(anchor="w")
        tk.Radiobutton(
            f_role, text="JOIN Match (Connect to Host in Main Menu & Auto-Follow Match Start)",
            variable=self.role_var, value="join", command=self._refresh_role_state,
            font=("Segoe UI", 9, "bold"), fg=self.text, bg=self.card,
            activebackground=self.card, activeforeground=self.cyan, selectcolor=self.input_bg,
        ).pack(anchor="w", pady=(4, 0))

        # 3. Host Identity / Target
        f_target = tk.LabelFrame(
            body, text=" 3. HOST IDENTITY / TARGET ", font=("Segoe UI", 9, "bold"),
            fg=self.green, bg=self.card, padx=14, pady=10, relief="solid", bd=1,
        )
        f_target.pack(fill="x", pady=(0, 10))
        row_t = tk.Frame(f_target, bg=self.card)
        row_t.pack(fill="x")
        self.target_var = tk.StringVar(value=self.profile["host_target"])
        self.target_entry = tk.Entry(
            row_t, textvariable=self.target_var, font=("Segoe UI", 10, "bold"),
            bg=self.input_bg, fg=self.cyan, insertbackground=self.cyan, relief="flat", width=28,
        )
        self.target_entry.pack(side="left", padx=(0, 8), ipady=3)
        tk.Button(
            row_t, text="Use AUTO", command=lambda: self.target_var.set("AUTO"),
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.green, relief="flat", padx=8, pady=3,
        ).pack(side="left", padx=(0, 6))
        tk.Button(
            row_t, text="Copy My Host IP", command=self._copy_host_endpoint,
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.cyan, relief="flat", padx=8, pady=3,
        ).pack(side="left")
        self.target_hint = tk.Label(
            f_target,
            text="AUTO = Zero-IP LAN + NAT Room Relay  |  Or enter HostIP:7779 / Host #Tag",
            font=("Segoe UI", 8), fg=self.muted, bg=self.card,
        )
        self.target_hint.pack(anchor="w", pady=(5, 0))

        # 4. Special Room Code (Normalized Uppercase)
        f_room = tk.LabelFrame(
            body, text=" 4. SPECIAL ROOM CODE (NORMALIZED UPPERCASE) ", font=("Segoe UI", 9, "bold"),
            fg=self.green, bg=self.card, padx=14, pady=10, relief="solid", bd=1,
        )
        f_room.pack(fill="x", pady=(0, 10))
        row_r = tk.Frame(f_room, bg=self.card)
        row_r.pack(fill="x")
        self.room_var = tk.StringVar(value=normalize_room_code(self.profile["room_code"]))
        self.room_entry = tk.Entry(
            row_r, textvariable=self.room_var, font=("Segoe UI", 11, "bold"),
            bg=self.input_bg, fg=self.green, insertbackground=self.green, relief="flat", width=22,
        )
        self.room_entry.pack(side="left", padx=(0, 8), ipady=3)
        self.room_entry.bind("<FocusOut>", lambda _e: self.room_var.set(normalize_room_code(self.room_var.get())))
        tk.Button(
            row_r, text="SLIMECITY", command=lambda: self.room_var.set("SLIMECITY"),
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.green, relief="flat", padx=8, pady=3,
        ).pack(side="left", padx=(0, 6))
        tk.Button(
            row_r, text="Random Code", command=self._generate_code,
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.text, relief="flat", padx=8, pady=3,
        ).pack(side="left", padx=(0, 6))
        tk.Button(
            row_r, text="Copy Code", command=self._copy_room_code,
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.cyan, relief="flat", padx=8, pady=3,
        ).pack(side="left")

        # Display bar + Launch button
        disp_row = tk.Frame(body, bg=self.bg)
        disp_row.pack(fill="x", pady=(2, 10))
        self.windowed_var = tk.BooleanVar(value=self.profile.get("windowed", True))
        tk.Checkbutton(
            disp_row, text="Windowed", variable=self.windowed_var,
            font=("Segoe UI", 9), fg=self.text, bg=self.bg,
            activebackground=self.bg, selectcolor=self.input_bg,
        ).pack(side="left", padx=(0, 14))
        tk.Label(disp_row, text="Resolution:", font=("Segoe UI", 9), fg=self.muted, bg=self.bg).pack(side="left", padx=(0, 6))
        self.res_var = tk.StringVar(value=self.profile.get("resolution", "1920x1080"))
        ttk.Combobox(
            disp_row, textvariable=self.res_var,
            values=["1280x720", "1600x900", "1920x1080", "2560x1440"],
            state="readonly", width=11,
        ).pack(side="left")

        btn_row = tk.Frame(body, bg=self.bg)
        btn_row.pack(fill="x")
        tk.Button(
            btn_row, text="LAUNCH TO MAIN MENU", font=("Impact", 16),
            bg=self.green, fg=self.bg, activebackground="#20FFAB",
            relief="flat", pady=8, cursor="hand2", command=self._on_launch,
        ).pack(side="left", fill="x", expand=True, padx=(0, 8))
        tk.Button(
            btn_row, text="CHECK UPDATE", font=("Impact", 13),
            bg=self.cyan, fg=self.bg, activebackground="#33E1FF",
            relief="flat", padx=14, pady=8, cursor="hand2", command=self._on_check_update,
        ).pack(side="left", padx=(0, 8))
        tk.Button(
            btn_row, text="EXIT", font=("Impact", 14),
            bg="#2A3544", fg=self.text, relief="flat", padx=18, pady=8, command=self.root.quit,
        ).pack(side="right")

    def _refresh_role_state(self):
        is_host = self.role_var.get() == "host"
        if is_host:
            self.target_entry.config(state="disabled")
            self.target_hint.config(
                text=f"Hosting on UDP 0.0.0.0:{DIRECT_UDP_PORT} + Room Relay (Friends can use AUTO or {self.local_ip}:{DIRECT_UDP_PORT})"
            )
        else:
            self.target_entry.config(state="normal")
            self.target_hint.config(
                text="JOIN Target: keep 'AUTO' for Room-Code discovery, or enter HostIP:7779 / Host #Tag"
            )

    def _generate_code(self):
        words_a = ["SLIME", "NEON", "CORE", "GOO", "TURBO", "HYPER"]
        words_b = ["CITY", "ARENA", "ZONE", "SQUAD", "VAULT", "BASE"]
        code = f"{random.choice(words_a)}{random.choice(words_b)}{random.randint(10, 99)}"
        self.room_var.set(code)

    def _copy_room_code(self):
        code = normalize_room_code(self.room_var.get())
        self.room_var.set(code)
        self.root.clipboard_clear()
        self.root.clipboard_append(code)
        self.root.update()

    def _copy_host_endpoint(self):
        ep = f"{self.local_ip}:{DIRECT_UDP_PORT}"
        self.root.clipboard_clear()
        self.root.clipboard_append(ep)
        self.root.update()

    def _on_check_update(self):
        updater = UPDATER_PS1
        if not os.path.exists(updater):
            alt = os.path.join(_SCRIPT_DIR, "SteamPatch", "Update_SLiMECORE_Addon.ps1")
            if os.path.exists(alt):
                updater = alt
        if not os.path.exists(updater):
            messagebox.showwarning("Auto-Updater Missing", f"Could not find Update_SLiMECORE_Addon.ps1 at:\n{UPDATER_PS1}")
            return
        res = subprocess.run(
            ["powershell.exe", "-ExecutionPolicy", "Bypass", "-NoProfile", "-File", updater, "-TargetDir", GAME_ROOT],
            cwd=GAME_ROOT,
        )
        if res.returncode == 10:
            messagebox.showinfo("Update Installed", "Latest GitHub update installed! Restarting P2P Launcher...")
            subprocess.Popen([sys.executable, os.path.abspath(__file__)], cwd=GAME_ROOT)
            self.root.quit()
        elif res.returncode == 0:
            messagebox.showinfo("Up To Date", f"You already have the latest GitHub build ({get_installed_build_tag()})!")
        else:
            messagebox.showwarning("Update Check Failed", "Could not reach GitHub right now. You can still launch and play!")

    def _on_launch(self):
        clean_name = sanitize_display_name(self.name_var.get(), "")
        if not clean_name:
            messagebox.showwarning("Display Name Required", "Please enter a valid Player Display Name.")
            return
        norm_room = normalize_room_code(self.room_var.get(), "")
        if not norm_room:
            messagebox.showwarning("Room Code Required", "Please enter a Room Code (e.g. SLIMECITY).")
            return

        self.name_var.set(clean_name)
        self.room_var.set(norm_room)
        self.profile["display_name"] = clean_name
        self.profile["role"] = self.role_var.get()
        self.profile["host_target"] = sanitize_host_target(self.target_var.get())
        self.profile["room_code"] = norm_room
        self.profile["windowed"] = bool(self.windowed_var.get())
        self.profile["resolution"] = self.res_var.get()

        if self.profile["role"] == "host":
            self._copy_room_code()

        ok, msg = execute_p2p_launch(self.profile, dry_run=False)
        if ok:
            messagebox.showinfo("SLiMECORE P2P Launched", msg)
            self.root.quit()
        else:
            messagebox.showerror("SLiMECORE P2P Launch Error", msg)


def run_cli_prompt(prof: dict, dry_run: bool = False):
    print("==============================================================")
    print("  SLiMECORE — DOUBLE-CLICK P2P LAUNCHER (CLI MODE)")
    print("==============================================================")
    raw_name = input(f"1. Player Display Name [{prof['display_name']}]: ").strip()
    if raw_name:
        prof["display_name"] = sanitize_display_name(raw_name, prof["display_name"])

    raw_role = input(f"2. Role (host/join) [{prof['role']}]: ").strip().lower()
    if raw_role in ("host", "join"):
        prof["role"] = raw_role

    if prof["role"] == "join":
        raw_target = input(f"3. Host Identity / Target (AUTO or IP:7779) [{prof['host_target']}]: ").strip()
        if raw_target:
            prof["host_target"] = sanitize_host_target(raw_target)
    else:
        prof["host_target"] = "AUTO"

    raw_room = input(f"4. Special Room Code [{prof['room_code']}]: ").strip()
    if raw_room:
        prof["room_code"] = normalize_room_code(raw_room, prof["room_code"])
    else:
        prof["room_code"] = normalize_room_code(prof["room_code"])

    ok, msg = execute_p2p_launch(prof, dry_run=dry_run)
    print(msg)
    sys.exit(0 if ok else 1)


def main():
    ap = argparse.ArgumentParser(description="SLiMECORE Double-Click P2P Launcher")
    ap.add_argument("--cli", action="store_true", help="Use terminal prompts instead of Tkinter GUI")
    ap.add_argument("--dry-run", action="store_true", help="Validate config + mock backend health without spawning game binary")
    ap.add_argument("--name", default="")
    ap.add_argument("--role", default="")
    ap.add_argument("--target", default="")
    ap.add_argument("--room", default="")
    args = ap.parse_args()

    prof = load_profile()
    if args.name:
        prof["display_name"] = sanitize_display_name(args.name, prof["display_name"])
    if args.role.lower() in ("host", "join"):
        prof["role"] = args.role.lower()
    if args.target:
        prof["host_target"] = sanitize_host_target(args.target)
    if args.room:
        prof["room_code"] = normalize_room_code(args.room, prof["room_code"])

    if args.dry_run:
        ok, msg = execute_p2p_launch(prof, dry_run=True)
        print(msg)
        sys.exit(0 if ok else 1)

    if args.cli or not HAS_TK:
        run_cli_prompt(prof, dry_run=False)
        return

    root = tk.Tk()
    SLiMECOREP2PLauncherUI(root, prof)
    root.mainloop()


if __name__ == "__main__":
    main()
