import os
import sys
import time
import random
import socket
import subprocess
import threading
import http.server
import socketserver
import json
import tkinter as tk
try:
    import control_manager
except ImportError:
    control_manager = None
from tkinter import ttk, messagebox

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

MOCK_PORT = 8080

# -------------------------------------------------------------
# Embedded Lightweight AccelByte Mock Server (Offline Loopback)
# -------------------------------------------------------------
class AccelByteMockHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        # Silent or debug log
        pass

    def do_OPTIONS(self):
        self.send_response(200)
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', '*')
        self.end_headers()

    def do_GET(self):
        self.handle_endpoint('GET')

    def do_POST(self):
        self.handle_endpoint('POST')

    def do_PUT(self):
        self.handle_endpoint('PUT')

    def handle_endpoint(self, method):
        try:
            content_len = int(self.headers.get('Content-Length', 0) or 0)
        except (ValueError, TypeError):
            content_len = 0
        content_len = max(0, min(content_len, 1_048_576))
        body = self.rfile.read(content_len).decode('utf-8', errors='ignore') if content_len > 0 else ""

        path = self.path

        if 'liveconfig' in path.lower():
            self.send_response(200)
            self.send_header('Content-Type', 'text/csv')
            self.send_header('Access-Control-Allow-Origin', '*')
            self.end_headers()
            csv_body = "Feature,Enabled\r\nUI.PlayerStatusBarV2,True\r\nHUD.Enabled,True\r\nCheats,True\r\n"
            self.wfile.write(csv_body.encode('utf-8'))
            return

        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Access-Control-Allow-Origin', '*')
        self.end_headers()

        if 'time' in path:
            data = {"currentTime": "2026-10-24T20:00:00Z"}
        elif 'ams-qosm' in path or 'qos' in path:
            data = {"servers": [{"alias": "local", "region": "us-east-1", "ip": "127.0.0.1", "port": 7777, "last_update": "2026-10-24T00:00:00Z", "status": "ACTIVE"}]}
        elif 'oauth' in path or 'token' in path:
            data = {
                "access_token": "mock_offline_access_token_slimecore",
                "refresh_token": "mock_offline_refresh_token_slimecore",
                "token_type": "Bearer",
                "expires_in": 864000,
                "refresh_expires_in": 864000,
                "user_id": "00000000000000000000000000000001",
                "userId": "00000000000000000000000000000001",
                "display_name": "SLiMECORE_Player",
                "displayName": "SLiMECORE_Player",
                "namespace": "genpop",
                "is_operator": True,
                "roles": ["admin"],
                "permissions": [],
                "bans": []
            }
        elif 'users/me' in path and method == 'GET':
            data = {
                "userId": "00000000000000000000000000000001",
                "displayName": "SLiMECORE_Player",
                "namespace": "genpop",
                "emailAddress": "player@offline.local",
                "authType": "DEVICEID",
                "country": "US",
                "dateOfBirth": "2000-01-01",
                "roles": ["admin"],
                "permissions": [],
                "bans": [],
                "authenticators": []
            }
        elif 'platforms' in path:
            data = {
                "userIds": {
                    "00000000000000000000000000000001": {
                        "justice": "00000000000000000000000000000001",
                        "steam": "76561198000000001"
                    }
                }
            }
        elif 'profiles/public' in path:
            data = [
                {
                    "userId": "00000000000000000000000000000001",
                    "namespace": "genpop",
                    "avatarLargeUrl": "",
                    "avatarSmallUrl": "",
                    "avatarUrl": "",
                    "customAttributes": {},
                    "dateOfBirth": "2000-01-01",
                    "language": "en",
                    "publicId": "SLIME01",
                    "timeZone": "-05:00",
                    "userStatus": "ONLINE"
                }
            ]
        elif 'users/me/profiles' in path:
            data = {
                "userId": "00000000000000000000000000000001",
                "namespace": "genpop",
                "language": "en",
                "timezone": "-05:00",
                "publicId": "SLIME01",
                "customAttributes": {},
                "privateCustomAttributes": {}
            }
        elif 'users/me/attributes' in path:
            data = {
                "crossPlayEnabled": False,
                "roles": ["admin"]
            }
        elif 'matchmaking' in path or 'match2' in path:
            data = {
                "ticketId": "mock_ticket_123",
                "matchId": "mock_session_123",
                "status": "MATCHED",
                "server": {"ip": "127.0.0.1", "port": 7777}
            }
        elif 'party' in path or 'parties' in path:
            data = {
                "id": "mock_party_123",
                "namespace": "genpop",
                "status": "ACTIVE",
                "leaderID": "00000000000000000000000000000001",
                "members": [{"id": "00000000000000000000000000000001", "status": "JOINED"}],
                "data": []
            }
        elif 'session' in path:
            data = {
                "id": "mock_session_123",
                "server": {"ip": "127.0.0.1", "port": 7777},
                "status": "ACTIVE",
                "members": [{"id": "00000000000000000000000000000001", "status": "JOINED"}]
            }
        elif 'lobby' in path:
            data = {"status": "success", "code": 0, "data": {"id": "mock_lobby_123"}}
        else:
            data = {
                "data": [],
                "status": "success",
                "userId": "00000000000000000000000000000001"
            }

        self.wfile.write(json.dumps(data).encode('utf-8'))

def _is_port_listening(port):
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=0.3):
            return True
    except OSError:
        return False

def _wait_for_port(port, timeout_sec=6.0):
    deadline = time.time() + timeout_sec
    while time.time() < deadline:
        if _is_port_listening(port):
            return True
        time.sleep(0.15)
    return _is_port_listening(port)

