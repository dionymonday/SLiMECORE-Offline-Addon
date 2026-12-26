# SLiMECORE_P2P_Native.ps1
# Zero-Dependency Windows Forms P2P Launcher for Steam players without Python installed.
# Prompts for Display Name (saved), Role (Host/Join), Host Target (AUTO or IP:7779), and Room Code (SLIMECITY),
# includes 1-click GitHub Auto-Update check, and launches directly into Main Menu.

param(
    [string]$GameRoot = "",
    [switch]$DryRun,
    [string]$Hero = "",
    [string]$Name = "",
    [string]$Mode = "",
    [string]$Role = "",
    [string]$Room = "",
    [string]$Target = ""
)

$ErrorActionPreference = "Continue"
$ProgressPreference = 'SilentlyContinue'
if (-not [string]::IsNullOrWhiteSpace($GameRoot)) {
    if ($GameRoot -match '(?i)\s+-DryRun\b') { $DryRun = $true }
    $GameRoot = ($GameRoot -replace '\s+-(DryRun|Hero|Name|Mode|Role|Room|Target)\b.*$', '')
    $GameRoot = $GameRoot.Replace('"', '').Trim().TrimEnd('\', '/')
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AddonRoot = Split-Path -Parent $ScriptDir

if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    if (Test-Path (Join-Path $AddonRoot "GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe")) {
        $GameRoot = $AddonRoot
    } elseif (Test-Path (Join-Path $AddonRoot "SLIMECORE Playtest\GASShooter\Binaries\Win64\GASShooterClient-Win64-Test.exe")) {
        $GameRoot = Join-Path $AddonRoot "SLIMECORE Playtest"
    } else {
        $GameRoot = $AddonRoot
    }
}
$GameRoot = $GameRoot.TrimEnd('\')

$BinDir       = Join-Path $GameRoot "GASShooter\Binaries\Win64"
$ExePath      = Join-Path $BinDir "GASShooterClient-Win64-Test.exe"
$ConfigPath   = Join-Path $GameRoot "GASShooter\Config\DefaultEngine.ini"
$SaveGamesDir = Join-Path $GameRoot "GASShooter\Saved\SaveGames"
$SyncDir      = Join-Path $GameRoot "GASShooter\Saved\OnlineSync"
$ProfilePath  = Join-Path $SaveGamesDir "p2p_profile.json"
$NamePath     = Join-Path $SaveGamesDir "PlayerName.txt"
$HeroTxtPath  = Join-Path $SaveGamesDir "SelectedHero.txt"
$SessionJson  = Join-Path $SaveGamesDir "last_launch_session.json"
$SessionMd    = Join-Path $SaveGamesDir "last_session_checkpoint.md"
$VerPath      = Join-Path $SaveGamesDir "addon_version.txt"
$SetHeroPs1   = Join-Path $GameRoot "Set_Hero.ps1"
$BackendExe   = Join-Path $GameRoot "SLiMECORE_Backend.exe"
$BridgePs1    = Join-Path $ScriptDir "SLiMECORE_P2P_Bridge.ps1"
$UpdaterPs1   = Join-Path $ScriptDir "Update_SLiMECORE_Addon.ps1"

function Get-CharacterRoster {
    $fallback = @(
        @{ Key="Basil";       Name="Basil";                   Title="Heavy Support / Tank" },
        @{ Key="Calico";      Name="Calico";                  Title="Stealth Assassin / High Agility" },
        @{ Key="Claypool";    Name="Claypool (Knight)";       Title="Melee Defender / Sword and Shield" },
        @{ Key="Scanner";     Name="Scanner";                 Title="Sniper / Tech Reconnaissance" },
        @{ Key="Operator";    Name="Operator";                Title="Assault Specialist / Heavy Firepower" },
        @{ Key="Fugu";        Name="Fugu (Toxic)";            Title="Poison / Area Denial / Cloud Control" },
        @{ Key="Hatch";       Name="Hatch (Selector / Nova)"; Title="Tactical Utility / Energy Mage" },
        @{ Key="Arms";        Name="Arms";                    Title="Heavy Brawler" },
        @{ Key="Pop";         Name="Pop (Buster)";            Title="Trapper / Demolition Expert" },
        @{ Key="Anise";       Name="Anise (Vandal)";          Title="Vandal Striker" },
        @{ Key="Miku";        Name="Hatsune Miku";            Title="Nova Skin / Energy Mage" },
        @{ Key="KaiKat";      Name="KaiKat";                  Title="Vandal Skin / Vandal Striker" },
        @{ Key="Hercule";     Name="Hercule";                 Title="Vandal Skin / Vandal Striker" },
        @{ Key="PerfectCell"; Name="Perfect Cell";            Title="Momo Skin / Stealth Assassin" },
        @{ Key="Rem";         Name="Rem";                     Title="Momo Skin / Dream Familiar" },
        @{ Key="Juno";        Name="Juno";                    Title="Fugu Skin / Slime Striker" },
        @{ Key="Marker";      Name="Marker";                  Title="Experimental" },
        @{ Key="Glutton";     Name="Glutton";                 Title="Experimental" }
    )
    $canonMap = @{}
    foreach ($f in $fallback) { $canonMap[$f.Key.ToLowerInvariant()] = $f.Key }

    if (Test-Path -LiteralPath $SetHeroPs1) {
        try {
            $raw = Get-Content -LiteralPath $SetHeroPs1 -Raw -ErrorAction Stop
            $rx  = [regex]::Matches($raw, '"([A-Za-z0-9_]+)"\s*=\s*@\{([^}]*)\}')
            $seenNames = @{}
            $list = New-Object System.Collections.Generic.List[object]
            foreach ($m in $rx) {
                $rk = $m.Groups[1].Value.Trim()
                $bd = $m.Groups[2].Value
                $nm = [regex]::Match($bd, 'Name\s*=\s*"([^"]+)"')
                $tt = [regex]::Match($bd, 'Title\s*=\s*"([^"]+)"')
                if (-not $nm.Success) { continue }
                $dName  = $nm.Groups[1].Value.Trim()
                $dTitle = if ($tt.Success) { $tt.Groups[1].Value.Trim() } else { "Playable Hero" }
                $nLow   = $dName.ToLowerInvariant()
                $cKey   = if ($canonMap.ContainsKey($rk.ToLowerInvariant())) { $canonMap[$rk.ToLowerInvariant()] } else { $rk.Substring(0,1).ToUpper() + $rk.Substring(1) }
                if (-not $seenNames.ContainsKey($nLow)) {
                    $obj = @{ Key = $cKey; Name = $dName; Title = $dTitle }
                    $seenNames[$nLow] = $obj
                    $list.Add($obj)
                } elseif ($canonMap.ContainsKey($rk.ToLowerInvariant())) {
                    $seenNames[$nLow].Key = $canonMap[$rk.ToLowerInvariant()]
                }
            }
            if ($list.Count -gt 0) { return $list.ToArray() }
        } catch {}
    }
    return $fallback
}

$Roster = Get-CharacterRoster
function Resolve-HeroKey([string]$Query) {
    if (-not [string]::IsNullOrWhiteSpace($Query)) {
        $q = $Query.Trim().ToLowerInvariant()
        $qh = (($q -split '—')[0] -split '\(')[0].Trim()
        foreach ($r in $Roster) {
            $rk = $r.Key.ToLowerInvariant()
            $rn = $r.Name.ToLowerInvariant()
            $rnh = ($rn -split '\(')[0].Trim()
            if (($q -eq $rk) -or ($q -eq $rn) -or ($qh -eq $rk) -or ($qh -eq $rnh)) { return $r.Key }
        }
    }
    if (Test-Path -LiteralPath $HeroTxtPath) {
        $savedH = (Get-Content -LiteralPath $HeroTxtPath -TotalCount 1 -ErrorAction SilentlyContinue)
        if ($savedH) {
            $sh = (($savedH -split '\(')[0]).Trim().ToLowerInvariant()
            foreach ($r in $Roster) {
                if (($sh -eq $r.Key.ToLowerInvariant()) -or ($sh -eq (($r.Name -split '\(')[0]).Trim().ToLowerInvariant())) { return $r.Key }
            }
        }
    }
    return $Roster[0].Key
}

New-Item -ItemType Directory -Path $SaveGamesDir -Force | Out-Null
New-Item -ItemType Directory -Path $SyncDir -Force | Out-Null

function Sanitize-DisplayName([string]$Raw) {
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "CoreHunter" }
    $c = ($Raw -replace '[^A-Za-z0-9 _.\-]', '').Trim()
    $c = ($c -replace '\s+', ' ')
    if ($c.Length -gt 20) { $c = $c.Substring(0, 20).Trim() }
    return $(if ($c) { $c } else { "CoreHunter" })
}

function Normalize-RoomCode([string]$Raw) {
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "SLIMECITY" }
    $c = ($Raw.Trim() -replace '[^A-Za-z0-9_\-]', '').ToUpperInvariant()
    if ($c.Length -gt 32) { $c = $c.Substring(0, 32) }
    return $(if ($c) { $c } else { "SLIMECITY" })
}

