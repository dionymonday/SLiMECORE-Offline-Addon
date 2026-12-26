# SLiMECORE Steam Offline Add-On — Zero-Dependency GitHub Auto-Updater
# Pulls latest updates directly from https://github.com/dionymonday/SLiMECORE-Offline-Addon
# Exit codes:
#   0  = Up to date (or offline / skipped cleanly)
#   10 = Update downloaded & installed successfully (caller .bat should restart itself)
#   1  = Error during manual update

param (
    [string]$TargetDir = "",
    [switch]$AutoStartup,
    [switch]$Force,
    [switch]$CheckOnly,
    [int]$CooldownMinutes = 1440
)

$ProgressPreference = 'SilentlyContinue'

# Guard against Windows cmd.exe trailing-backslash quote escaping (-TargetDir "C:\Path\" -AutoStartup)
if (-not [string]::IsNullOrWhiteSpace($TargetDir)) {
    if ($TargetDir -match '(?i)\s+-AutoStartup\b') { $AutoStartup = $true }
    if ($TargetDir -match '(?i)\s+-Force\b')       { $Force       = $true }
    if ($TargetDir -match '(?i)\s+-CheckOnly\b')   { $CheckOnly   = $true }
    $TargetDir = ($TargetDir -replace '\s+-(AutoStartup|Force|CheckOnly|CooldownMinutes)\b.*$', '')
    $TargetDir = $TargetDir.Replace('"', '').Trim().TrimEnd('\', '/')
}

$RepoOwner = "dionymonday"
$RepoName  = "SLiMECORE-Offline-Addon"
$Branch    = "main"

$ScriptDirInit = Split-Path -Parent $MyInvocation.MyCommand.Path
$SourceCfgPath = Join-Path $ScriptDirInit "update_source.json"
if (Test-Path -LiteralPath $SourceCfgPath) {
    try {
        $srcCfg = Get-Content -LiteralPath $SourceCfgPath -Raw | ConvertFrom-Json
        if ($srcCfg.repo_owner) { $RepoOwner = [string]$srcCfg.repo_owner }
        if ($srcCfg.repo_name)  { $RepoName  = [string]$srcCfg.repo_name }
        if ($srcCfg.branch)     { $Branch    = [string]$srcCfg.branch }
    } catch {}
}

$ApiUrl    = "https://api.github.com/repos/$RepoOwner/$RepoName/commits/$Branch"
$ZipUrl    = "https://github.com/$RepoOwner/$RepoName/archive/refs/heads/$Branch.zip"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Resolve game root directory
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AddonRoot = Split-Path -Parent $ScriptDir

if ([string]::IsNullOrWhiteSpace($TargetDir) -or (-not (Test-Path -LiteralPath $TargetDir))) {
    if (Test-Path -LiteralPath (Join-Path $AddonRoot "GASShooter")) {
        $TargetDir = $AddonRoot
    } elseif (Test-Path -LiteralPath (Join-Path $ScriptDir "GASShooter")) {
        $TargetDir = $ScriptDir
    } else {
        $TargetDir = $AddonRoot
    }
}
$resolvedTarget = Resolve-Path -LiteralPath $TargetDir -ErrorAction SilentlyContinue
if ($resolvedTarget) {
    $TargetDir = $resolvedTarget.Path.TrimEnd('\')
} else {
    $TargetDir = $AddonRoot.TrimEnd('\')
}

$SaveDir = Join-Path $TargetDir "GASShooter\Saved\SaveGames"
if (-not (Test-Path -LiteralPath $SaveDir)) {
    New-Item -ItemType Directory -Path $SaveDir -Force | Out-Null
}
$VersionFile  = Join-Path $SaveDir "addon_version.txt"
$HeroFile     = Join-Path $SaveDir "SelectedHero.txt"
$StateFile    = Join-Path $SaveDir "update_check_state.json"
$ManifestFile = Join-Path (Join-Path $TargetDir "SteamPatch") "addon_manifest.json"
if (-not (Test-Path -LiteralPath $ManifestFile)) {
    $altManifest = Join-Path $ScriptDir "addon_manifest.json"
    if (Test-Path -LiteralPath $altManifest) { $ManifestFile = $altManifest }
}

$TrackedRelFiles = @(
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

function Write-AddonManifest([string]$RootDir, [string]$OutPath, [string]$Sha, [string]$BuildUtcIso) {
    try {
        $entries = [ordered]@{}
        foreach ($rel in $TrackedRelFiles) {
            $fp = Join-Path $RootDir $rel
            if (Test-Path -LiteralPath $fp) {
                $item = Get-Item -LiteralPath $fp
                $hash = (Get-FileHash -LiteralPath $fp -Algorithm SHA256).Hash.ToLowerInvariant()
                $entries[$rel] = [ordered]@{ sha256 = $hash; size = [int64]$item.Length }
            }
        }
        $manifestObj = [ordered]@{
            schema_version = 1
            commit_sha     = $Sha
            build_utc      = $BuildUtcIso
            generated_utc  = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
            files          = $entries
        }
        $outDir = Split-Path -Parent $OutPath
        if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($OutPath, ($manifestObj | ConvertTo-Json -Depth 5), $utf8NoBom)
    } catch {}
}

function Test-LocalManifest([string]$RootDir, [string]$InPath) {
    if (-not (Test-Path -LiteralPath $InPath)) { return @{ Exists = $false; Intact = $false; Sha = ""; BuildUtc = [DateTime]::MinValue } }
    try {
        $m = Get-Content -LiteralPath $InPath -Raw | ConvertFrom-Json
        $mSha = if ($m.commit_sha) { [string]$m.commit_sha.Trim() } else { "" }
        $mDt  = [DateTime]::MinValue
        if ($m.build_utc) {
            [void][DateTime]::TryParse([string]$m.build_utc, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$mDt)
        }
        $intact = $true
        if ($m.files) {
            foreach ($prop in $m.files.PSObject.Properties) {
                $fp = Join-Path $RootDir $prop.Name
                if (-not (Test-Path -LiteralPath $fp)) { $intact = $false; break }
                $curHash = (Get-FileHash -LiteralPath $fp -Algorithm SHA256).Hash.ToLowerInvariant()
                if ($curHash -ne ([string]$prop.Value.sha256).ToLowerInvariant()) { $intact = $false; break }
            }
        } else {
            $intact = $false
        }
        return @{ Exists = $true; Intact = $intact; Sha = $mSha; BuildUtc = $mDt }
    } catch {
        return @{ Exists = $true; Intact = $false; Sha = ""; BuildUtc = [DateTime]::MinValue }
    }
}

function Get-GitBlobSha1([string]$FilePath) {
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    $header = [System.Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)`0")
    $combined = New-Object byte[] ($header.Length + $bytes.Length)
    [System.Buffer]::BlockCopy($header, 0, $combined, 0, $header.Length)
    [System.Buffer]::BlockCopy($bytes, 0, $combined, $header.Length, $bytes.Length)
    $sha1 = [System.Security.Cryptography.SHA1]::Create()
    try {
        return ([System.BitConverter]::ToString($sha1.ComputeHash($combined)).Replace("-", "").ToLowerInvariant())
    } finally {
        $sha1.Dispose()
    }
}

function Save-CheckState([string]$Sha, [string]$Reason) {
    try {
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $obj = [ordered]@{
            checked_utc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
            local_sha   = $Sha
            status      = $Reason
        }
        [System.IO.File]::WriteAllText($StateFile, ($obj | ConvertTo-Json), $utf8NoBom)
    } catch {}
}

$ManifestStatus = Test-LocalManifest -RootDir $TargetDir -InPath $ManifestFile

$LocalSha = ""
$LocalBuildUtc = [DateTime]::MinValue
if (Test-Path -LiteralPath $VersionFile) {
    $verLines = @(Get-Content -LiteralPath $VersionFile -ErrorAction SilentlyContinue)
    if ($verLines.Count -ge 1 -and $verLines[0]) { $LocalSha = $verLines[0].Trim() }
    foreach ($vl in $verLines) {
        if ($vl -match '^BuildUtc:\s*(.+)$') {
            $parsedDt = [DateTime]::MinValue
            if ([DateTime]::TryParse($matches[1].Trim(), [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$parsedDt)) {
                $LocalBuildUtc = $parsedDt
            }
        }
    }
}

# Recover version metadata from verified local manifest if addon_version.txt was missing on a fresh 2nd-PC copy
if ([string]::IsNullOrWhiteSpace($LocalSha) -and $ManifestStatus.Intact -and (-not [string]::IsNullOrWhiteSpace($ManifestStatus.Sha))) {
    $LocalSha = $ManifestStatus.Sha
}
if (($LocalBuildUtc -eq [DateTime]::MinValue) -and $ManifestStatus.Intact -and ($ManifestStatus.BuildUtc -gt [DateTime]::MinValue)) {
    $LocalBuildUtc = $ManifestStatus.BuildUtc
}

# Fast startup skip-if-recently-verified when local manifest hashes are 100% intact
if ($AutoStartup -and (-not $Force) -and $ManifestStatus.Intact -and ($CooldownMinutes -gt 0) -and (Test-Path -LiteralPath $StateFile)) {
    try {
        $st = Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json
        $lastDt = [DateTime]::MinValue
        if ($st.checked_utc -and [DateTime]::TryParse([string]$st.checked_utc, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$lastDt)) {
            $ageMin = ((Get-Date).ToUniversalTime() - $lastDt).TotalMinutes
            if (($ageMin -ge 0) -and ($ageMin -lt $CooldownMinutes)) {
                exit 0
            }
        }
    } catch {}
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

$RemoteCommitUtc = [DateTime]::MinValue
if ($CommitInfo.commit -and $CommitInfo.commit.committer -and $CommitInfo.commit.committer.date) {
    [void][DateTime]::TryParse([string]$CommitInfo.commit.committer.date, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$RemoteCommitUtc)
}

# Up-to-date check + Local Manifest Hash Verification + Downgrade protection (never download if already current!)
if (-not $Force) {
    $shaMatches = $false
    if ((-not [string]::IsNullOrWhiteSpace($LocalSha)) -and (-not [string]::IsNullOrWhiteSpace($RemoteSha))) {
        if ($LocalSha.Equals($RemoteSha, [System.StringComparison]::OrdinalIgnoreCase)) {
            $shaMatches = $true
        } elseif (($LocalSha.Length -ge 7) -and $RemoteSha.StartsWith($LocalSha, [System.StringComparison]::OrdinalIgnoreCase)) {
            $shaMatches = $true
        } elseif (($RemoteSha.Length -ge 7) -and $LocalSha.StartsWith($RemoteSha, [System.StringComparison]::OrdinalIgnoreCase)) {
            $shaMatches = $true
        }
    }

    $manifestOkOrAbsent = ((-not $ManifestStatus.Exists) -or $ManifestStatus.Intact)

    if ($shaMatches -and $manifestOkOrAbsent) {
        if (-not $ManifestStatus.Exists) {
            $isoNow = if ($RemoteCommitUtc -gt [DateTime]::MinValue) { $RemoteCommitUtc.ToString("yyyy-MM-ddTHH:mm:ssZ") } else { (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ") }
            Write-AddonManifest -RootDir $TargetDir -OutPath (Join-Path (Join-Path $TargetDir "SteamPatch") "addon_manifest.json") -Sha $RemoteSha -BuildUtcIso $isoNow
        }
        Save-CheckState -Sha $RemoteSha -Reason "up_to_date_sha"
        if (-not $AutoStartup) {
            Write-Host "[Smart-Updater] Already up to date ($ShortRemote, local hashes verified) — skipping download." -ForegroundColor Green
        }
        exit 0
    }

    if ($manifestOkOrAbsent -and ($LocalBuildUtc -gt [DateTime]::MinValue) -and ($RemoteCommitUtc -gt [DateTime]::MinValue) -and ($RemoteCommitUtc -le $LocalBuildUtc)) {
        $ShortLocal = if ($LocalSha.Length -ge 7) { $LocalSha.Substring(0, 7) } else { "local" }
        if (-not $ManifestStatus.Exists) {
            Write-AddonManifest -RootDir $TargetDir -OutPath (Join-Path (Join-Path $TargetDir "SteamPatch") "addon_manifest.json") -Sha $(if ($LocalSha) { $LocalSha } else { $RemoteSha }) -BuildUtcIso $LocalBuildUtc.ToString("yyyy-MM-ddTHH:mm:ssZ")
        }
        Save-CheckState -Sha $(if ($LocalSha) { $LocalSha } else { $RemoteSha }) -Reason "local_newer_or_equal"
        if (-not $AutoStartup) {
            Write-Host "[Smart-Updater] Local build ($ShortLocal) is current/newer than GitHub ($ShortRemote) — skipping download." -ForegroundColor Green
        }
        exit 0
    }

    # Pre-download Git Tree Blob Hash check: if addon_version.txt was missing, check remote file hashes BEFORE downloading any ZIP
    if ($CommitInfo.commit -and $CommitInfo.commit.tree -and $CommitInfo.commit.tree.url) {
        try {
            $treeResp = Invoke-RestMethod -Uri "$($CommitInfo.commit.tree.url)?recursive=1" -Headers @{ "User-Agent" = "SLiMECORE-Offline-Updater" } -TimeoutSec $TimeoutSec -ErrorAction Stop
            if ($treeResp -and $treeResp.tree) {
                $remoteBlobs = @{}
                foreach ($node in $treeResp.tree) {
                    if ($node.type -eq "blob" -and $node.path -and $node.sha) {
                        $remoteBlobs[([string]$node.path).Replace("/", "\")] = ([string]$node.sha).ToLowerInvariant()
                    }
                }
                $compared = 0
                $allTreeMatch = $true
                foreach ($rel in $TrackedRelFiles) {
                    if ($remoteBlobs.ContainsKey($rel)) {
                        $fp = Join-Path $TargetDir $rel
                        if (-not (Test-Path -LiteralPath $fp)) { $allTreeMatch = $false; break }
                        $compared++
                        if ((Get-GitBlobSha1 -FilePath $fp) -ne $remoteBlobs[$rel]) { $allTreeMatch = $false; break }
                    }
                }
                if (($compared -ge 3) -and $allTreeMatch) {
                    $recUtc = if ($RemoteCommitUtc -gt [DateTime]::MinValue) { $RemoteCommitUtc.ToString("yyyy-MM-ddTHH:mm:ssZ") } else { (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ") }
                    [System.IO.File]::WriteAllLines($VersionFile, @($RemoteSha, "BuildUtc: $recUtc", "Updated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"))
                    Write-AddonManifest -RootDir $TargetDir -OutPath (Join-Path (Join-Path $TargetDir "SteamPatch") "addon_manifest.json") -Sha $RemoteSha -BuildUtcIso $recUtc
                    Save-CheckState -Sha $RemoteSha -Reason "up_to_date_tree_hashes"
                    if (-not $AutoStartup) {
                        Write-Host "[Smart-Updater] Local file hashes already match GitHub ($ShortRemote) — skipping download." -ForegroundColor Green
                    }
                    exit 0
                }
            }
        } catch {}
    }
}

if ($CheckOnly) {
    Write-Host "[Smart-Updater] Update available ($ShortRemote) — download skipped (-CheckOnly)." -ForegroundColor Yellow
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

    # Stop running SLiMECORE game/helper executables & Python/PS P2P sidecars so Windows doesn't lock files
    Write-Host "[3/4] Stopping background helper processes & applying updated files..." -ForegroundColor Cyan
    foreach ($procName in @("GASShooterClient-Win64-Test", "SLiMECORE_Backend", "SLiMECORE_SyncBridge", "SLiMECORE_RelayServer", "CorehunterStudio", "SlimeCore")) {
        Stop-Process -Name $procName -Force -ErrorAction SilentlyContinue
    }
    try {
        Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -match 'mock_accelbyte\.py|SLiMECORE_P2P_Bridge\.(py|ps1)' } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    } catch {}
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

    # Record installed commit SHA + BuildUtc timestamp + verified local SHA-256 manifest (never touches Downloads)
    $recordedUtc = if ($RemoteCommitUtc -gt [DateTime]::MinValue) { $RemoteCommitUtc.ToString("yyyy-MM-ddTHH:mm:ssZ") } else { (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ") }
    [System.IO.File]::WriteAllLines($VersionFile, @(
        $RemoteSha,
        "BuildUtc: $recordedUtc",
        "Updated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    ))
    Write-AddonManifest -RootDir $TargetDir -OutPath (Join-Path (Join-Path $TargetDir "SteamPatch") "addon_manifest.json") -Sha $RemoteSha -BuildUtcIso $recordedUtc
    Save-CheckState -Sha $RemoteSha -Reason "updated"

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
