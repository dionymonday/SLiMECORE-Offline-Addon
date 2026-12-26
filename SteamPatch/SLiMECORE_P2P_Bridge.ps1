# SLiMECORE_P2P_Bridge.ps1
# Zero-Dependency Windows PowerShell 5.1 (.NET) P2P Sidecar Bridge for Steam players without Python.
# 100% wire-compatible with SLiMECORE_P2P_Bridge.py & UE4SS Lua mods:
#   - Canonical trimmed + UPPERCASE Room Code (e.g. SLIMECITY) + SHA-256 roomHash (SLIMECORE_ROOM_V1:<ROOM>)
#   - Unique 10-hex peerId (collision-safe duplicate display names with #TAG disambiguation)
#   - Tier 1 Direct Unicast UDP (:7779) -> Tier 2 LAN Multicast/Broadcast (239.255.77.78:7778) -> Tier 3 MQTT (:1883)
#   - Zero-disk Named Pipes (slimecore_tx_<peerId> / slimecore_rx_<peerId>) + file fallback
#   - TEAM=-1 at boot + live in-game Hero/Team pickup from local_meta.txt

param(
    [string]$Role = "host",
    [string]$Room = "SLIMECITY",
    [string]$Name = "CoreHunter",
    [string]$Target = "AUTO",
    [string]$PeerId = "",
    [int]$UdpPort = 7779,
    [int]$Team = -1,
    [string]$Hero = "Basil",
    [string]$Dir = "",
    [int]$GamePid = 0
)

$ErrorActionPreference = "Continue"

function Sanitize-Token([string]$Raw, [int]$MaxLen = 20, [string]$Fallback = "Player") {
    if ([string]::IsNullOrWhiteSpace($Raw)) { return $Fallback }
    $c = ($Raw -replace '[^A-Za-z0-9 _.\-]', '').Trim()
    $c = ($c -replace '\s+', ' ')
    if ($c.Length -gt $MaxLen) { $c = $c.Substring(0, $MaxLen).Trim() }
    if ([string]::IsNullOrWhiteSpace($c)) { return $Fallback }
    return $c
}

function Normalize-RoomCode([string]$Raw) {
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "SLIMECITY" }
    $c = ($Raw.Trim() -replace '[^A-Za-z0-9_\-]', '').ToUpperInvariant()
    if ($c.Length -gt 32) { $c = $c.Substring(0, 32) }
    if ([string]::IsNullOrWhiteSpace($c)) { return "SLIMECITY" }
    return $c
}

function Sanitize-MapPath([string]$Raw) {
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "" }
    $c = ($Raw.Trim() -replace '[^A-Za-z0-9_/\-.\s]', '')
    if ($c.Length -gt 160) { $c = $c.Substring(0, 160).Trim() }
    return $c
}

function Get-RoomHash([string]$NormRoom) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("SLIMECORE_ROOM_V1:" + $NormRoom))
    $sb = New-Object System.Text.StringBuilder 16
    for ($i = 0; $i -lt 8; $i++) { [void]$sb.Append($bytes[$i].ToString("x2")) }
    return $sb.ToString()
}

function Normalize-StateCsv([string]$Payload) {
    if ([string]::IsNullOrWhiteSpace($Payload)) { return "0,0,0,0,0,0,0,0,0" }
    $p = $Payload.Trim() -split '[|,]'
    if ($p.Count -ge 9) {
        $out = @()
        for ($i = 0; $i -lt 9; $i++) {
            $v = $p[$i].Trim()
            $out += $(if ($v) { $v } else { "0" })
        }
        return ($out -join ",")
    }
    return "0,0,0,0,0,0,0,0,0"
}

$IsHost = ($Role.Trim().ToLowerInvariant() -eq "host")
$NormRoom = Normalize-RoomCode $Room
$SafeName = Sanitize-Token $Name 20 "Player"
$SafeHero = Sanitize-Token (($Hero -split '\s+')[0]) 20 "Basil"
$MyTeam = if ($Team -in @(0, 1, 2)) { $Team } else { -1 }

$CleanHex = ($PeerId -replace '[^0-9a-fA-F]', '').ToLowerInvariant()
$ClientId = if ($CleanHex.Length -ge 6) { $CleanHex.PadRight(10, '0').Substring(0, 10) } else { [Guid]::NewGuid().ToString("N").Substring(0, 10) }

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AddonRoot = Split-Path -Parent $ScriptDir
$SyncDir = if (-not [string]::IsNullOrWhiteSpace($Dir)) { $Dir } else { Join-Path $AddonRoot "GASShooter\Saved\OnlineSync" }
New-Item -ItemType Directory -Path $SyncDir -Force | Out-Null
$SavedDir = Split-Path -Parent $SyncDir
$SaveGamesDir = Join-Path $SavedDir "SaveGames"
New-Item -ItemType Directory -Path $SaveGamesDir -Force | Out-Null

