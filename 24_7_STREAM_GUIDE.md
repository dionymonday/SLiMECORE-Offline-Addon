# 📺 SLiMECORE — 24/7 Endless 3v3 AI Stream Guide

Welcome to the automated **24/7 Endless 3v3 AI Match Director** for **SLiMECORE** (`GASShooter`). This system lets you turn SLiMECORE into a fully automated, continuous, 24/7 esports live stream for Twitch, YouTube, or Kick—with **zero human intervention required**.

---

## ⚡ What This Mode Does

1. **Strict 3v3 AI vs AI Mode**:
   - Matches run on **Metropolitan Assault 3v3** (`/Game/Maps/Assault/Meta_Assault_AI`).
   - 3v3 teams (Blue Squad vs Red Squad) battle across multiple rounds and rotating altars (**Ocean Altar** ➔ **Electric Altar** ➔ **Fire Altar**).

2. **Automated Match Start (No Pressing X Required)**:
   - The director automatically monitors the game state. As soon as the match reaches the Locker Room (`State.MTRB.RoundLobby`), it focuses the game window and automatically sends `X` (`ToggleBuyPhaseReady`) and `F2` (`CHEAT_SkipRoundState`).
   - The warmup countdown skips immediately and spawn doors open smoothly without requiring any human keyboard or mouse input!

3. **Autonomous Bot Controller (Local Character Plays Itself)**:
   - The local character is driven by an autonomous AI combat bot:
     - **Forward Movement**: Automatically sprints (`W`) and dashes/slides (`LeftShift`).
     - **Obstacle Navigation**: Jumps (`Space`) and strafes (`A`/`D`) around corners and ledges.
     - **Dynamic Aiming**: Smoothly sweeps camera yaw and pitch across the active altar.
     - **Combat Fire**: Pulses weapon bursts (Left Click) and ADS/charge (Right Click).
     - **Hero Abilities**: Automatically triggers Hero Abilities on cooldown (`F` Ability 1, `E` Ability 2, `Q` Ultimate) and reloads (`R`).
   - All 6 characters on the field are actively fighting!

4. **Randomized Hero Picks Every Single Match**:
   - Both teams (Blue Squad & Red Squad) are automatically drafted with fresh, randomized hero compositions before every game via `BP_GameMode_Siege.uexp`.
   - Shuffles between all core heroes (**Basil**, **Calico**, **Claypool/Knight**, **Scanner**, **Nova/Hatch**, **Anise**), ensuring varied team synergy, unique combat matchups, and dynamic gameplay on stream.

5. **Seamless Round-to-Round Progression**:
   - As each round ends (`State.MTRB.RoundComplete`), the director resets controls and immediately readies up for the next round.
   - Automatically loops through all rounds and altars until match completion.

6. **Bulletproof 24/7 Watchdog & Clean Memory Cycling**:
   - Each match runs in a fresh, isolated process cycle to prevent RAM/VRAM leaks during multi-day streams.
   - Automatic watchdog catches any unexpected freezes, hung processes, or crashes and safely relaunches a fresh match within seconds.

7. **Broadcast-Ready OBS / Streamlabs Overlay**:
   - Includes a custom-built, esports-style HTML5 overlay (`stream_overlay.html`) with animated team banners, official character portrait art, live match timer, active altar indicator, and round stats.

---

## 🚀 1. How to Launch

You have two easy ways to start:

### Option A: Dedicated 1-Click Stream Launcher (Recommended)
Double-click **`Launch_24-7_AI_Stream.bat`** in your game folder:
- **`[1]` Start 24/7 3v3 AI Stream Mode - 1080p (Recommended)**
- **`[2]` Start 24/7 3v3 AI Stream Mode - 720p (Lightweight / Laptop VRAM)**
- **`[3]` Preview OBS Live Stream Overlay in Default Web Browser**

### Option B: From the Offline Launcher Menu
Double-click **`Launch_SLiMECORE_Offline.bat`** and press **`[E]`** (`24/7 Endless AI Stream Mode`).

---

## 🎬 2. Setting Up in OBS Studio or Streamlabs

Setting up the stream takes less than 2 minutes:

### Step 1: Add the Game Viewport
1. In OBS, create a new Scene named `SLiMECORE 24/7 AI`.
2. Add a **Game Capture** source:
   - Mode: **Capture specific window**
   - Window: `[GASShooterClient-Win64-Test.exe]: Slimecore`
   - Window Match Priority: **Match title, otherwise find window of same executable**
   - Hook Rate: **Normal**

### Step 2: Add the Esports Stream Overlay
1. In the same Scene, add a **Browser Source** above the Game Capture:
   - Check **Local file**
   - Browse to: `CorehunterStudio_Assets\stream_overlay.html`
   - Width: `1920`
   - Height: `1080`
   - Custom CSS: *(leave default or blank)*
   - Check **Shutdown source when not visible** and **Refresh browser when scene becomes active**
2. The overlay features a transparent gameplay viewport so the active combat shows directly behind the broadcast graphics!

### Step 3 (Optional): Simple Text Sources
If you prefer standard OBS Text sources, the director automatically writes:
- `stream_match_title.txt`: e.g. `MATCH #5: [BLUE] Basil, Nova, Scanner  VS  [RED] Calico, Claypool, Anise`
- `stream_status.txt`: e.g. `LIVE COMBAT (Round 1) | Metropolitan Assault | Ocean Altar`

---

## ⚙️ 3. Command Line Arguments

You can run `stream_ai_manager.py` or `Stream_AI_Manager.ps1` directly with custom command line flags:

```powershell
python stream_ai_manager.py --res 1920x1080 --timeout 600
```
Or with PowerShell:
```powershell
powershell -ExecutionPolicy Bypass -File Stream_AI_Manager.ps1 -Res 1920x1080 -Timeout 600
```

| Argument | Default | Description |
| :--- | :--- | :--- |
| `--res <width>x<height>` | `1920x1080` | Window resolution for the game client (e.g. `1920x1080` or `1280x720`). |
| `--timeout <seconds>` | `600` (10m) | Max match duration in seconds before cycling to the next match. |
