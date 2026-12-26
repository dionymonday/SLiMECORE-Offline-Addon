# Setup_SLiMECORE_Node.ps1
# Double-Click Auto-Installer, 2nd-PC Node Setup & Integrity Verifier for SLiMECORE Revival
# - Auto-detects/creates required folders
# - Safely copies missing files with resume/retry and skips already-present matching files
# - Applies/verifies offline binary patch & mints unique 2nd-PC peer_id
# - Generates verified SHA-256 addon_manifest.json so Smart Updater skips redundant downloads
# - Creates PLAY_THE_GAME.bat, 3-line HOW_TO_PLAY.txt, and optional 'Play SLiMECORE.lnk' Desktop shortcut

param(
    [string]$TargetDir = "",
    [string]$SourceDir = "",
    [switch]$AddonOnly,
    [switch]$NoDesktopShortcut,
    [switch]$CreateDesktopShortcut,
    [switch]$NoPrompt
)

$ErrorActionPreference = "Stop"
$ProgressPreference = 'SilentlyContinue'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

if (-not [string]::IsNullOrWhiteSpace($TargetDir)) {
    if ($TargetDir -match '(?i)\s+-AddonOnly\b')             { $AddonOnly = $true }
    if ($TargetDir -match '(?i)\s+-NoDesktopShortcut\b')     { $NoDesktopShortcut = $true }
    if ($TargetDir -match '(?i)\s+-CreateDesktopShortcut\b') { $CreateDesktopShortcut = $true }
    if ($TargetDir -match '(?i)\s+-NoPrompt\b')              { $NoPrompt = $true }
    $TargetDir = ($TargetDir -replace '\s+-(SourceDir|AddonOnly|NoDesktopShortcut|CreateDesktopShortcut|NoPrompt)\b.*$', '').Replace('"', '').Trim().TrimEnd('\', '/')
}
if (-not [string]::IsNullOrWhiteSpace($SourceDir)) {
    $SourceDir = ($SourceDir -replace '\s+-(TargetDir|AddonOnly|NoDesktopShortcut|CreateDesktopShortcut|NoPrompt)\b.*$', '').Replace('"', '').Trim().TrimEnd('\', '/')
}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Find-BestSourceRoot([string]$BaseDir) {
    $candidates = @(
        (Join-Path $BaseDir "SLIMECORE Playtest"),
        $BaseDir,
        (Join-Path $BaseDir "SLiMECORE-Offline-Addon")
    )
    foreach ($c in $candidates) {
        if ((Test-Path -LiteralPath (Join-Path $c "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe")) -or
            (Test-Path -LiteralPath (Join-Path $c "SLIMECORE_P2P_Launcher.py"))) {
            return (Resolve-Path -LiteralPath $c).Path.TrimEnd('\')
        }
    }
    return $BaseDir.TrimEnd('\')
}

function Find-SteamInstallDir {
    $steamPaths = @("C:\Program Files (x86)\Steam", "C:\Program Files\Steam")
    try {
        $reg = Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -ErrorAction SilentlyContinue
        if ($reg -and $reg.SteamPath) {
            $sp = $reg.SteamPath -replace '/', '\'
            if ($steamPaths -notcontains $sp) { $steamPaths = @($sp) + $steamPaths }
        }
    } catch {}
    foreach ($sp in $steamPaths) {
        $common = Join-Path $sp "steamapps\common\SLIMECORE Playtest"
        if (Test-Path -LiteralPath (Join-Path $common "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe")) {
            return $common
        }
    }
    return ""
}

if ([string]::IsNullOrWhiteSpace($SourceDir)) {
    $SourceDir = Find-BestSourceRoot $ScriptDir
} else {
    $SourceDir = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
}

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
    if (Test-Path -LiteralPath (Join-Path $ScriptDir "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe")) {
        $TargetDir = $ScriptDir
    } elseif (Test-Path -LiteralPath (Join-Path $ScriptDir "SLIMECORE Playtest\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe")) {
        $TargetDir = Join-Path $ScriptDir "SLIMECORE Playtest"
    } else {
        $steamFound = Find-SteamInstallDir
        if (-not [string]::IsNullOrWhiteSpace($steamFound)) {
            $TargetDir = $steamFound
        } else {
            $TargetDir = $ScriptDir
        }
    }
}

if (-not (Test-Path -LiteralPath $TargetDir)) {
    New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
}
$TargetDir = (Resolve-Path -LiteralPath $TargetDir).Path.TrimEnd('\')
$InPlace   = ($SourceDir.Equals($TargetDir, [System.StringComparison]::OrdinalIgnoreCase))

Write-Host ""
Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host "  SLiMECORE REVIVAL — 2ND PC NODE AUTO-INSTALLER & INTEGRITY VERIFIER          " -ForegroundColor Green
Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host "  Source Node : $SourceDir" -ForegroundColor Gray
Write-Host "  Target Node : $TargetDir $(if ($InPlace) { '(In-Place Verification)' } else { '(Clean/2nd-PC Sync)' })" -ForegroundColor White
Write-Host "  Copy Mode   : $(if ($AddonOnly) { 'Add-On & P2P Revival Suite (-AddonOnly)' } else { 'Full Portable Game + P2P Revival Suite' })" -ForegroundColor Cyan
Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host ""

# ---------------------------------------------------------------------------
# 1. Auto-Create Required Directory Structure
# ---------------------------------------------------------------------------
Write-Host "[1/5] Checking & creating required directory hierarchy..." -ForegroundColor Cyan
$RequiredDirs = @(
    "GASShooter\Binaries\Win64\ue4ss\Mods",
    "GASShooter\Config",
    "GASShooter\Saved\SaveGames",
    "GASShooter\Saved\OnlineSync",
    "SteamPatch",
    "LiveConfig_Sheets",
    "CorehunterStudio_Assets"
)
$CreatedDirCount = 0
foreach ($relDir in $RequiredDirs) {
    $fullDir = Join-Path $TargetDir $relDir
    if (-not (Test-Path -LiteralPath $fullDir)) {
        New-Item -ItemType Directory -Path $fullDir -Force | Out-Null
        $CreatedDirCount++
    }
}
Write-Host "      [OK] Directory structure verified ($CreatedDirCount created, $($RequiredDirs.Count - $CreatedDirCount) already present)." -ForegroundColor Green

# ---------------------------------------------------------------------------
# 2. Safe File Sync with Resume/Retry & Skip-If-Already-Present
# ---------------------------------------------------------------------------
$Script:CopiedCount  = 0
$Script:SkippedCount = 0
$Script:RetriedCount = 0

function Copy-FileSafeSkipIfCurrent([string]$SrcFile, [string]$DstFile, [int]$MaxRetries = 3) {
    if (-not (Test-Path -LiteralPath $SrcFile)) { return $false }
    if ($SrcFile.Equals($DstFile, [System.StringComparison]::OrdinalIgnoreCase)) {
        $Script:SkippedCount++
        return $true
    }
    $srcInfo = Get-Item -LiteralPath $SrcFile
    if (Test-Path -LiteralPath $DstFile) {
        $dstInfo = Get-Item -LiteralPath $DstFile
        if ($srcInfo.Length -eq $dstInfo.Length) {
            if ($srcInfo.Length -le 5MB) {
                $hSrc = (Get-FileHash -LiteralPath $SrcFile -Algorithm SHA256).Hash
                $hDst = (Get-FileHash -LiteralPath $DstFile -Algorithm SHA256).Hash
                if ($hSrc -eq $hDst) {
                    $Script:SkippedCount++
                    return $true
                }
            } elseif ([Math]::Abs(($srcInfo.LastWriteTimeUtc - $dstInfo.LastWriteTimeUtc).TotalSeconds) -lt 2) {
                $Script:SkippedCount++
                return $true
            }
        }
    }

    $dstParent = Split-Path -Parent $DstFile
    if (-not (Test-Path -LiteralPath $dstParent)) {
        New-Item -ItemType Directory -Path $dstParent -Force | Out-Null
    }

    for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        try {
            $tmpPart = "$DstFile.part"
            # Stream copy in 1 MB chunks (supports partial resume if .part exists from interrupted USB/network transfer)
            $offset = 0L
            if ((Test-Path -LiteralPath $tmpPart) -and ($attempt -gt 1)) {
                $offset = (Get-Item -LiteralPath $tmpPart).Length
                if ($offset -gt $srcInfo.Length) {
                    Remove-Item -LiteralPath $tmpPart -Force -ErrorAction SilentlyContinue
                    $offset = 0L
                }
            }
            $inStream  = [System.IO.File]::Open($SrcFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $outMode   = if ($offset -gt 0) { [System.IO.FileMode]::Append } else { [System.IO.FileMode]::Create }
            $outStream = [System.IO.File]::Open($tmpPart, $outMode, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            try {
                if ($offset -gt 0) { [void]$inStream.Seek($offset, [System.IO.SeekOrigin]::Begin) }
                $buf = New-Object byte[] (1024 * 1024)
                while (($read = $inStream.Read($buf, 0, $buf.Length)) -gt 0) {
                    $outStream.Write($buf, 0, $read)
                }
                $outStream.Flush()
            } finally {
                $outStream.Dispose()
                $inStream.Dispose()
            }
            if (Test-Path -LiteralPath $DstFile) { Remove-Item -LiteralPath $DstFile -Force }
            Move-Item -LiteralPath $tmpPart -Destination $DstFile -Force
            (Get-Item -LiteralPath $DstFile).LastWriteTimeUtc = $srcInfo.LastWriteTimeUtc
            $Script:CopiedCount++
            return $true
        } catch {
            $Script:RetriedCount++
            if ($attempt -ge $MaxRetries) { throw }
            Start-Sleep -Seconds $attempt
        }
    }
    return $false
}

function Sync-FolderTreeRobocopy([string]$SrcDir, [string]$DstDir) {
    if (-not (Test-Path -LiteralPath $SrcDir)) { return }
    if (-not (Test-Path -LiteralPath $DstDir)) { New-Item -ItemType Directory -Path $DstDir -Force | Out-Null }
    # Robocopy: /E subdirectories, /Z restartable resume mode, /XO skip up-to-date, /R:3 retries, /W:2 wait
    & robocopy $SrcDir $DstDir /E /Z /XO /FFT /R:3 /W:2 /NP /NFL /NDL /NJH /NJS /XD "__pycache__" ".git" /XF "*.bak" "*.log" "state_capture_log.jsonl" | Out-Null
    if ($LASTEXITCODE -ge 8) {
        throw "Robocopy encountered a transfer error (exit code $LASTEXITCODE) syncing $SrcDir -> $DstDir"
    }
}

Write-Host "[2/5] Verifying & syncing core files (skipping already-present identical files)..." -ForegroundColor Cyan

$CoreRelFiles = @(
    "SLiMECORE_P2P.bat",
    "Launch_SLiMECORE_P2P.bat",
    "Launch_SLiMECORE_Offline.bat",
    "Update_SLiMECORE_Addon.bat",
    "Setup_SLiMECORE_Node.bat",
    "Setup_SLiMECORE_Node.ps1",
    "SLIMECORE_P2P_Launcher.py",
    "SLiMECORE_P2P_Bridge.py",
    "SLiMECORE_Launcher.py",
    "mock_accelbyte.py",
    "control_manager.py",
    "Set_Hero.ps1",
    "SLiMECORE_Backend.exe",
    "Play_SLiMECORE.exe",
    "CorehunterStudio.exe",
    "current_match.json",
    "SteamPatch\Apply_Steam_Addon.ps1",
    "SteamPatch\Update_SLiMECORE_Addon.ps1",
    "SteamPatch\SLiMECORE_P2P_Native.ps1",
    "SteamPatch\SLiMECORE_P2P_Bridge.ps1",
    "SteamPatch\exe_patch.json",
    "SteamPatch\update_source.json",
    "GASShooter\Config\DefaultEngine.ini",
    "GASShooter\Config\DefaultGame.ini",
    "GASShooter\Binaries\Win64\dwmapi.dll",
    "GASShooter\Binaries\Win64\ue4ss\UE4SS.dll",
    "GASShooter\Binaries\Win64\ue4ss\UE4SS-settings.ini",
    "GASShooter\Binaries\Win64\ue4ss\Mods\mods.txt"
)

$SearchRoots = @($SourceDir, $ScriptDir, (Join-Path $ScriptDir "SLIMECORE Playtest"), (Join-Path $ScriptDir "SLiMECORE-Offline-Addon")) | Select-Object -Unique

foreach ($rel in $CoreRelFiles) {
    $dst = Join-Path $TargetDir $rel
    foreach ($sr in $SearchRoots) {
        $cand = Join-Path $sr $rel
        if (Test-Path -LiteralPath $cand) {
            [void](Copy-FileSafeSkipIfCurrent -SrcFile $cand -DstFile $dst)
            break
        }
    }
}

# Sync small essential subdirectories (LiveConfig_Sheets + UE4SS Mods)
foreach ($subTree in @("LiveConfig_Sheets", "GASShooter\Binaries\Win64\ue4ss\Mods")) {
    $srcSub = Join-Path $SourceDir $subTree
    if (-not (Test-Path -LiteralPath $srcSub)) {
        $altSub = Join-Path (Join-Path $ScriptDir "SLiMECORE-Offline-Addon") $subTree
        if (Test-Path -LiteralPath $altSub) { $srcSub = $altSub }
    }
    if ((Test-Path -LiteralPath $srcSub) -and (-not $InPlace)) {
        Sync-FolderTreeRobocopy -SrcDir $srcSub -DstDir (Join-Path $TargetDir $subTree)
    }
}

# Full portable game copy when transferring to a brand-new folder and -AddonOnly is NOT set
if ((-not $InPlace) -and (-not $AddonOnly)) {
    foreach ($heavyDir in @("Engine", "GASShooter", "CorehunterStudio_Assets")) {
        $srcHeavy = Join-Path $SourceDir $heavyDir
        if (Test-Path -LiteralPath $srcHeavy) {
            Write-Host "      Syncing $heavyDir (resume/retry enabled, skipping existing files)..." -ForegroundColor Gray
            Sync-FolderTreeRobocopy -SrcDir $srcHeavy -DstDir (Join-Path $TargetDir $heavyDir)
        }
    }
    $rootClientExe = Join-Path $SourceDir "GASShooterClient.exe"
    if (Test-Path -LiteralPath $rootClientExe) {
        [void](Copy-FileSafeSkipIfCurrent -SrcFile $rootClientExe -DstFile (Join-Path $TargetDir "GASShooterClient.exe"))
    }
}

Write-Host "      [OK] File sync finished (Copied/Updated: $($Script:CopiedCount) | Skipped Identical: $($Script:SkippedCount) | Retries: $($Script:RetriedCount))." -ForegroundColor Green

# ---------------------------------------------------------------------------
# 3. Offline Binary Patch, 2nd-PC Peer Profile & Smart Update Manifest Stamp
# ---------------------------------------------------------------------------
Write-Host "[3/5] Configuring offline patch, 2nd-PC identity & local update manifest..." -ForegroundColor Cyan

$ExePath   = Join-Path $TargetDir "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
$ApplyPs1  = Join-Path $TargetDir "SteamPatch\Apply_Steam_Addon.ps1"
if ((Test-Path -LiteralPath $ExePath) -and (Test-Path -LiteralPath $ApplyPs1) -and (-not (Test-Path -LiteralPath "$ExePath.orig"))) {
    & powershell.exe -ExecutionPolicy Bypass -NoProfile -File $ApplyPs1 -TargetDir $TargetDir -PatchOnly -NoPrompt | Out-Null
}

# Align DefaultEngine.ini to 127.0.0.1:8088 so Mock AccelByte and Strata AI (:8080) never collide
$DefEngIni = Join-Path $TargetDir "GASShooter\Config\DefaultEngine.ini"
if (Test-Path -LiteralPath $DefEngIni) {
    $rawIni = [System.IO.File]::ReadAllText($DefEngIni)
    $newIni = $rawIni.Replace("https://dev.genpop.accelbyte.io", "http://127.0.0.1:8088").Replace("wss://dev.genpop.accelbyte.io", "ws://127.0.0.1:8088")
    if ($newIni -ne $rawIni) {
        [System.IO.File]::WriteAllText($DefEngIni, $newIni, $Utf8NoBom)
    }
}

# Initialize/refresh 2nd-PC profile cleanly without colliding with PC #1's peer_id
$SaveGamesDir = Join-Path $TargetDir "GASShooter\Saved\SaveGames"
$ProfileFile  = Join-Path $SaveGamesDir "p2p_profile.json"
$NameFile     = Join-Path $SaveGamesDir "PlayerName.txt"
$HeroFile     = Join-Path $SaveGamesDir "SelectedHero.txt"
$CurHost      = ([string]$env:COMPUTERNAME).Trim().ToUpperInvariant()

if (-not (Test-Path -LiteralPath $HeroFile)) {
    [System.IO.File]::WriteAllText($HeroFile, "Basil (Heavy Support / Tank)", $Utf8NoBom)
}
if (-not (Test-Path -LiteralPath $ProfileFile)) {
    $cleanUser = (($env:USERNAME -replace '[^A-Za-z0-9 _.\-]', '').Trim())
    if ([string]::IsNullOrWhiteSpace($cleanUser)) { $cleanUser = "CoreHunter" }
    if ($cleanUser.Length -gt 20) { $cleanUser = $cleanUser.Substring(0, 20).Trim() }
    $initProf = [ordered]@{
        machine_id   = $CurHost
        character    = "Basil"
        display_name = $cleanUser
        mode         = "online"
        peer_id      = [Guid]::NewGuid().ToString("N").Substring(0, 10)
        role         = "host"
        host_target  = "AUTO"
        room_code    = "SLIMECITY"
        windowed     = $true
        resolution   = "1920x1080"
    }
    [System.IO.File]::WriteAllText($ProfileFile, ($initProf | ConvertTo-Json), $Utf8NoBom)
    [System.IO.File]::WriteAllText($NameFile, $cleanUser, $Utf8NoBom)
}

# Stamp addon_version.txt + SteamPatch\addon_manifest.json + update_check_state.json
$VerFile = Join-Path $SaveGamesDir "addon_version.txt"
if (-not (Test-Path -LiteralPath $VerFile)) {
    foreach ($sr in $SearchRoots) {
        $srcVer = Join-Path $sr "GASShooter\Saved\SaveGames\addon_version.txt"
        if (Test-Path -LiteralPath $srcVer) {
            Copy-Item -LiteralPath $srcVer -Destination $VerFile -Force
            break
        }
    }
}

$VerSha = "local-portable"
$VerUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
if (Test-Path -LiteralPath $VerFile) {
    $vLines = @(Get-Content -LiteralPath $VerFile -ErrorAction SilentlyContinue)
    if ($vLines.Count -ge 1 -and $vLines[0].Trim()) { $VerSha = $vLines[0].Trim() }
    foreach ($vl in $vLines) {
        if ($vl -match '^BuildUtc:\s*(.+)$') { $VerUtc = $matches[1].Trim() }
    }
} else {
    [System.IO.File]::WriteAllLines($VerFile, @($VerSha, "BuildUtc: $VerUtc", "Updated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"), $Utf8NoBom)
}

# ---------------------------------------------------------------------------
# 4. Create Post-Install PLAY_THE_GAME.bat, HOW_TO_PLAY.txt & Manifest
# ---------------------------------------------------------------------------
Write-Host "[4/5] Creating top-level PLAY_THE_GAME.bat & HOW_TO_PLAY.txt entry points..." -ForegroundColor Cyan

$PlayBatPath = Join-Path $TargetDir "PLAY_THE_GAME.bat"
$PlayBatContent = @(
    '@echo off',
    'setlocal enabledelayedexpansion',
    'title SLiMECORE - Play The Game',
    'color 0A',
    'cd /d "%~dp0"',
    '',
    'if exist "%~dp0SLiMECORE_P2P.bat" (',
    '    call "%~dp0SLiMECORE_P2P.bat" %*',
    '    exit /b !ERRORLEVEL!',
    ')',
    'if exist "%~dp0SLIMECORE Playtest\SLiMECORE_P2P.bat" (',
    '    call "%~dp0SLIMECORE Playtest\SLiMECORE_P2P.bat" %*',
    '    exit /b !ERRORLEVEL!',
    ')',
    'if exist "%~dp0Launch_SLiMECORE_P2P.bat" (',
    '    call "%~dp0Launch_SLiMECORE_P2P.bat" %*',
    '    exit /b !ERRORLEVEL!',
    ')',
    '',
    'color 0C',
    'echo [ERROR] SLiMECORE_P2P.bat not found! Please run Setup_SLiMECORE_Node.bat first.',
    'pause',
    'exit /b 1'
) -join "`r`n"
[System.IO.File]::WriteAllText($PlayBatPath, $PlayBatContent + "`r`n", $Utf8NoBom)

$HowToPath = Join-Path $TargetDir "HOW_TO_PLAY.txt"
$HowToLines = @(
    "Double-click PLAY_THE_GAME.bat in this folder (or 'Play SLiMECORE' on your Desktop) to start.",
    "In the SLiMECORE P2P window: (1) Select your Character, (2) Enter your Nickname, (3) Pick ONLINE (Room Code / LAN / MQTT) or OFFLINE mode.",
    "Click LAUNCH SLiMECORE to play (updates are checked automatically and skipped whenever your files are already current)."
)
[System.IO.File]::WriteAllLines($HowToPath, $HowToLines, $Utf8NoBom)

# Build verified local SHA-256 addon_manifest.json AFTER entry points exist
$TrackedForManifest = @(
    "SLiMECORE_P2P.bat",
    "PLAY_THE_GAME.bat",
    "SLIMECORE_P2P_Launcher.py",
    "SLiMECORE_P2P_Bridge.py",
    "mock_accelbyte.py",
    "Set_Hero.ps1",
    "SteamPatch\SLiMECORE_P2P_Native.ps1",
    "SteamPatch\SLiMECORE_P2P_Bridge.ps1",
    "SteamPatch\Update_SLiMECORE_Addon.ps1",
    "SteamPatch\Apply_Steam_Addon.ps1"
)
$ManifestEntries = [ordered]@{}
foreach ($rel in $TrackedForManifest) {
    $fp = Join-Path $TargetDir $rel
    if (Test-Path -LiteralPath $fp) {
        $fi = Get-Item -LiteralPath $fp
        $fh = (Get-FileHash -LiteralPath $fp -Algorithm SHA256).Hash.ToLowerInvariant()
        $ManifestEntries[$rel] = [ordered]@{ sha256 = $fh; size = [int64]$fi.Length }
    }
}
$ManifestPath = Join-Path $TargetDir "SteamPatch\addon_manifest.json"
$ManifestObj = [ordered]@{
    schema_version = 1
    commit_sha     = $VerSha
    build_utc      = $VerUtc
    generated_utc  = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    files          = $ManifestEntries
}
[System.IO.File]::WriteAllText($ManifestPath, ($ManifestObj | ConvertTo-Json -Depth 5), $Utf8NoBom)

$StatePath = Join-Path $SaveGamesDir "update_check_state.json"
$StateObj = [ordered]@{
    checked_utc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    local_sha   = $VerSha
    status      = "verified_by_installer"
}
[System.IO.File]::WriteAllText($StatePath, ($StateObj | ConvertTo-Json), $Utf8NoBom)

# Optional Desktop Shortcut ('Play SLiMECORE.lnk') — default ON unless -NoDesktopShortcut
$WantShortcut = $true
if ($NoDesktopShortcut) {
    $WantShortcut = $false
} elseif ((-not $CreateDesktopShortcut) -and (-not $NoPrompt)) {
    $scAns = Read-Host "      Create 'Play SLiMECORE' shortcut on your Desktop? [Y/n]"
    if ((-not [string]::IsNullOrWhiteSpace($scAns)) -and $scAns.Trim().ToUpperInvariant().StartsWith("N")) {
        $WantShortcut = $false
    }
}

$ShortcutCreatedPath = ""
if ($WantShortcut) {
    try {
        $desktop = [Environment]::GetFolderPath("Desktop")
        $lnkPath = Join-Path $desktop "Play SLiMECORE.lnk"
        $wsh = New-Object -ComObject WScript.Shell
        $sc  = $wsh.CreateShortcut($lnkPath)
        $sc.TargetPath = $PlayBatPath
        $sc.WorkingDirectory = $TargetDir
        if (Test-Path -LiteralPath $ExePath) {
            $sc.IconLocation = "$ExePath,0"
        }
        $sc.Description = "Play SLiMECORE (Character Select -> Nickname -> Online P2P or Offline)"
        $sc.Save()
        $ShortcutCreatedPath = $lnkPath
        Write-Host "      [OK] Desktop shortcut created: $lnkPath" -ForegroundColor Green
    } catch {
        Write-Host "      [WARN] Could not create Desktop shortcut: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

# ---------------------------------------------------------------------------
# 5. Print Clear PASS / FAIL Verification Checklist
# ---------------------------------------------------------------------------
Write-Host "[5/5] Running final SLiMECORE Node Readiness Checklist..." -ForegroundColor Cyan
Write-Host ""

$Checks = @(
    @{ Label = "Play Entry Point (PLAY_THE_GAME.bat)";         Ok = (Test-Path -LiteralPath $PlayBatPath); Required = $true },
    @{ Label = "3-Line Quick Guide (HOW_TO_PLAY.txt)";         Ok = ((Test-Path -LiteralPath $HowToPath) -and (@(Get-Content -LiteralPath $HowToPath).Count -eq 3)); Required = $true },
    @{ Label = "Branded P2P Entry (SLiMECORE_P2P.bat)";        Ok = (Test-Path -LiteralPath (Join-Path $TargetDir "SLiMECORE_P2P.bat")); Required = $true },
    @{ Label = "P2P Launcher UI (Py + Zero-Py WinForms)";      Ok = ((Test-Path -LiteralPath (Join-Path $TargetDir "SLIMECORE_P2P_Launcher.py")) -and (Test-Path -LiteralPath (Join-Path $TargetDir "SteamPatch\SLiMECORE_P2P_Native.ps1"))); Required = $true },
    @{ Label = "3-Tier P2P Bridges (Py + Native PS1)";         Ok = ((Test-Path -LiteralPath (Join-Path $TargetDir "SLiMECORE_P2P_Bridge.py")) -and (Test-Path -LiteralPath (Join-Path $TargetDir "SteamPatch\SLiMECORE_P2P_Bridge.ps1"))); Required = $true },
    @{ Label = "Local Mock Backend (mock_accelbyte.py)";       Ok = (Test-Path -LiteralPath (Join-Path $TargetDir "mock_accelbyte.py")); Required = $true },
    @{ Label = "Dynamic Character Roster (Set_Hero.ps1)";      Ok = (Test-Path -LiteralPath (Join-Path $TargetDir "Set_Hero.ps1")); Required = $true },
    @{ Label = "Smart Update Manifest (addon_manifest.json)";  Ok = ((Test-Path -LiteralPath $ManifestPath) -and (Test-Path -LiteralPath $VerFile)); Required = $true },
    @{ Label = "UE4SS OnlineSync & LobbyPlay Mods";            Ok = ((Test-Path -LiteralPath (Join-Path $TargetDir "GASShooter\Binaries\Win64\ue4ss\Mods\SLiMECORE_OnlineSync\Scripts\main.lua")) -and (Test-Path -LiteralPath (Join-Path $TargetDir "GASShooter\Binaries\Win64\ue4ss\Mods\SLiMECORE_LobbyPlay\Scripts\main.lua"))); Required = $true },
    @{ Label = "UE 5.4.4 Game Binary (GASShooterClient)";      Ok = (Test-Path -LiteralPath $ExePath); Required = (-not $AddonOnly) }
)

$FailCount = 0
foreach ($c in $Checks) {
    if ($c.Ok) {
        Write-Host ("  [PASS] {0}" -f $c.Label) -ForegroundColor Green
    } elseif (-not $c.Required) {
        Write-Host ("  [SKIP] {0} (AddonOnly staging mode)" -f $c.Label) -ForegroundColor Yellow
    } else {
        Write-Host ("  [FAIL] {0}" -f $c.Label) -ForegroundColor Red
        $FailCount++
    }
}

Write-Host ""
if ($FailCount -gt 0) {
    Write-Host "===============================================================================" -ForegroundColor Red
    Write-Host "  [INCOMPLETE] $FailCount required check(s) failed. Verify source game folder. " -ForegroundColor Red
    Write-Host "===============================================================================" -ForegroundColor Red
    exit 1
}

Write-Host "===============================================================================" -ForegroundColor Green
Write-Host "  INSTALLATION COMPLETE — SLiMECORE NODE IS 100% READY TO PLAY!                " -ForegroundColor Green
Write-Host "===============================================================================" -ForegroundColor Green
Write-Host "  >>> DOUBLE-CLICK TO PLAY : $PlayBatPath" -ForegroundColor Yellow
Write-Host "  >>> QUICK-START NOTE     : $HowToPath" -ForegroundColor Cyan
if ($ShortcutCreatedPath) {
    Write-Host "  >>> DESKTOP SHORTCUT     : $ShortcutCreatedPath" -ForegroundColor Cyan
}
Write-Host "===============================================================================" -ForegroundColor Green

if (-not $NoPrompt) {
    Write-Host ""
    $launchNow = Read-Host "[Y/N] Launch the game now?"
    if ((-not [string]::IsNullOrWhiteSpace($launchNow)) -and $launchNow.Trim().ToUpperInvariant().StartsWith("Y")) {
        Start-Process -FilePath "cmd.exe" -ArgumentList "/c `"`"$PlayBatPath`"`"" -WorkingDirectory $TargetDir
    }
}

exit 0
