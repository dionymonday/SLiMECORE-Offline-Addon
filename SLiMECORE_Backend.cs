using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

public class SLiMECORE_Backend
{
    private static HttpListener listener;
    private static TcpListener tcpListener;
    private static bool running = true;
    private static readonly object wsLock = new object();
    private static readonly List<NetworkStream> wsStreams = new List<NetworkStream>();
    private static readonly object lobbyTeamsLock = new object();
    private static string lastPatchedTeamsJson = null;
    private static int lobbyVersion = 1;
    private static readonly object logLock = new object();
    private static string logPath = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "backend_requests.log");

    private static void Log(string msg)
    {
        try
        {
            string line = string.Format("[{0:HH:mm:ss.fff}] {1}", DateTime.UtcNow, msg);
            Console.WriteLine(line);
            lock (logLock)
            {
                if (File.Exists(logPath) && new FileInfo(logPath).Length > 2 * 1024 * 1024)
                {
                    File.WriteAllText(logPath, "");
                }
                File.AppendAllText(logPath, line + "\r\n");
            }
        }
        catch { }
    }

    static void Main(string[] args)
    {
        bool createdNew;
        using (Mutex mutex = new Mutex(true, "SLiMECORE_OfflineBackend_Mutex", out createdNew))
        {
            if (!createdNew)
            {
                Log("SLiMECORE Backend mutex already exists - process already running.");
                return;
            }

            Log("Starting SLiMECORE Offline Backend (TcpListener + WebSocket) on 127.0.0.1:8080...");

            try
            {
                tcpListener = new TcpListener(IPAddress.Loopback, 8080);
                try { tcpListener.Server.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true); } catch { }
                tcpListener.Start();
                Log("SLiMECORE Offline Backend listening on http://127.0.0.1:8080/ (HTTP + WebSocket)");

                ThreadPool.QueueUserWorkItem((o) =>
                {
                    while (running)
                    {
                        try
                        {
                            TcpClient client = tcpListener.AcceptTcpClient();
                            ThreadPool.QueueUserWorkItem((c) => HandleTcpClient((TcpClient)c), client);
                        }
                        catch (Exception)
                        {
                            if (!running) break;
                        }
                    }
                });
            }
            catch (Exception ex)
            {
                Log("Error starting TcpListener backend: " + ex.Message);
                return;
            }

            string lastPushedRoster = "";
            while (running)
            {
                Thread.Sleep(1000);
                try
                {
                    int wsCount;
                    lock (wsLock) { wsCount = wsStreams.Count; }
                    if (wsCount > 0)
                    {
                        string curRoster = ReadRawLobbyRoster();
                        if (curRoster != null && curRoster != lastPushedRoster)
                        {
                            lastPushedRoster = curRoster;
                            lobbyVersion++;
                            BroadcastLobbySessionUpdate();
                        }
                    }
                }
                catch { }
            }
        }
    }

    private static readonly object _liveConfigLock = new object();
    private static readonly Dictionary<string, string> _cachedLiveConfigSheets = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

    private static readonly Dictionary<string, string> _gidToSheetFile = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
    {
        { "0", "Index.csv" },
        { "1749923926", "Features.csv" },
        { "1734200732", "Weapons.csv" },
        { "379674270", "Attributes.csv" },
        { "511676998", "Movement.csv" },
        { "1113459776", "Value.csv" },
        { "66591972", "Vector.csv" },
        { "1812987757", "String.csv" },
        { "406861775", "Tiers.csv" },
        { "227898765", "Generic.csv" },
        { "1072636917", "Matchmaking.csv" },
        { "928566557", "MatchStateDefinition.csv" }
    };

    private static bool IsLiveConfigRequest(string rawUrl)
    {
        if (string.IsNullOrEmpty(rawUrl)) return false;
        string lower = rawUrl.ToLowerInvariant();
        return lower.Contains("liveconfig") || lower.Contains("/spreadsheets/") || lower.Contains("/export?");
    }

    private static string GetLiveConfigSheetsDirectory()
    {
        string[] candidates = new string[]
        {
            Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "LiveConfig_Sheets"),
            Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "SLIMECORE Playtest", "LiveConfig_Sheets"),
            @"F:\Slime core core files\SLIMECORE Playtest\LiveConfig_Sheets",
            @"F:\Slime core core files\LiveConfig_Sheets"
        };
        foreach (var dir in candidates)
        {
            try
            {
                if (Directory.Exists(dir)) return dir;
            }
            catch { }
        }
        return "";
    }

    private static string GetLiveConfigCsv(string rawUrl)
    {
        string gid = "0";
        if (!string.IsNullOrEmpty(rawUrl))
        {
            Match m = Regex.Match(rawUrl, @"[?&]gid=([^&\s]+)", RegexOptions.IgnoreCase);
            if (m.Success && m.Groups.Count > 1)
            {
                string rawGid = m.Groups[1].Value.Trim();
                double parsedGid;
                if (double.TryParse(rawGid, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out parsedGid))
                {
                    gid = ((long)Math.Round(parsedGid)).ToString(System.Globalization.CultureInfo.InvariantCulture);
                }
                else
                {
                    gid = rawGid;
                }
            }
        }

        string fileName;
        if (!_gidToSheetFile.TryGetValue(gid, out fileName))
        {
            fileName = "Index.csv";
        }

        lock (_liveConfigLock)
        {
            string cached;
            if (_cachedLiveConfigSheets.TryGetValue(fileName, out cached))
            {
                return cached;
            }

            string sheetsDir = GetLiveConfigSheetsDirectory();
            if (!string.IsNullOrEmpty(sheetsDir))
            {
                string fullPath = Path.Combine(sheetsDir, fileName);
                if (File.Exists(fullPath))
                {
                    try
                    {
                        string csvText = File.ReadAllText(fullPath, Encoding.UTF8);
                        _cachedLiveConfigSheets[fileName] = csvText;
                        Log(string.Format("Loaded LiveConfig sheet {0} (gid={1}, {2} bytes) from {3}", fileName, gid, csvText.Length, fullPath));
                        return csvText;
                    }
                    catch (Exception ex)
                    {
                        Log("Error reading LiveConfig sheet " + fullPath + ": " + ex.Message);
                    }
                }
            }
        }

        // Fallback if LiveConfig_Sheets directory is missing
        if (gid == "0")
        {
            return "p,GID\r\nIndex,0\r\nFeatures,1749923926\r\n";
        }

        StringBuilder sb = new StringBuilder();
        sb.AppendLine(",bEnabled");
        HashSet<string> added = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        string[] criticalFeatures = new string[]
        {
            "UI.PlayerStatusBarV2",
            "UI.PlayerOverheadV2",
            "HUD.Enabled",
            "HUD.VerticalHealthbar",
            "HUD.Items",
            "HUD.StatusEffects",
            "HUD.AttributeList",
            "HUD.TeamIndicators",
            "UI.HUDPlayerMeters",
            "UI.HUDPlayerMetersSafetyReset",
            "UI.ArenaStatusV2",
            "UI.EscapeMenuv2",
            "UI.AnalogCursor",
            "Augments",
            "Cheats",
            "AllowClassSwaps",
            "LowHealthIndicationSound",
            "LowHealthOverlay"
        };
        foreach (var cf in criticalFeatures)
        {
            sb.AppendLine(cf + ",True");
            added.Add(cf);
        }
        return sb.ToString();
    }

    private static string GetSaveDirectory()
    {
        string[] candidates = new string[]
        {
            Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "GASShooter", "Saved", "SaveGames"),
            Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Saved", "SaveGames"),
            @"F:\Slime core core files\SLIMECORE Playtest\GASShooter\Saved\SaveGames"
        };
        foreach (var dir in candidates)
        {
            try
            {
                if (!Directory.Exists(dir))
                {
                    Directory.CreateDirectory(dir);
                }
                return dir;
            }
            catch { }
        }
        return AppDomain.CurrentDomain.BaseDirectory;
    }

    private static string GetAssetsDirectory()
    {
        string[] candidates = new string[]
        {
            Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "CorehunterStudio_Assets"),
            Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "SLIMECORE Playtest", "CorehunterStudio_Assets"),
            @"F:\Slime core core files\SLIMECORE Playtest\CorehunterStudio_Assets",
            @"F:\Slime core core files\CorehunterStudio_Assets"
        };
        foreach (var dir in candidates)
        {
            try
            {
                if (Directory.Exists(dir)) return dir;
            }
            catch { }
        }
        return "";
    }

    private static bool TryServeStaticAsset(string rawUrl, out byte[] contentBytes, out string contentType)
    {
        contentBytes = null;
        contentType = "application/octet-stream";
        if (string.IsNullOrEmpty(rawUrl)) return false;

        string cleanPath = rawUrl.Split('?')[0].Trim();
        string lower = cleanPath.ToLowerInvariant();

        string assetsDir = GetAssetsDirectory();
        if (string.IsNullOrEmpty(assetsDir)) return false;

        string fileName = null;
        if (lower == "/overlay" || lower == "/stream_overlay.html" || lower.EndsWith("/stream_overlay.html"))
        {
            fileName = "stream_overlay.html";
        }
        else if (lower == "/current_match.json" || lower.EndsWith("/current_match.json"))
        {
            string matchPath = Path.Combine(assetsDir, "current_match.json");
            contentType = "application/json; charset=utf-8";
            if (File.Exists(matchPath))
            {
                contentBytes = File.ReadAllBytes(matchPath);
            }
            else
            {
                contentBytes = Encoding.UTF8.GetBytes("{\"status\":\"IDLE\"}");
            }
            return true;
        }
        else if (lower == "/index.html" || lower.EndsWith("/index.html"))
        {
            fileName = "index.html";
        }
        else if (lower.StartsWith("/corehunterstudio_assets/") || lower.StartsWith("/portraits/") ||
                 lower.EndsWith(".png") || lower.EndsWith(".jpg") || lower.EndsWith(".dds"))
        {
            string rel = cleanPath.TrimStart('/');
            if (rel.StartsWith("CorehunterStudio_Assets/", StringComparison.OrdinalIgnoreCase))
            {
                rel = rel.Substring("CorehunterStudio_Assets/".Length);
            }
            else if (rel.StartsWith("portraits/", StringComparison.OrdinalIgnoreCase))
            {
                rel = rel.Substring("portraits/".Length);
            }
            if (!rel.Contains(".."))
            {
                fileName = Path.GetFileName(rel);
            }
        }

        if (string.IsNullOrEmpty(fileName)) return false;

        string fullPath = Path.Combine(assetsDir, fileName);
        if (!File.Exists(fullPath)) return false;

        string ext = Path.GetExtension(fullPath).ToLowerInvariant();
        if (ext == ".html") contentType = "text/html; charset=utf-8";
        else if (ext == ".json") contentType = "application/json; charset=utf-8";
        else if (ext == ".png") contentType = "image/png";
        else if (ext == ".jpg" || ext == ".jpeg") contentType = "image/jpeg";
        else if (ext == ".css") contentType = "text/css; charset=utf-8";
        else if (ext == ".js") contentType = "application/javascript; charset=utf-8";

        contentBytes = File.ReadAllBytes(fullPath);
        return true;
    }

    private static string GetPlayerDisplayName()
    {
        try
        {
            string nameFile = Path.Combine(GetSaveDirectory(), "PlayerName.txt");
            if (File.Exists(nameFile))
            {
                string name = File.ReadAllText(nameFile).Trim();
                if (!string.IsNullOrEmpty(name)) return name;
            }
            else
            {
                File.WriteAllText(nameFile, "CoreHunter");
            }
        }
        catch { }
        return "CoreHunter";
    }

    public static string ProcessEndpoint(string rawUrl, string httpMethod, out int statusCode)
    {
        return ProcessEndpoint(rawUrl, httpMethod, "", out statusCode);
    }

    public static string ProcessEndpoint(string rawUrl, string httpMethod, string body, out int statusCode)
    {
        statusCode = 200;
        rawUrl = rawUrl ?? "";
        httpMethod = (httpMethod ?? "GET").ToUpperInvariant();
        body = body ?? "";
        string responseData = "";
        string saveDir = GetSaveDirectory();

        if (rawUrl.Contains("time"))
        {
            responseData = "{\"currentTime\":\"" + DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ss.fffZ") + "\"}";
        }
        else if (IsLiveConfigRequest(rawUrl))
        {
            responseData = GetLiveConfigCsv(rawUrl);
        }
        else if (rawUrl.Contains("ams-qosm") || rawUrl.Contains("qos"))
        {
            responseData = "{\"servers\":[{\"alias\":\"local\",\"region\":\"us-east-1\",\"ip\":\"127.0.0.1\",\"port\":7777,\"last_update\":\"2026-10-25T00:00:00Z\",\"status\":\"ACTIVE\"}]}";
        }
        else if ((rawUrl.Contains("oauth") || rawUrl.Contains("token")) && !rawUrl.Contains("cloudsave") && !rawUrl.Contains("/records/"))
        {
            string pName = GetPlayerDisplayName();
            responseData = "{\"access_token\":\"mock_offline_access_token_123\",\"refresh_token\":\"mock_offline_refresh_token_123\",\"token_type\":\"Bearer\",\"expires_in\":864000,\"refresh_expires_in\":864000,\"user_id\":\"00000000000000000000000000000001\",\"userId\":\"00000000000000000000000000000001\",\"display_name\":\"" + pName + "\",\"displayName\":\"" + pName + "\",\"namespace\":\"genpop\",\"is_operator\":true,\"roles\":[\"admin\"],\"permissions\":[],\"bans\":[]}";
        }
        else if (rawUrl.Contains("users/me") && !rawUrl.Contains("attributes") && !rawUrl.Contains("profiles") && !rawUrl.Contains("entitlement") && (rawUrl.Contains("/iam/") || rawUrl.EndsWith("users/me") || rawUrl.Contains("users/me?")))
        {
            string pName = GetPlayerDisplayName();
            responseData = "{\"userId\":\"00000000000000000000000000000001\",\"displayName\":\"" + pName + "\",\"namespace\":\"genpop\",\"emailAddress\":\"player@offline.local\",\"authType\":\"DEVICEID\",\"country\":\"US\",\"dateOfBirth\":\"2000-01-01\",\"roles\":[\"admin\"],\"permissions\":[],\"bans\":[],\"authenticators\":[],\"crossPlayEnabled\":false,\"completedTutorial\":true,\"bHasCompletedTutorial\":true,\"ndaSigned\":true}";
        }
        else if (rawUrl.Contains("legal") || rawUrl.Contains("agreement") || rawUrl.Contains("document") || rawUrl.Contains("nda"))
        {
            responseData = "{\"isSigned\":true,\"signed\":true,\"agreements\":[{\"id\":\"nda\",\"isSigned\":true,\"signed\":true}]}";
        }
        else if (rawUrl.Contains("platforms"))
        {
            string localName = EscapeJson(GetOnlineSyncLocalName(GetPlayerDisplayName()));
            List<RosterPeer> peers = GetOnlineSyncPeers();

            StringBuilder dataSb = new StringBuilder();
            dataSb.Append("{\"userId\":\"00000000000000000000000000000001\",\"displayName\":\"").Append(localName)
                  .Append("\",\"uniqueDisplayName\":\"").Append(localName).Append("#0001\",\"username\":\"").Append(localName)
                  .Append("\",\"platformId\":\"steam\",\"platformName\":\"steam\",\"platformUserId\":\"76561198000000001\",\"platformDisplayName\":\"").Append(localName)
                  .Append("\",\"platformInfos\":[{\"platformName\":\"steam\",\"platformId\":\"steam\",\"platformUserId\":\"76561198000000001\",\"platformDisplayName\":\"").Append(localName).Append("\",\"linkedAt\":\"2026-10-25T00:00:00Z\"}]}");

            StringBuilder upSb = new StringBuilder();
            upSb.Append("{\"00000000000000000000000000000001\":{\"justice\":\"00000000000000000000000000000001\",\"steam\":\"76561198000000001\"}");

            int idx = 2;
            foreach (var rp in peers)
            {
                string escPeer = EscapeJson(rp.Name);
                string steamId = "765611980000000" + idx.ToString("D2");
                dataSb.Append(",{\"userId\":\"").Append(rp.UserId).Append("\",\"displayName\":\"").Append(escPeer)
                      .Append("\",\"uniqueDisplayName\":\"").Append(escPeer).Append("#00").Append(idx.ToString("D2")).Append("\",\"username\":\"").Append(escPeer)
                      .Append("\",\"platformId\":\"steam\",\"platformName\":\"steam\",\"platformUserId\":\"").Append(steamId).Append("\",\"platformDisplayName\":\"").Append(escPeer)
                      .Append("\",\"platformInfos\":[{\"platformName\":\"steam\",\"platformId\":\"steam\",\"platformUserId\":\"").Append(steamId).Append("\",\"platformDisplayName\":\"").Append(escPeer).Append("\",\"linkedAt\":\"2026-10-25T00:00:00Z\"}]}");

                upSb.Append(",\"").Append(rp.UserId).Append("\":{\"justice\":\"").Append(rp.UserId).Append("\",\"steam\":\"").Append(steamId).Append("\"}");
                idx++;
            }
            upSb.Append("}");
            responseData = "{\"data\":[" + dataSb.ToString() + "],\"userIds\":" + upSb.ToString() + "}";
        }
        else if (rawUrl.Contains("profiles"))
        {
            string profFile = Path.Combine(saveDir, "Profile_CustomAttributes.json");
            if (httpMethod == "PUT" && rawUrl.Contains("customAttributes") && !string.IsNullOrEmpty(body))
            {
                try
                {
                    File.WriteAllText(profFile, body);
                    Log("Saved Profile_CustomAttributes.json (" + body.Length + " bytes)");
                }
                catch (Exception ex) { Log("Error saving profile: " + ex.Message); }
                responseData = body;
            }
            else if (rawUrl.Contains("customAttributes"))
            {
                string customAttr = "{}";
                if (File.Exists(profFile))
                {
                    try { customAttr = File.ReadAllText(profFile).Trim(); } catch { }
                    if (string.IsNullOrEmpty(customAttr)) customAttr = "{}";
                }
                responseData = customAttr.StartsWith("{") ? customAttr : "{\"customAttributes\":{}}";
            }
            else
            {
                string customAttr = "{}";
                if (File.Exists(profFile))
                {
                    try { customAttr = File.ReadAllText(profFile).Trim(); } catch { }
                    if (string.IsNullOrEmpty(customAttr)) customAttr = "{}";
                }
                if (!customAttr.StartsWith("{")) customAttr = "{}";
                string pName = GetOnlineSyncLocalName(GetPlayerDisplayName());
                List<RosterPeer> peers = GetOnlineSyncPeers();
                StringBuilder prSb = new StringBuilder();
                prSb.Append("[{\"userId\":\"00000000000000000000000000000001\",\"namespace\":\"genpop\",\"language\":\"en\",\"publicId\":\"CORE01\",\"userStatus\":\"ONLINE\",\"displayName\":\"").Append(EscapeJson(pName)).Append("\",\"uniqueDisplayName\":\"").Append(EscapeJson(pName)).Append("#0001\",\"customAttributes\":").Append(customAttr).Append("}");
                int pIdx = 2;
                foreach (var rp in peers)
                {
                    prSb.Append(",{\"userId\":\"").Append(rp.UserId).Append("\",\"namespace\":\"genpop\",\"language\":\"en\",\"publicId\":\"CORE").Append(pIdx.ToString("D2")).Append("\",\"userStatus\":\"ONLINE\",\"displayName\":\"").Append(EscapeJson(rp.Name)).Append("\",\"uniqueDisplayName\":\"").Append(EscapeJson(rp.Name)).Append("#00").Append(pIdx.ToString("D2")).Append("\",\"customAttributes\":{}}");
                    pIdx++;
                }
                prSb.Append("]");
                responseData = prSb.ToString();
            }
        }
        else if (rawUrl.Contains("record") || rawUrl.Contains("cloudsave"))
        {
            string recordKey = "default";
            int recIdx = rawUrl.IndexOf("/records/");
            if (recIdx >= 0)
            {
                recordKey = rawUrl.Substring(recIdx + "/records/".Length).Split('?')[0].Trim('/');
            }
            if (string.IsNullOrEmpty(recordKey)) recordKey = "default";
            recordKey = Regex.Replace(recordKey, @"[^a-zA-Z0-9_\-\.]", "_");
            string recordFile = Path.Combine(saveDir, "CloudSave_" + recordKey + ".json");

            if ((httpMethod == "POST" || httpMethod == "PUT") && !string.IsNullOrEmpty(body))
            {
                try
                {
                    File.WriteAllText(recordFile, body);
                    Log("Saved CloudSave_" + recordKey + ".json");
                }
                catch (Exception ex) { Log("Error saving record: " + ex.Message); }
                responseData = "{\"key\":\"" + recordKey + "\",\"namespace\":\"genpop\",\"userId\":\"00000000000000000000000000000001\",\"user_id\":\"00000000000000000000000000000001\",\"is_public\":true,\"created_at\":\"2026-10-25T00:00:00.000Z\",\"updated_at\":\"2026-10-25T00:00:00.000Z\",\"set_by\":\"CLIENT\",\"value\":" + (body.StartsWith("{") ? body : "{}") + "}";
            }
            else
            {
                string val = "{}";
                if (File.Exists(recordFile))
                {
                    try { val = File.ReadAllText(recordFile).Trim(); } catch { }
                    if (!val.StartsWith("{")) val = "{}";
                }
                responseData = "{\"key\":\"" + recordKey + "\",\"namespace\":\"genpop\",\"userId\":\"00000000000000000000000000000001\",\"user_id\":\"00000000000000000000000000000001\",\"is_public\":true,\"created_at\":\"2026-10-25T00:00:00.000Z\",\"updated_at\":\"2026-10-25T00:00:00.000Z\",\"set_by\":\"CLIENT\",\"value\":" + val + ",\"data\":[{\"key\":\"" + recordKey + "\",\"namespace\":\"genpop\",\"userId\":\"00000000000000000000000000000001\",\"user_id\":\"00000000000000000000000000000001\",\"is_public\":true,\"created_at\":\"2026-10-25T00:00:00.000Z\",\"updated_at\":\"2026-10-25T00:00:00.000Z\",\"set_by\":\"CLIENT\",\"value\":" + val + "}]}";
            }
        }
        else if (rawUrl.Contains("ugc") || rawUrl.Contains("contents") || rawUrl.Contains("build"))
        {
            string buildFile = Path.Combine(saveDir, "HeroBuilds.json");
            if ((httpMethod == "POST" || httpMethod == "PUT") && !string.IsNullOrEmpty(body))
            {
                try
                {
                    File.WriteAllText(buildFile, body);
                    Log("Saved HeroBuilds.json");
                }
                catch (Exception ex) { Log("Error saving build: " + ex.Message); }
                responseData = "{\"id\":\"mock_build_123\",\"status\":\"SUCCESS\",\"data\":[]}";
            }
            else
            {
                if (File.Exists(buildFile))
                {
                    try
                    {
                        string saved = File.ReadAllText(buildFile).Trim();
                        if (!string.IsNullOrEmpty(saved) && saved.StartsWith("{"))
                        {
                            responseData = saved.Contains("\"data\"") ? saved : "{\"data\":[" + saved + "],\"total\":1}";
                        }
                    }
                    catch { }
                }
                if (string.IsNullOrEmpty(responseData))
                {
                    responseData = "{\"data\":[],\"total\":0}";
                }
            }
        }
        else if (rawUrl.ToLowerInvariant().Contains("cosmetic"))
        {
            string cosFile = Path.Combine(saveDir, "Cosmetics_Loadout.json");
            if ((httpMethod == "POST" || httpMethod == "PUT" || httpMethod == "PATCH") && !string.IsNullOrEmpty(body))
            {
                try
                {
                    File.WriteAllText(cosFile, body);
                    Log("Saved Cosmetics_Loadout.json (" + body.Length + " bytes)");
                }
                catch (Exception ex) { Log("Error saving cosmetics: " + ex.Message); }
                responseData = body.StartsWith("{") ? body : "{\"status\":\"success\"}";
            }
            else
            {
                if (File.Exists(cosFile))
                {
                    try { responseData = File.ReadAllText(cosFile).Trim(); } catch { }
                }
                if (string.IsNullOrEmpty(responseData) || !responseData.StartsWith("{"))
                {
                    responseData = "{\"userId\":\"00000000000000000000000000000001\",\"equipped\":{},\"owned\":[],\"data\":[],\"total\":0}";
                }
            }
        }
        else if (rawUrl.ToLowerInvariant().Contains("achievement"))
        {
            string achFile = Path.Combine(saveDir, "Achievements.json");
            if ((httpMethod == "POST" || httpMethod == "PUT") && !string.IsNullOrEmpty(body))
            {
                try { File.WriteAllText(achFile, body); } catch { }
                responseData = "{\"status\":\"success\",\"data\":[]}";
            }
            else
            {
                responseData = "{\"data\":[],\"paging\":{},\"total\":0}";
            }
        }
        else if (rawUrl.ToLowerInvariant().Contains("friend") || rawUrl.ToLowerInvariant().Contains("presence"))
        {
            responseData = "{\"friendsId\":[],\"data\":[],\"total\":0,\"availability\":\"online\",\"activity\":\"Offline Mode\"}";
        }
        else if (rawUrl.Contains("challenge"))
        {
            responseData = "{\"data\":[],\"total\":0}";
        }
        else if (rawUrl.ToLowerInvariant().Contains("entitlement"))
        {
            responseData = "{\"data\":[" +
                "{\"id\":\"ent_basil\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_basil\",\"itemType\":\"HERO\",\"sku\":\"hero_basil\",\"name\":\"Basil\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_calico\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_calico\",\"itemType\":\"HERO\",\"sku\":\"hero_calico\",\"name\":\"Calico\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_knight\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_knight\",\"itemType\":\"HERO\",\"sku\":\"hero_knight\",\"name\":\"Knight\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_scanner\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_scanner\",\"itemType\":\"HERO\",\"sku\":\"hero_scanner\",\"name\":\"Scanner\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_operator\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_operator\",\"itemType\":\"HERO\",\"sku\":\"hero_operator\",\"name\":\"Operator\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_toxic\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_toxic\",\"itemType\":\"HERO\",\"sku\":\"hero_toxic\",\"name\":\"Toxic\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_selector\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_selector\",\"itemType\":\"HERO\",\"sku\":\"hero_selector\",\"name\":\"Selector\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_arms\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_arms\",\"itemType\":\"HERO\",\"sku\":\"hero_arms\",\"name\":\"Arms\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_buster\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_buster\",\"itemType\":\"HERO\",\"sku\":\"hero_buster\",\"name\":\"Buster\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_anise\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_anise\",\"itemType\":\"HERO\",\"sku\":\"hero_anise\",\"name\":\"Anise\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_marker\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_marker\",\"itemType\":\"HERO\",\"sku\":\"hero_marker\",\"name\":\"Marker\",\"status\":\"ACTIVE\"}," +
                "{\"id\":\"ent_glutton\",\"itemNamespace\":\"genpop\",\"itemId\":\"hero_glutton\",\"itemType\":\"HERO\",\"sku\":\"hero_glutton\",\"name\":\"Glutton\",\"status\":\"ACTIVE\"}" +
                "],\"total\":12}";
        }
        else if (rawUrl.Contains("attributes"))
        {
            responseData = "{\"attributes\":{},\"data\":[],\"total\":0}";
        }
        else if (rawUrl.Contains("inventor"))
        {
            responseData = "{\"data\":[],\"total\":0}";
        }
        else if (rawUrl.Contains("wallet") || rawUrl.Contains("currenc"))
        {
            string walletFile = Path.Combine(saveDir, "Wallet.json");
            if (File.Exists(walletFile))
            {
                try { responseData = File.ReadAllText(walletFile).Trim(); } catch { }
            }
            if (string.IsNullOrEmpty(responseData) || !responseData.StartsWith("{"))
            {
                responseData = "{\"data\":[{\"balance\":999999,\"currencyCode\":\"USB\",\"currencySymbol\":\"$\"},{\"balance\":999999,\"currencyCode\":\"FLOPPY\",\"currencySymbol\":\"$\"}],\"balance\":999999,\"currencyCode\":\"USB\",\"currencySymbol\":\"$\"}";
                try { File.WriteAllText(walletFile, responseData); } catch { }
            }
        }
        else if (rawUrl.Contains("season"))
        {
            responseData = "{\"id\":\"season1\",\"name\":\"Season 1\",\"tier\":1,\"exp\":0,\"requiredExp\":1000,\"status\":\"ACTIVE\",\"data\":[]}";
        }
        else if (rawUrl.Contains("matchmaking") || rawUrl.Contains("match2"))
        {
            responseData = "{\"ticketId\":\"mock_ticket_123\",\"matchId\":\"mock_session_123\",\"status\":\"MATCHED\",\"server\":{\"ip\":\"127.0.0.1\",\"port\":7777}}";
        }
        else if (rawUrl.Contains("party") || rawUrl.Contains("parties"))
        {
            string lowerUrl = rawUrl.ToLowerInvariant();
            if (httpMethod == "GET" && lowerUrl.Contains("users/me/parties"))
            {
                responseData = "{\"data\":[]}";
            }
            else
            {
                responseData = "{\"id\":\"00000000000000000000000000000003\",\"namespace\":\"genpop\",\"status\":\"ACTIVE\",\"statusV2\":\"ACTIVE\",\"leaderID\":\"00000000000000000000000000000001\",\"members\":[{\"id\":\"00000000000000000000000000000001\",\"status\":\"JOINED\",\"statusV2\":\"JOINED\"}],\"data\":[]}";
            }
        }
        else if (rawUrl.Contains("session") || rawUrl.Contains("gamesession"))
        {
            string lowerUrl = rawUrl.ToLowerInvariant();
            string cleanSessPath = lowerUrl.Split('?')[0].TrimEnd('/');
            if (httpMethod == "GET" && lowerUrl.Contains("users/me/gamesessions"))
            {
                responseData = "{\"data\":[]}";
            }
            else if (httpMethod == "POST" && cleanSessPath.EndsWith("/gamesessions"))
            {
                // Session Browser query! Show active Room Code lobby when OnlineSync is enabled
                bool syncActive;
                string roomName;
                int localTeam;
                bool localIsHost;
                GetOnlineSyncStatus(out syncActive, out roomName, out localTeam, out localIsHost);
                if (syncActive)
                {
                    responseData = "{\"data\":[" + BuildDynamicLobbySessionJson() + "],\"paging\":{}}";
                }
                else
                {
                    responseData = "{\"data\":[],\"paging\":{}}";
                }
            }
            else
            {
                string bodyLower = (body ?? "").ToLowerInvariant();
                bool isLobbySession = (bodyLower.Contains("\"configurationname\"") && bodyLower.Contains("lobby")) ||
                                      lowerUrl.Contains("00000000000000000000000000000006");
                if (isLobbySession)
                {
                    if (httpMethod == "POST" && !lowerUrl.EndsWith("/join"))
                    {
                        lock (lobbyTeamsLock) { lastPatchedTeamsJson = null; }
                        lobbyVersion = 1;
                    }
                    else if (httpMethod == "PATCH" && !string.IsNullOrEmpty(body))
                    {
                        string extractedTeams = ExtractJsonArrayField(body, "teams");
                        if (!string.IsNullOrEmpty(extractedTeams))
                        {
                            lock (lobbyTeamsLock) { lastPatchedTeamsJson = extractedTeams; }
                            lobbyVersion++;
                        }
                    }
                    responseData = BuildDynamicLobbySessionJson();
                }
                else
                {
                    if (httpMethod == "POST" && cleanSessPath.EndsWith("/gamesession"))
                    {
                        string mapPath = "/Game/Maps/Assault/Meta_Assault_AI";
                        if (bodyLower.Contains("shooting")) mapPath = "/Game/Maps/SET_Training/ShootingRange/ShootingRange_P";
                        else if (bodyLower.Contains("3lane")) mapPath = "/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map";
                        else if (bodyLower.Contains("siege_ai")) mapPath = "/Game/Maps/Modes/Meta_MTRB_Siege_AI";
                        try
                        {
                            Directory.CreateDirectory(saveDir);
                            File.WriteAllText(Path.Combine(saveDir, "pending_match_travel.txt"), mapPath);
                            DirectoryInfo saveParent = Directory.GetParent(saveDir);
                            string syncDir = Path.Combine(saveParent != null ? saveParent.FullName : saveDir, "OnlineSync");
                            Directory.CreateDirectory(syncDir);
                            File.WriteAllText(Path.Combine(syncDir, "outgoing_travel.txt"), mapPath);
                            Log("[LobbyPlay] Triggered local + room match travel -> " + mapPath);
                        }
                        catch (Exception ex)
                        {
                            Log("[LobbyPlay] Failed to write travel trigger: " + ex.Message);
                        }
                    }
                    int sessVer = (httpMethod == "POST") ? 1 : 2;
                    responseData = "{\"id\":\"00000000000000000000000000000002\",\"namespace\":\"genpop\",\"isActive\":true,\"version\":" + sessVer + ",\"status\":\"ACTIVE\",\"statusV2\":\"ACTIVE\",\"server\":{\"ip\":\"127.0.0.1\",\"port\":7777,\"status\":\"READY\",\"namespace\":\"genpop\",\"session_id\":\"00000000000000000000000000000002\",\"protocol\":\"UDP\",\"deployment\":\"local\",\"region\":\"us-east-1\",\"pod_name\":\"local-slimecore-ds\",\"is_override_game_version\":false},\"DSInformation\":{\"RequestedAt\":\"2026-10-25T00:00:00Z\",\"Status\":\"PREPARING\",\"StatusV2\":\"PREPARING\"},\"leaderID\":\"00000000000000000000000000000001\",\"members\":[{\"id\":\"00000000000000000000000000000001\",\"status\":\"JOINED\",\"statusV2\":\"JOINED\"}],\"configuration\":{\"name\":\"DefaultGameSession\",\"type\":\"DS\",\"minPlayers\":1,\"maxPlayers\":6,\"joinability\":\"OPEN\",\"inviteTimeout\":60,\"inactiveTimeout\":600},\"teams\":[{\"parties\":[{\"partyID\":\"00000000000000000000000000000003\",\"userIDs\":[\"00000000000000000000000000000001\"]}],\"userIDs\":[\"00000000000000000000000000000001\"]}],\"data\":[]}";
                }
            }
        }
        else if (rawUrl.Contains("lobby"))
        {
            if (rawUrl.ToLowerInvariant().Contains("messages"))
            {
                responseData = "[]";
            }
            else
            {
                responseData = "{\"status\":\"success\",\"code\":0,\"data\":{\"id\":\"00000000000000000000000000000004\"}}";
            }
        }
        else if (rawUrl.Contains("stat") || rawUrl.Contains("leaderboard") || rawUrl.Contains("social"))
        {
            string statsFile = Path.Combine(saveDir, "PlayerStats.json");
            if ((httpMethod == "POST" || httpMethod == "PUT") && !string.IsNullOrEmpty(body))
            {
                try
                {
                    File.WriteAllText(statsFile, body);
                    Log("Saved PlayerStats.json");
                }
                catch { }
                responseData = "{\"status\":\"success\",\"data\":[],\"total\":0}";
            }
            else
            {
                responseData = "{\"data\":[{\"statCode\":\"mmr\",\"value\":1200,\"userId\":\"00000000000000000000000000000001\",\"namespace\":\"genpop\"}],\"paging\":{},\"total\":1}";
            }
        }
        else
        {
            responseData = "{\"status\":\"success\",\"code\":0,\"data\":[],\"total\":0,\"userId\":\"00000000000000000000000000000001\",\"user_id\":\"00000000000000000000000000000001\",\"key\":\"default\",\"namespace\":\"genpop\",\"is_public\":true,\"created_at\":\"2026-10-25T00:00:00.000Z\",\"updated_at\":\"2026-10-25T00:00:00.000Z\",\"set_by\":\"CLIENT\",\"value\":{}}";
        }

        return responseData;
    }

    private static void HandleHttpRequest(HttpListenerContext ctx)
    {
        try
        {
            HttpListenerRequest req = ctx.Request;
            HttpListenerResponse resp = ctx.Response;

            resp.Headers.Add("Access-Control-Allow-Origin", "*");
            resp.Headers.Add("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS");
            resp.Headers.Add("Access-Control-Allow-Headers", "*");
            resp.ContentType = IsLiveConfigRequest(req.RawUrl) ? "text/csv; charset=utf-8" : "application/json";

            if (req.HttpMethod == "OPTIONS")
            {
                resp.StatusCode = 200;
                resp.Close();
                return;
            }

            if (req.HttpMethod == "GET")
            {
                byte[] staticBytes;
                string staticContentType;
                if (TryServeStaticAsset(req.RawUrl, out staticBytes, out staticContentType))
                {
                    resp.StatusCode = 200;
                    resp.ContentType = staticContentType;
                    resp.ContentLength64 = staticBytes.Length;
                    resp.OutputStream.Write(staticBytes, 0, staticBytes.Length);
                    resp.OutputStream.Flush();
                    resp.Close();
                    return;
                }
            }

            string requestBody = "";
            if (req.HasEntityBody)
            {
                using (StreamReader reader = new StreamReader(req.InputStream, req.ContentEncoding ?? Encoding.UTF8))
                {
                    requestBody = reader.ReadToEnd();
                }
            }

            int statusCode;
            string responseData = ProcessEndpoint(req.RawUrl, req.HttpMethod, requestBody, out statusCode);
            resp.StatusCode = statusCode;

            Log(string.Format("{0} {1} -> {2}", req.HttpMethod, req.RawUrl, statusCode));

            byte[] buf = Encoding.UTF8.GetBytes(responseData);
            resp.ContentLength64 = buf.Length;
            resp.OutputStream.Write(buf, 0, buf.Length);
            resp.OutputStream.Flush();
            resp.Close();
        }
        catch (Exception ex)
        {
            Log("HandleHttpRequest error: " + ex.Message);
        }
    }

    private static int FindHeaderEnd(byte[] data, int length, out int delimLength)
    {
        for (int i = 0; i <= length - 4; i++)
        {
            if (data[i] == 13 && data[i + 1] == 10 && data[i + 2] == 13 && data[i + 3] == 10)
            {
                delimLength = 4;
                return i;
            }
        }
        for (int i = 0; i <= length - 2; i++)
        {
            if (data[i] == 10 && data[i + 1] == 10)
            {
                delimLength = 2;
                return i;
            }
        }
        delimLength = 0;
        return -1;
    }

    private static string DecodeChunkedBody(byte[] data, int offset, int length)
    {
        try
        {
            using (MemoryStream output = new MemoryStream())
            {
                int pos = offset;
                int end = offset + length;
                while (pos < end)
                {
                    int lineEnd = pos;
                    while (lineEnd < end && data[lineEnd] != 10) lineEnd++;
                    if (lineEnd >= end) break;
                    string sizeLine = Encoding.ASCII.GetString(data, pos, lineEnd - pos).Trim();
                    int semi = sizeLine.IndexOf(';');
                    if (semi >= 0) sizeLine = sizeLine.Substring(0, semi).Trim();
                    int chunkSize;
                    if (!int.TryParse(sizeLine, System.Globalization.NumberStyles.HexNumber, System.Globalization.CultureInfo.InvariantCulture, out chunkSize))
                    {
                        break;
                    }
                    pos = lineEnd + 1;
                    if (chunkSize <= 0) break;
                    int toCopy = Math.Min(chunkSize, end - pos);
                    if (toCopy > 0) output.Write(data, pos, toCopy);
                    pos += chunkSize;
                    if (pos < end && data[pos] == 13) pos++;
                    if (pos < end && data[pos] == 10) pos++;
                }
                return Encoding.UTF8.GetString(output.ToArray());
            }
        }
        catch
        {
            return Encoding.UTF8.GetString(data, offset, length);
        }
    }

    private static void GracefulCloseTcp(TcpClient client, NetworkStream stream)
    {
        try { stream.Flush(); } catch { }
        try { client.Client.Shutdown(SocketShutdown.Send); } catch { }
        try
        {
            client.ReceiveTimeout = 250;
            byte[] drain = new byte[256];
            while (stream.Read(drain, 0, drain.Length) > 0) { }
        }
        catch { }
    }

    private static byte[] WsEncodeFrame(byte[] payload, byte opcode)
    {
        int len = payload != null ? payload.Length : 0;
        List<byte> frame = new List<byte>(len + 10);
        frame.Add((byte)(0x80 | (opcode & 0x0F)));
        if (len < 126)
        {
            frame.Add((byte)len);
        }
        else if (len < 65536)
        {
            frame.Add(126);
            frame.Add((byte)((len >> 8) & 0xFF));
            frame.Add((byte)(len & 0xFF));
        }
        else
        {
            frame.Add(127);
            for (int shift = 56; shift >= 0; shift -= 8)
                frame.Add((byte)(((long)len >> shift) & 0xFF));
        }
        if (len > 0) frame.AddRange(payload);
        return frame.ToArray();
    }

    private static bool WsReadExact(NetworkStream stream, byte[] buf, int count)
    {
        int off = 0;
        while (off < count)
        {
            int n = stream.Read(buf, off, count - off);
            if (n <= 0) return false;
            off += n;
        }
        return true;
    }

    private class RosterPeer
    {
        public string UserId;
        public string Name;
        public int Team;
        public string Hero;
        public bool IsHost;
    }

    private static string EscapeJson(string s)
    {
        if (string.IsNullOrEmpty(s)) return "";
        return s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", "").Replace("\n", "");
    }

    private static string GetOnlineSyncDirectory()
    {
        string saveDir = GetSaveDirectory();
        DirectoryInfo parent = Directory.GetParent(saveDir);
        return Path.Combine(parent != null ? parent.FullName : saveDir, "OnlineSync");
    }

    private static string ExtractJsonArrayField(string json, string fieldName)
    {
        if (string.IsNullOrEmpty(json)) return null;
        int keyIdx = json.IndexOf("\"" + fieldName + "\"", StringComparison.OrdinalIgnoreCase);
        if (keyIdx < 0) return null;
        int colonIdx = json.IndexOf(':', keyIdx);
        if (colonIdx < 0) return null;
        int startBracket = json.IndexOf('[', colonIdx);
        if (startBracket < 0) return null;
        int depth = 0;
        bool inStr = false;
        for (int i = startBracket; i < json.Length; i++)
        {
            char c = json[i];
            if (c == '"' && (i == 0 || json[i - 1] != '\\')) inStr = !inStr;
            if (!inStr)
            {
                if (c == '[') depth++;
                else if (c == ']')
                {
                    depth--;
                    if (depth == 0) return json.Substring(startBracket, i - startBracket + 1);
                }
            }
        }
        return null;
    }

    private static string ReadRawLobbyRoster()
    {
        try
        {
            string p = Path.Combine(GetOnlineSyncDirectory(), "lobby_roster.txt");
            if (File.Exists(p))
            {
                if ((DateTime.UtcNow - File.GetLastWriteTimeUtc(p)).TotalSeconds <= 12.0)
                    return File.ReadAllText(p);
            }
        }
        catch { }
        return "";
    }

    private static void GetOnlineSyncStatus(out bool enabled, out string roomCode, out int team, out bool isHost)
    {
        enabled = false;
        roomCode = "SlimeCity";
        team = 0;
        isHost = true;
        try
        {
            string cfg = Path.Combine(GetOnlineSyncDirectory(), "sync_config.txt");
            if (!File.Exists(cfg)) return;
            foreach (string rawLine in File.ReadAllLines(cfg))
            {
                int eq = rawLine.IndexOf('=');
                if (eq <= 0) continue;
                string k = rawLine.Substring(0, eq).Trim();
                string v = rawLine.Substring(eq + 1).Trim();
                if (k == "ENABLED" && v == "1") enabled = true;
                else if (k == "ROOM" && !string.IsNullOrEmpty(v)) roomCode = v;
                else if (k == "TEAM") int.TryParse(v, out team);
                else if (k == "ROLE") isHost = !v.Equals("JOIN", StringComparison.OrdinalIgnoreCase);
            }
        }
        catch { }
    }

    private static string GetOnlineSyncLocalName(string fallback)
    {
        try
        {
            string cfg = Path.Combine(GetOnlineSyncDirectory(), "sync_config.txt");
            if (File.Exists(cfg))
            {
                bool en = false;
                string nm = "";
                foreach (string rawLine in File.ReadAllLines(cfg))
                {
                    int eq = rawLine.IndexOf('=');
                    if (eq <= 0) continue;
                    string k = rawLine.Substring(0, eq).Trim();
                    string v = rawLine.Substring(eq + 1).Trim();
                    if (k == "ENABLED" && v == "1") en = true;
                    else if (k == "PLAYER_NAME" && !string.IsNullOrEmpty(v)) nm = v;
                }
                if (en && !string.IsNullOrEmpty(nm)) return nm;
            }
        }
        catch { }
        return fallback;
    }

    private static List<RosterPeer> GetOnlineSyncPeers()
    {
        List<RosterPeer> list = new List<RosterPeer>();
        try
        {
            bool enabled;
            string room;
            int team;
            bool isHost;
            GetOnlineSyncStatus(out enabled, out room, out team, out isHost);
            if (!enabled) return list;

            string rosterPath = Path.Combine(GetOnlineSyncDirectory(), "lobby_roster.txt");
            if (!File.Exists(rosterPath)) return list;
            // Ignore stale lobby_roster.txt (> 12s old) when no live SyncBridge is refreshing it
            if ((DateTime.UtcNow - File.GetLastWriteTimeUtc(rosterPath)).TotalSeconds > 12.0) return list;
            foreach (string line in File.ReadAllLines(rosterPath))
            {
                if (string.IsNullOrWhiteSpace(line)) continue;
                string[] f = line.Trim().Split('|');
                if (f.Length >= 4 && f[0].Length == 32)
                {
                    int pt = 0;
                    int.TryParse(f[2], out pt);
                    list.Add(new RosterPeer
                    {
                        UserId = f[0],
                        Name = f[1],
                        Team = pt,
                        Hero = f[3],
                        IsHost = (f.Length >= 5 && f[4] == "1")
                    });
                }
            }
        }
        catch { }
        return list;
    }

    private static string BuildDynamicLobbySessionJson()
    {
        bool enabled;
        string room;
        int myTeam;
        bool myIsHost;
        GetOnlineSyncStatus(out enabled, out room, out myTeam, out myIsHost);
        List<RosterPeer> peers = GetOnlineSyncPeers();

        string leaderId = "00000000000000000000000000000001";
        if (!myIsHost)
        {
            foreach (var p in peers)
            {
                if (p.IsHost) { leaderId = p.UserId; break; }
            }
        }

        List<string> team0Ids = new List<string>();
        List<string> team1Ids = new List<string>();
        if (myTeam == 1) team1Ids.Add("00000000000000000000000000000001");
        else team0Ids.Add("00000000000000000000000000000001");

        StringBuilder memSb = new StringBuilder();
        memSb.Append("{\"id\":\"00000000000000000000000000000001\",\"status\":\"JOINED\",\"statusV2\":\"JOINED\"}");
        foreach (var p in peers)
        {
            if (p.Team == 2) continue;
            memSb.Append(",{\"id\":\"").Append(p.UserId).Append("\",\"status\":\"JOINED\",\"statusV2\":\"JOINED\"}");
            if (p.Team == 1) team1Ids.Add(p.UserId);
            else team0Ids.Add(p.UserId);
        }

        Func<List<string>, string, string> buildTeamJson = (ids, teamIdStr) =>
        {
            StringBuilder uSb = new StringBuilder();
            StringBuilder pSb = new StringBuilder();
            for (int i = 0; i < ids.Count; i++)
            {
                if (i > 0) { uSb.Append(","); pSb.Append(","); }
                uSb.Append("\"").Append(ids[i]).Append("\"");
                string pid = (ids[i] == "00000000000000000000000000000001") ? "00000000000000000000000000000003" : ("0000000000000000000009" + ids[i].Substring(22));
                pSb.Append("{\"partyID\":\"").Append(pid).Append("\",\"userIDs\":[\"").Append(ids[i]).Append("\"]}");
            }
            return "{\"teamID\":\"" + teamIdStr + "\",\"parties\":[" + pSb.ToString() + "],\"userIDs\":[" + uSb.ToString() + "]}";
        };

        string teamsJson = "[" + buildTeamJson(team0Ids, "0") + "," + buildTeamJson(team1Ids, "1") + "]";
        string patched = null;
        lock (lobbyTeamsLock) { patched = lastPatchedTeamsJson; }
        if (!string.IsNullOrEmpty(patched))
        {
            bool allPresent = patched.IndexOf("00000000000000000000000000000001", StringComparison.OrdinalIgnoreCase) >= 0;
            foreach (var p in peers)
            {
                if (p.Team == 2) continue;
                if (patched.IndexOf(p.UserId, StringComparison.OrdinalIgnoreCase) < 0) { allPresent = false; break; }
            }
            if (allPresent) teamsJson = patched;
        }
        string escRoom = EscapeJson(room);

        return "{\"id\":\"00000000000000000000000000000006\",\"namespace\":\"genpop\",\"isActive\":true,\"version\":" + lobbyVersion +
               ",\"status\":\"ACTIVE\",\"statusV2\":\"ACTIVE\",\"leaderID\":\"" + leaderId +
               "\",\"attributes\":{\"SESSION_NAME\":\"" + escRoom + "\",\"SERVER_NAME\":\"" + escRoom + "\",\"RoomCode\":\"" + escRoom + "\"}" +
               ",\"members\":[" + memSb.ToString() + "]" +
               ",\"configuration\":{\"name\":\"LobbySession\",\"type\":\"NONE\",\"minPlayers\":1,\"maxPlayers\":6,\"joinability\":\"OPEN\",\"inviteTimeout\":60,\"inactiveTimeout\":600}" +
               ",\"teams\":" + teamsJson + ",\"data\":[]}";
    }

    private static void BroadcastLobbySessionUpdate()
    {
        try
        {
            string sessionJson = BuildDynamicLobbySessionJson();
            string b64 = Convert.ToBase64String(Encoding.UTF8.GetBytes(sessionJson));
            string msg = "type: messageSessionNotif\ntopic: OnSessionUpdated\nfrom: session\nid: " + Guid.NewGuid().ToString("N") + "\npayload: " + b64 + "\nsentAt: " + DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ");
            byte[] frame = WsEncodeFrame(Encoding.UTF8.GetBytes(msg), 0x01);
            lock (wsLock)
            {
                for (int i = wsStreams.Count - 1; i >= 0; i--)
                {
                    try
                    {
                        wsStreams[i].Write(frame, 0, frame.Length);
                        wsStreams[i].Flush();
                    }
                    catch
                    {
                        wsStreams.RemoveAt(i);
                    }
                }
            }
        }
        catch { }
    }

    private static void HandleWebSocketLobby(TcpClient client, NetworkStream stream, string wsKey)
    {
        try
        {
            string accept;
            using (SHA1 sha1 = SHA1.Create())
            {
                byte[] hash = sha1.ComputeHash(Encoding.UTF8.GetBytes(wsKey + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"));
                accept = Convert.ToBase64String(hash);
            }
            string respHdr = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + "\r\n\r\n";
            byte[] hdrBytes = Encoding.UTF8.GetBytes(respHdr);
            stream.Write(hdrBytes, 0, hdrBytes.Length);
            stream.Flush();

            // Give Unreal's libwebsockets 75ms to process HTTP 101 OnConnected before sending connectNotif
            Thread.Sleep(75);

            string connectNotif = "type: connectNotif\nloginType: NewRegister\nreconnectFromCode: 5000\nlobbySessionID: 00000000000000000000000000000004";
            byte[] notifFrame = WsEncodeFrame(Encoding.UTF8.GetBytes(connectNotif), 0x01);
            stream.Write(notifFrame, 0, notifFrame.Length);
            stream.Flush();

            lock (wsLock) { wsStreams.Add(stream); }

            client.ReceiveTimeout = 60000;
            byte[] hdr2 = new byte[2];
            while (running)
            {
                if (!WsReadExact(stream, hdr2, 2)) break;
                int opcode = hdr2[0] & 0x0F;
                bool masked = (hdr2[1] & 0x80) != 0;
                long len = hdr2[1] & 0x7F;
                if (len == 126)
                {
                    byte[] ext = new byte[2];
                    if (!WsReadExact(stream, ext, 2)) break;
                    len = (ext[0] << 8) | ext[1];
                }
                else if (len == 127)
                {
                    byte[] ext = new byte[8];
                    if (!WsReadExact(stream, ext, 8)) break;
                    len = 0;
                    for (int i = 0; i < 8; i++) len = (len << 8) | ext[i];
                }
                byte[] maskKey = null;
                if (masked)
                {
                    maskKey = new byte[4];
                    if (!WsReadExact(stream, maskKey, 4)) break;
                }
                if (len < 0 || len > 1024 * 1024) break;
                byte[] payload = new byte[(int)len];
                if (len > 0 && !WsReadExact(stream, payload, (int)len)) break;
                if (masked && maskKey != null)
                {
                    for (int i = 0; i < payload.Length; i++) payload[i] ^= maskKey[i % 4];
                }
                if (opcode == 0x08) break; // Close
                if (opcode == 0x09) // Ping -> Pong
                {
                    byte[] pong = WsEncodeFrame(payload, 0x0A);
                    stream.Write(pong, 0, pong.Length);
                    stream.Flush();
                }
            }
        }
        catch { }
        finally
        {
            lock (wsLock) { wsStreams.Remove(stream); }
        }
    }

    private static void HandleTcpClient(TcpClient client)
    {
        using (client)
        {
            try
            {
                client.NoDelay = true;
                client.ReceiveTimeout = 5000;
                client.SendTimeout = 5000;

                NetworkStream stream = client.GetStream();
                byte[] chunk = new byte[8192];
                int headerEnd = -1;
                int delimLen = 0;

                using (MemoryStream ms = new MemoryStream())
                {
                    // 1. Read until complete HTTP headers arrive
                    while (headerEnd < 0 && ms.Length < 65536)
                    {
                        int n = stream.Read(chunk, 0, chunk.Length);
                        if (n <= 0) break;
                        ms.Write(chunk, 0, n);
                        byte[] cur = ms.GetBuffer();
                        headerEnd = FindHeaderEnd(cur, (int)ms.Length, out delimLen);
                    }

                    if (ms.Length == 0 || headerEnd < 0) return;

                    string headerText = Encoding.ASCII.GetString(ms.GetBuffer(), 0, headerEnd);
                    string[] lines = headerText.Split(new string[] { "\r\n", "\n" }, StringSplitOptions.None);
                    string requestLine = lines.Length > 0 ? lines[0] : "";
                    string[] parts = requestLine.Split(' ');
                    string method = parts.Length > 0 ? parts[0].ToUpperInvariant() : "GET";
                    string url = parts.Length > 1 ? parts[1] : "/";

                    int contentLength = 0;
                    bool expectContinue = false;
                    bool isChunked = false;
                    bool isWebSocket = false;
                    string wsKey = "";

                    for (int i = 1; i < lines.Length; i++)
                    {
                        int colon = lines[i].IndexOf(':');
                        if (colon <= 0) continue;
                        string hName = lines[i].Substring(0, colon).Trim();
                        string hVal = lines[i].Substring(colon + 1).Trim();
                        if (hName.Equals("Content-Length", StringComparison.OrdinalIgnoreCase))
                        {
                            int parsed;
                            if (int.TryParse(hVal, out parsed) && parsed > 0) contentLength = parsed;
                        }
                        else if (hName.Equals("Expect", StringComparison.OrdinalIgnoreCase))
                        {
                            if (hVal.IndexOf("100-continue", StringComparison.OrdinalIgnoreCase) >= 0) expectContinue = true;
                        }
                        else if (hName.Equals("Transfer-Encoding", StringComparison.OrdinalIgnoreCase))
                        {
                            if (hVal.IndexOf("chunked", StringComparison.OrdinalIgnoreCase) >= 0) isChunked = true;
                        }
                        else if (hName.Equals("Upgrade", StringComparison.OrdinalIgnoreCase))
                        {
                            if (hVal.Equals("websocket", StringComparison.OrdinalIgnoreCase)) isWebSocket = true;
                        }
                        else if (hName.Equals("Sec-WebSocket-Key", StringComparison.OrdinalIgnoreCase))
                        {
                            wsKey = hVal;
                        }
                    }

                    if (method == "GET" && isWebSocket && !string.IsNullOrEmpty(wsKey) && url.ToLowerInvariant().Contains("lobby"))
                    {
                        Log("[WS] WebSocket /lobby upgrade -> 101");
                        HandleWebSocketLobby(client, stream, wsKey);
                        return;
                    }

                    int bodyOffset = headerEnd + delimLen;
                    int bodyRead = (int)ms.Length - bodyOffset;

                    // 2. Reply 100 Continue if libcurl is waiting before uploading POST/PUT body
                    if (expectContinue && bodyRead == 0 && (contentLength > 0 || isChunked))
                    {
                        byte[] contBytes = Encoding.ASCII.GetBytes("HTTP/1.1 100 Continue\r\n\r\n");
                        stream.Write(contBytes, 0, contBytes.Length);
                        stream.Flush();
                    }

                    // 3. Drain full request body so closing the socket never triggers a TCP RST
                    const int maxBodyBytes = 4 * 1024 * 1024;
                    if (contentLength > 0)
                    {
                        int targetLength = Math.Min(contentLength, maxBodyBytes);
                        while (bodyRead < targetLength)
                        {
                            int toRead = Math.Min(chunk.Length, targetLength - bodyRead);
                            int n = stream.Read(chunk, 0, toRead);
                            if (n <= 0) break;
                            ms.Write(chunk, 0, n);
                            bodyRead += n;
                        }
                    }
                    else if (isChunked)
                    {
                        while (bodyRead < maxBodyBytes)
                        {
                            string tail = Encoding.ASCII.GetString(ms.GetBuffer(), bodyOffset, bodyRead);
                            if (tail.EndsWith("0\r\n\r\n") || tail.Contains("\r\n0\r\n\r\n")) break;
                            int n = stream.Read(chunk, 0, chunk.Length);
                            if (n <= 0) break;
                            ms.Write(chunk, 0, n);
                            bodyRead += n;
                        }
                    }

                    if (method == "OPTIONS")
                    {
                        string optResp = "HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS\r\nAccess-Control-Allow-Headers: *\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                        byte[] optBytes = Encoding.UTF8.GetBytes(optResp);
                        stream.Write(optBytes, 0, optBytes.Length);
                        GracefulCloseTcp(client, stream);
                        return;
                    }

                    if (method == "GET")
                    {
                        byte[] staticBytes;
                        string staticContentType;
                        if (TryServeStaticAsset(url, out staticBytes, out staticContentType))
                        {
                            string staticHeader = string.Format("HTTP/1.1 200 OK\r\nContent-Type: {0}\r\nContent-Length: {1}\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n",
                                staticContentType, staticBytes.Length);
                            byte[] staticHeaderBytes = Encoding.UTF8.GetBytes(staticHeader);
                            stream.Write(staticHeaderBytes, 0, staticHeaderBytes.Length);
                            stream.Write(staticBytes, 0, staticBytes.Length);
                            GracefulCloseTcp(client, stream);
                            return;
                        }
                    }

                    string requestBody = "";
                    if (bodyRead > 0)
                    {
                        byte[] allBytes = ms.GetBuffer();
                        if (isChunked)
                        {
                            requestBody = DecodeChunkedBody(allBytes, bodyOffset, bodyRead);
                        }
                        else
                        {
                            int validBodyLen = (contentLength > 0) ? Math.Min(contentLength, bodyRead) : bodyRead;
                            requestBody = Encoding.UTF8.GetString(allBytes, bodyOffset, validBodyLen);
                        }
                    }

                    int statusCode;
                    string responseData = ProcessEndpoint(url, method, requestBody, out statusCode);
                    Log(string.Format("[TCP] {0} {1} -> {2}", method, url, statusCode));

                    string statusText = statusCode == 400 ? "Bad Request" : "OK";
                    string contentType = IsLiveConfigRequest(url) ? "text/csv; charset=utf-8" : "application/json";
                    byte[] bodyBytes = Encoding.UTF8.GetBytes(responseData);

                    string header = string.Format("HTTP/1.1 {0} {1}\r\nContent-Type: {2}\r\nContent-Length: {3}\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n",
                        statusCode, statusText, contentType, bodyBytes.Length);

                    byte[] headerBytes = Encoding.UTF8.GetBytes(header);
                    stream.Write(headerBytes, 0, headerBytes.Length);
                    stream.Write(bodyBytes, 0, bodyBytes.Length);
                    GracefulCloseTcp(client, stream);
                }
            }
            catch (Exception ex)
            {
                Log("HandleTcpClient error: " + ex.Message);
            }
        }
    }
}
