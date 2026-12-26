# SLiMECORE — Online P2P, LAN & Offline Multiplayer Guide

Welcome to the standalone **Offline & Online P2P Add-On** for **SLiMECORE** (`SLIMECORE Playtest`). This build equips the Steam Playtest client with a double-click P2P launcher, automatic GitHub updates, local mock authentication, Main Menu Custom Lobby roster sync, 15 playable heroes/skins, and a 3-tier P2P networking bridge so you and your friends can play anytime without official matchmaking servers.

---

## 🚀 1. Quick Start

Inside your `SLIMECORE Playtest` folder (or on your Desktop after running `Setup_SLiMECORE_Node.bat` / `Install_Steam_Addon.bat`), you have three ways to launch:

1. **Option A: Branded 4-Step P2P & Offline Launcher (`PLAY_THE_GAME.bat` / `SLiMECORE_P2P.bat` — Recommended!)**
   - Double-click **`PLAY_THE_GAME.bat`** (or **`Play SLiMECORE`** on your Desktop).
   - Smart update check verifies your local `addon_manifest.json` hashes first — if already current (or offline), it skips downloading completely in `<1s` and never drops files into `Downloads`.
   - Follow the 4 steps top-to-bottom: **(1) Select Character** (18-hero roster) → **(2) Player Nickname** (validated & persisted) → **(3) ONLINE P2P or OFFLINE Mode** → **(4) LAUNCH SLiMECORE**!
2. **Option B: Offline Solo & AI Bot Menu (`Launch_SLiMECORE_Offline.bat`)**
   - Double-click **`Launch_SLiMECORE_Offline.bat`** (or press **`[P]`** inside it to open the P2P Suite).
   - Press **`[H]`** to choose your Hero, then press **`[1]`** for full offline Main Menu modes, **`[A]`/`[M]`** for 3v3 Bot Scrimmages, or **`[U]`** to manually check GitHub updates.
3. **Option C: Corehunter Studio Lounge (`CorehunterStudio.exe`)**
   - Double-click `CorehunterStudio.exe` (or press **`[G]`** in `Launch_SLiMECORE_Offline.bat`) to preview all heroes, stats, abilities, and lock in your character visually.

---

## 🦸 2. Playable Heroes & How to Choose Your Character

SLiMECORE features **10 unique playable heroes**, each with their own abilities, weapons, passives, and playstyles:

| Hero | Role | Weapon / Primary | Special Abilities |
| :--- | :--- | :--- | :--- |
| **Basil** | Heavy Support / Tank | Blistering Bolt Rifle | Healing Orb, Re-Viel Totem, Area Defense |
| **Calico** | Stealth Assassin | Dual Slime Claws | High Agility, Smoke Cloak, Sneak Strike |
| **Claypool (Knight)** | Melee Defender | Sword & Shield | Slime Leap, Shield Bash, Isolation Arena |
| **Scanner** | Recon Scout / Sniper | Precision Tech Rifle | Sensor Sphere, Echo Pulse, Long-Range Scouting |
| **Operator** | Assault Heavy Gunner | Rapid-Fire Gatling | Overheat Vents, Suppressive Fire, Armor Shred |
| **Fugu (Toxic Personality)** | Area Denial / Poison | Slime Chem Emitter | Toxic Cloud, Lingering Pools, Acid Burst |
| **Nova (Selector / Hatch)** | Energy Mage / Crowd Control | Arc Projector | Sound Storm, Gravity Wells, Kinetic Stun |
| **Arms** | Heavy Brawler | Heavy Gauntlets | Ground Slam, Kinetic Shockwaves, Knockback |
| **Pop (Buster)** | Demolition Specialist | Slime Explosive Launcher | Cluster Mines, High-Impact Grenades, Breaching |
| **Anise** | Balanced Scout / Starter | Twin Blasters | Dash Glide, Balanced Burst, Rapid Maneuver |

