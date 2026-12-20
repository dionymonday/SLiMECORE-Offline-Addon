#!/usr/bin/env python3
"""
================================================================================
SLiMECORE - 24/7 ENDLESS 3v3 AI MATCH DIRECTOR & STREAM MANAGER
================================================================================
Runs continuous, unattended 3v3 AI vs AI matches back-to-back:
  * Pure Spectator Mode (?SpectatorOnly=1): Spawns user as ASWSpectator, NOT a player
  * Full 6 AI Bots (3v3 Blue vs Red) on Metropolitan Assault (Meta_Assault_AI)
  * Fast 8s Locker Warmup & Randomized Hero Picks every match (DA_SiegeConfig / BP_GameMode_Siege)
  * Auto-Camera Broadcast Mode or Manual Spectator Camera (LMB/N/P/1-6/RMB/WASD)
  * Background Win32 Message Dispatch (PostMessageW) when Auto-Camera or Fighter mode is active
  * Built-in crash/freeze watchdog and memory cleanup for 24/7 live streaming
  * Real-time HTML5 esports broadcast overlay telemetry (current_match.json)
================================================================================
"""

import os
import sys
import time
import random
import struct
import shutil
import ctypes
from ctypes import wintypes
import argparse
import subprocess
import json
from datetime import datetime

# Win32 API functions
user32 = ctypes.windll.user32
kernel32 = ctypes.windll.kernel32

# Windows Message Constants
WM_ACTIVATE    = 0x0006
WA_ACTIVE      = 1
WM_SETFOCUS    = 0x0007
WM_ACTIVATEAPP = 0x001C
WM_KEYDOWN     = 0x0100
WM_KEYUP       = 0x0101
WM_CHAR        = 0x0102
WM_LBUTTONDOWN = 0x0201
WM_LBUTTONUP   = 0x0202
WM_RBUTTONDOWN = 0x0204
WM_RBUTTONUP   = 0x0205
MK_LBUTTON     = 0x0001
MK_RBUTTON     = 0x0002

# Virtual Key Codes
VK_SPACE   = 0x20
VK_LEFT    = 0x25   # Camera turn left
VK_RIGHT   = 0x27   # Camera turn right
VK_1       = 0x31   # FollowPlayer_One
VK_2       = 0x32   # FollowPlayer_Two
VK_3       = 0x33   # FollowPlayer_Three
VK_4       = 0x34   # FollowPlayer_Four
VK_5       = 0x35   # FollowPlayer_Five
VK_6       = 0x36   # FollowPlayer_Six
VK_A       = 0x41
VK_C       = 0x43
VK_D       = 0x44
VK_E       = 0x45
VK_F       = 0x46
VK_M       = 0x4D   # ToggleFollowPlayer
VK_N       = 0x4E   # FollowNextPlayer
VK_P       = 0x50   # FollowPreviousPlayer
VK_Q       = 0x51
VK_R       = 0x52
VK_S       = 0x53
VK_W       = 0x57
VK_X       = 0x58   # ToggleBuyPhaseReady
VK_F1      = 0x70   # CHEAT_SetInputModeGameOnly; ResetIgnoreMoveInput; ResetIgnoreLookInput
VK_F2      = 0x71   # CHEAT_SkipRoundState
VK_F3      = 0x72   # CHEAT_ToggleCooldowns
VK_F4      = 0x73   # CHEAT_ToggleSpectate
VK_F7      = 0x76   # CHEAT_Suicide (enters ASWSpectator broadcast camera)
VK_F8      = 0x77   # CHEAT_AddBotsToMatch 6
VK_F12     = 0x7B   # CHEAT_ToggleAutoWalk
VK_LSHIFT  = 0xA0
VK_OEM_4   = 0xDB   # LeftBracket backup PrimaryFire

# Determine Game Root
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if os.path.exists(os.path.join(SCRIPT_DIR, "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe")):
    GAME_ROOT = SCRIPT_DIR
elif os.path.exists(os.path.join(SCRIPT_DIR, "SLIMECORE Playtest", "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe")):
    GAME_ROOT = os.path.join(SCRIPT_DIR, "SLIMECORE Playtest")
else:
    GAME_ROOT = SCRIPT_DIR

