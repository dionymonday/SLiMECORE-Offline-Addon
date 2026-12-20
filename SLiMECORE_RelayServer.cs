using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

/// <summary>
/// SLiMECORE Multi-Room UDP Relay Server (100+ Concurrent Players across 3v3 Rooms)
/// Supports:
///   - roomCode = "AUTO"  -> Quick-Match (auto-fills 6-player 3v3 public rooms & balances teams)
///   - roomCode = <CODE>  -> Private/Public room (up to 6 players + unlimited invisible Spectators on Team 2)
///   - Synced Bug/Crash Collector:
///       * Any player or spectator pressing F11 (or crashing) triggers DUMP_NOW across all clients in the room.
///       * Clients stream compressed diagnostic bundles over UDP 7777 -> saved to BugReports\<RoomCode>\<EventId>\
///         and auto-bundled into BugReports\SLiMECORE_MatchReport_<RoomCode>_<EventId>.zip
/// </summary>
public class SLiMECORE_RelayServer
{
    private class PlayerEntry
    {
        public string RoomCode;
        public int Slot;
        public string ClientId;
        public string PlayerName;
        public int Team; // 0 = Team 1, 1 = Team 2, 2 = Spectator (invisible, does not use a player slot)
        public bool IsSpectator;
        public string Hero;
        public IPEndPoint EndPoint;
        public DateTime LastSeenUtc;
        public string LatestStatePayload;
        public long PacketsReceived;
    }

    private class RoomEntry
    {
        public string Code;
        public string DisplayName;
        public string MapName;
        public bool IsPublic;
        public DateTime CreatedUtc;
        public Dictionary<string, PlayerEntry> Players = new Dictionary<string, PlayerEntry>();
        public Dictionary<string, PlayerEntry> Spectators = new Dictionary<string, PlayerEntry>();
    }

    private class IncomingReport
    {
        public string EventId;
        public string ClientId;
        public string RoomCode;
        public string PlayerName;
        public int Slot;
        public int Team;
        public string Reason;
        public int TotalChunks;
        public Dictionary<int, string> Chunks = new Dictionary<int, string>();
        public DateTime StartedUtc;
    }

    private static readonly object _lock = new object();
    private static readonly Dictionary<string, RoomEntry> _rooms = new Dictionary<string, RoomEntry>(StringComparer.OrdinalIgnoreCase);
    private static readonly Dictionary<string, PlayerEntry> _clientIndex = new Dictionary<string, PlayerEntry>();
    private static readonly Dictionary<string, IncomingReport> _incomingReports = new Dictionary<string, IncomingReport>();
    private static readonly Queue<string> _flightLog = new Queue<string>();
    private static readonly int MAX_FLIGHT_LOG_LINES = 400;
    private static int _autoRoomCounter = 1;
    private static int _specSlotCounter = 101;
    private static readonly int MAX_PLAYERS_PER_ROOM = 6;
    private static volatile bool _running = true;
    private static string _reportsRootDir;

    public static void Main(string[] args)
    {
        int port = 7777;
        _reportsRootDir = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "BugReports");

        for (int i = 0; i < args.Length; i++)
        {
            if ((args[i] == "--port" || args[i] == "-p") && i + 1 < args.Length)
            {
                int parsed;
                if (int.TryParse(args[i + 1], out parsed) && parsed > 0 && parsed < 65536)
                    port = parsed;
            }
            else if (args[i] == "--reports-dir" && i + 1 < args.Length)
            {
                _reportsRootDir = args[++i];
            }
        }

        try { Directory.CreateDirectory(_reportsRootDir); } catch { }

        Console.Title = "SLiMECORE Multi-Room Relay Server (UDP :" + port + ")";
        Console.WriteLine("======================================================================");
        Console.WriteLine("      SLiMECORE MULTI-ROOM UDP RELAY SERVER (100+ PLAYERS READY)      ");
        Console.WriteLine("======================================================================");
        Console.WriteLine("  Listening Port : UDP " + port);
        Console.WriteLine("  Room Size      : " + MAX_PLAYERS_PER_ROOM + " players (3v3) + Unlimited Spectators (Team 2)");
        Console.WriteLine("  Matchmaking    : AUTO (Quick-Match) + Custom Room Codes");
        Console.WriteLine("  Host Mode      : Dedicated Relay (0% GPU - no game window needed)");
        Console.WriteLine("  Bug Collector  : Auto-saves F11 & Crash reports -> " + _reportsRootDir);
        Console.WriteLine("======================================================================");
        Console.WriteLine();