### How to Select Your Hero:
1. **In the Launcher (Zero-Dependency Instant Selection - Option [H])**:
   - In `Launch_SLiMECORE_Offline.bat`, press **`[H]`** to open the Hero Selection menu.
   - Choose any hero (1-10) to immediately lock them in.
   - Works on any Windows PC out-of-the-box with **zero external dependencies** (no Python required!).
   - You will automatically spawn as this hero across all offline, scrimmage, and practice modes!
2. **In Corehunter Studio (Visual Hero Lounge - Option [G])**:
   - Launch `CorehunterStudio.exe` or press **`[G]`** in `Launch_SLiMECORE_Offline.bat`.
   - Inspect full 3D splash art, hero stats (Damage, Mobility, Defense, Control), weapons, and lore, then click **"Select Hero & Lock In"**!
3. **In the Locker Room (Interactive In-Game Roster)**:
   - When entering a Scrimmage match, you can browse character tabs and click glowing **"LOCK IN"**!
   - Press **`F1`** or **`F2`** to immediately open doors and jump straight into action.

---

## 🏟️ 3. Playable Game Modes & Arenas

| Mode / Map | Map Path | Description |
| :--- | :--- | :--- |
| **[E] 24/7 Endless AI Stream Mode** | Rotates Maps (`Meta_Assault_AI`, `Meta_MTRB_Siege_AI`) | **Automated 24/7 Broadcast:** Infinite AI vs AI matches with randomized hero picks every match, auto-director spectator camera, automated warmup skip, and live OBS overlay! |
| **[A] Scrimmage VS AI: 3v3 Siege Assault** | `/Game/Maps/Assault/Meta_Assault_AI` | **Recommended:** Full 3v3 official match with AI bots, announcements, countdown, altars, moving/shooting bots, and win score! |
| **[M] Scrimmage VS AI: Metropolitan Assault** | `/Game/Maps/Assault/Meta_Assault_AI` | Full 3v3 urban assault with AI bots across downtown city streets (requires high VRAM). |
| **[1] Main Menu & 3D Lobby** | `/Game/Maps/SET_MainMenu/MainMenu` | Original UI lobby and character inspection hangar. |
| **[2] Single-Player Tutorial** | `/Game/Maps/SET_Training/Tutorial/Tutorial_InWorld` | Guided story tutorial with slime movement, wall climbing, and combat training. |
| **[3] Movement Academy** | `/Game/Maps/SET_Training/BasicTraining/Basic_Training_P` | Movement parkour, slime climbing, target dummies, weapon mechanics, and live Hero Swap stations. |
| **[4] Weapons Shooting Range** | `/Game/Maps/SET_Training/ShootingRange/ShootingRange_P` | Shooting gallery, target dummies, weapon DPS testing, and ability stations. |
| **[5] 3-Lane Whitebox Combat Arena** | `/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map` | Competitive 3-lane team combat arena with towers and choke points. |
| **[6] Metropolitan Assault City** | `/Game/Maps/Assault/Meta_Assault` | Urban assault city map with full buildings, lanes, and objectives. |
| **[7] Random Combat Playground** | `/Game/Maps/Development/RandomCombatTest/RandomCombatTestMap` | Ability combat testing arena with spawners and destructibles. |

---

## 🎮 4. In-Game Controls, Abilities & Weapon Reload

### Core Combat & Abilities:
| Action | Key / Binding | Description |
| :--- | :--- | :--- |
| **Movement** | `W`, `A`, `S`, `D` | Character movement across the arena. |
| **Jump** | `Spacebar` | Standard vertical jump. |
| **Primary Fire (Shoot / Attack)** | `LeftMouseButton` (LMB) | Fires equipped weapon or swings melee weapon. Expends clip ammo. |
| **Secondary Fire (Aim Down Sights)** | `RightMouseButton` (RMB) | Precision aim / scoped fire / secondary fire mode. |
| **Weapon Reload** | `R` | Reloads weapon clip (consumes reserve ammo when clip is depleted). |
| **Ability 1 (Tactical)** | `F` or `C` | Activates character's primary skill (e.g. Basil Healing Orb, Scanner Sensor). |
| **Ability 2 (Defense / Utility)** | `E` | Activates character's secondary skill (e.g. Basil Re-Viel Totem, Calico Cloak). |
| **Ultimate Ability** | `Q` | Unleashes character ultimate when energy meter is fully charged. |
| **Sticker / Spray** | `C` | Character emote / sticker spray. |
| **Augment Pick (Round Start)** | `1`, `2`, `3` | Selects your round perk/upgrade during buy phase. |
| **Ready Up (Buy Phase)** | `X` | Confirms loadout and readies up. |