EXE_PATH = os.path.join(GAME_ROOT, "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe")
BACKEND_EXE = os.path.join(GAME_ROOT, "SLiMECORE_Backend.exe")
LOG_PATH = os.path.join(GAME_ROOT, "GASShooter", "Saved", "Logs", "GASShooter.log")
SIEGE_UEXP_PATH = os.path.join(GAME_ROOT, "GASShooter", "Content", "Gameplay", "Modes", "MTRB", "ModeVariants", "BP_GameMode_Siege.uexp")
SIEGE_BAK_PATH = os.path.join(GAME_ROOT, "GASShooter", "Content", "Gameplay", "Modes", "MTRB", "ModeVariants", "BP_GameMode_Siege.uexp.bak")
ADDAI_UEXP_PATH = os.path.join(GAME_ROOT, "GASShooter", "Content", "Gameplay", "Modes", "MTRB", "ModeVariants", "BP_ModeComponent_AddAI.uexp")
ADDAI_BAK_PATH = ADDAI_UEXP_PATH + ".bak"
SIEGE_CFG_UEXP_PATH = os.path.join(GAME_ROOT, "GASShooter", "Content", "Gameplay", "Modes", "MTRB", "ModeVariants", "DA_SiegeConfig.uexp")
SIEGE_CFG_BAK_PATH = SIEGE_CFG_UEXP_PATH + ".bak"
ASSETS_DIR = os.path.join(GAME_ROOT, "CorehunterStudio_Assets")
JSON_OUTPUT_PATH = os.path.join(ASSETS_DIR, "current_match.json")
ROOT_JSON_PATH = os.path.join(GAME_ROOT, "current_match.json")

# Canonical playable hero roster for 3v3 Siege
HEROES = {
    "anise": {
        "id": 0,
        "name": "Anise",
        "title": "Speedster / Flanker",
        "role": "Scout",
        "icon": "Anise.png",
        "bytes": bytes.fromhex("00 00 00 00 00 00 00 00 2c 00 00 00 00 00 00 00 00 00 00 00"),
        "color": "#00E5FF",
    },
    "basil": {
        "id": 1,
        "name": "Basil",
        "title": "Heavy Support / Tank",
        "role": "Tank / Support",
        "icon": "Basil.png",
        "bytes": bytes.fromhex("01 00 00 00 00 00 00 00 2d 00 00 00 00 00 00 00 00 00 00 00"),
        "color": "#10B981",
    },
    "calico": {
        "id": 2,
        "name": "Calico",
        "title": "Stealth Assassin",
        "role": "Assassin",
        "icon": "Calico.png",
        "bytes": bytes.fromhex("02 00 00 00 00 00 00 00 2e 00 00 00 00 00 00 00 00 00 00 00"),
        "color": "#EC4899",
    },
    "knight": {
        "id": 3,
        "name": "Claypool (Knight)",
        "title": "Melee Defender",
        "role": "Defender",
        "icon": "Knight.png",
        "bytes": bytes.fromhex("03 00 00 00 00 00 00 00 2f 00 00 00 00 00 00 00 00 00 00 00"),
        "color": "#F59E0B",
    },
    "scanner": {
        "id": 4,
        "name": "Scanner",
        "title": "Sniper / Tech Recon",
        "role": "Sniper",
        "icon": "Scanner.png",
        "bytes": bytes.fromhex("04 00 00 00 00 00 00 00 30 00 00 00 00 00 00 00 00 00 00 00"),
        "color": "#6366F1",
    },
    "nova": {
        "id": 5,
        "name": "Nova (Hatch)",
        "title": "Energy Mage / CC",
        "role": "Mage / CC",
        "icon": "Nova.png",
        "bytes": bytes.fromhex("05 00 00 00 00 00 00 00 31 00 00 00 00 00 00 00 00 00 00 00"),
        "color": "#A855F7",
    },
}

# Strict 3v3 Map Configuration (Full Live Siege Map with Altars, Neutral Events, Creeps & Corewalkers)
MAP_SECTION_3V3 = {
    "name": "Metropolitan Assault (Full Siege)",
    "subtitle": "3v3 Full Live Siege Scrimmage",
    "path": "/Game/Maps/Assault/Meta_Assault",
    "altars": ["Ocean Altar", "Electric Altar", "Fire Altar", "Ocean Altar", "Electric Altar"],
}

# --- Background Win32 Input Dispatch ---
# Uses PostMessageW directly to the game window handle (HWND).
# This NEVER touches the user's desktop focus or types into other open apps!

def find_game_hwnd(pid=None):
    """Finds the main UnrealWindow handle of the running game client."""
    exact_hwnd = None
    fallback_hwnd = None

    def enum_cb(hwnd, lparam):
        nonlocal exact_hwnd, fallback_hwnd
        if not user32.IsWindowVisible(hwnd):
            return True
        cls_buff = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(hwnd, cls_buff, 256)
        cname = cls_buff.value
        buff = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(hwnd, buff, 512)
        title = buff.value

        if "UnrealWindow" not in cname and "Slimecore" not in title:
            return True

        lp_pid = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(lp_pid))
        if pid:
            if lp_pid.value == pid:
                exact_hwnd = hwnd
                return False
            if "UnrealWindow" in cname and "Slimecore" in title and not fallback_hwnd:
                fallback_hwnd = hwnd
        else:
            exact_hwnd = hwnd
            return False
        return True

    WNDENUMPROC = ctypes.WINFUNCTYPE(ctypes.c_bool, wintypes.HWND, wintypes.LPARAM)
    user32.EnumWindows(WNDENUMPROC(enum_cb), 0)
    return exact_hwnd or fallback_hwnd