function Sanitize-Target([string]$Raw) {
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "AUTO" }
    $c = ($Raw.Trim() -replace '[^A-Za-z0-9_.\-:#]', '')
    if ((-not $c) -or $c.ToUpperInvariant() -eq "AUTO") { return "AUTO" }
    return $c
}

function Get-LocalLanIp {
    try {
        $u = New-Object System.Net.Sockets.UdpClient
        $u.Connect("8.8.8.8", 80)
        $ip = $u.Client.LocalEndPoint.Address.IPAddressToString
        $u.Close()
        return $ip
    } catch { return "127.0.0.1" }
}

function Get-InstalledBuildTag {
    if (Test-Path -LiteralPath $VerPath) {
        $sha = (Get-Content -LiteralPath $VerPath -TotalCount 1 -ErrorAction SilentlyContinue)
        if ($sha -and $sha.Trim().Length -ge 7) { return $sha.Trim().Substring(0, 7) }
    }
    return "local"
}

$DefaultName = $env:USERNAME
if (Test-Path -LiteralPath $NamePath) {
    $n = (Get-Content -LiteralPath $NamePath -TotalCount 1 -ErrorAction SilentlyContinue)
    if ($n -and $n.Trim()) { $DefaultName = $n.Trim() }
}

$CurMachine = ([string]$env:COMPUTERNAME).Trim().ToUpperInvariant()
$Profile = @{
    machine_id   = $CurMachine
    character    = Resolve-HeroKey ""
    display_name = Sanitize-DisplayName $DefaultName
    mode         = "online"
    peer_id      = [Guid]::NewGuid().ToString("N").Substring(0, 10)
    role         = "host"
    host_target  = "AUTO"
    room_code    = "SLIMECITY"
    windowed     = $true
    resolution   = "1920x1080"
}

