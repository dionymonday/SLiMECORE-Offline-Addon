using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.IO.Pipes;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;

/// <summary>
/// SLiMECORE Local UDP Sync Bridge (Multi-Room Protocol v2.1)
/// - Supports --room AUTO or custom room code, --team 0/1/-1/2 (2 = Spectator)
/// - Watches for F11 bookmarks (trigger_bookmark.txt), Relay DUMP_NOW broadcasts,
///   and game crashes (non-zero exit code or new UECC-Windows-* folder in Saved\Crashes)
/// - Privacy-scrubs local Windows username/paths, saves local BugReport .zip,
///   and streams compressed diagnostic bundle over UDP 7777 to the Relay Host.
/// </summary>
public class SLiMECORE_SyncBridge
{
    private static volatile bool _running = true;
    private static DateTime _sessionStartUtc = DateTime.UtcNow;
    private static long _packetsSent = 0;
    private static long _packetsRecv = 0;
    private static DateTime _lastLocalStateWriteUtc = DateTime.MinValue;
    private static DateTime _lastSnapUtc = DateTime.MinValue;
    private static readonly HashSet<string> _handledEvents = new HashSet<string>();

    public static void Main(string[] args)
    {
        string serverAddr = "127.0.0.1:7777";
        string mode = "udp";
        string role = "";
        string roomCode = "AUTO";
        string playerName = Environment.MachineName;
        int team = -1; // -1 = auto-balance, 0 = Team 1, 1 = Team 2, 2 = Spectator
        string hero = "Basil";
        string syncDir = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "GASShooter", "Saved", "OnlineSync");
        int parentPid = 0;

        for (int i = 0; i < args.Length; i++)
        {
            if (args[i] == "--server" && i + 1 < args.Length) serverAddr = args[++i];
            else if (args[i] == "--mode" && i + 1 < args.Length) mode = args[++i].Trim().ToLowerInvariant();
            else if (args[i] == "--role" && i + 1 < args.Length) role = args[++i].Trim().ToLowerInvariant();
            else if (args[i] == "--room" && i + 1 < args.Length) roomCode = args[++i];
            else if (args[i] == "--name" && i + 1 < args.Length) playerName = args[++i];
            else if (args[i] == "--team" && i + 1 < args.Length) int.TryParse(args[++i], out team);
            else if (args[i] == "--hero" && i + 1 < args.Length) hero = args[++i];
            else if (args[i] == "--dir" && i + 1 < args.Length) syncDir = args[++i];
            else if (args[i] == "--pid" && i + 1 < args.Length) int.TryParse(args[++i], out parentPid);
        }

        if (mode == "code" || string.Equals(serverAddr, "CODE", StringComparison.OrdinalIgnoreCase))
        {
            bool isHost = (role == "host") || (string.IsNullOrEmpty(role) && team == 0);
            RunRoomCodeMode(roomCode, playerName, team, hero, syncDir, parentPid, isHost);
            return;
        }

        string host = serverAddr;
        int port = 7777;
        int colonIdx = serverAddr.LastIndexOf(':');
        if (colonIdx > 0)
        {
            host = serverAddr.Substring(0, colonIdx).Trim();
            int.TryParse(serverAddr.Substring(colonIdx + 1).Trim(), out port);
        }

        Directory.CreateDirectory(syncDir);
        string savedDir = ResolveSavedDir(syncDir);
        string gameRootDir = ResolveGameRootDir(savedDir);
        string localBugDir = Path.Combine(savedDir, "BugReports");
        try { Directory.CreateDirectory(localBugDir); } catch { }

        string localStatePath = Path.Combine(syncDir, "local_state.txt");
        string remoteStatePath = Path.Combine(syncDir, "remote_state.txt");
        string remoteTmpPath = Path.Combine(syncDir, "remote_state.tmp");
        string configPath = Path.Combine(syncDir, "sync_config.txt");
        string triggerBookmarkPath = Path.Combine(syncDir, "trigger_bookmark.txt");
        string dumpRequestPath = Path.Combine(syncDir, "dump_request.txt");
        string bookmarkStatePath = Path.Combine(syncDir, "bookmark_state.txt");
        string gamePidPath = Path.Combine(syncDir, "game_pid.txt");
        string lastReportMarkerPath = Path.Combine(syncDir, "last_report_path.txt");

        // Clear stale trigger files from previous runs
        try { if (File.Exists(triggerBookmarkPath)) File.Delete(triggerBookmarkPath); } catch { }
        try { if (File.Exists(dumpRequestPath)) File.Delete(dumpRequestPath); } catch { }
        try { if (File.Exists(gamePidPath)) File.Delete(gamePidPath); } catch { }

        string clientId = Guid.NewGuid().ToString("N").Substring(0, 10);

        File.WriteAllText(configPath,
            "ENABLED=1\n" +
            "CLIENT_ID=" + clientId + "\n" +
            "ROOM=" + roomCode + "\n" +
            "PLAYER_NAME=" + playerName + "\n" +
            "TEAM=" + team + "\n" +
            "HERO=" + hero + "\n" +
            "SERVER=" + host + ":" + port + "\n");

        Console.Title = "SLiMECORE Sync Bridge (" + host + ":" + port + " | Room: " + roomCode + ")";
        Console.WriteLine("[SyncBridge] Connecting to " + host + ":" + port + " | Room=" + roomCode + " | Player=" + playerName + " | Team=" + team);

        IPEndPoint targetEP = null;
        try
        {
            IPAddress ip;
            if (!IPAddress.TryParse(host, out ip))
            {
                IPAddress[] addrs = Dns.GetHostAddresses(host);
                foreach (var a in addrs)
                {
                    if (a.AddressFamily == AddressFamily.InterNetwork) { ip = a; break; }
                }
                if (ip == null && addrs.Length > 0) ip = addrs[0];
            }
            targetEP = new IPEndPoint(ip, port);
        }
        catch (Exception ex)
        {
            Console.WriteLine("[SyncBridge] ERROR resolving host '" + host + "': " + ex.Message);
            return;
        }

        UdpClient udp = new UdpClient(0);
        udp.Client.ReceiveTimeout = 80;
        try
        {
            const int SIO_UDP_CONNRESET = -1744830452;
            udp.Client.IOControl((IOControlCode)SIO_UDP_CONNRESET, new byte[] { 0, 0, 0, 0 }, null);
        }
        catch { }

        Console.CancelKeyPress += (s, e) => { e.Cancel = true; _running = false; };

        try
        {
            byte[] hello = Encoding.UTF8.GetBytes("HELLO|" + clientId + "|" + roomCode + "|" + playerName + "|" + team + "|" + hero);
            udp.Send(hello, hello.Length, targetEP);
            _packetsSent++;
        }
        catch { }

        string lastLocalPayload = (team == 2) ? "0|0|0|0|0|0|0|0|2" : "0|0|0|0|0|0|0|0|0";
        int assignedSlot = 0;
        string assignedRoom = roomCode;
        int tick = 0;
        bool gameExitHandled = false;