def ensure_unreal_active(hwnd):
    """Keeps UE5 FWindowsApplication bAppIsActive=True via background activation messages without stealing foreground focus."""
    if not hwnd:
        return
    try:
        user32.PostMessageW(hwnd, WM_ACTIVATEAPP, 1, 0)
        user32.PostMessageW(hwnd, WM_ACTIVATE, WA_ACTIVE, 0)
        user32.PostMessageW(hwnd, WM_SETFOCUS, 0, 0)
    except Exception:
        pass

def post_key_down(hwnd, vk):
    """Sends keydown directly to the game window message queue without stealing focus."""
    if not hwnd:
        return
    try:
        ensure_unreal_active(hwnd)
        scan = user32.MapVirtualKeyA(vk, 0)
        lparam = 1 | (scan << 16)
        user32.PostMessageW(hwnd, WM_KEYDOWN, vk, lparam)
    except Exception:
        pass

def post_key_up(hwnd, vk):
    """Sends keyup directly to the game window message queue without stealing focus."""
    if not hwnd:
        return
    try:
        scan = user32.MapVirtualKeyA(vk, 0)
        lparam = 1 | (scan << 16) | (1 << 30) | (1 << 31)
        user32.PostMessageW(hwnd, WM_KEYUP, vk, lparam)
    except Exception:
        pass

def post_tap_key(hwnd, vk, duration=0.08):
    """Taps a virtual key directly in the game process in the background."""
    if not hwnd:
        return
    ensure_unreal_active(hwnd)
    post_key_down(hwnd, vk)
    time.sleep(duration)
    post_key_up(hwnd, vk)

def post_mouse_fire(hwnd, duration=0.25):
    """Triggers primary weapon fire burst via background PostMessage without touching user cursor."""
    if not hwnd:
        return
    try:
        ensure_unreal_active(hwnd)
        user32.PostMessageW(hwnd, WM_LBUTTONDOWN, MK_LBUTTON, 0)
        post_key_down(hwnd, VK_OEM_4)
        time.sleep(duration)
        post_key_up(hwnd, VK_OEM_4)
        user32.PostMessageW(hwnd, WM_LBUTTONUP, 0, 0)
    except Exception:
        pass

def release_all_keys(hwnd):
    """Safely releases all held keys and mouse buttons on the game window."""
    if not hwnd:
        return
    for vk in [VK_W, VK_A, VK_S, VK_D, VK_SPACE, VK_LSHIFT, VK_LEFT, VK_RIGHT, VK_OEM_4]:
        post_key_up(hwnd, vk)
    try:
        user32.PostMessageW(hwnd, WM_LBUTTONUP, 0, 0)
        user32.PostMessageW(hwnd, WM_RBUTTONUP, 0, 0)
    except Exception:
        pass

def ensure_backend_running():
    """Verifies that the offline backend service is active on port 8080."""
    try:
        tasks = subprocess.check_output('tasklist /FI "IMAGENAME eq SLiMECORE_Backend.exe"', shell=True).decode('latin1', errors='ignore')
        if "SLiMECORE_Backend.exe" not in tasks:
            if os.path.exists(BACKEND_EXE):
                print("[Director] Launching SLiMECORE Offline Backend...")
                subprocess.Popen([BACKEND_EXE], creationflags=0x00000008 if os.name == 'nt' else 0)
                time.sleep(1.5)
    except Exception as e:
        print(f"[Director] Backend check error: {e}")

def randomize_hero_picks():
    """
    Randomizes picks for Team 1 (Slots 0, 1, 2) and Team 2 (Slots 3, 4, 5).
    Safely patches BP_GameMode_Siege.uexp at 0x182.
    """
    if not os.path.exists(SIEGE_UEXP_PATH):
        print(f"[Randomizer] Error: File not found {SIEGE_UEXP_PATH}")
        return None, None

    if not os.path.exists(SIEGE_BAK_PATH):
        try:
            with open(SIEGE_UEXP_PATH, "rb") as f_in, open(SIEGE_BAK_PATH, "wb") as f_out:
                f_out.write(f_in.read())
            print(f"[Randomizer] Created backup at {SIEGE_BAK_PATH}")
        except Exception as e:
            print(f"[Randomizer] Warning creating backup: {e}")

    keys = list(HEROES.keys())
    random.shuffle(keys)
    team1_keys = keys[:3]
    team2_keys = keys[3:6]

    team1_heroes = [HEROES[k] for k in team1_keys]
    team2_heroes = [HEROES[k] for k in team2_keys]

    all_slots = team1_heroes + team2_heroes

    try:
        with open(SIEGE_UEXP_PATH, "r+b") as f:
            f.seek(0x182)
            for hero in all_slots:
                f.write(hero["bytes"])
    except Exception as e:
        print(f"[Randomizer] Error patching heroes: {e}")

    return team1_heroes, team2_heroes