$ConfigPath         = Join-Path $SyncDir "sync_config.txt"
$LocalStatePath     = Join-Path $SyncDir "local_state.txt"
$RemoteStatePath    = Join-Path $SyncDir "remote_state.txt"
$RemoteTmpPath      = Join-Path $SyncDir "remote_state.tmp"
$LocalMetaPath      = Join-Path $SyncDir "local_meta.txt"
$GamePidPath        = Join-Path $SyncDir "game_pid.txt"
$OutgoingTravelPath = Join-Path $SyncDir "outgoing_travel.txt"
$CurrentMapPath     = Join-Path $SyncDir "current_map.txt"
$LobbyRosterPath    = Join-Path $SyncDir "lobby_roster.txt"
$IncomingTravelPath = Join-Path $SaveGamesDir "pending_match_travel.txt"

foreach ($st in @($OutgoingTravelPath, $CurrentMapPath, $LobbyRosterPath, $LocalMetaPath)) {
    if (Test-Path -LiteralPath $st) { Remove-Item -LiteralPath $st -Force -ErrorAction SilentlyContinue }
}

# Parse Host Target
$DirectTargetEP = $null
$HostFilter = ""
$TrimTarget = if ($Target) { $Target.Trim() } else { "AUTO" }
if ($TrimTarget -and $TrimTarget.ToUpperInvariant() -ne "AUTO") {
    $hPart = $TrimTarget
    $pPart = 7779
    $hasPort = $false
    if ($TrimTarget.Contains(":")) {
        $idx = $TrimTarget.LastIndexOf(":")
        $candPort = 0
        if ([int]::TryParse($TrimTarget.Substring($idx + 1), [ref]$candPort)) {
            $hPart = $TrimTarget.Substring(0, $idx).Trim()
            $pPart = $candPort
            $hasPort = $true
        }
    }
    if ($hasPort -or $hPart.Contains(".") -or $hPart.ToLowerInvariant() -eq "localhost") {
        try {
            $ip = $null
            if (-not [System.Net.IPAddress]::TryParse($hPart, [ref]$ip)) {
                $addrs = [System.Net.Dns]::GetHostAddresses($hPart)
                foreach ($a in $addrs) {
                    if ($a.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) { $ip = $a; break }
                }
            }
            if ($ip) { $DirectTargetEP = New-Object System.Net.IPEndPoint($ip, $pPart) }
        } catch {}
    } else {
        $HostFilter = $TrimTarget.TrimStart('#').Trim()
    }
}

$RoomHash = Get-RoomHash $NormRoom
$MqttTopic = "slimecore/v1/r/$RoomHash"
$TargetDesc = if ($DirectTargetEP) { "$($DirectTargetEP.Address):$($DirectTargetEP.Port)" } elseif ($HostFilter) { "FILTER:$HostFilter" } else { "AUTO" }

$cfgLines = @(
    "ENABLED=1",
    "CLIENT_ID=$ClientId",
    "PIPE_ID=$ClientId",
    "ROLE=$(if ($IsHost) { 'HOST' } else { 'JOIN' })",
    "ROOM=$NormRoom",
    "PLAYER_NAME=$SafeName",
    "TEAM=$MyTeam",
    "HERO=$SafeHero",
    "HOST_TARGET=$TargetDesc",
    "SERVER=P2P:$NormRoom"
)
[System.IO.File]::WriteAllLines($ConfigPath, $cfgLines, (New-Object System.Text.UTF8Encoding($false)))

$Host.UI.RawUI.WindowTitle = "SLiMECORE P2P Bridge (PS) | Room: $NormRoom | $SafeName ($(if ($IsHost) { 'HOST' } else { 'JOIN' }))"
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "  SLiMECORE P2P BRIDGE (ZERO-DEP) | ROOM: $NormRoom | ROLE: $(if ($IsHost) { 'HOST' } else { 'JOIN' })" -ForegroundColor Green
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "  Player : $SafeName (peerId=$ClientId) | Team=$MyTeam (Main Menu Authored)"
Write-Host "  Target : $TargetDesc"
Write-Host "  Tiers  : Direct UDP (:7779) -> LAN Multicast (:7778) -> MQTT (:1883)"
Write-Host "======================================================================" -ForegroundColor Cyan

# Shared synchronized state for background Named Pipe & MQTT runspaces
$SyncState = [hashtable]::Synchronized(@{
    Stop         = $false
    PipeActive   = $false
    LatestLocal  = ""
    MySlot       = 1
    Room         = $NormRoom
    RemoteList   = ""
    OutEvents    = (New-Object System.Collections.ArrayList)
    InEvents     = (New-Object System.Collections.ArrayList)
    MqttInQueue  = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))
    MqttOutQueue = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))
})

