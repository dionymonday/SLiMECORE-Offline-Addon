@echo off
title SLiMECORE — Grab Latest GitHub Update
color 0B
cd /d "%~dp0"

if not exist "%~dp0SteamPatch\Update_SLiMECORE_Addon.ps1" (
    color 0C
    echo [ERROR] SteamPatch\Update_SLiMECORE_Addon.ps1 not found!
    pause
    exit /b 1
)

powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0SteamPatch\Update_SLiMECORE_Addon.ps1"
echo.
pause