        LogEvent("Relay server started on UDP :" + port);

        UdpClient udp = null;
        try
        {
            udp = new UdpClient(new IPEndPoint(IPAddress.Any, port));
            try
            {
                const int SIO_UDP_CONNRESET = -1744830452;
                udp.Client.IOControl((IOControlCode)SIO_UDP_CONNRESET, new byte[] { 0, 0, 0, 0 }, null);
            }
            catch { }
        }
        catch (Exception ex)
        {
            Console.WriteLine("[ERROR] Could not bind UDP port " + port + ": " + ex.Message);
            return;
        }

        Console.CancelKeyPress += (s, e) =>
        {
            e.Cancel = true;
            _running = false;
            try { udp.Close(); } catch { }
        };

        // Background timeout cleanup + live status dashboard
        Thread statusThread = new Thread(() =>
        {
            int tick = 0;
            while (_running)
            {
                Thread.Sleep(1000);
                tick++;
                DateTime now = DateTime.UtcNow;
                int totalPlayers = 0;
                int totalSpecs = 0;
                int totalRooms = 0;
                StringBuilder summary = new StringBuilder();

                lock (_lock)
                {
                    List<string> expiredClients = new List<string>();
                    foreach (var kv in _clientIndex)
                    {
                        if ((now - kv.Value.LastSeenUtc).TotalSeconds > 10.0)
                        {
                            expiredClients.Add(kv.Key);
                        }
                    }

                    foreach (string cid in expiredClients)
                    {
                        RemoveClientLocked(cid, "timeout");
                    }

                    // Clean up stale partial report uploads (> 45s old)
                    List<string> staleReports = new List<string>();
                    foreach (var kv in _incomingReports)
                    {
                        if ((now - kv.Value.StartedUtc).TotalSeconds > 45.0)
                            staleReports.Add(kv.Key);
                    }
                    foreach (string k in staleReports) _incomingReports.Remove(k);

                    foreach (var c in _clientIndex.Values)
                    {
                        if (c.IsSpectator) totalSpecs++;
                        else totalPlayers++;
                    }
                    totalRooms = _rooms.Count;

                    if (tick % 5 == 0 && (totalPlayers > 0 || totalSpecs > 0))
                    {
                        foreach (var r in _rooms.Values)
                        {
                            string specStr = r.Spectators.Count > 0 ? (" + " + r.Spectators.Count + " spec") : "";
                            summary.AppendFormat("  Room [{0}] \"{1}\" ({2}/{3}{4}, {5}): ",
                                r.Code, r.DisplayName, r.Players.Count, MAX_PLAYERS_PER_ROOM, specStr, r.IsPublic ? "Public" : "Private");
                            bool first = true;
                            foreach (var p in r.Players.Values)
                            {
                                if (!first) summary.Append(", ");
                                first = false;
                                summary.AppendFormat("{0}(T{1})", p.PlayerName, p.Team);
                            }
                            foreach (var sp in r.Spectators.Values)
                            {
                                if (!first) summary.Append(", ");
                                first = false;
                                summary.AppendFormat("{0}(SPEC)", sp.PlayerName);
                            }
                            summary.AppendLine();
                        }
                    }

                    // Clean up empty rooms older than 60s
                    List<string> emptyRooms = new List<string>();
                    foreach (var r in _rooms.Values)
                    {
                        if (r.Players.Count == 0 && r.Spectators.Count == 0 && (now - r.CreatedUtc).TotalSeconds > 60.0)
                            emptyRooms.Add(r.Code);
                    }
                    foreach (string rc in emptyRooms) _rooms.Remove(rc);
                }

                if (tick % 5 == 0 && (totalPlayers > 0 || totalSpecs > 0))
                {
                    Console.WriteLine(string.Format("[{0:HH:mm:ss}] Online: {1} player(s), {2} spectator(s) across {3} room(s)\n{4}",
                        DateTime.Now, totalPlayers, totalSpecs, totalRooms, summary.ToString().TrimEnd()));
                }
            }
        });
        statusThread.IsBackground = true;
        statusThread.Start();