# Background Runspace 1: Win32 Named Pipe Server (slimecore_tx_<id> & slimecore_rx_<id>)
$PipePs = [PowerShell]::Create()
[void]$PipePs.AddScript({
    param($Cid, $State)
    $txName = "slimecore_tx_$Cid"
    $rxName = "slimecore_rx_$Cid"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    while (-not $State.Stop) {
        $tx = $null; $rx = $null
        try {
            $tx = New-Object System.IO.Pipes.NamedPipeServerStream($txName, [System.IO.Pipes.PipeDirection]::In, 1, [System.IO.Pipes.PipeTransmissionMode]::Byte)
            $rx = New-Object System.IO.Pipes.NamedPipeServerStream($rxName, [System.IO.Pipes.PipeDirection]::Out, 1, [System.IO.Pipes.PipeTransmissionMode]::Byte)
            $tx.WaitForConnection()
            $rx.WaitForConnection()
            $State.PipeActive = $true
            $sr = New-Object System.IO.StreamReader($tx, [System.Text.Encoding]::UTF8)
            $sw = New-Object System.IO.StreamWriter($rx, $utf8NoBom)
            $sw.AutoFlush = $true
            while ((-not $State.Stop) -and $tx.IsConnected -and $rx.IsConnected) {
                $line = $sr.ReadLine()
                if ($null -eq $line) { break }
                $lp = $line -split '\|'
                [System.Threading.Monitor]::Enter($State.SyncRoot)
                try {
                    if ($lp.Count -ge 9) {
                        $State.LatestLocal = ($lp[0..8] -join "|")
                    }
                    if ($lp.Count -ge 10 -and (-not [string]::IsNullOrWhiteSpace($lp[9]))) {
                        foreach ($ev in ($lp[9] -split ';')) {
                            $evT = $ev.Trim()
                            if ($evT) { [void]$State.OutEvents.Add(@($evT, 3)) }
                        }
                    }
                    $evOut = if ($State.InEvents.Count -gt 0) { ($State.InEvents.ToArray() -join ";") } else { "" }
                    $State.InEvents.Clear()
                    $reply = "$($State.MySlot)|$($State.Room)|$($State.RemoteList)|$evOut"
                } finally {
                    [System.Threading.Monitor]::Exit($State.SyncRoot)
                }
                $sw.WriteLine($reply)
            }
        } catch {}
        finally {
            $State.PipeActive = $false
            if ($tx) { try { $tx.Close() } catch {} }
            if ($rx) { try { $rx.Close() } catch {} }
        }
        if (-not $State.Stop) { Start-Sleep -Milliseconds 250 }
    }
}).AddArgument($ClientId).AddArgument($SyncState)
$PipeHandle = $PipePs.BeginInvoke()

# Background Runspace 2: Tier 3 MQTT 3.1.1 Room Relay (:1883)
$Choice = [Convert]::ToInt32($RoomHash.Substring(0, 2), 16) % 2
$PrimaryBroker = if ($Choice -eq 0) { "broker.emqx.io" } else { "broker.hivemq.com" }
$SecondaryBroker = if ($Choice -eq 0) { "broker.hivemq.com" } else { "broker.emqx.io" }
$Brokers = @($PrimaryBroker, $PrimaryBroker, $SecondaryBroker, "test.mosquitto.org")

