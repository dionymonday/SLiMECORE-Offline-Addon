@echo off
setlocal enabledelayedexpansion
title SLiMECORE - 24/7 Endless 3v3 AI Stream Director
color 0B

cd /d "%~dp0"

:: Auto-detect game root
if exist "%~dp0GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe" (
    set "GAME_ROOT=%~dp0"
) else if exist "%~dp0SLIMECORE Playtest\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe" (
    set "GAME_ROOT=%~dp0SLIMECORE Playtest\"
) else (
    color 0C
    echo [ERROR] SLiMECORE executable not found!
    pause
    exit /b
)

:: Auto-detect Python or fallback to native PowerShell
set "RUNNER_MODE=powershell"
set "PYTHON_EXE="

if exist "%LOCALAPPDATA%\Programs\Python\Python310\python.exe" (
    set "PYTHON_EXE=%LOCALAPPDATA%\Programs\Python\Python310\python.exe"
    set "RUNNER_MODE=python"
)

if not defined PYTHON_EXE (
    for /d %%p in ("%LOCALAPPDATA%\Programs\Python\Python*") do (
        if exist "%%p\python.exe" (
            set "PYTHON_EXE=%%p\python.exe"
            set "RUNNER_MODE=python"
        )
    )
)

if not defined PYTHON_EXE (
    for /d %%p in ("%ProgramFiles%\Python*") do (
        if exist "%%p\python.exe" (
            set "PYTHON_EXE=%%p\python.exe"
            set "RUNNER_MODE=python"
        )
    )
)

if not defined PYTHON_EXE (
    where python >nul 2>&1
    if !ERRORLEVEL! EQU 0 (
        python -c "import sys" >nul 2>&1
        if !ERRORLEVEL! EQU 0 (
            set "PYTHON_EXE=python"
            set "RUNNER_MODE=python"
        )
    )
)

:: Ensure SLiMECORE Offline Backend is running
tasklist /fi "imagename eq SLiMECORE_Backend.exe" 2>nul | findstr /i "SLiMECORE_Backend.exe" >nul
if %ERRORLEVEL% NEQ 0 (
    if exist "!GAME_ROOT!SLiMECORE_Backend.exe" (
        echo [INFO] Starting background offline authentication server...
        start "" /b "!GAME_ROOT!SLiMECORE_Backend.exe"
        timeout /t 1 /nobreak >nul
    )
)

:MENU
cls
echo ===============================================================================
echo            SLiMECORE - 24/7 ENDLESS 3v3 AI STREAM DIRECTOR                     
echo ===============================================================================
echo   This mode continuously runs infinite 3v3 AI vs AI matches back-to-back:
echo    * Pure Spectator Mode (?SpectatorOnly=1): You are a Spectator, NOT a player
echo    * Full 6 AI Bots (3v3 Blue vs Red) on Metropolitan Assault (Meta_Assault_AI)
echo    * Randomized Hero Picks every match across Blue and Red teams
echo    * Fast 8s locker warmup + seamless progression through all rounds/altars
echo    * Spectator Controls: LMB/N (Next Bot), P (Prev), 1-6 (Hero), RMB/M (Free-Cam)
echo    * Real-time OBS esports broadcast overlay with hero splash art and stats
echo ===============================================================================
echo.
echo   [1] AI vs AI Broadcast Spectator (1080p - Auto-Camera switches bots) [Default]
echo   [2] AI vs AI Free Spectator      (1080p - You control Spectator camera)
echo   [3] Autonomous AI Bot Fighter    (1080p - 1st-Person Bot + Auto-Spectate)
echo   [4] AI vs AI Broadcast Spectator (720p  - Low VRAM Auto-Camera)
echo   [5] Preview OBS Live Stream Overlay in Browser (http://127.0.0.1:8080/stream_overlay.html)
echo   [0] Exit to Desktop
echo.
echo ===============================================================================
choice /c 123450 /t 5 /d 1 /n /m "Select an option [1-5, 0] (auto-starts [1] in 5s): "

if %ERRORLEVEL% EQU 1 goto START_1080P_BROADCAST
if %ERRORLEVEL% EQU 2 goto START_1080P_MANUAL_SPECTATE
if %ERRORLEVEL% EQU 3 goto START_1080P_FIGHTER
if %ERRORLEVEL% EQU 4 goto START_720P_BROADCAST
if %ERRORLEVEL% EQU 5 goto PREVIEW_OVERLAY
if %ERRORLEVEL% EQU 6 exit /b
goto MENU

:START_1080P_BROADCAST
echo.
echo Launching 24/7 AI vs AI Broadcast Spectator (1080p - !RUNNER_MODE!)...
if "!RUNNER_MODE!"=="python" (
    "!PYTHON_EXE!" "!GAME_ROOT!stream_ai_manager.py" --res 1920x1080 --timeout 600 --cam spectate
) else (
    powershell -ExecutionPolicy Bypass -NoProfile -File "!GAME_ROOT!Stream_AI_Manager.ps1" -Res "1920x1080" -Timeout 600 -Cam spectate
)
pause
goto MENU

:START_1080P_MANUAL_SPECTATE
echo.
echo Launching 24/7 AI vs AI Free Spectator (1080p - !RUNNER_MODE!)...
echo Controls: LMB/N = Next Bot, P = Prev Bot, 1-6 = Hero, RMB/M = Free-Fly (WASD/E/Q)
if "!RUNNER_MODE!"=="python" (
    "!PYTHON_EXE!" "!GAME_ROOT!stream_ai_manager.py" --res 1920x1080 --timeout 600 --cam spectate --manual-cam
) else (
    powershell -ExecutionPolicy Bypass -NoProfile -File "!GAME_ROOT!Stream_AI_Manager.ps1" -Res "1920x1080" -Timeout 600 -Cam spectate -ManualCam
)
pause
goto MENU

:START_720P_BROADCAST
echo.
echo Launching 24/7 AI vs AI Broadcast Spectator (720p - !RUNNER_MODE!)...
if "!RUNNER_MODE!"=="python" (
    "!PYTHON_EXE!" "!GAME_ROOT!stream_ai_manager.py" --res 1280x720 --timeout 600 --cam spectate
) else (
    powershell -ExecutionPolicy Bypass -NoProfile -File "!GAME_ROOT!Stream_AI_Manager.ps1" -Res "1280x720" -Timeout 600 -Cam spectate
)
pause
goto MENU

:START_1080P_FIGHTER
echo.
echo Launching 24/7 Autonomous AI Bot Fighter Stream in 1080p (!RUNNER_MODE!)...
if "!RUNNER_MODE!"=="python" (
    "!PYTHON_EXE!" "!GAME_ROOT!stream_ai_manager.py" --res 1920x1080 --timeout 600 --cam fighter
) else (
    powershell -ExecutionPolicy Bypass -NoProfile -File "!GAME_ROOT!Stream_AI_Manager.ps1" -Res "1920x1080" -Timeout 600 -Cam fighter
)
pause
goto MENU

:PREVIEW_OVERLAY
if exist "!GAME_ROOT!CorehunterStudio_Assets\stream_overlay.html" (
    start "" "http://127.0.0.1:8080/stream_overlay.html"
) else (
    echo [ERROR] Overlay file not found at: !GAME_ROOT!CorehunterStudio_Assets\stream_overlay.html
)
timeout /t 2 >nul
goto MENU