        IPEndPoint remoteEP = new IPEndPoint(IPAddress.Any, 0);
        while (_running)
        {
            try
            {
                byte[] data = udp.Receive(ref remoteEP);
                if (data == null || data.Length == 0) continue;

                string msg = Encoding.UTF8.GetString(data).Trim();
                if (msg.Length == 0) continue;

                // Protocol v2.1 (Multi-Room + Spectator + Synced Bug Collector):
                //   HELLO|clientId|roomCode|playerName|team|hero
                //   STATE|clientId|roomCode|playerName|team|hero|x|y|z|yaw|pitch|vx|vy|vz|flags
                //   BYE|clientId
                //   STATS
                //   LIST
                //   CREATE|code|displayName|mapName|isPublic(1/0)
                //   BOOKMARK|clientId|roomCode|eventId|reason
                //   REP_START|eventId|clientId|roomCode|playerName|slot|team|reason|totalChunks
                //   REP_DATA|eventId|clientId|chunkIndex|base64Chunk
                //   REP_END|eventId|clientId

                string[] parts = msg.Split('|');
                if (parts.Length < 1) continue;
                string cmd = parts[0];

                if (cmd == "STATS")
                {
                    string statsResp;
                    lock (_lock)
                    {
                        int pCount = 0;
                        foreach (var c in _clientIndex.Values) if (!c.IsSpectator) pCount++;
                        statsResp = "STATS|" + pCount + "|" + _rooms.Count;
                    }
                    byte[] sb = Encoding.UTF8.GetBytes(statsResp);
                    udp.Send(sb, sb.Length, remoteEP);
                    continue;
                }

                if (cmd == "LIST")
                {
                    // Response: ROOMS|code,displayName,mapName,playerCount,maxPlayers;...
                    StringBuilder sb = new StringBuilder();
                    sb.Append("ROOMS|");
                    lock (_lock)
                    {
                        bool first = true;
                        foreach (var r in _rooms.Values)
                        {
                            if (!r.IsPublic) continue;
                            if (!first) sb.Append(";");
                            first = false;
                            sb.Append(r.Code).Append(",")
                              .Append(r.DisplayName).Append(",")
                              .Append(r.MapName).Append(",")
                              .Append(r.Players.Count).Append(",")
                              .Append(MAX_PLAYERS_PER_ROOM);
                        }
                    }
                    byte[] respBytes = Encoding.UTF8.GetBytes(sb.ToString());
                    udp.Send(respBytes, respBytes.Length, remoteEP);
                    continue;
                }

                if (cmd == "CREATE")
                {
                    string code = parts.Length > 1 && parts[1].Length > 0 ? Sanitize(parts[1]).ToUpperInvariant() : ("ROOM-" + (_autoRoomCounter++));
                    string displayName = parts.Length > 2 && parts[2].Length > 0 ? Sanitize(parts[2]) : code;
                    string mapName = parts.Length > 3 && parts[3].Length > 0 ? Sanitize(parts[3]) : "Siege Arena";
                    bool isPublic = !(parts.Length > 4 && parts[4].Trim() == "0");

                    lock (_lock)
                    {
                        RoomEntry existing;
                        if (!_rooms.TryGetValue(code, out existing))
                        {
                            _rooms[code] = new RoomEntry
                            {
                                Code = code,
                                DisplayName = displayName,
                                MapName = mapName,
                                IsPublic = isPublic,
                                CreatedUtc = DateTime.UtcNow
                            };
                            LogEvent(string.Format("[*] Created {0} room [{1}] \"{2}\" ({3})",
                                isPublic ? "Public" : "Private", code, displayName, mapName));
                        }
                        else
                        {
                            existing.DisplayName = displayName;
                            existing.MapName = mapName;
                            existing.IsPublic = isPublic;
                        }
                    }
                    byte[] okBytes = Encoding.UTF8.GetBytes("CREATED|" + code);
                    udp.Send(okBytes, okBytes.Length, remoteEP);
                    continue;
                }

                if (cmd == "BOOKMARK" && parts.Length >= 5)
                {
                    string cid = Sanitize(parts[1]);
                    string rCode = Sanitize(parts[2]).ToUpperInvariant();
                    string eventId = SanitizePathToken(parts[3]);
                    string reason = Sanitize(parts[4]);

                    List<IPEndPoint> targets = new List<IPEndPoint>();
                    string triggerName = cid;
                    string relayLogCopy = null;

                    lock (_lock)
                    {
                        PlayerEntry pe;
                        if (_clientIndex.TryGetValue(cid, out pe))
                        {
                            triggerName = pe.PlayerName;
                            if (string.IsNullOrEmpty(rCode) || rCode == "AUTO") rCode = pe.RoomCode;
                        }

                        LogEvent(string.Format("[!] BOOKMARK/EVENT [{0}] in room [{1}] triggered by {2}: {3}",
                            eventId, rCode, triggerName, reason));

                        RoomEntry room;
                        if (_rooms.TryGetValue(rCode, out room))
                        {
                            foreach (var p in room.Players.Values)
                                if (p.EndPoint != null) targets.Add(p.EndPoint);
                            foreach (var sp in room.Spectators.Values)
                                if (sp.EndPoint != null) targets.Add(sp.EndPoint);
                        }

                        relayLogCopy = BuildRelaySnapshotLocked(rCode, eventId, triggerName, reason);
                    }

                    // Save relay flight recorder snapshot immediately
                    SaveRelaySnapshot(rCode, eventId, relayLogCopy);

                    // Broadcast DUMP_NOW to everyone in the room (all 6 players + spectators)
                    byte[] dumpCmd = Encoding.UTF8.GetBytes("DUMP_NOW|" + eventId + "|" + Sanitize(triggerName) + "|" + reason);
                    foreach (var ep in targets)
                    {
                        try { udp.Send(dumpCmd, dumpCmd.Length, ep); } catch { }
                    }
                    continue;
                }

                if (cmd == "REP_START" && parts.Length >= 9)
                {
                    string eventId = SanitizePathToken(parts[1]);
                    string cid = SanitizePathToken(parts[2]);
                    string rCode = SanitizePathToken(parts[3]).ToUpperInvariant();
                    string pName = SanitizePathToken(parts[4]);
                    int slot = 0; int.TryParse(parts[5], out slot);
                    int team = 0; int.TryParse(parts[6], out team);
                    string reason = Sanitize(parts[7]);
                    int totalChunks = 0; int.TryParse(parts[8], out totalChunks);

                    if (totalChunks > 0 && totalChunks <= 2000)
                    {
                        string key = eventId + "|" + cid;
                        lock (_lock)
                        {
                            _incomingReports[key] = new IncomingReport
                            {
                                EventId = eventId,
                                ClientId = cid,
                                RoomCode = string.IsNullOrEmpty(rCode) ? "UNKNOWN" : rCode,
                                PlayerName = string.IsNullOrEmpty(pName) ? cid : pName,
                                Slot = slot,
                                Team = team,
                                Reason = reason,
                                TotalChunks = totalChunks,
                                StartedUtc = DateTime.UtcNow
                            };
                        }
                        byte[] ack = Encoding.UTF8.GetBytes("REP_READY|" + eventId);
                        try { udp.Send(ack, ack.Length, remoteEP); } catch { }
                    }
                    continue;
                }

                if (cmd == "REP_DATA" && parts.Length >= 5)
                {
                    string eventId = SanitizePathToken(parts[1]);
                    string cid = SanitizePathToken(parts[2]);
                    int idx = -1; int.TryParse(parts[3], out idx);
                    string b64 = parts[4];
                    string key = eventId + "|" + cid;

                    lock (_lock)
                    {
                        IncomingReport rep;
                        if (_incomingReports.TryGetValue(key, out rep) && idx >= 0 && idx < rep.TotalChunks)
                        {
                            rep.Chunks[idx] = b64;
                        }
                    }
                    continue;
                }

                if (cmd == "REP_END" && parts.Length >= 3)
                {
                    string eventId = SanitizePathToken(parts[1]);
                    string cid = SanitizePathToken(parts[2]);
                    string key = eventId + "|" + cid;

                    IncomingReport completed = null;
                    List<int> missing = null;

                    lock (_lock)
                    {
                        IncomingReport rep;
                        if (_incomingReports.TryGetValue(key, out rep))
                        {
                            missing = new List<int>();
                            for (int i = 0; i < rep.TotalChunks; i++)
                            {
                                if (!rep.Chunks.ContainsKey(i)) missing.Add(i);
                            }
                            if (missing.Count == 0)
                            {
                                completed = rep;
                                _incomingReports.Remove(key);
                            }
                        }
                    }

                    if (completed != null)
                    {
                        SaveCompletedReport(completed);
                        byte[] ok = Encoding.UTF8.GetBytes("REP_OK|" + eventId);
                        try { udp.Send(ok, ok.Length, remoteEP); } catch { }
                    }
                    else if (missing != null && missing.Count > 0)
                    {
                        // Ask client to resend up to 20 missing chunk indices at a time
                        StringBuilder ms = new StringBuilder();
                        ms.Append("REP_MISS|").Append(eventId).Append("|");
                        int lim = Math.Min(missing.Count, 20);
                        for (int i = 0; i < lim; i++)
                        {
                            if (i > 0) ms.Append(",");
                            ms.Append(missing[i]);
                        }
                        byte[] missBytes = Encoding.UTF8.GetBytes(ms.ToString());
                        try { udp.Send(missBytes, missBytes.Length, remoteEP); } catch { }
                    }
                    continue;
                }

                if (parts.Length < 2) continue;
                string clientId = parts[1];

                if (cmd == "BYE")
                {
                    lock (_lock) { RemoveClientLocked(clientId, "left"); }
                    continue;
                }

                if (cmd == "HELLO" || cmd == "STATE")
                {
                    string reqRoom = parts.Length > 2 && parts[2].Length > 0 ? Sanitize(parts[2]).ToUpperInvariant() : "AUTO";
                    string playerName = parts.Length > 3 && parts[3].Length > 0 ? Sanitize(parts[3]) : ("Player_" + clientId.Substring(0, Math.Min(4, clientId.Length)));
                    int reqTeam = -1;
                    if (parts.Length > 4) int.TryParse(parts[4], out reqTeam);
                    string hero = parts.Length > 5 && parts[5].Length > 0 ? Sanitize(parts[5]) : "Basil";
                    bool isSpec = (reqTeam == 2);

                    string statePayload = null;
                    if (cmd == "STATE" && parts.Length >= 15)
                    {
                        statePayload = string.Join(",", parts, 6, 9);
                    }

                    string snapshot = null;

                    lock (_lock)
                    {
                        PlayerEntry entry;
                        RoomEntry room = null;

                        if (!_clientIndex.TryGetValue(clientId, out entry))
                        {
                            room = FindOrCreateRoomLocked(reqRoom, isSpec);
                            if (room == null)
                            {
                                byte[] full = Encoding.UTF8.GetBytes("FULL|" + reqRoom);
                                udp.Send(full, full.Length, remoteEP);
                                continue;
                            }

                            int assignedTeam = isSpec ? 2 : ((reqTeam == 0 || reqTeam == 1) ? reqTeam : PickBalancedTeamLocked(room));
                            int assignedSlot = isSpec ? (_specSlotCounter++) : FindFreeSlotLocked(room);

                            entry = new PlayerEntry
                            {
                                RoomCode = room.Code,
                                Slot = assignedSlot,
                                ClientId = clientId,
                                PlayerName = playerName,
                                Team = assignedTeam,
                                IsSpectator = isSpec,
                                Hero = isSpec ? "Spectator" : hero,
                                EndPoint = new IPEndPoint(remoteEP.Address, remoteEP.Port),
                                LastSeenUtc = DateTime.UtcNow,
                                LatestStatePayload = statePayload ?? "0,0,0,0,0,0,0,0,0",
                                PacketsReceived = 1
                            };

                            if (isSpec)
                                room.Spectators[clientId] = entry;
                            else
                                room.Players[clientId] = entry;

                            _clientIndex[clientId] = entry;

                            if (isSpec)
                            {
                                LogEvent(string.Format("[+] {0} joined [{1}] as SPECTATOR (Slot {2}) | Players: {3}/{4}, Specs: {5}",
                                    entry.PlayerName, room.Code, entry.Slot, room.Players.Count, MAX_PLAYERS_PER_ROOM, room.Spectators.Count));
                            }
                            else
                            {
                                LogEvent(string.Format("[+] {0} joined [{1}] (Slot {2}, Team {3}, {4}) | Room: {5}/{6}",
                                    entry.PlayerName, room.Code, entry.Slot, entry.Team, entry.Hero, room.Players.Count, MAX_PLAYERS_PER_ROOM));
                            }
                        }
                        else
                        {
                            entry.EndPoint = new IPEndPoint(remoteEP.Address, remoteEP.Port);
                            entry.LastSeenUtc = DateTime.UtcNow;
                            entry.PlayerName = playerName;
                            entry.PacketsReceived++;
                            if (!entry.IsSpectator)
                            {
                                entry.Hero = hero;
                                if (statePayload != null) entry.LatestStatePayload = statePayload;
                            }
                            _rooms.TryGetValue(entry.RoomCode, out room);
                        }

                        if (room != null)
                        {
                            // Both players and spectators receive snapshots of all active players (spectators stay invisible)
                            StringBuilder sb = new StringBuilder();
                            sb.Append("SNAP|").Append(entry.Slot).Append("|").Append(room.Code).Append("|").Append(entry.Team).Append("|");
                            bool first = true;
                            foreach (var other in room.Players.Values)
                            {
                                if (other.ClientId == clientId) continue;
                                if (!first) sb.Append(";");
                                first = false;
                                sb.Append(other.ClientId).Append(",")
                                  .Append(other.Slot).Append(",")
                                  .Append(other.PlayerName).Append(",")
                                  .Append(other.Team).Append(",")
                                  .Append(other.Hero).Append(",")
                                  .Append(other.LatestStatePayload);
                            }
                            snapshot = sb.ToString();
                        }
                    }

                    if (snapshot != null)
                    {
                        byte[] resp = Encoding.UTF8.GetBytes(snapshot);
                        udp.Send(resp, resp.Length, remoteEP);
                    }
                }
            }
            catch (SocketException)
            {
                if (!_running) break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
            catch (Exception ex)
            {
                Console.WriteLine("[WARN] Packet error: " + ex.Message);
            }
        }
    }

