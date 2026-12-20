<#
.SYNOPSIS
    SLiMECORE - 24/7 Endless 3v3 AI Match Director & Stream Manager (PowerShell Edition)
.DESCRIPTION
    Zero-dependency native Windows PowerShell implementation of the 24/7 Match Director:
    * Strict 3v3 Mode: Metropolitan Assault (Meta_Assault_AI)
    * Randomizes hero picks for Blue & Red teams every match (BP_GameMode_Siege.uexp)
    * Background Win32 Message Dispatch (PostMessageW):
      - All keystrokes (X, F2, WASD, Abilities) are sent DIRECTLY to the game's HWND.
      - NEVER touches global keyboard focus or types into your other open applications!
    * Automated Ready-Up: Detects Locker Room and skips warmup countdown instantly.
    * Autonomous Combat Bot: Drives the local character to move, slide, jump, and
      fire abilities in the combat arena in the background.
    * Built-in crash/freeze watchdog and memory cleanup for 24/7 live streaming.
    * Generates current_match.json and stream_match_title.txt for OBS Studio.
#>

param(
    [string]$Res = "1920x1080",
    [int]$Timeout = 600,
    [ValidateSet("spectate", "fighter")][string]$Cam = "spectate",
    [switch]$ManualCam,
    [switch]$Once
)

$Host.UI.RawUI.WindowTitle = "SLiMECORE - 24/7 Endless 3v3 AI Stream Director (PowerShell)"

# Determine Game Root
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (Test-Path "$ScriptDir\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe") {
    $GameRoot = $ScriptDir
} elseif (Test-Path "$ScriptDir\SLIMECORE Playtest\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe") {
    $GameRoot = "$ScriptDir\SLIMECORE Playtest"
} else {
    $GameRoot = $ScriptDir
}

$ExePath = "$GameRoot\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
$BackendExe = "$GameRoot\SLiMECORE_Backend.exe"
$LogPath = "$GameRoot\GASShooter\Saved\Logs\GASShooter.log"
$SiegeUexp = "$GameRoot\GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\BP_GameMode_Siege.uexp"
$SiegeBak = "$GameRoot\GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\BP_GameMode_Siege.uexp.bak"
$AddAIUexp = "$GameRoot\GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\BP_ModeComponent_AddAI.uexp"
$AddAIBak = "$AddAIUexp.bak"
$SiegeCfgUexp = "$GameRoot\GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\DA_SiegeConfig.uexp"
$SiegeCfgBak = "$SiegeCfgUexp.bak"
$AssetsDir = "$GameRoot\CorehunterStudio_Assets"
$JsonPath = "$AssetsDir\current_match.json"
$RootJsonPath = "$GameRoot\current_match.json"

# Hero byte definitions
$HeroDefs = @{
    "anise"   = @{ Name = "Anise"; Title = "Speedster / Flanker"; Role = "Scout"; Icon = "Anise.png"; Color = "#00E5FF"; Bytes = [byte[]](0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x2c,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00) }
    "basil"   = @{ Name = "Basil"; Title = "Heavy Support / Tank"; Role = "Tank / Support"; Icon = "Basil.png"; Color = "#10B981"; Bytes = [byte[]](0x01,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x2d,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00) }
    "calico"  = @{ Name = "Calico"; Title = "Stealth Assassin"; Role = "Assassin"; Icon = "Calico.png"; Color = "#EC4899"; Bytes = [byte[]](0x02,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x2e,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00) }
    "knight"  = @{ Name = "Claypool (Knight)"; Title = "Melee Defender"; Role = "Defender"; Icon = "Knight.png"; Color = "#F59E0B"; Bytes = [byte[]](0x03,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x2f,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00) }
    "scanner" = @{ Name = "Scanner"; Title = "Sniper / Tech Recon"; Role = "Sniper"; Icon = "Scanner.png"; Color = "#6366F1"; Bytes = [byte[]](0x04,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x30,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00) }
    "nova"    = @{ Name = "Nova (Hatch)"; Title = "Energy Mage / CC"; Role = "Mage / CC"; Icon = "Nova.png"; Color = "#A855F7"; Bytes = [byte[]](0x05,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x31,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00) }
}

$MapSection3v3 = @{
    Name = "Metropolitan Assault"
    Subtitle = "3v3 Competitive Scrimmage"
    Path = "/Game/Maps/Assault/Meta_Assault_AI"
    Altars = @("Ocean Altar", "Electric Altar", "Fire Altar", "Ocean Altar", "Electric Altar")
}

# Win32 API Definitions for Background Message Dispatch
Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;

