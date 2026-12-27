#!/usr/bin/env python3
"""
SLIMECORE_P2P_Launcher.py
Branded Top-Level P2P & Offline Launcher for SLiMECORE (zero binary recompilation).

4-Step Entry Flow:
1. Character Select (dynamically loaded from workspace roster Set_Hero.ps1 / control_manager, with 18-hero fallback)
2. Player Nickname (validated, persisted locally, never blank)
3. Explicit Online vs. Offline Mode Selector (Online 3-Tier Room-Code/LAN/MQTT Bridge vs. Offline Dormant Sync)
4. Launch Button (starts selected mode cleanly & writes a compact session checkpoint note)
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
SELECTED_HERO_PATH = os.path.join(SAVE_GAMES_DIR, "SelectedHero.txt")
SESSION_JSON_PATH = os.path.join(SAVE_GAMES_DIR, "last_launch_session.json")
SESSION_MD_PATH = os.path.join(SAVE_GAMES_DIR, "last_session_checkpoint.md")
VERSION_FILE_PATH = os.path.join(SAVE_GAMES_DIR, "addon_version.txt")
UPDATER_PS1 = os.path.join(GAME_ROOT, "SteamPatch", "Update_SLiMECORE_Addon.ps1")
SET_HERO_PS1 = os.path.join(GAME_ROOT, "Set_Hero.ps1")
MOCK_BACKEND_PY = os.path.join(GAME_ROOT, "mock_accelbyte.py")
BRIDGE_PY = os.path.join(GAME_ROOT, "SLiMECORE_P2P_Bridge.py")

FALLBACK_ROSTER = [
    {"key": "Basil", "name": "Basil", "title": "Heavy Support / Tank", "aliases": ["basil"]},
    {"key": "Calico", "name": "Calico", "title": "Stealth Assassin / High Agility", "aliases": ["calico"]},
    {"key": "Claypool", "name": "Claypool (Knight)", "title": "Melee Defender / Sword and Shield", "aliases": ["claypool", "knight", "cilantro"]},
    {"key": "Scanner", "name": "Scanner", "title": "Sniper / Tech Reconnaissance", "aliases": ["scanner"]},
    {"key": "Operator", "name": "Operator", "title": "Assault Specialist / Heavy Firepower", "aliases": ["operator"]},
    {"key": "Fugu", "name": "Fugu (Toxic)", "title": "Poison / Area Denial / Cloud Control", "aliases": ["fugu", "toxic"]},
    {"key": "Hatch", "name": "Hatch (Selector / Nova)", "title": "Tactical Utility / Energy Mage", "aliases": ["hatch", "selector", "nova"]},
    {"key": "Arms", "name": "Arms", "title": "Heavy Brawler", "aliases": ["arms"]},
    {"key": "Pop", "name": "Pop (Buster)", "title": "Trapper / Demolition Expert", "aliases": ["pop", "buster"]},
    {"key": "Anise", "name": "Anise (Vandal)", "title": "Vandal Striker", "aliases": ["anise", "vandal"]},
    {"key": "Miku", "name": "Hatsune Miku", "title": "Nova Skin / Energy Mage", "aliases": ["miku", "hatsunemiku"]},
    {"key": "KaiKat", "name": "KaiKat", "title": "Vandal Skin / Vandal Striker", "aliases": ["kaikat"]},
    {"key": "Hercule", "name": "Hercule", "title": "Vandal Skin / Vandal Striker", "aliases": ["hercule", "mrsatan"]},
    {"key": "PerfectCell", "name": "Perfect Cell", "title": "Momo Skin / Stealth Assassin", "aliases": ["perfectcell", "cell"]},
    {"key": "Rem", "name": "Rem", "title": "Momo Skin / Dream Familiar", "aliases": ["rem"]},
    {"key": "Juno", "name": "Juno", "title": "Fugu Skin / Slime Striker", "aliases": ["juno"]},
    {"key": "Marker", "name": "Marker", "title": "Experimental", "aliases": ["marker"]},
    {"key": "Glutton", "name": "Glutton", "title": "Experimental", "aliases": ["glutton"]},
]

CANONICAL_KEY_CASING = {item["key"].lower(): item["key"] for item in FALLBACK_ROSTER}


def load_character_roster() -> list[dict]:
    """Dynamically read all available characters from workspace config/scripts with safe 18-hero fallback."""
    roster_by_name: dict[str, dict] = {}
    ordered: list[dict] = []

    # 1. Optional JSON roster config override if present
    for json_cand in (
        os.path.join(SAVE_GAMES_DIR, "character_roster.json"),
        os.path.join(GAME_ROOT, "character_roster.json"),
        os.path.join(_SCRIPT_DIR, "character_roster.json"),
    ):
        if os.path.exists(json_cand):
            try:
                raw_list = json.loads(open(json_cand, "r", encoding="utf-8").read())
                if isinstance(raw_list, list) and raw_list:
                    for item in raw_list:
                        if isinstance(item, dict) and item.get("key") and item.get("name"):
                            entry = {
                                "key": str(item["key"]).strip(),
                                "name": str(item["name"]).strip(),
                                "title": str(item.get("title", "CoreHunter")).strip(),
                                "aliases": [str(a).lower() for a in item.get("aliases", [item["key"]])],
                            }
                            ordered.append(entry)
                    if ordered:
                        return ordered
            except Exception:
                pass

    # 2. Parse Set_Hero.ps1 ($Heroes hashtable) dynamically
    for ps1_cand in (SET_HERO_PS1, os.path.join(_SCRIPT_DIR, "Set_Hero.ps1")):
        if os.path.exists(ps1_cand):
            try:
                txt = open(ps1_cand, "r", encoding="utf-8", errors="ignore").read()
                pattern = re.compile(
                    r'"([A-Za-z0-9_]+)"\s*=\s*@\{([^}]*)\}',
                    re.MULTILINE | re.DOTALL,
                )
                for m in pattern.finditer(txt):
                    raw_key = m.group(1).strip()
                    body = m.group(2)
                    nm_m = re.search(r'Name\s*=\s*"([^"]+)"', body)
                    tt_m = re.search(r'Title\s*=\s*"([^"]+)"', body)
                    if not nm_m:
                        continue
                    disp_name = nm_m.group(1).strip()
                    title = tt_m.group(1).strip() if tt_m else "Playable Hero"
                    norm_name = disp_name.lower()
                    canon_key = CANONICAL_KEY_CASING.get(raw_key.lower(), raw_key[:1].upper() + raw_key[1:])
                    if norm_name not in roster_by_name:
                        entry = {
                            "key": canon_key,
                            "name": disp_name,
                            "title": title,
                            "aliases": [raw_key.lower()],
                        }
                        roster_by_name[norm_name] = entry
                        ordered.append(entry)
                    else:
                        existing = roster_by_name[norm_name]
                        if raw_key.lower() not in existing["aliases"]:
                            existing["aliases"].append(raw_key.lower())
                        # Prefer canonical key casing when an alias appeared first
                        if raw_key.lower() in CANONICAL_KEY_CASING:
                            existing["key"] = CANONICAL_KEY_CASING[raw_key.lower()]
                if ordered:
                    break
            except Exception:
                pass

    # 3. Merge any extra heroes from control_manager.AVAILABLE_HEROES if present
    for cm_dir in (GAME_ROOT, _SCRIPT_DIR):
        cm_file = os.path.join(cm_dir, "control_manager.py")
        if os.path.exists(cm_file):
            try:
                if cm_dir not in sys.path:
                    sys.path.insert(0, cm_dir)
                import control_manager as _cm  # type: ignore
                for k, v in getattr(_cm, "AVAILABLE_HEROES", {}).items():
                    nm = str(v.get("name", k)).strip()
                    norm_nm = nm.lower()
                    k_low = str(k).lower()
                    already = any(
                        norm_nm == e["name"].lower() or k_low in e["aliases"] or k_low == e["key"].lower()
                        for e in ordered
                    )
                    if not already:
                        ordered.append({
                            "key": str(k),
                            "name": nm,
                            "title": str(v.get("title", "Playable Hero")).strip(),
                            "aliases": [k_low],
                        })
                break
            except Exception:
                pass

    return ordered if ordered else [dict(item) for item in FALLBACK_ROSTER]


def format_character_label(entry: dict) -> str:
    return f"{entry['name']}  —  {entry['title']}"


def resolve_character_key(raw: str, roster: list[dict] | None = None) -> str:
    roster = roster or load_character_roster()
    if raw:
        q = str(raw).strip()
        q_low = q.lower()
        q_head = q.split("—")[0].split("(")[0].strip().lower()
        for entry in roster:
            if (
                q_low == entry["key"].lower()
                or q_low == entry["name"].lower()
                or q_low == format_character_label(entry).lower()
                or q_low in entry.get("aliases", [])
                or (q_head and (q_head == entry["key"].lower() or q_head == entry["name"].split("(")[0].strip().lower() or q_head in entry.get("aliases", [])))
            ):
                return entry["key"]
    # Fallback to SelectedHero.txt if present
    if os.path.exists(SELECTED_HERO_PATH):
        try:
            saved_txt = open(SELECTED_HERO_PATH, "r", encoding="utf-8", errors="ignore").readline().strip()
            if saved_txt:
                s_head = saved_txt.split("(")[0].strip().lower()
                for entry in roster:
                    if s_head == entry["name"].split("(")[0].strip().lower() or s_head == entry["key"].lower() or s_head in entry.get("aliases", []):
                        return entry["key"]
        except Exception:
            pass
    return roster[0]["key"] if roster else "Basil"


def get_character_entry(hero_key: str, roster: list[dict] | None = None) -> dict:
    roster = roster or load_character_roster()
    resolved = resolve_character_key(hero_key, roster)
    for entry in roster:
        if entry["key"].lower() == resolved.lower():
            return entry
    return roster[0] if roster else FALLBACK_ROSTER[0]


def apply_character_selection(hero_key: str, roster: list[dict] | None = None, dry_run: bool = False) -> dict:
    roster = roster or load_character_roster()
    entry = get_character_entry(hero_key, roster)
    expected_txt = f"{entry['name']} ({entry['title']})"
    if dry_run:
        return entry

    os.makedirs(SAVE_GAMES_DIR, exist_ok=True)
    cur_txt = ""
    if os.path.exists(SELECTED_HERO_PATH):
        try:
            cur_txt = open(SELECTED_HERO_PATH, "r", encoding="utf-8", errors="ignore").readline().strip()
        except Exception:
            cur_txt = ""

    ps1_script = SET_HERO_PS1 if os.path.exists(SET_HERO_PS1) else os.path.join(_SCRIPT_DIR, "Set_Hero.ps1")
    if cur_txt != expected_txt and os.path.exists(ps1_script) and os.name == "nt":
        try:
            subprocess.run(
                ["powershell.exe", "-ExecutionPolicy", "Bypass", "-NoProfile", "-File", ps1_script, entry["key"]],
                cwd=GAME_ROOT,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=15,
            )
        except Exception:
            pass

    try:
        with open(SELECTED_HERO_PATH, "w", encoding="utf-8") as hf:
            hf.write(expected_txt)
    except Exception:
        pass
    return entry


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
P2P_PROTOCOL_VERSION = "2"


def mask_ip_address(ip: str) -> str:
    if not ip or ip == "127.0.0.1":
        return ip or "127.0.0.1"
    parts = ip.split(".")
    if len(parts) == 4:
        return f"{parts[0]}.***.***.***"
    return "***.***.***.***"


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

    roster = load_character_roster()
    default_hero = resolve_character_key("", roster)

    cur_machine = socket.gethostname().strip().upper()
    prof = {
        "machine_id": cur_machine,
        "character": default_hero,
        "display_name": sanitize_display_name(default_name, "CoreHunter"),
        "mode": "online",
        "peer_id": uuid.uuid4().hex[:12],
        "role": "host",
        "host_target": "AUTO",
        "room_code": "SLIMECITY",
        "windowed": True,
        "resolution": "1920x1080",
        "show_ip": False,
    }
    if os.path.exists(PROFILE_PATH):
        try:
            loaded = json.loads(open(PROFILE_PATH, "r", encoding="utf-8").read())
            if isinstance(loaded, dict):
                saved_machine = str(loaded.get("machine_id", "")).strip().upper()
                same_machine = bool(saved_machine and saved_machine == cur_machine)
                if loaded.get("character"):
                    prof["character"] = resolve_character_key(str(loaded["character"]), roster)
                if str(loaded.get("mode", "")).lower() in ("online", "offline"):
                    prof["mode"] = str(loaded["mode"]).lower()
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
                    if len(raw_pid) >= 12:
                        prof["peer_id"] = raw_pid[:12]
                    elif len(raw_pid) >= 10:
                        prof["peer_id"] = raw_pid[:10]
                    if isinstance(loaded.get("show_ip"), bool):
                        prof["show_ip"] = loaded["show_ip"]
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
    roster = load_character_roster()
    prof["machine_id"] = socket.gethostname().strip().upper()
    prof["character"] = resolve_character_key(prof.get("character", ""), roster)
    clean_name = sanitize_display_name(prof.get("display_name", ""), "CoreHunter")
    prof["display_name"] = clean_name
    prof["mode"] = "offline" if str(prof.get("mode", "online")).lower() == "offline" else "online"
    prof["room_code"] = normalize_room_code(prof.get("room_code", "SLIMECITY"))
    prof["host_target"] = sanitize_host_target(prof.get("host_target", "AUTO"))
    with open(PROFILE_PATH, "w", encoding="utf-8") as f:
        json.dump(prof, f, indent=2)
    with open(PLAYER_NAME_PATH, "w", encoding="utf-8") as nf:
        nf.write(clean_name)


def write_session_checkpoint(note: dict):
    """Write a compact local session/checkpoint note on launch (zero tokens or auth headers)."""
    try:
        os.makedirs(SAVE_GAMES_DIR, exist_ok=True)
        with open(SESSION_JSON_PATH, "w", encoding="utf-8") as jf:
            json.dump(note, jf, indent=2)
        lines = [
            "# SLiMECORE Launch Session Checkpoint",
            f"- **Launched (UTC):** {note.get('launched_utc', '')}",
            f"- **Machine:** `{note.get('machine_id', '')}` (Build `{note.get('build_tag', 'local')}`)",
            f"- **Mode:** `{note.get('mode', 'ONLINE')}`",
            f"- **Character:** `{note.get('character_key', '')}` ({note.get('character_label', '')})",
            f"- **Nickname:** `{note.get('display_name', '')}` (`#{str(note.get('peer_id', ''))[:4].upper()}`)",
            f"- **Network:** Role=`{note.get('role', 'n/a')}` | Room=`{note.get('room_code', 'n/a')}` | Target=`{note.get('host_target', 'n/a')}` | Backend=`127.0.0.1:{MOCK_PORT}`",
            f"- **PIDs:** Game=`{note.get('game_pid', 0)}` | Bridge=`{note.get('bridge_pid', 0)}`",
        ]
        with open(SESSION_MD_PATH, "w", encoding="utf-8") as mf:
            mf.write("\n".join(lines) + "\n")
    except Exception:
        pass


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
    Reuses the player's saved 10..12-hex peerId normally, or mints a collision-safe
    12-hex peerId if another local game or bridge instance is already active on this PC
    (allowing multi-instance single-PC testing with zero pipe/MQTT client_id collision).
    """
    clean_saved = re.sub(r"[^0-9a-fA-F]", "", str(saved_peer_id or "")).lower()
    if len(clean_saved) < 10:
        clean_saved = uuid.uuid4().hex[:12]
    else:
        clean_saved = clean_saved[:12]
    for pid_name in ("game_pid.txt", "bridge_pid.txt"):
        pid_file = os.path.join(SYNC_DIR, pid_name)
        if os.path.exists(pid_file):
            try:
                existing_pid = int(open(pid_file, "r", encoding="utf-8").read().strip() or "0")
                if is_pid_alive(existing_pid):
                    return uuid.uuid4().hex[:12]
            except Exception:
                pass
    return clean_saved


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
    roster = load_character_roster()
    hero_key = resolve_character_key(prof.get("character", ""), roster)
    prof["character"] = hero_key
    mode = "offline" if str(prof.get("mode", "online")).lower() == "offline" else "online"
    prof["mode"] = mode

    save_profile(prof)
    hero_entry = apply_character_selection(hero_key, roster, dry_run=dry_run)
    hero_label = f"{hero_entry['name']} ({hero_entry['title']})"
    ensure_offline_config()
    cleanup_stale_bridges_and_triggers()

    ok_mock, mock_msg = ensure_mock_backend()
    if not ok_mock:
        return False, mock_msg

    if not dry_run and not os.path.exists(EXE_PATH):
        return False, f"SLiMECORE game executable not found:\n{EXE_PATH}"
    if mode == "online" and not os.path.exists(BRIDGE_PY):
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
    if mode == "offline" or not os.path.exists(os.path.join(BINARIES_DIR, "steam_appid.txt")):
        game_args.append("-nosteam")

    build_tag = get_installed_build_tag()
    bridge_args = [
        sys.executable,
        BRIDGE_PY,
        "--role", role,
        "--room", room_code,
        "--name", display_name,
        "--target", host_target,
        "--peer-id", peer_id,
        "--team", "-1",
        "--hero", hero_key,
        "--dir", SYNC_DIR,
        "--proto-ver", P2P_PROTOCOL_VERSION,
        "--build-tag", build_tag,
    ] if mode == "online" else []

    utc_now = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    session_note = {
        "launched_utc": utc_now,
        "machine_id": prof.get("machine_id", socket.gethostname().strip().upper()),
        "build_tag": build_tag,
        "protocol_version": P2P_PROTOCOL_VERSION,
        "mode": mode.upper(),
        "character_key": hero_key,
        "character_label": hero_label,
        "display_name": display_name,
        "peer_id": peer_id,
        "role": role if mode == "online" else "offline_solo",
        "room_code": room_code if mode == "online" else "OFFLINE",
        "host_target": host_target if mode == "online" else "LOCAL_ONLY",
        "mock_backend_port": MOCK_PORT,
        "game_pid": 0,
        "bridge_pid": 0,
        "dry_run": dry_run,
    }

    if dry_run:
        write_session_checkpoint(session_note)
        return True, json.dumps({
            "mock_backend": mock_msg,
            "mode": mode,
            "character": hero_key,
            "character_label": hero_label,
            "role": session_note["role"],
            "display_name": display_name,
            "peer_id": peer_id,
            "room_code": session_note["room_code"],
            "host_target": session_note["host_target"],
            "checkpoint_path": SESSION_MD_PATH,
            "game_args": game_args,
            "bridge_args": bridge_args,
        }, indent=2)

    os.makedirs(SYNC_DIR, exist_ok=True)
    bridge_pid = 0
    if mode == "online":
        # 1a. Online Mode: Start P2P Bridge sidecar first so Named Pipes & sync_config.txt (ENABLED=1, TEAM=-1) are ready
        creation_new_console = 0x00000010 if os.name == "nt" else 0
        bridge_proc = subprocess.Popen(
            bridge_args,
            cwd=GAME_ROOT,
            creationflags=creation_new_console,
        )
        bridge_pid = bridge_proc.pid
        try:
            with open(os.path.join(SYNC_DIR, "bridge_pid.txt"), "w", encoding="utf-8") as bf:
                bf.write(f"{bridge_pid}\n")
        except Exception:
            pass
        time.sleep(0.45)
    else:
        # 1b. Offline Mode: Force OnlineSync dormant (ENABLED=0) with zero UDP/LAN/MQTT bridge traffic
        try:
            with open(os.path.join(SYNC_DIR, "sync_config.txt"), "w", encoding="utf-8") as sf:
                sf.write(
                    f"ENABLED=0\n"
                    f"TEAM=-1\n"
                    f"HERO={hero_key}\n"
                    f"NAME={display_name}\n"
                )
        except Exception:
            pass

    # 2. Launch SLiMECORE directly into Main Menu (no launch-time CHEAT_SetTeam or early locks)
    env = os.environ.copy()
    env["SLIMECORE_SYNC_DIR"] = SYNC_DIR
    game_proc = subprocess.Popen(game_args, cwd=BINARIES_DIR, env=env)
    try:
        with open(os.path.join(SYNC_DIR, "game_pid.txt"), "w", encoding="utf-8") as gf:
            gf.write(f"{game_proc.pid}\n")
    except Exception:
        pass

    session_note["game_pid"] = game_proc.pid
    session_note["bridge_pid"] = bridge_pid
    write_session_checkpoint(session_note)

    if mode == "offline":
        return True, (
            f"Launched SLiMECORE in OFFLINE Mode!\n\n"
            f"• Character : {hero_label}\n"
            f"• Nickname  : {display_name}\n"
            f"• Mode      : OFFLINE (Solo / Local Bots — OnlineSync Dormant)\n"
            f"• Backend   : Local Mock AccelByte (127.0.0.1:{MOCK_PORT})\n\n"
            f"Session checkpoint saved to Saved\\SaveGames\\last_session_checkpoint.md."
        )

    return True, (
        f"Launched SLiMECORE in ONLINE P2P Mode!\n\n"
        f"• Character : {hero_label}\n"
        f"• Nickname  : {display_name} (#{peer_id[:4].upper()})\n"
        f"• Mode      : ONLINE P2P ({role.upper()})\n"
        f"• Room Code : {room_code}\n"
        f"• Target    : {host_target}\n\n"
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
        self.roster = load_character_roster()
        self.label_to_key = {format_character_label(e): e["key"] for e in self.roster}
        self.key_to_label = {e["key"].lower(): format_character_label(e) for e in self.roster}

        self.bg = "#0B0F14"
        self.card = "#151C24"
        self.input_bg = "#0D1117"
        self.green = "#00FF9D"
        self.cyan = "#00D2FF"
        self.amber = "#FFB84D"
        self.text = "#E6F1FF"
        self.muted = "#8892B0"

        self.root.title("SLiMECORE — Branded P2P & Offline Launcher")
        self.root.geometry("680x690")
        self.root.resizable(False, False)
        self.root.configure(bg=self.bg)

        self._configure_styles()
        self._build_widgets()
        self._refresh_mode_and_role_state()

    def _configure_styles(self):
        try:
            style = ttk.Style(self.root)
            if "clam" in style.theme_names():
                style.theme_use("clam")
            style.configure(
                "Slime.TCombobox",
                fieldbackground=self.input_bg,
                background="#1F2937",
                foreground=self.green,
                arrowcolor=self.green,
                bordercolor=self.cyan,
                padding=5,
            )
            style.map(
                "Slime.TCombobox",
                fieldbackground=[("readonly", self.input_bg)],
                foreground=[("readonly", self.green)],
                selectbackground=[("readonly", self.input_bg)],
                selectforeground=[("readonly", self.green)],
            )
        except Exception:
            pass

    def _build_widgets(self):
        hdr = tk.Frame(self.root, bg="#111822", padx=22, pady=12)
        hdr.pack(fill="x")
        tk.Label(hdr, text="SLiMECORE P2P", font=("Impact", 24), fg=self.green, bg="#111822").pack(anchor="w")
        tk.Label(
            hdr,
            text="1. CHARACTER SELECT  •  2. NICKNAME  •  3. ONLINE / OFFLINE  •  4. LAUNCH",
            font=("Segoe UI", 8, "bold"),
            fg=self.cyan,
            bg="#111822",
        ).pack(anchor="w")
        peer_tag = self.profile["peer_id"][:4].upper()
        build_tag = get_installed_build_tag()
        self.show_ip_var = tk.BooleanVar(value=bool(self.profile.get("show_ip", False)))
        shown_ep = f"{self.local_ip}:{DIRECT_UDP_PORT}" if self.show_ip_var.get() else f"{mask_ip_address(self.local_ip)}:{DIRECT_UDP_PORT}"
        self.hdr_status_lbl = tk.Label(
            hdr,
            text=f"Endpoint: {shown_ep}   |   Peer ID: #{peer_tag}   |   Roster: {len(self.roster)} Heroes   |   Build: {build_tag} (v{P2P_PROTOCOL_VERSION})",
            font=("Segoe UI", 9),
            fg="#CCD6F6",
            bg="#111822",
        )
        self.hdr_status_lbl.pack(anchor="w", pady=(5, 0))

        body = tk.Frame(self.root, bg=self.bg, padx=22, pady=12)
        body.pack(fill="both", expand=True)

        # STEP 1 (Very Top): Character Select Dropdown
        f_hero = tk.LabelFrame(
            body, text=f" STEP 1. SELECT CHARACTER ({len(self.roster)} AVAILABLE IN ROSTER) ",
            font=("Segoe UI", 9, "bold"), fg=self.green, bg=self.card, padx=14, pady=9, relief="solid", bd=1,
        )
        f_hero.pack(fill="x", pady=(0, 9))
        cur_hero_key = resolve_character_key(self.profile.get("character", ""), self.roster)
        cur_hero_label = self.key_to_label.get(cur_hero_key.lower(), format_character_label(self.roster[0]))
        self.hero_var = tk.StringVar(value=cur_hero_label)
        self.hero_combo = ttk.Combobox(
            f_hero,
            textvariable=self.hero_var,
            values=[format_character_label(e) for e in self.roster],
            state="readonly",
            font=("Segoe UI", 10, "bold"),
            style="Slime.TCombobox",
            width=56,
        )
        self.hero_combo.pack(fill="x", pady=(0, 4))
        tk.Label(
            f_hero,
            text="Dynamically synced with Set_Hero.ps1, SelectedHero.txt & OnlineSync Hero Metadata",
            font=("Segoe UI", 8), fg=self.muted, bg=self.card,
        ).pack(anchor="w")

        # STEP 2: Player Nickname Input
        f_name = tk.LabelFrame(
            body, text=" STEP 2. PLAYER NICKNAME ", font=("Segoe UI", 9, "bold"),
            fg=self.green, bg=self.card, padx=14, pady=9, relief="solid", bd=1,
        )
        f_name.pack(fill="x", pady=(0, 9))
        self.name_var = tk.StringVar(value=self.profile["display_name"])
        name_entry = tk.Entry(
            f_name, textvariable=self.name_var, font=("Segoe UI", 11, "bold"),
            bg=self.input_bg, fg=self.text, insertbackground=self.green, relief="flat", width=30,
        )
        name_entry.pack(side="left", padx=(0, 10), ipady=3)
        name_entry.bind("<FocusOut>", self._on_nickname_blur)
        tk.Label(
            f_name, text="Validated & persisted locally • Never blank • Collision-safe #TAG",
            font=("Segoe UI", 8), fg=self.muted, bg=self.card,
        ).pack(side="left")

        # STEP 3: Explicit Online vs. Offline Mode Selector (+ P2P Bridge Settings)
        f_mode = tk.LabelFrame(
            body, text=" STEP 3. GAME & NETWORK MODE (ONLINE P2P vs. OFFLINE SOLO) ",
            font=("Segoe UI", 9, "bold"), fg=self.green, bg=self.card, padx=14, pady=9, relief="solid", bd=1,
        )
        f_mode.pack(fill="x", pady=(0, 9))
        self.mode_var = tk.StringVar(value=self.profile.get("mode", "online"))
        mode_row = tk.Frame(f_mode, bg=self.card)
        mode_row.pack(fill="x", pady=(0, 6))
        tk.Radiobutton(
            mode_row,
            text="ONLINE P2P (Room Code / LAN / MQTT Relay)",
            variable=self.mode_var, value="online", command=self._refresh_mode_and_role_state,
            font=("Segoe UI", 9, "bold"), fg=self.green, bg=self.card,
            activebackground=self.card, activeforeground=self.green, selectcolor=self.input_bg,
        ).pack(side="left", padx=(0, 18))
        tk.Radiobutton(
            mode_row,
            text="OFFLINE (Solo / Local Bots — Zero Network)",
            variable=self.mode_var, value="offline", command=self._refresh_mode_and_role_state,
            font=("Segoe UI", 9, "bold"), fg=self.amber, bg=self.card,
            activebackground=self.card, activeforeground=self.amber, selectcolor=self.input_bg,
        ).pack(side="left")

        # Online P2P Sub-settings (Role + Room Code + Host Target)
        p2p_box = tk.Frame(f_mode, bg="#10161D", padx=10, pady=8, relief="flat")
        p2p_box.pack(fill="x")

        role_row = tk.Frame(p2p_box, bg="#10161D")
        role_row.pack(fill="x", pady=(0, 6))
        tk.Label(role_row, text="Session Role:", font=("Segoe UI", 8, "bold"), fg=self.cyan, bg="#10161D").pack(side="left", padx=(0, 8))
        self.role_var = tk.StringVar(value=self.profile["role"])
        self.rb_host = tk.Radiobutton(
            role_row, text="HOST Match (Author Lobby)",
            variable=self.role_var, value="host", command=self._refresh_mode_and_role_state,
            font=("Segoe UI", 8, "bold"), fg=self.text, bg="#10161D",
            activebackground="#10161D", activeforeground=self.green, selectcolor=self.input_bg,
        )
        self.rb_host.pack(side="left", padx=(0, 14))
        self.rb_join = tk.Radiobutton(
            role_row, text="JOIN Match (Follow Host)",
            variable=self.role_var, value="join", command=self._refresh_mode_and_role_state,
            font=("Segoe UI", 8, "bold"), fg=self.text, bg="#10161D",
            activebackground="#10161D", activeforeground=self.cyan, selectcolor=self.input_bg,
        )
        self.rb_join.pack(side="left")

        row_r = tk.Frame(p2p_box, bg="#10161D")
        row_r.pack(fill="x", pady=(0, 6))
        tk.Label(row_r, text="Room Code:", font=("Segoe UI", 8, "bold"), fg=self.muted, bg="#10161D", width=11, anchor="w").pack(side="left")
        self.room_var = tk.StringVar(value=normalize_room_code(self.profile["room_code"]))
        self.room_entry = tk.Entry(
            row_r, textvariable=self.room_var, font=("Segoe UI", 10, "bold"),
            bg=self.input_bg, fg=self.green, insertbackground=self.green, relief="flat", width=18,
        )
        self.room_entry.pack(side="left", padx=(0, 6), ipady=2)
        self.room_entry.bind("<FocusOut>", lambda _e: self.room_var.set(normalize_room_code(self.room_var.get())))
        self.btn_slimecity = tk.Button(
            row_r, text="SLIMECITY", command=lambda: self.room_var.set("SLIMECITY"),
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.green, relief="flat", padx=7, pady=2,
        )
        self.btn_slimecity.pack(side="left", padx=(0, 5))
        self.btn_rand = tk.Button(
            row_r, text="Random", command=self._generate_code,
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.text, relief="flat", padx=7, pady=2,
        )
        self.btn_rand.pack(side="left", padx=(0, 5))
        self.btn_copy_room = tk.Button(
            row_r, text="Copy Code", command=self._copy_room_code,
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.cyan, relief="flat", padx=7, pady=2,
        )
        self.btn_copy_room.pack(side="left")

        row_t = tk.Frame(p2p_box, bg="#10161D")
        row_t.pack(fill="x")
        tk.Label(row_t, text="Host Target:", font=("Segoe UI", 8, "bold"), fg=self.muted, bg="#10161D", width=11, anchor="w").pack(side="left")
        self.target_var = tk.StringVar(value=self.profile["host_target"])
        self.target_entry = tk.Entry(
            row_t, textvariable=self.target_var, font=("Segoe UI", 9, "bold"),
            bg=self.input_bg, fg=self.cyan, insertbackground=self.cyan, relief="flat", width=24,
        )
        self.target_entry.pack(side="left", padx=(0, 6), ipady=2)
        self.btn_auto = tk.Button(
            row_t, text="Use AUTO", command=lambda: self.target_var.set("AUTO"),
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.green, relief="flat", padx=7, pady=2,
        )
        self.btn_auto.pack(side="left", padx=(0, 5))
        self.btn_copy_ip = tk.Button(
            row_t, text="Copy Host IP", command=self._copy_host_endpoint,
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.cyan, relief="flat", padx=7, pady=2,
        )
        self.btn_copy_ip.pack(side="left", padx=(0, 5))
        self.btn_toggle_ip = tk.Button(
            row_t, text="Show IP" if not self.show_ip_var.get() else "Hide IP", command=self._toggle_ip_privacy,
            font=("Segoe UI", 8, "bold"), bg="#1F2937", fg=self.muted, relief="flat", padx=6, pady=2,
        )
        self.btn_toggle_ip.pack(side="left")

        self.target_hint = tk.Label(
            p2p_box,
            text="AUTO = Zero-IP LAN (:7778) + Direct UDP (:7779) + MQTT Relay (:1883)  |  Mock Backend :8088",
            font=("Segoe UI", 8), fg=self.muted, bg="#10161D",
        )
        self.target_hint.pack(anchor="w", pady=(6, 0))

        # STEP 4: Display Bar + Launch Button
        disp_row = tk.Frame(body, bg=self.bg)
        disp_row.pack(fill="x", pady=(2, 8))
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
        self.mode_badge = tk.Label(
            disp_row, text="READY: ONLINE P2P", font=("Segoe UI", 8, "bold"), fg=self.green, bg=self.bg,
        )
        self.mode_badge.pack(side="right")

        btn_row = tk.Frame(body, bg=self.bg)
        btn_row.pack(fill="x")
        self.launch_btn = tk.Button(
            btn_row, text="4. LAUNCH SLiMECORE (ONLINE P2P)", font=("Impact", 15),
            bg=self.green, fg=self.bg, activebackground="#20FFAB",
            relief="flat", pady=9, cursor="hand2", command=self._on_launch,
        )
        self.launch_btn.pack(side="left", fill="x", expand=True, padx=(0, 8))
        tk.Button(
            btn_row, text="CHECK UPDATE", font=("Impact", 12),
            bg=self.cyan, fg=self.bg, activebackground="#33E1FF",
            relief="flat", padx=12, pady=9, cursor="hand2", command=self._on_check_update,
        ).pack(side="left", padx=(0, 8))
        tk.Button(
            btn_row, text="EXIT", font=("Impact", 13),
            bg="#2A3544", fg=self.text, relief="flat", padx=16, pady=9, command=self.root.quit,
        ).pack(side="right")

    def _on_nickname_blur(self, _event=None):
        cleaned = sanitize_display_name(self.name_var.get(), "")
        if cleaned:
            self.name_var.set(cleaned)

    def _refresh_mode_and_role_state(self):
        is_online = self.mode_var.get() != "offline"
        is_host = self.role_var.get() == "host"
        online_state = "normal" if is_online else "disabled"

        for w in (self.rb_host, self.rb_join, self.room_entry, self.btn_slimecity, self.btn_rand, self.btn_copy_room, self.btn_copy_ip):
            w.config(state=online_state)

        shown_ip = self.local_ip if self.show_ip_var.get() else mask_ip_address(self.local_ip)
        peer_tag = self.profile["peer_id"][:4].upper()
        build_tag = get_installed_build_tag()
        self.hdr_status_lbl.config(
            text=f"Endpoint: {shown_ip}:{DIRECT_UDP_PORT}   |   Peer ID: #{peer_tag}   |   Roster: {len(self.roster)} Heroes   |   Build: {build_tag} (v{P2P_PROTOCOL_VERSION})"
        )
        self.btn_toggle_ip.config(text="Hide IP" if self.show_ip_var.get() else "Show IP")

        if not is_online:
            self.target_entry.config(state="disabled")
            self.btn_auto.config(state="disabled")
            self.target_hint.config(
                text="OFFLINE Mode: P2P Bridge disabled (ENABLED=0) • Local Mock Backend on 127.0.0.1:8088 • Zero external traffic"
            )
            self.mode_badge.config(text="READY: OFFLINE SOLO", fg=self.amber)
            self.launch_btn.config(text="4. LAUNCH SLiMECORE (OFFLINE)", bg=self.amber, activebackground="#FFD080")
        else:
            self.mode_badge.config(text=f"READY: ONLINE P2P ({'HOST' if is_host else 'JOIN'})", fg=self.green)
            self.launch_btn.config(text="4. LAUNCH SLiMECORE (ONLINE P2P)", bg=self.green, activebackground="#20FFAB")
            if is_host:
                self.target_entry.config(state="disabled")
                self.btn_auto.config(state="disabled")
                self.target_hint.config(
                    text=f"Hosting on UDP 0.0.0.0:{DIRECT_UDP_PORT} + LAN (:7778) + MQTT (:1883) • Friends use AUTO or {shown_ip}:{DIRECT_UDP_PORT}"
                )
            else:
                self.target_entry.config(state="normal")
                self.btn_auto.config(state="normal")
                self.target_hint.config(
                    text="JOIN Target: keep 'AUTO' for Room-Code discovery (LAN + MQTT), or enter HostIP:7779 / Host #Tag"
                )

    def _toggle_ip_privacy(self):
        self.show_ip_var.set(not self.show_ip_var.get())
        self.profile["show_ip"] = bool(self.show_ip_var.get())
        self._refresh_mode_and_role_state()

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
        clean_root = GAME_ROOT.rstrip("\\/")
        res = subprocess.run(
            ["powershell.exe", "-ExecutionPolicy", "Bypass", "-NoProfile", "-File", updater, "-TargetDir", clean_root, "-CooldownMinutes", "0"],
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
            messagebox.showwarning("Nickname Required", "Please enter a non-blank Player Nickname (letters/numbers).")
            self.name_var.set(self.profile.get("display_name") or "CoreHunter")
            return

        selected_label = self.hero_var.get()
        chosen_hero = self.label_to_key.get(selected_label) or resolve_character_key(selected_label, self.roster)
        chosen_mode = "offline" if self.mode_var.get() == "offline" else "online"

        norm_room = normalize_room_code(self.room_var.get(), "")
        if chosen_mode == "online" and not norm_room:
            messagebox.showwarning("Room Code Required", "Please enter a Room Code (e.g. SLIMECITY) for Online P2P mode.")
            return
        if not norm_room:
            norm_room = "SLIMECITY"

        self.name_var.set(clean_name)
        self.room_var.set(norm_room)
        self.profile["character"] = chosen_hero
        self.profile["display_name"] = clean_name
        self.profile["mode"] = chosen_mode
        self.profile["role"] = self.role_var.get()
        self.profile["host_target"] = sanitize_host_target(self.target_var.get())
        self.profile["room_code"] = norm_room
        self.profile["windowed"] = bool(self.windowed_var.get())
        self.profile["resolution"] = self.res_var.get()

        if chosen_mode == "online" and self.profile["role"] == "host":
            self._copy_room_code()

        ok, msg = execute_p2p_launch(self.profile, dry_run=False)
        if ok:
            messagebox.showinfo("SLiMECORE Launched", msg)
            self.root.quit()
        else:
            messagebox.showerror("SLiMECORE Launch Error", msg)


def run_cli_prompt(prof: dict, dry_run: bool = False):
    roster = load_character_roster()
    print("==============================================================")
    print("  SLiMECORE — BRANDED P2P & OFFLINE LAUNCHER (CLI MODE)")
    print("==============================================================")
    print("Available Characters:")
    for idx, entry in enumerate(roster, start=1):
        print(f"  [{idx:2d}] {entry['key']:<12} — {entry['name']} ({entry['title']})")
    raw_hero = input(f"\n1. Select Character (# or name) [{prof.get('character', 'Basil')}]: ").strip()
    if raw_hero:
        if raw_hero.isdigit() and 1 <= int(raw_hero) <= len(roster):
            prof["character"] = roster[int(raw_hero) - 1]["key"]
        else:
            prof["character"] = resolve_character_key(raw_hero, roster)
    else:
        prof["character"] = resolve_character_key(prof.get("character", "Basil"), roster)

    while True:
        raw_name = input(f"2. Player Nickname [{prof['display_name']}]: ").strip()
        candidate = sanitize_display_name(raw_name, "") if raw_name else sanitize_display_name(prof["display_name"], "CoreHunter")
        if candidate:
            prof["display_name"] = candidate
            break
        print("   [!] Nickname cannot be blank. Please enter letters or numbers.")

    raw_mode = input(f"3. Network Mode (online/offline) [{prof.get('mode', 'online')}]: ").strip().lower()
    if raw_mode in ("online", "offline"):
        prof["mode"] = raw_mode

    if prof.get("mode") != "offline":
        raw_role = input(f"   3a. Online Role (host/join) [{prof['role']}]: ").strip().lower()
        if raw_role in ("host", "join"):
            prof["role"] = raw_role

        if prof["role"] == "join":
            raw_target = input(f"   3b. Host Target (AUTO or IP:7779) [{prof['host_target']}]: ").strip()
            if raw_target:
                prof["host_target"] = sanitize_host_target(raw_target)
        else:
            prof["host_target"] = "AUTO"

        raw_room = input(f"   3c. Special Room Code [{prof['room_code']}]: ").strip()
        if raw_room:
            prof["room_code"] = normalize_room_code(raw_room, prof["room_code"])
        else:
            prof["room_code"] = normalize_room_code(prof["room_code"])

    print("\n4. Launching SLiMECORE...")
    ok, msg = execute_p2p_launch(prof, dry_run=dry_run)
    print(msg)
    sys.exit(0 if ok else 1)


def main():
    ap = argparse.ArgumentParser(description="SLiMECORE Branded P2P & Offline Launcher")
    ap.add_argument("--cli", action="store_true", help="Use terminal prompts instead of Tkinter GUI")
    ap.add_argument("--dry-run", action="store_true", help="Validate config + mock backend health without spawning game binary")
    ap.add_argument("--skip-autoupdate", action="store_true", help="Internal flag set after auto-updater self-restart")
    ap.add_argument("--check-update", action="store_true", help="Handled by .bat wrapper to force startup update check")
    ap.add_argument("--hero", "--character", dest="hero", default="", help="Character key or name from roster")
    ap.add_argument("--name", default="", help="Player nickname (validated, never blank)")
    ap.add_argument("--mode", default="", help="Launch mode: online or offline")
    ap.add_argument("--role", default="", help="Online session role: host or join")
    ap.add_argument("--target", default="", help="Host target: AUTO or IP:7779")
    ap.add_argument("--room", default="", help="Online room code (e.g. SLIMECITY)")
    args = ap.parse_args()

    roster = load_character_roster()
    prof = load_profile()
    if args.hero:
        prof["character"] = resolve_character_key(args.hero, roster)
    if args.name:
        prof["display_name"] = sanitize_display_name(args.name, prof["display_name"])
    if args.mode.lower() in ("online", "offline"):
        prof["mode"] = args.mode.lower()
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