    private static void LogEvent(string text)
    {
        string line = string.Format("[{0:yyyy-MM-dd HH:mm:ss} UTC] {1}", DateTime.UtcNow, text);
        Console.WriteLine(string.Format("[{0:HH:mm:ss}] {1}", DateTime.Now, text));
        lock (_flightLog)
        {
            _flightLog.Enqueue(line);
            while (_flightLog.Count > MAX_FLIGHT_LOG_LINES)
                _flightLog.Dequeue();
        }
    }

    private static string BuildRelaySnapshotLocked(string roomCode, string eventId, string triggerName, string reason)
    {
        StringBuilder sb = new StringBuilder();
        sb.AppendLine("============================================================");
        sb.AppendLine("SLiMECORE RELAY SERVER FLIGHT RECORDER");
        sb.AppendLine("============================================================");
        sb.AppendLine("UTC Time     : " + DateTime.UtcNow.ToString("yyyy-MM-dd HH:mm:ss.fff") + "Z");
        sb.AppendLine("Event ID     : " + eventId);
        sb.AppendLine("Room Code    : " + roomCode);
        sb.AppendLine("Triggered By : " + triggerName);
        sb.AppendLine("Reason       : " + reason);
        sb.AppendLine();
        sb.AppendLine("--- ROOM ROSTER ---");
        RoomEntry room;
        if (_rooms.TryGetValue(roomCode, out room))
        {
            sb.AppendLine(string.Format("Room: {0} (\"{1}\") | Map: {2} | Players: {3}/{4} | Spectators: {5}",
                room.Code, room.DisplayName, room.MapName, room.Players.Count, MAX_PLAYERS_PER_ROOM, room.Spectators.Count));
            foreach (var p in room.Players.Values)
            {
                double age = (DateTime.UtcNow - p.LastSeenUtc).TotalSeconds;
                sb.AppendLine(string.Format("  Slot {0} | {1} | Team {2} | Hero={3} | Pkts={4} | LastSeen={5:0.00}s | State={6}",
                    p.Slot, p.PlayerName, p.Team, p.Hero, p.PacketsReceived, age, p.LatestStatePayload));
            }
            foreach (var sp in room.Spectators.Values)
            {
                double age = (DateTime.UtcNow - sp.LastSeenUtc).TotalSeconds;
                sb.AppendLine(string.Format("  SPEC {0} | {1} | Pkts={2} | LastSeen={3:0.00}s",
                    sp.Slot, sp.PlayerName, sp.PacketsReceived, age));
            }
        }
        else
        {
            sb.AppendLine("(Room not currently active on relay)");
        }

        sb.AppendLine();
        sb.AppendLine("--- RECENT RELAY EVENTS ---");
        lock (_flightLog)
        {
            foreach (string line in _flightLog)
                sb.AppendLine(line);
        }
        return sb.ToString();
    }

