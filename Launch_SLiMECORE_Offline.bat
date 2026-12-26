@echo off
setlocal enabledelayedexpansion
title SLiMECORE - Offline and LAN Launcher
color 0A

:: Navigate to script directory
cd /d "%~dp0"

:: Auto-detect game root folder
if exist "%~dp0GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe" (
    set "GAME_ROOT=%~dp0"
) else if exist "%~dp0SLIMECORE Playtest\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe" (
    set "GAME_ROOT=%~dp0SLIMECORE Playtest\"
) else (
    color 0C
    echo [ERROR] SLiMECORE executable not found!
    echo Looked in: "%~dp0" and "%~dp0SLIMECORE Playtest\"
    pause
    exit /b
)

set "GAME_ROOT_CLEAN=!GAME_ROOT!"
if "!GAME_ROOT_CLEAN:~-1!"=="\" set "GAME_ROOT_CLEAN=!GAME_ROOT_CLEAN:~0,-1!"
set "BIN_DIR=!GAME_ROOT!GASShooter\Binaries\Win64"
set "EXE=!BIN_DIR!\GASShooterClient-Win64-Test.exe"

:: Auto-apply Steam offline binary patch on first run if extracted directly into game folder
if not exist "!EXE!.orig" (
    if exist "%~dp0SteamPatch\Apply_Steam_Addon.ps1" (
        echo [First-Time Setup] Applying SLiMECORE Offline Steam Binary Patch...
        powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0SteamPatch\Apply_Steam_Addon.ps1" -TargetDir "!GAME_ROOT_CLEAN!" -PatchOnly
    )
)

:: Smart Skip-If-Current Update Check (skips completely if local version & manifest already exist)
if /i not "%~1"=="--skip-autoupdate" (
    if not exist "!GAME_ROOT!SteamPatch\addon_manifest.json" (
        if exist "!GAME_ROOT!SteamPatch\Update_SLiMECORE_Addon.ps1" (
            powershell -ExecutionPolicy Bypass -NoProfile -File "!GAME_ROOT!SteamPatch\Update_SLiMECORE_Addon.ps1" -TargetDir "!GAME_ROOT_CLEAN!" -AutoStartup
            if !ERRORLEVEL! EQU 10 (
                echo [Auto-Updater] Restarting launcher with latest update...
                start "" "%~f0" --skip-autoupdate
                exit /b
            )
        )
    )
)
)

:: Ensure SLiMECORE Offline Backend is running on port 8080 (prefer mock_accelbyte.py)
set "SCRIPT_DIR=%~dp0"
if "!SCRIPT_DIR:~-1!"=="\" set "SCRIPT_DIR=!SCRIPT_DIR:~0,-1!"
call :ENSURE_BACKEND

set "LOCAL_IP=127.0.0.1"
for /f "tokens=4" %%a in ('route print 2^>nul ^| findstr 0.0.0.0 ^| findstr /v "0.0.0.0.*0.0.0.0"') do (
    set "LOCAL_IP=%%a"
)

set "OFFLINE_CMDS=CHEAT_SetInputModeGameOnly; CHEAT_SetTeam 0; ResetIgnoreMoveInput; ResetIgnoreLookInput"
set "SCRIMMAGE_CMDS=CHEAT_SetTeam 0; ResetIgnoreMoveInput; ResetIgnoreLookInput"

:MENU
cls
set "CURRENT_HERO=Basil (Heavy Support / Tank)"
if exist "!GAME_ROOT!GASShooter\Saved\SaveGames\SelectedHero.txt" (
    set /p CURRENT_HERO=<"!GAME_ROOT!GASShooter\Saved\SaveGames\SelectedHero.txt"
) else (
    where python >nul 2>&1
    if !ERRORLEVEL! EQU 0 (
        if exist "!GAME_ROOT!control_manager.py" (
            for /f "delims=" %%h in ('python "!GAME_ROOT!control_manager.py" --get-hero 2^>nul') do (
                set "CURRENT_HERO=%%h"
            )
        )
    )
)