public class WinInput {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc enumProc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
    [DllImport("user32.dll")] public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll")] public static extern uint MapVirtualKeyA(uint uCode, uint uMapType);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
}
"@ -ErrorAction SilentlyContinue

function Find-GameHwnd([int]$targetPid) {
    $script:exactHwnd = [IntPtr]::Zero
    $script:fallbackHwnd = [IntPtr]::Zero
    $callback = [WinInput+EnumWindowsProc]{
        param([IntPtr]$hwnd, [IntPtr]$lparam)
        if (-not [WinInput]::IsWindowVisible($hwnd)) { return $true }

        $clsSb = New-Object System.Text.StringBuilder 256
        [WinInput]::GetClassName($hwnd, $clsSb, 256) | Out-Null
        $cname = $clsSb.ToString()

        $sb = New-Object System.Text.StringBuilder 512
        [WinInput]::GetWindowText($hwnd, $sb, 512) | Out-Null
        $title = $sb.ToString()

        if (-not ($cname.Contains("UnrealWindow") -or $title.Contains("Slimecore"))) {
            return $true
        }

        [uint32]$pid = 0
        [WinInput]::GetWindowThreadProcessId($hwnd, [ref]$pid) | Out-Null
        if ($targetPid -gt 0) {
            if ($pid -eq $targetPid) {
                $script:exactHwnd = $hwnd
                return $false
            }
            if ($cname.Contains("UnrealWindow") -and $title.Contains("Slimecore") -and $script:fallbackHwnd -eq [IntPtr]::Zero) {
                $script:fallbackHwnd = $hwnd
            }
        } else {
            $script:exactHwnd = $hwnd
            return $false
        }
        return $true
    }
    [WinInput]::EnumWindows($callback, [IntPtr]::Zero) | Out-Null
    if ($script:exactHwnd -ne [IntPtr]::Zero) { return $script:exactHwnd }
    return $script:fallbackHwnd
}