    private static void SaveRelaySnapshot(string roomCode, string eventId, string content)
    {
        try
        {
            string eventDir = Path.Combine(_reportsRootDir, SanitizePathToken(roomCode), SanitizePathToken(eventId));
            Directory.CreateDirectory(eventDir);
            File.WriteAllText(Path.Combine(eventDir, "relay_server.log"), content, Encoding.UTF8);
            RebuildMatchZip(roomCode, eventId, eventDir);
        }
        catch (Exception ex)
        {
            Console.WriteLine("[WARN] Failed to save relay snapshot: " + ex.Message);
        }
    }

    private static void SaveCompletedReport(IncomingReport rep)
    {
        try
        {
            StringBuilder b64All = new StringBuilder();
            for (int i = 0; i < rep.TotalChunks; i++)
                b64All.Append(rep.Chunks[i]);

            byte[] gzBytes = Convert.FromBase64String(b64All.ToString());
            string reportText;
            using (var ms = new MemoryStream(gzBytes))
            using (var gz = new GZipStream(ms, CompressionMode.Decompress))
            using (var sr = new StreamReader(gz, Encoding.UTF8))
            {
                reportText = sr.ReadToEnd();
            }

            string eventDir = Path.Combine(_reportsRootDir, SanitizePathToken(rep.RoomCode), SanitizePathToken(rep.EventId));
            Directory.CreateDirectory(eventDir);

            string roleTag = rep.Team == 2 ? ("SPEC" + rep.Slot) : ("Slot" + rep.Slot);
            string fileName = roleTag + "_" + SanitizePathToken(rep.PlayerName) + ".txt";
            string outPath = Path.Combine(eventDir, fileName);
            File.WriteAllText(outPath, reportText, Encoding.UTF8);

            // Also ensure relay_server.log exists in this event folder (e.g. if a client crashed directly)
            string relayLogPath = Path.Combine(eventDir, "relay_server.log");
            if (!File.Exists(relayLogPath))
            {
                string snap;
                lock (_lock)
                {
                    snap = BuildRelaySnapshotLocked(rep.RoomCode, rep.EventId, rep.PlayerName, rep.Reason);
                }
                File.WriteAllText(relayLogPath, snap, Encoding.UTF8);
            }

            string zipPath = RebuildMatchZip(rep.RoomCode, rep.EventId, eventDir);

            Console.ForegroundColor = ConsoleColor.Green;
            Console.WriteLine(string.Format("[{0:HH:mm:ss}] [REPORT] Saved {1} ({2}) -> {3}",
                DateTime.Now, fileName, rep.Reason, outPath));
            if (!string.IsNullOrEmpty(zipPath))
            {
                Console.WriteLine(string.Format("[{0:HH:mm:ss}] [REPORT] Combined Match Zip updated -> {1}",
                    DateTime.Now, zipPath));
            }
            Console.ResetColor();
        }
        catch (Exception ex)
        {
            Console.WriteLine("[WARN] Failed to save incoming report: " + ex.Message);
        }
    }

