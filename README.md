# SLiMECORE Revival — Steam Offline & LAN Multiplayer Add-On

[![Support on Ko-fi](https://img.shields.io/badge/Support%20SLiMECORE%20Revival-Ko--fi-FF5E5B?style=for-the-badge&logo=ko-fi&logoColor=white)](https://ko-fi.com/slimecorerevivial)

Play **SLiMECORE** (`SLIMECORE Playtest`) **100% offline**, against **3v3 AI Bots**, and in **Solo Practice / Tutorial arenas** — no official matchmaking servers required!

> **Note:** This repository contains **only the lightweight Offline & LAN Add-On** (launchers, local mock backend, UE4SS Lua mods, P2P sync bridge, offline configs, and a 33 KB binary patcher). **It does not redistribute the base game.** You must already have **`SLIMECORE Playtest`** downloaded via Steam.

### ⚠️ Important Current Status & How-To-Start Notes
- **1️⃣ Select Your Character First (`[H]`):** At the moment, **you must select your character first by pressing `[H]`** inside `Launch_SLiMECORE_Offline.bat` before launching the game!
- **2️⃣ All Single-Player Options Work via Option `[1]`:** Press **`[1]` (Main Menu + 3D Lobby)** in `Launch_SLiMECORE_Offline.bat` — **all single-player options and modes are working through Option `[1]`!**
- **3️⃣ Online Multiplayer Status:** **Online multiplayer is still actively being worked on** (Work in Progress). Updates will roll out automatically via the built-in Auto-Updater!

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
   - Double-click **`Install_Steam_Addon.bat`**.
   - If Windows SmartScreen appears, click **`More info`** → **`Run anyway`**.
4. **Automatic Installation & Patching:**
   - The installer automatically scans your Steam libraries (`libraryfolders.vdf`) to find `SLIMECORE Playtest` (or opens a folder picker if installed in a custom directory).
   - Copies all offline launchers, mock backend, UE4SS mods, and configs into your game folder.
   - Backs up your original `GASShooterClient-Win64-Test.exe` to `GASShooterClient-Win64-Test.exe.orig` and applies the offline binary patch.
   - Creates a **`SLiMECORE Offline`** shortcut right on your Desktop!

---

### Method B: Manual Drop-In Setup

1. Open Steam → Right-click **`SLIMECORE Playtest`** → **Manage** → **Browse local files**.
2. Extract/copy all files and folders from this add-on directly into your **`SLIMECORE Playtest`** folder (choose **Replace files** when prompted for `GASShooter\Config` / `GASShooter\Content`).
3. Double-click **`Install_Steam_Addon.bat`** (or simply run **`Launch_SLiMECORE_Offline.bat`**, which automatically applies the first-time `.exe` offline patch if `.orig` does not exist yet!).

---

## 🔄 Automatic Updates (Zero Dependencies)

Whenever new fixes, maps, mods, or features are pushed to this GitHub repository, players receive them **automatically** without needing Git or Python installed:

- **Automatic on Startup:** Opening **`Launch_SLiMECORE_P2P.bat`** or **`Launch_SLiMECORE_Offline.bat`** performs a fast check against `dionymonday/SLiMECORE-Offline-Addon` and automatically downloads & installs any new update while preserving your saved P2P Display Name & chosen active Hero! *(If you have no internet connection, it skips in <1 second so offline play always works.)*
- **1-Click Manual Update Anytime:**
  - Click **`CHECK UPDATE`** right inside **`Launch_SLiMECORE_P2P.bat`**, **or**
  - Press **`[U]`** inside `Launch_SLiMECORE_Offline.bat`, **or**
  - Click **`AUTO-UPDATE`** inside `CorehunterStudio.exe`, **or**
  - Double-click **`Update_SLiMECORE_Addon.bat`** in your game folder.

---

## 🎮 How to Launch & Play

Once installed, open your `SLIMECORE Playtest` folder (or use the **`SLiMECORE Offline`** Desktop shortcut):

### Option 1: Main Offline & LAN Menu (`Launch_SLiMECORE_Offline.bat`)
Double-click **`Launch_SLiMECORE_Offline.bat`** to start the silent local authentication backend (`127.0.0.1:8080`) and open the interactive launcher menu:

> **Important:** Make sure to press **`[H]` first** to choose your character, then press **`[1]`** where **all single-player options are working**!

- **`[H]` Choose Active Hero *(DO THIS FIRST!)*:** Pick any of the **15 playable characters** before launching!
- **`[1]` Main Menu + 3D Lobby *(Recommended — All Single-Player Options Working!)*:** Launch into the full 3D lobby hangar where all single-player modes, training, bot matches, hero inspection, and settings work 100% offline.
- **`[A]` Scrimmage VS AI — 3v3 Siege Arena:** Direct-boot 3v3 match with AI teammate & enemy bots, buy-phase augments, objectives, and scoring.
- **`[M]` Scrimmage VS AI — Metropolitan Assault:** Direct-boot urban downtown 3v3 match with AI bots.
- **`[2]` Single-Player Tutorial:** Story-guided tutorial teaching slime movement, wall-climbing, and combat.
- **`[3]` Movement Academy:** Slime parkour course, climbing walls, and target dummies.
- **`[4]` Weapons Shooting Range:** DPS target gallery and ability testing stations.
- **`[5]`–`[7]` Sandbox Combat Arenas:** 3-Lane Combat Arena, Metropolitan Assault City, and Random Combat Playground.
- **`[8]` / `[9]` HOST & JOIN Multiplayer *(Work In Progress)*:** Online Room Code multiplayer — **currently still being worked on**.
- **`[S]` / `[E]` All-Bot 3v3 Spectator & 24/7 AI Stream Director:** Watch 6 AI bots battle automatically with spectator camera controls.

### Option 2: Visual Hero Lounge (`CorehunterStudio.exe`)
Double-click **`CorehunterStudio.exe`** (or press **`[G]`** inside `Launch_SLiMECORE_Offline.bat`) to open the graphical **Corehunter Selection Lounge**:
- Preview character art, stats (Damage, Mobility, Defense, Control), weapons, skills, and ultimates.
- Click **"Select Hero & Lock In"** and launch straight into matches!

---

## 🦸 Playable Characters (15 Heroes Included)

Press **`[H]`** in `Launch_SLiMECORE_Offline.bat` or open **`CorehunterStudio.exe`** to play as any of the **10 official Corehunters** plus **5 bonus character skins**:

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

> **Tip:** Make sure the game is closed before switching heroes so the binary & Siege slot patch can apply cleanly.

---

## 🌐 Playing With Friends (Online P2P Playtest — Ready to Test!)

> **🧪 Online P2P Playtest Build:** Double-click **`Launch_SLiMECORE_P2P.bat`** (or use the **`SLiMECORE Online P2P`** Desktop shortcut / Option **`[P]`** in `Launch_SLiMECORE_Offline.bat`). Both you and your friends automatically pull the latest P2P build from GitHub on startup — **zero Python or Git install required**!

1. **Both Players:** Double-click **`Launch_SLiMECORE_P2P.bat`** (or run **`Update_SLiMECORE_Addon.bat`** first if upgrading from an older ZIP).
2. **Host:**
   - Enter your **Player Display Name** (saved automatically; duplicate names are collision-safe via unique `#TAG` Peer IDs).
   - Select **`HOST Match`**, enter a **Special Room Code** (e.g. `SLIMECITY` — automatically trimmed & uppercased), and click **`LAUNCH TO MAIN MENU`**.
   - Configure map & teams inside the **Main Menu Custom Lobby** and press **PLAY** (or press **`F6`** in Main Menu to quick-launch PvP Arena).
3. **Joiners:**
   - Enter your **Player Display Name**, select **`JOIN Match`**, leave **Host Target** on **`AUTO`** (or paste `HostIP:7779` for direct UDP / VPN / port-forwarded play), enter the same **Room Code** (`SLIMECITY`), and click **`LAUNCH TO MAIN MENU`**.
   - When the Host starts the match, Joiners travel into the arena automatically. Buy Phase stays open until players Ready Up (**`X`**) or the Host manually skips warmup (**`F2`**); press **`F7`** in-game to log sync status.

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
| **`F2`** | **Skip Warmup / Open Spawn Doors** (`CHEAT_SkipRoundState`) — instant match start! |
| **`F3`** | **Toggle Zero Cooldowns** (great for practicing abilities in solo arenas) |
| **`F5`** | **Unlock Movement Input** (`ResetIgnoreMoveInput`) |
| **`F8`** | **Open In-Game Session Panel** / Add Bots |
| **`F9`** | **Spawn AI Bots Into Match** (`CHEAT_AddBotsToMatch`) |
| **`~` / `F10`** | **Toggle Unreal Developer Console** |

---

## 🛠️ Troubleshooting & FAQ

- **"Local Offline Backend failed to start on 127.0.0.1:8080"**
  - Make sure `SLiMECORE_Backend.exe` isn't quarantined/blocked by your antivirus, and no other program is using port `8080`.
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

- `Install_Steam_Addon.bat` & `SteamPatch/Apply_Steam_Addon.ps1` (`exe_patch.json`) — Auto-detects Steam & patches `GASShooterClient-Win64-Test.exe`
- `Launch_SLiMECORE_Offline.bat` & `Set_Hero.ps1` — Zero-dependency offline/LAN launcher & hero switcher
- `SLiMECORE_Backend.cs` (`.exe`) & `mock_accelbyte.py` — Local port `8080` offline authentication/lobby/wallet emulator
- `CorehunterStudio.cs` (`.exe`) & `SLiMECORE_Launcher.py` — Graphical WPF/Python Corehunter selection lounge
- `SLiMECORE_SyncBridge.cs` (`.exe`) & `SLiMECORE_RelayServer.cs` (`.exe`) — Room-code P2P & UDP multiplayer sync bridge
- `SlimeCore.cs` (`.exe`) & `control_manager.py` — CLI hero manager, hotkey helper & control restorer
- `Stream_AI_Manager.ps1` & `stream_ai_manager.py` — All-Bot 3v3 spectator & 24/7 AI stream director
- `GASShooter/Binaries/Win64/ue4ss/Mods/` — Custom Lua runtime mods (`SLiMECORE_LobbyPlay`, `SLiMECORE_OnlineSync`, `SLiMECORE_BotAI`, `SLiMECORE_HUDFix`, `SLiMECORE_GASWatchdog`)

---

## ❤️ Support SLiMECORE Revival

If you're enjoying playing SLiMECORE offline and want to support ongoing development (including Online Multiplayer & future updates), consider supporting the project on Ko-fi:

👉 **[https://ko-fi.com/slimecorerevivial](https://ko-fi.com/slimecorerevivial)**