def start_mock_server():
    if _is_port_listening(MOCK_PORT):
        print(f"[MockAuth] Offline backend already active on 127.0.0.1:{MOCK_PORT}")
        return

    # 1. Primary: Native compiled SLiMECORE_Backend.exe (zero dependencies, identical across all PCs)
    backend_candidates = [
        os.path.join(GAME_ROOT, "SLiMECORE_Backend.exe"),
        os.path.join(_SCRIPT_DIR, "SLiMECORE_Backend.exe"),
    ]
    for backend_exe in backend_candidates:
        if os.path.exists(backend_exe):
            try:
                subprocess.Popen(
                    [backend_exe],
                    cwd=os.path.dirname(backend_exe),
                    creationflags=0x08000000 if os.name == "nt" else 0
                )
                if _wait_for_port(MOCK_PORT, 6.0):
                    print(f"[MockAuth] Launched SLiMECORE_Backend.exe on 127.0.0.1:{MOCK_PORT}")
                    return
            except Exception as e:
                print(f"[MockAuth] Could not launch SLiMECORE_Backend.exe ({e}), trying fallback...")

    # 2. Fallback: mock_accelbyte.py
    mock_py_candidates = [
        os.path.join(_SCRIPT_DIR, "mock_accelbyte.py"),
        os.path.join(GAME_ROOT, "mock_accelbyte.py"),
    ]
    for mock_py in mock_py_candidates:
        if os.path.exists(mock_py):
            try:
                subprocess.Popen(
                    [sys.executable, mock_py],
                    cwd=os.path.dirname(mock_py),
                    creationflags=0x08000000 if os.name == "nt" else 0
                )
                if _wait_for_port(MOCK_PORT, 6.0):
                    print(f"[MockAuth] Launched mock_accelbyte.py on 127.0.0.1:{MOCK_PORT}")
                    return
            except Exception as e:
                print(f"[MockAuth] Could not launch mock_accelbyte.py ({e}), using embedded server...")

    class ReusableTCPServer(socketserver.ThreadingTCPServer):
        allow_reuse_address = True
        daemon_threads = True

    try:
        httpd = ReusableTCPServer(("127.0.0.1", MOCK_PORT), AccelByteMockHandler)
        thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        thread.start()
        print(f"[MockAuth] Embedded AccelByte mock server running on 127.0.0.1:{MOCK_PORT}")
    except Exception as e:
        print(f"[MockAuth] Notice: Server port {MOCK_PORT} already in use or active: {e}")

def ensure_offline_config():
    if not os.path.exists(CONFIG_PATH):
        return
    with open(CONFIG_PATH, "r", encoding="utf-8", errors="ignore") as f:
        content = f.read()

    changed = False
    if "https://dev.genpop.accelbyte.io" in content:
        content = content.replace("https://dev.genpop.accelbyte.io", f"http://127.0.0.1:{MOCK_PORT}")
        content = content.replace("wss://dev.genpop.accelbyte.io", f"ws://127.0.0.1:{MOCK_PORT}")
        content = content.replace("https://prod.genpop.accelbyte.io", f"http://127.0.0.1:{MOCK_PORT}")
        content = content.replace("wss://prod.genpop.accelbyte.io", f"ws://127.0.0.1:{MOCK_PORT}")
        changed = True

    if changed:
        with open(CONFIG_PATH, "w", encoding="utf-8") as f:
            f.write(content)
        print("[Config] Configured DefaultEngine.ini for local offline auth.")

def get_local_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"

