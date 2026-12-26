# SLiMECORE Steam Offline Add-On Installer & Binary Patcher
# Automatically finds Steam's "SLIMECORE Playtest" folder, copies add-on files,
# backs up vanilla GASShooterClient-Win64-Test.exe -> .orig, and applies the offline binary patch.

param (
    [string]$TargetDir = "",
    [switch]$PatchOnly,
    [switch]$NoPrompt
)

$ErrorActionPreference = "Stop"
$ProgressPreference = 'SilentlyContinue'

if (-not [string]::IsNullOrWhiteSpace($TargetDir)) {
    if ($TargetDir -match '(?i)\s+-PatchOnly\b') { $PatchOnly = $true }
    if ($TargetDir -match '(?i)\s+-NoPrompt\b')  { $NoPrompt  = $true }
    $TargetDir = ($TargetDir -replace '\s+-(PatchOnly|NoPrompt)\b.*$', '')
    $TargetDir = $TargetDir.Replace('"', '').Trim().TrimEnd('\', '/')
}

$PatchDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AddonRoot = Split-Path -Parent $PatchDir
$PatchJsonPath = Join-Path $PatchDir "exe_patch.json"

function HexToBytes([string]$hex) {
    $bytes = New-Object byte[] ($hex.Length / 2)
    for ($i = 0; $i -lt $hex.Length; $i += 2) {
        $bytes[$i / 2] = [Convert]::ToByte($hex.Substring($i, 2), 16)
    }
    return $bytes
}

function Test-SlimecoreRoot([string]$dir) {
    if ([string]::IsNullOrWhiteSpace($dir)) { return $false }
    $exe = Join-Path $dir "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
    return (Test-Path -LiteralPath $exe)
}

function Find-SteamSlimecoreDir {
    # 1. Check if extracted directly inside SLIMECORE Playtest
    if (Test-SlimecoreRoot $AddonRoot) {
        return $AddonRoot
    }

    # 2. Check Steam Registry & libraryfolders.vdf across all drives
    $steamPaths = New-Object System.Collections.Generic.List[string]
    foreach ($reg in @("HKCU:\Software\Valve\Steam", "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam", "HKLM:\SOFTWARE\Valve\Steam")) {
        try {
            if (Test-Path $reg) {
                $sp = (Get-ItemProperty -Path $reg -ErrorAction SilentlyContinue).SteamPath
                if ($sp) { $steamPaths.Add(($sp -replace '/','\')) }
                $ip = (Get-ItemProperty -Path $reg -ErrorAction SilentlyContinue).InstallPath
                if ($ip) { $steamPaths.Add(($ip -replace '/','\')) }
            }
        } catch {}
    }

    foreach ($defaultPath in @(
        "C:\Program Files (x86)\Steam",
        "C:\Program Files\Steam",
        "D:\SteamLibrary",
        "D:\Steam",
        "E:\SteamLibrary",
        "F:\SteamLibrary"
    )) {
        $steamPaths.Add($defaultPath)
    }

    $checked = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
    $libFolders = New-Object System.Collections.Generic.List[string]

    foreach ($sp in $steamPaths) {
        if ([string]::IsNullOrWhiteSpace($sp) -or (-not $checked.Add($sp))) { continue }
        $libFolders.Add($sp)
        $vdf = Join-Path $sp "steamapps\libraryfolders.vdf"
        if (Test-Path -LiteralPath $vdf) {
            foreach ($line in [System.IO.File]::ReadAllLines($vdf)) {
                if ($line -match '"path"\s+"([^"]+)"') {
                    $p = $matches[1] -replace '\\\\','\'
                    $libFolders.Add($p)
                }
            }
        }
    }

    foreach ($lib in $libFolders) {
        $candidate = Join-Path $lib "steamapps\common\SLIMECORE Playtest"
        if (Test-SlimecoreRoot $candidate) {
            return $candidate
        }
    }

    return ""
}

Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host "              SLiMECORE STEAM OFFLINE & LAN ADD-ON INSTALLER                   " -ForegroundColor Green
Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host ""

# Resolve Target SLIMECORE Playtest directory
if (-not (Test-SlimecoreRoot $TargetDir)) {
    $TargetDir = Find-SteamSlimecoreDir
}

if (-not (Test-SlimecoreRoot $TargetDir)) {
    Write-Host "[!] Could not auto-detect Steam 'SLIMECORE Playtest' folder." -ForegroundColor Yellow
    if (-not $NoPrompt) {
        Write-Host "    Opening folder browser — please select your 'SLIMECORE Playtest' folder..." -ForegroundColor Cyan
        try {
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
            $dlg.Description = "Select your Steam 'SLIMECORE Playtest' folder (contains GASShooter)"
            $dlg.ShowNewFolderButton = $false
            if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $TargetDir = $dlg.SelectedPath
            }
        } catch {}
    }
}

if (-not (Test-SlimecoreRoot $TargetDir)) {
    if (-not $NoPrompt) {
        $TargetDir = Read-Host "Paste full path to your 'SLIMECORE Playtest' folder"
        $TargetDir = $TargetDir.Trim('"')
    }
}

if (-not (Test-SlimecoreRoot $TargetDir)) {
    Write-Host ""
    Write-Host "[ERROR] GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe was not found in:" -ForegroundColor Red
    Write-Host "        '$TargetDir'" -ForegroundColor Red
    Write-Host "        Make sure SLIMECORE Playtest is installed on Steam first!" -ForegroundColor Yellow
    exit 1
}

$TargetDir = (Resolve-Path -LiteralPath $TargetDir).Path.TrimEnd('\')
$AddonRootClean = (Resolve-Path -LiteralPath $AddonRoot).Path.TrimEnd('\')
$InPlace = [string]::Equals($TargetDir, $AddonRootClean, [System.StringComparison]::OrdinalIgnoreCase)

Write-Host "[OK] Found Steam SLIMECORE Playtest at:" -ForegroundColor Green
Write-Host "     $TargetDir" -ForegroundColor White
Write-Host ""

# Ensure game isn't running while patching/copying
$running = Get-Process -Name "GASShooterClient-Win64-Test" -ErrorAction SilentlyContinue
if ($running) {
    Write-Host "[!] Closing running SLiMECORE process before applying add-on..." -ForegroundColor Yellow
    Stop-Process -Name "GASShooterClient-Win64-Test" -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
}

# Step 1: Copy Add-On files if installing from an external folder
if ((-not $PatchOnly) -and (-not $InPlace)) {
    Write-Host "[1/3] Copying SLiMECORE Offline Add-On files into Steam folder..." -ForegroundColor Cyan
    $copied = 0
    foreach ($file in [System.IO.Directory]::EnumerateFiles($AddonRootClean, "*", [System.IO.SearchOption]::AllDirectories)) {
        $rel = $file.Substring($AddonRootClean.Length + 1)
        if ($rel.StartsWith(".git\", [System.StringComparison]::OrdinalIgnoreCase) -or $rel -eq ".gitignore") { continue }
        $destFile = Join-Path $TargetDir $rel
        $destParent = Split-Path -Parent $destFile
        if (-not (Test-Path -LiteralPath $destParent)) {
            New-Item -ItemType Directory -Path $destParent -Force | Out-Null
        }
        Copy-Item -LiteralPath $file -Destination $destFile -Force
        $copied++
    }
    Write-Host "      Copied $copied add-on files successfully." -ForegroundColor Green
} elseif (-not $PatchOnly) {
    Write-Host "[1/3] Add-On is already inside SLIMECORE Playtest (in-place mode)." -ForegroundColor Green
}

# Step 2: Apply 1,358-byte offline binary patch to GASShooterClient-Win64-Test.exe
Write-Host "[2/3] Checking & patching GASShooterClient-Win64-Test.exe for Offline/LAN play..." -ForegroundColor Cyan

if (-not (Test-Path -LiteralPath $PatchJsonPath)) {
    Write-Host "[ERROR] Patch manifest missing: $PatchJsonPath" -ForegroundColor Red
    exit 1
}

$patchSpec = Get-Content -LiteralPath $PatchJsonPath -Raw | ConvertFrom-Json
$exePath = Join-Path $TargetDir "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
$origBackupPath = "$exePath.orig"

$exeBytes = [System.IO.File]::ReadAllBytes($exePath)
if ($exeBytes.Length -ne [int]$patchSpec.size) {
    Write-Host "[ERROR] Unexpected executable size ($($exeBytes.Length) bytes; expected $($patchSpec.size))." -ForegroundColor Red
    exit 1
}

# Check if non-hero-slot chunks are already patched or match vanilla
$alreadyPatched = $true
$matchesVanilla = $true
foreach ($c in $patchSpec.chunks) {
    if ($c.hero_slot) { continue }
    $off = [int]$c.offset
    $origB = HexToBytes $c.orig
    $patchB = HexToBytes $c.patch
    for ($i = 0; $i -lt $patchB.Length; $i++) {
        if ($exeBytes[$off + $i] -ne $patchB[$i]) { $alreadyPatched = $false }
        if ($exeBytes[$off + $i] -ne $origB[$i])  { $matchesVanilla = $false }
    }
}

if ($alreadyPatched) {
    Write-Host "      [OK] GASShooterClient-Win64-Test.exe is already patched for Offline & LAN!" -ForegroundColor Green
} elseif ($matchesVanilla) {
    if (-not (Test-Path -LiteralPath $origBackupPath)) {
        Copy-Item -LiteralPath $exePath -Destination $origBackupPath -Force
        Write-Host "      Backed up vanilla Steam executable -> GASShooterClient-Win64-Test.exe.orig" -ForegroundColor Gray
    }
    foreach ($c in $patchSpec.chunks) {
        $off = [int]$c.offset
        $patchB = HexToBytes $c.patch
        [System.Array]::Copy($patchB, 0, $exeBytes, $off, $patchB.Length)
    }
    [System.IO.File]::WriteAllBytes($exePath, $exeBytes)
    Write-Host "      [OK] Applied all $($patchSpec.chunks.Count) offline binary patch chunks!" -ForegroundColor Green
} else {
    Write-Host "[WARNING] Executable differs from expected vanilla bytes; applying core offline hooks..." -ForegroundColor Yellow
    if (-not (Test-Path -LiteralPath $origBackupPath)) {
        Copy-Item -LiteralPath $exePath -Destination $origBackupPath -Force
    }
    foreach ($c in $patchSpec.chunks) {
        $off = [int]$c.offset
        $patchB = HexToBytes $c.patch
        [System.Array]::Copy($patchB, 0, $exeBytes, $off, $patchB.Length)
    }
    [System.IO.File]::WriteAllBytes($exePath, $exeBytes)
    Write-Host "      [OK] Offline patch applied." -ForegroundColor Green
}

if ($PatchOnly) {
    exit 0
}

# Record current GitHub commit SHA + BuildUtc for Smart Auto-Updater (preserves newer local builds & works offline)
try {
    $saveGamesDir = Join-Path $TargetDir "GASShooter\Saved\SaveGames"
    if (-not (Test-Path -LiteralPath $saveGamesDir)) {
        New-Item -ItemType Directory -Path $saveGamesDir -Force | Out-Null
    }
    $verPath = Join-Path $saveGamesDir "addon_version.txt"
    $hasExistingBuildUtc = $false
    if (Test-Path -LiteralPath $verPath) {
        $existingVer = Get-Content -LiteralPath $verPath -Raw -ErrorAction SilentlyContinue
        if ($existingVer -and ($existingVer -match 'BuildUtc:\s*\S+')) {
            $hasExistingBuildUtc = $true
        }
    }
    if (-not $hasExistingBuildUtc) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wroteRemote = $false
        try {
            $ci = Invoke-RestMethod -Uri "https://api.github.com/repos/dionymonday/SLiMECORE-Offline-Addon/commits/main" -Headers @{ "User-Agent" = "SLiMECORE-Offline-Installer" } -TimeoutSec 4 -ErrorAction Stop
            if ($ci -and $ci.sha) {
                $cUtc = if ($ci.commit -and $ci.commit.committer -and $ci.commit.committer.date) { [string]$ci.commit.committer.date } else { (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ") }
                [System.IO.File]::WriteAllLines($verPath, @([string]$ci.sha, "BuildUtc: $cUtc", "Installed: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"))
                $wroteRemote = $true
            }
        } catch {}
        if (-not $wroteRemote -and (-not (Test-Path -LiteralPath $verPath))) {
            $nowUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
            [System.IO.File]::WriteAllLines($verPath, @("local-portable", "BuildUtc: $nowUtc", "Installed: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"))
        }
    }
} catch {}

# Step 3: Optional Desktop Shortcuts (Play SLiMECORE + Offline Suite)
Write-Host "[3/3] Creating Desktop Shortcuts..." -ForegroundColor Cyan
try {
    $desktop = [Environment]::GetFolderPath("Desktop")
    $wsh = New-Object -ComObject WScript.Shell

    $playBat = Join-Path $TargetDir "PLAY_THE_GAME.bat"
    if (-not (Test-Path -LiteralPath $playBat)) { $playBat = Join-Path $TargetDir "SLiMECORE_P2P.bat" }
    if (-not (Test-Path -LiteralPath $playBat)) { $playBat = Join-Path $TargetDir "Launch_SLiMECORE_P2P.bat" }
    if (Test-Path -LiteralPath $playBat) {
        $mainLnk = Join-Path $desktop "Play SLiMECORE.lnk"
        $scMain = $wsh.CreateShortcut($mainLnk)
        $scMain.TargetPath = $playBat
        $scMain.WorkingDirectory = $TargetDir
        $scMain.IconLocation = "$exePath,0"
        $scMain.Description = "Play SLiMECORE (Character Select + Online P2P & Offline Mode)"
        $scMain.Save()
    }

    $lnkPath = Join-Path $desktop "SLiMECORE Offline.lnk"
    $sc = $wsh.CreateShortcut($lnkPath)
    $sc.TargetPath = Join-Path $TargetDir "Launch_SLiMECORE_Offline.bat"
    $sc.WorkingDirectory = $TargetDir
    $sc.IconLocation = "$exePath,0"
    $sc.Description = "Launch SLiMECORE Offline & LAN Multiplayer"
    $sc.Save()

    Write-Host "      [OK] Created 'Play SLiMECORE' shortcut on your Desktop!" -ForegroundColor Green
} catch {
    Write-Host "      [Note] Skipped Desktop shortcut creation: $_" -ForegroundColor Yellow
}

$entryBat = Join-Path $TargetDir "PLAY_THE_GAME.bat"
if (-not (Test-Path -LiteralPath $entryBat)) { $entryBat = Join-Path $TargetDir "SLiMECORE_P2P.bat" }
if (-not (Test-Path -LiteralPath $entryBat)) { $entryBat = Join-Path $TargetDir "Launch_SLiMECORE_Offline.bat" }

Write-Host ""
Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host "  SETUP COMPLETE! SLiMECORE IS READY FOR ONLINE P2P & OFFLINE PLAY!            " -ForegroundColor Green
Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host "  Location      : $TargetDir" -ForegroundColor White
Write-Host "  Play The Game : $entryBat" -ForegroundColor Green
Write-Host "===============================================================================" -ForegroundColor Cyan

if (-not $NoPrompt) {
    Write-Host ""
    $ans = Read-Host "[Y/N] Launch the game now?"
    if ((-not [string]::IsNullOrWhiteSpace($ans)) -and $ans.Trim().ToUpper().StartsWith("Y")) {
        Start-Process -FilePath "cmd.exe" -ArgumentList "/c `"`"$entryBat`"`"" -WorkingDirectory $TargetDir
    }
}
