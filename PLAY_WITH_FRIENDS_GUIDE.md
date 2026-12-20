# SLiMECORE - Offline & LAN Multiplayer Guide

Welcome to your standalone, 100% offline-ready edition of **SLiMECORE** (`GASShooter`). This build has been modified and equipped with custom offline launchers, local mock authentication, developer console unlocks, character selection, match warmup skips, and direct P2P networking so you and your friends can play anytime without official playtest servers.

---

## 🚀 1. Quick Start

Inside your game folder (`SLIMECORE Playtest`), you have two easy ways to start:

1. **Option A: One-Click Batch Menu (Recommended)**
   - Double-click `Launch_SLiMECORE_Offline.bat`.
   - Automatically initializes the silent offline background authentication server.
   - Choose your Hero, play full 3v3 matches with bots, solo practice maps, or host a LAN match!
2. **Option B: Corehunter Studio & Graphical GUI Launcher**
   - Double-click `Launch_SLiMECORE_Offline.bat` and select **[G]**, or run `CorehunterStudio.exe`.
   - Visual lounge to preview all 10 heroes with portraits, stats, abilities, lore, and 1-click lock-in.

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
| **`F2`** | `CHEAT_SkipRoundState` | Forces round start, immediately opening all blast gates & spawn doors. |
| **`F3`** | `CHEAT_ToggleCooldowns` | Toggles zero cooldowns for testing abilities. |
| **`F5`** | `ResetIgnoreMoveInput` | Restores WASD movement and mouse look if ever locked. |
| **`F8`** | `CHEAT_ShowSessionsPanel` | Opens the built-in Session Browser & Custom Lobby panel in-game! |
| **`F9`** | `CHEAT_AddBotsToMatch` | Instantly spawns AI teammate and enemy bots into the match! |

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

## 🌐 7. How to Play Multiplayer with Friends

### Scenario A: Same Home Network (Local LAN)
1. **The Host**:
   - Open `Launch_SLiMECORE_Offline.bat` and select **[8] Host LAN Match**.
   - Note the **Local LAN IP** displayed at the top of the menu (e.g. `192.168.1.50`).
2. **The Friends**:
   - Open `Launch_SLiMECORE_Offline.bat` on their PCs and select **[9] Join Friend's Match**.
   - Enter the Host's IP and port: `192.168.1.50:7777`.

### Scenario B: Friends in Different Locations (ZeroTier Virtual LAN)
1. Both you and your friends download free **[ZeroTier](https://www.zerotier.com/)**.
2. Create a free virtual network and join the Network ID.
3. ZeroTier assigns everyone a virtual IP (e.g. `10.147.x.x`).
4. **Host** starts a match (`[8] Host LAN Match`).
5. **Friends** connect using the Host's ZeroTier IP: `10.147.xx.xx:7777`.