    private static string RebuildMatchZip(string roomCode, string eventId, string eventDir)
    {
        try
        {
            string zipName = "SLiMECORE_MatchReport_" + SanitizePathToken(roomCode) + "_" + SanitizePathToken(eventId) + ".zip";
            string zipPath = Path.Combine(_reportsRootDir, zipName);
            string tmpZip = zipPath + ".tmp";
            if (File.Exists(tmpZip)) File.Delete(tmpZip);
            ZipFile.CreateFromDirectory(eventDir, tmpZip, CompressionLevel.Optimal, false);
            if (File.Exists(zipPath)) File.Delete(zipPath);
            File.Move(tmpZip, zipPath);
            return zipPath;
        }
        catch
        {
            return null;
        }
    }

    private static RoomEntry FindOrCreateRoomLocked(string reqRoom, bool isSpectator)
    {
        if (reqRoom == "AUTO")
        {
            foreach (var r in _rooms.Values)
            {
                if (r.IsPublic && (isSpectator || r.Players.Count < MAX_PLAYERS_PER_ROOM))
                    return r;
            }
            string code = "MATCH-" + (_autoRoomCounter++);
            RoomEntry created = new RoomEntry { Code = code, DisplayName = "Quick Match " + code, MapName = "Siege Arena", IsPublic = true, CreatedUtc = DateTime.UtcNow };
            _rooms[code] = created;
            return created;
        }
        else
        {
            RoomEntry existing;
            if (_rooms.TryGetValue(reqRoom, out existing))
            {
                if (!isSpectator && existing.Players.Count >= MAX_PLAYERS_PER_ROOM) return null;
                return existing;
            }
            RoomEntry created = new RoomEntry { Code = reqRoom, DisplayName = reqRoom, MapName = "Siege Arena", IsPublic = false, CreatedUtc = DateTime.UtcNow };
            _rooms[reqRoom] = created;
            return created;
        }
    }