$MqttPs = [PowerShell]::Create()
[void]$MqttPs.AddScript({
    param($Brokers, $Cid, $Topic, $State)
    function Enc-Utf8([string]$s) {
        $b = [System.Text.Encoding]::UTF8.GetBytes($s)
        return ([byte[]]@([byte](($b.Length -shr 8) -band 0xFF), [byte]($b.Length -band 0xFF)) + $b)
    }
    function Enc-RemLen([int]$len) {
        $out = New-Object System.Collections.Generic.List[byte]
        do {
            $d = $len % 128
            $len = [Math]::Floor($len / 128)
            if ($len -gt 0) { $d = $d -bor 0x80 }
            $out.Add([byte]$d)
        } while ($len -gt 0)
        return $out.ToArray()
    }
    $idx = 0
    while (-not $State.Stop) {
        $hostName = $Brokers[$idx % $Brokers.Count]
        $idx++
        $tcp = $null
        try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $ar = $tcp.BeginConnect($hostName, 1883, $null, $null)
            if (-not $ar.AsyncWaitHandle.WaitOne(4000)) { $tcp.Close(); continue }
            $tcp.EndConnect($ar)
            $tcp.NoDelay = $true
            $stream = $tcp.GetStream()
            $stream.ReadTimeout = 50
            $stream.WriteTimeout = 4000

            $vp = (Enc-Utf8 "MQTT") + [byte[]]@(0x04, 0x02, 0x00, 0x28) + (Enc-Utf8 "sc_$Cid")
            $cp = [byte[]]@(0x10) + (Enc-RemLen $vp.Length) + $vp
            $stream.Write($cp, 0, $cp.Length)
            Start-Sleep -Milliseconds 150
            $ack = New-Object byte[] 4
            $stream.ReadTimeout = 4000
            $n = $stream.Read($ack, 0, 4)
            if ($n -lt 4 -or $ack[0] -ne 0x20 -or $ack[3] -ne 0x00) { $tcp.Close(); continue }

            $sb = [byte[]]@(0x00, 0x01) + (Enc-Utf8 $Topic) + [byte[]]@(0x00)
            $sp = [byte[]]@(0x82) + (Enc-RemLen $sb.Length) + $sb
            $stream.Write($sp, 0, $sp.Length)

            $topicBytes = Enc-Utf8 $Topic
            $lastPing = [DateTime]::UtcNow
            $connStart = [DateTime]::UtcNow
            $isFallback = ($hostName -ne $Brokers[0])

            while ((-not $State.Stop) -and $tcp.Connected) {
                if ($isFallback -and (([DateTime]::UtcNow - $connStart).TotalSeconds -gt 45)) { $idx = 0; break }
                while ($State.MqttOutQueue.Count -gt 0) {
                    $msg = [string]$State.MqttOutQueue.Dequeue()
                    $pb = [System.Text.Encoding]::UTF8.GetBytes($msg)
                    $rem = Enc-RemLen ($topicBytes.Length + $pb.Length)
                    $pkt = New-Object byte[] (1 + $rem.Length + $topicBytes.Length + $pb.Length)
                    $pkt[0] = 0x30
                    [Array]::Copy($rem, 0, $pkt, 1, $rem.Length)
                    [Array]::Copy($topicBytes, 0, $pkt, 1 + $rem.Length, $topicBytes.Length)
                    [Array]::Copy($pb, 0, $pkt, 1 + $rem.Length + $topicBytes.Length, $pb.Length)
                    $stream.Write($pkt, 0, $pkt.Length)
                }
                if (([DateTime]::UtcNow - $lastPing).TotalSeconds -ge 15) {
                    $lastPing = [DateTime]::UtcNow
                    $stream.Write([byte[]]@(0xC0, 0x00), 0, 2)
                }
                while ($tcp.Available -gt 0) {
                    $hdr = $stream.ReadByte()
                    if ($hdr -lt 0) { break }
                    $mult = 1; $rLen = 0
                    for ($i = 0; $i -lt 4; $i++) {
                        $eb = $stream.ReadByte()
                        if ($eb -lt 0) { break }
                        $rLen += ($eb -band 127) * $mult
                        $mult *= 128
                        if (($eb -band 128) -eq 0) { break }
                    }
                    if ($rLen -gt 0) {
                        $body = New-Object byte[] $rLen
                        $off = 0
                        while ($off -lt $rLen) {
                            $r = $stream.Read($body, $off, $rLen - $off)
                            if ($r -le 0) { break }
                            $off += $r
                        }
                        if ((($hdr -band 0xF0) -eq 0x30) -and $body.Length -ge 2) {
                            $tLen = ([int]$body[0] -shl 8) -bor [int]$body[1]
                            $pos = 2 + $tLen
                            if ((($hdr -shr 1) -band 0x03) -gt 0) { $pos += 2 }
                            if ($pos -le $body.Length) {
                                $txt = [System.Text.Encoding]::UTF8.GetString($body, $pos, $body.Length - $pos)
                                $State.MqttInQueue.Enqueue($txt)
                            }
                        }
                    }
                }
                Start-Sleep -Milliseconds 20
            }
        } catch {}
        finally {
            if ($tcp) { try { $tcp.Close() } catch {} }
        }
        if (-not $State.Stop) { Start-Sleep -Milliseconds 1500 }
    }
}).AddArgument($Brokers).AddArgument($ClientId).AddArgument($MqttTopic).AddArgument($SyncState)
$MqttHandle = $MqttPs.BeginInvoke()

# Tier 1 Direct Unicast UDP (:7779) + Tier 2 LAN Multicast (:7778)
$DirectUdp = $null
try {
    $bindPort = if ($IsHost) { $UdpPort } else { 0 }
    try { $DirectUdp = New-Object System.Net.Sockets.UdpClient($bindPort) }
    catch { $DirectUdp = New-Object System.Net.Sockets.UdpClient(0) }
    try { $DirectUdp.Client.IOControl(-1744830452, [byte[]]@(0,0,0,0), $null) | Out-Null } catch {}
} catch { $DirectUdp = $null }

