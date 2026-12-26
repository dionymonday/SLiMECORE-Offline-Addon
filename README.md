# SLiMECORE Revival — Steam Offline, LAN & Online P2P Add-On

[![Support on Ko-fi](https://img.shields.io/badge/Support%20SLiMECORE%20Revival-Ko--fi-FF5E5B?style=for-the-badge&logo=ko-fi&logoColor=white)](https://ko-fi.com/slimecorerevivial)

Play **SLiMECORE** (`SLIMECORE Playtest`) **Online P2P with Friends** (via Room Codes like `SLIMECITY`), **100% Offline**, against **3v3 AI Bots**, and in **Solo Practice / Tutorial arenas** — no official matchmaking servers required!

> **Note:** This repository contains **only the lightweight Offline & Online P2P Add-On** (launchers, local mock backend, UE4SS Lua mods, 3-tier P2P sync bridge, offline configs, and a 33 KB binary patcher). **It does not redistribute the base game.** You must already have **`SLIMECORE Playtest`** downloaded via Steam.

### ⚡ Quick-Start Status & How-To-Play Notes
- **1️⃣ Obvious One-Click Play (`PLAY_THE_GAME.bat` / `SLiMECORE_P2P.bat`):** Double-click **`PLAY_THE_GAME.bat`** (or the **`Play SLiMECORE`** Desktop shortcut) to open the unified **4-Step Branded Launcher**: **(1) Select Character** (all 18 heroes in the roster) → **(2) Enter Nickname** → **(3) Pick ONLINE P2P or OFFLINE Mode** → **(4) Click LAUNCH SLiMECORE**!
- **2️⃣ Painless 2nd-PC Auto-Installer (`Setup_SLiMECORE_Node.bat`):** Moving your portable folder onto a second PC or setting up a fresh node? Double-click **`Setup_SLiMECORE_Node.bat`** — it auto-creates folders, copies missing files with resume/retry, skips already-present files, mints a fresh non-colliding Peer ID for PC #2, prints a **10-point `[PASS]/[FAIL]` checklist**, and creates **`PLAY_THE_GAME.bat`** + **`HOW_TO_PLAY.txt`**.
- **3️⃣ Smart Skip-If-Current Updates (Zero `Downloads` Clutter):** Checks your local `addon_version.txt`, `SteamPatch/addon_manifest.json` SHA-256 hashes, and GitHub blob hashes **before** downloading anything — if already up to date, it skips downloading completely in `<1s` and never drops stray files into `Downloads`.

---

## 📋 Requirements

- **Windows 10 / 11 (64-bit)**
- **`SLIMECORE Playtest`** installed via Steam (`Steam\steamapps\common\SLIMECORE Playtest`)
- **Zero extra installs needed!** Everything runs out-of-the-box using native Windows executables and PowerShell (`Python 3` is completely optional and only used if you choose to run the `.py` scripts directly).

---

## 🚀 Step-by-Step Setup Guide

### Method A: 1-Click Automatic Setup (Recommended)

1. **Download this repository:**
   - Click the green **`<> Code`** button at the top of this GitHub page and select **`Download ZIP`** (or run `git clone https://github.com/dionymonday/SLiMECORE-Offline-Addon.git`).
2. **Extract the ZIP** anywhere on your PC (for example, your `Downloads` or `Desktop` folder).
3. **Run the installer:**
   - **Patching an existing Steam install:** Double-click **`Install_Steam_Addon.bat`**.
   - **Setting up / verifying a 2nd-PC or portable node:** Double-click **`Setup_SLiMECORE_Node.bat`**.
   - If Windows SmartScreen appears, click **`More info`** → **`Run anyway`**.
4. **Automatic Installation, Verification & Patching:**
   - Automatically finds `SLIMECORE Playtest` via Steam libraries (`libraryfolders.vdf`) or sets up your target node directory with resume/retry and SHA-256 skip-if-present file checks.
   - Copies all launchers, mock backend, UE4SS mods, configs, and `SteamPatch/addon_manifest.json` into your game folder.
   - Backs up your original `GASShooterClient-Win64-Test.exe` to `GASShooterClient-Win64-Test.exe.orig` and applies the offline binary patch.
   - Leaves **`PLAY_THE_GAME.bat`** and a 3-line **`HOW_TO_PLAY.txt`** right at the root of your folder, creates the **`Play SLiMECORE`** shortcut on your Desktop, prints a clear **`[PASS]/[FAIL]` checklist**, and offers **`[Y/N] Launch the game now?`**!

> **Already installed an older version?** Simply open **`PLAY_THE_GAME.bat`** (`SLiMECORE_P2P.bat`) or double-click **`Update_SLiMECORE_Addon.bat`** — the Smart Updater checks your local hashes first and pulls only new updates from GitHub!

---

### Method B: Manual Drop-In / 2nd-PC Portable Setup

1. **For Steam Installs:** Open Steam → Right-click **`SLIMECORE Playtest`** → **Manage** → **Browse local files**, and extract/copy all files from this add-on directly into **`SLIMECORE Playtest`**.
2. **For Portable 2nd-PC Copies:** Copy your **`SLIMECORE Playtest`** folder onto the second PC.
3. Double-click **`Setup_SLiMECORE_Node.bat`** once (verifies all 10 readiness checks, mints a fresh non-colliding Peer ID on PC #2, stamps local SHA-256 update hashes, and creates **`PLAY_THE_GAME.bat`** + **`HOW_TO_PLAY.txt`** + **`Play SLiMECORE`** Desktop shortcut).
4. Anytime you want to play, double-click **`PLAY_THE_GAME.bat`**!

---

## 🔄 Smart Automatic Updates (Skip-If-Current & Zero Dependencies)

Whenever new fixes, maps, mods, or features are pushed to this GitHub repository, players receive them **automatically** without needing Git or Python installed — and **never re-download files they already have**:

- **Instant Zero-Wait Launch When Installed:** Once installed, double-clicking **`PLAY_THE_GAME.bat`** (`SLiMECORE_P2P.bat`) checks your local `addon_version.txt` + `SteamPatch/addon_manifest.json` and opens the launcher **instantly (`0s` wait)** without nagging or re-downloading on every launch, and never drops stray files into `Downloads`!
- **1-Click Manual Update Anytime:**
  - Click **`CHECK UPDATE`** right inside **`PLAY_THE_GAME.bat`** / **`SLiMECORE_P2P.bat`**, **or**
  - Press **`[U]`** inside `Launch_SLiMECORE_Offline.bat`, **or**
  - Click **`AUTO-UPDATE`** inside `CorehunterStudio.exe`, **or**
  - Double-click **`Update_SLiMECORE_Addon.bat`** in your game folder.

---

## 🎮 How to Launch & Play

Once installed, double-click **`PLAY_THE_GAME.bat`** at the top of your game folder (or **`Play SLiMECORE`** on your Desktop):

### Option 1: Branded 4-Step P2P & Offline Launcher (`PLAY_THE_GAME.bat` → `SLiMECORE_P2P.bat`)
Double-click **`PLAY_THE_GAME.bat`** (or **`SLiMECORE_P2P.bat`** / `Launch_SLiMECORE_P2P.bat`) for both Online P2P and Offline play:
- **Step 1 — Character Select (Very Top):** Pick any of the **18 playable characters** from the dynamic roster dropdown (synced with `Set_Hero.ps1`, `SelectedHero.txt`, and P2P hero metadata).
- **Step 2 — Player Nickname:** Validated, saved locally to `p2p_profile.json` + `PlayerName.txt`, never blank, and collision-safe via unique `#TAG` Peer IDs.
- **Step 3 — Explicit Online vs. Offline Mode Selector:**
  - **ONLINE P2P:** Choose **`HOST Match`** or **`JOIN Match`**, Room Code (e.g. **`SLIMECITY`**), and Host Target (`AUTO` LAN `:7778` + MQTT `:1883`, or Direct `HostIP:7779`).
  - **OFFLINE:** Disables P2P network traffic (`ENABLED=0` in `sync_config.txt`), runs local Mock AccelByte (`127.0.0.1:8088`), and boots solo/bot play with zero external connections.
- **Step 4 — Launch Button:** Boots cleanly into the **Main Menu** (no early team/rule locks) and writes a compact launch checkpoint note to `GASShooter\Saved\SaveGames\last_session_checkpoint.md`.

### Option 2: Main Offline & Solo Suite (`Launch_SLiMECORE_Offline.bat`)
Double-click **`Launch_SLiMECORE_Offline.bat`** to start the silent local authentication backend and open the interactive solo/bot menu:

> **Important for Solo Play:** Make sure to press **`[H]` first** to choose your character, then press **`[1]`** where **all single-player options are working**!

- **`[P]` Launch Online P2P Suite:** Opens `Launch_SLiMECORE_P2P.bat` directly.
- **`[H]` Choose Active Hero *(DO THIS FIRST FOR SOLO!)*:** Pick any of the **15 playable characters** before launching!
- **`[1]` Main Menu + 3D Lobby *(Recommended — All Single-Player Options Working!)*:** Launch into the full 3D lobby hangar where all single-player modes, training, bot matches, hero inspection, and settings work 100% offline.
- **`[A]` Scrimmage VS AI — 3v3 Siege Arena:** Direct-boot 3v3 match with AI teammate & enemy bots, buy-phase augments, objectives, and scoring.
- **`[M]` Scrimmage VS AI — Metropolitan Assault:** Direct-boot urban downtown 3v3 match with AI bots.
- **`[2]` Single-Player Tutorial:** Story-guided tutorial teaching slime movement, wall-climbing, and combat.
- **`[3]` Movement Academy:** Slime parkour course, climbing walls, and target dummies.
- **`[4]` Weapons Shooting Range:** DPS target gallery and ability testing stations.
- **`[5]`–`[7]` Sandbox Combat Arenas:** 3-Lane Combat Arena, Metropolitan Assault City, and Random Combat Playground.
- **`[8]` / `[9]` Quick CLI Host & Join:** Terminal-only room-code multiplayer shortcuts.
- **`[S]` / `[E]` All-Bot 3v3 Spectator & 24/7 AI Stream Director:** Watch 6 AI bots battle automatically with spectator camera controls.

### Option 3: Visual Hero Lounge (`CorehunterStudio.exe`)
Double-click **`CorehunterStudio.exe`** (or press **`[G]`** inside `Launch_SLiMECORE_Offline.bat`) to open the graphical **Corehunter Selection Lounge**:
- Preview character art, stats (Damage, Mobility, Defense, Control), weapons, skills, and ultimates.
- Click **"Select Hero & Lock In"** and launch straight into matches!

---

## 🦸 Playable Characters (18 Heroes in Dynamic Roster)

Select any character right at **Step 1** of **`PLAY_THE_GAME.bat`** (`SLiMECORE_P2P.bat`), press **`[H]`** in `Launch_SLiMECORE_Offline.bat`, or open **`CorehunterStudio.exe`**:

| # | Hero | Role / Archetype |
| :-: | :--- | :--- |
| **1** | **Basil** | Heavy Support / Frontline Tank |
| **2** | **Calico** | Stealth Assassin / High Agility |
| **3** | **Claypool (Knight)** | Melee Defender / Sword & Shield |
| **4** | **Scanner** | Recon Scout / Precision Sniper |
| **5** | **Operator** | Assault Heavy Gunner |
| **6** | **Fugu (Toxic)** | Poison Chemist / Area Denial |
| **7** | **Hatch (Nova / Selector)** | Tactical Energy Mage / Crowd Control |
| **8** | **Arms** | Close-Quarters Heavy Brawler |
| **9** | **Pop (Buster)** | Demolition & Explosives Specialist |
| **10** | **Anise (Vandal)** | High-Speed Skirmisher / Dual SMGs |
| **11** | **Hatsune Miku** *(Bonus Skin)* | Nova Skin — Energy Mage |
| **12** | **Hercule** *(Bonus Skin)* | Vandal Skin — World Champion |
| **13** | **Perfect Cell** *(Bonus Skin)* | Momo Skin — Stealth Assassin |
| **14** | **Rem** *(Bonus Skin)* | Momo Skin — Dream Familiar |
| **15** | **Juno** *(Bonus Skin)* | Fugu Skin — Slime Striker |
| **16** | **KaiKat** *(Bonus Skin)* | Vandal Skin — Vandal Striker |
| **17** | **Marker** *(Experimental)* | Experimental Prototype |
| **18** | **Glutton** *(Experimental)* | Experimental Prototype |

> **Tip:** Make sure the game is closed before switching heroes so the binary & Siege slot patch can apply cleanly.

---

## 🌐 Playing With Friends (Online P2P Playtest — Ready to Test!)

> **🧪 Online P2P & Offline Unified Build:** Double-click **`PLAY_THE_GAME.bat`** (or **`SLiMECORE_P2P.bat`** / the **`Play SLiMECORE`** Desktop shortcut). Works out-of-the-box on Windows 10/11 — **zero Python or Git install required**!

1. **Everyone — Open Launcher & Pick Character:**
   - Double-click **`PLAY_THE_GAME.bat`** (click **`CHECK UPDATE`** once if anyone is upgrading from an older build so everyone matches the same **`Build`** short-SHA in the header).
   - **Step 1:** Choose your **Character** from the 18-hero roster dropdown at the very top.
   - **Step 2:** Enter your **Player Nickname** (saved automatically; duplicate names across players are disambiguated via `#TAG` Peer IDs).
2. **Host Setup (Step 3 → Step 4):**
   - Select **`ONLINE P2P`** → **`HOST Match`**, type a **Room Code** (e.g. **`SLIMECITY`** — spaces/casing are normalized automatically and copied to your clipboard), and click **`4. LAUNCH SLiMECORE (ONLINE P2P)`**.
   - Inside the **Main Menu**, open **Custom Lobby**, wait for your friends to appear in the lobby roster, configure map/teams, and click **PLAY** *(or press **`F6`** in the Main Menu to quick-start the PvP Arena and broadcast travel to everyone in your Room Code)*.
3. **Friend (`Join`) Setup (Step 3 → Step 4):**
   - Select **`ONLINE P2P`** → **`JOIN Match`**.
   - **Host Target:** Leave set to **`AUTO`** for zero-IP discovery (automatically tries LAN Multicast `:7778` + Internet NAT Room Relay `:1883`), **or** enter the Host's direct endpoint (`HostIP:7779`) if using VPN / port-forwarding / `playit.gg`.
   - Enter the exact same **Room Code** (**`SLIMECITY`**) and click **`4. LAUNCH SLiMECORE (ONLINE P2P)`**.
   - When the Host starts the match, your game automatically travels into the arena with them!
4. **In-Match Buy Phase & Sync Controls:**
   - **Buy Phase / Item Shop:** Stays open on load (no forced early skip) so everyone can shop and press **`X`** to Ready Up, or the **Host** can press **`F2`** to sync-skip warmup for the whole room.
   - **Live Sync Diagnostics:** Press **`F7`** in-game anytime to log active P2P connection, Named Pipe, slot, team, and peer status.
   - See [`PLAY_WITH_FRIENDS_GUIDE.md`](PLAY_WITH_FRIENDS_GUIDE.md) for detailed networking tiers and tips.

---

## ⌨️ Controls & In-Game Hotkeys

### Gameplay & Slime Locomotion
| Action | Keybinding |
| :--- | :--- |
| **Move / Jump** | `W A S D` / `Spacebar` |
| **Primary Fire / Aim** | `Left Click` / `Right Click` |
| **Reload Weapon** | `R` |
| **Abilities 1 & 2 / Ultimate** | `F` / `E` / `Q` |
| **Slime Form (Wall-Climb & Slide)** | Hold `Left Shift` or `Left Ctrl` |
| **Slime Propulsion Launch** | While in Slime Form: `Left Click` (forward launch) or `Spacebar` (upward hop) |
| **Buy Phase Perk Pick & Ready Up** | `1`, `2`, `3` to pick augment, `X` to Ready Up |

### Quick-Fix & Utility Hotkeys
| Hotkey | Function |
| :-: | :--- |
| **`F1`** | **Unstick Mouse / Aim** (`CHEAT_SetInputModeGameOnly`) — press anytime cursor gets stuck! |
| **`F2`** | **Skip Warmup / Open Spawn Doors** (`CHEAT_SkipRoundState`) — in P2P, Host pressing `F2` sync-skips warmup for all peers! |
| **`F3`** | **Toggle Zero Cooldowns** (great for practicing abilities in solo arenas) |
| **`F5`** | **Unlock Movement Input** (`ResetIgnoreMoveInput`) |
| **`F6`** | **Main Menu PvP Escape Hatch** — while in Main Menu, launches PvP Arena & broadcasts map travel to your Room Code! |
| **`F7`** | **Check Online P2P Sync Status** — logs active Room, Slot, Team, Hero, RAM Pipe & connected peers to `UE4SS.log` |
| **`F8`** | **Open In-Game Session Panel** / Add Bots |
| **`F9`** | **Spawn AI Bots Into Match** (`CHEAT_AddBotsToMatch`) |
| **`F11`** | **Save Diagnostic Bookmark** — snapshots P2P/GAS state for bug reports |
| **`~` / `F10`** | **Toggle Unreal Developer Console** |

---

## 🛠️ Troubleshooting & FAQ

- **Friends don't see each other in the P2P Room / Custom Lobby**
  - Confirm everyone shows the same **`GitHub Build`** short-SHA in `Launch_SLiMECORE_P2P.bat` (click **`CHECK UPDATE`** if different) and entered the exact same **Room Code** (e.g. `SLIMECITY`).
  - Allow `python.exe` / `powershell.exe` through Windows Defender Firewall when prompted so UDP `:7778`/`:7779` and outbound TCP `:1883` (NAT Room Relay) are not blocked.
  - For lowest ping over the internet, the Host can optionally port-forward `UDP 7779` (or use VPN / `playit.gg`) and give Joiners `HostIP:7779` in the **Host Target** box; otherwise **`AUTO`** handles NAT fallback automatically.
- **"Local Offline Backend failed to start"**
  - Make sure `SLiMECORE_Backend.exe` / `mock_accelbyte.py` isn't blocked by antivirus.
  - You can reset all running helper processes anytime by pressing **`[K]` (Stop / Kill All SLiMECORE Processes)** in `Launch_SLiMECORE_Offline.bat`.
- **Mouse cursor is visible or WASD won't move after loading a map**
  - Press **`F1`** (and **`F5`** if needed) to immediately lock input to the game viewport.
- **Spawn room blast doors are closed**
  - Wait for the 7-second warmup timer, or press **`F2`** to open the doors immediately!
- **Sensitivity feels off**
  - Press **`[C]` (Restore Default Controls)** inside `Launch_SLiMECORE_Offline.bat`.
- **How do I restore my vanilla Steam files?**
  - Your original executable is backed up at `GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe.orig` (or simply run **Verify integrity of game files** in Steam Properties).

---

## 📂 Included Source Code & Components

Full source code is included alongside the pre-compiled Windows executables so the community can inspect, customize, or rebuild everything with standard Windows `.NET Framework csc.exe` / Python:

- `PLAY_THE_GAME.bat`, `HOW_TO_PLAY.txt`, `Setup_SLiMECORE_Node.bat` & `Setup_SLiMECORE_Node.ps1` — Obvious post-install game launcher, 3-line quick guide, and double-click 2nd-PC node auto-installer & 10-point readiness verifier
- `Install_Steam_Addon.bat`, `Update_SLiMECORE_Addon.bat` & `SteamPatch/` (`Apply_Steam_Addon.ps1`, `Update_SLiMECORE_Addon.ps1`, `addon_manifest.json`, `update_source.json`, `exe_patch.json`) — Auto-detects Steam, patches `GASShooterClient-Win64-Test.exe`, and delivers skip-if-current SHA-256 verified GitHub updates
- `SLiMECORE_P2P.bat`, `Launch_SLiMECORE_P2P.bat`, `SLIMECORE_P2P_Launcher.py` & `SteamPatch/SLiMECORE_P2P_Native.ps1` — Branded 4-step P2P & Offline GUI/CLI launcher (Python Tkinter + zero-dependency Windows Forms fallback)
- `SLiMECORE_P2P_Bridge.py` & `SteamPatch/SLiMECORE_P2P_Bridge.ps1` — 3-Tier P2P sidecar bridge (Direct UDP `:7779` -> LAN Multicast `:7778` -> MQTT NAT Relay `:1883` + zero-disk Win32 Named Pipes)
- `Launch_SLiMECORE_Offline.bat` & `Set_Hero.ps1` — Zero-dependency offline/solo launcher & hero switcher
- `SLiMECORE_Backend.cs` (`.exe`) & `mock_accelbyte.py` — Local offline authentication, LiveConfig, and dynamic Custom Lobby roster emulator
- `CorehunterStudio.cs` (`.exe`) & `SLiMECORE_Launcher.py` — Graphical WPF/Python Corehunter selection lounge
- `SLiMECORE_SyncBridge.cs` (`.exe`) & `SLiMECORE_RelayServer.cs` (`.exe`) — Room-code P2P & UDP multiplayer sync bridge
- `SlimeCore.cs` (`.exe`) & `control_manager.py` — CLI hero manager, hotkey helper & control restorer
- `Stream_AI_Manager.ps1` & `stream_ai_manager.py` — All-Bot 3v3 spectator & 24/7 AI stream director
- `GASShooter/Binaries/Win64/ue4ss/Mods/` — Custom Lua runtime mods (`SLiMECORE_LobbyPlay`, `SLiMECORE_OnlineSync`, `SLiMECORE_BotAI`, `SLiMECORE_HUDFix`, `SLiMECORE_GASWatchdog`)

---

## ❤️ Support SLiMECORE Revival

If you're enjoying playing SLiMECORE offline and want to support ongoing development (including Online Multiplayer & future updates), consider supporting the project on Ko-fi:

👉 **[https://ko-fi.com/slimecorerevivial](https://ko-fi.com/slimecorerevivial)**