def configure_spectator_ai_mode(enable_spectator=True, lobby_seconds=8.0, starting_seconds=4.0):
    """
    Configures game mode assets for True Spectator AI vs AI (6 AI bots, fast warmup)
    or restores normal Play vs AI defaults (5 bots + 1 player, 50s/10s timers).
    """
    if os.path.exists(ADDAI_UEXP_PATH):
        try:
            if not os.path.exists(ADDAI_BAK_PATH):
                shutil.copy2(ADDAI_UEXP_PATH, ADDAI_BAK_PATH)
            if enable_spectator:
                with open(ADDAI_UEXP_PATH, "rb") as f:
                    addai_data = bytearray(f.read())
                if len(addai_data) >= 0xd3a and addai_data[0xd35] == 0x1d and addai_data[0xd36] in (0x00, 0x01) and addai_data[0xd37:0xd3a] == b"\x00\x00\x00":
                    addai_data[0xd36] = 0x00
                    with open(ADDAI_UEXP_PATH, "wb") as f:
                        f.write(addai_data)
            else:
                if os.path.exists(ADDAI_BAK_PATH):
                    shutil.copy2(ADDAI_BAK_PATH, ADDAI_UEXP_PATH)
                else:
                    with open(ADDAI_UEXP_PATH, "rb") as f:
                        addai_data = bytearray(f.read())
                    if len(addai_data) >= 0xd3a and addai_data[0xd35] == 0x1d and addai_data[0xd36] in (0x00, 0x01) and addai_data[0xd37:0xd3a] == b"\x00\x00\x00":
                        addai_data[0xd36] = 0x01
                        with open(ADDAI_UEXP_PATH, "wb") as f:
                            f.write(addai_data)
        except Exception as e:
            print(f"[SpectatorConfig] Warning updating BP_ModeComponent_AddAI.uexp: {e}")

    if os.path.exists(SIEGE_CFG_UEXP_PATH):
        try:
            if not os.path.exists(SIEGE_CFG_BAK_PATH):
                shutil.copy2(SIEGE_CFG_UEXP_PATH, SIEGE_CFG_BAK_PATH)
            if enable_spectator:
                with open(SIEGE_CFG_UEXP_PATH, "rb") as f:
                    cfg_data = bytearray(f.read())
                if len(cfg_data) >= 0x90:
                    cfg_data[0x72:0x76] = struct.pack("<f", float(lobby_seconds))
                    cfg_data[0x8c:0x90] = struct.pack("<f", float(starting_seconds))
                    with open(SIEGE_CFG_UEXP_PATH, "wb") as f:
                        f.write(cfg_data)
            else:
                if os.path.exists(SIEGE_CFG_BAK_PATH):
                    shutil.copy2(SIEGE_CFG_BAK_PATH, SIEGE_CFG_UEXP_PATH)
                else:
                    with open(SIEGE_CFG_UEXP_PATH, "rb") as f:
                        cfg_data = bytearray(f.read())
                    if len(cfg_data) >= 0x90:
                        cfg_data[0x72:0x76] = struct.pack("<f", 50.0)
                        cfg_data[0x8c:0x90] = struct.pack("<f", 10.0)
                        with open(SIEGE_CFG_UEXP_PATH, "wb") as f:
                            f.write(cfg_data)
        except Exception as e:
            print(f"[SpectatorConfig] Warning updating DA_SiegeConfig.uexp: {e}")

def update_stream_data(match_num, status, round_num, altar_name, team1, team2, elapsed, last_winner=None, last_kill=None):
    """Writes real-time match data for the OBS browser overlay and text feeds."""
    data = {
        "match_number": match_num,
        "mode": "3v3 Competitive Scrimmage",
        "status": status,
        "map_name": MAP_SECTION_3V3["name"],
        "map_subtitle": MAP_SECTION_3V3["subtitle"],
        "map_path": MAP_SECTION_3V3["path"],
        "current_round": round_num,
        "max_rounds": 5,
        "altar": altar_name,
        "elapsed_seconds": int(elapsed),
        "last_winner": last_winner or "",
        "last_kill": last_kill or "",
        "updated_at": datetime.now().strftime("%H:%M:%S"),
        "team1": {
            "name": "BLUE TEAM",
            "score": 0,
            "heroes": [
                {
                    "name": h["name"],
                    "title": h["title"],
                    "role": h["role"],
                    "icon": h["icon"],
                    "color": h["color"]
                } for h in team1
            ]
        },
        "team2": {
            "name": "RED TEAM",
            "score": 0,
            "heroes": [
                {
                    "name": h["name"],
                    "title": h["title"],
                    "role": h["role"],
                    "icon": h["icon"],
                    "color": h["color"]
                } for h in team2
            ]
        }
    }

    for target in [JSON_OUTPUT_PATH, ROOT_JSON_PATH]:
        try:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "w", encoding="utf-8") as f:
                json.dump(data, f, indent=2)
        except Exception:
            pass

    try:
        t1_str = ", ".join([h["name"] for h in team1])
        t2_str = ", ".join([h["name"] for h in team2])
        match_title = f"MATCH #{match_num}: [BLUE] {t1_str}  VS  [RED] {t2_str}"
        with open(os.path.join(GAME_ROOT, "stream_match_title.txt"), "w", encoding="utf-8") as f:
            f.write(match_title)
        with open(os.path.join(GAME_ROOT, "stream_status.txt"), "w", encoding="utf-8") as f:
            f.write(f"{status} | {MAP_SECTION_3V3['name']} | {altar_name}")
    except Exception:
        pass