$LanUdp = $null
$McastAddr = [System.Net.IPAddress]::Parse("239.255.77.78")
$LanMcastEP = New-Object System.Net.IPEndPoint($McastAddr, 7778)
$LanBcastEP = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Broadcast, 7778)
try {
    $LanUdp = New-Object System.Net.Sockets.UdpClient
    $LanUdp.Client.SetSocketOption([System.Net.Sockets.SocketOptionLevel]::Socket, [System.Net.Sockets.SocketOptionName]::ReuseAddress, $true)
    $LanUdp.Client.Bind((New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 7778)))
    $LanUdp.EnableBroadcast = $true
    $LanUdp.MulticastLoopback = $true
    try { $LanUdp.JoinMulticastGroup($McastAddr) } catch {}
    try { $LanUdp.Client.IOControl(-1744830452, [byte[]]@(0,0,0,0), $null) | Out-Null } catch {}
} catch { $LanUdp = $null }

$Peers = @{}
$SeenEvents = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

function Forward-DirectToOthers([byte[]]$RawBytes, [string]$OriginPid) {
    if ((-not $IsHost) -or ($null -eq $DirectUdp)) { return }
    foreach ($k in $Peers.Keys) {
        if ($k -ne $OriginPid -and $null -ne $Peers[$k].DirectEP) {
            try { [void]$DirectUdp.Send($RawBytes, $RawBytes.Length, $Peers[$k].DirectEP) } catch {}
        }
    }
}

function Handle-IncomingPacket([string]$Msg, [bool]$IsFastUdp, $SenderEP) {
    if ([string]::IsNullOrWhiteSpace($Msg)) { return }
    $parts = $Msg.Trim() -split '\|'
    if ($parts.Count -lt 3) { return }
    $tag = $parts[0]
    if ($parts[1].ToLowerInvariant() -ne $RoomHash.ToLowerInvariant()) { return }
    $pidKey = $parts[2].Trim().ToLowerInvariant()
    if ((-not $pidKey) -or ($pidKey -eq $ClientId.ToLowerInvariant())) { return }

    if ($tag -eq "BYE") {
        $Peers.Remove($pidKey)
        if ($SenderEP) { Forward-DirectToOthers ([System.Text.Encoding]::UTF8.GetBytes($Msg)) $pidKey }
        return
    }
    if ($tag -eq "TRV" -and $parts.Count -ge 4) {
        $mp = Sanitize-MapPath $parts[3]
        if ($mp) {
            Write-Host "[Room:$NormRoom] Host started match -> traveling to $mp" -ForegroundColor Green
            try { [System.IO.File]::WriteAllText($IncomingTravelPath, $mp) } catch {}
        }
        if ($SenderEP) { Forward-DirectToOthers ([System.Text.Encoding]::UTF8.GetBytes($Msg)) $pidKey }
        return
    }
    if ($tag -eq "EVT" -and $parts.Count -ge 4) {
        $evBody = $parts[3].Trim()
        $ef = $evBody -split ','
        if ($ef.Count -ge 4) {
            $evId = $ef[1]
            $tCid = $ef[2].Trim().ToLowerInvariant()
            if ($SeenEvents.Add($evId)) {
                if ($tCid -eq "*" -or $tCid -eq $ClientId.ToLowerInvariant()) {
                    [System.Threading.Monitor]::Enter($SyncState.SyncRoot)
                    try { [void]$SyncState.InEvents.Add($evBody) }
                    finally { [System.Threading.Monitor]::Exit($SyncState.SyncRoot) }
                }
            }
        }
        if ($SenderEP) { Forward-DirectToOthers ([System.Text.Encoding]::UTF8.GetBytes($Msg)) $pidKey }
        return
    }
    if ($tag -eq "ST" -and $parts.Count -ge 7) {
        $pTeam = -1; [void][int]::TryParse($parts[4], [ref]$pTeam)
        $pHost = ($parts.Count -ge 8 -and $parts[7] -eq "1")
        $pMap  = if ($parts.Count -ge 9) { Sanitize-MapPath $parts[8] } else { "" }
        $pSeq  = 0L; if ($parts.Count -ge 10) { [void][long]::TryParse($parts[9], [ref]$pSeq) }
        $now = [DateTime]::UtcNow

        if (-not $Peers.ContainsKey($pidKey)) {
            $Peers[$pidKey] = @{
                PeerId = $pidKey; Name = "Player"; Team = -1; Hero = "Basil";
                StateCsv = "0,0,0,0,0,0,0,0,0"; IsHost = $false; CurrentMap = "";
                LastSeq = 0L; LastSeen = $now; LastFastSeen = [DateTime]::MinValue; DirectEP = $null
            }
            Write-Host "[Room:$NormRoom] Player joined: $($parts[3]) (#$($pidKey.Substring(0,4).ToUpper()))" -ForegroundColor Cyan
        } else {
            $pe = $Peers[$pidKey]
            if ($pSeq -gt 0 -and $pe.LastSeq -gt 0 -and $pSeq -le $pe.LastSeq -and (($now - $pe.LastSeen).TotalSeconds -lt 3.0)) {
                if ($IsFastUdp) { $pe.LastFastSeen = $now }
                if ($SenderEP) { $pe.DirectEP = $SenderEP }
                return
            }
            if ((-not $IsFastUdp) -and (($now - $pe.LastFastSeen).TotalSeconds -lt 2.0)) { return }
        }
        $pe = $Peers[$pidKey]
        $pe.Name = Sanitize-Token $parts[3] 20 "Player"
        $pe.Team = $pTeam
        $pe.Hero = Sanitize-Token $parts[5] 20 "Basil"
        $pe.StateCsv = $parts[6]
        $pe.IsHost = $pHost
        $pe.CurrentMap = $pMap
        if ($pSeq -gt 0) { $pe.LastSeq = $pSeq }
        $pe.LastSeen = $now
        if ($IsFastUdp) { $pe.LastFastSeen = $now }
        if ($SenderEP) {
            $pe.DirectEP = $SenderEP
            Forward-DirectToOthers ([System.Text.Encoding]::UTF8.GetBytes($Msg)) $pidKey
        }
    }
}

