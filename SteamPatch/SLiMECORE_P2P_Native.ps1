# SLiMECORE_P2P_Native.ps1
# Zero-Dependency Windows Forms P2P Launcher for Steam players without Python installed.
# Prompts for Display Name (saved), Role (Host/Join), Host Target (AUTO or IP:7779), and Room Code (SLIMECITY),
# includes 1-click GitHub Auto-Update check, and launches directly into Main Menu.

param(
    [string]$GameRoot = ""
)

$ErrorActionPreference = "Continue"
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
$VerPath      = Join-Path $SaveGamesDir "addon_version.txt"
$BackendExe   = Join-Path $GameRoot "SLiMECORE_Backend.exe"
$BridgePs1    = Join-Path $ScriptDir "SLiMECORE_P2P_Bridge.ps1"
$UpdaterPs1   = Join-Path $ScriptDir "Update_SLiMECORE_Addon.ps1"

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
    display_name = Sanitize-DisplayName $DefaultName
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

$Form = New-Object System.Windows.Forms.Form
$Form.Text = "SLiMECORE — Double-Click P2P Launcher (Build: $BuildTag)"
$Form.Size = New-Object System.Drawing.Size(640, 560)
$Form.StartPosition = "CenterScreen"
$Form.FormBorderStyle = "FixedSingle"
$Form.MaximizeBox = $false
$Form.BackColor = $BgDark
$Form.ForeColor = $TextCol

$LblTitle = New-Object System.Windows.Forms.Label
$LblTitle.Text = "SLiMECORE P2P"
$LblTitle.Font = New-Object System.Drawing.Font("Impact", 22)
$LblTitle.ForeColor = $Green
$LblTitle.Location = New-Object System.Drawing.Point(20, 12)
$LblTitle.AutoSize = $true
$Form.Controls.Add($LblTitle)

$LblSub = New-Object System.Windows.Forms.Label
$LblSub.Text = "Endpoint: ${LocalIp}:7779  |  Peer ID: #$PeerTag  |  GitHub Build: $BuildTag"
$LblSub.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$LblSub.ForeColor = $Cyan
$LblSub.Location = New-Object System.Drawing.Point(22, 52)
$LblSub.AutoSize = $true
$Form.Controls.Add($LblSub)

# 1. Display Name
$Lbl1 = New-Object System.Windows.Forms.Label
$Lbl1.Text = "1. PLAYER DISPLAY NAME (Saved as Default • Collision-Safe via Peer ID)"
$Lbl1.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$Lbl1.ForeColor = $Green
$Lbl1.Location = New-Object System.Drawing.Point(22, 85)
$Lbl1.AutoSize = $true
$Form.Controls.Add($Lbl1)

$TxtName = New-Object System.Windows.Forms.TextBox
$TxtName.Text = $Profile.display_name
$TxtName.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$TxtName.BackColor = $InputBg
$TxtName.ForeColor = $TextCol
$TxtName.Location = New-Object System.Drawing.Point(22, 108)
$TxtName.Size = New-Object System.Drawing.Size(580, 28)
$Form.Controls.Add($TxtName)

# 2. Role
$Lbl2 = New-Object System.Windows.Forms.Label
$Lbl2.Text = "2. SESSION ROLE"
$Lbl2.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$Lbl2.ForeColor = $Green
$Lbl2.Location = New-Object System.Drawing.Point(22, 150)
$Lbl2.AutoSize = $true
$Form.Controls.Add($Lbl2)

$RbHost = New-Object System.Windows.Forms.RadioButton
$RbHost.Text = "HOST Match (Configure Map & Teams in Main Menu Custom Lobby)"
$RbHost.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$RbHost.Location = New-Object System.Drawing.Point(26, 174)
$RbHost.Size = New-Object System.Drawing.Size(570, 22)
$RbHost.Checked = ($Profile.role -eq "host")
$Form.Controls.Add($RbHost)

$RbJoin = New-Object System.Windows.Forms.RadioButton
$RbJoin.Text = "JOIN Match (Connect to Host in Main Menu & Auto-Follow Match Start)"
$RbJoin.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$RbJoin.Location = New-Object System.Drawing.Point(26, 198)
$RbJoin.Size = New-Object System.Drawing.Size(570, 22)
$RbJoin.Checked = ($Profile.role -eq "join")
$Form.Controls.Add($RbJoin)

# 3. Host Target
$Lbl3 = New-Object System.Windows.Forms.Label
$Lbl3.Text = "3. HOST IDENTITY / TARGET (AUTO = Zero-IP Room Relay, or HostIP:7779)"
$Lbl3.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$Lbl3.ForeColor = $Green
$Lbl3.Location = New-Object System.Drawing.Point(22, 232)
$Lbl3.AutoSize = $true
$Form.Controls.Add($Lbl3)

$TxtTarget = New-Object System.Windows.Forms.TextBox
$TxtTarget.Text = $Profile.host_target
$TxtTarget.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$TxtTarget.BackColor = $InputBg
$TxtTarget.ForeColor = $Cyan
$TxtTarget.Location = New-Object System.Drawing.Point(22, 255)
$TxtTarget.Size = New-Object System.Drawing.Size(440, 26)
$Form.Controls.Add($TxtTarget)

