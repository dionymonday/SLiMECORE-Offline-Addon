# SLiMECORE Steam Offline Add-On — Zero-Dependency GitHub Auto-Updater
# Pulls latest updates directly from https://github.com/dionymonday/SLiMECORE-Offline-Addon
# Exit codes:
#   0  = Up to date (or offline / skipped cleanly)
#   10 = Update downloaded & installed successfully (caller .bat should restart itself)
#   1  = Error during manual update

param (
    [string]$TargetDir = "",
    [switch]$AutoStartup,
    [switch]$Force
)

$RepoOwner = "dionymonday"
$RepoName  = "SLiMECORE-Offline-Addon"
$Branch    = "main"
$ApiUrl    = "https://api.github.com/repos/$RepoOwner/$RepoName/commits/$Branch"
$ZipUrl    = "https://github.com/$RepoOwner/$RepoName/archive/refs/heads/$Branch.zip"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Resolve game root directory
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AddonRoot = Split-Path -Parent $ScriptDir

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
    if (Test-Path (Join-Path $AddonRoot "GASShooter")) {
        $TargetDir = $AddonRoot
    } elseif (Test-Path (Join-Path $ScriptDir "GASShooter")) {
        $TargetDir = $ScriptDir
    } else {
        $TargetDir = $AddonRoot
    }
}
$TargetDir = (Resolve-Path -LiteralPath $TargetDir).Path.TrimEnd('\')

$SaveDir = Join-Path $TargetDir "GASShooter\Saved\SaveGames"
if (-not (Test-Path -LiteralPath $SaveDir)) {
    New-Item -ItemType Directory -Path $SaveDir -Force | Out-Null
}
$VersionFile = Join-Path $SaveDir "addon_version.txt"
$HeroFile    = Join-Path $SaveDir "SelectedHero.txt"

$LocalSha = ""
if (Test-Path -LiteralPath $VersionFile) {
    $firstLine = (Get-Content -LiteralPath $VersionFile -TotalCount 1 -ErrorAction SilentlyContinue)
    if ($firstLine) { $LocalSha = $firstLine.Trim() }
}

# Query GitHub latest commit SHA (fast timeout so offline users are never delayed)
$TimeoutSec = if ($AutoStartup) { 4 } else { 15 }
$CommitInfo = $null
try {
    $headers = @{ "User-Agent" = "SLiMECORE-Offline-Updater" }
    $CommitInfo = Invoke-RestMethod -Uri $ApiUrl -Headers $headers -TimeoutSec $TimeoutSec -ErrorAction Stop
} catch {
    if ($AutoStartup) {
        # Player is offline or GitHub unreachable — proceed straight into offline launcher silently
        exit 0
    } else {
        Write-Host "[ERROR] Could not reach GitHub to check for updates: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
}

$RemoteSha = [string]$CommitInfo.sha
$ShortRemote = if ($RemoteSha.Length -ge 7) { $RemoteSha.Substring(0, 7) } else { $RemoteSha }
$CommitMsg = ""
if ($CommitInfo.commit -and $CommitInfo.commit.message) {
    $CommitMsg = ($CommitInfo.commit.message -split "`r?`n")[0]
}

# If version file doesn't exist yet on an already-installed folder during AutoStartup:
# check if Update_SLiMECORE_Addon.bat already exists; if so and not Force, Check vs RemoteSha
if ((-not $Force) -and (-not [string]::IsNullOrWhiteSpace($LocalSha)) -and ($LocalSha -eq $RemoteSha)) {
    if (-not $AutoStartup) {
        Write-Host "[Auto-Updater] You already have the latest SLiMECORE Add-On ($ShortRemote)!" -ForegroundColor Green
    }
    exit 0
}

Write-Host ""
Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host "  SLiMECORE AUTO-UPDATER — NEW UPDATE AVAILABLE ($ShortRemote)" -ForegroundColor Green
if ($CommitMsg) {
    Write-Host "  Latest Change : $CommitMsg" -ForegroundColor White
}
Write-Host "===============================================================================" -ForegroundColor Cyan

# Preserve player's currently selected hero before overwriting config/siege files
$SavedHeroName = ""
if (Test-Path -LiteralPath $HeroFile) {
    $rawHero = (Get-Content -LiteralPath $HeroFile -TotalCount 1 -ErrorAction SilentlyContinue)
    if ($rawHero) {
        $SavedHeroName = ($rawHero -split '\s*\(')[0].Trim()
    }
}

# Download latest ZIP from GitHub
$TempId  = [Guid]::NewGuid().ToString("N").Substring(0, 8)
$TempZip = Join-Path $env:TEMP "SLiMECORE_Addon_Update_$TempId.zip"
$TempDir = Join-Path $env:TEMP "SLiMECORE_Addon_Update_$TempId"

try {
    Write-Host "[1/4] Downloading latest update from GitHub ($RepoOwner/$RepoName)..." -ForegroundColor Cyan
    Invoke-WebRequest -Uri $ZipUrl -OutFile $TempZip -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop

    Write-Host "[2/4] Extracting update package..." -ForegroundColor Cyan
    Expand-Archive -LiteralPath $TempZip -DestinationPath $TempDir -Force

    $ExtractedRoot = Get-ChildItem -LiteralPath $TempDir -Directory | Select-Object -First 1
    if (-not $ExtractedRoot) {
        throw "Extracted archive did not contain root folder."
    }
    $SrcPath = $ExtractedRoot.FullName.TrimEnd('\')

    # Stop running SLiMECORE game/helper executables so Windows doesn't lock .exe/.dll files
    Write-Host "[3/4] Stopping background helper processes & applying updated files..." -ForegroundColor Cyan
    foreach ($procName in @("GASShooterClient-Win64-Test", "SLiMECORE_Backend", "SLiMECORE_SyncBridge", "SLiMECORE_RelayServer", "CorehunterStudio", "SlimeCore")) {
        Stop-Process -Name $procName -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 600

    $updatedFiles = 0
    foreach ($file in [System.IO.Directory]::EnumerateFiles($SrcPath, "*", [System.IO.SearchOption]::AllDirectories)) {
        $rel = $file.Substring($SrcPath.Length + 1)
        if ($rel -eq ".gitignore" -or $rel.StartsWith(".git\", [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        $destFile = Join-Path $TargetDir $rel
        $destParent = Split-Path -Parent $destFile
        if (-not (Test-Path -LiteralPath $destParent)) {
            New-Item -ItemType Directory -Path $destParent -Force | Out-Null
        }
        Copy-Item -LiteralPath $file -Destination $destFile -Force
        $updatedFiles++
    }
    Write-Host "      Updated $updatedFiles add-on files." -ForegroundColor Green

    # Re-verify Steam binary patch & restore player's chosen hero
    Write-Host "[4/4] Verifying Steam binary patch & active hero selection..." -ForegroundColor Cyan
    $PatchScript = Join-Path $TargetDir "SteamPatch\Apply_Steam_Addon.ps1"
    $ExeCheck = Join-Path $TargetDir "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
    if ((Test-Path -LiteralPath $PatchScript) -and (Test-Path -LiteralPath $ExeCheck)) {
        & powershell -ExecutionPolicy Bypass -NoProfile -File $PatchScript -TargetDir $TargetDir -PatchOnly -NoPrompt | Out-Null
    }

    $SetHeroScript = Join-Path $TargetDir "Set_Hero.ps1"
    if ((-not [string]::IsNullOrWhiteSpace($SavedHeroName)) -and (Test-Path -LiteralPath $SetHeroScript)) {
        & powershell -ExecutionPolicy Bypass -NoProfile -File $SetHeroScript $SavedHeroName | Out-Null
    }

    # Record installed commit SHA
    [System.IO.File]::WriteAllLines($VersionFile, @($RemoteSha, "Updated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"))

    Write-Host ""
    Write-Host "===============================================================================" -ForegroundColor Cyan
    Write-Host "  [OK] SLiMECORE ADD-ON UPDATED TO LATEST VERSION ($ShortRemote)!" -ForegroundColor Green
    Write-Host "===============================================================================" -ForegroundColor Cyan
    Start-Sleep -Seconds 1
    exit 10
} catch {
    Write-Host "[ERROR] Update failed: $($_.Exception.Message)" -ForegroundColor Red
    if ($AutoStartup) { exit 0 } else { exit 1 }
} finally {
    if (Test-Path -LiteralPath $TempZip) { Remove-Item -LiteralPath $TempZip -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $TempDir) { Remove-Item -LiteralPath $TempDir -Recurse -Force -ErrorAction SilentlyContinue }
}