if (Test-Path -LiteralPath $ProfilePath) {
    try {
        $j = Get-Content -LiteralPath $ProfilePath -Raw | ConvertFrom-Json
        $savedMachine = if ($j.machine_id) { ([string]$j.machine_id).Trim().ToUpperInvariant() } else { "" }
        $sameMachine  = ($savedMachine -and ($savedMachine -eq $CurMachine))
        if ($j.character) { $Profile.character = Resolve-HeroKey ([string]$j.character) }
        if ($j.mode -in @("online", "offline")) { $Profile.mode = [string]$j.mode }
        if ($j.room_code) { $Profile.room_code = Normalize-RoomCode $j.room_code }
        if ($null -ne $j.windowed) { $Profile.windowed = [bool]$j.windowed }
        if ($j.resolution) { $Profile.resolution = [string]$j.resolution }
        if ($sameMachine) {
            if ($j.display_name) { $Profile.display_name = Sanitize-DisplayName $j.display_name }
            if ($j.peer_id -and $j.peer_id.Length -ge 10) { $Profile.peer_id = ($j.peer_id -replace '[^0-9a-fA-F]','').ToLower().Substring(0, 10) }
            if ($j.role -in @("host", "join")) { $Profile.role = $j.role }
            if ($j.host_target) { $Profile.host_target = Sanitize-Target $j.host_target }
        } else {
            # Folder was copied onto a second PC -> mint brand-new peerId & default to JOIN
            $Profile.display_name = Sanitize-DisplayName $env:USERNAME
            $Profile.peer_id      = [Guid]::NewGuid().ToString("N").Substring(0, 10)
            $Profile.role         = "join"
            $Profile.host_target  = "AUTO"
        }
    } catch {}
}

if ($Hero)   { $Profile.character    = Resolve-HeroKey $Hero }
if ($Name)   { $Profile.display_name = Sanitize-DisplayName $Name }
if ($Mode -in @("online","offline","ONLINE","OFFLINE")) { $Profile.mode = $Mode.ToLowerInvariant() }
if ($Role -in @("host","join","HOST","JOIN"))           { $Profile.role = $Role.ToLowerInvariant() }
if ($Room)   { $Profile.room_code    = Normalize-RoomCode $Room }
if ($Target) { $Profile.host_target  = Sanitize-Target $Target }

if ($DryRun) {
    $out = [ordered]@{
        mode         = $Profile.mode
        character    = $Profile.character
        display_name = $Profile.display_name
        role         = $(if ($Profile.mode -eq "online") { $Profile.role } else { "offline_solo" })
        room_code    = $(if ($Profile.mode -eq "online") { $Profile.room_code } else { "OFFLINE" })
        host_target  = $(if ($Profile.mode -eq "online") { $Profile.host_target } else { "LOCAL_ONLY" })
    }
    Write-Output ($out | ConvertTo-Json)
    exit 0
}

$LocalIp  = Get-LocalLanIp
$BuildTag = Get-InstalledBuildTag
$PeerTag  = $Profile.peer_id.Substring(0, 4).ToUpper()

$BgDark   = [System.Drawing.Color]::FromArgb(11, 15, 20)
$CardDark = [System.Drawing.Color]::FromArgb(21, 28, 36)
$InputBg  = [System.Drawing.Color]::FromArgb(13, 17, 23)
$Green    = [System.Drawing.Color]::FromArgb(0, 255, 157)
$Cyan     = [System.Drawing.Color]::FromArgb(0, 210, 255)
$TextCol  = [System.Drawing.Color]::FromArgb(230, 241, 255)
$MutedCol = [System.Drawing.Color]::FromArgb(136, 146, 176)