$BtnAuto = New-Object System.Windows.Forms.Button
$BtnAuto.Text = "Use AUTO"
$BtnAuto.BackColor = $CardDark
$BtnAuto.ForeColor = $Green
$BtnAuto.FlatStyle = "Flat"
$BtnAuto.Location = New-Object System.Drawing.Point(472, 254)
$BtnAuto.Size = New-Object System.Drawing.Size(130, 28)
$BtnAuto.Add_Click({ $TxtTarget.Text = "AUTO" })
$Form.Controls.Add($BtnAuto)

$UpdateRoleUi = {
    $TxtTarget.Enabled = $RbJoin.Checked
}
$RbHost.Add_CheckedChanged($UpdateRoleUi)
$RbJoin.Add_CheckedChanged($UpdateRoleUi)
& $UpdateRoleUi

# 4. Room Code
$Lbl4 = New-Object System.Windows.Forms.Label
$Lbl4.Text = "4. SPECIAL ROOM CODE (Trimmed & Normalized UPPERCASE)"
$Lbl4.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$Lbl4.ForeColor = $Green
$Lbl4.Location = New-Object System.Drawing.Point(22, 298)
$Lbl4.AutoSize = $true
$Form.Controls.Add($Lbl4)

$TxtRoom = New-Object System.Windows.Forms.TextBox
$TxtRoom.Text = Normalize-RoomCode $Profile.room_code
$TxtRoom.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$TxtRoom.BackColor = $InputBg
$TxtRoom.ForeColor = $Green
$TxtRoom.Location = New-Object System.Drawing.Point(22, 321)
$TxtRoom.Size = New-Object System.Drawing.Size(300, 28)
$Form.Controls.Add($TxtRoom)

$BtnDefRoom = New-Object System.Windows.Forms.Button
$BtnDefRoom.Text = "SLIMECITY"
$BtnDefRoom.BackColor = $CardDark
$BtnDefRoom.ForeColor = $Green
$BtnDefRoom.FlatStyle = "Flat"
$BtnDefRoom.Location = New-Object System.Drawing.Point(332, 320)
$BtnDefRoom.Size = New-Object System.Drawing.Size(130, 30)
$BtnDefRoom.Add_Click({ $TxtRoom.Text = "SLIMECITY" })
$Form.Controls.Add($BtnDefRoom)

$BtnCopyRoom = New-Object System.Windows.Forms.Button
$BtnCopyRoom.Text = "Copy Code"
$BtnCopyRoom.BackColor = $CardDark
$BtnCopyRoom.ForeColor = $Cyan
$BtnCopyRoom.FlatStyle = "Flat"
$BtnCopyRoom.Location = New-Object System.Drawing.Point(472, 320)
$BtnCopyRoom.Size = New-Object System.Drawing.Size(130, 30)
$BtnCopyRoom.Add_Click({
    $TxtRoom.Text = Normalize-RoomCode $TxtRoom.Text
    [System.Windows.Forms.Clipboard]::SetText($TxtRoom.Text)
})
$Form.Controls.Add($BtnCopyRoom)

# Display options
$ChkWin = New-Object System.Windows.Forms.CheckBox
$ChkWin.Text = "Windowed Mode"
$ChkWin.Checked = $Profile.windowed
$ChkWin.Location = New-Object System.Drawing.Point(24, 368)
$ChkWin.AutoSize = $true
$Form.Controls.Add($ChkWin)

$CmbRes = New-Object System.Windows.Forms.ComboBox
$CmbRes.DropDownStyle = "DropDownList"
[void]$CmbRes.Items.AddRange(@("1280x720", "1600x900", "1920x1080", "2560x1440"))
$CmbRes.SelectedItem = $(if ($CmbRes.Items.Contains($Profile.resolution)) { $Profile.resolution } else { "1920x1080" })
$CmbRes.Location = New-Object System.Drawing.Point(180, 366)
$CmbRes.Size = New-Object System.Drawing.Size(120, 24)
$Form.Controls.Add($CmbRes)

# Launch + Auto-Update + Exit buttons
$BtnLaunch = New-Object System.Windows.Forms.Button
$BtnLaunch.Text = "LAUNCH TO MAIN MENU"
$BtnLaunch.Font = New-Object System.Drawing.Font("Impact", 15)
$BtnLaunch.BackColor = $Green
$BtnLaunch.ForeColor = $BgDark
$BtnLaunch.FlatStyle = "Flat"
$BtnLaunch.Location = New-Object System.Drawing.Point(22, 415)
$BtnLaunch.Size = New-Object System.Drawing.Size(340, 48)
$Form.Controls.Add($BtnLaunch)

$BtnUpdate = New-Object System.Windows.Forms.Button
$BtnUpdate.Text = "CHECK UPDATE"
$BtnUpdate.Font = New-Object System.Drawing.Font("Impact", 12)
$BtnUpdate.BackColor = $Cyan
$BtnUpdate.ForeColor = $BgDark
$BtnUpdate.FlatStyle = "Flat"
$BtnUpdate.Location = New-Object System.Drawing.Point(372, 415)
$BtnUpdate.Size = New-Object System.Drawing.Size(135, 48)
$Form.Controls.Add($BtnUpdate)