def parse_hero_kill(line):
    """Extracts human-readable elimination text for hero/bot kills from HandleDeathEvents()."""
    if "HandleDeathEvents() : Kill:" not in line or "AI." not in line:
        return None
    try:
        tail = line.split("HandleDeathEvents() : Kill:", 1)[1].strip()
        if "BP_Minion_" in tail or "BP_LDGCB_DebrisSpawn" in tail:
            return None
        parts = tail.split(" killed ")
        if len(parts) != 2:
            return None
        killer = parts[0].strip() or "Arena Hazard"
        rest = parts[1].split(" via ")
        victim = rest[0].strip()
        weapon = rest[1].strip() if len(rest) > 1 else ""
        if weapon:
            return f"{killer} eliminated {victim} ({weapon})"
        return f"{killer} eliminated {victim}"
    except Exception:
        return None

def run_247_stream(args):
    cam_mode = getattr(args, "cam", "spectate")
    manual_cam = getattr(args, "manual_cam", False)
    single_match = getattr(args, "once", False)
    if cam_mode == "spectate":
        if manual_cam:
            mode_desc = "Pure AI vs AI Manual Spectator (6 AI Bots 3v3 | LMB/N/P/1-6/RMB/WASD)"
        else:
            mode_desc = "Pure AI vs AI Broadcast Spectator (6 AI Bots 3v3 | Auto-Camera)"
    else:
        mode_desc = "Autonomous Bot Fighter + Auto-Spectate"
    print("=" * 79)
    print("      SLiMECORE 24/7 ENDLESS 3v3 AI MATCH DIRECTOR & STREAM MANAGER")
    print("=" * 79)
    print(f" Game Directory : {GAME_ROOT}")
    print(f" Mode           : 3v3 AI vs AI (Metropolitan Assault)")
    print(f" Camera Mode    : {mode_desc}")
    print(f" Resolution     : {args.res}")
    print(f" Match Timeout  : {args.timeout}s ({args.timeout // 60} min)")
    print(f" Spectator URL  : {'?SpectatorOnly=1 (Pure ASWSpectator)' if cam_mode == 'spectate' else 'Player Pawn'}")
    print(f" Stream Overlay : http://127.0.0.1:8080/stream_overlay.html")
    print(f" Local Overlay  : file:///{os.path.join(ASSETS_DIR, 'stream_overlay.html').replace(os.sep, '/')}")
    print("=" * 79)
    print("\n[Director] Initializing 24/7 Match Loop... Press Ctrl+C anytime to stop.\n")

    ensure_backend_running()
    match_counter = 1

    try:
        while True:
            # 1. Configure Spectator AI vs AI mode (6 bots + 8s/4s timers) or normal mode, and randomize picks
            configure_spectator_ai_mode(enable_spectator=(cam_mode == "spectate"))
            team1, team2 = randomize_hero_picks()
            if not team1 or not team2:
                print("[Randomizer] Fallback to default picks")
                team1 = [HEROES["scanner"], HEROES["knight"], HEROES["anise"]]
                team2 = [HEROES["basil"], HEROES["calico"], HEROES["nova"]]

            t1_names = [h["name"] for h in team1]
            t2_names = [h["name"] for h in team2]

            print("-" * 79)
            print(f" >>> STARTING 3v3 MATCH #{match_counter}")
            print(f" Arena Map : {MAP_SECTION_3V3['name']} ({MAP_SECTION_3V3['subtitle']})")
            print(f" BLUE TEAM : {' + '.join(t1_names)}")
            print(f" RED TEAM  : {' + '.join(t2_names)}")
            print("-" * 79)

            current_round = 1
            current_altar = MAP_SECTION_3V3["altars"][0]
            last_kill = ""
            update_stream_data(match_counter, "MATCH INTRO / WARMUP", current_round, current_altar, team1, team2, 0, last_kill=last_kill)

            # 2. Build clean launch arguments (no embedded quotes around -ExecCmds value)
            res_x, res_y = args.res.lower().split("x")
            if cam_mode == "spectate":
                map_url = MAP_SECTION_3V3["path"] + "?SpectatorOnly=1"
                exec_cmds = "-ExecCmds=CHEAT_AddBotsToMatch 6; CHEAT_SetInputModeGameOnly; ResetIgnoreMoveInput; ResetIgnoreLookInput"
            else:
                map_url = MAP_SECTION_3V3["path"]
                exec_cmds = "-ExecCmds=CHEAT_AddBotsToMatch 5; CHEAT_SetInputModeGameOnly; CHEAT_SetTeam 0; ResetIgnoreMoveInput; ResetIgnoreLookInput"

            launch_args = [
                EXE_PATH,
                map_url,
                "-game",
                "-windowed",
                f"-ResX={res_x}",
                f"-ResY={res_y}",
                "-nosteam",
                exec_cmds,
            ]

            # Clear stale log before launch so we read the new session from byte 0
            try:
                if os.path.exists(LOG_PATH):
                    os.remove(LOG_PATH)
            except Exception:
                pass
            log_offset = 0

            # Launch the game process
            ensure_backend_running()
            game_proc = subprocess.Popen(launch_args)
            game_hwnd = None
            start_time = time.time()

            # State tracking
            in_lobby = False
            lobby_enter_time = 0.0
            round_starting = False
            round_combat_active = False
            round_begun_time = 0.0
            spectate_locked = False
            local_pawn_dead = False
            match_finished = False
            pending_kill_cam_at = 0.0

            # Bot timer trackers
            last_ready_check = 0.0
            last_spectate_cycle = 0.0
            last_unstick_time = 0.0
            last_slide_time = 0.0
            last_jump_time = 0.0
            last_strafe_time = 0.0
            last_ability1_time = 0.0
            last_ability2_time = 0.0
            last_ultimate_time = 0.0
            last_reload_time = 0.0
            last_fire_time = 0.0
            last_turn_time = 0.0
            w_held = False

            print(f"[Director] Game launched (PID {game_proc.pid}). Waiting for level load and {'spectator' if cam_mode == 'spectate' else 'locker room'}...")

            # Match Supervision Loop
            while game_proc.poll() is None:
                now = time.time()
                elapsed = now - start_time

                # Find and cache game HWND
                if not game_hwnd:
                    game_hwnd = find_game_hwnd(game_proc.pid)

                # Safety Timeout
                if elapsed > args.timeout:
                    print(f"[Director] Match #{match_counter} reached timeout ({args.timeout}s). Advancing.")
                    match_finished = True
                    break

                # Read new log events
                if os.path.exists(LOG_PATH):
                    try:
                        curr_size = os.path.getsize(LOG_PATH)
                        if curr_size < log_offset:
                            log_offset = 0
                        if curr_size > log_offset:
                            with open(LOG_PATH, "r", encoding="utf-8", errors="ignore") as f:
                                f.seek(log_offset)
                                new_text = f.read()
                                log_offset = f.tell()

                            for line in new_text.splitlines():
                                # 1. Locker room reached
                                if "State.MTRB.RoundLobby" in line:
                                    in_lobby = True
                                    lobby_enter_time = now
                                    round_starting = False
                                    round_combat_active = False
                                    spectate_locked = False
                                    local_pawn_dead = False
                                    if cam_mode == "fighter":
                                        release_all_keys(game_hwnd)
                                        w_held = False
                                    update_stream_data(match_counter, f"ROUND {current_round} WARMUP", current_round, current_altar, team1, team2, elapsed, last_kill=last_kill)

                                # 2. Round active with arena/altar
                                if "Round " in line and " activated with arena" in line:
                                    try:
                                        r_num = int(line.split("Round ")[1].split(" ")[0])
                                        current_round = r_num
                                        if current_round - 1 < len(MAP_SECTION_3V3["altars"]):
                                            current_altar = MAP_SECTION_3V3["altars"][current_round - 1]
                                        print(f"[Match #{match_counter}] Round {current_round} active at {current_altar}")
                                        update_stream_data(match_counter, f"ROUND {current_round} READY", current_round, current_altar, team1, team2, elapsed, last_kill=last_kill)
                                    except Exception:
                                        pass

                                # 3. Detect altar tag
                                if "DetermineSiegeAltars" in line and "Round" in line:
                                    try:
                                        parts = line.split("Round ")
                                        if len(parts) > 1:
                                            altar_part = parts[1]
                                            altar_clean = altar_part.split(".")[-1].replace("Altar", " Altar").strip()
                                            current_altar = altar_clean
                                    except Exception:
                                        pass

                                # 4. Arena sublevel loading (TEST)
                                if "Changing sublevel to \"TEST\"" in line or "State.MTRB.RoundStarting" in line:
                                    in_lobby = False
                                    round_starting = True
                                    print(f"[Match #{match_counter}] Entering Combat Arena ({current_altar})...")

                                # 5. Doors open & combat begins
                                if "State.MTRB.RoundBegun" in line or "State.MTRB.RoundActive" in line:
                                    in_lobby = False
                                    round_starting = False
                                    round_combat_active = True
                                    round_begun_time = now
                                    spectate_locked = False
                                    local_pawn_dead = False
                                    if cam_mode == "fighter" and game_hwnd:
                                        post_tap_key(game_hwnd, VK_F1, 0.05)
                                        post_tap_key(game_hwnd, VK_F3, 0.05)
                                    print(f"[Match #{match_counter}] Round {current_round} doors opened! Combat engaged at {current_altar}")
                                    update_stream_data(match_counter, f"LIVE COMBAT (Round {current_round})", current_round, current_altar, team1, team2, elapsed, last_kill=last_kill)

                                # 6. Track local pawn entering spectator state
                                if "PawnPendingDestroy" in line or "StartSpectating" in line:
                                    local_pawn_dead = True
                                    if cam_mode == "fighter":
                                        release_all_keys(game_hwnd)
                                        w_held = False
                                    if not spectate_locked and game_hwnd:
                                        spectate_locked = True
                                        last_spectate_cycle = now

                                # 7. Parse AI hero kills
                                kill_str = parse_hero_kill(line)
                                if kill_str:
                                    last_kill = kill_str
                                    pending_kill_cam_at = now + 1.5
                                    print(f"[Match #{match_counter}] {kill_str}")
                                    update_stream_data(match_counter, f"LIVE COMBAT (Round {current_round})", current_round, current_altar, team1, team2, elapsed, last_kill=last_kill)

                                # 8. Round completed
                                if "State.MTRB.RoundComplete" in line:
                                    round_combat_active = False
                                    in_lobby = False
                                    round_starting = False
                                    spectate_locked = False
                                    if cam_mode == "fighter":
                                        release_all_keys(game_hwnd)
                                        w_held = False
                                    print(f"[Match #{match_counter}] Round {current_round} complete! Returning to Locker Room...")
                                    update_stream_data(match_counter, f"ROUND {current_round} FINISHED", current_round, current_altar, team1, team2, elapsed, last_kill=last_kill)

                                # 9. Match victory condition
                                if "WaitingPostMatch" in line or "ArenaCompleted" in line or "HandleGameEnd" in line:
                                    print(f"[Match #{match_counter}] Match victory condition met!")
                                    match_finished = True
                                    break
                    except Exception:
                        pass

                if match_finished:
                    break

                # Fallback: if RoundLobby was missed early on launch
                if elapsed > 28 and current_round == 1 and not round_combat_active and not round_starting and not in_lobby:
                    in_lobby = True
                    lobby_enter_time = now

                # --- AUTOMATED ACTION 1: LOCKER ROOM SKIP VIA BACKGROUND POSTMESSAGE ---
                if cam_mode == "fighter":
                    if in_lobby and (now - lobby_enter_time >= 2.5) and (now - last_ready_check >= 3.5):
                        if game_hwnd:
                            print(f"[Match #{match_counter}] Locker room: Sending ready-up & skip (PostMessage)...")
                            post_tap_key(game_hwnd, VK_F1, 0.06)
                            time.sleep(0.06)
                            post_tap_key(game_hwnd, VK_X, 0.08)
                            time.sleep(0.08)
                            post_tap_key(game_hwnd, VK_F2, 0.08)
                            last_ready_check = now
                else:
                    # Spectator mode uses DA_SiegeConfig 8s warmup; only send F2 fallback if lobby stalls past 14s
                    if in_lobby and (now - lobby_enter_time >= 14.0) and (now - last_ready_check >= 5.0):
                        if game_hwnd:
                            print(f"[Match #{match_counter}] Locker room fallback: Skipping stalled lobby (F2)...")
                            post_tap_key(game_hwnd, VK_F2, 0.08)
                            last_ready_check = now

                # --- AUTOMATED ACTION 2: AI VS AI CAMERA / BOT CONTROLLER ---
                if round_combat_active and game_hwnd:
                    if cam_mode == "spectate":
                        if not manual_cam:
                            # Lock onto live AI bot 1.5s after combat starts (already spawned as ASWSpectator via ?SpectatorOnly=1)
                            if not spectate_locked and (now - round_begun_time >= 1.5):
                                print(f"[Match #{match_counter}] Attaching Broadcast Spectator camera to live AI bots...")
                                post_tap_key(game_hwnd, VK_F1, 0.05)
                                time.sleep(0.05)
                                post_tap_key(game_hwnd, VK_1, 0.08)
                                time.sleep(0.08)
                                post_tap_key(game_hwnd, VK_N, 0.08)
                                spectate_locked = True
                                last_spectate_cycle = now
                            elif spectate_locked:
                                if pending_kill_cam_at > 0 and now >= pending_kill_cam_at:
                                    post_tap_key(game_hwnd, VK_N, 0.08)
                                    pending_kill_cam_at = 0.0
                                    last_spectate_cycle = now
                                elif now - last_spectate_cycle >= 10.0:
                                    post_tap_key(game_hwnd, random.choice([VK_N, VK_N, VK_1, VK_2, VK_3, VK_4, VK_5, VK_6]), 0.08)
                                    last_spectate_cycle = now
                    else:
                        # Mode B: Autonomous Bot Fighter (with auto-spectate on death)
                        if local_pawn_dead:
                            if now - last_spectate_cycle >= 8.0:
                                post_tap_key(game_hwnd, VK_N, 0.08)
                                last_spectate_cycle = now
                        else:
                            if now - last_unstick_time > 6.0:
                                post_tap_key(game_hwnd, VK_F1, 0.05)
                                last_unstick_time = now

                            if not w_held:
                                post_key_down(game_hwnd, VK_W)
                                w_held = True

                            if now - last_slide_time > 2.5:
                                post_tap_key(game_hwnd, VK_LSHIFT, 0.12)
                                last_slide_time = now

                            if now - last_jump_time > 4.0:
                                post_tap_key(game_hwnd, VK_SPACE, 0.10)
                                last_jump_time = now

                            if now - last_strafe_time > 4.5:
                                post_tap_key(game_hwnd, random.choice([VK_A, VK_D]), 0.15)
                                last_strafe_time = now

                            if now - last_ability1_time > 9.0:
                                post_tap_key(game_hwnd, VK_F, 0.08)
                                last_ability1_time = now

                            if now - last_ability2_time > 14.0:
                                post_tap_key(game_hwnd, VK_E, 0.08)
                                last_ability2_time = now

                            if now - last_ultimate_time > 30.0:
                                post_tap_key(game_hwnd, VK_Q, 0.08)
                                last_ultimate_time = now

                            if now - last_reload_time > 12.0:
                                post_tap_key(game_hwnd, VK_R, 0.08)
                                last_reload_time = now

                            if now - last_fire_time > 1.8:
                                post_mouse_fire(game_hwnd, 0.25)
                                last_fire_time = now

                            if now - last_turn_time > 2.2:
                                post_tap_key(game_hwnd, random.choice([VK_LEFT, VK_RIGHT]), 0.18)
                                last_turn_time = now

                time.sleep(0.1)

            # Release keys upon match finish
            if cam_mode == "fighter":
                release_all_keys(game_hwnd)

            # Post-Match Celebration & Scoreboard (skip wait if user manually closed a --once window)
            print(f"[Director] Match #{match_counter} finished! Duration: {int(time.time() - start_time)} seconds.")
            update_stream_data(match_counter, "MATCH COMPLETE — VICTORY CELEBRATION", current_round, current_altar, team1, team2, time.time() - start_time, last_kill=last_kill)

            if match_finished or not single_match:
                print("[Director] Displaying post-match celebration & stats (12s)...")
                time.sleep(12)

            # Terminate current match cleanly
            try:
                if game_proc.poll() is None:
                    game_proc.terminate()
                    time.sleep(1.5)
                    if game_proc.poll() is None:
                        game_proc.kill()
            except Exception:
                pass

            if single_match:
                break

            # Brief cooldown before next match
            update_stream_data(match_counter, "PREPARING NEXT 3v3 MATCH...", current_round, current_altar, team1, team2, 0)
            time.sleep(3)
            match_counter += 1
    finally:
        configure_spectator_ai_mode(enable_spectator=False)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="SLiMECORE 24/7 Endless 3v3 AI Match Director")
    parser.add_argument("--res", type=str, default="1920x1080", help="Game window resolution, e.g. 1920x1080 or 1280x720")
    parser.add_argument("--timeout", type=int, default=600, help="Max match length in seconds before cycling (default: 600s = 10m)")
    parser.add_argument("--cam", choices=["spectate", "fighter"], default="spectate", help="Broadcast camera mode: spectate AI bots (default) or autonomous 1st-person fighter")
    parser.add_argument("--manual-cam", action="store_true", help="Keep spectator camera under manual control (LMB/N/P/1-6/RMB/WASD) instead of auto-cycling")
    parser.add_argument("--once", action="store_true", help="Run a single spectator match then restore normal mode and exit")
    args = parser.parse_args()

    try:
        run_247_stream(args)
    except KeyboardInterrupt:
        print("\n[Director] 24/7 AI Stream Mode stopped by user. Cleaning up...")
        configure_spectator_ai_mode(enable_spectator=False)
        sys.exit(0)
