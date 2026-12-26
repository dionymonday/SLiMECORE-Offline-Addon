@echo off
setlocal enabledelayedexpansion
title SLiMECORE - Double-Click P2P Launcher
color 0B
cd /d "%~dp0"

:: 1. Auto-detect SLIMECORE Playtest game root
if exist "%~dp0GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe" (
    set "GAME_ROOT=%~dp0"
) else if exist "%~dp0SLIMECORE Playtest\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe" (
    set "GAME_ROOT=%~dp0SLIMECORE Playtest\"
) else (
    color 0C
    echo [ERROR] SLiMECORE executable not found in "%~dp0" or "%~dp0SLIMECORE Playtest\"!
    pause
    exit /b 1
)

set "EXE=!GAME_ROOT!GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
set "STEAM_PATCH=!GAME_ROOT!SteamPatch"
if not exist "!STEAM_PATCH!\Update_SLiMECORE_Addon.ps1" (
    if exist "%~dp0SteamPatch\Update_SLiMECORE_Addon.ps1" set "STEAM_PATCH=%~dp0SteamPatch"
)

:: 2. First-time Steam offline binary patch check (on fresh Steam installs)
if not exist "!EXE!.orig" (
    if exist "!STEAM_PATCH!\Apply_Steam_Addon.ps1" (
        echo [First-Time Setup] Applying SLiMECORE Offline Steam Binary Patch...
        powershell -ExecutionPolicy Bypass -NoProfile -File "!STEAM_PATCH!\Apply_Steam_Addon.ps1" -TargetDir "!GAME_ROOT!" -PatchOnly -NoPrompt
    )
)

:: 3. Automatic GitHub Update Check (4s fast timeout; skips instantly if offline or already up to date)
if /i not "%~1"=="--skip-autoupdate" (
    if exist "!STEAM_PATCH!\Update_SLiMECORE_Addon.ps1" (
        powershell -ExecutionPolicy Bypass -NoProfile -File "!STEAM_PATCH!\Update_SLiMECORE_Addon.ps1" -TargetDir "!GAME_ROOT!" -AutoStartup
        if !ERRORLEVEL! EQU 10 (
            echo [Auto-Updater] Restarting P2P Launcher with latest GitHub update...
            start "" "%~f0" --skip-autoupdate
            exit /b 0
        )
    )
)

set "LAUNCHER_PY=!GAME_ROOT!SLIMECORE_P2P_Launcher.py"
if not exist "!LAUNCHER_PY!" set "LAUNCHER_PY=%~dp0SLIMECORE_P2P_Launcher.py"

:: 4. Prefer real Python 3 + Tkinter (rejects fake Microsoft Store python.exe stub)
python -c "import sys, tkinter" >nul 2>&1
if !ERRORLEVEL! EQU 0 (
    if exist "!LAUNCHER_PY!" (
        where pythonw.exe >nul 2>&1
        if !ERRORLEVEL! EQU 0 (
            start "" pythonw.exe "!LAUNCHER_PY!"
        ) else (
            start "" python.exe "!LAUNCHER_PY!"
        )
        exit /b 0
    )
)

py -3 -c "import sys, tkinter" >nul 2>&1
if !ERRORLEVEL! EQU 0 (
    if exist "!LAUNCHER_PY!" (
        start "" pyw.exe -3 "!LAUNCHER_PY!" 2>nul || start "" py.exe -3 "!LAUNCHER_PY!"
        exit /b 0
    )
)

:: 5. Zero-Dependency Windows PowerShell Forms Fallback (for Steam friends without Python installed!)
if exist "!STEAM_PATCH!\SLiMECORE_P2P_Native.ps1" (
    start "" powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -NoProfile -File "!STEAM_PATCH!\SLiMECORE_P2P_Native.ps1" -GameRoot "!GAME_ROOT!"
    exit /b 0
)

color 0C
echo [ERROR] Could not launch SLiMECORE P2P Suite (missing both Python 3 and SteamPatch\SLiMECORE_P2P_Native.ps1).
pause
exit /b 1
