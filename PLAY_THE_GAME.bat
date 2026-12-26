@echo off
setlocal enabledelayedexpansion
title SLiMECORE - Play The Game
color 0A
cd /d "%~dp0"

if exist "%~dp0SLiMECORE_P2P.bat" (
    call "%~dp0SLiMECORE_P2P.bat" %*
    exit /b !ERRORLEVEL!
)
if exist "%~dp0SLIMECORE Playtest\SLiMECORE_P2P.bat" (
    call "%~dp0SLIMECORE Playtest\SLiMECORE_P2P.bat" %*
    exit /b !ERRORLEVEL!
)
if exist "%~dp0Launch_SLiMECORE_P2P.bat" (
    call "%~dp0Launch_SLiMECORE_P2P.bat" %*
    exit /b !ERRORLEVEL!
)

color 0C
echo [ERROR] SLiMECORE_P2P.bat not found! Please run Setup_SLiMECORE_Node.bat first.
pause
exit /b 1