# -------------------------------------------------------------
# Modern GUI Launcher Window
# -------------------------------------------------------------
class SLiMECORELauncherApp:
    def __init__(self, root):
        self.root = root
        self.root.title("SLiMECORE — Offline & LAN Launcher Suite")
        self.root.geometry("780x680")
        self.root.resizable(False, False)

        # Cyber Dark Theme Colors
        self.bg_color = "#0B0F14"
        self.card_color = "#151C24"
        self.accent_green = "#00FF9D"
        self.accent_cyan = "#00D2FF"
        self.text_color = "#E6F1FF"
        self.subtext_color = "#8892B0"

        self.root.configure(bg=self.bg_color)

        self.build_ui()

    def build_ui(self):
        # Header Banner
        header = tk.Frame(self.root, bg="#111822", pady=15, padx=20)
        header.pack(fill="x")

        title = tk.Label(
            header,
            text="SLiMECORE",
            font=("Impact", 28),
            fg=self.accent_green,
            bg="#111822"
        )
        title.pack(anchor="w")

        subtitle = tk.Label(
            header,
            text="OFFLINE & LAN MULTIPLAYER LAUNCHER  •  DIRECT CONNECT & PRACTICE SUITE",
            font=("Segoe UI", 9, "bold"),
            fg=self.accent_cyan,
            bg="#111822"
        )
        subtitle.pack(anchor="w")

        local_ip = get_local_ip()
        ip_label = tk.Label(
            header,
            text=f"Your Local LAN IP: {local_ip}  (Give this to friends to join you!)",
            font=("Segoe UI", 10),
            fg="#CCD6F6",
            bg="#111822"
        )
        ip_label.pack(anchor="w", pady=(6, 0))

        main_content = tk.Frame(self.root, bg=self.bg_color, padx=25, pady=15)
        main_content.pack(fill="both", expand=True)

        # ---------------- Section 1: Game Mode / Map Selection ----------------
        mode_frame = tk.LabelFrame(
            main_content,
            text=" 1. SELECT MAP / GAME MODE ",
            font=("Segoe UI", 10, "bold"),
            fg=self.accent_green,
            bg=self.card_color,
            padx=15,
            pady=12,
            relief="solid",
            bd=1
        )
        mode_frame.pack(fill="x", pady=(0, 15))
        self.mode_frame = mode_frame

        self.selected_map = tk.StringVar(value="/Game/Maps/SET_Training/BasicTraining/Basic_Training_P")

        modes = [
            ("Main Menu & Hangar View (Inspect UI, Audio & Settings)", "/Game/Maps/SET_MainMenu/MainMenu"),
            ("★ Scrimmage VS AI: Metropolitan Assault (Full 3v3 Match with Bots)", "/Game/Maps/Assault/Meta_Assault_AI"),
            ("★ Scrimmage VS AI: Siege Arena (Fast Arena 3v3 Match with Bots)", "/Game/Maps/Modes/Meta_MTRB_Siege_AI"),
            ("Single-Player Tutorial (Mechanics, Controls, Story & Objectives)", "/Game/Maps/SET_Training/Tutorial/Tutorial_InWorld"),
            ("Movement Academy (Hero Parkour, Slime Climbing, Dummies - 100% Playable)", "/Game/Maps/SET_Training/BasicTraining/Basic_Training_P"),
            ("Weapons Shooting Range (Target Practice, Ability Testing - 100% Playable)", "/Game/Maps/SET_Training/ShootingRange/ShootingRange_P"),
            ("3-Lane Whitebox Combat Arena (Full Siege Arena Layout)", "/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map"),
            ("Metropolitan Assault City (Downtown Urban Combat)", "/Game/Maps/Assault/Meta_Assault"),
            ("Random Combat Playground (Combat Test Map, Abilities & Spawners)", "/Game/Maps/Development/RandomCombatTest/RandomCombatTestMap")
        ]

        for text, map_val in modes:
            rb = tk.Radiobutton(
                mode_frame,
                text=text,
                variable=self.selected_map,
                value=map_val,
                font=("Segoe UI", 9),
                fg=self.text_color,
                bg=self.card_color,
                activebackground=self.card_color,
                activeforeground=self.accent_green,
                selectcolor="#0D1117"
            )
            rb.pack(anchor="w", pady=2)

        # ---------------- Section: Choose Corehunter / Hero ----------------
        hero_frame = tk.LabelFrame(
            main_content,
            text=" 2. SELECT PLAYABLE COREHUNTER / HERO ",
            font=("Segoe UI", 10, "bold"),
            fg=self.accent_green,
            bg=self.card_color,
            padx=15,
            pady=12,
            relief="solid",
            bd=1
        )
        hero_frame.pack(fill="x", pady=(0, 15))
        self.hero_frame = hero_frame

        cur_hero_key, cur_hero_data = control_manager.get_current_hero() if control_manager else ("Anise", {"name": "Anise", "title": "Starter / Default Hero"})
        self.selected_hero = tk.StringVar(value=cur_hero_key)

        hero_row = tk.Frame(hero_frame, bg=self.card_color)
        hero_row.pack(fill="x")

        tk.Label(
            hero_row,
            text="Playable Hero:",
            font=("Segoe UI", 9, "bold"),
            fg=self.text_color,
            bg=self.card_color
        ).pack(side="left", padx=(0, 10))

        hero_keys = list(control_manager.AVAILABLE_HEROES.keys()) if control_manager else ["Anise"]
        hero_labels = [f"{k} — {control_manager.AVAILABLE_HEROES[k]['name']} ({control_manager.AVAILABLE_HEROES[k]['title']})" for k in hero_keys] if control_manager else ["Anise"]

        self.hero_combo_var = tk.StringVar()
        for idx, k in enumerate(hero_keys):
            if k.lower() == cur_hero_key.lower():
                self.hero_combo_var.set(hero_labels[idx])
                break
        if not self.hero_combo_var.get() and hero_labels:
            self.hero_combo_var.set(hero_labels[0])

        def on_hero_changed(event):
            val = self.hero_combo.get()
            key = val.split(" — ")[0].strip()
            self.selected_hero.set(key)
            if control_manager:
                control_manager.set_current_hero(key)
                _, d = control_manager.get_current_hero()
                self.hero_desc_label.config(text=f"Active Hero: {d['name']} | Role: {d['title']} (All abilities, weapons & slime forms unlocked)")

        self.hero_combo = ttk.Combobox(
            hero_row,
            textvariable=self.hero_combo_var,
            values=hero_labels,
            width=55,
            state="readonly"
        )
        self.hero_combo.pack(side="left", padx=(0, 15))
        self.hero_combo.bind("<<ComboboxSelected>>", on_hero_changed)

        self.hero_desc_label = tk.Label(
            hero_frame,
            text=f"Active Hero: {cur_hero_data['name']} | Role: {cur_hero_data['title']} (All abilities, weapons & slime forms unlocked)",
            font=("Segoe UI", 8, "italic"),
            fg=self.accent_cyan,
            bg=self.card_color
        )
        self.hero_desc_label.pack(anchor="w", pady=(6, 0))

        # ---------------- Section 3: Session & Multiplayer Settings ----------------
        session_frame = tk.LabelFrame(
            main_content,
            text=" 3. MULTIPLAYER & NETWORK MODE ",
            font=("Segoe UI", 10, "bold"),
            fg=self.accent_green,
            bg=self.card_color,
            padx=15,
            pady=12,
            relief="solid",
            bd=1
        )
        session_frame.pack(fill="x", pady=(0, 15))
        self.session_frame = session_frame

        self.net_mode = tk.StringVar(value="solo")

        net_modes = [
            ("Solo Offline (Singleplayer standalone match)", "solo"),
            ("Host Online Match (Create a Room Code like SlimeCity — No IP Needed)", "host"),
            ("Join Friend's Match (Enter Friend's Room Code like SlimeCity)", "join")
        ]

        for text, val in net_modes:
            rb = tk.Radiobutton(
                session_frame,
                text=text,
                variable=self.net_mode,
                value=val,
                font=("Segoe UI", 9),
                fg=self.text_color,
                bg=self.card_color,
                activebackground=self.card_color,
                activeforeground=self.accent_green,
                selectcolor="#0D1117",
                command=self.toggle_ip_entry
            )
            rb.pack(anchor="w", pady=2)

        # Room Code input (No IP sharing needed)
        self.ip_frame = tk.Frame(session_frame, bg=self.card_color)
        self.ip_frame.pack(anchor="w", fill="x", pady=(8, 0))

        self.room_label = tk.Label(
            self.ip_frame,
            text="Room Code (e.g. SlimeCity):",
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color
        )
        self.room_label.pack(side="left", padx=(0, 8))

        self.join_ip_entry = tk.Entry(
            self.ip_frame,
            font=("Segoe UI", 9, "bold"),
            bg="#0D1117",
            fg=self.accent_cyan,
            insertbackground=self.accent_cyan,
            width=18
        )
        self.join_ip_entry.insert(0, "SlimeCity")
        self.join_ip_entry.pack(side="left", padx=(0, 6))

        self.gen_code_btn = tk.Button(
            self.ip_frame,
            text="New Code",
            font=("Segoe UI", 8, "bold"),
            bg="#1F2937",
            fg=self.accent_green,
            activebackground="#374151",
            activeforeground="#FFFFFF",
            relief="flat",
            padx=8,
            pady=2,
            cursor="hand2",
            command=self.generate_room_code
        )
        self.gen_code_btn.pack(side="left", padx=(0, 6))

        self.copy_code_btn = tk.Button(
            self.ip_frame,
            text="Copy Code",
            font=("Segoe UI", 8, "bold"),
            bg="#1F2937",
            fg=self.accent_cyan,
            activebackground="#374151",
            activeforeground="#FFFFFF",
            relief="flat",
            padx=8,
            pady=2,
            cursor="hand2",
            command=self.copy_room_code
        )
        self.copy_code_btn.pack(side="left")

        # ---------------- Section 3: Display & Performance ----------------
        opts_frame = tk.LabelFrame(
            main_content,
            text=" 4. DISPLAY & ADVANCED OPTIONS ",
            font=("Segoe UI", 10, "bold"),
            fg=self.accent_green,
            bg=self.card_color,
            padx=15,
            pady=12,
            relief="solid",
            bd=1
        )
        opts_frame.pack(fill="x", pady=(0, 20))

        row1 = tk.Frame(opts_frame, bg=self.card_color)
        row1.pack(fill="x")

        self.windowed_var = tk.BooleanVar(value=True)
        chk_win = tk.Checkbutton(
            row1,
            text="Windowed Mode",
            variable=self.windowed_var,
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color,
            activebackground=self.card_color,
            selectcolor="#0D1117"
        )
        chk_win.pack(side="left", padx=(0, 20))

        self.log_var = tk.BooleanVar(value=False)
        chk_log = tk.Checkbutton(
            row1,
            text="Show Debug Console Window (-log)",
            variable=self.log_var,
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color,
            activebackground=self.card_color,
            selectcolor="#0D1117"
        )
        chk_log.pack(side="left", padx=(0, 20))

        tk.Label(row1, text="Resolution:", font=("Segoe UI", 9), fg=self.text_color, bg=self.card_color).pack(side="left", padx=(0, 6))
        self.res_var = tk.StringVar(value="1920x1080")
        res_combo = ttk.Combobox(
            row1,
            textvariable=self.res_var,
            values=["1280x720", "1600x900", "1920x1080", "2560x1440", "3840x2160"],
            width=12,
            state="readonly"
        )
        res_combo.pack(side="left")

        # ---------------- Section 4: Big Launch Action ----------------
        btn_frame = tk.Frame(main_content, bg=self.bg_color)
        btn_frame.pack(fill="x", pady=(5, 0))

        launch_btn = tk.Button(
            btn_frame,
            text="LAUNCH SLIMECORE",
            font=("Impact", 16),
            bg=self.accent_green,
            fg="#0B0F14",
            activebackground="#20FFAB",
            activeforeground="#0B0F14",
            relief="flat",
            padx=20,
            pady=10,
            cursor="hand2",
            command=self.launch_game
        )
        launch_btn.pack(side="left", fill="x", expand=True, padx=(0, 10))

        controls_btn = tk.Button(
            btn_frame,
            text="⚙ CONTROLS & KEYBINDS",
            font=("Impact", 14),
            bg=self.accent_cyan,
            fg="#0B0F14",
            activebackground="#33E1FF",
            activeforeground="#0B0F14",
            relief="flat",
            padx=18,
            pady=10,
            cursor="hand2",
            command=self.open_controls_dialog
        )
        controls_btn.pack(side="left", padx=(0, 10))

        exit_btn = tk.Button(
            btn_frame,
            text="EXIT",
            font=("Impact", 16),
            bg="#2A3544",
            fg=self.text_color,
            activebackground="#3B485A",
            activeforeground="#FFFFFF",
            relief="flat",
            padx=25,
            pady=10,
            cursor="hand2",
            command=self.root.quit
        )
        exit_btn.pack(side="right")

        self.toggle_ip_entry()

    def generate_room_code(self):
        words_a = ["Slime", "Neon", "Core", "Blob", "Hyper", "Goo", "Turbo", "Pixel"]
        words_b = ["City", "Zone", "Core", "Arena", "Dash", "Blast", "Squad", "Base"]
        code = f"{random.choice(words_a)}{random.choice(words_b)}{random.randint(10, 99)}"
        prev_state = self.join_ip_entry.cget("state")
        self.join_ip_entry.config(state="normal")
        self.join_ip_entry.delete(0, tk.END)
        self.join_ip_entry.insert(0, code)
        self.join_ip_entry.config(state=prev_state)
        self.copy_room_code(silent=True)

    def copy_room_code(self, silent=False):
        code = self.join_ip_entry.get().strip()
        if not code:
            return
        try:
            self.root.clipboard_clear()
            self.root.clipboard_append(code)
            self.root.update()
            if not silent:
                messagebox.showinfo("Copied!", f"Room Code '{code}' copied to clipboard!\nPaste it to your friends so they can join.")
        except Exception:
            pass

    def toggle_ip_entry(self):
        mode = self.net_mode.get()
        if mode in ("host", "join"):
            self.mode_frame.pack_forget()
            self.hero_frame.pack_forget()
        else:
            self.mode_frame.pack(fill="x", pady=(0, 15), before=self.hero_frame)
            self.hero_frame.pack(fill="x", pady=(0, 15), before=self.session_frame)
        if mode in ("host", "join"):
            self.join_ip_entry.config(state="normal")
            self.gen_code_btn.config(state="normal" if mode == "host" else "disabled")
            self.copy_code_btn.config(state="normal")
        else:
            self.join_ip_entry.config(state="disabled")
            self.gen_code_btn.config(state="disabled")
            self.copy_code_btn.config(state="disabled")


    def open_controls_dialog(self):
        if not control_manager:
            messagebox.showerror("Error", "control_manager.py not found in game directory!")
            return

        settings = control_manager.load_control_settings()

        win = tk.Toplevel(self.root)
        win.title("SLiMECORE - Controls & Keybindings")
        win.geometry("820x720")
        win.configure(bg=self.bg_color)
        win.transient(self.root)
        win.grab_set()

        # Header
        header = tk.Frame(win, bg="#101826", padx=20, pady=12)
        header.pack(fill="x")
        tk.Label(
            header,
            text="⚙ CONTROLS & KEYBINDINGS CONFIGURATION",
            font=("Impact", 16),
            fg=self.accent_cyan,
            bg="#101826"
        ).pack(anchor="w")
        tk.Label(
            header,
            text="Left/Right is Normal (Right turns Right). Up/Down is Inverted (Game's Natural Default).",
            font=("Segoe UI", 9),
            fg="#8B949E",
            bg="#101826"
        ).pack(anchor="w")

        # Main container
        body = tk.Frame(win, bg=self.bg_color, padx=15, pady=12)
        body.pack(fill="both", expand=True)

        # Left Column: Sensitivities & Invert & Deadzones
        left_col = tk.LabelFrame(
            body,
            text=" AIM & SENSITIVITY ",
            font=("Segoe UI", 10, "bold"),
            fg=self.accent_green,
            bg=self.card_color,
            padx=12,
            pady=10
        )
        left_col.pack(side="left", fill="both", expand=True, padx=(0, 10))

        # Mouse Sensitivity
        tk.Label(left_col, text="Mouse Sensitivity:", font=("Segoe UI", 9, "bold"), fg=self.text_color, bg=self.card_color).pack(anchor="w", pady=(2, 0))
        mouse_sens_val = tk.DoubleVar(value=settings.get("MouseSensitivity", 0.50))
        mouse_sens_lbl = tk.Label(left_col, text=f"{mouse_sens_val.get():.2f}", font=("Segoe UI", 9), fg=self.accent_cyan, bg=self.card_color)
        
        def update_mouse_sens(val):
            mouse_sens_lbl.config(text=f"{float(val):.2f}")
            
        mouse_sens_scale = ttk.Scale(left_col, from_=0.05, to=2.00, variable=mouse_sens_val, command=update_mouse_sens)
        mouse_sens_scale.pack(fill="x", pady=(2, 0))
        mouse_sens_lbl.pack(anchor="e", pady=(0, 2))

        # Invert Mouse Y (Pitch)
        invert_mouse_y_var = tk.BooleanVar(value=settings.get("bInvertMouseY", True))
        tk.Checkbutton(
            left_col,
            text="Invert Mouse Y (Up/Down - Natural Inverted)",
            variable=invert_mouse_y_var,
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color,
            activebackground=self.card_color,
            selectcolor="#0D1117"
        ).pack(anchor="w", pady=2)

        # Invert Mouse X (Yaw)
        invert_mouse_x_var = tk.BooleanVar(value=settings.get("bInvertMouseX", False))
        tk.Checkbutton(
            left_col,
            text="Invert Mouse X (Left/Right)",
            variable=invert_mouse_x_var,
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color,
            activebackground=self.card_color,
            selectcolor="#0D1117"
        ).pack(anchor="w", pady=2)

        # Controller Sensitivity
        tk.Label(left_col, text="Controller Sensitivity:", font=("Segoe UI", 9, "bold"), fg=self.text_color, bg=self.card_color).pack(anchor="w", pady=(8, 0))
        ctrl_sens_val = tk.DoubleVar(value=settings.get("ControllerSensitivity", 0.50))
        ctrl_sens_lbl = tk.Label(left_col, text=f"{ctrl_sens_val.get():.2f}", font=("Segoe UI", 9), fg=self.accent_cyan, bg=self.card_color)
        
        def update_ctrl_sens(val):
            ctrl_sens_lbl.config(text=f"{float(val):.2f}")
            
        ctrl_sens_scale = ttk.Scale(left_col, from_=0.05, to=2.00, variable=ctrl_sens_val, command=update_ctrl_sens)
        ctrl_sens_scale.pack(fill="x", pady=(2, 0))
        ctrl_sens_lbl.pack(anchor="e", pady=(0, 2))

        # Invert Controller Y
        invert_ctrl_y_var = tk.BooleanVar(value=settings.get("bInvertControllerY", False))
        tk.Checkbutton(
            left_col,
            text="Invert Controller Y-Axis",
            variable=invert_ctrl_y_var,
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color,
            activebackground=self.card_color,
            selectcolor="#0D1117"
        ).pack(anchor="w", pady=2)

        # Invert Controller X
        invert_ctrl_x_var = tk.BooleanVar(value=settings.get("bInvertControllerX", False))
        tk.Checkbutton(
            left_col,
            text="Invert Controller X-Axis",
            variable=invert_ctrl_x_var,
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color,
            activebackground=self.card_color,
            selectcolor="#0D1117"
        ).pack(anchor="w", pady=2)

        # Gamepad Move Deadzone
        tk.Label(left_col, text="Gamepad Move Deadzone:", font=("Segoe UI", 9, "bold"), fg=self.text_color, bg=self.card_color).pack(anchor="w", pady=(8, 0))
        move_dz_val = tk.DoubleVar(value=settings.get("GamepadMoveStickDeadZone", 0.15))
        move_dz_lbl = tk.Label(left_col, text=f"{move_dz_val.get():.2f}", font=("Segoe UI", 9), fg=self.accent_cyan, bg=self.card_color)
        
        def update_move_dz(val):
            move_dz_lbl.config(text=f"{float(val):.2f}")
            
        move_dz_scale = ttk.Scale(left_col, from_=0.05, to=0.50, variable=move_dz_val, command=update_move_dz)
        move_dz_scale.pack(fill="x", pady=(2, 0))
        move_dz_lbl.pack(anchor="e", pady=(0, 2))

        # Gamepad Look Deadzone
        tk.Label(left_col, text="Gamepad Look Deadzone:", font=("Segoe UI", 9, "bold"), fg=self.text_color, bg=self.card_color).pack(anchor="w", pady=(8, 0))
        look_dz_val = tk.DoubleVar(value=settings.get("GamepadLookStickDeadZone", 0.25))
        look_dz_lbl = tk.Label(left_col, text=f"{look_dz_val.get():.2f}", font=("Segoe UI", 9), fg=self.accent_cyan, bg=self.card_color)
        
        def update_look_dz(val):
            look_dz_lbl.config(text=f"{float(val):.2f}")
            
        look_dz_scale = ttk.Scale(left_col, from_=0.05, to=0.50, variable=look_dz_val, command=update_look_dz)
        look_dz_scale.pack(fill="x", pady=(2, 0))
        look_dz_lbl.pack(anchor="e", pady=(0, 2))

        # Gameplay Toggles
        tk.Label(left_col, text="Gameplay Toggles:", font=("Segoe UI", 9, "bold"), fg=self.text_color, bg=self.card_color).pack(anchor="w", pady=(8, 2))
        slimeform_toggle_var = tk.BooleanVar(value=settings.get("bToggleSlimeForm", False))
        tk.Checkbutton(
            left_col,
            text="Toggle Slime Form (instead of hold)",
            variable=slimeform_toggle_var,
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color,
            activebackground=self.card_color,
            selectcolor="#0D1117"
        ).pack(anchor="w")

        slimecharge_toggle_var = tk.BooleanVar(value=settings.get("bToggleSlimeCharge", False))
        tk.Checkbutton(
            left_col,
            text="Toggle Slime Charge (instead of hold)",
            variable=slimecharge_toggle_var,
            font=("Segoe UI", 9),
            fg=self.text_color,
            bg=self.card_color,
            activebackground=self.card_color,
            selectcolor="#0D1117"
        ).pack(anchor="w")

        # Right Column: Keybindings (Scrollable Canvas)
        right_col = tk.LabelFrame(
            body,
            text=" KEYBINDINGS ",
            font=("Segoe UI", 10, "bold"),
            fg=self.accent_green,
            bg=self.card_color,
            padx=12,
            pady=10
        )
        right_col.pack(side="right", fill="both", expand=True)

        canvas = tk.Canvas(right_col, bg=self.card_color, highlightthickness=0)
        scrollbar = ttk.Scrollbar(right_col, orient="vertical", command=canvas.yview)
        scrollable_frame = tk.Frame(canvas, bg=self.card_color)

        scrollable_frame.bind(
            "<Configure>",
            lambda e: canvas.configure(scrollregion=canvas.bbox("all"))
        )
        canvas.create_window((0, 0), window=scrollable_frame, anchor="nw")
        canvas.configure(yscrollcommand=scrollbar.set)

        canvas.pack(side="left", fill="both", expand=True)
        scrollbar.pack(side="right", fill="y")

        # Bindings Definitions
        actions_list = [
            ("Move Forward", "MoveForward"),
            ("Move Backward", "MoveBackward"),
            ("Move Left", "MoveLeft"),
            ("Move Right", "MoveRight"),
            ("Jump", "Jump"),
            ("Slide / Crouch", "Slide"),
            ("Primary Fire", "PrimaryFire"),
            ("Secondary Fire", "SecondaryFire"),
            ("Reload", "Reload"),
            ("Ability 1", "AbilityOne"),
            ("Ability 2", "AbilityTwo"),
            ("Ultimate", "Ultimate"),
            ("Ping", "Ping"),
            ("Sticker", "Sticker"),
            ("Scoreboard", "ToggleScoreboard"),
            ("Buy Menu", "ToggleBuyMenu"),
            ("Pause / Menu", "ToggleMenu"),
        ]

        key_entries = {}
        for row_idx, (label_text, act_key) in enumerate(actions_list):
            row_frame = tk.Frame(scrollable_frame, bg=self.card_color, pady=3)
            row_frame.pack(fill="x", expand=True)

            tk.Label(
                row_frame,
                text=label_text,
                font=("Segoe UI", 9),
                fg=self.text_color,
                bg=self.card_color,
                width=16,
                anchor="w"
            ).pack(side="left")

            entry = tk.Entry(
                row_frame,
                font=("Segoe UI", 9, "bold"),
                bg="#0D1117",
                fg=self.accent_cyan,
                insertbackground=self.accent_cyan,
                width=18
            )
            entry.insert(0, str(settings.get(act_key, "")))
            entry.pack(side="left", padx=(5, 5))
            key_entries[act_key] = entry

        # Bottom Action Bar
        bottom_bar = tk.Frame(win, bg="#101826", padx=20, pady=12)
        bottom_bar.pack(fill="x")

        def on_restore_defaults():
            if messagebox.askyesno("Restore Defaults", "Reset all mouse sensitivities, gamepad deadzones, and keybindings to factory defaults (Normal non-inverted axes)?"):
                control_manager.restore_default_controls()
                defs = control_manager.DEFAULT_SETTINGS
                mouse_sens_val.set(defs["MouseSensitivity"])
                mouse_sens_lbl.config(text=f"{defs['MouseSensitivity']:.2f}")
                invert_mouse_y_var.set(defs["bInvertMouseY"])
                invert_mouse_x_var.set(defs["bInvertMouseX"])
                ctrl_sens_val.set(defs["ControllerSensitivity"])
                ctrl_sens_lbl.config(text=f"{defs['ControllerSensitivity']:.2f}")
                invert_ctrl_y_var.set(defs["bInvertControllerY"])
                invert_ctrl_x_var.set(defs["bInvertControllerX"])
                move_dz_val.set(defs["GamepadMoveStickDeadZone"])
                move_dz_lbl.config(text=f"{defs['GamepadMoveStickDeadZone']:.2f}")
                look_dz_val.set(defs["GamepadLookStickDeadZone"])
                look_dz_lbl.config(text=f"{defs['GamepadLookStickDeadZone']:.2f}")
                slimeform_toggle_var.set(defs["bToggleSlimeForm"])
                slimecharge_toggle_var.set(defs["bToggleSlimeCharge"])
                for k, ent in key_entries.items():
                    ent.delete(0, tk.END)
                    ent.insert(0, defs.get(k, ""))
                messagebox.showinfo("Restored", "All control options successfully restored to 100% normal defaults!")

        def on_save_apply():
            new_s = {
                "MouseSensitivity": float(mouse_sens_val.get()),
                "bInvertMouseY": bool(invert_mouse_y_var.get()),
                "bInvertMouseX": bool(invert_mouse_x_var.get()),
                "ControllerSensitivity": float(ctrl_sens_val.get()),
                "bInvertControllerY": bool(invert_ctrl_y_var.get()),
                "bInvertControllerX": bool(invert_ctrl_x_var.get()),
                "GamepadMoveStickDeadZone": float(move_dz_val.get()),
                "GamepadLookStickDeadZone": float(look_dz_val.get()),
                "bToggleSlimeForm": bool(slimeform_toggle_var.get()),
                "bToggleSlimeCharge": bool(slimecharge_toggle_var.get()),
            }
            for k, ent in key_entries.items():
                val = ent.get().strip()
                if val:
                    new_s[k] = val
            control_manager.save_control_settings(new_s)
            messagebox.showinfo("Saved", "Control options and keybindings successfully saved and applied!\n\nUpdated: Input.ini & GameUserSettings.ini")
            win.destroy()

        restore_btn = tk.Button(
            bottom_bar,
            text="↺ RESTORE DEFAULTS",
            font=("Segoe UI", 10, "bold"),
            bg="#D97706",
            fg="#FFFFFF",
            activebackground="#F59E0B",
            activeforeground="#FFFFFF",
            relief="flat",
            padx=15,
            pady=6,
            cursor="hand2",
            command=on_restore_defaults
        )
        restore_btn.pack(side="left")

        save_btn = tk.Button(
            bottom_bar,
            text="💾 SAVE & APPLY",
            font=("Segoe UI", 10, "bold"),
            bg=self.accent_green,
            fg="#0B0F14",
            activebackground="#20FFAB",
            activeforeground="#0B0F14",
            relief="flat",
            padx=20,
            pady=6,
            cursor="hand2",
            command=on_save_apply
        )
        save_btn.pack(side="right", padx=(10, 0))

        cancel_btn = tk.Button(
            bottom_bar,
            text="CANCEL",
            font=("Segoe UI", 10),
            bg="#2A3544",
            fg=self.text_color,
            activebackground="#3B485A",
            activeforeground="#FFFFFF",
            relief="flat",
            padx=15,
            pady=6,
            cursor="hand2",
            command=win.destroy
        )
        cancel_btn.pack(side="right")

    def launch_game(self):
        if not os.path.exists(EXE_PATH):
            messagebox.showerror(
                "Executable Not Found",
                f"Could not find game binary at:\n{EXE_PATH}\n\nPlease check your game installation folder."
            )
            return

        start_mock_server()
        ensure_offline_config()

        args = [EXE_PATH]

        # Resolution parsing
        res_parts = self.res_var.get().split("x")
        res_x = res_parts[0] if len(res_parts) == 2 else "1920"
        res_y = res_parts[1] if len(res_parts) == 2 else "1080"

        mode = self.net_mode.get()
        # Apply selected hero prior to launch (solo only; host/join hero is authored in-game)
        if mode not in ("host", "join"):
            hero_name = "Basil"
            if control_manager and hasattr(self, 'selected_hero'):
                hero_name = self.selected_hero.get()
                success, msg = control_manager.set_current_hero(hero_name)
                print(f"[Launcher] {msg}")
        else:
            hero_name = "Basil"
        sync_dir = os.path.join(GAME_ROOT, "GASShooter", "Saved", "OnlineSync")
        save_games_dir = os.path.join(GAME_ROOT, "GASShooter", "Saved", "SaveGames")
        os.makedirs(sync_dir, exist_ok=True)
        os.makedirs(save_games_dir, exist_ok=True)
        solo_boot_file = os.path.join(save_games_dir, "pending_solo_boot_travel.txt")
        if os.path.exists(solo_boot_file):
            try:
                os.remove(solo_boot_file)
            except Exception:
                pass
        env = os.environ.copy()
        room_code = ""
        team_num = 0

        if mode in ("host", "join"):
            room_code = self.join_ip_entry.get().strip()
            if not room_code:
                if mode == "host":
                    self.generate_room_code()
                    room_code = self.join_ip_entry.get().strip()
                else:
                    messagebox.showwarning("Missing Room Code", "Please enter your friend's Room Code (e.g. SlimeCity)!")
                    return

            if mode == "host":
                self.copy_room_code(silent=True)

            # Stop any old SyncBridge and start Room-Code SyncBridge
            if os.name == "nt":
                subprocess.run(["taskkill", "/f", "/im", "SLiMECORE_SyncBridge.exe"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            bridge_exe = os.path.join(GAME_ROOT, "SLiMECORE_SyncBridge.exe")
            if os.path.exists(bridge_exe):
                player_name = os.environ.get("USERNAME", "Player")
                role_arg = "host" if mode == "host" else "join"
                subprocess.Popen(
                    [bridge_exe, "--mode", "code", "--role", role_arg, "--room", room_code, "--name", player_name, "--dir", sync_dir],
                    cwd=GAME_ROOT,
                    creationflags=0x00000010 if os.name == "nt" else 0
                )
                time.sleep(0.5)
            env["SLIMECORE_SYNC_DIR"] = sync_dir

            # Host/Join: boot to Main Menu only; map travel + teams/rules are
            # authored in-game by the Custom Lobby flow (pending_match_travel.txt /
            # outgoing_travel.txt + in-game Custom Lobby PLAY), not launch args.
            args.append("/Game/Maps/SET_MainMenu/MainMenu")
        else:
            if os.name == "nt":
                subprocess.run(["taskkill", "/f", "/im", "SLiMECORE_SyncBridge.exe"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                with open(os.path.join(sync_dir, "sync_config.txt"), "w", encoding="utf-8") as sf:
                    sf.write("ENABLED=0\n")
                for stale_f in ("lobby_roster.txt", "current_map.txt"):
                    sp = os.path.join(sync_dir, stale_f)
                    if os.path.exists(sp):
                        os.remove(sp)
            except Exception:
                pass
            m = self.selected_map.get()
            if 'MainMenu' not in str(m):
                try:
                    with open(solo_boot_file, "w", encoding="utf-8") as sbf:
                        sbf.write(f"{m}\n")
                    args.append("/Game/Maps/SET_MainMenu/MainMenu")
                except Exception:
                    args.append(m)
            else:
                args.append(m)

        # Standard engine switches
        args.append("-game")
        if self.windowed_var.get():
            args.extend(["-windowed", f"-ResX={res_x}", f"-ResY={res_y}"])
        else:
            args.extend(["-fullscreen", f"-ResX={res_x}", f"-ResY={res_y}"])

        if self.log_var.get():
            args.append("-log")

        steam_appid_file = os.path.join(BINARIES_DIR, "steam_appid.txt")
        if not os.path.exists(steam_appid_file):
            args.append("-nosteam")
        # Only solo pins team/hero at launch; host/join team + hero are in-game authored.
        if mode not in ("host", "join") and 'MainMenu' not in str(args[1]):
            args.append(f'-ExecCmds=CHEAT_SetTeam {team_num}; ResetIgnoreMoveInput; ResetIgnoreLookInput')

        print(f"[Launcher] Launching: {' '.join(args)}")
        try:
            subprocess.Popen(args, cwd=BINARIES_DIR, env=env)
            if mode == "host":
                messagebox.showinfo(
                    "Hosting Online Match",
                    f"Room Code: {room_code}  (Copied to clipboard!)\n\n"
                    f"Share '{room_code}' with your friends.\n"
                    f"They just select 'Join Friend's Match' and enter '{room_code}'!"
                )
            elif mode == "join":
                messagebox.showinfo(
                    "Joining Online Match",
                    f"Joining Room: {room_code}!\n\n"
                    "• Press F2 in-game to skip warmup\n"
                    "• Press F7 to check online sync status"
                )
            else:
                messagebox.showinfo(
                    "Game Launching",
                    "SLiMECORE is launching!\n\n"
                    "• Developer Console: Press ~ (Tilde) or F10\n"
                    "• Skip Warmup: Press F2\n\nEnjoy the game!"
                )
        except Exception as e:
            messagebox.showerror("Launch Error", f"Failed to start game:\n{e}")

# -------------------------------------------------------------
# Main Entry Point
# -------------------------------------------------------------
if __name__ == "__main__":
    start_mock_server()
    ensure_offline_config()

    root = tk.Tk()
    app = SLiMECORELauncherApp(root)
    root.mainloop()