$Amber    = [System.Drawing.Color]::FromArgb(255, 184, 77)

$Form = New-Object System.Windows.Forms.Form
$Form.Text = "SLiMECORE — Branded P2P & Offline Launcher (Build: $BuildTag)"
$Form.Size = New-Object System.Drawing.Size(660, 650)
$Form.StartPosition = "CenterScreen"
$Form.FormBorderStyle = "FixedSingle"
$Form.MaximizeBox = $false
$Form.BackColor = $BgDark
$Form.ForeColor = $TextCol

$LblTitle = New-Object System.Windows.Forms.Label
$LblTitle.Text = "SLiMECORE P2P"
$LblTitle.Font = New-Object System.Drawing.Font("Impact", 22)
$LblTitle.ForeColor = $Green
$LblTitle.Location = New-Object System.Drawing.Point(20, 10)
$LblTitle.AutoSize = $true
$Form.Controls.Add($LblTitle)

$LblSub = New-Object System.Windows.Forms.Label
$LblSub.Text = "Endpoint: ${LocalIp}:7779  |  Peer ID: #$PeerTag  |  Roster: $($Roster.Count) Heroes  |  Build: $BuildTag"
$LblSub.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$LblSub.ForeColor = $Cyan
$LblSub.Location = New-Object System.Drawing.Point(22, 48)
$LblSub.AutoSize = $true
$Form.Controls.Add($LblSub)

# STEP 1 (Very Top): Character Select
$LblHero = New-Object System.Windows.Forms.Label
$LblHero.Text = "STEP 1. SELECT CHARACTER ($($Roster.Count) AVAILABLE IN ROSTER)"
$LblHero.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$LblHero.ForeColor = $Green
$LblHero.Location = New-Object System.Drawing.Point(22, 78)
$LblHero.AutoSize = $true
$Form.Controls.Add($LblHero)

$CmbHero = New-Object System.Windows.Forms.ComboBox
$CmbHero.DropDownStyle = "DropDownList"
$CmbHero.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$CmbHero.BackColor = $InputBg
$CmbHero.ForeColor = $Green
$CmbHero.Location = New-Object System.Drawing.Point(22, 100)
$CmbHero.Size = New-Object System.Drawing.Size(596, 28)
$LabelToKey = @{}
$SelectedHeroIdx = 0
for ($i = 0; $i -lt $Roster.Count; $i++) {
    $r = $Roster[$i]
    $lbl = "$($r.Name)  —  $($r.Title)"
    [void]$CmbHero.Items.Add($lbl)
    $LabelToKey[$lbl] = $r.Key
    if ($r.Key.ToLowerInvariant() -eq $Profile.character.ToLowerInvariant()) { $SelectedHeroIdx = $i }
}
$CmbHero.SelectedIndex = $SelectedHeroIdx
$Form.Controls.Add($CmbHero)

# STEP 2: Player Nickname
$Lbl1 = New-Object System.Windows.Forms.Label
$Lbl1.Text = "STEP 2. PLAYER NICKNAME (Validated & Persisted • Never Blank • Collision-Safe #TAG)"
$Lbl1.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$Lbl1.ForeColor = $Green
$Lbl1.Location = New-Object System.Drawing.Point(22, 138)
$Lbl1.AutoSize = $true
$Form.Controls.Add($Lbl1)

$TxtName = New-Object System.Windows.Forms.TextBox
$TxtName.Text = $Profile.display_name
$TxtName.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$TxtName.BackColor = $InputBg
$TxtName.ForeColor = $TextCol
$TxtName.Location = New-Object System.Drawing.Point(22, 160)
$TxtName.Size = New-Object System.Drawing.Size(596, 28)
$Form.Controls.Add($TxtName)

# STEP 3: Explicit Online vs Offline Mode Selector
$LblMode = New-Object System.Windows.Forms.Label
$LblMode.Text = "STEP 3. NETWORK MODE (ONLINE P2P vs. OFFLINE SOLO)"
$LblMode.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$LblMode.ForeColor = $Green
$LblMode.Location = New-Object System.Drawing.Point(22, 198)
$LblMode.AutoSize = $true
$Form.Controls.Add($LblMode)

$PnlMode = New-Object System.Windows.Forms.Panel
$PnlMode.Location = New-Object System.Drawing.Point(22, 218)
$PnlMode.Size = New-Object System.Drawing.Size(596, 28)
$Form.Controls.Add($PnlMode)

$RbOnline = New-Object System.Windows.Forms.RadioButton
$RbOnline.Text = "ONLINE P2P (Room Code / LAN / MQTT)"
$RbOnline.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$RbOnline.ForeColor = $Green
$RbOnline.Location = New-Object System.Drawing.Point(4, 3)
$RbOnline.Size = New-Object System.Drawing.Size(295, 22)
$RbOnline.Checked = ($Profile.mode -ne "offline")
$PnlMode.Controls.Add($RbOnline)