        while (_running)
        {
            try
            {
                // Pick up game PID written by SlimeCore.exe if not provided on CLI
                if (parentPid == 0 && tick % 15 == 0 && File.Exists(gamePidPath))
                {
                    try
                    {
                        string pidTxt = File.ReadAllText(gamePidPath).Trim();
                        int parsedPid;
                        if (int.TryParse(pidTxt, out parsedPid) && parsedPid > 0)
                            parentPid = parsedPid;
                    }
                    catch { }
                }

                // Watch game process for crash or normal exit
                if (parentPid > 0 && tick % 15 == 0)
                {
                    try
                    {
                        var proc = Process.GetProcessById(parentPid);
                        if (proc == null || proc.HasExited)
                        {
                            int exitCode = 0;
                            try { exitCode = proc != null ? proc.ExitCode : 0; } catch { }
                            string latestCrash = FindNewCrashFolder(savedDir, _sessionStartUtc);
                            if (exitCode != 0 || !string.IsNullOrEmpty(latestCrash))
                            {
                                string crashEventId = DateTime.UtcNow.ToString("yyyyMMdd_HHmmss") + "_CRASH";
                                string reason = "CRASH_EXIT_" + exitCode;
                                Console.WriteLine("[SyncBridge] Game crash detected (ExitCode=" + exitCode + ")! Collecting & uploading report...");
                                try
                                {
                                    byte[] bm = Encoding.UTF8.GetBytes("BOOKMARK|" + clientId + "|" + assignedRoom + "|" + crashEventId + "|" + reason);
                                    udp.Send(bm, bm.Length, targetEP);
                                }
                                catch { }

                                CollectAndSendReport(udp, targetEP, crashEventId, reason, clientId, assignedRoom, playerName, assignedSlot, team, hero,
                                    exitCode, syncDir, savedDir, gameRootDir, localBugDir, bookmarkStatePath, lastReportMarkerPath);
                            }
                            gameExitHandled = true;
                            break;
                        }
                    }
                    catch
                    {
                        // Process already gone; check if a new crash folder appeared
                        string latestCrash = FindNewCrashFolder(savedDir, _sessionStartUtc);
                        if (!string.IsNullOrEmpty(latestCrash))
                        {
                            string crashEventId = DateTime.UtcNow.ToString("yyyyMMdd_HHmmss") + "_CRASH";
                            CollectAndSendReport(udp, targetEP, crashEventId, "CRASH_DETECTED", clientId, assignedRoom, playerName, assignedSlot, team, hero,
                                -1, syncDir, savedDir, gameRootDir, localBugDir, bookmarkStatePath, lastReportMarkerPath);
                        }
                        gameExitHandled = true;
                        break;
                    }
                }

                // Check for local F11 bookmark trigger from UE4SS
                if (tick % 6 == 0 && File.Exists(triggerBookmarkPath))
                {
                    string reason = "F11_BOOKMARK";
                    try
                    {
                        string content = File.ReadAllText(triggerBookmarkPath).Trim();
                        if (!string.IsNullOrEmpty(content)) reason = Sanitize(content);
                        File.Delete(triggerBookmarkPath);
                    }
                    catch { }

                    string eventId = DateTime.UtcNow.ToString("yyyyMMdd_HHmmss") + "_F11";
                    _handledEvents.Add(eventId);
                    Console.WriteLine("[SyncBridge] F11 Bookmark triggered (" + eventId + ")! Notifying room & uploading logs...");

                    try
                    {
                        byte[] bm = Encoding.UTF8.GetBytes("BOOKMARK|" + clientId + "|" + assignedRoom + "|" + eventId + "|" + reason);
                        udp.Send(bm, bm.Length, targetEP);
                    }
                    catch { }

                    CollectAndSendReport(udp, targetEP, eventId, reason, clientId, assignedRoom, playerName, assignedSlot, team, hero,
                        0, syncDir, savedDir, gameRootDir, localBugDir, bookmarkStatePath, lastReportMarkerPath);
                }

                // Read local_state.txt written by UE4SS
                if (File.Exists(localStatePath))
                {
                    try
                    {
                        DateTime lwt = File.GetLastWriteTimeUtc(localStatePath);
                        if (lwt > _lastLocalStateWriteUtc) _lastLocalStateWriteUtc = lwt;

                        using (var fs = new FileStream(localStatePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                        using (var sr = new StreamReader(fs, Encoding.UTF8))
                        {
                            string line = sr.ReadLine();
                            if (!string.IsNullOrEmpty(line)) lastLocalPayload = line.Trim();
                        }
                    }
                    catch { }
                }

                string packet = "STATE|" + clientId + "|" + assignedRoom + "|" + playerName + "|" + team + "|" + hero + "|" + lastLocalPayload;
                byte[] pktBytes = Encoding.UTF8.GetBytes(packet);
                udp.Send(pktBytes, pktBytes.Length, targetEP);
                _packetsSent++;

                string latestSnap = null;
                string pendingDumpEventId = null;
                string pendingDumpReason = null;

                IPEndPoint senderEP = new IPEndPoint(IPAddress.Any, 0);
                while (udp.Available > 0)
                {
                    byte[] resp = udp.Receive(ref senderEP);
                    if (resp != null && resp.Length > 0)
                    {
                        _packetsRecv++;
                        string s = Encoding.UTF8.GetString(resp).Trim();
                        if (s.StartsWith("SNAP|"))
                        {
                            latestSnap = s;
                            _lastSnapUtc = DateTime.UtcNow;
                        }
                        else if (s.StartsWith("DUMP_NOW|"))
                        {
                            string[] dp = s.Split('|');
                            if (dp.Length >= 4)
                            {
                                string evId = dp[1];
                                if (!_handledEvents.Contains(evId))
                                {
                                    _handledEvents.Add(evId);
                                    pendingDumpEventId = evId;
                                    pendingDumpReason = "SYNC_DUMP_BY_" + dp[2] + "_" + dp[3];
                                }
                            }
                        }
                    }
                }

                if (latestSnap != null)
                {
                    // SNAP|yourSlot|roomCode|yourTeam|remoteList
                    string[] sp = latestSnap.Split('|');
                    if (sp.Length >= 5)
                    {
                        int.TryParse(sp[1], out assignedSlot);
                        assignedRoom = sp[2];
                        string remoteList = sp[4];
                        try
                        {
                            File.WriteAllText(remoteTmpPath, assignedSlot + "\n" + remoteList + "\n" + assignedRoom + "\n");
                            if (File.Exists(remoteStatePath)) File.Delete(remoteStatePath);
                            File.Move(remoteTmpPath, remoteStatePath);
                        }
                        catch
                        {
                            try
                            {
                                using (var fs = new FileStream(remoteStatePath, FileMode.Create, FileAccess.Write, FileShare.ReadWrite))
                                using (var sw = new StreamWriter(fs, Encoding.UTF8))
                                {
                                    sw.Write(assignedSlot + "\n" + remoteList + "\n" + assignedRoom + "\n");
                                }
                            }
                            catch { }
                        }
                    }
                }

                // Handle room-wide DUMP_NOW broadcast from Relay
                if (pendingDumpEventId != null)
                {
                    Console.WriteLine("[SyncBridge] Room-wide DUMP_NOW received (" + pendingDumpEventId + "). Capturing snapshot...");
                    try { File.WriteAllText(dumpRequestPath, pendingDumpEventId + "\n"); } catch { }
                    Thread.Sleep(180); // Give UE4SS a couple ticks to write fresh bookmark_state.txt
                    CollectAndSendReport(udp, targetEP, pendingDumpEventId, pendingDumpReason, clientId, assignedRoom, playerName, assignedSlot, team, hero,
                        0, syncDir, savedDir, gameRootDir, localBugDir, bookmarkStatePath, lastReportMarkerPath);
                }

                tick++;
                Thread.Sleep(33);
            }
            catch (Exception)
            {
                Thread.Sleep(50);
            }
        }

        if (!gameExitHandled)
        {
            string latestCrash = FindNewCrashFolder(savedDir, _sessionStartUtc);
            if (!string.IsNullOrEmpty(latestCrash))
            {
                string crashEventId = DateTime.UtcNow.ToString("yyyyMMdd_HHmmss") + "_CRASH";
                CollectAndSendReport(udp, targetEP, crashEventId, "CRASH_ON_SHUTDOWN", clientId, assignedRoom, playerName, assignedSlot, team, hero,
                    -1, syncDir, savedDir, gameRootDir, localBugDir, bookmarkStatePath, lastReportMarkerPath);
            }
        }

        try
        {
            byte[] bye = Encoding.UTF8.GetBytes("BYE|" + clientId);
            udp.Send(bye, bye.Length, targetEP);
        }
        catch { }
        try { File.WriteAllText(configPath, "ENABLED=0\n"); } catch { }
        try { udp.Close(); } catch { }
    }

    private static void CollectAndSendReport(
        UdpClient udp, IPEndPoint targetEP,
        string eventId, string reason, string clientId, string roomCode,
        string playerName, int slot, int team, string hero, int exitCode,
        string syncDir, string savedDir, string gameRootDir, string localBugDir,
        string bookmarkStatePath, string lastReportMarkerPath)
    {
        try
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("============================================================");
            sb.AppendLine("SLiMECORE CLIENT DIAGNOSTIC REPORT");
            sb.AppendLine("============================================================");
            sb.AppendLine("UTC Time       : " + DateTime.UtcNow.ToString("yyyy-MM-dd HH:mm:ss.fff") + "Z");
            sb.AppendLine("Event ID       : " + eventId);
            sb.AppendLine("Reason         : " + reason);
            sb.AppendLine("Room Code      : " + roomCode);
            sb.AppendLine("Client ID      : " + clientId);
            sb.AppendLine("Player Name    : " + playerName);
            sb.AppendLine("Slot / Team    : Slot " + slot + " / Team " + team + (team == 2 ? " (SPECTATOR)" : ""));
            sb.AppendLine("Hero           : " + hero);
            sb.AppendLine("Game ExitCode  : " + exitCode);
            sb.AppendLine("Packets S/R    : " + _packetsSent + " sent / " + _packetsRecv + " recv");
            sb.AppendLine("Last LocalState: " + (_lastLocalStateWriteUtc == DateTime.MinValue ? "never" : (DateTime.UtcNow - _lastLocalStateWriteUtc).TotalSeconds.ToString("0.0") + "s ago"));
            sb.AppendLine("Last RelaySnap : " + (_lastSnapUtc == DateTime.MinValue ? "never" : (DateTime.UtcNow - _lastSnapUtc).TotalSeconds.ToString("0.0") + "s ago"));
            sb.AppendLine();

            sb.AppendLine("--- SYNC CONFIG ---");
            sb.AppendLine(ReadSafeText(Path.Combine(syncDir, "sync_config.txt"), 40));
            sb.AppendLine("--- LOCAL STATE ---");
            sb.AppendLine(ReadSafeText(Path.Combine(syncDir, "local_state.txt"), 10));
            sb.AppendLine("--- REMOTE STATE ---");
            sb.AppendLine(ReadSafeText(Path.Combine(syncDir, "remote_state.txt"), 10));

            sb.AppendLine("--- UE4SS BOOKMARK STATE ---");
            sb.AppendLine(ReadSafeText(bookmarkStatePath, 80));

            // UE4SS.log tail
            string ue4ssLog = Path.Combine(gameRootDir, "GASShooter", "Binaries", "Win64", "ue4ss", "UE4SS.log");
            if (!File.Exists(ue4ssLog))
                ue4ssLog = Path.Combine(gameRootDir, "GASShooter", "Binaries", "Win64", "UE4SS.log");
            sb.AppendLine("--- UE4SS LOG (TAIL 180 LINES) ---");
            sb.AppendLine(ReadTailLines(ue4ssLog, 180));

            // GASShooter.log tail
            string ueLog = Path.Combine(savedDir, "Logs", "GASShooter.log");
            sb.AppendLine("--- UNREAL ENGINE LOG (TAIL 260 LINES) ---");
            sb.AppendLine(ReadTailLines(ueLog, 260));

            // Latest CrashContext.runtime-xml if a crash occurred recently
            string crashDir = FindNewCrashFolder(savedDir, _sessionStartUtc.AddMinutes(-5));
            if (!string.IsNullOrEmpty(crashDir))
            {
                sb.AppendLine("--- CRASH FOLDER: " + Path.GetFileName(crashDir) + " ---");
                string xmlPath = Path.Combine(crashDir, "CrashContext.runtime-xml");
                if (File.Exists(xmlPath))
                {
                    sb.AppendLine(ReadSafeText(xmlPath, 250));
                }
            }

            string scrubbed = ScrubPrivacy(sb.ToString());

            // 1. Save local BugReport .zip (for GitHub Issues / offline fallback)
            string zipPath = SaveLocalBugZip(localBugDir, eventId, playerName, scrubbed);
            if (!string.IsNullOrEmpty(zipPath))
            {
                try { File.WriteAllText(lastReportMarkerPath, zipPath + "\n"); } catch { }
            }

            // 2. Stream GZip-compressed report over UDP 7777 to Relay Host
            SendReportOverUdp(udp, targetEP, eventId, clientId, roomCode, playerName, slot, team, reason, scrubbed);
        }
        catch (Exception ex)
        {
            Console.WriteLine("[SyncBridge] Report collection error: " + ex.Message);
        }
    }

