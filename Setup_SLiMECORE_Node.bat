@echo off
setlocal enabledelayedexpansion
title SLiMECORE - 2nd PC Node Auto-Installer ^& Verifier
color 0B
cd /d "%~dp0"

set "SETUP_PS1="
if exist "%~dp0Setup_SLiMECORE_Node.ps1" (
    set "SETUP_PS1=%~dp0Setup_SLiMECORE_Node.ps1"
) else if exist "%~dp0SLIMECORE Playtest\Setup_SLiMECORE_Node.ps1" (
    set "SETUP_PS1=%~dp0SLIMECORE Playtest\Setup_SLiMECORE_Node.ps1"
) else if exist "%~dp0SLiMECORE-Offline-Addon\Setup_SLiMECORE_Node.ps1" (
    set "SETUP_PS1=%~dp0SLiMECORE-Offline-Addon\Setup_SLiMECORE_Node.ps1"
)

if not defined SETUP_PS1 (
    color 0C
    echo [ERROR] Setup_SLiMECORE_Node.ps1 not found in "%~dp0"!
    pause
    exit /b 1
)

powershell.exe -ExecutionPolicy Bypass -NoProfile -File "!SETUP_PS1!" %*
set "RC=!ERRORLEVEL!"
if !RC! NEQ 0 (
    echo.
    echo [Setup exited with code !RC!. Review the checklist above.]
    pause
)
exit /b !RC!