$RbOffline = New-Object System.Windows.Forms.RadioButton
$RbOffline.Text = "OFFLINE (Solo / Bots — Zero Network)"
$RbOffline.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$RbOffline.ForeColor = $Amber
$RbOffline.Location = New-Object System.Drawing.Point(305, 3)
$RbOffline.Size = New-Object System.Drawing.Size(285, 22)
$RbOffline.Checked = ($Profile.mode -eq "offline")
$PnlMode.Controls.Add($RbOffline)

# Online Sub-Controls (Role + Target + Room Code)
$PnlRole = New-Object System.Windows.Forms.Panel
$PnlRole.Location = New-Object System.Drawing.Point(22, 250)
$PnlRole.Size = New-Object System.Drawing.Size(596, 48)
$Form.Controls.Add($PnlRole)

$RbHost = New-Object System.Windows.Forms.RadioButton
$RbHost.Text = "HOST Match (Configure Map & Teams in Main Menu Custom Lobby)"
$RbHost.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$RbHost.Location = New-Object System.Drawing.Point(4, 2)
$RbHost.Size = New-Object System.Drawing.Size(580, 22)
$RbHost.Checked = ($Profile.role -eq "host")
$PnlRole.Controls.Add($RbHost)

$RbJoin = New-Object System.Windows.Forms.RadioButton
$RbJoin.Text = "JOIN Match (Connect to Host in Main Menu & Auto-Follow Match Start)"
$RbJoin.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$RbJoin.Location = New-Object System.Drawing.Point(4, 24)
$RbJoin.Size = New-Object System.Drawing.Size(580, 22)
$RbJoin.Checked = ($Profile.role -eq "join")
$PnlRole.Controls.Add($RbJoin)

$Lbl3 = New-Object System.Windows.Forms.Label
$Lbl3.Text = "ONLINE HOST TARGET (AUTO = Zero-IP LAN + MQTT Room Relay, or HostIP:7779)"
$Lbl3.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$Lbl3.ForeColor = $Cyan
$Lbl3.Location = New-Object System.Drawing.Point(22, 304)
$Lbl3.AutoSize = $true
$Form.Controls.Add($Lbl3)

$TxtTarget = New-Object System.Windows.Forms.TextBox
$TxtTarget.Text = $Profile.host_target
$TxtTarget.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$TxtTarget.BackColor = $InputBg
$TxtTarget.ForeColor = $Cyan
$TxtTarget.Location = New-Object System.Drawing.Point(22, 325)
$TxtTarget.Size = New-Object System.Drawing.Size(456, 26)
$Form.Controls.Add($TxtTarget)

$BtnAuto = New-Object System.Windows.Forms.Button
$BtnAuto.Text = "Use AUTO"
$BtnAuto.BackColor = $CardDark
$BtnAuto.ForeColor = $Green
$BtnAuto.FlatStyle = "Flat"
$BtnAuto.Location = New-Object System.Drawing.Point(488, 324)
$BtnAuto.Size = New-Object System.Drawing.Size(130, 28)
$BtnAuto.Add_Click({ $TxtTarget.Text = "AUTO" })
$Form.Controls.Add($BtnAuto)

$Lbl4 = New-Object System.Windows.Forms.Label
$Lbl4.Text = "ONLINE ROOM CODE (Trimmed & Normalized UPPERCASE)"
$Lbl4.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$Lbl4.ForeColor = $Cyan
$Lbl4.Location = New-Object System.Drawing.Point(22, 360)
$Lbl4.AutoSize = $true
$Form.Controls.Add($Lbl4)

$TxtRoom = New-Object System.Windows.Forms.TextBox
$TxtRoom.Text = Normalize-RoomCode $Profile.room_code
$TxtRoom.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$TxtRoom.BackColor = $InputBg
$TxtRoom.ForeColor = $Green
$TxtRoom.Location = New-Object System.Drawing.Point(22, 381)
$TxtRoom.Size = New-Object System.Drawing.Size(316, 28)
$Form.Controls.Add($TxtRoom)

$BtnDefRoom = New-Object System.Windows.Forms.Button
$BtnDefRoom.Text = "SLIMECITY"
$BtnDefRoom.BackColor = $CardDark
$BtnDefRoom.ForeColor = $Green
$BtnDefRoom.FlatStyle = "Flat"
$BtnDefRoom.Location = New-Object System.Drawing.Point(348, 380)
$BtnDefRoom.Size = New-Object System.Drawing.Size(130, 30)
$BtnDefRoom.Add_Click({ $TxtRoom.Text = "SLIMECITY" })
$Form.Controls.Add($BtnDefRoom)