echo ===============================================================================
echo                   SLiMECORE - 100%% OFFLINE + LAN LAUNCHER                     
echo ===============================================================================
echo   Local LAN IP Address : !LOCAL_IP! (Share with friends for LAN play)
echo   Active Playable Hero : !CURRENT_HERO!
echo   Gameplay Controls    : WASD Move, LMB Shoot, RMB Aim, R Reload
echo   Slime Form ^& Charge  : LShift or LCtrl (Slime Form) -^> LMB (Charge / Propulsion)
echo   Hero Abilities       : F (Ability 1), E (Ability 2), Q (Ultimate), Y (Sticker)
echo   In-Game Hotkeys      : F1 (Aim/Controls Unstick), F2 (Skip Warmup / Open Doors)
echo   Support Project      : https://ko-fi.com/slimecorerevivial
echo ===============================================================================
echo.
echo   [!] QUICK START: Press [H] FIRST to choose your character, then press [1]
echo       (All Single-Player options work through [1]! Online is still WIP.)
echo.
echo   [H] CHOOSE ACTIVE HERO FIRST! (Current: !CURRENT_HERO!)
echo.
echo   --- SINGLE-PLAYER ^& MAIN MENU (ALL SINGLE-PLAYER OPTIONS WORKING!) ---
echo   [1] Main Menu + 3D Lobby (RECOMMENDED - All Single-Player Options Work Here!)
echo   [2] Single-Player Tutorial (Mechanics, Controls, Story, Objectives)
echo   [3] Movement Academy (Hero Parkour, Slime Climbing, Dummies)
echo   [4] Weapons Shooting Range (Target Practice, Abilities)
echo   [5] 3-Lane Combat Arena (Full Siege Arena Layout)
echo   [6] Metropolitan Assault City (Urban Combat Map)
echo   [7] Random Combat Playground (Combat Test Map with Spawners)
echo.
echo   --- DIRECT SCRIMMAGE VS AI ^& SPECTATOR MODES ---
echo   [A] Scrimmage VS AI: 3v3 Siege Arena (Play vs AI Bots)
echo   [M] Scrimmage VS AI: Metropolitan Assault (Heavy Urban Combat - High VRAM)
echo   [S] Spectate AI vs AI Match (Pure Spectator - 6 AI Bots Fight, You Spectate)
echo   [E] 24/7 Endless AI vs AI Stream Director (Infinite Spectator/Bot Matches + OBS)
echo.
echo   --- MULTIPLAYER ONLINE / LAN (DOUBLE-CLICK P2P PLAYTEST) ---
echo   [P] Launch NEW Online P2P Suite (Custom Name, Host/Join, SLIMECITY - Auto-Updates!)
echo   [8] Quick HOST Match (CLI Room Code)
echo   [9] Quick JOIN Friend's Match (CLI Room Code)
echo.
echo   --- DEBUG ^& ALL-BOT LAB (1-Click Test Modes) ---
echo   [D] Mock Online 3v3 Scrimmage (Backend + Local UDP Relay + SyncBridge + 5 Bots)
echo   [B] All-Bot 3v3 Match (6 AI Bots Fight, You Watch - 1-Click Start)
echo   [F] Full Live Siege Map (Meta_Assault + Objectives/Corewalkers + Bots)
echo   [R] Restore Normal 3v3 AI Bots (Reset Bot Count ^& Warmup Timers)
echo   [K] Stop / Kill All SLiMECORE Processes (Game, Relay, SyncBridge, Backend)
echo.
echo   --- UTILITIES ---
echo   [U] Check ^& Grab Latest Update from GitHub (Auto-Updater)
echo   [G] Launch Graphical GUI Launcher Suite
echo   [C] Restore Default Controls (Reset Sensitivity and Keybinds)
echo   [0] Exit
echo.
echo ===============================================================================
set "CHOICE="
set /p "CHOICE=Select an option [P, A, M, S, E, H, D, B, F, R, K, 0-9, U, G, C]: "
if not defined CHOICE goto MENU
set "CHOICE=!CHOICE: =!"
set "CHOICE=!CHOICE:[=!"
set "CHOICE=!CHOICE:]=!"

if /i "!CHOICE!"=="P" goto LAUNCH_P2P_SUITE
if /i "!CHOICE!"=="U" goto RUN_UPDATER
if /i "!CHOICE!"=="H" goto CHOOSE_HERO
if /i "!CHOICE!"=="D" goto LAUNCH_MOCK_ONLINE
if /i "!CHOICE!"=="B" goto LAUNCH_SPECTATE_MATCH
if /i "!CHOICE!"=="F" goto LAUNCH_FULL_SIEGE_TEST
if /i "!CHOICE!"=="R" goto DEBUG_RESTORE_BOTS
if /i "!CHOICE!"=="K" goto DEBUG_STOP_ALL
if /i "!CHOICE!"=="E" goto LAUNCH_247_STREAM
if /i "!CHOICE!"=="S" goto LAUNCH_SPECTATE_MATCH
if /i "!CHOICE!"=="A" goto LAUNCH_SCRIMMAGE_SIEGE
if /i "!CHOICE!"=="M" goto LAUNCH_SCRIMMAGE_ASSAULT
if /i "!CHOICE!"=="1" goto LAUNCH_MENU
if /i "!CHOICE!"=="2" goto LAUNCH_TUTORIAL
if /i "!CHOICE!"=="3" goto LAUNCH_MOVEMENT
if /i "!CHOICE!"=="4" goto LAUNCH_SHOOTING
if /i "!CHOICE!"=="5" goto LAUNCH_3LANE
if /i "!CHOICE!"=="6" goto LAUNCH_ASSAULT
if /i "!CHOICE!"=="7" goto LAUNCH_COMBAT
if /i "!CHOICE!"=="8" goto LAUNCH_HOST
if /i "!CHOICE!"=="9" goto LAUNCH_JOIN
if /i "!CHOICE!"=="G" goto LAUNCH_GUI
if /i "!CHOICE!"=="C" goto RESTORE_CONTROLS
if /i "!CHOICE!"=="0" exit /b
goto MENU