    private static string SaveLocalBugZip(string localBugDir, string eventId, string playerName, string reportText)
    {
        try
        {
            Directory.CreateDirectory(localBugDir);
            string safeName = SanitizePathToken(playerName);
            string zipPath = Path.Combine(localBugDir, "SLiMECORE_BugReport_" + SanitizePathToken(eventId) + "_" + safeName + ".zip");
            if (File.Exists(zipPath)) File.Delete(zipPath);

            using (var fs = new FileStream(zipPath, FileMode.Create))
            using (var archive = new ZipArchive(fs, ZipArchiveMode.Create))
            {
                var entry = archive.CreateEntry("report_" + safeName + ".txt", CompressionLevel.Optimal);
                using (var sw = new StreamWriter(entry.Open(), Encoding.UTF8))
                {
                    sw.Write(reportText);
                }
            }
            return zipPath;
        }
        catch
        {
            return null;
        }
    }

    private static void SendReportOverUdp(
        UdpClient udp, IPEndPoint targetEP,
        string eventId, string clientId, string roomCode,
        string playerName, int slot, int team, string reason, string reportText)
    {
        try
        {
            byte[] gzBytes;
            using (var ms = new MemoryStream())
            {
                using (var gz = new GZipStream(ms, CompressionLevel.Optimal, true))
                {
                    byte[] raw = Encoding.UTF8.GetBytes(reportText);
                    gz.Write(raw, 0, raw.Length);
                }
                gzBytes = ms.ToArray();
            }

            string b64 = Convert.ToBase64String(gzBytes);
            const int CHUNK_SIZE = 850;
            int totalChunks = (b64.Length + CHUNK_SIZE - 1) / CHUNK_SIZE;
            if (totalChunks == 0) totalChunks = 1;

            string[] chunks = new string[totalChunks];
            for (int i = 0; i < totalChunks; i++)
            {
                int start = i * CHUNK_SIZE;
                int len = Math.Min(CHUNK_SIZE, b64.Length - start);
                chunks[i] = b64.Substring(start, len);
            }

            // Send REP_START
            string startPkt = string.Format("REP_START|{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}",
                eventId, clientId, roomCode, Sanitize(playerName), slot, team, Sanitize(reason), totalChunks);
            byte[] startBytes = Encoding.UTF8.GetBytes(startPkt);
            udp.Send(startBytes, startBytes.Length, targetEP);
            Thread.Sleep(20);

            // Send all chunks paced gently for playit.gg / NAT UDP
            for (int i = 0; i < totalChunks; i++)
            {
                SendChunk(udp, targetEP, eventId, clientId, i, chunks[i]);
                Thread.Sleep(6);
            }

            // Finish + up to 3 retry rounds for any dropped UDP chunks
            for (int attempt = 0; attempt < 3; attempt++)
            {
                byte[] endBytes = Encoding.UTF8.GetBytes("REP_END|" + eventId + "|" + clientId);
                udp.Send(endBytes, endBytes.Length, targetEP);

                DateTime waitUntil = DateTime.UtcNow.AddMilliseconds(450);
                bool gotOk = false;
                List<int> missing = new List<int>();
                IPEndPoint senderEP = new IPEndPoint(IPAddress.Any, 0);

                while (DateTime.UtcNow < waitUntil)
                {
                    if (udp.Available > 0)
                    {
                        byte[] resp = udp.Receive(ref senderEP);
                        string s = Encoding.UTF8.GetString(resp).Trim();
                        if (s == "REP_OK|" + eventId)
                        {
                            gotOk = true;
                            break;
                        }
                        if (s.StartsWith("REP_MISS|" + eventId + "|"))
                        {
                            string[] mp = s.Split('|');
                            if (mp.Length >= 3)
                            {
                                foreach (string idxStr in mp[2].Split(','))
                                {
                                    int mIdx;
                                    if (int.TryParse(idxStr, out mIdx) && mIdx >= 0 && mIdx < totalChunks)
                                        missing.Add(mIdx);
                                }
                            }
                            break;
                        }
                    }
                    else
                    {
                        Thread.Sleep(15);
                    }
                }

                if (gotOk)
                {
                    Console.WriteLine("[SyncBridge] Report " + eventId + " uploaded to Relay Host (" + totalChunks + " chunks).");
                    return;
                }

                foreach (int mIdx in missing)
                {
                    SendChunk(udp, targetEP, eventId, clientId, mIdx, chunks[mIdx]);
                    Thread.Sleep(8);
                }
            }
        }
        catch { }
    }