$BtnCopyRoom = New-Object System.Windows.Forms.Button
$BtnCopyRoom.Text = "Copy Code"
$BtnCopyRoom.BackColor = $CardDark
$BtnCopyRoom.ForeColor = $Cyan
$BtnCopyRoom.FlatStyle = "Flat"
$BtnCopyRoom.Location = New-Object System.Drawing.Point(488, 380)
$BtnCopyRoom.Size = New-Object System.Drawing.Size(130, 30)
$BtnCopyRoom.Add_Click({
    $TxtRoom.Text = Normalize-RoomCode $TxtRoom.Text
    [System.Windows.Forms.Clipboard]::SetText($TxtRoom.Text)
})
$Form.Controls.Add($BtnCopyRoom)

# STEP 4: Display options + Launch button
$ChkWin = New-Object System.Windows.Forms.CheckBox
$ChkWin.Text = "Windowed Mode"
$ChkWin.Checked = $Profile.windowed
$ChkWin.Location = New-Object System.Drawing.Point(24, 426)
$ChkWin.AutoSize = $true
$Form.Controls.Add($ChkWin)

$CmbRes = New-Object System.Windows.Forms.ComboBox
$CmbRes.DropDownStyle = "DropDownList"
[void]$CmbRes.Items.AddRange(@("1280x720", "1600x900", "1920x1080", "2560x1440"))
$CmbRes.SelectedItem = $(if ($CmbRes.Items.Contains($Profile.resolution)) { $Profile.resolution } else { "1920x1080" })
$CmbRes.Location = New-Object System.Drawing.Point(180, 424)
$CmbRes.Size = New-Object System.Drawing.Size(120, 24)
$Form.Controls.Add($CmbRes)

$BtnLaunch = New-Object System.Windows.Forms.Button
$BtnLaunch.Text = "4. LAUNCH SLiMECORE (ONLINE P2P)"
$BtnLaunch.Font = New-Object System.Drawing.Font("Impact", 14)
$BtnLaunch.BackColor = $Green
$BtnLaunch.ForeColor = $BgDark
$BtnLaunch.FlatStyle = "Flat"
$BtnLaunch.Location = New-Object System.Drawing.Point(22, 468)
$BtnLaunch.Size = New-Object System.Drawing.Size(360, 50)
$Form.Controls.Add($BtnLaunch)

$BtnUpdate = New-Object System.Windows.Forms.Button
$BtnUpdate.Text = "CHECK UPDATE"
$BtnUpdate.Font = New-Object System.Drawing.Font("Impact", 12)
$BtnUpdate.BackColor = $Cyan
$BtnUpdate.ForeColor = $BgDark
$BtnUpdate.FlatStyle = "Flat"
$BtnUpdate.Location = New-Object System.Drawing.Point(392, 468)
$BtnUpdate.Size = New-Object System.Drawing.Size(135, 50)
$Form.Controls.Add($BtnUpdate)

$BtnExit = New-Object System.Windows.Forms.Button
$BtnExit.Text = "EXIT"
$BtnExit.Font = New-Object System.Drawing.Font("Impact", 12)
$BtnExit.BackColor = $CardDark
$BtnExit.ForeColor = $TextCol
$BtnExit.FlatStyle = "Flat"
$BtnExit.Location = New-Object System.Drawing.Point(535, 468)
$BtnExit.Size = New-Object System.Drawing.Size(83, 50)
$BtnExit.Add_Click({ $Form.Close() })
$Form.Controls.Add($BtnExit)

$UpdateRoleUi = {
    $isOnline = $RbOnline.Checked
    $PnlRole.Enabled     = $isOnline
    $TxtRoom.Enabled     = $isOnline
    $BtnDefRoom.Enabled  = $isOnline
    $BtnCopyRoom.Enabled = $isOnline
    $TxtTarget.Enabled   = ($isOnline -and $RbJoin.Checked)
    $BtnAuto.Enabled     = ($isOnline -and $RbJoin.Checked)
    if ($isOnline) {
        $BtnLaunch.Text = "4. LAUNCH SLiMECORE (ONLINE P2P)"
        $BtnLaunch.BackColor = $Green
    } else {
        $BtnLaunch.Text = "4. LAUNCH SLiMECORE (OFFLINE)"
        $BtnLaunch.BackColor = $Amber
    }
}
$RbOnline.Add_CheckedChanged($UpdateRoleUi)
$RbOffline.Add_CheckedChanged($UpdateRoleUi)
$RbHost.Add_CheckedChanged($UpdateRoleUi)
$RbJoin.Add_CheckedChanged($UpdateRoleUi)
& $UpdateRoleUi