:CHOOSE_HERO
cls
echo ===============================================================================
echo                            SELECT ACTIVE HERO                                  
echo ===============================================================================
echo   Current Active Hero  : !CURRENT_HERO!
echo   Choose your playable character for all offline and AI Scrimmage matches:
echo.
echo   [1] Basil                 - Heavy Support / Tank / Frontliner
echo   [2] Calico                - Stealth Assassin / High Agility
echo   [3] Claypool (Knight)     - Melee Defender / Sword and Shield
echo   [4] Scanner               - Sniper / Tech Reconnaissance / Long Range
echo   [5] Operator              - Assault Specialist / Heavy Firepower
echo   [6] Fugu (Toxic)          - Poison / Area Denial / Cloud Control
echo   [7] Hatch (Selector)      - Tactical Utility / Crowd Control
echo   [8] Arms                  - Heavy Brawler / Close-Quarters Bruiser
echo   [9] Pop                   - Trapper / Explosives Expert
echo   [10] Anise                - Speedster / Flanker
echo   [11] Hatsune Miku         - Nova Skin / Energy Mage
echo   [12] Hercule              - Vandal Skin / World Champion
echo   [13] Perfect Cell         - Momo Skin / Stealth Assassin
echo   [14] Rem                  - Momo Skin / Dream Familiar
echo   [15] Juno                 - Fugu Skin / Slime Striker
echo   [0] Back to Main Menu
echo.
echo ===============================================================================
set "HCHOICE="
set /p "HCHOICE=Select Hero [1-15 or hero name, 0 to cancel]: "
if not defined HCHOICE goto CHOOSE_HERO
set "HCHOICE=!HCHOICE: =!"
set "HCHOICE=!HCHOICE:[=!"
set "HCHOICE=!HCHOICE:]=!"
if "!HCHOICE!"=="0" goto MENU

set "TARGET_HERO="
if /i "!HCHOICE!"=="1" set "TARGET_HERO=Basil"
if /i "!HCHOICE!"=="2" set "TARGET_HERO=Calico"
if /i "!HCHOICE!"=="3" set "TARGET_HERO=Claypool"
if /i "!HCHOICE!"=="4" set "TARGET_HERO=Scanner"
if /i "!HCHOICE!"=="5" set "TARGET_HERO=Operator"
if /i "!HCHOICE!"=="6" set "TARGET_HERO=Fugu"
if /i "!HCHOICE!"=="7" set "TARGET_HERO=Hatch"
if /i "!HCHOICE!"=="8" set "TARGET_HERO=Arms"
if /i "!HCHOICE!"=="9" set "TARGET_HERO=Pop"
if /i "!HCHOICE!"=="10" set "TARGET_HERO=Anise"
if /i "!HCHOICE!"=="11" set "TARGET_HERO=Miku"
if /i "!HCHOICE!"=="12" set "TARGET_HERO=Hercule"
if /i "!HCHOICE!"=="13" set "TARGET_HERO=PerfectCell"
if /i "!HCHOICE!"=="14" set "TARGET_HERO=Rem"
if /i "!HCHOICE!"=="15" set "TARGET_HERO=Juno"
if /i "!HCHOICE!"=="Basil" set "TARGET_HERO=Basil"
if /i "!HCHOICE!"=="Calico" set "TARGET_HERO=Calico"
if /i "!HCHOICE!"=="Claypool" set "TARGET_HERO=Claypool"
if /i "!HCHOICE!"=="Knight" set "TARGET_HERO=Claypool"
if /i "!HCHOICE!"=="Cilantro" set "TARGET_HERO=Claypool"
if /i "!HCHOICE!"=="Scanner" set "TARGET_HERO=Scanner"
if /i "!HCHOICE!"=="Operator" set "TARGET_HERO=Operator"
if /i "!HCHOICE!"=="Fugu" set "TARGET_HERO=Fugu"
if /i "!HCHOICE!"=="Toxic" set "TARGET_HERO=Fugu"
if /i "!HCHOICE!"=="Hatch" set "TARGET_HERO=Hatch"
if /i "!HCHOICE!"=="Selector" set "TARGET_HERO=Hatch"
if /i "!HCHOICE!"=="Nova" set "TARGET_HERO=Hatch"
if /i "!HCHOICE!"=="Arms" set "TARGET_HERO=Arms"
if /i "!HCHOICE!"=="Pop" set "TARGET_HERO=Pop"
if /i "!HCHOICE!"=="Buster" set "TARGET_HERO=Pop"
if /i "!HCHOICE!"=="Anise" set "TARGET_HERO=Anise"
if /i "!HCHOICE!"=="Vandal" set "TARGET_HERO=Anise"
if /i "!HCHOICE!"=="Miku" set "TARGET_HERO=Miku"
if /i "!HCHOICE!"=="HatsuneMiku" set "TARGET_HERO=Miku"
if /i "!HCHOICE!"=="Hercule" set "TARGET_HERO=Hercule"
if /i "!HCHOICE!"=="MrSatan" set "TARGET_HERO=Hercule"
if /i "!HCHOICE!"=="PerfectCell" set "TARGET_HERO=PerfectCell"
if /i "!HCHOICE!"=="Cell" set "TARGET_HERO=PerfectCell"
if /i "!HCHOICE!"=="Rem" set "TARGET_HERO=Rem"
if /i "!HCHOICE!"=="Juno" set "TARGET_HERO=Juno"

