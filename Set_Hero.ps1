# SLiMECORE Zero-Dependency Hero Selector
# Allows changing active hero without Python or external dependencies.

param (
    [string]$TargetHero = ""
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (Test-Path (Join-Path $ScriptDir "GASShooter")) {
    $GameRoot = $ScriptDir
} elseif (Test-Path (Join-Path $ScriptDir "SLIMECORE Playtest\GASShooter")) {
    $GameRoot = Join-Path $ScriptDir "SLIMECORE Playtest"
} else {
    $GameRoot = $ScriptDir
}

# Hero Definitions
$Heroes = @{
    "basil" = @{
        Key = "basil"
        Name = "Basil"
        Title = "Heavy Support / Tank"
        Asset = "/Game/Characters/Heroes/Basil/PawnData_Basil.PawnData_Basil"
        PawnClass = "/Game/Characters/Heroes/Basil/BP_Basil.BP_Basil_C"
        SiegeHex = "01000000000000002d0000000000000000000000"
    }
    "calico" = @{
        Key = "calico"
        Name = "Calico"
        Title = "Stealth Assassin / High Agility"
        Asset = "/Game/Characters/Heroes/Calico/PawnData_Calico.PawnData_Calico"
        PawnClass = "/Game/Characters/Heroes/Calico/BP_Calico.BP_Calico_C"
        SiegeHex = "02000000000000002e0000000000000000000000"
    }
    "knight" = @{
        Key = "knight"
        Name = "Claypool (Knight)"
        Title = "Melee Defender / Sword and Shield"
        Asset = "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight"
        PawnClass = "/Game/Characters/Heroes/Cilantro/BP_Knight.BP_Knight_C"
        SiegeHex = "03000000000000002f0000000000000000000000"
    }
    "claypool" = @{
        Key = "claypool"
        Name = "Claypool (Knight)"
        Title = "Melee Defender / Sword and Shield"
        Asset = "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight"
        PawnClass = "/Game/Characters/Heroes/Cilantro/BP_Knight.BP_Knight_C"
        SiegeHex = "03000000000000002f0000000000000000000000"
    }
    "cilantro" = @{
        Key = "cilantro"
        Name = "Claypool (Knight)"
        Title = "Melee Defender / Sword and Shield"
        Asset = "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight"
        PawnClass = "/Game/Characters/Heroes/Cilantro/BP_Knight.BP_Knight_C"
        SiegeHex = "03000000000000002f0000000000000000000000"
    }
    "scanner" = @{
        Key = "scanner"
        Name = "Scanner"
        Title = "Sniper / Tech Reconnaissance"
        Asset = "/Game/Characters/Heroes/Scanner/PawnData_Scanner.PawnData_Scanner"
        PawnClass = "/Game/Characters/Heroes/Scanner/BP_Scanner.BP_Scanner_C"
        SiegeHex = "0400000000000000300000000000000000000000"
    }
    "operator" = @{
        Key = "operator"
        Name = "Operator"
        Title = "Assault Specialist / Heavy Firepower"
        Asset = "/Game/Characters/Heroes/Operator/PawnData_Operator.PawnData_Operator"
        PawnClass = "/Game/Characters/Heroes/Operator/BP_Operator_Eh.BP_Operator_Eh_C"
        SiegeHex = "0400000000000000300000000000000000000000"
    }
    "fugu" = @{
        Key = "fugu"
        Name = "Fugu (Toxic)"
        Title = "Poison / Area Denial / Cloud Control"
        Asset = "/Game/Characters/Heroes/ToxicPersonality/PawnData_ToxicPersonality.PawnData_ToxicPersonality"
        PawnClass = "/Game/Characters/Heroes/ToxicPersonality/BP_Toxic.BP_Toxic_C"
        SiegeHex = "0500000000000000310000000000000000000000"
    }
    "toxic" = @{
        Key = "toxic"
        Name = "Fugu (Toxic)"
        Title = "Poison / Area Denial / Cloud Control"
        Asset = "/Game/Characters/Heroes/ToxicPersonality/PawnData_ToxicPersonality.PawnData_ToxicPersonality"
        PawnClass = "/Game/Characters/Heroes/ToxicPersonality/BP_Toxic.BP_Toxic_C"
        SiegeHex = "0500000000000000310000000000000000000000"
    }
    "hatch" = @{
        Key = "hatch"
        Name = "Hatch (Selector / Nova)"
        Title = "Tactical Utility / Energy Mage"
        Asset = "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector"
        PawnClass = "/Game/Characters/Heroes/Selector/BP_Selector.BP_Selector_C"
        SiegeHex = "0500000000000000310000000000000000000000"
    }
    "selector" = @{
        Key = "selector"
        Name = "Hatch (Selector / Nova)"
        Title = "Tactical Utility / Energy Mage"
        Asset = "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector"
        PawnClass = "/Game/Characters/Heroes/Selector/BP_Selector.BP_Selector_C"
        SiegeHex = "0500000000000000310000000000000000000000"
    }
    "nova" = @{
        Key = "nova"
        Name = "Hatch (Selector / Nova)"
        Title = "Tactical Utility / Energy Mage"
        Asset = "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector"
        PawnClass = "/Game/Characters/Heroes/Selector/BP_Selector.BP_Selector_C"
        SiegeHex = "0500000000000000310000000000000000000000"
    }
    "miku" = @{
        Key = "miku"
        Name = "Hatsune Miku"
        Title = "Nova Skin / Energy Mage"
        Asset = "/Game/Characters/Heroes/Glutton/PawnData_Glutton.PawnData_Glutton"
        PawnClass = "/Game/Characters/Heroes/Glutton/BP_Glutton.BP_Glutton_C"
        SiegeHex = "0500000000000000310000000000000000000000"
    }
    "arms" = @{
        Key = "arms"
        Name = "Arms"
        Title = "Heavy Brawler"
        Asset = "/Game/Characters/Heroes/Arms/PawnData_Arms.PawnData_Arms"
        PawnClass = "/Game/Characters/Heroes/Arms/BP_Arms_Eh.BP_Arms_Eh_C"
        SiegeHex = "01000000000000002d0000000000000000000000"
    }
    "pop" = @{
        Key = "pop"
        Name = "Pop (Buster)"
        Title = "Trapper / Demolition Expert"
        Asset = "/Game/Characters/Heroes/Buster/PawnData_Buster.PawnData_Buster"
        PawnClass = "/Game/Characters/Heroes/Buster/BP_Buster_Eh.BP_Buster_Eh_C"
        SiegeHex = "03000000000000002f0000000000000000000000"
    }
    "buster" = @{
        Key = "buster"
        Name = "Pop (Buster)"
        Title = "Trapper / Demolition Expert"
        Asset = "/Game/Characters/Heroes/Buster/PawnData_Buster.PawnData_Buster"
        PawnClass = "/Game/Characters/Heroes/Buster/BP_Buster_Eh.BP_Buster_Eh_C"
        SiegeHex = "03000000000000002f0000000000000000000000"
    }
    "anise" = @{
        Key = "anise"
        Name = "Anise (Vandal)"
        Title = "Vandal Striker"
        Asset = "/Game/Characters/Heroes/Anise/PawnData_Anise.PawnData_Anise"
        PawnClass = "/Game/Characters/Heroes/Anise/BP_Anise.BP_Anise_C"
        SiegeHex = "00000000000000002c0000000000000000000000"
    }
    "vandal" = @{
        Key = "vandal"
        Name = "Anise (Vandal)"
        Title = "Vandal Striker"
        Asset = "/Game/Characters/Heroes/Anise/PawnData_Anise.PawnData_Anise"
        PawnClass = "/Game/Characters/Heroes/Anise/BP_Anise.BP_Anise_C"
        SiegeHex = "00000000000000002c0000000000000000000000"
    }
    "hercule" = @{
        Key = "hercule"
        Name = "Hercule"
        Title = "Vandal Skin / Vandal Striker"
        Asset = "/Game/Characters/Heroes/Hercule/PawnData_Hercule.PawnData_Hercule"
        PawnClass = "/Game/Characters/Heroes/Hercule/BP_Hercule.BP_Hercule_C"
        SiegeHex = "00000000000000002c0000000000000000000000"
    }
    "perfectcell" = @{
        Key = "perfectcell"
        Name = "Perfect Cell"
        Title = "Momo Skin / Stealth Assassin"
        Asset = "/Game/Characters/Heroes/PerfectCell/PawnData_PerfectCell.PawnData_PerfectCell"
        PawnClass = "/Game/Characters/Heroes/PerfectCell/BP_PerfectCell.BP_PerfectCell_C"
        SiegeHex = "02000000000000002e0000000000000000000000"
    }
    "cell" = @{
        Key = "cell"
        Name = "Perfect Cell"
        Title = "Momo Skin / Stealth Assassin"
        Asset = "/Game/Characters/Heroes/PerfectCell/PawnData_PerfectCell.PawnData_PerfectCell"
        PawnClass = "/Game/Characters/Heroes/PerfectCell/BP_PerfectCell.BP_PerfectCell_C"
        SiegeHex = "02000000000000002e0000000000000000000000"
    }
    "rem" = @{
        Key = "rem"
        Name = "Rem"
        Title = "Momo Skin / Dream Familiar"
        Asset = "/Game/Characters/Heroes/Rem/PawnData_Rem.PawnData_Rem"
        PawnClass = "/Game/Characters/Heroes/Rem/BP_Rem.BP_Rem_C"
        SiegeHex = "02000000000000002e0000000000000000000000"
    }
    "juno" = @{
        Key = "juno"
        Name = "Juno"
        Title = "Fugu Skin / Slime Striker"
        Asset = "/Game/Characters/Heroes/Juno/PawnData_Juno.PawnData_Juno"
        PawnClass = "/Game/Characters/Heroes/Juno/BP_Juno.BP_Juno_C"
        SiegeHex = "0500000000000000310000000000000000000000"
    }
    "marker" = @{
        Key = "marker"
        Name = "Marker"
        Title = "Experimental"
        Asset = "/Game/Characters/Heroes/Marker/PawnData_Marker.PawnData_Marker"
        PawnClass = "/Game/Characters/Heroes/Marker/BP_Marker.BP_Marker_C"
        SiegeHex = "02000000000000002e0000000000000000000000"
    }
    "glutton" = @{
        Key = "glutton"
        Name = "Glutton"
        Title = "Experimental"
        Asset = "/Game/Characters/Heroes/Glutton/PawnData_Glutton.PawnData_Glutton"
        PawnClass = "/Game/Characters/Heroes/Glutton/BP_Glutton.BP_Glutton_C"
        SiegeHex = "01000000000000002d0000000000000000000000"
    }
}

function HexToBytes([string]$hex) {
    $bytes = New-Object byte[] ($hex.Length / 2)
    for ($i = 0; $i -lt $hex.Length; $i += 2) {
        $bytes[$i / 2] = [Convert]::ToByte($hex.Substring($i, 2), 16)
    }
    return $bytes
}

# Resolve Hero
$heroKey = $TargetHero.ToLower().Trim()
$selected = $null

if ($Heroes.ContainsKey($heroKey)) {
    $selected = $Heroes[$heroKey]
} else {
    foreach ($k in $Heroes.Keys) {
        if ($Heroes[$k].Name.ToLower().Contains($heroKey) -or $Heroes[$k].Title.ToLower().Contains($heroKey)) {
            $selected = $Heroes[$k]
            break
        }
    }
}

if (-not $selected) {
    Write-Host "[ERROR] Unknown hero: '$TargetHero'" -ForegroundColor Red
    Write-Host "Available: Basil, Calico, Claypool, Scanner, Operator, Fugu, Hatch, Miku, Arms, Pop, Anise, Hercule, PerfectCell, Rem, Juno" -ForegroundColor Yellow
    exit 1
}

$targetBytes = HexToBytes $selected.SiegeHex

# 1. Patch BP_GameMode_Siege.uexp
$siegePath = Join-Path $GameRoot "GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants\BP_GameMode_Siege.uexp"
if (Test-Path $siegePath) {
    try {
        $data = [System.IO.File]::ReadAllBytes($siegePath)
        
        $canonicalHexes = @(
            "0400000000000000300000000000000000000000", # Scanner
            "03000000000000002f0000000000000000000000", # Knight
            "00000000000000002c0000000000000000000000", # Anise
            "01000000000000002d0000000000000000000000", # Basil
            "02000000000000002e0000000000000000000000", # Calico
            "0500000000000000310000000000000000000000"  # Nova
        )
        $otherList = New-Object System.Collections.Generic.List[byte[]]
        foreach ($ch in $canonicalHexes) {
            $cb = HexToBytes $ch
            $same = $true
            for ($b = 0; $b -lt 20; $b++) {
                if ($cb[$b] -ne $targetBytes[$b]) { $same = $false; break }
            }
            if (-not $same) { $otherList.Add($cb) }
        }

        # Slot 0 = Player Team 1 (offset 0x182)
        [System.Array]::Copy($targetBytes, 0, $data, 0x182, 20)
        # Slots 1 & 2 = Team 1 bots
        if ($otherList.Count -gt 0) { [System.Array]::Copy($otherList[0], 0, $data, 0x182 + 20, 20) }
        if ($otherList.Count -gt 1) { [System.Array]::Copy($otherList[1], 0, $data, 0x182 + 40, 20) }
        # Slots 3 & 4 = Team 2 bots
        if ($otherList.Count -gt 2) { [System.Array]::Copy($otherList[2], 0, $data, 0x182 + 60, 20) }
        if ($otherList.Count -gt 3) { [System.Array]::Copy($otherList[3], 0, $data, 0x182 + 80, 20) }
        # Slot 5 = Player Team 2 / AI match (offset 0x1e6)
        [System.Array]::Copy($targetBytes, 0, $data, 0x182 + 100, 20)

        [System.IO.File]::WriteAllBytes($siegePath, $data)
        Write-Host "[HeroManager] Patched BP_GameMode_Siege.uexp slots 0 & 5 to $($selected.Name)" -ForegroundColor Green
    } catch {
        Write-Host "[HeroManager] Warning: Failed to patch BP_GameMode_Siege.uexp: $_" -ForegroundColor Yellow
    }
}

# 1b. Restore normal Play vs AI config (5 bots + 50s/10s timers) in case Spectator AI mode was used earlier
$modeVariantsDir = Join-Path $GameRoot "GASShooter\Content\Gameplay\Modes\MTRB\ModeVariants"
$addAiUexp = Join-Path $modeVariantsDir "BP_ModeComponent_AddAI.uexp"
$addAiBak = "$addAiUexp.bak"
try {
    if (Test-Path $addAiBak) {
        Copy-Item $addAiBak $addAiUexp -Force
    } elseif (Test-Path $addAiUexp) {
        $addAiBytes = [System.IO.File]::ReadAllBytes($addAiUexp)
        if ($addAiBytes.Length -ge 0xD3A -and $addAiBytes[0xD35] -eq 0x1D -and ($addAiBytes[0xD36] -eq 0x00 -or $addAiBytes[0xD36] -eq 0x01) -and $addAiBytes[0xD37] -eq 0x00 -and $addAiBytes[0xD38] -eq 0x00 -and $addAiBytes[0xD39] -eq 0x00) {
            if ($addAiBytes[0xD36] -ne 0x01) {
                $addAiBytes[0xD36] = 0x01
                [System.IO.File]::WriteAllBytes($addAiUexp, $addAiBytes)
            }
        }
    }
} catch {}

$siegeCfgUexp = Join-Path $modeVariantsDir "DA_SiegeConfig.uexp"
$siegeCfgBak = "$siegeCfgUexp.bak"
try {
    if (Test-Path $siegeCfgBak) {
        Copy-Item $siegeCfgBak $siegeCfgUexp -Force
    } elseif (Test-Path $siegeCfgUexp) {
        $cfgBytes = [System.IO.File]::ReadAllBytes($siegeCfgUexp)
        if ($cfgBytes.Length -ge 0x90) {
            [System.Array]::Copy([BitConverter]::GetBytes([float]50.0), 0, $cfgBytes, 0x72, 4)
            [System.Array]::Copy([BitConverter]::GetBytes([float]10.0), 0, $cfgBytes, 0x8C, 4)
            [System.IO.File]::WriteAllBytes($siegeCfgUexp, $cfgBytes)
        }
    }
} catch {}

# 2. Patch BP_GameMode.uexp spectator fix
$bpGameModePath = Join-Path $GameRoot "GASShooter\Content\Gameplay\Modes\BP_GameMode.uexp"
if (Test-Path $bpGameModePath) {
    try {
        $gmData = [System.IO.File]::ReadAllBytes($bpGameModePath)
        $specBytes = HexToBytes "f4ffffff"
        if ($gmData.Length -gt 0x2dc) {
            [System.Array]::Copy($specBytes, 0, $gmData, 0x2d8, 4)
            [System.IO.File]::WriteAllBytes($bpGameModePath, $gmData)
        }
    } catch {}
}

# 3. Patch GASShooterClient-Win64-Test.exe
$exePath = Join-Path $GameRoot "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe"
if (Test-Path $exePath) {
    try {
        $assetStr = $selected.Asset
        if ($assetStr.Length -gt 71 -and $assetStr.Contains(".")) {
            $assetStr = $assetStr.Split(".")[0]
        }
        $assetBytes = [System.Text.Encoding]::Unicode.GetBytes($assetStr + "`0")
        if ($assetBytes.Length -le 144) {
            $fs = [System.IO.File]::Open($exePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
            try {
                # Hook 1: Hero unlock at 0x61cb710 (mov al, 1; ret)
                $fs.Seek(0x61cb710, [System.IO.SeekOrigin]::Begin) | Out-Null
                $fs.Write((HexToBytes "b001c3"), 0, 3)

                # Hook 2: CanChangeClass at 0x61f23b0 (mov al, 1; ret)
                $fs.Seek(0x61f23b0, [System.IO.SeekOrigin]::Begin) | Out-Null
                $fs.Write((HexToBytes "b001c3"), 0, 3)

                # Hook 3: Default PawnData path at 0xa5a6020
                $fs.Seek(0xa5a6020, [System.IO.SeekOrigin]::Begin) | Out-Null
                $zeroes = New-Object byte[] 144
                $fs.Write($zeroes, 0, 144)
                $fs.Seek(0xa5a6020, [System.IO.SeekOrigin]::Begin) | Out-Null
                $fs.Write($assetBytes, 0, $assetBytes.Length)
                Write-Host "[HeroManager] Patched GASShooterClient binary DefaultPawnData to $assetStr" -ForegroundColor Green
            } finally {
                $fs.Close()
            }
        }
    } catch {
        Write-Host "[HeroManager] Warning: Failed to patch binary: $_" -ForegroundColor Yellow
    }
}

# 4. Patch DefaultGame.ini
$defaultGameIni = Join-Path $GameRoot "GASShooter\Config\DefaultGame.ini"
if (Test-Path $defaultGameIni) {
    try {
        $lines = [System.IO.File]::ReadAllLines($defaultGameIni)
        $foundData = $false
        $foundClass = $false
        $newLines = New-Object System.Collections.Generic.List[string]

        foreach ($line in $lines) {
            if ($line.Trim().StartsWith("DefaultPawnData=", [System.StringComparison]::OrdinalIgnoreCase)) {
                $newLines.Add("DefaultPawnData=$($selected.Asset)")
                $foundData = $true
            } elseif ($line.Trim().StartsWith("DefaultPawnClass=", [System.StringComparison]::OrdinalIgnoreCase)) {
                $newLines.Add("DefaultPawnClass=$($selected.PawnClass)")
                $foundClass = $true
            } else {
                $newLines.Add($line)
            }
        }
        if (-not $foundData) { $newLines.Add("DefaultPawnData=$($selected.Asset)") }
        if (-not $foundClass) {
            $newLines.Add("[/Script/Engine.GameModeBase]")
            $newLines.Add("DefaultPawnClass=$($selected.PawnClass)")
        }
        [System.IO.File]::WriteAllLines($defaultGameIni, $newLines.ToArray())
        Write-Host "[HeroManager] Updated DefaultGame.ini" -ForegroundColor Green
    } catch {
        Write-Host "[HeroManager] Warning: Failed to update DefaultGame.ini: $_" -ForegroundColor Yellow
    }
}

# 5. Save SelectedHero.txt
try {
    $saveDir = Join-Path $GameRoot "GASShooter\Saved\SaveGames"
    if (-not (Test-Path $saveDir)) { New-Item -ItemType Directory -Path $saveDir -Force | Out-Null }
    [System.IO.File]::WriteAllText((Join-Path $saveDir "SelectedHero.txt"), "$($selected.Name) ($($selected.Title))")
} catch {}

Write-Host ""
Write-Host "===============================================================================" -ForegroundColor Cyan
Write-Host "  ACTIVE HERO SUCCESSFULLY SET TO: $($selected.Name)" -ForegroundColor Green
Write-Host "  Role: $($selected.Title)" -ForegroundColor Gray
Write-Host "===============================================================================" -ForegroundColor Cyan