function Send-FastUdp([string]$PayloadStr) {
    $b = [System.Text.Encoding]::UTF8.GetBytes($PayloadStr)
    if ($DirectUdp) {
        if ($DirectTargetEP) { try { [void]$DirectUdp.Send($b, $b.Length, $DirectTargetEP) } catch {} }
        foreach ($pe in $Peers.Values) {
            if ($pe.DirectEP -and ((-not $DirectTargetEP) -or (-not $pe.DirectEP.Equals($DirectTargetEP)))) {
                try { [void]$DirectUdp.Send($b, $b.Length, $pe.DirectEP) } catch {}
            }
        }
    }
    if ($LanUdp) {
        try { [void]$LanUdp.Send($b, $b.Length, $LanMcastEP) } catch {}
        try { [void]$LanUdp.Send($b, $b.Length, $LanBcastEP) } catch {}
    }
}

$ParentEverSeen = ($GamePid -gt 0 -and $null -ne (Get-Process -Id $GamePid -ErrorAction SilentlyContinue))
$LastLocalPayload = if ($MyTeam -eq 2) { "0|0|0|0|0|0|0|0|2" } else { "0|0|0|0|0|0|0|0|0" }
$MyCurrentMap = ""
$LastFollowedMap = ""
$LastFollowUtc = [DateTime]::MinValue
$LastRosterSnap = $null
$LocalSeq = 1L
$Tick = 0
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