if not defined TARGET_HERO (
    echo.
    echo [ERROR] Invalid hero selection: "!HCHOICE!". Please enter 1-15 or a hero name.
    pause
    goto CHOOSE_HERO
)

tasklist /fi "imagename eq GASShooterClient-Win64-Test.exe" 2>nul | findstr /i "GASShooterClient-Win64-Test.exe" >nul
if !ERRORLEVEL! EQU 0 (
    echo.
    echo [WARNING] SLiMECORE is currently running! Close the game first so the hero
    echo           binary patch can be applied cleanly.
    echo.
)

set "HERO_SET_OK=0"
python --version >nul 2>&1
if !ERRORLEVEL! EQU 0 (
    if exist "!GAME_ROOT!control_manager.py" (
        python "!GAME_ROOT!control_manager.py" --set-hero "!TARGET_HERO!"
        if !ERRORLEVEL! EQU 0 set "HERO_SET_OK=1"
    )
)
if "!HERO_SET_OK!"=="0" (
    if exist "!GAME_ROOT!Set_Hero.ps1" (
        powershell -ExecutionPolicy Bypass -NoProfile -File "!GAME_ROOT!Set_Hero.ps1" "!TARGET_HERO!"
        if !ERRORLEVEL! EQU 0 set "HERO_SET_OK=1"
    )
)

echo.
if "!HERO_SET_OK!"=="0" (
    echo [ERROR] Failed to switch hero to !TARGET_HERO!.
    pause
    goto MENU
)
timeout /t 2 >nul
goto MENU

:DISABLE_ONLINE_SYNC
taskkill /f /im SLiMECORE_SyncBridge.exe >nul 2>&1
if exist "!GAME_ROOT!GASShooter\Saved\OnlineSync" (
    echo ENABLED=0>"!GAME_ROOT!GASShooter\Saved\OnlineSync\sync_config.txt"
    del /q /f "!GAME_ROOT!GASShooter\Saved\OnlineSync\lobby_roster.txt" >nul 2>&1
    del /q /f "!GAME_ROOT!GASShooter\Saved\OnlineSync\current_map.txt" >nul 2>&1
)
del /q /f "!GAME_ROOT!GASShooter\Saved\SaveGames\pending_solo_boot_travel.txt" >nul 2>&1
goto :eof

