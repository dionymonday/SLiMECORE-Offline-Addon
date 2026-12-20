@echo off
title SLiMECORE — 1-Click Steam Offline & LAN Add-On Setup
color 0B
cd /d "%~dp0"

if not exist "%~dp0SteamPatch\Apply_Steam_Addon.ps1" (
    color 0C
    echo [ERROR] SteamPatch\Apply_Steam_Addon.ps1 not found!
    echo Please make sure you extracted the entire ZIP archive before running setup.
    pause
    exit /b 1
)

powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0SteamPatch\Apply_Steam_Addon.ps1"
if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [Setup encountered an issue. Check the message above.]
    pause
    exit /b %ERRORLEVEL%
)
echo.
pause
