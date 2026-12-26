@echo off
setlocal enabledelayedexpansion
title SLiMECORE — Smart Update Check (Skip-If-Current)
color 0B
cd /d "%~dp0"

set "TARGET_DIR="
set "UPDATER_PS1="

if exist "%~dp0SteamPatch\Update_SLiMECORE_Addon.ps1" (
    set "UPDATER_PS1=%~dp0SteamPatch\Update_SLiMECORE_Addon.ps1"
    if exist "%~dp0GASShooter" set "TARGET_DIR=%~dp0"
) else if exist "%~dp0SLIMECORE Playtest\SteamPatch\Update_SLiMECORE_Addon.ps1" (
    set "UPDATER_PS1=%~dp0SLIMECORE Playtest\SteamPatch\Update_SLiMECORE_Addon.ps1"
    set "TARGET_DIR=%~dp0SLIMECORE Playtest"
) else if exist "%~dp0SLiMECORE-Offline-Addon\SteamPatch\Update_SLiMECORE_Addon.ps1" (
    set "UPDATER_PS1=%~dp0SLiMECORE-Offline-Addon\SteamPatch\Update_SLiMECORE_Addon.ps1"
    if exist "%~dp0SLIMECORE Playtest\GASShooter" set "TARGET_DIR=%~dp0SLIMECORE Playtest"
)

if not defined UPDATER_PS1 (
    color 0C
    echo [ERROR] SteamPatch\Update_SLiMECORE_Addon.ps1 not found!
    pause
    exit /b 1
)

if defined TARGET_DIR (
    powershell.exe -ExecutionPolicy Bypass -NoProfile -File "!UPDATER_PS1!" -TargetDir "!TARGET_DIR!" %*
) else (
    powershell.exe -ExecutionPolicy Bypass -NoProfile -File "!UPDATER_PS1!" %*
)
set "RC=!ERRORLEVEL!"
echo.
if /i not "%~1"=="-AutoStartup" pause
exit /b !RC!
