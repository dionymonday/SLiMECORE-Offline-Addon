@echo off
setlocal enabledelayedexpansion
title SLiMECORE - Branded P2P ^& Offline Launcher
color 0B
cd /d "%~dp0"

:: 1. Auto-detect SLiMECORE game root (NO trailing backslash so \" never escapes PowerShell quotes!)
set "GAME_ROOT="
if exist "%~dp0GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe" (
    set "GAME_ROOT=%~dp0"
) else if exist "%~dp0SLIMECORE Playtest\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe" (
    set "GAME_ROOT=%~dp0SLIMECORE Playtest"
)

if not defined GAME_ROOT (
    color 0C
    echo [ERROR] SLiMECORE executable not found in "%~dp0" or "%~dp0SLIMECORE Playtest"!
    echo         Please double-click Setup_SLiMECORE_Node.bat first to verify/install core files.
    pause
    exit /b 1
)

if "!GAME_ROOT:~-1!"=="\" set "GAME_ROOT=!GAME_ROOT:~0,-1!"

set "EXE=!GAME_ROOT!\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
set "STEAM_PATCH=!GAME_ROOT!\SteamPatch"
if not exist "!STEAM_PATCH!\Update_SLiMECORE_Addon.ps1" (
    if exist "%~dp0SteamPatch\Update_SLiMECORE_Addon.ps1" (
        set "STEAM_PATCH=%~dp0SteamPatch"
    ) else if exist "%~dp0SLiMECORE-Offline-Addon\SteamPatch\Update_SLiMECORE_Addon.ps1" (
        set "STEAM_PATCH=%~dp0SLiMECORE-Offline-Addon\SteamPatch"
    )
)
if "!STEAM_PATCH:~-1!"=="\" set "STEAM_PATCH=!STEAM_PATCH:~0,-1!"

:: 2. First-time Steam offline binary patch check (skipped once .orig exists)
if not exist "!EXE!.orig" (
    if exist "!STEAM_PATCH!\Apply_Steam_Addon.ps1" (
        echo [First-Time Setup] Applying SLiMECORE Offline Binary Patch...
        powershell.exe -ExecutionPolicy Bypass -NoProfile -File "!STEAM_PATCH!\Apply_Steam_Addon.ps1" -TargetDir "!GAME_ROOT!" -PatchOnly -NoPrompt
    )
)

:: 3. Smart Skip-If-Current Update Check:
::    If local version + verified SHA-256 manifest already exist, skip startup update checks completely
::    and go straight into the launcher (use the in-app CHECK UPDATE button or --check-update anytime).
set "SKIP_AUTO=0"
set "FORCE_CHECK=0"
set "FG_MODE=0"
for %%A in (%*) do (
    if /i "%%~A"=="--skip-autoupdate" set "SKIP_AUTO=1"
    if /i "%%~A"=="--check-update" set "FORCE_CHECK=1"
    if /i "%%~A"=="--dry-run" set "FG_MODE=1"
    if /i "%%~A"=="--cli" set "FG_MODE=1"
)

if "!FORCE_CHECK!"=="0" (
    if exist "!GAME_ROOT!\GASShooter\Saved\SaveGames\addon_version.txt" (
        if exist "!STEAM_PATCH!\addon_manifest.json" (
            set "SKIP_AUTO=1"
        )
    )
)

if "!SKIP_AUTO!"=="0" if "!FG_MODE!"=="0" (
    if exist "!STEAM_PATCH!\Update_SLiMECORE_Addon.ps1" (
        powershell.exe -ExecutionPolicy Bypass -NoProfile -File "!STEAM_PATCH!\Update_SLiMECORE_Addon.ps1" -TargetDir "!GAME_ROOT!" -AutoStartup
        if !ERRORLEVEL! EQU 10 (
            echo [Smart-Updater] Restarting SLiMECORE P2P Launcher with updated files...
            start "" "%~f0" --skip-autoupdate
            exit /b 0
        )
    )
)

:: 4. Resolve Branded P2P Launcher script (Python 3 + Tkinter preferred; zero-Python WinForms fallback)
set "LAUNCHER_PY=!GAME_ROOT!\SLIMECORE_P2P_Launcher.py"
if not exist "!LAUNCHER_PY!" (
    if exist "%~dp0SLIMECORE_P2P_Launcher.py" (
        set "LAUNCHER_PY=%~dp0SLIMECORE_P2P_Launcher.py"
    ) else if exist "%~dp0SLiMECORE-Offline-Addon\SLIMECORE_P2P_Launcher.py" (
        set "LAUNCHER_PY=%~dp0SLiMECORE-Offline-Addon\SLIMECORE_P2P_Launcher.py"
    )
)

if "!FG_MODE!"=="1" (
    python.exe -c "import sys" >nul 2>&1
    if !ERRORLEVEL! EQU 0 if exist "!LAUNCHER_PY!" (
        python.exe "!LAUNCHER_PY!" %*
        exit /b !ERRORLEVEL!
    )
    py.exe -3 -c "import sys" >nul 2>&1
    if !ERRORLEVEL! EQU 0 if exist "!LAUNCHER_PY!" (
        py.exe -3 "!LAUNCHER_PY!" %*
        exit /b !ERRORLEVEL!
    )
)

python.exe -c "import sys, tkinter" >nul 2>&1
if !ERRORLEVEL! EQU 0 (
    if exist "!LAUNCHER_PY!" (
        where pythonw.exe >nul 2>&1
        if !ERRORLEVEL! EQU 0 (
            start "" pythonw.exe "!LAUNCHER_PY!" %*
        ) else (
            start "" python.exe "!LAUNCHER_PY!" %*
        )
        exit /b 0
    )
)

py.exe -3 -c "import sys, tkinter" >nul 2>&1
if !ERRORLEVEL! EQU 0 (
    if exist "!LAUNCHER_PY!" (
        start "" pyw.exe -3 "!LAUNCHER_PY!" %* 2>nul || start "" py.exe -3 "!LAUNCHER_PY!" %*
        exit /b 0
    )
)

:: 5. Zero-Dependency Windows PowerShell Forms Fallback (for 2nd PCs without Python installed)
if exist "!STEAM_PATCH!\SLiMECORE_P2P_Native.ps1" (
    if "!FG_MODE!"=="1" (
        powershell.exe -ExecutionPolicy Bypass -NoProfile -File "!STEAM_PATCH!\SLiMECORE_P2P_Native.ps1" -GameRoot "!GAME_ROOT!" %*
        exit /b !ERRORLEVEL!
    )
    start "" powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -NoProfile -File "!STEAM_PATCH!\SLiMECORE_P2P_Native.ps1" -GameRoot "!GAME_ROOT!"
    exit /b 0
)

color 0C
echo [ERROR] Could not launch SLiMECORE P2P Launcher (missing both Python 3 and SteamPatch\SLiMECORE_P2P_Native.ps1).
pause
exit /b 1