### Quick-Fix Hotkeys:
| Hotkey | Command | Function |
| :--- | :--- | :--- |
| **`~` (Tilde) / `F10`** | `ToggleConsole` | Opens the native Unreal Engine Developer Console. |
| **`F1`** | `CHEAT_SetInputModeGameOnly` | Unsticks mouse/aim and reclaims direct viewport control in one press! |
| **`F2`** | `CHEAT_SkipRoundState` | Skips warmup & opens spawn doors (when pressed by P2P Host, sync-skips warmup for all peers!). |
| **`F3`** | `CHEAT_ToggleCooldowns` | Toggles zero cooldowns for testing abilities in solo practice. |
| **`F5`** | `ResetIgnoreMoveInput` | Restores WASD movement and mouse look if ever locked. |
| **`F6`** | Main Menu PvP Escape Hatch | While in Main Menu, immediately starts PvP Arena and broadcasts travel to your Room Code! |
| **`F7`** | Online P2P Sync Status | Logs active Room Code, Peer Slot, Team, Hero, Named Pipe, and remote peers to `UE4SS.log`. |
| **`F8`** | `CHEAT_ShowSessionsPanel` | Opens the built-in Session Browser & Custom Lobby panel in-game! |
| **`F9`** | `CHEAT_AddBotsToMatch` | Instantly spawns AI teammate and enemy bots into the match! |
| **`F11`** | Diagnostic Bookmark | Captures a privacy-scrubbed diagnostic snapshot into `GASShooter\Saved\BugReports`. |

---

## 🏃 5. Slime Movement & Launch Controls

SLiMECORE features high-speed slime locomotion and propulsion physics:

| Action | Control | Description |
| :--- | :--- | :--- |
| **Enter Slime Form (Slide / Blob)** | **Hold `LeftShift` or `LeftControl`** | Transforms character into a high-speed slime blob capable of wall-riding and sliding. |
| **Slime Propulsion Launch** | **`LeftMouseButton` in Slime Form** (Tap or Hold & Release) | Charges up energy and **LAUNCHES** your slime forward at high velocity! |
| **Upward Slime Hop** | **`Spacebar` in Slime Form** | Launches your slime vertically into the air for elevated parkour and aerial assaults. |
| **Cancel Launch** | **`RightMouseButton`** | Cancels active propulsion charge. |

> [!NOTE]
> **Spawn Room Countdown**: Inside the spawn room before a round starts, abilities and slime propulsion are held by the base security field. The warmup countdown is configured to only 7 seconds, after which blast doors open and all abilities & slime charges become fully active! You can also tap **`F2`** to skip the warmup immediately.

---

## 🛠️ 6. Stability & Optimizations Applied

1. **Zero-Dependency Hero Switcher**:
   - Hero selection is now natively powered by PowerShell and `Set_Hero.ps1`, allowing any player to switch to any of the 10 heroes without needing Python installed.
2. **Weapon Reloading Enabled**:
   - Fixed infinite ammo override on weapon-based heroes (like Basil) so firing cleanly consumes clip ammo and pressing `R` triggers proper reloading.
3. **Instant Slime Charge**:
   - Enabled `PressPrimaryFireToLaunchForward` and `SlimeBoost` so tapping LMB in Slime Form instantly launches your character forward in addition to charge-and-release.
4. **Fast Warmup Transition**:
   - Reduced offline warmup duration down to 7 seconds so players don't have to wait 50+ seconds trapped behind spawn doors.