    private static int PickBalancedTeamLocked(RoomEntry room)
    {
        int t0 = 0, t1 = 0;
        foreach (var p in room.Players.Values)
        {
            if (p.Team == 0) t0++;
            else t1++;
        }
        return (t0 <= t1) ? 0 : 1;
    }

    private static int FindFreeSlotLocked(RoomEntry room)
    {
        HashSet<int> used = new HashSet<int>();
        foreach (var p in room.Players.Values) used.Add(p.Slot);
        for (int s = 1; s <= MAX_PLAYERS_PER_ROOM; s++)
            if (!used.Contains(s)) return s;
        return MAX_PLAYERS_PER_ROOM;
    }

    private static void RemoveClientLocked(string cid, string reason)
    {
        PlayerEntry entry;
        if (!_clientIndex.TryGetValue(cid, out entry)) return;
        _clientIndex.Remove(cid);

        RoomEntry room;
        if (_rooms.TryGetValue(entry.RoomCode, out room))
        {
            if (entry.IsSpectator)
            {
                room.Spectators.Remove(cid);
                LogEvent(string.Format("[-] {0} (SPEC) {1} [{2}] | Players: {3}/{4}, Specs: {5}",
                    entry.PlayerName, reason, room.Code, room.Players.Count, MAX_PLAYERS_PER_ROOM, room.Spectators.Count));
            }
            else
            {
                room.Players.Remove(cid);
                LogEvent(string.Format("[-] {0} {1} [{2}] | Room: {3}/{4}",
                    entry.PlayerName, reason, room.Code, room.Players.Count, MAX_PLAYERS_PER_ROOM));
            }
            if (room.Players.Count == 0 && room.Spectators.Count == 0)
            {
                _rooms.Remove(room.Code);
            }
        }
    }

    private static string Sanitize(string s)
    {
        if (s == null) return "";
        return s.Replace("|", "").Replace(",", "").Replace(";", "").Replace("\r", "").Replace("\n", "").Trim();
    }

    private static string SanitizePathToken(string s)
    {
        if (string.IsNullOrEmpty(s)) return "UNKNOWN";
        StringBuilder sb = new StringBuilder();
        foreach (char c in s)
        {
            if (char.IsLetterOrDigit(c) || c == '-' || c == '_') sb.Append(c);
        }
        string res = sb.ToString();
        return res.Length > 0 ? res : "UNKNOWN";
    }
}
