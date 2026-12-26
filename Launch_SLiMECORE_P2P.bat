@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"

if exist "%~dp0SLiMECORE_P2P.bat" (
    call "%~dp0SLiMECORE_P2P.bat" %*
    exit /b !ERRORLEVEL!
)
if exist "%~dp0SLIMECORE Playtest\SLiMECORE_P2P.bat" (
    call "%~dp0SLIMECORE Playtest\SLiMECORE_P2P.bat" %*
    exit /b !ERRORLEVEL!
)

color 0C
echo [ERROR] SLiMECORE_P2P.bat not found in "%~dp0"!
pause
exit /b 1