:STAGE_SOLO_VIA_MAINMENU
if not exist "!GAME_ROOT!GASShooter\Saved\SaveGames" mkdir "!GAME_ROOT!GASShooter\Saved\SaveGames"
> "!GAME_ROOT!GASShooter\Saved\SaveGames\pending_solo_boot_travel.txt" echo(!SOLO_BOOT_PAYLOAD!
start "" "%EXE%" /Game/Maps/SET_MainMenu/MainMenu -game -windowed -ResX=%~1 -ResY=%~2 -nosteam
exit /b

:LAUNCH_MENU
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
echo Launching SLiMECORE Main Menu (Offline Mode - Borderless)...
start "" "%EXE%" /Game/Maps/SET_MainMenu/MainMenu -game -windowed -noborder -ResX=1920 -ResY=1080 -nosteam
exit /b

:ENSURE_BACKEND
:: Align DefaultEngine.ini to 127.0.0.1:8080 when using native SLiMECORE_Backend.exe
if exist "!GAME_ROOT!GASShooter\Config\DefaultEngine.ini" (
    powershell -NoProfile -Command "$p='!GAME_ROOT!GASShooter\Config\DefaultEngine.ini'; $t=[IO.File]::ReadAllText($p); if ($t.Contains('127.0.0.1:8088')) { [IO.File]::WriteAllText($p, $t.Replace('127.0.0.1:8088','127.0.0.1:8080')) }" >nul 2>&1
)
netstat -ano 2>nul | findstr /r /c:":8080 .*LISTENING" >nul
if !ERRORLEVEL! EQU 0 goto :eof

:: 1. Primary (Zero-Dependency Native Binary - identical on all Windows PCs)
if exist "!GAME_ROOT!SLiMECORE_Backend.exe" (
    start "SLiMECORE Offline Backend" /min "!GAME_ROOT!SLiMECORE_Backend.exe"
) else if exist "!SCRIPT_DIR!\SLiMECORE_Backend.exe" (
    start "SLiMECORE Offline Backend" /min "!SCRIPT_DIR!\SLiMECORE_Backend.exe"
)

for /L %%w in (1,1,6) do (
    netstat -ano 2>nul | findstr /r /c:":8080 .*LISTENING" >nul
    if !ERRORLEVEL! EQU 0 goto :eof
    timeout /t 1 /nobreak >nul
)

:: 2. Fallback to real Python mock_accelbyte.py (rejects Microsoft Store python.exe stub)
python -c "import sys" >nul 2>&1
if !ERRORLEVEL! EQU 0 (
    if exist "!GAME_ROOT!mock_accelbyte.py" (
        start "SLiMECORE Mock Backend" /min python "!GAME_ROOT!mock_accelbyte.py"
    ) else if exist "!SCRIPT_DIR!\mock_accelbyte.py" (
        start "SLiMECORE Mock Backend" /min python "!SCRIPT_DIR!\mock_accelbyte.py"
    )
)

for /L %%w in (1,1,8) do (
    netstat -ano 2>nul | findstr /r /c:":8080 .*LISTENING" >nul
    if !ERRORLEVEL! EQU 0 goto :eof
    timeout /t 1 /nobreak >nul
)

color 0C
echo.
echo [ERROR] Local Offline Backend failed to start on 127.0.0.1:8080!
echo         Check that SLiMECORE_Backend.exe is not blocked by antivirus
echo         and no other app is holding port 8080.
pause
color 0A
goto :eof

:LAUNCH_TUTORIAL
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
echo Launching Single-Player Tutorial (staging LiveConfig via Main Menu)...
set "SOLO_BOOT_PAYLOAD=/Game/Maps/SET_Training/Tutorial/Tutorial_InWorld"
goto :LAUNCH_SOLO_1080P

:LAUNCH_MOVEMENT
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
echo Launching Movement Academy (staging LiveConfig via Main Menu)...
set "SOLO_BOOT_PAYLOAD=/Game/Maps/SET_Training/BasicTraining/Basic_Training_P"
goto :LAUNCH_SOLO_1080P

:LAUNCH_SHOOTING
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
echo Launching Weapons Shooting Range (staging LiveConfig via Main Menu)...
set "SOLO_BOOT_PAYLOAD=/Game/Maps/SET_Training/ShootingRange/ShootingRange_P"
goto :LAUNCH_SOLO_1080P

:LAUNCH_3LANE
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
echo Launching 3-Lane Combat Arena (staging LiveConfig via Main Menu)...
set "SOLO_BOOT_PAYLOAD=/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map"
goto :LAUNCH_SOLO_1080P

:LAUNCH_ASSAULT
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
echo Launching Metropolitan Assault City (staging LiveConfig via Main Menu)...
set "SOLO_BOOT_PAYLOAD=/Game/Maps/Assault/Meta_Assault"
goto :LAUNCH_SOLO_1080P

:LAUNCH_SOLO_1080P
call :STAGE_SOLO_VIA_MAINMENU 1920 1080
exit /b

:LAUNCH_247_STREAM
echo Launching SLiMECORE 24/7 Endless AI Stream Director...
if exist "!GAME_ROOT!Launch_24-7_AI_Stream.bat" (
    call "!GAME_ROOT!Launch_24-7_AI_Stream.bat"
) else (
    python "!GAME_ROOT!stream_ai_manager.py" --res 1920x1080 --timeout 600 --cam spectate
)
goto MENU

:LAUNCH_SPECTATE_MATCH
cls
echo ===============================================================================
echo       ALL-BOT 3v3 SPECTATOR MATCH (6 AI BOTS FIGHT, YOU SPECTATE)
echo ===============================================================================
echo Spectator Camera: LMB/N = Next Bot, P = Prev Bot, 1-6 = Hero, RMB/M = Free-Cam
echo.
:: Disable OnlineSync so it does not conflict with Spectator AI vs AI
if exist "!GAME_ROOT!GASShooter\Saved\OnlineSync" (
    echo ENABLED=0>"!GAME_ROOT!GASShooter\Saved\OnlineSync\sync_config.txt"
)
set "PYTHON_EXE="
for /f "delims=" %%p in ('where python 2^>nul') do (
    if not defined PYTHON_EXE set "PYTHON_EXE=%%p"
)
if defined PYTHON_EXE (
    if exist "!GAME_ROOT!stream_ai_manager.py" (
        echo Opening All-Bot 3v3 Director in a new window...
        set "PYTHONUTF8=1"
        start "SLiMECORE All-Bot 3v3 Director" /D "!GAME_ROOT!" "!PYTHON_EXE!" stream_ai_manager.py --res 1280x720 --timeout 600 --cam spectate --manual-cam --once
        timeout /t 2 >nul
        goto MENU
    )
)
if exist "!GAME_ROOT!Stream_AI_Manager.ps1" (
    echo Opening All-Bot 3v3 PowerShell Director in a new window...
    start "SLiMECORE All-Bot 3v3 Director" powershell -NoExit -ExecutionPolicy Bypass -NoProfile -File "!GAME_ROOT!Stream_AI_Manager.ps1" -Res "1280x720" -Timeout 600 -Cam spectate -ManualCam -Once
    timeout /t 2 >nul
    goto MENU
)
echo [ERROR] stream_ai_manager.py / Stream_AI_Manager.ps1 not found!
pause
goto MENU

:RESTORE_NORMAL_AI
where python >nul 2>&1
if !ERRORLEVEL! EQU 0 (
    if exist "!GAME_ROOT!control_manager.py" (
        python "!GAME_ROOT!control_manager.py" --restore-ai >nul 2>&1
        goto :eof
    )
)
if exist "!GAME_ROOT!GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\BP_ModeComponent_AddAI.uexp.bak" (
    copy /y "!GAME_ROOT!GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\BP_ModeComponent_AddAI.uexp.bak" "!GAME_ROOT!GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\BP_ModeComponent_AddAI.uexp" >nul 2>&1
)
if exist "!GAME_ROOT!GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\DA_SiegeConfig.uexp.bak" (
    copy /y "!GAME_ROOT!GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\DA_SiegeConfig.uexp.bak" "!GAME_ROOT!GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\DA_SiegeConfig.uexp" >nul 2>&1
)
goto :eof

:LAUNCH_SCRIMMAGE_SIEGE
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
call :RESTORE_NORMAL_AI
echo Launching Scrimmage VS AI: 3v3 Siege Arena (staging LiveConfig via Main Menu)...
set "SOLO_BOOT_PAYLOAD=/Game/Maps/Assault/Meta_Assault_AI"
goto :LAUNCH_SOLO_1080P

:LAUNCH_SCRIMMAGE_ASSAULT
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
call :RESTORE_NORMAL_AI
echo Launching Scrimmage VS AI: Metropolitan Assault (staging LiveConfig via Main Menu)...
set "SOLO_BOOT_PAYLOAD=/Game/Maps/Assault/Meta_Assault_AI"
goto :LAUNCH_SOLO_1080P

:LAUNCH_COMBAT
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
echo Launching Random Combat Playground (staging LiveConfig via Main Menu)...
set "SOLO_BOOT_PAYLOAD=/Game/Maps/Development/RandomCombatTest/RandomCombatTestMap"
goto :LAUNCH_SOLO_1080P

:LAUNCH_HOST
cls
del /q /f "!GAME_ROOT!GASShooter\Saved\SaveGames\pending_solo_boot_travel.txt" >nul 2>&1
call :ENSURE_BACKEND
set "SYNC_DIR=!GAME_ROOT!GASShooter\Saved\OnlineSync"
if not exist "!SYNC_DIR!" mkdir "!SYNC_DIR!"
echo ===============================================================================
echo                HOST ONLINE MATCH (ROOM CODE - NO IP NEEDED!)
echo ===============================================================================
echo   Type a simple Room Code (e.g. SlimeCity), or press Enter to auto-generate!
echo.
set "ROOM_CODE="
set /p "ROOM_CODE=Enter Room Code [Enter for random code]: "
if not defined ROOM_CODE (
    for /f "usebackq delims=" %%c in (`powershell -NoProfile -Command "$a=@('Slime','Neon','Core','Blob','Hyper','Goo','Turbo','Pixel'); $b=@('City','Zone','Core','Arena','Dash','Blast','Squad','Base'); ($a | Get-Random)+($b | Get-Random)+(Get-Random -Minimum 10 -Maximum 99)"`) do set "ROOM_CODE=%%c"
)
if not defined ROOM_CODE set "ROOM_CODE=SlimeCity"

:: Auto-copy room code to clipboard for easy sharing
<nul set /p="!ROOM_CODE!" | clip >nul 2>&1

echo.
echo ===============================================================================
echo   YOUR ROOM CODE : !ROOM_CODE!   (Copied to clipboard! Paste in Discord)
echo ===============================================================================
echo   Share "!ROOM_CODE!" with your friends so they can join via [9] JOIN Match!
echo.

for /f "tokens=1" %%h in ("!CURRENT_HERO!") do set "CLEAN_HERO=%%h"
if not defined CLEAN_HERO set "CLEAN_HERO=Basil"

taskkill /f /im SLiMECORE_SyncBridge.exe >nul 2>&1
if exist "!GAME_ROOT!SLiMECORE_SyncBridge.exe" (
    start "SLiMECORE Room: !ROOM_CODE!" /min "!GAME_ROOT!SLiMECORE_SyncBridge.exe" --mode code --role host --room "!ROOM_CODE!" --name "%USERNAME%" --team -1 --hero "!CLEAN_HERO!" --dir "!SYNC_DIR!"
    timeout /t 1 /nobreak >nul
) else (
    echo [WARN] SLiMECORE_SyncBridge.exe not found in !GAME_ROOT!
)

call :RESTORE_NORMAL_AI
set "SLIMECORE_SYNC_DIR=!SYNC_DIR!"
echo Launching SLiMECORE Main Menu + 3D Lobby as Host (Room: !ROOM_CODE!)...
start "" "%EXE%" /Game/Maps/SET_MainMenu/MainMenu -game -windowed -noborder -ResX=1920 -ResY=1080 -nosteam
exit /b

:LAUNCH_JOIN
cls
del /q /f "!GAME_ROOT!GASShooter\Saved\SaveGames\pending_solo_boot_travel.txt" >nul 2>&1
call :ENSURE_BACKEND
set "SYNC_DIR=!GAME_ROOT!GASShooter\Saved\OnlineSync"
if not exist "!SYNC_DIR!" mkdir "!SYNC_DIR!"
echo ===============================================================================
echo                JOIN FRIEND'S MATCH (ROOM CODE - NO IP NEEDED!)
echo ===============================================================================
echo.
set "LAST_ROOM=SlimeCity"
if exist "!SYNC_DIR!\last_room.txt" (
    set /p LAST_ROOM=<"!SYNC_DIR!\last_room.txt"
)
set "ROOM_CODE="
set /p "ROOM_CODE=Enter Friend's Room Code [Enter for !LAST_ROOM!]: "
if not defined ROOM_CODE set "ROOM_CODE=!LAST_ROOM!"
echo !ROOM_CODE!>"!SYNC_DIR!\last_room.txt"

echo.
echo Connecting to Room: !ROOM_CODE! (Rules ^& Teams managed by Host in Main Menu)...

for /f "tokens=1" %%h in ("!CURRENT_HERO!") do set "CLEAN_HERO=%%h"
if not defined CLEAN_HERO set "CLEAN_HERO=Basil"

taskkill /f /im SLiMECORE_SyncBridge.exe >nul 2>&1
if exist "!GAME_ROOT!SLiMECORE_SyncBridge.exe" (
    start "SLiMECORE Room: !ROOM_CODE!" /min "!GAME_ROOT!SLiMECORE_SyncBridge.exe" --mode code --role join --room "!ROOM_CODE!" --name "%USERNAME%" --team -1 --hero "!CLEAN_HERO!" --dir "!SYNC_DIR!"
    timeout /t 1 /nobreak >nul
) else (
    echo [WARN] SLiMECORE_SyncBridge.exe not found in !GAME_ROOT!
)

call :RESTORE_NORMAL_AI
set "SLIMECORE_SYNC_DIR=!SYNC_DIR!"
echo Launching SLiMECORE Main Menu + 3D Lobby (Room: !ROOM_CODE!)...
start "" "%EXE%" /Game/Maps/SET_MainMenu/MainMenu -game -windowed -noborder -ResX=1920 -ResY=1080 -nosteam
exit /b

:LAUNCH_P2P_SUITE
if exist "!GAME_ROOT!Launch_SLiMECORE_P2P.bat" (
    start "" "!GAME_ROOT!Launch_SLiMECORE_P2P.bat"
    exit /b
)
if exist "%~dp0Launch_SLiMECORE_P2P.bat" (
    start "" "%~dp0Launch_SLiMECORE_P2P.bat"
    exit /b
)
echo [ERROR] Launch_SLiMECORE_P2P.bat not found! Press [U] to pull latest update from GitHub.
pause
goto MENU

:LAUNCH_GUI
if exist "!GAME_ROOT!CorehunterStudio.exe" (
    echo Starting Corehunter Studio Lounge...
    start "" "!GAME_ROOT!CorehunterStudio.exe"
    exit /b
)
where python >nul 2>&1
if %ERRORLEVEL% EQU 0 (
    if exist "!GAME_ROOT!SLiMECORE_Launcher.py" (
        echo Starting SLiMECORE GUI Suite...
        start "" python "!GAME_ROOT!SLiMECORE_Launcher.py"
        exit /b
    )
)
echo Graphical Launcher requires CorehunterStudio.exe or Python.
pause
goto MENU

:LAUNCH_MOCK_ONLINE
cls
echo ===============================================================================
echo              DEBUG: MOCK ONLINE 3v3 SCRIMMAGE (LOCAL RELAY + BOTS)
echo ===============================================================================
echo.
call :RESTORE_NORMAL_AI
set "SYNC_DIR=!GAME_ROOT!GASShooter\Saved\OnlineSync"
if not exist "!SYNC_DIR!" mkdir "!SYNC_DIR!"

:: Ensure Offline Backend is running on port 8080
call :ENSURE_BACKEND

:: Restart Local UDP Relay Server on 7777
taskkill /f /im SLiMECORE_RelayServer.exe >nul 2>&1
if exist "!GAME_ROOT!SLiMECORE_RelayServer.exe" (
    echo Starting SLiMECORE_RelayServer.exe on 127.0.0.1:7777...
    start "SLiMECORE Relay Server" /min "!GAME_ROOT!SLiMECORE_RelayServer.exe" --port 7777
    timeout /t 1 /nobreak >nul
)

:: Restart SyncBridge connected to local relay
taskkill /f /im SLiMECORE_SyncBridge.exe >nul 2>&1
if exist "!GAME_ROOT!SLiMECORE_SyncBridge.exe" (
    echo Starting SLiMECORE_SyncBridge.exe for Room SCRIM1...
    start "SLiMECORE Sync Bridge" /min "!GAME_ROOT!SLiMECORE_SyncBridge.exe" --server 127.0.0.1:7777 --room SCRIM1 --name "%USERNAME%" --team 0 --dir "!SYNC_DIR!"
    timeout /t 1 /nobreak >nul
)

echo.
echo Launching Mock Online 3v3 Full Siege Scrimmage on Meta_Assault (F2 Skip Warmup, F6 Item Store, F7 Sync)...
set "SLIMECORE_SYNC_DIR=!SYNC_DIR!"
start "" "%EXE%" /Game/Maps/Assault/Meta_Assault -game -windowed -ResX=1280 -ResY=720 -nosteam -ExecCmds="CHEAT_SetTeam 0; CHEAT_AddBotsToMatch 5; ResetIgnoreMoveInput; ResetIgnoreLookInput"
exit /b

:LAUNCH_FULL_SIEGE_TEST
cls
echo ===============================================================================
echo     DEBUG: FULL LIVE SIEGE MAP (Meta_Assault + Objectives + Bots)
echo ===============================================================================
echo   Press F2 = Skip Warmup, F6 = Item Store, F8 = Add 6 Bots, F9 = Refresh HUD
echo.
call :DISABLE_ONLINE_SYNC
call :ENSURE_BACKEND
call :RESTORE_NORMAL_AI
set "SOLO_BOOT_PAYLOAD=/Game/Maps/Assault/Meta_Assault|CHEAT_AddBotsToMatch 5"
call :STAGE_SOLO_VIA_MAINMENU 1280 720
exit /b

:DEBUG_RESTORE_BOTS
cls
echo Restoring normal 3v3 AI bot config (5 bots + default timers)...
call :RESTORE_NORMAL_AI
echo.
echo [OK] 3v3 AI bot config restored!
pause
goto MENU

:DEBUG_STOP_ALL
cls
echo Stopping all SLiMECORE processes...
taskkill /f /im GASShooterClient-Win64-Test.exe >nul 2>&1
taskkill /f /im SLiMECORE_RelayServer.exe >nul 2>&1
taskkill /f /im SLiMECORE_SyncBridge.exe >nul 2>&1
taskkill /f /im SLiMECORE_Backend.exe >nul 2>&1
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='python.exe'\" | Where-Object { $_.CommandLine -like '*mock_accelbyte.py*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }" >nul 2>&1
echo.
echo [OK] All SLiMECORE game/relay/backend processes stopped.
pause
goto MENU

:RUN_UPDATER
cls
if exist "!GAME_ROOT!SteamPatch\Update_SLiMECORE_Addon.ps1" (
    powershell -ExecutionPolicy Bypass -NoProfile -File "!GAME_ROOT!SteamPatch\Update_SLiMECORE_Addon.ps1" -TargetDir "!GAME_ROOT_CLEAN!" -CooldownMinutes 0
    if !ERRORLEVEL! EQU 10 (
        echo [Auto-Updater] Restarting launcher with latest update...
        start "" "%~f0" --skip-autoupdate
        exit /b
    )
) else (
    echo [ERROR] SteamPatch\Update_SLiMECORE_Addon.ps1 not found!
)
echo.
pause
goto MENU

:RESTORE_CONTROLS
cls
echo ===============================================================================
echo                      RESTORE FACTORY DEFAULT CONTROLS                          
echo ===============================================================================
echo.
echo Resetting mouse sensitivity, controller deadzones, and default keybindings...
echo.
where python >nul 2>&1
if %ERRORLEVEL% EQU 0 (
    if exist "!GAME_ROOT!control_manager.py" (
        python "!GAME_ROOT!control_manager.py" --restore
    )
) else (
    echo [NOTICE] Python not found. Sensitivity is already pre-configured to 0.07.
)
echo.
pause
goto MENU