try {
    while (-not $SyncState.Stop) {
        $Tick++
        if ($GamePid -eq 0 -and ($Tick % 20 -eq 0) -and (Test-Path -LiteralPath $GamePidPath)) {
            $rawP = (Get-Content -LiteralPath $GamePidPath -TotalCount 1 -ErrorAction SilentlyContinue)
            $parsedP = 0
            if ($rawP -and [int]::TryParse($rawP.Trim(), [ref]$parsedP) -and $parsedP -gt 0) { $GamePid = $parsedP }
        }
        if ($GamePid -gt 0 -and ($Tick % 30 -eq 0)) {
            $gp = Get-Process -Id $GamePid -ErrorAction SilentlyContinue
            if ($gp) { $ParentEverSeen = $true }
            elseif ($ParentEverSeen) { break }
        }

        if (($Tick % 10 -eq 0) -and (Test-Path -LiteralPath $LocalMetaPath)) {
            foreach ($ml in [System.IO.File]::ReadAllLines($LocalMetaPath)) {
                $eq = $ml.IndexOf('=')
                if ($eq -gt 0) {
                    $mk = $ml.Substring(0, $eq).Trim()
                    $mv = $ml.Substring($eq + 1).Trim()
                    if ($mk -eq "TEAM") {
                        $mt = -1
                        if ([int]::TryParse($mv, [ref]$mt) -and ($mt -in @(-1, 0, 1, 2))) { $MyTeam = $mt }
                    } elseif ($mk -eq "HERO" -and $mv) {
                        $SafeHero = Sanitize-Token (($mv -split '\s+')[0]) 20 $SafeHero
                    }
                }
            }
        }

        # Drain Direct UDP, LAN UDP & MQTT Inbound
        if ($DirectUdp) {
            while ($DirectUdp.Available -gt 0) {
                $rep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
                $rb = $DirectUdp.Receive([ref]$rep)
                if ($rb -and $rb.Length -gt 0) { Handle-IncomingPacket ([System.Text.Encoding]::UTF8.GetString($rb)) $true $rep }
            }
        }
        if ($LanUdp) {
            while ($LanUdp.Available -gt 0) {
                $rep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
                $rb = $LanUdp.Receive([ref]$rep)
                if ($rb -and $rb.Length -gt 0) { Handle-IncomingPacket ([System.Text.Encoding]::UTF8.GetString($rb)) $true $null }
            }
        }
        while ($SyncState.MqttInQueue.Count -gt 0) {
            $mTxt = [string]$SyncState.MqttInQueue.Dequeue()
            Handle-IncomingPacket $mTxt $false $null
        }

        $eventsNow = @()
        [System.Threading.Monitor]::Enter($SyncState.SyncRoot)
        try {
            $pipeLive = $SyncState.PipeActive
            $pipeLocal = $SyncState.LatestLocal
            for ($i = $SyncState.OutEvents.Count - 1; $i -ge 0; $i--) {
                $item = $SyncState.OutEvents[$i]
                $eventsNow += [string]$item[0]
                if ([int]$item[1] -le 1) { $SyncState.OutEvents.RemoveAt($i) }
                else { $item[1] = [int]$item[1] - 1 }
            }
        } finally {
            [System.Threading.Monitor]::Exit($SyncState.SyncRoot)
        }

        if ($pipeLocal) { $LastLocalPayload = $pipeLocal }
        elseif ((-not $pipeLive) -and (Test-Path -LiteralPath $LocalStatePath)) {
            try {
                $l = Get-Content -LiteralPath $LocalStatePath -TotalCount 1 -ErrorAction SilentlyContinue
                if ($l) { $LastLocalPayload = $l.Trim() }
            } catch {}
        }

        if (($Tick % 8 -eq 0) -and (Test-Path -LiteralPath $CurrentMapPath)) {
            try {
                $cm = [System.IO.File]::ReadAllText($CurrentMapPath).Trim()
                if ($cm) { $MyCurrentMap = Sanitize-MapPath $cm }
            } catch {}
        }

        if (($Tick % 6 -eq 0) -and (Test-Path -LiteralPath $OutgoingTravelPath)) {
            try {
                $mp = Sanitize-MapPath ([System.IO.File]::ReadAllText($OutgoingTravelPath))
                Remove-Item -LiteralPath $OutgoingTravelPath -Force -ErrorAction SilentlyContinue
                if ($mp) {
                    $MyCurrentMap = $mp
                    $trv = "TRV|$RoomHash|$ClientId|$mp"
                    Send-FastUdp $trv
                    if ($SyncState.MqttOutQueue.Count -lt 64) { $SyncState.MqttOutQueue.Enqueue($trv) }
                }
            } catch {}
        }

        $stateCsv = Normalize-StateCsv $LastLocalPayload
        $seqNow = $LocalSeq; $LocalSeq++
        $wire = "ST|$RoomHash|$ClientId|$SafeName|$MyTeam|$SafeHero|$stateCsv|$(if ($IsHost) { '1' } else { '0' })|$MyCurrentMap|$seqNow"

        foreach ($evPay in $eventsNow) {
            $evWire = "EVT|$RoomHash|$ClientId|$evPay"
            Send-FastUdp $evWire
            if ($SyncState.MqttOutQueue.Count -lt 64) { $SyncState.MqttOutQueue.Enqueue($evWire) }
        }

        Send-FastUdp $wire
        $nowUtc = [DateTime]::UtcNow
        $allFast = ($Peers.Count -gt 0)
        foreach ($pe in $Peers.Values) {
            if (($nowUtc - $pe.LastFastSeen).TotalSeconds -gt 2.5) { $allFast = $false; break }
        }
        if ($allFast) {
            if ($Tick % 28 -eq 0 -and $SyncState.MqttOutQueue.Count -lt 32) { $SyncState.MqttOutQueue.Enqueue($wire) }
        } else {
            if ($Tick % 2 -eq 0 -and $SyncState.MqttOutQueue.Count -lt 32) { $SyncState.MqttOutQueue.Enqueue($wire) }
        }

        # Prune stale peers, disambiguate duplicate names, write lobby_roster.txt
        $staleKeys = @()
        foreach ($k in $Peers.Keys) {
            if (($nowUtc - $Peers[$k].LastSeen).TotalSeconds -gt 8.0) { $staleKeys += $k }
        }
        foreach ($sk in $staleKeys) { $Peers.Remove($sk) }

        $allIds = (@($ClientId.ToLowerInvariant()) + @($Peers.Keys)) | Sort-Object
        $slotMap = @{}
        for ($i = 0; $i -lt $allIds.Count; $i++) { $slotMap[$allIds[$i]] = $i + 1 }
        $mySlot = $slotMap[$ClientId.ToLowerInvariant()]

        $nameCounts = @{ $SafeName.ToLowerInvariant() = 1 }
        foreach ($pe in $Peers.Values) {
            $lk = $pe.Name.ToLowerInvariant()
            $nameCounts[$lk] = $(if ($nameCounts.ContainsKey($lk)) { $nameCounts[$lk] + 1 } else { 1 })
        }

        $remoteChunks = New-Object System.Collections.Generic.List[string]
        $rosterSb = New-Object System.Text.StringBuilder
        $hostArenaMap = ""
        foreach ($pk in ($Peers.Keys | Sort-Object)) {
            $pe = $Peers[$pk]
            $uid = "0000000000000000000000" + $pk.PadRight(10, '0').Substring(0, 10)
            [void]$rosterSb.AppendLine("$uid|$($pe.Name)|$($pe.Team)|$($pe.Hero)|$(if ($pe.IsHost) { '1' } else { '0' })|$($pe.CurrentMap)")

            if ($pe.CurrentMap -and $pe.CurrentMap.StartsWith("/Game/", [System.StringComparison]::OrdinalIgnoreCase) -and ($pe.CurrentMap.IndexOf("MainMenu", [System.StringComparison]::OrdinalIgnoreCase) -lt 0)) {
                if ($pe.IsHost -or (-not $hostArenaMap)) { $hostArenaMap = $pe.CurrentMap }
            }
            if ($pe.Team -eq 2) { continue }
            $disp = if ($nameCounts[$pe.Name.ToLowerInvariant()] -gt 1) { "$($pe.Name) #$($pk.Substring(0,4).ToUpper())" } else { $pe.Name }
            $pSlot = $slotMap[$pk]
            $effTeam = if ($pe.Team -in @(0, 1)) { $pe.Team } else { $(if (($pSlot % 2) -eq 0) { 1 } else { 0 }) }
            $remoteChunks.Add("$pk,$pSlot,$disp,$effTeam,$($pe.Hero),$($pe.StateCsv)")
        }

        $remoteList = ($remoteChunks -join ";")
        $newRoster = $rosterSb.ToString()
        if (($newRoster -ne $LastRosterSnap) -or ($Tick % 40 -eq 0)) {
            $LastRosterSnap = $newRoster
            try { [System.IO.File]::WriteAllText($LobbyRosterPath, $newRoster, $Utf8NoBom) } catch {}
        }

        if ((-not $IsHost) -and $hostArenaMap) {
            $alreadyThere = ($MyCurrentMap -and $MyCurrentMap.Equals($hostArenaMap, [System.StringComparison]::OrdinalIgnoreCase))
            $recent = ($LastFollowedMap.Equals($hostArenaMap, [System.StringComparison]::OrdinalIgnoreCase) -and (($nowUtc - $LastFollowUtc).TotalSeconds -lt 15.0))
            if ((-not $alreadyThere) -and (-not $recent)) {
                $LastFollowedMap = $hostArenaMap
                $LastFollowUtc = $nowUtc
                try { [System.IO.File]::WriteAllText($IncomingTravelPath, $hostArenaMap, $Utf8NoBom) } catch {}
            }
        }

        [System.Threading.Monitor]::Enter($SyncState.SyncRoot)
        try {
            $SyncState.MySlot = $mySlot
            $SyncState.RemoteList = $remoteList
            $pipeNow = $SyncState.PipeActive
        } finally {
            [System.Threading.Monitor]::Exit($SyncState.SyncRoot)
        }

        if (-not $pipeNow) {
            try {
                [System.IO.File]::WriteAllText($RemoteTmpPath, "$mySlot`n$remoteList`n$NormRoom`n", $Utf8NoBom)
                Move-Item -LiteralPath $RemoteTmpPath -Destination $RemoteStatePath -Force
            } catch {}
        }

        Start-Sleep -Milliseconds 35
    }
} finally {
    $SyncState.Stop = $true
    $bye = "BYE|$RoomHash|$ClientId"
    try { Send-FastUdp $bye } catch {}
    if ($DirectUdp) { try { $DirectUdp.Close() } catch {} }
    if ($LanUdp) { try { $LanUdp.Close() } catch {} }
    try { $PipePs.Dispose() } catch {}
    try { $MqttPs.Dispose() } catch {}
}
