@echo off
setlocal enabledelayedexpansion
title SLiMECORE - Online Sync Multiplayer (Prototype)
color 0B

cd /d "%~dp0"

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

set "EXE=!GAME_ROOT!GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
set "RELAY=!GAME_ROOT!SLiMECORE_RelayServer.exe"
set "BRIDGE=!GAME_ROOT!SLiMECORE_SyncBridge.exe"
set "SYNC_DIR=!GAME_ROOT!GASShooter\Saved\OnlineSync"
if not exist "!SYNC_DIR!" mkdir "!SYNC_DIR!"

:MENU
cls
set "LAST_SERVER=127.0.0.1:7777"
if exist "!SYNC_DIR!\last_server.txt" (
    set /p LAST_SERVER=<"!SYNC_DIR!\last_server.txt"
)

echo ===============================================================================
echo              SLiMECORE - ONLINE SYNC MULTIPLAYER (PROTOTYPE)                   
echo ===============================================================================
echo   Experimental UE4SS Position ^& Movement Sync (Up to 6 Players via UDP Relay)
echo   Friends install ZERO extra software — only the Host runs Relay + playit.gg!
echo ===============================================================================
echo.
echo   [1] HOST Dedicated Relay Server (You do NOT need to play — 0%% GPU)
echo   [2] JOIN Online Sync Match (Connect to Host IP / playit.gg address)
echo   [3] Disable Online Sync (Return to normal Offline Solo play)
echo   [0] Exit
echo.
echo ===============================================================================
set "CHOICE="
set /p "CHOICE=Select an option [1-3, 0]: "
if "!CHOICE!"=="1" goto HOST_RELAY
if "!CHOICE!"=="2" goto JOIN_SYNC
if "!CHOICE!"=="3" goto DISABLE_SYNC
if "!CHOICE!"=="0" exit /b
goto MENU

:HOST_RELAY
cls
echo ===============================================================================
echo                 HOST DEDICATED ONLINE SYNC RELAY SERVER                        
echo ===============================================================================
echo.
echo   Starting SLiMECORE_RelayServer.exe on UDP Port 7777...
echo   - You do NOT need to launch the game on this PC.
echo   - For online play without VPNs:
echo       Option A: Run playit.gg UDP tunnel pointing to 127.0.0.1:7777
echo       Option B: Forward UDP Port 7777 on your router
echo   - Share your playit.gg address (or Public IP:7777) with up to 6 players!
echo.
"!RELAY!" --port 7777
pause
goto MENU

:JOIN_SYNC
cls
echo ===============================================================================
echo                      JOIN ONLINE SYNC MATCH (3v3 ARENA)                        
echo ===============================================================================
echo.
set "SERVER_ADDR="
set /p "SERVER_ADDR=Enter Host Address [Enter for !LAST_SERVER!]: "
if not defined SERVER_ADDR set "SERVER_ADDR=!LAST_SERVER!"
echo !SERVER_ADDR!>"!SYNC_DIR!\last_server.txt"

set "ROOM_CODE=AUTO"
set /p "ROOM_IN=Room Code [Enter for AUTO Quick-Match, or type code e.g. SLIME1]: "
if defined ROOM_IN set "ROOM_CODE=!ROOM_IN!"

set "PNAME=%USERNAME%"
set /p "PNAME_IN=Enter Your Player Name [Enter for !PNAME!]: "
if defined PNAME_IN set "PNAME=!PNAME_IN!"

set "TEAM=-1"
set /p "TEAM_IN=Choose Team [Enter for Auto-Balance, 0 = Team 1, 1 = Team 2]: "
if "!TEAM_IN!"=="0" set "TEAM=0"
if "!TEAM_IN!"=="1" set "TEAM=1"

:: Ensure offline mock backend is running on 8080
tasklist /fi "imagename eq SLiMECORE_Backend.exe" 2>nul | findstr /i "SLiMECORE_Backend.exe" >nul
if !ERRORLEVEL! NEQ 0 (
    if exist "!GAME_ROOT!SLiMECORE_Backend.exe" (
        start "" /b "!GAME_ROOT!SLiMECORE_Backend.exe"
        timeout /t 1 /nobreak >nul
    )
)

:: Stop any previous SyncBridge
taskkill /f /im SLiMECORE_SyncBridge.exe >nul 2>&1

echo.
echo Starting UDP Sync Bridge to !SERVER_ADDR! (Room: !ROOM_CODE!)...
start "SLiMECORE Sync Bridge" /min "!BRIDGE!" --server "!SERVER_ADDR!" --room "!ROOM_CODE!" --name "!PNAME!" --team !TEAM! --dir "!SYNC_DIR!"

timeout /t 1 /nobreak >nul

set "GAME_TEAM=0"
if "!TEAM!"=="1" set "GAME_TEAM=1"
echo Launching SLiMECORE Arena (Press F2 in-game to skip warmup, F7 for sync status)...
set "SLIMECORE_SYNC_DIR=!SYNC_DIR!"
start "" "!EXE!" /Game/Maps/Assault/Meta_Assault_AI -game -windowed -ResX=1280 -ResY=720 -nosteam -ExecCmds="CHEAT_SetTeam !GAME_TEAM!; ResetIgnoreMoveInput; ResetIgnoreLookInput"
exit /b

:DISABLE_SYNC
taskkill /f /im SLiMECORE_SyncBridge.exe >nul 2>&1
echo ENABLED=0>"!SYNC_DIR!\sync_config.txt"
echo.
echo [OK] Online Sync disabled. Normal offline play restored.
pause
goto MENU