5. **VRAM & Shader Optimizations**:
   - Capped texture streaming pool size to 1200MB (`r.Streaming.PoolSize=1200`) and disabled experimental tessellation to guarantee smooth performance across 4GB VRAM laptops.

---

## 🌐 7. How to Play Online & LAN Multiplayer with Friends (`PLAY_THE_GAME.bat` / `SLiMECORE_P2P.bat`)

### Step 0: Painless 2nd-PC Setup & Smart Skip-If-Current Updates
- Moving your game folder onto a 2nd PC? Double-click **`Setup_SLiMECORE_Node.bat`** once to verify all 10 readiness checks, mint a unique non-colliding Peer ID, and generate **`PLAY_THE_GAME.bat`** + **`HOW_TO_PLAY.txt`**.
- Both you and your friends check **`https://github.com/dionymonday/SLiMECORE-Offline-Addon`** on startup; if local SHA-256 hashes already match, the download is skipped completely.
- Check the header of the `SLiMECORE P2P` window to confirm everyone shows the exact same **`Build`** short-SHA (click **`CHECK UPDATE`** if anyone is behind).

### Mode A: Zero-IP Room Code Play (Works Over Wi-Fi LAN & Internet NAT!)
1. **The Host:**
   - Double-click **`Launch_SLiMECORE_P2P.bat`**.
   - Enter your **Player Display Name** (saved automatically for next launch; even if two players enter the exact same name, unique `#TAG` Peer IDs prevent collisions).
   - Select **`HOST Match`**, enter a **Special Room Code** like **`SLIMECITY`** (spaces and lowercase are automatically normalized to uppercase `SLIMECITY` and copied to your clipboard), and click **`LAUNCH TO MAIN MENU`**.
   - In the **Main Menu**, open **Custom Lobby**, wait for your friends to appear in the lobby roster, configure map & teams, and click **PLAY** *(or press **`F6`** in Main Menu to quick-launch PvP Arena)*.
2. **Friends (`Join`):**
   - Double-click **`Launch_SLiMECORE_P2P.bat`**.
   - Enter your **Player Display Name**, select **`JOIN Match`**, leave **Host Target** set to **`AUTO`**, type **`SLIMECITY`**, and click **`LAUNCH TO MAIN MENU`**.
   - The P2P Bridge automatically discovers peers over **LAN Multicast (`239.255.77.78:7778`)** on the same network or falls back to the **Internet NAT Room Relay (`TCP 1883`)** across different networks, and auto-follows the Host into the match!

### Mode B: Low-Latency Direct UDP (`HostIP:7779` — Port-Forward / VPN / `playit.gg`)
For the lowest possible latency (`28 Hz` direct UDP packets without public broker hops) over the internet:
1. **Host** either forwards **`UDP Port 7779`** on their router, runs a UDP tunnel (e.g. `playit.gg` -> `127.0.0.1:7779`), or shares a virtual LAN (ZeroTier / Tailscale / Radmin), and clicks **`Copy My Host IP`** in `Launch_SLiMECORE_P2P.bat`.
2. **Friends** paste `<HostIP_or_Tunnel>:<Port>` (e.g. `203.0.113.42:7779` or `10.147.17.10:7779`) into **3. Host Identity / Target**, enter the same **Room Code** (`SLIMECITY`), and click **`LAUNCH TO MAIN MENU`**.
   - The Host's Tier 1 UDP star hub (`:7779`) relays state directly between all connected Joiners while still keeping LAN/MQTT fallback active automatically!

### In-Match Buy Phase & Sync Flow
- **No Early Locks:** Launching drops everyone cleanly into the **Main Menu** (`TEAM=-1` at boot). Live Hero & Team choices made in-game automatically sync back to all peers.
- **Buy Phase Ready-Up:** When entering an arena, the **Buy Phase / Item Store** stays open so players can shop and press **`X`** to Ready Up (or the Host can press **`F2`** to sync-skip warmup for everyone at once).
- **Status Check:** Press **`F7`** in-game anytime to verify `PIPE=true` and inspect connected remote peer slots in `UE4SS.log`.