    private static void SendChunk(UdpClient udp, IPEndPoint targetEP, string eventId, string clientId, int idx, string chunk)
    {
        byte[] b = Encoding.UTF8.GetBytes("REP_DATA|" + eventId + "|" + clientId + "|" + idx + "|" + chunk);
        udp.Send(b, b.Length, targetEP);
    }

    private static string FindNewCrashFolder(string savedDir, DateTime sinceUtc)
    {
        try
        {
            string crashesDir = Path.Combine(savedDir, "Crashes");
            if (!Directory.Exists(crashesDir)) return null;
            string newest = null;
            DateTime newestTime = sinceUtc;
            foreach (string dir in Directory.GetDirectories(crashesDir, "UECC-*"))
            {
                DateTime wt = Directory.GetLastWriteTimeUtc(dir);
                if (wt > newestTime)
                {
                    newestTime = wt;
                    newest = dir;
                }
            }
            return newest;
        }
        catch { return null; }
    }

    private static string ReadSafeText(string path, int maxLines)
    {
        try
        {
            if (!File.Exists(path)) return "(not found)";
            var lines = new List<string>();
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var sr = new StreamReader(fs, Encoding.UTF8))
            {
                string line;
                while ((line = sr.ReadLine()) != null && lines.Count < maxLines)
                    lines.Add(line);
            }
            return string.Join("\n", lines.ToArray());
        }
        catch (Exception ex) { return "(read error: " + ex.Message + ")"; }
    }

    private static string ReadTailLines(string path, int maxLines)
    {
        try
        {
            if (!File.Exists(path)) return "(not found: " + Path.GetFileName(path) + ")";
            var q = new Queue<string>(maxLines + 2);
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var sr = new StreamReader(fs, Encoding.UTF8))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    q.Enqueue(line);
                    if (q.Count > maxLines) q.Dequeue();
                }
            }
            return string.Join("\n", q.ToArray());
        }
        catch (Exception ex) { return "(read error: " + ex.Message + ")"; }
    }

    private static string ScrubPrivacy(string text)
    {
        if (string.IsNullOrEmpty(text)) return text;
        try
        {
            string user = Environment.UserName;
            if (!string.IsNullOrEmpty(user) && user.Length > 1)
            {
                text = text.Replace("\\Users\\" + user + "\\", "\\Users\\<USER>\\");
                text = text.Replace("/Users/" + user + "/", "/Users/<USER>/");
                text = text.Replace("Users\\" + user, "Users\\<USER>");
            }
            string mach = Environment.MachineName;
            if (!string.IsNullOrEmpty(mach) && mach.Length > 2)
            {
                text = text.Replace(mach, "<PC>");
            }
        }
        catch { }
        return text;
    }

    private static string ResolveSavedDir(string syncDir)
    {
        try
        {
            DirectoryInfo di = new DirectoryInfo(syncDir);
            while (di != null)
            {
                if (string.Equals(di.Name, "Saved", StringComparison.OrdinalIgnoreCase))
                    return di.FullName;
                di = di.Parent;
            }
        }
        catch { }
        return Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "GASShooter", "Saved");
    }

    private static string ResolveGameRootDir(string savedDir)
    {
        try
        {
            DirectoryInfo di = new DirectoryInfo(savedDir);
            if (di.Parent != null && di.Parent.Parent != null)
                return di.Parent.Parent.FullName;
        }
        catch { }
        return AppDomain.CurrentDomain.BaseDirectory;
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

    // =========================================================================
    // ROOM-CODE MODE (Zero-IP Online + LAN Auto-Discovery)
    // =========================================================================

    private class CodePeer
    {
        public string ClientId;
        public string Name;
        public int Team;
        public string Hero;
        public string StateCsv;
        public bool IsHost;
        public string CurrentMap;
        public long LastSeq;
        public DateTime LastSeenUtc;
        public DateTime LastLanSeenUtc;
    }

    private class PendingOutEvent
    {
        public string Payload;
        public int SendsRemaining;
    }

    private static string ComputeRoomHash(string normalizedRoom)
    {
        using (SHA256 sha = SHA256.Create())
        {
            byte[] bytes = sha.ComputeHash(Encoding.UTF8.GetBytes("SLIMECORE_ROOM_V1:" + normalizedRoom));
            StringBuilder sb = new StringBuilder(16);
            for (int i = 0; i < 8; i++) sb.Append(bytes[i].ToString("x2"));
            return sb.ToString();
        }
    }

    private static string NormalizeStateCsv(string localPayload)
    {
        if (string.IsNullOrWhiteSpace(localPayload)) return "0,0,0,0,0,0,0,0,0";
        string[] p = localPayload.Split(new char[] { '|', ',' });
        if (p.Length >= 9)
        {
            return string.Join(",", p, 0, 9);
        }
        return "0,0,0,0,0,0,0,0,0";
    }

    private static void RunRoomCodeMode(string rawRoomCode, string playerName, int reqTeam, string hero, string syncDir, int parentPid, bool isHost)
    {
        string displayRoom = string.IsNullOrWhiteSpace(rawRoomCode) ? "SlimeCity" : rawRoomCode.Trim();
        string normRoom = Sanitize(displayRoom).ToUpperInvariant();
        if (string.IsNullOrEmpty(normRoom)) normRoom = "SLIMECITY";

        string safeName = Sanitize(playerName);
        if (string.IsNullOrEmpty(safeName)) safeName = "Player";
        string rawFirstWordHero = (hero ?? "").Trim().Split(' ')[0];
        string safeHero = Sanitize(rawFirstWordHero);
        if (string.IsNullOrEmpty(safeHero)) safeHero = "Basil";

        Directory.CreateDirectory(syncDir);
        string localStatePath = Path.Combine(syncDir, "local_state.txt");
        string remoteStatePath = Path.Combine(syncDir, "remote_state.txt");
        string remoteTmpPath = Path.Combine(syncDir, "remote_state.tmp");
        string configPath = Path.Combine(syncDir, "sync_config.txt");
        string gamePidPath = Path.Combine(syncDir, "game_pid.txt");
        string outgoingTravelPath = Path.Combine(syncDir, "outgoing_travel.txt");
        string currentMapPath = Path.Combine(syncDir, "current_map.txt");
        string lobbyRosterPath = Path.Combine(syncDir, "lobby_roster.txt");
        string savedDir = ResolveSavedDir(syncDir);
        string saveGamesDir = Path.Combine(savedDir, "SaveGames");
        try { Directory.CreateDirectory(saveGamesDir); } catch { }
        string incomingTravelPath = Path.Combine(saveGamesDir, "pending_match_travel.txt");

        try { if (File.Exists(gamePidPath)) File.Delete(gamePidPath); } catch { }
        try { if (File.Exists(outgoingTravelPath)) File.Delete(outgoingTravelPath); } catch { }
        try { if (File.Exists(currentMapPath)) File.Delete(currentMapPath); } catch { }
        try { if (File.Exists(lobbyRosterPath)) File.Delete(lobbyRosterPath); } catch { }

        string clientId = Guid.NewGuid().ToString("N").Substring(0, 10);
        string roomHash = ComputeRoomHash(normRoom);
        string mqttTopic = "slimecore/v1/r/" + roomHash;
        int myTeam = (reqTeam == 0 || reqTeam == 1 || reqTeam == 2) ? reqTeam : 0;

        File.WriteAllText(configPath,
            "ENABLED=1\n" +
            "CLIENT_ID=" + clientId + "\n" +
            "PIPE_ID=" + clientId + "\n" +
            "ROLE=" + (isHost ? "HOST" : "JOIN") + "\n" +
            "ROOM=" + displayRoom + "\n" +
            "PLAYER_NAME=" + safeName + "\n" +
            "TEAM=" + myTeam + "\n" +
            "HERO=" + safeHero + "\n" +
            "SERVER=CODE:" + displayRoom + "\n");

        Console.Title = "SLiMECORE Room: " + displayRoom + " (Connecting...)";
        Console.WriteLine("======================================================================");
        Console.WriteLine("  SLiMECORE ROOM-CODE MULTIPLAYER  |  ROOM CODE: " + displayRoom);
        Console.WriteLine("======================================================================");
        Console.WriteLine("  Player : " + safeName + " | Hero: " + safeHero + " | Team: " + myTeam);
        Console.WriteLine("  Share this code with friends: " + displayRoom);
        Console.WriteLine("  (Works over both same Wi-Fi LAN and Internet with zero IP setup!)");
        Console.WriteLine("======================================================================");

        Console.CancelKeyPress += (s, e) => { e.Cancel = true; _running = false; };

        object peersLock = new object();
        Dictionary<string, CodePeer> peers = new Dictionary<string, CodePeer>(StringComparer.OrdinalIgnoreCase);

        object ipcLock = new object();
        string latestLocalFromPipe = null;
        string latestRemoteLineForPipe = "1|" + displayRoom + "||";
        int sharedMySlot = 1;
        string sharedRemoteList = "";
        bool pipeActive = false;
        List<PendingOutEvent> outEvents = new List<PendingOutEvent>();
        List<string> inboundEventsForLua = new List<string>();
        HashSet<string> seenEventIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        Queue<string> seenEventOrder = new Queue<string>();

        Action<string, bool> handleIncoming = (msg, isLan) =>
        {
            if (string.IsNullOrWhiteSpace(msg)) return;
            string[] parts = msg.Trim().Split('|');
            if (parts.Length < 3) return;
            string tag = parts[0];
            string msgRoomHash = parts[1];
            if (!string.Equals(msgRoomHash, roomHash, StringComparison.OrdinalIgnoreCase)) return;
            string peerId = parts[2];
            if (string.IsNullOrEmpty(peerId) || string.Equals(peerId, clientId, StringComparison.OrdinalIgnoreCase)) return;

            if (tag == "BYE")
            {
                lock (peersLock) { peers.Remove(peerId); }
                return;
            }
            if (tag == "TRV" && parts.Length >= 4)
            {
                string mapPath = parts[3].Trim();
                if (!string.IsNullOrEmpty(mapPath))
                {
                    Console.WriteLine("[Room:" + displayRoom + "] Host started match -> traveling to " + mapPath);
                    try { File.WriteAllText(incomingTravelPath, mapPath); } catch { }
                }
                return;
            }
            if (tag == "EVT" && parts.Length >= 4)
            {
                string evBody = parts[3].Trim();
                // Format: TYPE,evId,targetCid,val
                string[] ef = evBody.Split(',');
                if (ef.Length >= 4)
                {
                    string evId = ef[1];
                    string targetCid = ef[2];
                    lock (ipcLock)
                    {
                        if (!seenEventIds.Contains(evId))
                        {
                            seenEventIds.Add(evId);
                            seenEventOrder.Enqueue(evId);
                            while (seenEventOrder.Count > 512) seenEventIds.Remove(seenEventOrder.Dequeue());

                            if (targetCid == "*" || string.Equals(targetCid, clientId, StringComparison.OrdinalIgnoreCase))
                            {
                                inboundEventsForLua.Add(evBody);
                            }
                        }
                    }
                }
                return;
            }
            if (tag == "ST" && parts.Length >= 7)
            {
                int pTeam = 0;
                int.TryParse(parts[4], out pTeam);
                bool pIsHost = (parts.Length >= 8 && parts[7] == "1");
                string pMap = (parts.Length >= 9) ? parts[8].Trim() : "";
                long pSeq = 0;
                if (parts.Length >= 10) long.TryParse(parts[9], out pSeq);
                DateTime nowUtc = DateTime.UtcNow;

                lock (peersLock)
                {
                    CodePeer cp;
                    if (!peers.TryGetValue(peerId, out cp))
                    {
                        cp = new CodePeer { ClientId = peerId, LastLanSeenUtc = DateTime.MinValue };
                        peers[peerId] = cp;
                        Console.WriteLine("[Room:" + displayRoom + "] Player joined: " + parts[3] + " (" + parts[5] + (pIsHost ? ", HOST" : "") + ")");
                    }
                    else
                    {
                        // Drop duplicate or out-of-order late packets (prevents slower MQTT overwriting fresh 1ms LAN!)
                        if (pSeq > 0 && cp.LastSeq > 0 && pSeq <= cp.LastSeq && (nowUtc - cp.LastSeenUtc).TotalSeconds < 3.0)
                        {
                            if (isLan) cp.LastLanSeenUtc = nowUtc;
                            return;
                        }
                        if (!isLan && (nowUtc - cp.LastLanSeenUtc).TotalSeconds < 2.0)
                        {
                            return;
                        }
                    }
                    cp.Name = parts[3];
                    cp.Team = pTeam;
                    cp.Hero = parts[5];
                    cp.StateCsv = parts[6];
                    cp.IsHost = pIsHost;
                    cp.CurrentMap = pMap;
                    if (pSeq > 0) cp.LastSeq = pSeq;
                    cp.LastSeenUtc = nowUtc;
                    if (isLan) cp.LastLanSeenUtc = nowUtc;
                }
            }
        };

        // 0. Start Zero-Disk In-Memory Named Pipe Server for UE4SS Lua (slimecore_tx_<id> + slimecore_rx_<id>)
        Thread pipeThread = new Thread(() =>
        {
            string txName = "slimecore_tx_" + clientId;
            string rxName = "slimecore_rx_" + clientId;
            while (_running)
            {
                NamedPipeServerStream txSrv = null;
                NamedPipeServerStream rxSrv = null;
                try
                {
                    txSrv = new NamedPipeServerStream(txName, PipeDirection.In, 1, PipeTransmissionMode.Byte);
                    rxSrv = new NamedPipeServerStream(rxName, PipeDirection.Out, 1, PipeTransmissionMode.Byte);
                    txSrv.WaitForConnection();
                    rxSrv.WaitForConnection();
                    lock (ipcLock) { pipeActive = true; }
                    Console.WriteLine("[SyncBridge] Zero-disk RAM pipe connected to UE4SS Lua!");

                    StreamReader sr = new StreamReader(txSrv, Encoding.UTF8);
                    StreamWriter sw = new StreamWriter(rxSrv, new UTF8Encoding(false)) { AutoFlush = true };

                    while (_running && txSrv.IsConnected && rxSrv.IsConnected)
                    {
                        string line = sr.ReadLine();
                        if (line == null) break;

                        // Format from Lua: x|y|z|yaw|pitch|vx|vy|vz|flags[|EVT1;EVT2]
                        string[] lp = line.Split('|');
                        string replyLine;
                        lock (ipcLock)
                        {
                            if (lp.Length >= 9)
                            {
                                latestLocalFromPipe = string.Join("|", lp, 0, 9);
                            }
                            if (lp.Length >= 10 && !string.IsNullOrWhiteSpace(lp[9]))
                            {
                                string[] evs = lp[9].Split(new char[] { ';' }, StringSplitOptions.RemoveEmptyEntries);
                                foreach (string ev in evs)
                                {
                                    outEvents.Add(new PendingOutEvent { Payload = ev.Trim(), SendsRemaining = 3 });
                                }
                            }
                            string evOut = inboundEventsForLua.Count > 0 ? string.Join(";", inboundEventsForLua.ToArray()) : "";
                            inboundEventsForLua.Clear();
                            replyLine = sharedMySlot + "|" + displayRoom + "|" + sharedRemoteList + "|" + evOut;
                        }
                        sw.WriteLine(replyLine);
                    }
                }
                catch { }
                finally
                {
                    lock (ipcLock) { pipeActive = false; }
                    try { if (txSrv != null) txSrv.Close(); } catch { }
                    try { if (rxSrv != null) rxSrv.Close(); } catch { }
                }
                if (_running) Thread.Sleep(250);
            }
        });
        pipeThread.IsBackground = true;
        pipeThread.Start();

        // 1. Start LAN UDP Broadcast + Multicast listener/sender (port 7778)
        const int LAN_PORT = 7778;
        IPAddress mcastAddr = IPAddress.Parse("239.255.77.78");
        UdpClient lanUdp = null;
        try
        {
            lanUdp = new UdpClient();
            lanUdp.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            lanUdp.Client.Bind(new IPEndPoint(IPAddress.Any, LAN_PORT));
            lanUdp.EnableBroadcast = true;
            lanUdp.MulticastLoopback = true;
            try { lanUdp.JoinMulticastGroup(mcastAddr); } catch { }
            lanUdp.Client.ReceiveTimeout = 20;
            try
            {
                const int SIO_UDP_CONNRESET = -1744830452;
                lanUdp.Client.IOControl((IOControlCode)SIO_UDP_CONNRESET, new byte[] { 0, 0, 0, 0 }, null);
            }
            catch { }
        }
        catch
        {
            try
            {
                lanUdp = new UdpClient(0);
                lanUdp.EnableBroadcast = true;
                lanUdp.MulticastLoopback = true;
                try { lanUdp.JoinMulticastGroup(mcastAddr); } catch { }
                lanUdp.Client.ReceiveTimeout = 20;
            }
            catch { lanUdp = null; }
        }
        IPEndPoint lanBroadcastEP = new IPEndPoint(IPAddress.Broadcast, LAN_PORT);
        IPEndPoint lanMulticastEP = new IPEndPoint(mcastAddr, LAN_PORT);

        // 2. Start Internet MQTT pub/sub client (deterministic primary broker by room hash to prevent split-brain!)
        int primaryBrokerChoice = Convert.ToInt32(roomHash.Substring(0, 2), 16) % 2;
        string primaryBroker = (primaryBrokerChoice == 0) ? "broker.emqx.io" : "broker.hivemq.com";
        string secondaryBroker = (primaryBrokerChoice == 0) ? "broker.hivemq.com" : "broker.emqx.io";
        string[] brokers = new string[] { primaryBroker, primaryBroker, secondaryBroker, "test.mosquitto.org" };
        SimpleMqttClient mqtt = new SimpleMqttClient(brokers, 1883, "sc_" + clientId, mqttTopic, (m) => handleIncoming(m, false));
        mqtt.StartBackground();

        string lastLocalPayload = (myTeam == 2) ? "0|0|0|0|0|0|0|0|2" : "0|0|0|0|0|0|0|0|0";
        string myCurrentMap = "";
        string lastFollowedMap = "";
        DateTime lastFollowUtc = DateTime.MinValue;
        string lastRosterSnapshot = null;
        long localSeq = 1;
        int tick = 0;

        while (_running)
        {
            try
            {
                if (parentPid == 0 && tick % 15 == 0 && File.Exists(gamePidPath))
                {
                    try
                    {
                        string pidTxt = File.ReadAllText(gamePidPath).Trim();
                        int parsedPid;
                        if (int.TryParse(pidTxt, out parsedPid) && parsedPid > 0) parentPid = parsedPid;
                    }
                    catch { }
                }

                if (parentPid > 0 && tick % 20 == 0)
                {
                    try
                    {
                        var proc = Process.GetProcessById(parentPid);
                        if (proc == null || proc.HasExited) break;
                    }
                    catch { break; }
                }

                bool isPipeLive;
                string pipeLocal;
                List<string> eventsToSendNow = null;
                lock (ipcLock)
                {
                    isPipeLive = pipeActive;
                    pipeLocal = latestLocalFromPipe;
                    if (outEvents.Count > 0)
                    {
                        eventsToSendNow = new List<string>(outEvents.Count);
                        for (int ei = outEvents.Count - 1; ei >= 0; ei--)
                        {
                            eventsToSendNow.Add(outEvents[ei].Payload);
                            outEvents[ei].SendsRemaining--;
                            if (outEvents[ei].SendsRemaining <= 0) outEvents.RemoveAt(ei);
                        }
                    }
                }

                if (!string.IsNullOrEmpty(pipeLocal))
                {
                    lastLocalPayload = pipeLocal;
                }
                else if (!isPipeLive && File.Exists(localStatePath))
                {
                    try
                    {
                        using (var fs = new FileStream(localStatePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                        using (var sr = new StreamReader(fs, Encoding.UTF8))
                        {
                            string line = sr.ReadLine();
                            if (!string.IsNullOrEmpty(line)) lastLocalPayload = line.Trim();
                        }
                    }
                    catch { }
                }

                // Read current active map written by SLiMECORE_OnlineSync Lua mod
                if (tick % 8 == 0 && File.Exists(currentMapPath))
                {
                    try
                    {
                        string cm = File.ReadAllText(currentMapPath).Trim();
                        if (!string.IsNullOrEmpty(cm)) myCurrentMap = Sanitize(cm);
                    }
                    catch { }
                }

                // Broadcast match travel when Host clicks PLAY in Main Menu Custom Lobby
                if (tick % 6 == 0 && File.Exists(outgoingTravelPath))
                {
                    try
                    {
                        string mapPath = File.ReadAllText(outgoingTravelPath).Trim();
                        File.Delete(outgoingTravelPath);
                        if (!string.IsNullOrEmpty(mapPath))
                        {
                            myCurrentMap = Sanitize(mapPath);
                            string trvMsg = "TRV|" + roomHash + "|" + clientId + "|" + mapPath;
                            Console.WriteLine("[Room:" + displayRoom + "] Broadcasting match start -> " + mapPath);
                            if (lanUdp != null)
                            {
                                byte[] tb = Encoding.UTF8.GetBytes(trvMsg);
                                try { lanUdp.Send(tb, tb.Length, lanMulticastEP); } catch { }
                                try { lanUdp.Send(tb, tb.Length, lanBroadcastEP); } catch { }
                            }
                            mqtt.Publish(trvMsg);
                        }
                    }
                    catch { }
                }

                string stateCsv = NormalizeStateCsv(lastLocalPayload);
                long seqNow = localSeq++;
                string wireMsg = "ST|" + roomHash + "|" + clientId + "|" + safeName + "|" + myTeam + "|" + safeHero + "|" + stateCsv + "|" + (isHost ? "1" : "0") + "|" + myCurrentMap + "|" + seqNow;

                // Broadcast any pending combat events (3x redundant delivery for lossy links)
                if (eventsToSendNow != null)
                {
                    foreach (string evPay in eventsToSendNow)
                    {
                        string evWire = "EVT|" + roomHash + "|" + clientId + "|" + evPay;
                        if (lanUdp != null)
                        {
                            byte[] eb = Encoding.UTF8.GetBytes(evWire);
                            try { lanUdp.Send(eb, eb.Length, lanMulticastEP); } catch { }
                            try { lanUdp.Send(eb, eb.Length, lanBroadcastEP); } catch { }
                        }
                        mqtt.Publish(evWire);
                    }
                }

                // Send via LAN broadcast + multicast (full ~28 Hz)
                if (lanUdp != null)
                {
                    try
                    {
                        byte[] b = Encoding.UTF8.GetBytes(wireMsg);
                        try { lanUdp.Send(b, b.Length, lanMulticastEP); } catch { }
                        try { lanUdp.Send(b, b.Length, lanBroadcastEP); } catch { }
                    }
                    catch { }

                    try
                    {
                        IPEndPoint senderEP = new IPEndPoint(IPAddress.Any, 0);
                        while (lanUdp.Available > 0)
                        {
                            byte[] resp = lanUdp.Receive(ref senderEP);
                            if (resp != null && resp.Length > 0)
                            {
                                handleIncoming(Encoding.UTF8.GetString(resp), true);
                            }
                        }
                    }
                    catch { }
                }

                // Send via Internet MQTT relay:
                // - If all active peers are already on 1ms LAN, throttle MQTT to 1 Hz keepalive
                // - Otherwise publish at ~14 Hz (every 2nd 35ms tick) to avoid public broker rate limits!
                bool allPeersOnLan = false;
                lock (peersLock)
                {
                    if (peers.Count > 0)
                    {
                        allPeersOnLan = true;
                        DateTime chkNow = DateTime.UtcNow;
                        foreach (var kv in peers)
                        {
                            if ((chkNow - kv.Value.LastLanSeenUtc).TotalSeconds > 2.5) { allPeersOnLan = false; break; }
                        }
                    }
                }
                if (allPeersOnLan)
                {
                    if (tick % 28 == 0) mqtt.Publish(wireMsg);
                }
                else
                {
                    if (tick % 2 == 0) mqtt.Publish(wireMsg);
                }

                // Build deterministic slot ordering and write remote_state.txt
                int mySlot = 1;
                string remoteList = "";
                int peerCount = 0;
                lock (peersLock)
                {
                    DateTime now = DateTime.UtcNow;
                    List<string> stale = new List<string>();
                    foreach (var kv in peers)
                    {
                        if ((now - kv.Value.LastSeenUtc).TotalSeconds > 8.0) stale.Add(kv.Key);
                    }
                    foreach (string k in stale)
                    {
                        Console.WriteLine("[Room:" + displayRoom + "] Player left: " + peers[k].Name);
                        peers.Remove(k);
                    }

                    List<string> allIds = new List<string>();
                    allIds.Add(clientId);
                    foreach (var kv in peers) allIds.Add(kv.Key);
                    allIds.Sort(StringComparer.OrdinalIgnoreCase);

                    Dictionary<string, int> slotMap = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
                    for (int i = 0; i < allIds.Count; i++) slotMap[allIds[i]] = i + 1;
                    mySlot = slotMap[clientId];

                    StringBuilder sb = new StringBuilder();
                    StringBuilder rosterSb = new StringBuilder();
                    string hostArenaMap = "";
                    bool first = true;
                    foreach (var kv in peers)
                    {
                        CodePeer p = kv.Value;
                        string peerUid = "0000000000000000000000" + (p.ClientId.Length >= 10 ? p.ClientId.Substring(0, 10) : p.ClientId.PadLeft(10, '0')).ToLowerInvariant();
                        rosterSb.Append(peerUid).Append("|")
                                .Append(p.Name).Append("|")
                                .Append(p.Team).Append("|")
                                .Append(p.Hero).Append("|")
                                .Append(p.IsHost ? "1" : "0").Append("|")
                                .Append(p.CurrentMap ?? "").Append("\n");

                        if (!string.IsNullOrEmpty(p.CurrentMap) &&
                            p.CurrentMap.StartsWith("/Game/", StringComparison.OrdinalIgnoreCase) &&
                            p.CurrentMap.IndexOf("MainMenu", StringComparison.OrdinalIgnoreCase) < 0)
                        {
                            if (p.IsHost || string.IsNullOrEmpty(hostArenaMap))
                            {
                                hostArenaMap = p.CurrentMap;
                            }
                        }

                        if (p.Team == 2) continue; // Spectators remain invisible
                        if (!first) sb.Append(";");
                        first = false;
                        int pSlot = slotMap.ContainsKey(p.ClientId) ? slotMap[p.ClientId] : 2;
                        sb.Append(p.ClientId).Append(",")
                          .Append(pSlot).Append(",")
                          .Append(p.Name).Append(",")
                          .Append(p.Team).Append(",")
                          .Append(p.Hero).Append(",")
                          .Append(p.StateCsv);
                    }
                    remoteList = sb.ToString();
                    peerCount = peers.Count;

                    // Update lobby_roster.txt whenever connected players/maps change so SLiMECORE_Backend.exe shows them in Main Menu
                    string newRoster = rosterSb.ToString();
                    if (newRoster != lastRosterSnapshot || tick % 40 == 0)
                    {
                        lastRosterSnapshot = newRoster;
                        try { File.WriteAllText(lobbyRosterPath, newRoster); } catch { }
                    }

                    // Continuous Follow-the-Host: if we are a Joiner (or sitting in MainMenu) and Host is in a 3D Arena map, auto-follow!
                    if (!isHost && !string.IsNullOrEmpty(hostArenaMap))
                    {
                        bool alreadyThere = !string.IsNullOrEmpty(myCurrentMap) &&
                                            string.Equals(myCurrentMap, hostArenaMap, StringComparison.OrdinalIgnoreCase);
                        bool recentlyTriggered = string.Equals(lastFollowedMap, hostArenaMap, StringComparison.OrdinalIgnoreCase) &&
                                                 (DateTime.UtcNow - lastFollowUtc).TotalSeconds < 15.0;
                        if (!alreadyThere && !recentlyTriggered)
                        {
                            lastFollowedMap = hostArenaMap;
                            lastFollowUtc = DateTime.UtcNow;
                            Console.WriteLine("[Room:" + displayRoom + "] Following Host into arena -> " + hostArenaMap);
                            try { File.WriteAllText(incomingTravelPath, hostArenaMap); } catch { }
                        }
                    }
                }

                lock (ipcLock)
                {
                    sharedMySlot = mySlot;
                    sharedRemoteList = remoteList;
                    latestRemoteLineForPipe = mySlot + "|" + displayRoom + "|" + remoteList + "|";
                }

                // Only touch disk for remote_state.txt if the zero-disk RAM pipe is NOT connected
                if (!isPipeLive)
                {
                    try
                    {
                        string content = mySlot + "\n" + remoteList + "\n" + displayRoom + "\n";
                        File.WriteAllText(remoteTmpPath, content);
                        if (File.Exists(remoteStatePath)) File.Delete(remoteStatePath);
                        File.Move(remoteTmpPath, remoteStatePath);
                    }
                    catch
                    {
                        try
                        {
                            using (var fs = new FileStream(remoteStatePath, FileMode.Create, FileAccess.Write, FileShare.ReadWrite))
                            using (var sw = new StreamWriter(fs, Encoding.UTF8))
                            {
                                sw.Write(mySlot + "\n" + remoteList + "\n" + displayRoom + "\n");
                            }
                        }
                        catch { }
                    }
                }

                if (tick % 30 == 0)
                {
                    string status = mqtt.IsConnected ? ("Online via " + mqtt.ActiveBroker + (isPipeLive ? " [RAM-IPC]" : "")) : "LAN Only / Reconnecting";
                    try { Console.Title = "SLiMECORE Room: " + displayRoom + " | Players: " + (peerCount + 1) + " | " + status; } catch { }
                }

                tick++;
                Thread.Sleep(35);
            }
            catch
            {
                Thread.Sleep(100);
            }
        }

        string byeMsg = "BYE|" + roomHash + "|" + clientId;
        try { mqtt.Publish(byeMsg); } catch { }
        try
        {
            if (lanUdp != null)
            {
                byte[] b = Encoding.UTF8.GetBytes(byeMsg);
                lanUdp.Send(b, b.Length, lanBroadcastEP);
                lanUdp.Close();
            }
        }
        catch { }
        try { mqtt.Stop(); } catch { }
        try { File.WriteAllText(configPath, "ENABLED=0\n"); } catch { }
        try { if (File.Exists(lobbyRosterPath)) File.Delete(lobbyRosterPath); } catch { }
        try { if (File.Exists(currentMapPath)) File.Delete(currentMapPath); } catch { }
    }

    private class SimpleMqttClient
    {
        private readonly string[] _brokers;
        private readonly int _port;
        private readonly string _clientId;
        private readonly string _topic;
        private readonly Action<string> _onMessage;
        private readonly object _writeLock = new object();
        private TcpClient _tcp;
        private NetworkStream _stream;
        private volatile bool _stop = false;
        private volatile bool _connected = false;
        private string _activeBroker = "";
        private DateTime _lastPingUtc = DateTime.UtcNow;

        public bool IsConnected { get { return _connected; } }
        public string ActiveBroker { get { return _activeBroker; } }

        public SimpleMqttClient(string[] brokers, int port, string clientId, string topic, Action<string> onMessage)
        {
            _brokers = brokers;
            _port = port;
            _clientId = clientId;
            _topic = topic;
            _onMessage = onMessage;
        }

        public void StartBackground()
        {
            Thread t = new Thread(RunLoop);
            t.IsBackground = true;
            t.Start();
        }

        public void Stop()
        {
            _stop = true;
            CloseSocket();
        }

        private void CloseSocket()
        {
            _connected = false;
            try { if (_stream != null) _stream.Close(); } catch { }
            try { if (_tcp != null) _tcp.Close(); } catch { }
            _stream = null;
            _tcp = null;
        }

        private static byte[] EncodeRemainingLength(int len)
        {
            List<byte> outBytes = new List<byte>();
            do
            {
                int digit = len % 128;
                len /= 128;
                if (len > 0) digit |= 0x80;
                outBytes.Add((byte)digit);
            } while (len > 0);
            return outBytes.ToArray();
        }

        private static byte[] EncodeUtf8String(string s)
        {
            byte[] utf = Encoding.UTF8.GetBytes(s);
            byte[] buf = new byte[2 + utf.Length];
            buf[0] = (byte)((utf.Length >> 8) & 0xFF);
            buf[1] = (byte)(utf.Length & 0xFF);
            Buffer.BlockCopy(utf, 0, buf, 2, utf.Length);
            return buf;
        }

        private void SendRaw(byte[] packet)
        {
            lock (_writeLock)
            {
                if (_stream == null) return;
                _stream.Write(packet, 0, packet.Length);
            }
        }

        public void Publish(string payload)
        {
            if (!_connected || _stream == null) return;
            try
            {
                byte[] topicBuf = EncodeUtf8String(_topic);
                byte[] payBuf = Encoding.UTF8.GetBytes(payload);
                int remLen = topicBuf.Length + payBuf.Length;
                byte[] remBytes = EncodeRemainingLength(remLen);
                byte[] pkt = new byte[1 + remBytes.Length + remLen];
                pkt[0] = 0x30; // PUBLISH QoS 0
                Buffer.BlockCopy(remBytes, 0, pkt, 1, remBytes.Length);
                Buffer.BlockCopy(topicBuf, 0, pkt, 1 + remBytes.Length, topicBuf.Length);
                Buffer.BlockCopy(payBuf, 0, pkt, 1 + remBytes.Length + topicBuf.Length, payBuf.Length);
                SendRaw(pkt);

                if ((DateTime.UtcNow - _lastPingUtc).TotalSeconds >= 15.0)
                {
                    _lastPingUtc = DateTime.UtcNow;
                    SendRaw(new byte[] { 0xC0, 0x00 }); // PINGREQ
                }
            }
            catch
            {
                CloseSocket();
            }
        }

        private static bool ReadExact(NetworkStream stream, byte[] buf, int count)
        {
            int offset = 0;
            while (offset < count)
            {
                int n = stream.Read(buf, offset, count - offset);
                if (n <= 0) return false;
                offset += n;
            }
            return true;
        }

        private void RunLoop()
        {
            int brokerIdx = 0;
            while (!_stop)
            {
                string host = _brokers[brokerIdx % _brokers.Length];
                brokerIdx++;
                try
                {
                    TcpClient tcp = new TcpClient();
                    IAsyncResult ar = tcp.BeginConnect(host, _port, null, null);
                    if (!ar.AsyncWaitHandle.WaitOne(4000))
                    {
                        try { tcp.Close(); } catch { }
                        continue;
                    }
                    tcp.EndConnect(ar);
                    tcp.NoDelay = true;
                    tcp.ReceiveTimeout = 35000;
                    tcp.SendTimeout = 5000;
                    NetworkStream stream = tcp.GetStream();

                    // Build MQTT 3.1.1 CONNECT
                    byte[] proto = EncodeUtf8String("MQTT");
                    byte[] cid = EncodeUtf8String(_clientId);
                    List<byte> varAndPay = new List<byte>();
                    varAndPay.AddRange(proto);
                    varAndPay.Add(0x04); // Protocol Level 4 (3.1.1)
                    varAndPay.Add(0x02); // Clean Session
                    varAndPay.Add(0x00); // Keep Alive MSB
                    varAndPay.Add(0x28); // Keep Alive LSB (40s)
                    varAndPay.AddRange(cid);

                    byte[] rem = EncodeRemainingLength(varAndPay.Count);
                    List<byte> connPkt = new List<byte>();
                    connPkt.Add(0x10);
                    connPkt.AddRange(rem);
                    connPkt.AddRange(varAndPay);
                    stream.Write(connPkt.ToArray(), 0, connPkt.Count);

                    // Read CONNACK (4 bytes)
                    byte[] ack = new byte[4];
                    if (!ReadExact(stream, ack, 4) || ack[0] != 0x20 || ack[3] != 0x00)
                    {
                        try { tcp.Close(); } catch { }
                        continue;
                    }

                    // SUBSCRIBE to topic (QoS 0)
                    byte[] subTopic = EncodeUtf8String(_topic);
                    List<byte> subBody = new List<byte>();
                    subBody.Add(0x00);
                    subBody.Add(0x01); // Packet ID = 1
                    subBody.AddRange(subTopic);
                    subBody.Add(0x00); // QoS 0
                    byte[] subRem = EncodeRemainingLength(subBody.Count);
                    List<byte> subPkt = new List<byte>();
                    subPkt.Add(0x82);
                    subPkt.AddRange(subRem);
                    subPkt.AddRange(subBody);
                    stream.Write(subPkt.ToArray(), 0, subPkt.Count);

                    _tcp = tcp;
                    _stream = stream;
                    _activeBroker = host;
                    _lastPingUtc = DateTime.UtcNow;
                    DateTime connectedSinceUtc = DateTime.UtcNow;
                    bool isFallbackBroker = !string.Equals(host, _brokers[0], StringComparison.OrdinalIgnoreCase);
                    _connected = true;
                    Console.WriteLine("[SyncBridge] Connected to Room Relay: " + host + ":" + _port + (isFallbackBroker ? " (fallback - will retry primary)" : " (primary)"));

                    // Read loop
                    byte[] one = new byte[1];
                    while (!_stop && _connected)
                    {
                        // Periodically return from fallback broker to room's deterministic primary broker to heal split-brain
                        if (isFallbackBroker && (DateTime.UtcNow - connectedSinceUtc).TotalSeconds > 45.0)
                        {
                            brokerIdx = 0;
                            break;
                        }
                        if (!ReadExact(stream, one, 1)) break;
                        byte hdr = one[0];
                        int mult = 1;
                        int remLen = 0;
                        bool okLen = true;
                        for (int i = 0; i < 4; i++)
                        {
                            if (!ReadExact(stream, one, 1)) { okLen = false; break; }
                            byte enc = one[0];
                            remLen += (enc & 127) * mult;
                            mult *= 128;
                            if ((enc & 128) == 0) break;
                        }
                        if (!okLen) break;

                        byte[] body = remLen > 0 ? new byte[remLen] : new byte[0];
                        if (remLen > 0 && !ReadExact(stream, body, remLen)) break;

                        int pktType = (hdr >> 4) & 0x0F;
                        if (pktType == 3 && body.Length >= 2) // PUBLISH
                        {
                            int tLen = (body[0] << 8) | body[1];
                            int pos = 2 + tLen;
                            int qos = (hdr >> 1) & 0x03;
                            if (qos > 0) pos += 2; // Packet ID
                            if (pos <= body.Length)
                            {
                                string msg = Encoding.UTF8.GetString(body, pos, body.Length - pos);
                                if (_onMessage != null) _onMessage(msg);
                            }
                        }
                    }
                }
                catch { }
                finally
                {
                    CloseSocket();
                }

                if (!_stop) Thread.Sleep(1500);
            }
        }
    }
}