function Ensure-UnrealActive([IntPtr]$hwnd) {
    if ($hwnd -eq [IntPtr]::Zero) { return }
    try {
        [WinInput]::PostMessage($hwnd, 0x001C, [IntPtr]1, [IntPtr]::Zero) | Out-Null # WM_ACTIVATEAPP
        [WinInput]::PostMessage($hwnd, 0x0006, [IntPtr]1, [IntPtr]::Zero) | Out-Null # WM_ACTIVATE (WA_ACTIVE)
        [WinInput]::PostMessage($hwnd, 0x0007, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null # WM_SETFOCUS
    } catch {}
}

function Post-KeyDown([IntPtr]$hwnd, [byte]$vk) {
    if ($hwnd -eq [IntPtr]::Zero) { return }
    try {
        Ensure-UnrealActive $hwnd
        $scan = [WinInput]::MapVirtualKeyA($vk, 0)
        $lparam = [IntPtr](1 -bor ($scan -shl 16))
        [WinInput]::PostMessage($hwnd, 0x0100, [IntPtr]$vk, $lparam) | Out-Null
    } catch {}
}

function Post-KeyUp([IntPtr]$hwnd, [byte]$vk) {
    if ($hwnd -eq [IntPtr]::Zero) { return }
    try {
        $scan = [WinInput]::MapVirtualKeyA($vk, 0)
        $lparam = [IntPtr](1 -bor ($scan -shl 16) -bor (1 -shl 30) -bor (1 -shl 31))
        [WinInput]::PostMessage($hwnd, 0x0101, [IntPtr]$vk, $lparam) | Out-Null
    } catch {}
}

function Post-TapKey([IntPtr]$hwnd, [byte]$vk, [int]$durationMs = 80) {
    if ($hwnd -eq [IntPtr]::Zero) { return }
    Ensure-UnrealActive $hwnd
    Post-KeyDown $hwnd $vk
    Start-Sleep -Milliseconds $durationMs
    Post-KeyUp $hwnd $vk
}

function Post-MouseFire([IntPtr]$hwnd, [int]$durationMs = 250) {
    if ($hwnd -eq [IntPtr]::Zero) { return }
    try {
        Ensure-UnrealActive $hwnd
        [WinInput]::PostMessage($hwnd, 0x0201, [IntPtr]0x0001, [IntPtr]::Zero) | Out-Null
        Post-KeyDown $hwnd 0xDB
        Start-Sleep -Milliseconds $durationMs
        Post-KeyUp $hwnd 0xDB
        [WinInput]::PostMessage($hwnd, 0x0202, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
    } catch {}
}

function Release-AllKeys([IntPtr]$hwnd) {
    if ($hwnd -eq [IntPtr]::Zero) { return }
    # W=0x57, A=0x41, S=0x53, D=0x44, Space=0x20, LShift=0xA0, Left=0x25, Right=0x27, [=0xDB
    @(0x57, 0x41, 0x53, 0x44, 0x20, 0xA0, 0x25, 0x27, 0xDB) | ForEach-Object { Post-KeyUp $hwnd $_ }
    try {
        [WinInput]::PostMessage($hwnd, 0x0202, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
        [WinInput]::PostMessage($hwnd, 0x0205, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
    } catch {}
}

function Ensure-BackendRunning() {
    $proc = Get-Process -Name "SLiMECORE_Backend" -ErrorAction SilentlyContinue
    if (-not $proc) {
        if (Test-Path $BackendExe) {
            Write-Host "[Director] Launching SLiMECORE Offline Backend..." -ForegroundColor Cyan
            Start-Process -FilePath $BackendExe -WindowStyle Hidden
            Start-Sleep -Seconds 2
        }
    }
}

function Randomize-HeroPicks() {
    if (-not (Test-Path $SiegeUexp)) { return $null, $null }

    if (-not (Test-Path $SiegeBak)) {
        Copy-Item $SiegeUexp $SiegeBak -Force
    }

    $keys = @("anise", "basil", "calico", "knight", "scanner", "nova") | Sort-Object { Get-Random }
    $t1Keys = $keys[0..2]
    $t2Keys = $keys[3..5]

    $t1Heroes = $t1Keys | ForEach-Object { $HeroDefs[$_] }
    $t2Heroes = $t2Keys | ForEach-Object { $HeroDefs[$_] }
    $allHeroes = $t1Heroes + $t2Heroes

    try {
        $fs = [System.IO.File]::Open($SiegeUexp, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
        $fs.Seek(0x182, [System.IO.SeekOrigin]::Begin) | Out-Null
        foreach ($h in $allHeroes) {
            $fs.Write($h.Bytes, 0, 20)
        }
        $fs.Close()
    } catch {
        Write-Warning "[Randomizer] Failed to patch heroes: $_"
    }

    return $t1Heroes, $t2Heroes
}

function Configure-SpectatorAIMode([float]$lobbySeconds = 8.0, [float]$startingSeconds = 4.0) {
    if (Test-Path $AddAIUexp) {
        try {
            if (-not (Test-Path $AddAIBak)) { Copy-Item $AddAIUexp $AddAIBak -Force }
            $addaiBytes = [System.IO.File]::ReadAllBytes($AddAIUexp)
            if ($addaiBytes.Length -ge 0xD3A -and $addaiBytes[0xD35] -eq 0x1D -and ($addaiBytes[0xD36] -eq 0x00 -or $addaiBytes[0xD36] -eq 0x01) -and $addaiBytes[0xD37] -eq 0x00 -and $addaiBytes[0xD38] -eq 0x00 -and $addaiBytes[0xD39] -eq 0x00) {
                $addaiBytes[0xD36] = 0x00
                [System.IO.File]::WriteAllBytes($AddAIUexp, $addaiBytes)
            }
        } catch {
            Write-Warning "[SpectatorConfig] Failed updating BP_ModeComponent_AddAI.uexp: $_"
        }
    }

    if (Test-Path $SiegeCfgUexp) {
        try {
            if (-not (Test-Path $SiegeCfgBak)) { Copy-Item $SiegeCfgUexp $SiegeCfgBak -Force }
            $cfgBytes = [System.IO.File]::ReadAllBytes($SiegeCfgUexp)
            if ($cfgBytes.Length -ge 0x90) {
                $lobbyBytes = [BitConverter]::GetBytes([float]$lobbySeconds)
                $startBytes = [BitConverter]::GetBytes([float]$startingSeconds)
                [System.Array]::Copy($lobbyBytes, 0, $cfgBytes, 0x72, 4)
                [System.Array]::Copy($startBytes, 0, $cfgBytes, 0x8C, 4)
                [System.IO.File]::WriteAllBytes($SiegeCfgUexp, $cfgBytes)
            }
        } catch {
            Write-Warning "[SpectatorConfig] Failed updating DA_SiegeConfig.uexp: $_"
        }
    }
}

function Restore-NormalAIMode() {
    if (Test-Path $AddAIBak) {
        try { Copy-Item $AddAIBak $AddAIUexp -Force } catch {}
    } elseif (Test-Path $AddAIUexp) {
        try {
            $addaiBytes = [System.IO.File]::ReadAllBytes($AddAIUexp)
            if ($addaiBytes.Length -ge 0xD3A -and $addaiBytes[0xD35] -eq 0x1D -and ($addaiBytes[0xD36] -eq 0x00 -or $addaiBytes[0xD36] -eq 0x01) -and $addaiBytes[0xD37] -eq 0x00 -and $addaiBytes[0xD38] -eq 0x00 -and $addaiBytes[0xD39] -eq 0x00) {
                $addaiBytes[0xD36] = 0x01
                [System.IO.File]::WriteAllBytes($AddAIUexp, $addaiBytes)
            }
        } catch {}
    }

    if (Test-Path $SiegeCfgBak) {
        try { Copy-Item $SiegeCfgBak $SiegeCfgUexp -Force } catch {}
    } elseif (Test-Path $SiegeCfgUexp) {
        try {
            $cfgBytes = [System.IO.File]::ReadAllBytes($SiegeCfgUexp)
            if ($cfgBytes.Length -ge 0x90) {
                [System.Array]::Copy([BitConverter]::GetBytes([float]50.0), 0, $cfgBytes, 0x72, 4)
                [System.Array]::Copy([BitConverter]::GetBytes([float]10.0), 0, $cfgBytes, 0x8C, 4)
                [System.IO.File]::WriteAllBytes($SiegeCfgUexp, $cfgBytes)
            }
        } catch {}
    }
}

function Parse-HeroKill([string]$line) {
    if (-not $line.Contains("HandleDeathEvents() : Kill:") -or -not $line.Contains("AI.")) { return $null }
    try {
        $idx = $line.IndexOf("HandleDeathEvents() : Kill:") + "HandleDeathEvents() : Kill:".Length
        $tail = $line.Substring($idx).Trim()
        if ($tail.Contains("BP_Minion_") -or $tail.Contains("BP_LDGCB_DebrisSpawn")) { return $null }
        $parts = $tail -split " killed "
        if ($parts.Count -ne 2) { return $null }
        $killer = if ($parts[0].Trim()) { $parts[0].Trim() } else { "Arena Hazard" }
        $rest = $parts[1] -split " via "
        $victim = $rest[0].Trim()
        $weapon = if ($rest.Count -gt 1) { $rest[1].Trim() } else { "" }
        if ($weapon) { return "$killer eliminated $victim ($weapon)" }
        return "$killer eliminated $victim"
    } catch { return $null }
}

function Update-StreamData($matchNum, $status, $roundNum, $altar, $t1, $t2, $elapsed, $lastKill = "") {
    $data = @{
        match_number = $matchNum
        mode = "3v3 Competitive Scrimmage"
        status = $status
        map_name = $MapSection3v3.Name
        map_subtitle = $MapSection3v3.Subtitle
        map_path = $MapSection3v3.Path
        current_round = $roundNum
        max_rounds = 5
        altar = $altar
        elapsed_seconds = [int]$elapsed
        last_kill = $lastKill
        updated_at = (Get-Date -Format "HH:mm:ss")
        team1 = @{
            name = "BLUE TEAM"
            score = 0
            heroes = @($t1 | ForEach-Object { @{ name = $_.Name; title = $_.Title; role = $_.Role; icon = $_.Icon; color = $_.Color } })
        }
        team2 = @{
            name = "RED TEAM"
            score = 0
            heroes = @($t2 | ForEach-Object { @{ name = $_.Name; title = $_.Title; role = $_.Role; icon = $_.Icon; color = $_.Color } })
        }
    }

    $jsonStr = $data | ConvertTo-Json -Depth 5
    foreach ($p in @($JsonPath, $RootJsonPath)) {
        try {
            $parent = Split-Path -Parent $p
            if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            [System.IO.File]::WriteAllText($p, $jsonStr)
        } catch {}
    }

    try {
        $t1Names = ($t1 | ForEach-Object { $_.Name }) -join ", "
        $t2Names = ($t2 | ForEach-Object { $_.Name }) -join ", "
        $title = "MATCH #$($matchNum): [BLUE] $t1Names  VS  [RED] $t2Names"
        [System.IO.File]::WriteAllText("$GameRoot\stream_match_title.txt", $title)
        [System.IO.File]::WriteAllText("$GameRoot\stream_status.txt", "$status | $($MapSection3v3.Name) | $altar")
    } catch {}
}

# --- Main 24/7 Match Loop ---
Write-Host "===============================================================================" -ForegroundColor Green
Write-Host "      SLiMECORE 24/7 ENDLESS 3v3 AI MATCH DIRECTOR & STREAM MANAGER           " -ForegroundColor Green
Write-Host "===============================================================================" -ForegroundColor Green
Write-Host " Game Root      : $GameRoot"
$camDesc = if ($Cam -eq "spectate") {
    if ($ManualCam) { "Pure AI vs AI Manual Spectator (6 AI Bots 3v3 | LMB/N/P/1-6/RMB/WASD)" }
    else { "Pure AI vs AI Broadcast Spectator (6 AI Bots 3v3 | Auto-Camera)" }
} else {
    "Autonomous Bot Fighter + Auto-Spectate"
}
Write-Host " Mode           : 3v3 AI vs AI (Metropolitan Assault)"
Write-Host " Camera Mode    : $camDesc"
Write-Host " Resolution     : $Res"
Write-Host " Match Timeout  : ${Timeout}s"
Write-Host " Spectator URL  : $(if ($Cam -eq 'spectate') { '?SpectatorOnly=1 (Pure ASWSpectator)' } else { 'Player Pawn' })"
Write-Host " Stream Overlay : http://127.0.0.1:8080/stream_overlay.html"
Write-Host " Local Overlay  : file:///$($AssetsDir.Replace('\', '/'))/stream_overlay.html"
Write-Host "===============================================================================" -ForegroundColor Green
Write-Host "`n[Director] Initializing 24/7 Match Loop... Press Ctrl+C anytime to stop.`n" -ForegroundColor Yellow

Ensure-BackendRunning
$matchNum = 1

try {
while ($true) {
    # 1. Configure Spectator AI mode (6 bots, 8s/4s timers) or restore normal mode, and randomize picks
    if ($Cam -eq "spectate") {
        Configure-SpectatorAIMode 8.0 4.0
    } else {
        Restore-NormalAIMode
    }

    $picks = Randomize-HeroPicks
    $t1 = $picks[0]
    $t2 = $picks[1]

    $t1Str = ($t1 | ForEach-Object { $_.Name }) -join " + "
    $t2Str = ($t2 | ForEach-Object { $_.Name }) -join " + "

    Write-Host "-------------------------------------------------------------------------------" -ForegroundColor Cyan
    Write-Host " >>> STARTING 3v3 MATCH #$($matchNum)" -ForegroundColor Cyan
    Write-Host " Arena Map : $($MapSection3v3.Name) ($($MapSection3v3.Subtitle))" -ForegroundColor Cyan
    Write-Host " BLUE TEAM : $t1Str" -ForegroundColor Cyan
    Write-Host " RED TEAM  : $t2Str" -ForegroundColor Cyan
    Write-Host "-------------------------------------------------------------------------------" -ForegroundColor Cyan

    $currentRound = 1
    $currentAltar = $MapSection3v3.Altars[0]
    $lastKill = ""
    Update-StreamData $matchNum "MATCH INTRO / WARMUP" $currentRound $currentAltar $t1 $t2 0 $lastKill

    $resParts = $Res.ToLower().Split("x")
    $resX = $resParts[0]
    $resY = $resParts[1]

    if ($Cam -eq "spectate") {
        $mapUrl = "$($MapSection3v3.Path)?SpectatorOnly=1"
        $launchArgs = "$mapUrl -game -windowed -ResX=$resX -ResY=$resY -nosteam -ExecCmds=`"CHEAT_SetInputModeGameOnly; ResetIgnoreMoveInput; ResetIgnoreLookInput`""
    } else {
        $mapUrl = $MapSection3v3.Path
        $launchArgs = "$mapUrl -game -windowed -ResX=$resX -ResY=$resY -nosteam -ExecCmds=`"CHEAT_SetInputModeGameOnly; CHEAT_SetTeam 0; ResetIgnoreMoveInput; ResetIgnoreLookInput`""
    }

    # Reset stale log before launching so we always read new session from byte 0
    if (Test-Path $LogPath) {
        try { Remove-Item $LogPath -Force -ErrorAction SilentlyContinue } catch {}
    }
    $logOffset = 0

    Ensure-BackendRunning
    $gameProc = Start-Process -FilePath $ExePath -ArgumentList $launchArgs -PassThru
    $gameHwnd = [IntPtr]::Zero
    $startTime = Get-Date
    
    # State flags
    $inLobby = $false
    $lobbyEnterTime = 0.0
    $roundStarting = $false
    $roundCombatActive = $false
    $roundBegunTime = 0.0
    $spectateLocked = $false
    $localPawnDead = $false
    $matchFinished = $false
    $pendingKillCamAt = 0.0
    $wHeld = $false

    # Timers
    $lastReadyCheck = 0.0
    $lastSpectateCycle = 0.0
    $lastUnstick = 0.0
    $lastSlide = 0.0
    $lastJump = 0.0
    $lastStrafe = 0.0
    $lastAbility1 = 0.0
    $lastAbility2 = 0.0
    $lastUltimate = 0.0
    $lastReload = 0.0
    $lastFire = 0.0
    $lastTurn = 0.0

    $waitTarget = if ($Cam -eq "spectate") { "spectator" } else { "locker room" }
    Write-Host "[Director] Game launched (PID $($gameProc.Id)). Waiting for level load and $waitTarget..." -ForegroundColor Gray

    while (-not $gameProc.HasExited) {
        $now = Get-Date
        $elapsed = ($now - $startTime).TotalSeconds

        if ($gameHwnd -eq [IntPtr]::Zero) {
            $gameHwnd = Find-GameHwnd $gameProc.Id
        }

        if ($elapsed -gt $Timeout) {
            Write-Host "[Director] Match #$($matchNum) reached safety timeout (${Timeout}s). Advancing." -ForegroundColor Yellow
            $matchFinished = $true
            break
        }

        if (Test-Path $LogPath) {
            try {
                $currLen = (Get-Item $LogPath).Length
                if ($currLen -lt $logOffset) {
                    $logOffset = 0
                }
                if ($currLen -gt $logOffset) {
                    $fs = [System.IO.File]::Open($LogPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                    $fs.Seek($logOffset, [System.IO.SeekOrigin]::Begin) | Out-Null
                    $reader = New-Object System.IO.StreamReader($fs)
                    $newContent = $reader.ReadToEnd()
                    $logOffset = $fs.Position
                    $reader.Close()
                    $fs.Close()

                    foreach ($line in $newContent.Split("`n")) {
                        $line = $line.Trim()
                        # 1. Locker room reached
                        if ($line.Contains("State.MTRB.RoundLobby")) {
                            $inLobby = $true
                            $lobbyEnterTime = $elapsed
                            $roundStarting = $false
                            $roundCombatActive = $false
                            $spectateLocked = $false
                            $localPawnDead = $false
                            if ($Cam -eq "fighter") {
                                Release-AllKeys $gameHwnd
                                $wHeld = $false
                            }
                            Update-StreamData $matchNum "ROUND $currentRound WARMUP" $currentRound $currentAltar $t1 $t2 $elapsed $lastKill
                        }

                        # 2. Round active
                        if ($line.Contains("Round ") -and $line.Contains(" activated with arena")) {
                            try {
                                $rNum = [int]($line.Split("Round ")[1].Split(" ")[0])
                                $currentRound = $rNum
                                if ($currentRound - 1 -lt $MapSection3v3.Altars.Count) {
                                    $currentAltar = $MapSection3v3.Altars[$currentRound - 1]
                                }
                                Write-Host "[Match #$($matchNum)] Round $currentRound active at $currentAltar" -ForegroundColor Cyan
                                Update-StreamData $matchNum "ROUND $currentRound READY" $currentRound $currentAltar $t1 $t2 $elapsed $lastKill
                            } catch {}
                        }

                        # 3. Altar tag
                        if ($line.Contains("DetermineSiegeAltars") -and $line.Contains("Round")) {
                            try {
                                $parts = $line.Split("Round ")
                                if ($parts.Length -gt 1) {
                                    $clean = $parts[1].Split(".")[-1].Replace("Altar", " Altar").Trim()
                                    $currentAltar = $clean
                                }
                            } catch {}
                        }

                        # 4. Arena sublevel loading (TEST)
                        if ($line.Contains('Changing sublevel to "TEST"') -or $line.Contains("State.MTRB.RoundStarting")) {
                            $inLobby = $false
                            $roundStarting = $true
                            Write-Host "[Match #$($matchNum)] Entering Combat Arena ($currentAltar)..." -ForegroundColor Yellow
                        }

                        # 5. Doors open & combat begins
                        if ($line.Contains("State.MTRB.RoundBegun") -or $line.Contains("State.MTRB.RoundActive")) {
                            $inLobby = $false
                            $roundStarting = $false
                            $roundCombatActive = $true
                            $roundBegunTime = $elapsed
                            $spectateLocked = $false
                            $localPawnDead = $false
                            if ($Cam -eq "fighter" -and $gameHwnd -ne [IntPtr]::Zero) {
                                Post-TapKey $gameHwnd 0x70 50
                                Post-TapKey $gameHwnd 0x72 50
                            }
                            Write-Host "[Match #$($matchNum)] Round $currentRound doors opened! Combat engaged at $currentAltar" -ForegroundColor Magenta
                            Update-StreamData $matchNum "LIVE COMBAT (Round $currentRound)" $currentRound $currentAltar $t1 $t2 $elapsed $lastKill
                        }

                        # 6. Spectator transition tracking
                        if ($line.Contains("PawnPendingDestroy") -or $line.Contains("StartSpectating")) {
                            $localPawnDead = $true
                            if ($Cam -eq "fighter") {
                                Release-AllKeys $gameHwnd
                                $wHeld = $false
                            }
                            if (-not $spectateLocked -and $gameHwnd -ne [IntPtr]::Zero) {
                                $spectateLocked = $true
                                $lastSpectateCycle = $elapsed
                            }
                        }

                        # 7. Parse AI hero kills
                        $killStr = Parse-HeroKill $line
                        if ($killStr) {
                            $lastKill = $killStr
                            $pendingKillCamAt = $elapsed + 1.5
                            Write-Host "[Match #$($matchNum)] $killStr" -ForegroundColor Yellow
                            Update-StreamData $matchNum "LIVE COMBAT (Round $currentRound)" $currentRound $currentAltar $t1 $t2 $elapsed $lastKill
                        }

                        # 8. Round complete
                        if ($line.Contains("State.MTRB.RoundComplete")) {
                            $roundCombatActive = $false
                            $inLobby = $false
                            $roundStarting = $false
                            $spectateLocked = $false
                            if ($Cam -eq "fighter") {
                                Release-AllKeys $gameHwnd
                                $wHeld = $false
                            }
                            Write-Host "[Match #$($matchNum)] Round $currentRound complete! Returning to Locker Room..." -ForegroundColor Yellow
                            Update-StreamData $matchNum "ROUND $currentRound FINISHED" $currentRound $currentAltar $t1 $t2 $elapsed $lastKill
                        }

                        # 9. Match victory
                        if ($line.Contains("WaitingPostMatch") -or $line.Contains("ArenaCompleted") -or $line.Contains("HandleGameEnd")) {
                            Write-Host "[Match #$($matchNum)] Match victory condition met!" -ForegroundColor Green
                            $matchFinished = $true
                            break
                        }
                    }
                }
            } catch {}
        }

        if ($matchFinished) { break }

        # Fallback if RoundLobby was missed
        if ($elapsed -gt 28 -and $currentRound -eq 1 -and -not $roundCombatActive -and -not $roundStarting -and -not $inLobby) {
            $inLobby = $true
            $lobbyEnterTime = $elapsed
        }

        # --- AUTOMATED ACTION 1: LOCKER ROOM SKIP VIA BACKGROUND POSTMESSAGE ---
        if ($Cam -eq "fighter") {
            if ($inLobby -and ($elapsed - $lobbyEnterTime -ge 2.5) -and ($elapsed - $lastReadyCheck -ge 3.5)) {
                if ($gameHwnd -ne [IntPtr]::Zero) {
                    Write-Host "[Match #$($matchNum)] Locker room: Sending ready-up & skip (PostMessage)..." -ForegroundColor Green
                    Post-TapKey $gameHwnd 0x70 60 # F1 (GameOnly)
                    Start-Sleep -Milliseconds 60
                    Post-TapKey $gameHwnd 0x58 80 # X (ToggleBuyPhaseReady)
                    Start-Sleep -Milliseconds 80
                    Post-TapKey $gameHwnd 0x71 80 # F2 (CHEAT_SkipRoundState)
                    $lastReadyCheck = $elapsed
                }
            }
        } else {
            # Spectator mode uses DA_SiegeConfig 8s warmup; F2 fallback only if lobby stalls past 14s
            if ($inLobby -and ($elapsed - $lobbyEnterTime -ge 14.0) -and ($elapsed - $lastReadyCheck -ge 5.0)) {
                if ($gameHwnd -ne [IntPtr]::Zero) {
                    Write-Host "[Match #$($matchNum)] Locker room fallback: Skipping stalled lobby (F2)..." -ForegroundColor Yellow
                    Post-TapKey $gameHwnd 0x71 80 # F2
                    $lastReadyCheck = $elapsed
                }
            }
        }

        # --- AUTOMATED ACTION 2: AI VS AI CAMERA / BOT CONTROLLER ---
        if ($roundCombatActive -and $gameHwnd -ne [IntPtr]::Zero) {
            if ($Cam -eq "spectate") {
                if (-not $ManualCam) {
                    if (-not $spectateLocked -and ($elapsed - $roundBegunTime -ge 1.5)) {
                        Write-Host "[Match #$($matchNum)] Attaching Broadcast Spectator camera to live AI bots..." -ForegroundColor Cyan
                        Post-TapKey $gameHwnd 0x70 50 # F1
                        Start-Sleep -Milliseconds 50
                        Post-TapKey $gameHwnd 0x31 80 # 1 (FollowPlayer_One)
                        Start-Sleep -Milliseconds 80
                        Post-TapKey $gameHwnd 0x4E 80 # N (FollowNextPlayer)
                        $spectateLocked = $true
                        $lastSpectateCycle = $elapsed
                    } elseif ($spectateLocked) {
                        if ($pendingKillCamAt -gt 0 -and $elapsed -ge $pendingKillCamAt) {
                            Post-TapKey $gameHwnd 0x4E 80
                            $pendingKillCamAt = 0.0
                            $lastSpectateCycle = $elapsed
                        } elseif ($elapsed - $lastSpectateCycle -ge 10.0) {
                            $camKey = Get-Random -InputObject @(0x4E, 0x4E, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36)
                            Post-TapKey $gameHwnd $camKey 80
                            $lastSpectateCycle = $elapsed
                        }
                    }
                }
            } else {
                if ($localPawnDead) {
                    if ($elapsed - $lastSpectateCycle -ge 8.0) {
                        Post-TapKey $gameHwnd 0x4E 80
                        $lastSpectateCycle = $elapsed
                    }
                } else {
                    if ($elapsed - $lastUnstick -gt 6.0) {
                        Post-TapKey $gameHwnd 0x70 50 # F1
                        $lastUnstick = $elapsed
                    }

                    if (-not $wHeld) {
                        Post-KeyDown $gameHwnd 0x57
                        $wHeld = $true
                    }

                    if ($elapsed - $lastSlide -gt 2.5) {
                        Post-TapKey $gameHwnd 0xA0 120
                        $lastSlide = $elapsed
                    }

                    if ($elapsed - $lastJump -gt 4.0) {
                        Post-TapKey $gameHwnd 0x20 100
                        $lastJump = $elapsed
                    }

                    if ($elapsed - $lastStrafe -gt 4.5) {
                        $strafeKey = Get-Random -InputObject @(0x41, 0x44)
                        Post-TapKey $gameHwnd $strafeKey 150
                        $lastStrafe = $elapsed
                    }

                    if ($elapsed - $lastAbility1 -gt 9.0) {
                        Post-TapKey $gameHwnd 0x46 80
                        $lastAbility1 = $elapsed
                    }

                    if ($elapsed - $lastAbility2 -gt 14.0) {
                        Post-TapKey $gameHwnd 0x45 80
                        $lastAbility2 = $elapsed
                    }

                    if ($elapsed - $lastUltimate -gt 30.0) {
                        Post-TapKey $gameHwnd 0x51 80
                        $lastUltimate = $elapsed
                    }

                    if ($elapsed - $lastReload -gt 12.0) {
                        Post-TapKey $gameHwnd 0x52 80
                        $lastReload = $elapsed
                    }

                    if ($elapsed - $lastFire -gt 1.8) {
                        Post-MouseFire $gameHwnd 250
                        $lastFire = $elapsed
                    }

                    if ($elapsed - $lastTurn -gt 2.2) {
                        $turnKey = Get-Random -InputObject @(0x25, 0x27)
                        Post-TapKey $gameHwnd $turnKey 180
                        $lastTurn = $elapsed
                    }
                }
            }
        }

        Start-Sleep -Milliseconds 100
    }

    if ($Cam -eq "fighter") {
        Release-AllKeys $gameHwnd
    }

    # Post-Match Celebration
    $duration = [int]((Get-Date) - $startTime).TotalSeconds
    Write-Host "[Director] Match #$($matchNum) finished! Duration: ${duration}s" -ForegroundColor Green
    Update-StreamData $matchNum "MATCH COMPLETE — VICTORY CELEBRATION" $currentRound $currentAltar $t1 $t2 $duration $lastKill

    if ($matchFinished -or -not $Once) {
        Write-Host "[Director] Displaying post-match celebration & stats (12s)..." -ForegroundColor Yellow
        Start-Sleep -Seconds 12
    }

    try {
        if (-not $gameProc.HasExited) {
            $gameProc.CloseMainWindow() | Out-Null
            Start-Sleep -Seconds 1
            if (-not $gameProc.HasExited) { $gameProc.Kill() }
        }
    } catch {}

    if ($Once) { break }

    Update-StreamData $matchNum "PREPARING NEXT 3v3 MATCH..." $currentRound $currentAltar $t1 $t2 0 ""
    Start-Sleep -Seconds 3
    $matchNum++
}
} finally {
    Restore-NormalAIMode
}