$BtnUpdate.Add_Click({
    if (-not (Test-Path -LiteralPath $UpdaterPs1)) {
        [System.Windows.Forms.MessageBox]::Show("Updater script not found at:`n$UpdaterPs1", "Updater Missing") | Out-Null
        return
    }
    $cleanRoot = $GameRoot.TrimEnd('\', '/')
    $p = Start-Process -FilePath "powershell.exe" -ArgumentList "-ExecutionPolicy Bypass -NoProfile -File `"$UpdaterPs1`" -TargetDir `"$cleanRoot`" -CooldownMinutes 0" -PassThru -Wait
    if ($p.ExitCode -eq 10) {
        [System.Windows.Forms.MessageBox]::Show("Update installed! Restarting launcher with latest build...", "SLiMECORE Auto-Updater") | Out-Null
        Start-Process -FilePath "powershell.exe" -ArgumentList "-WindowStyle Hidden -ExecutionPolicy Bypass -NoProfile -File `"$PSCommandPath`" -GameRoot `"$GameRoot`""
        $Form.Close()
    } else {
        $newTag = Get-InstalledBuildTag
        [System.Windows.Forms.MessageBox]::Show("You are on the latest GitHub build ($newTag)!", "SLiMECORE Auto-Updater") | Out-Null
    }
})

$BtnLaunch.Add_Click({
    if (-not (Test-Path -LiteralPath $ExePath)) {
        [System.Windows.Forms.MessageBox]::Show("Game binary not found:`n$ExePath", "SLiMECORE Error") | Out-Null
        return
    }
    $rawTrim = ($TxtName.Text -replace '[^A-Za-z0-9 _.\-]', '').Trim()
    if ([string]::IsNullOrWhiteSpace($rawTrim)) {
        [System.Windows.Forms.MessageBox]::Show("Please enter a non-blank Player Nickname (letters or numbers).", "Nickname Required") | Out-Null
        $TxtName.Text = $Profile.display_name
        return
    }
    $cleanName  = Sanitize-DisplayName $TxtName.Text
    $selLabel   = [string]$CmbHero.SelectedItem
    $chosenHero = if ($LabelToKey.ContainsKey($selLabel)) { $LabelToKey[$selLabel] } else { Resolve-HeroKey $selLabel }
    $modeStr    = if ($RbOffline.Checked) { "offline" } else { "online" }
    $normRoom   = Normalize-RoomCode $TxtRoom.Text
    $roleStr    = if ($RbHost.Checked) { "host" } else { "join" }
    $targetStr  = if ($roleStr -eq "host") { "AUTO" } else { Sanitize-Target $TxtTarget.Text }

    $Profile.machine_id   = $CurMachine
    $Profile.character    = $chosenHero
    $Profile.display_name = $cleanName
    $Profile.mode         = $modeStr
    $Profile.role         = $roleStr
    $Profile.host_target  = $targetStr
    $Profile.room_code    = $normRoom
    $Profile.windowed     = [bool]$ChkWin.Checked
    $Profile.resolution   = [string]$CmbRes.SelectedItem

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($ProfilePath, ($Profile | ConvertTo-Json), $utf8NoBom)
    [System.IO.File]::WriteAllText($NamePath, $cleanName, $utf8NoBom)

    if (Test-Path -LiteralPath $SetHeroPs1) {
        Start-Process -FilePath "powershell.exe" -ArgumentList "-ExecutionPolicy Bypass -NoProfile -File `"$SetHeroPs1`" `"$chosenHero`"" -WorkingDirectory $GameRoot -WindowStyle Hidden -Wait | Out-Null
    }

    # Check if mock_accelbyte.py is already healthy on :8088 (keeps :8080 free); otherwise use native SLiMECORE_Backend.exe
    $use8088 = $false
    try {
        $hc = Invoke-RestMethod -Uri "http://127.0.0.1:8088/slimecore/healthz" -TimeoutSec 1 -ErrorAction Stop
        if ($hc -and $hc.ok) { $use8088 = $true }
    } catch {}

    if (-not $use8088) {
        if (Test-Path -LiteralPath $ConfigPath) {
            $ini = [System.IO.File]::ReadAllText($ConfigPath)
            $iniNew = $ini.Replace("https://dev.genpop.accelbyte.io", "http://127.0.0.1:8080").Replace("wss://dev.genpop.accelbyte.io", "ws://127.0.0.1:8080").Replace("127.0.0.1:8088", "127.0.0.1:8080")
            if ($iniNew -ne $ini) { [System.IO.File]::WriteAllText($ConfigPath, $iniNew, $utf8NoBom) }
        }
        $beProc = Get-Process -Name "SLiMECORE_Backend" -ErrorAction SilentlyContinue
        if ((-not $beProc) -and (Test-Path -LiteralPath $BackendExe)) {
            Start-Process -FilePath $BackendExe -WorkingDirectory $GameRoot -WindowStyle Hidden | Out-Null
            Start-Sleep -Milliseconds 700
        }
    }

    # Clean stale legacy bridge & auto-travel files
    Stop-Process -Name "SLiMECORE_SyncBridge" -Force -ErrorAction SilentlyContinue
    foreach ($st in @(
        (Join-Path $SaveGamesDir "pending_solo_boot_travel.txt"),
        (Join-Path $SaveGamesDir "pending_match_travel.txt"),
        (Join-Path $SyncDir "outgoing_travel.txt")
    )) {
        if (Test-Path -LiteralPath $st) { Remove-Item -LiteralPath $st -Force -ErrorAction SilentlyContinue }
    }

    $sessionPeer = $Profile.peer_id
    $existingGame = Get-Process -Name "GASShooterClient-Win64-Test" -ErrorAction SilentlyContinue
    if ($existingGame) { $sessionPeer = [Guid]::NewGuid().ToString("N").Substring(0, 10) }

    $bridgePidVal = 0
    if ($modeStr -eq "online") {
        $bArgs = "-ExecutionPolicy Bypass -NoProfile -File `"$BridgePs1`" -Role $roleStr -Room `"$normRoom`" -Name `"$cleanName`" -Target `"$targetStr`" -PeerId `"$sessionPeer`" -Team -1 -Hero `"$chosenHero`" -Dir `"$SyncDir`""
        $bp = Start-Process -FilePath "powershell.exe" -ArgumentList $bArgs -WorkingDirectory $GameRoot -WindowStyle Minimized -PassThru
        $bridgePidVal = $bp.Id
        [System.IO.File]::WriteAllText((Join-Path $SyncDir "bridge_pid.txt"), "$bridgePidVal`n", $utf8NoBom)
        Start-Sleep -Milliseconds 450
    } else {
        [System.IO.File]::WriteAllText((Join-Path $SyncDir "sync_config.txt"), "ENABLED=0`nTEAM=-1`nHERO=$chosenHero`nNAME=$cleanName`n", $utf8NoBom)
    }

    $resParts = ([string]$Profile.resolution) -split 'x'
    $rx = if ($resParts.Count -eq 2) { $resParts[0] } else { "1920" }
    $ry = if ($resParts.Count -eq 2) { $resParts[1] } else { "1080" }
    $winSwitch = if ($Profile.windowed) { "-windowed" } else { "-fullscreen" }
    $steamSwitch = if (($modeStr -eq "offline") -or (-not (Test-Path (Join-Path $BinDir "steam_appid.txt")))) { " -nosteam" } else { "" }

    $env:SLIMECORE_SYNC_DIR = $SyncDir
    $gArgs = "/Game/Maps/SET_MainMenu/MainMenu -game $winSwitch -ResX=$rx -ResY=$ry$steamSwitch"
    $gp = Start-Process -FilePath $ExePath -ArgumentList $gArgs -WorkingDirectory $BinDir -PassThru
    [System.IO.File]::WriteAllText((Join-Path $SyncDir "game_pid.txt"), "$($gp.Id)`n", $utf8NoBom)

    # Write compact session/checkpoint note
    $utcIso = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    $sessObj = [ordered]@{
        launched_utc      = $utcIso
        machine_id        = $CurMachine
        build_tag         = $BuildTag
        mode              = $modeStr.ToUpperInvariant()
        character_key     = $chosenHero
        character_label   = $selLabel
        display_name      = $cleanName
        peer_id           = $sessionPeer
        role              = $(if ($modeStr -eq "online") { $roleStr } else { "offline_solo" })
        room_code         = $(if ($modeStr -eq "online") { $normRoom } else { "OFFLINE" })
        host_target       = $(if ($modeStr -eq "online") { $targetStr } else { "LOCAL_ONLY" })
        mock_backend_port = $(if ($use8088) { 8088 } else { 8080 })
        game_pid          = $gp.Id
        bridge_pid        = $bridgePidVal
    }
    [System.IO.File]::WriteAllText($SessionJson, ($sessObj | ConvertTo-Json), $utf8NoBom)
    $mdLines = @(
        "# SLiMECORE Launch Session Checkpoint",
        "- **Launched (UTC):** $utcIso",
        "- **Machine:** ``$CurMachine`` (Build ``$BuildTag``)",
        "- **Mode:** ``$($modeStr.ToUpperInvariant())``",
        "- **Character:** ``$chosenHero`` ($selLabel)",
        "- **Nickname:** ``$cleanName`` (``#$($sessionPeer.Substring(0,4).ToUpper())``)",
        "- **PIDs:** Game=``$($gp.Id)`` | Bridge=``$bridgePidVal``"
    )
    [System.IO.File]::WriteAllLines($SessionMd, $mdLines, $utf8NoBom)

    if (($modeStr -eq "online") -and ($roleStr -eq "host")) { [System.Windows.Forms.Clipboard]::SetText($normRoom) }
    $Form.Close()
})

[void]$Form.ShowDialog()