$BtnExit = New-Object System.Windows.Forms.Button
$BtnExit.Text = "EXIT"
$BtnExit.Font = New-Object System.Drawing.Font("Impact", 12)
$BtnExit.BackColor = $CardDark
$BtnExit.ForeColor = $TextCol
$BtnExit.FlatStyle = "Flat"
$BtnExit.Location = New-Object System.Drawing.Point(517, 415)
$BtnExit.Size = New-Object System.Drawing.Size(85, 48)
$BtnExit.Add_Click({ $Form.Close() })
$Form.Controls.Add($BtnExit)

$BtnUpdate.Add_Click({
    if (-not (Test-Path -LiteralPath $UpdaterPs1)) {
        [System.Windows.Forms.MessageBox]::Show("Updater script not found at:`n$UpdaterPs1", "Updater Missing") | Out-Null
        return
    }
    $p = Start-Process -FilePath "powershell.exe" -ArgumentList "-ExecutionPolicy Bypass -NoProfile -File `"$UpdaterPs1`" -TargetDir `"$GameRoot`"" -PassThru -Wait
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
    $cleanName = Sanitize-DisplayName $TxtName.Text
    $normRoom  = Normalize-RoomCode $TxtRoom.Text
    $roleStr   = if ($RbHost.Checked) { "host" } else { "join" }
    $targetStr = if ($roleStr -eq "host") { "AUTO" } else { Sanitize-Target $TxtTarget.Text }

    $Profile.machine_id   = $CurMachine
    $Profile.display_name = $cleanName
    $Profile.role         = $roleStr
    $Profile.host_target  = $targetStr
    $Profile.room_code    = $normRoom
    $Profile.windowed     = [bool]$ChkWin.Checked
    $Profile.resolution   = [string]$CmbRes.SelectedItem

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($ProfilePath, ($Profile | ConvertTo-Json), $utf8NoBom)
    [System.IO.File]::WriteAllText($NamePath, $cleanName, $utf8NoBom)

    # Align DefaultEngine.ini with native SLiMECORE_Backend.exe (:8080)
    if (Test-Path -LiteralPath $ConfigPath) {
        $ini = [System.IO.File]::ReadAllText($ConfigPath)
        $iniNew = $ini.Replace("https://dev.genpop.accelbyte.io", "http://127.0.0.1:8080").Replace("wss://dev.genpop.accelbyte.io", "ws://127.0.0.1:8080").Replace("127.0.0.1:8088", "127.0.0.1:8080")
        if ($iniNew -ne $ini) { [System.IO.File]::WriteAllText($ConfigPath, $iniNew, $utf8NoBom) }
    }

    # Ensure SLiMECORE_Backend.exe is running
    $beProc = Get-Process -Name "SLiMECORE_Backend" -ErrorAction SilentlyContinue
    if ((-not $beProc) -and (Test-Path -LiteralPath $BackendExe)) {
        Start-Process -FilePath $BackendExe -WorkingDirectory $GameRoot -WindowStyle Hidden | Out-Null
        Start-Sleep -Milliseconds 700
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

    $bArgs = "-ExecutionPolicy Bypass -NoProfile -File `"$BridgePs1`" -Role $roleStr -Room `"$normRoom`" -Name `"$cleanName`" -Target `"$targetStr`" -PeerId `"$sessionPeer`" -Team -1 -Dir `"$SyncDir`""
    $bp = Start-Process -FilePath "powershell.exe" -ArgumentList $bArgs -WorkingDirectory $GameRoot -WindowStyle Minimized -PassThru
    [System.IO.File]::WriteAllText((Join-Path $SyncDir "bridge_pid.txt"), "$($bp.Id)`n", $utf8NoBom)
    Start-Sleep -Milliseconds 450

    $resParts = ([string]$Profile.resolution) -split 'x'
    $rx = if ($resParts.Count -eq 2) { $resParts[0] } else { "1920" }
    $ry = if ($resParts.Count -eq 2) { $resParts[1] } else { "1080" }
    $winSwitch = if ($Profile.windowed) { "-windowed" } else { "-fullscreen" }
    $steamSwitch = if (Test-Path (Join-Path $BinDir "steam_appid.txt")) { "" } else { " -nosteam" }

    $env:SLIMECORE_SYNC_DIR = $SyncDir
    $gArgs = "/Game/Maps/SET_MainMenu/MainMenu -game $winSwitch -ResX=$rx -ResY=$ry$steamSwitch"
    $gp = Start-Process -FilePath $ExePath -ArgumentList $gArgs -WorkingDirectory $BinDir -PassThru
    [System.IO.File]::WriteAllText((Join-Path $SyncDir "game_pid.txt"), "$($gp.Id)`n", $utf8NoBom)

    if ($roleStr -eq "host") { [System.Windows.Forms.Clipboard]::SetText($normRoom) }
    $Form.Close()
})

[void]$Form.ShowDialog()
