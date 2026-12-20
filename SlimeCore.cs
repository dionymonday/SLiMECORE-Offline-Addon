using System;

using System.IO;

using System.Diagnostics;

using System.Collections.Generic;

using System.Net;

using System.Net.Sockets;

using System.Text;

using System.Threading;

using System.Runtime.InteropServices;



class SlimeCoreLauncher

{

    [DllImport("user32.dll")]

    private static extern short GetAsyncKeyState(int vKey);



    private const int VK_CONTROL = 0x11;

    private const int VK_1 = 0x31;

    private const int VK_2 = 0x32;

    private const int VK_3 = 0x33;

    private const int VK_4 = 0x34;

    private const int VK_5 = 0x35;

    private const int VK_6 = 0x36;

    private const int VK_NUMPAD1 = 0x61;

    private const int VK_NUMPAD2 = 0x62;

    private const int VK_NUMPAD3 = 0x63;

    private const int VK_NUMPAD4 = 0x64;

    private const int VK_NUMPAD5 = 0x65;

    private const int VK_NUMPAD6 = 0x66;



    private class HeroInfo

    {

        public string Key;

        public string Name;

        public string Title;

        public string Asset;

        public string PawnClass;

        public byte[] SiegeBytes;



        public HeroInfo(string key, string name, string title, string asset, string pawnClass, byte[] siegeBytes)

        {

            Key = key;

            Name = name;

            Title = title;

            Asset = asset;

            PawnClass = pawnClass;

            SiegeBytes = siegeBytes;

        }

    }



    private static readonly Dictionary<string, HeroInfo> Heroes = new Dictionary<string, HeroInfo>(StringComparer.OrdinalIgnoreCase)
    {
        { "selector", new HeroInfo("selector", "Hatch / Nova",      "Tactical Mage / Crowd Control",   "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector",                 "/Game/Characters/Heroes/Selector/BP_Selector.BP_Selector_C",         HexToBytes("0500000000000000310000000000000000000000")) },
        { "nova",     new HeroInfo("nova",     "Hatch / Nova",      "Tactical Mage / Crowd Control",   "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector",                 "/Game/Characters/Heroes/Selector/BP_Selector.BP_Selector_C",         HexToBytes("0500000000000000310000000000000000000000")) },
        { "hatch",    new HeroInfo("hatch",    "Hatch / Nova",      "Tactical Mage / Crowd Control",   "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector",                 "/Game/Characters/Heroes/Selector/BP_Selector.BP_Selector_C",         HexToBytes("0500000000000000310000000000000000000000")) },
        { "miku",     new HeroInfo("miku",     "Hatsune Miku",      "Nova Skin / Energy Mage",         "/Game/Characters/Heroes/Glutton/PawnData_Glutton.PawnData_Glutton",                    "/Game/Characters/Heroes/Glutton/BP_Glutton.BP_Glutton_C",            HexToBytes("0500000000000000310000000000000000000000")) },
        { "basil",    new HeroInfo("basil",    "Basil",             "Heavy Support / Tank",            "/Game/Characters/Heroes/Basil/PawnData_Basil.PawnData_Basil",                          "/Game/Characters/Heroes/Basil/BP_Basil.BP_Basil_C",               HexToBytes("01000000000000002d0000000000000000000000")) },
        { "calico",   new HeroInfo("calico",   "Calico",            "Stealth / Assassin",              "/Game/Characters/Heroes/Calico/PawnData_Calico.PawnData_Calico",                       "/Game/Characters/Heroes/Calico/BP_Calico.BP_Calico_C",            HexToBytes("02000000000000002e0000000000000000000000")) },
        { "knight",   new HeroInfo("knight",   "Claypool (Knight)", "Frontline Tank",                  "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight",                     "/Game/Characters/Heroes/Cilantro/BP_Knight.BP_Knight_C",          HexToBytes("03000000000000002f0000000000000000000000")) },
        { "claypool", new HeroInfo("claypool", "Claypool (Knight)", "Frontline Tank",                  "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight",                     "/Game/Characters/Heroes/Cilantro/BP_Knight.BP_Knight_C",          HexToBytes("03000000000000002f0000000000000000000000")) },
        { "cilantro", new HeroInfo("cilantro", "Claypool (Knight)", "Frontline Tank",                  "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight",                     "/Game/Characters/Heroes/Cilantro/BP_Knight.BP_Knight_C",          HexToBytes("03000000000000002f0000000000000000000000")) },
        { "scanner",  new HeroInfo("scanner",  "Scanner",           "Recon Tracker / Sniper",          "/Game/Characters/Heroes/Scanner/PawnData_Scanner.PawnData_Scanner",                    "/Game/Characters/Heroes/Scanner/BP_Scanner.BP_Scanner_C",         HexToBytes("0400000000000000300000000000000000000000")) },
        { "operator", new HeroInfo("operator", "Operator",          "Tactical Marksman",               "/Game/Characters/Heroes/Operator/PawnData_Operator.PawnData_Operator",                 "/Game/Characters/Heroes/Operator/BP_Operator_Eh.BP_Operator_Eh_C", HexToBytes("0400000000000000300000000000000000000000")) },
        { "toxic",    new HeroInfo("toxic",    "Fugu (Toxic)",      "Area Denial Chemist",             "/Game/Characters/Heroes/ToxicPersonality/PawnData_ToxicPersonality.PawnData_ToxicPersonality", "/Game/Characters/Heroes/ToxicPersonality/BP_Toxic.BP_Toxic_C", HexToBytes("0500000000000000310000000000000000000000")) },
        { "fugu",     new HeroInfo("fugu",     "Fugu (Toxic)",      "Area Denial Chemist",             "/Game/Characters/Heroes/ToxicPersonality/PawnData_ToxicPersonality.PawnData_ToxicPersonality", "/Game/Characters/Heroes/ToxicPersonality/BP_Toxic.BP_Toxic_C", HexToBytes("0500000000000000310000000000000000000000")) },
        { "arms",     new HeroInfo("arms",     "Arms",              "Heavy Brawler",                   "/Game/Characters/Heroes/Arms/PawnData_Arms.PawnData_Arms",                             "/Game/Characters/Heroes/Arms/BP_Arms_Eh.BP_Arms_Eh_C",            HexToBytes("01000000000000002d0000000000000000000000")) },
        { "buster",   new HeroInfo("buster",   "Pop (Buster)",      "Demolition Expert",               "/Game/Characters/Heroes/Buster/PawnData_Buster.PawnData_Buster",                       "/Game/Characters/Heroes/Buster/BP_Buster_Eh.BP_Buster_Eh_C",      HexToBytes("03000000000000002f0000000000000000000000")) },
        { "pop",      new HeroInfo("pop",      "Pop (Buster)",      "Demolition Expert",               "/Game/Characters/Heroes/Buster/PawnData_Buster.PawnData_Buster",                       "/Game/Characters/Heroes/Buster/BP_Buster_Eh.BP_Buster_Eh_C",      HexToBytes("03000000000000002f0000000000000000000000")) },
        { "anise",    new HeroInfo("anise",    "Anise (Vandal)",    "Vandal Striker",                  "/Game/Characters/Heroes/Anise/PawnData_Anise.PawnData_Anise",                          "/Game/Characters/Heroes/Anise/BP_Anise.BP_Anise_C",               HexToBytes("00000000000000002c0000000000000000000000")) },
        { "vandal",   new HeroInfo("vandal",   "Anise (Vandal)",    "Vandal Striker",                  "/Game/Characters/Heroes/Anise/PawnData_Anise.PawnData_Anise",                          "/Game/Characters/Heroes/Anise/BP_Anise.BP_Anise_C",               HexToBytes("00000000000000002c0000000000000000000000")) },
        { "hercule",     new HeroInfo("hercule",     "Hercule",           "Vandal Skin / Vandal Striker",    "/Game/Characters/Heroes/Hercule/PawnData_Hercule.PawnData_Hercule",                    "/Game/Characters/Heroes/Hercule/BP_Hercule.BP_Hercule_C",         HexToBytes("00000000000000002c0000000000000000000000")) },
        { "perfectcell", new HeroInfo("perfectcell", "Perfect Cell",      "Momo Skin / Stealth Assassin",    "/Game/Characters/Heroes/PerfectCell/PawnData_PerfectCell.PawnData_PerfectCell",        "/Game/Characters/Heroes/PerfectCell/BP_PerfectCell.BP_PerfectCell_C", HexToBytes("02000000000000002e0000000000000000000000")) },
        { "cell",        new HeroInfo("cell",        "Perfect Cell",      "Momo Skin / Stealth Assassin",    "/Game/Characters/Heroes/PerfectCell/PawnData_PerfectCell.PawnData_PerfectCell",        "/Game/Characters/Heroes/PerfectCell/BP_PerfectCell.BP_PerfectCell_C", HexToBytes("02000000000000002e0000000000000000000000")) },
        { "rem",         new HeroInfo("rem",         "Rem",               "Momo Skin / Dream Familiar",      "/Game/Characters/Heroes/Rem/PawnData_Rem.PawnData_Rem",                                "/Game/Characters/Heroes/Rem/BP_Rem.BP_Rem_C",                         HexToBytes("02000000000000002e0000000000000000000000")) }
    };



    private static byte[] HexToBytes(string hex)

    {

        byte[] bytes = new byte[hex.Length / 2];

        for (int i = 0; i < bytes.Length; i++)

        {

            bytes[i] = Convert.ToByte(hex.Substring(i * 2, 2), 16);

        }

        return bytes;

    }



    static string GetActiveHero(string rootDir)

    {

        string savedHeroFile = Path.Combine(rootDir, "GASShooter", "Saved", "SaveGames", "SelectedHero.txt");

        if (File.Exists(savedHeroFile))

        {

            try

            {

                string saved = File.ReadAllText(savedHeroFile).Trim();

                if (!string.IsNullOrEmpty(saved)) return saved;

            }

            catch { }

        }

        string exePath = Path.Combine(rootDir, "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe");

        if (File.Exists(exePath))

        {

            try

            {

                using (FileStream fs = new FileStream(exePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))

                {

                    fs.Seek(0xa5a6020, SeekOrigin.Begin);

                    byte[] raw = new byte[144];

                    fs.Read(raw, 0, 144);

                    string binStr = System.Text.Encoding.Unicode.GetString(raw).Split('\0')[0];

                    if (!string.IsNullOrEmpty(binStr))

                    {

                        foreach (var kvp in Heroes)

                        {

                            if (binStr.IndexOf(kvp.Key, StringComparison.OrdinalIgnoreCase) >= 0 ||

                                binStr.IndexOf(kvp.Value.Asset, StringComparison.OrdinalIgnoreCase) >= 0)

                            {

                                return kvp.Value.Name + " (" + kvp.Value.Title + ")";

                            }

                        }

                    }

                }

            }

            catch { }

        }

        string defaultGameIni = Path.Combine(rootDir, "GASShooter", "Config", "DefaultGame.ini");

        if (File.Exists(defaultGameIni))

        {

            string[] lines = File.ReadAllLines(defaultGameIni);

            foreach (string line in lines)

            {

                if (line.Trim().StartsWith("DefaultPawnData=", StringComparison.OrdinalIgnoreCase))

                {

                    string val = line.Trim().Substring("DefaultPawnData=".Length);

                    foreach (var kvp in Heroes)

                    {

                        if (string.Equals(kvp.Value.Asset, val, StringComparison.OrdinalIgnoreCase))

                        {

                            return kvp.Value.Name + " (" + kvp.Value.Title + ")";

                        }

                    }

                    return val;

                }

            }

        }

        return "Nova / Selector (Energy Mage / Crowd Control)";

    }



    static bool SetHero(string heroKey, string rootDir)

    {

        HeroInfo info;

        if (!Heroes.TryGetValue(heroKey, out info))

        {

            foreach (var kvp in Heroes)

            {

                if (kvp.Value.Name.IndexOf(heroKey, StringComparison.OrdinalIgnoreCase) >= 0)

                {

                    info = kvp.Value;

                    break;

                }

            }

        }



        if (info == null)

        {

            Console.ForegroundColor = ConsoleColor.Red;

            Console.WriteLine("[ERROR] Unknown hero: " + heroKey);

            Console.ResetColor();

            return false;

        }



        // 1. Patch BP_GameMode_Siege.uexp

        string siegeUexp = Path.Combine(rootDir, "GASShooter", "Content", "Gameplay", "Modes", "MTRB", "ModeVariants", "BP_GameMode_Siege.uexp");

        if (File.Exists(siegeUexp))

        {

            try

            {

                byte[] data = File.ReadAllBytes(siegeUexp);

                byte[][] allHeroBytes = new byte[][]

                {

                    HexToBytes("0400000000000000300000000000000000000000"), // Scanner

                    HexToBytes("03000000000000002f0000000000000000000000"), // Knight

                    HexToBytes("00000000000000002c0000000000000000000000"), // Anise

                    HexToBytes("01000000000000002d0000000000000000000000"), // Basil

                    HexToBytes("02000000000000002e0000000000000000000000"), // Calico

                    HexToBytes("0500000000000000310000000000000000000000")  // Nova

                };



                List<byte[]> otherHeroes = new List<byte[]>();

                foreach (byte[] hb in allHeroBytes)

                {

                    bool same = true;

                    for (int b = 0; b < 20; b++)

                    {

                        if (hb[b] != info.SiegeBytes[b]) { same = false; break; }

                    }

                    if (!same) otherHeroes.Add(hb);

                }



                // Slot 0 (offset 0x182) = Player (Team 1)

                Array.Copy(info.SiegeBytes, 0, data, 0x182, 20);

                // Slots 1 & 2 = Team 1 bots

                if (otherHeroes.Count > 0) Array.Copy(otherHeroes[0], 0, data, 0x182 + (1 * 20), 20);

                if (otherHeroes.Count > 1) Array.Copy(otherHeroes[1], 0, data, 0x182 + (2 * 20), 20);

                // Slots 3 & 4 = Team 2 bots

                if (otherHeroes.Count > 2) Array.Copy(otherHeroes[2], 0, data, 0x182 + (3 * 20), 20);

                if (otherHeroes.Count > 3) Array.Copy(otherHeroes[3], 0, data, 0x182 + (4 * 20), 20);

                // Slot 5 (offset 0x1e6) = Player (Team 2 / AI Match local player)

                Array.Copy(info.SiegeBytes, 0, data, 0x182 + (5 * 20), 20);



                File.WriteAllBytes(siegeUexp, data);

                Console.WriteLine("[Hero] Assigned slots 0 and 5 in BP_GameMode_Siege.uexp to " + info.Name);

            }

            catch (Exception ex)

            {

                Console.WriteLine("[Warning] Could not patch BP_GameMode_Siege.uexp: " + ex.Message);

            }

        }



        // 2. Patch DefaultGame.ini

        string defaultGameIni = Path.Combine(rootDir, "GASShooter", "Config", "DefaultGame.ini");

        if (File.Exists(defaultGameIni))

        {

            try

            {

                string[] lines = File.ReadAllLines(defaultGameIni);

                bool foundData = false;

                bool foundClass = false;

                List<string> output = new List<string>();



                foreach (string line in lines)

                {

                    if (line.Trim().StartsWith("DefaultPawnData=", StringComparison.OrdinalIgnoreCase))

                    {

                        output.Add("DefaultPawnData=" + info.Asset);

                        foundData = true;

                    }

                    else if (line.Trim().StartsWith("DefaultPawnClass=", StringComparison.OrdinalIgnoreCase))

                    {

                        output.Add("DefaultPawnClass=" + info.PawnClass);

                        foundClass = true;

                    }

                    else

                    {

                        output.Add(line);

                    }

                }



                if (!foundData) output.Add("DefaultPawnData=" + info.Asset);

                if (!foundClass)

                {

                    output.Add("[/Script/Engine.GameModeBase]");

                    output.Add("DefaultPawnClass=" + info.PawnClass);

                }



                File.WriteAllLines(defaultGameIni, output.ToArray());



                // 3. Patch GASShooterClient-Win64-Test.exe

                string exePath = Path.Combine(rootDir, "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe");

                if (File.Exists(exePath))

                {

                    try

                    {

                        using (FileStream fs = new FileStream(exePath, FileMode.Open, FileAccess.ReadWrite, FileShare.ReadWrite))

                        {

                            // Hook 1: Universal Hero Unlock at 0x61cb710 (mov al, 1; ret)

                            fs.Seek(0x61cb710, SeekOrigin.Begin);

                            fs.Write(new byte[] { 0xb0, 0x01, 0xc3 }, 0, 3);



                            // Hook 2: Universal Class Change Permission at 0x61f23b0 (mov al, 1; ret)

                            fs.Seek(0x61f23b0, SeekOrigin.Begin);

                            fs.Write(new byte[] { 0xb0, 0x01, 0xc3 }, 0, 3);



                            // Hook 3: Default PawnData Path at 0xa5a6020

                            string assetPath = info.Asset;

                            if (assetPath.Length > 71 && assetPath.Contains("."))

                            {

                                assetPath = assetPath.Split('.')[0];

                            }

                            byte[] pathBytes = System.Text.Encoding.Unicode.GetBytes(assetPath + "\0");

                            if (pathBytes.Length <= 144)

                            {

                                fs.Seek(0xa5a6020, SeekOrigin.Begin);

                                byte[] zeros = new byte[144];

                                fs.Write(zeros, 0, 144);

                                fs.Seek(0xa5a6020, SeekOrigin.Begin);

                                fs.Write(pathBytes, 0, pathBytes.Length);

                            }

                        }

                    }

                    catch (Exception ex)

                    {

                        Console.WriteLine("[Warning] Could not patch GASShooterClient binary: " + ex.Message);

                    }

                }



                string bpGameModeUexp = Path.Combine(rootDir, "GASShooter", "Content", "Gameplay", "Modes", "BP_GameMode.uexp");
                if (File.Exists(bpGameModeUexp))
                {
                    try
                    {
                        byte[] gmData = File.ReadAllBytes(bpGameModeUexp);
                        if (gmData.Length > 0x2dc)
                        {
                            gmData[0x2d8] = 0xf4;
                            gmData[0x2d9] = 0xff;
                            gmData[0x2da] = 0xff;
                            gmData[0x2db] = 0xff;
                            File.WriteAllBytes(bpGameModeUexp, gmData);
                        }
                    }
                    catch { }
                }

                try
                {
                    string saveDir = Path.Combine(rootDir, "GASShooter", "Saved", "SaveGames");
                    Directory.CreateDirectory(saveDir);
                    File.WriteAllText(Path.Combine(saveDir, "SelectedHero.txt"), info.Name + " (" + info.Title + ")");
                }
                catch { }

                Console.ForegroundColor = ConsoleColor.Green;

                Console.WriteLine("[SUCCESS] Active hero set to: " + info.Name + " (" + info.Title + ")");

                Console.ResetColor();

                return true;

            }

            catch (Exception ex)

            {

                Console.WriteLine("[Warning] Could not update DefaultGame.ini: " + ex.Message);

            }

        }



        return false;

    }



    static void PromptCorehunterSelect(string rootDir)

    {

        string currentHero = GetActiveHero(rootDir);

        Console.WriteLine("\n=================================================");

        Console.WriteLine("  SELECT YOUR COREHUNTER (PLAYABLE HERO)");

        Console.WriteLine("=================================================");

        Console.WriteLine("  [1] Basil             (Heavy Support / Tank)");
        Console.WriteLine("  [2] Calico            (Stealth / Assassin)");
        Console.WriteLine("  [3] Claypool (Knight) (Frontline Tank)");
        Console.WriteLine("  [4] Scanner           (Recon Tracker / Sniper)");
        Console.WriteLine("  [5] Operator          (Tactical Marksman)");
        Console.WriteLine("  [6] Fugu (Toxic)      (Area Denial Chemist)");
        Console.WriteLine("  [7] Hatch / Nova      (Tactical Mage / Crowd Control)");
        Console.WriteLine("  [8] Arms              (Heavy Brawler)");
        Console.WriteLine("  [9] Pop (Buster)      (Demolition Expert)");
        Console.WriteLine("  [10] Anise (Vandal)   (Vandal Striker)");
        Console.WriteLine("  [11] Hatsune Miku     (Nova Skin / Energy Mage)");
        Console.WriteLine("  [12] Hercule          (Vandal Skin / Vandal Striker)");
        Console.WriteLine("  [13] Perfect Cell     (Momo Skin / Stealth Assassin)");
        Console.WriteLine("  [14] Rem              (Momo Skin / Dream Familiar)");
        Console.WriteLine("  [Enter] Keep Current (" + currentHero + ")");
        Console.WriteLine("=================================================");
        Console.Write("Choose Corehunter [1-14 or Enter]: ");
        string hChoice = Console.ReadLine();
        if (hChoice != null)
        {
            hChoice = hChoice.Trim();
            if (hChoice == "1") SetHero("basil", rootDir);
            else if (hChoice == "2") SetHero("calico", rootDir);
            else if (hChoice == "3") SetHero("knight", rootDir);
            else if (hChoice == "4") SetHero("scanner", rootDir);
            else if (hChoice == "5") SetHero("operator", rootDir);
            else if (hChoice == "6") SetHero("toxic", rootDir);
            else if (hChoice == "7") SetHero("selector", rootDir);
            else if (hChoice == "8") SetHero("arms", rootDir);
            else if (hChoice == "9") SetHero("buster", rootDir);
            else if (hChoice == "10") SetHero("anise", rootDir);
            else if (hChoice == "11") SetHero("miku", rootDir);
            else if (hChoice == "12") SetHero("hercule", rootDir);
            else if (hChoice == "13") SetHero("perfectcell", rootDir);
            else if (hChoice == "14") SetHero("rem", rootDir);
        }

    }



    static void RunHotkeyListener(Process gameProc, string rootDir)

    {

        Console.WriteLine("\n=================================================");

        Console.WriteLine("  LIVE COREHUNTER SWITCHER ACTIVE (WHILE IN MENU)");

        Console.WriteLine("=================================================");

        Console.WriteLine("  You can switch your Corehunter at ANY time while");

        Console.WriteLine("  in the Main Menu before clicking PLAY:");

        Console.WriteLine("    Ctrl + 1 : Nova / Selector");

        Console.WriteLine("    Ctrl + 2 : Basil");

        Console.WriteLine("    Ctrl + 3 : Calico");

        Console.WriteLine("    Ctrl + 4 : Knight / Claypool");

        Console.WriteLine("    Ctrl + 5 : Scanner");

        Console.WriteLine("    Ctrl + 6 : Anise / Vandal");

        Console.WriteLine("=================================================\n");



        while (!gameProc.HasExited)

        {

            try

            {

                bool ctrl = (GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0;

                if (ctrl)

                {

                    if ((GetAsyncKeyState(VK_1) & 0x8000) != 0 || (GetAsyncKeyState(VK_NUMPAD1) & 0x8000) != 0)

                    {

                        SetHero("selector", rootDir);

                        BeepSwitch();

                        Thread.Sleep(500);

                    }

                    else if ((GetAsyncKeyState(VK_2) & 0x8000) != 0 || (GetAsyncKeyState(VK_NUMPAD2) & 0x8000) != 0)

                    {

                        SetHero("basil", rootDir);

                        BeepSwitch();

                        Thread.Sleep(500);

                    }

                    else if ((GetAsyncKeyState(VK_3) & 0x8000) != 0 || (GetAsyncKeyState(VK_NUMPAD3) & 0x8000) != 0)

                    {

                        SetHero("calico", rootDir);

                        BeepSwitch();

                        Thread.Sleep(500);

                    }

                    else if ((GetAsyncKeyState(VK_4) & 0x8000) != 0 || (GetAsyncKeyState(VK_NUMPAD4) & 0x8000) != 0)

                    {

                        SetHero("knight", rootDir);

                        BeepSwitch();

                        Thread.Sleep(500);

                    }

                    else if ((GetAsyncKeyState(VK_5) & 0x8000) != 0 || (GetAsyncKeyState(VK_NUMPAD5) & 0x8000) != 0)

                    {

                        SetHero("scanner", rootDir);

                        BeepSwitch();

                        Thread.Sleep(500);

                    }

                    else if ((GetAsyncKeyState(VK_6) & 0x8000) != 0 || (GetAsyncKeyState(VK_NUMPAD6) & 0x8000) != 0)

                    {

                        SetHero("anise", rootDir);

                        BeepSwitch();

                        Thread.Sleep(500);

                    }

                }

            }

            catch { }

            Thread.Sleep(100);

        }

    }



    static void BeepSwitch()

    {

        try

        {

            Console.Beep(1200, 100);

        }

        catch { }

    }



    static void Main(string[] args)

    {

        string rootDir = AppDomain.CurrentDomain.BaseDirectory;

        if (!Directory.Exists(Path.Combine(rootDir, "GASShooter")) && Directory.Exists(Path.Combine(rootDir, "SLIMECORE Playtest", "GASShooter")))

        {

            rootDir = Path.Combine(rootDir, "SLIMECORE Playtest");

        }

        string binDir = Path.Combine(rootDir, "GASShooter", "Binaries", "Win64");

        string gameExe = Path.Combine(binDir, "GASShooterClient-Win64-Test.exe");

        string backendExe = Path.Combine(rootDir, "SLiMECORE_Backend.exe");

        if (!File.Exists(backendExe))

        {

            string altBackend = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "SLiMECORE_Backend.exe");

            if (File.Exists(altBackend)) backendExe = altBackend;

        }



        if (!File.Exists(gameExe))

        {

            Console.ForegroundColor = ConsoleColor.Red;

            Console.WriteLine("[ERROR] SLiMECORE game executable not found at: " + gameExe);

            Console.ResetColor();

            Console.WriteLine("Press any key to exit...");

            Console.ReadKey();

            return;

        }



        // Parse CLI arguments

        string targetMap = null;

        string extraArgs = "-windowed -ResX=1920 -ResY=1080 -nosteam";

        bool isMatch = false;

        bool isOnline = false;

        string onlineServer = GetOnlineServer(rootDir);

        string onlineRoom = "AUTO";

        string onlinePlayerName = Environment.UserName;

        int onlineTeam = -1;



        for (int i = 0; i < args.Length; i++)

        {

            string arg = args[i].ToLowerInvariant();

            if (arg == "--hero" || arg == "-h" || arg == "/hero")

            {

                if (i + 1 < args.Length)

                {

                    SetHero(args[++i], rootDir);

                }

            }

            else if (arg == "--selector" || arg == "--nova" || arg == "--hatch")
            {
                SetHero("selector", rootDir);
            }
            else if (arg == "--miku")
            {
                SetHero("miku", rootDir);
            }
            else if (arg == "--basil")
            {
                SetHero("basil", rootDir);
            }
            else if (arg == "--calico")
            {
                SetHero("calico", rootDir);
            }
            else if (arg == "--knight" || arg == "--claypool" || arg == "--cilantro")
            {
                SetHero("knight", rootDir);
            }
            else if (arg == "--anise" || arg == "--vandal")
            {
                SetHero("anise", rootDir);
            }
            else if (arg == "--hercule")
            {
                SetHero("hercule", rootDir);
            }
            else if (arg == "--cell" || arg == "--perfectcell")
            {
                SetHero("perfectcell", rootDir);
            }
            else if (arg == "--scanner")
            {
                SetHero("scanner", rootDir);
            }
            else if (arg == "--operator")
            {
                SetHero("operator", rootDir);
            }
            else if (arg == "--toxic" || arg == "--fugu")
            {
                SetHero("toxic", rootDir);
            }
            else if (arg == "--arms")
            {
                SetHero("arms", rootDir);
            }
            else if (arg == "--buster" || arg == "--pop")
            {
                SetHero("buster", rootDir);
            }

            else if (arg == "--match" || arg == "-m" || arg == "--ai")

            {

                targetMap = "/Game/Maps/Assault/Meta_Assault_AI";

                isMatch = true;

            }

            else if (arg == "--menu")

            {

                targetMap = "/Game/Maps/SET_MainMenu/MainMenu";

                isMatch = false;

            }

            else if (arg == "--tutorial")

            {

                targetMap = "/Game/Maps/SET_Training/Tutorial/Tutorial_InWorld";

                isMatch = true;

            }

            else if (arg == "--training")

            {

                targetMap = "/Game/Maps/SET_Training/BasicTraining/Basic_Training_P";

                isMatch = true;

            }

            else if (arg == "--range")

            {

                targetMap = "/Game/Maps/SET_Training/ShootingRange/ShootingRange_P";

                isMatch = true;

            }

            else if (arg == "--arena")

            {

                targetMap = "/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map";

                isMatch = true;

            }

            else if (arg == "--studio" || arg == "-g" || arg == "--gui")

            {

                string studioExe = Path.Combine(rootDir, "CorehunterStudio.exe");

                if (File.Exists(studioExe))

                {

                    Process.Start(new ProcessStartInfo { FileName = studioExe, WorkingDirectory = rootDir });

                    return;

                }

            }

            else if (arg == "--fullscreen" || arg == "-f")

            {

                extraArgs = "-fullscreen -nosteam";

            }

        }



        // If no mode specified in args, present interactive menu

        while (targetMap == null)

        {

            try { Console.Clear(); } catch { }

            string currentHero = GetActiveHero(rootDir);

            Console.ForegroundColor = ConsoleColor.Cyan;

            Console.WriteLine("=================================================");

            Console.WriteLine("  SLiMECORE — 100% OFFLINE STANDALONE RESTORATION");

            Console.WriteLine("=================================================");

            Console.ResetColor();

            Console.WriteLine("  Active Hero : " + currentHero);

            Console.WriteLine("=================================================");

            Console.WriteLine("  [1] Main Menu & 3D Title Screen (Recommended - Full GUI)");

            Console.WriteLine("  [2] Quick Launch: Scrimmage 3v3 Match vs AI");

            Console.WriteLine("  [3] Single-Player Tutorial");

            Console.WriteLine("  [4] Movement Academy (Parkour & Climbing)");

            Console.WriteLine("  [5] Weapons Shooting Range");

            Console.WriteLine("  [6] 3-Lane Combat Arena");

            Console.WriteLine("  -----------------------------------------------");

            Console.ForegroundColor = ConsoleColor.Green;
            Console.WriteLine("  [O] ONLINE PLAY (Browse Rooms / Create Room / Quick Match / Host)");
            Console.ResetColor();

            Console.WriteLine("  [G] Launch Graphical Corehunter Studio (Visual UI Lounge)");

            Console.WriteLine("  [H] Change Active Corehunter (Nova, Basil, Calico...)");

            Console.WriteLine("  [0] Exit");

            Console.WriteLine("=================================================");

            Console.Write("Select an option [1-6, O, G, H, 0]: ");



            string choice = Console.ReadLine();

            if (choice == null) return;

            choice = choice.Trim().ToLowerInvariant();



            if (choice == "1" || choice == "menu" || choice == "m")

            {

                PromptCorehunterSelect(rootDir);

                targetMap = "/Game/Maps/SET_MainMenu/MainMenu";

                isMatch = false;

            }

            else if (choice == "2")

            {

                PromptCorehunterSelect(rootDir);

                targetMap = "/Game/Maps/Assault/Meta_Assault_AI";

                isMatch = true;

            }

            else if (choice == "3")

            {

                targetMap = "/Game/Maps/SET_Training/Tutorial/Tutorial_InWorld";

                isMatch = true;

            }

            else if (choice == "4")

            {

                targetMap = "/Game/Maps/SET_Training/BasicTraining/Basic_Training_P";

                isMatch = true;

            }

            else if (choice == "5")

            {

                targetMap = "/Game/Maps/SET_Training/ShootingRange/ShootingRange_P";

                isMatch = true;

            }

            else if (choice == "6")

            {

                targetMap = "/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map";

                isMatch = true;

            }

            else if (choice == "o" || choice == "online")
            {
                string chosenMap, chosenServer, chosenRoom, chosenName;
                int chosenTeam;
                if (PromptOnlineMenu(rootDir, out chosenMap, out chosenServer, out chosenRoom, out chosenName, out chosenTeam))
                {
                    targetMap = chosenMap;
                    isMatch = true;
                    isOnline = true;
                    onlineServer = chosenServer;
                    onlineRoom = chosenRoom;
                    onlinePlayerName = chosenName;
                    onlineTeam = chosenTeam;
                }
            }

            else if (choice == "g" || choice == "studio" || choice == "gui")

            {

                string studioExe = Path.Combine(rootDir, "CorehunterStudio.exe");

                if (File.Exists(studioExe))

                {

                    Process.Start(new ProcessStartInfo { FileName = studioExe, WorkingDirectory = rootDir });

                    return;

                }

            }

            else if (choice == "h")

            {

                PromptCorehunterSelect(rootDir);

                Thread.Sleep(800);

            }

            else if (choice == "0" || choice == "exit" || choice == "q")

            {

                return;

            }

        }



        // Ensure Offline Authentication Service is running on port 8080

        bool isBackendRunning = IsPortInUse(8080);

        Process backendProcess = null;



        if (!isBackendRunning && File.Exists(backendExe))

        {

            try

            {

                ProcessStartInfo backendPsi = new ProcessStartInfo

                {

                    FileName = backendExe,

                    WorkingDirectory = Path.GetDirectoryName(backendExe),

                    CreateNoWindow = true,

                    UseShellExecute = false,

                    WindowStyle = ProcessWindowStyle.Hidden

                };

                backendProcess = Process.Start(backendPsi);

                for (int i = 0; i < 30; i++)

                {

                    if (IsPortInUse(8080)) break;

                    Thread.Sleep(100);

                }

            }

            catch { }

        }



        // Configure Online Sync Bridge if Online Play was selected
        string syncDir = Path.Combine(rootDir, "GASShooter", "Saved", "OnlineSync");
        Directory.CreateDirectory(syncDir);
        Process syncBridgeProcess = null;

        if (isOnline)
        {
            string bridgeExe = Path.Combine(rootDir, "SLiMECORE_SyncBridge.exe");
            if (!File.Exists(bridgeExe))
            {
                string altBridge = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "SLiMECORE_SyncBridge.exe");
                if (File.Exists(altBridge)) bridgeExe = altBridge;
            }

            if (File.Exists(bridgeExe))
            {
                try
                {
                    string activeHeroName = GetActiveHero(rootDir);
                    string bridgeArgs = string.Format("--server \"{0}\" --room \"{1}\" --name \"{2}\" --team {3} --hero \"{4}\" --dir \"{5}\"",
                        onlineServer, onlineRoom, onlinePlayerName, onlineTeam, activeHeroName, syncDir);

                    ProcessStartInfo bridgePsi = new ProcessStartInfo
                    {
                        FileName = bridgeExe,
                        Arguments = bridgeArgs,
                        WorkingDirectory = Path.GetDirectoryName(bridgeExe),
                        CreateNoWindow = true,
                        UseShellExecute = false,
                        WindowStyle = ProcessWindowStyle.Hidden
                    };
                    syncBridgeProcess = Process.Start(bridgePsi);
                    Thread.Sleep(500);
                }
                catch (Exception ex)
                {
                    Console.WriteLine("[WARN] Failed to start SyncBridge: " + ex.Message);
                }
            }
            else
            {
                Console.WriteLine("[WARN] SLiMECORE_SyncBridge.exe not found! Launching offline.");
                isOnline = false;
            }
        }
        else
        {
            try { File.WriteAllText(Path.Combine(syncDir, "sync_config.txt"), "ENABLED=0\n"); } catch { }
        }

        // Launch SLiMECORE Game Client

        string arguments;

        if (isMatch)

        {

            if (isOnline && onlineTeam == 2)
            {
                string specCmds = "CHEAT_SetInputModeGameOnly; ToggleDebugCamera; ResetIgnoreMoveInput; ResetIgnoreLookInput";
                arguments = targetMap + " -game " + extraArgs + " -ExecCmds=\"" + specCmds + "\"";
            }
            else
            {
                int gameTeam = (isOnline && onlineTeam == 1) ? 1 : 0;
                string matchCmds = "CHEAT_SetInputModeGameOnly; CHEAT_SetTeam " + gameTeam + "; ResetIgnoreMoveInput; ResetIgnoreLookInput";
                arguments = targetMap + " -game " + extraArgs + " -ExecCmds=\"" + matchCmds + "\"";
            }

        }

        else

        {

            arguments = targetMap + " -game " + extraArgs;

        }



        ProcessStartInfo gamePsi = new ProcessStartInfo

        {

            FileName = gameExe,

            Arguments = arguments,

            WorkingDirectory = binDir,

            UseShellExecute = false

        };

        if (isOnline)
        {
            gamePsi.EnvironmentVariables["SLIMECORE_SYNC_DIR"] = syncDir;
        }



        try

        {

            Console.WriteLine("=================================================");

            Console.WriteLine(isOnline ? "  Launching SLiMECORE ONLINE Match..." : "  Launching SLiMECORE Client...");

            Console.WriteLine("  Executable : " + gameExe);

            Console.WriteLine("  Target Map : " + targetMap);

            Console.WriteLine("  Active Hero: " + GetActiveHero(rootDir));

            if (isOnline)
            {
                Console.WriteLine("  Relay      : " + onlineServer);
                if (onlineTeam == 2)
                {
                    Console.WriteLine("  Room       : " + onlineRoom + " [SPECTATOR MODE — 0 Player Slots Used]");
                    Console.WriteLine("  Controls   : WASD+Mouse Free-Cam | F7 = Sync Status | F11 = Snapshot ALL 6 Players");
                }
                else
                {
                    Console.WriteLine("  Room       : " + onlineRoom + " (F2 = Open Doors, F7 = Sync Status, F11 = Bug Snapshot)");
                }
            }

            Console.WriteLine("=================================================");



            Process gameProc = Process.Start(gamePsi);

            if (gameProc != null)

            {
                if (isOnline)
                {
                    try { File.WriteAllText(Path.Combine(syncDir, "game_pid.txt"), gameProc.Id.ToString()); } catch { }
                }

                Thread hotkeyThread = new Thread(new ThreadStart(delegate() { RunHotkeyListener(gameProc, rootDir); }));

                hotkeyThread.IsBackground = true;

                hotkeyThread.Start();



                gameProc.WaitForExit();

                int exitCode = 0;
                try { exitCode = gameProc.ExitCode; } catch { }
                if (isOnline && exitCode != 0)
                {
                    Console.ForegroundColor = ConsoleColor.Yellow;
                    Console.WriteLine("\n[!] Game exited unexpectedly (Code " + exitCode + "). Waiting for crash report upload...");
                    Console.ResetColor();
                }

            }

        }

        catch (Exception ex)

        {

            Console.WriteLine("[ERROR] Failed to launch SLiMECORE: " + ex.Message);

        }

        finally

        {

            if (syncBridgeProcess != null && !syncBridgeProcess.HasExited)
            {
                // Allow SyncBridge up to 8 seconds to finish uploading any crash/F11 report before exiting
                try { syncBridgeProcess.WaitForExit(8000); } catch { }
                if (!syncBridgeProcess.HasExited)
                {
                    try { syncBridgeProcess.Kill(); } catch { }
                }
            }
            if (isOnline)
            {
                string lastRepMarker = Path.Combine(syncDir, "last_report_path.txt");
                if (File.Exists(lastRepMarker))
                {
                    try
                    {
                        string rp = File.ReadAllText(lastRepMarker).Trim();
                        if (!string.IsNullOrEmpty(rp) && File.Exists(rp))
                        {
                            Console.ForegroundColor = ConsoleColor.Green;
                            Console.WriteLine("[REPORT] Diagnostic zip saved: " + rp);
                            Console.ResetColor();
                        }
                        File.Delete(lastRepMarker);
                    }
                    catch { }
                }
                try { File.WriteAllText(Path.Combine(syncDir, "sync_config.txt"), "ENABLED=0\n"); } catch { }
            }

            if (backendProcess != null && !backendProcess.HasExited)

            {

                try { backendProcess.Kill(); } catch { }

            }

        }

    }

    private static string GetOnlineServer(string rootDir)
    {
        string path = Path.Combine(rootDir, "GASShooter", "Saved", "OnlineSync", "last_server.txt");
        if (File.Exists(path))
        {
            try
            {
                string val = File.ReadAllText(path).Trim();
                if (!string.IsNullOrEmpty(val)) return val;
            }
            catch { }
        }
        return "127.0.0.1:7777";
    }

    private static void SaveOnlineServer(string rootDir, string addr)
    {
        try
        {
            string dir = Path.Combine(rootDir, "GASShooter", "Saved", "OnlineSync");
            Directory.CreateDirectory(dir);
            File.WriteAllText(Path.Combine(dir, "last_server.txt"), addr.Trim());
        }
        catch { }
    }

    private static string SendUdpQuery(string serverAddr, string payload)
    {
        try
        {
            string host = serverAddr;
            int port = 7777;
            int colon = serverAddr.LastIndexOf(':');
            if (colon > 0)
            {
                host = serverAddr.Substring(0, colon).Trim();
                int.TryParse(serverAddr.Substring(colon + 1).Trim(), out port);
            }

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
            if (ip == null) return null;

            using (UdpClient udp = new UdpClient(0))
            {
                udp.Client.ReceiveTimeout = 1500;
                IPEndPoint ep = new IPEndPoint(ip, port);
                byte[] data = Encoding.UTF8.GetBytes(payload);
                udp.Send(data, data.Length, ep);
                IPEndPoint remote = new IPEndPoint(IPAddress.Any, 0);
                byte[] resp = udp.Receive(ref remote);
                return Encoding.UTF8.GetString(resp).Trim();
            }
        }
        catch
        {
            return null;
        }
    }

    private static string MapNameToPath(string mapName)
    {
        if (mapName != null && mapName.IndexOf("3-Lane", StringComparison.OrdinalIgnoreCase) >= 0)
            return "/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map";
        return "/Game/Maps/Assault/Meta_Assault_AI";
    }

    private static bool PromptOnlineMenu(string rootDir, out string targetMap, out string serverAddr, out string roomCode, out string playerName, out int team)
    {
        targetMap = "/Game/Maps/Assault/Meta_Assault_AI";
        serverAddr = GetOnlineServer(rootDir);
        roomCode = "AUTO";
        playerName = Environment.UserName;
        team = -1;

        while (true)
        {
            try { Console.Clear(); } catch { }
            string stats = SendUdpQuery(serverAddr, "STATS");
            string statusLine = "Offline / Unreachable";
            ConsoleColor statusColor = ConsoleColor.Yellow;
            if (stats != null && stats.StartsWith("STATS|"))
            {
                string[] sp = stats.Split('|');
                if (sp.Length >= 3)
                {
                    statusLine = string.Format("ONLINE ({0} players across {1} room(s))", sp[1], sp[2]);
                    statusColor = ConsoleColor.Green;
                }
            }

            Console.ForegroundColor = ConsoleColor.Cyan;
            Console.WriteLine("=================================================");
            Console.WriteLine("         SLiMECORE — ONLINE PLAY LOBBY           ");
            Console.WriteLine("=================================================");
            Console.ResetColor();
            Console.WriteLine("  Relay Server : " + serverAddr);
            Console.Write("  Server Status: ");
            Console.ForegroundColor = statusColor;
            Console.WriteLine(statusLine);
            Console.ResetColor();
            Console.WriteLine("  Active Hero  : " + GetActiveHero(rootDir));
            Console.WriteLine("=================================================");
            Console.WriteLine("  [1] Quick Match (AUTO 3v3 — Auto-Balance)");
            Console.WriteLine("  [2] Browse Open Rooms (Join Public Lobby)");
            Console.WriteLine("  [3] Create Custom Room (Public or Private)");
            Console.WriteLine("  [4] Join Room by Code");
            Console.WriteLine("  [5] Change Relay Server Address");
            Console.WriteLine("  [6] Host Dedicated Relay Server (0% GPU — Auto-Collects Bug Reports)");
            Console.WriteLine("  [7] Spectate a Room (Free-Cam Observer — Uses 0 Player Slots)");
            Console.WriteLine("  [B] Open Bug Reports Folder (Share Zips on GitHub Issues)");
            Console.WriteLine("  [0] Back to Main Menu");
            Console.WriteLine("=================================================");
            Console.Write("Select an option [1-7, B, 0]: ");

            string ch = Console.ReadLine();
            if (ch == null) return false;
            ch = ch.Trim();

            if (ch == "0") return false;

            if (ch.Equals("B", StringComparison.OrdinalIgnoreCase))
            {
                string hostReports = Path.Combine(rootDir, "BugReports");
                string clientReports = Path.Combine(rootDir, "GASShooter", "Saved", "BugReports");
                string openDir = Directory.Exists(hostReports) && Directory.GetFiles(hostReports, "*.zip").Length > 0 ? hostReports : clientReports;
                try
                {
                    Directory.CreateDirectory(openDir);
                    Process.Start("explorer.exe", "\"" + openDir + "\"");
                    Console.ForegroundColor = ConsoleColor.Green;
                    Console.WriteLine("[OK] Opened Bug Reports folder: " + openDir);
                    Console.ResetColor();
                }
                catch (Exception ex)
                {
                    Console.WriteLine("[WARN] Could not open folder: " + ex.Message);
                }
                Thread.Sleep(1000);
                continue;
            }

            if (ch == "7")
            {
                Console.WriteLine("\n--- SPECTATE A ROOM (FREE-CAM OBSERVER) ---");
                string resp = SendUdpQuery(serverAddr, "LIST");
                List<string[]> parsed = new List<string[]>();
                if (resp != null && resp.StartsWith("ROOMS|"))
                {
                    string listBody = resp.Substring(6).Trim();
                    if (!string.IsNullOrEmpty(listBody))
                    {
                        string[] entries = listBody.Split(new char[] { ';' }, StringSplitOptions.RemoveEmptyEntries);
                        for (int i = 0; i < entries.Length; i++)
                        {
                            string[] f = entries[i].Split(',');
                            if (f.Length >= 5)
                            {
                                parsed.Add(f);
                                Console.WriteLine(string.Format("  [{0}] {1}  |  Code: {2}  |  Map: {3}  |  Players: {4}/{5}",
                                    parsed.Count, f[1], f[0], f[2], f[3], f[4]));
                            }
                        }
                    }
                }
                Console.Write("\nEnter room number OR room code to spectate (Enter to go back): ");
                string specIn = Console.ReadLine();
                if (string.IsNullOrWhiteSpace(specIn)) continue;
                specIn = specIn.Trim();
                int specIdx;
                if (int.TryParse(specIn, out specIdx) && specIdx >= 1 && specIdx <= parsed.Count)
                {
                    roomCode = parsed[specIdx - 1][0];
                    targetMap = MapNameToPath(parsed[specIdx - 1][2]);
                }
                else
                {
                    roomCode = specIn.ToUpperInvariant();
                    targetMap = "/Game/Maps/Assault/Meta_Assault_AI";
                }
                Console.Write("Your Spectator Name [Enter for " + playerName + "]: ");
                string pn = Console.ReadLine();
                if (!string.IsNullOrWhiteSpace(pn)) playerName = pn.Trim();
                team = 2; // Spectator
                return true;
            }

            if (ch == "5")
            {
                Console.Write("Enter Relay Server IP:Port (e.g. 127.0.0.1:7777 or playit.gg addr): ");
                string newAddr = Console.ReadLine();
                if (!string.IsNullOrWhiteSpace(newAddr))
                {
                    serverAddr = newAddr.Trim();
                    SaveOnlineServer(rootDir, serverAddr);
                }
                continue;
            }

            if (ch == "6")
            {
                string relayExe = Path.Combine(rootDir, "SLiMECORE_RelayServer.exe");
                if (!File.Exists(relayExe))
                {
                    string altRelay = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "SLiMECORE_RelayServer.exe");
                    if (File.Exists(altRelay)) relayExe = altRelay;
                }
                if (File.Exists(relayExe))
                {
                    Process.Start(new ProcessStartInfo
                    {
                        FileName = relayExe,
                        Arguments = "--port 7777",
                        WorkingDirectory = Path.GetDirectoryName(relayExe),
                        UseShellExecute = true
                    });
                    Console.ForegroundColor = ConsoleColor.Green;
                    Console.WriteLine("[OK] Started SLiMECORE_RelayServer.exe on UDP 7777 in a separate window!");
                    Console.ResetColor();
                }
                else
                {
                    Console.ForegroundColor = ConsoleColor.Red;
                    Console.WriteLine("[ERROR] SLiMECORE_RelayServer.exe not found.");
                    Console.ResetColor();
                }
                Thread.Sleep(1200);
                continue;
            }

            if (ch == "1")
            {
                Console.Write("Your Player Name [Enter for " + playerName + "]: ");
                string pn = Console.ReadLine();
                if (!string.IsNullOrWhiteSpace(pn)) playerName = pn.Trim();
                roomCode = "AUTO";
                team = -1;
                targetMap = "/Game/Maps/Assault/Meta_Assault_AI";
                return true;
            }

            if (ch == "2")
            {
                Console.WriteLine("\nQuerying open rooms on " + serverAddr + "...");
                string resp = SendUdpQuery(serverAddr, "LIST");
                if (resp == null || !resp.StartsWith("ROOMS|"))
                {
                    Console.ForegroundColor = ConsoleColor.Yellow;
                    Console.WriteLine("[!] Could not reach relay server at " + serverAddr + ".");
                    Console.ResetColor();
                    Console.WriteLine("Press Enter to return...");
                    Console.ReadLine();
                    continue;
                }

                string listBody = resp.Substring(6).Trim();
                if (string.IsNullOrEmpty(listBody))
                {
                    Console.WriteLine("No open public rooms right now. Use [3] Create Custom Room to open one!");
                    Console.WriteLine("Press Enter to return...");
                    Console.ReadLine();
                    continue;
                }

                string[] entries = listBody.Split(new char[] { ';' }, StringSplitOptions.RemoveEmptyEntries);
                Console.WriteLine("\n--- OPEN PUBLIC ROOMS ---");
                List<string[]> parsed = new List<string[]>();
                for (int i = 0; i < entries.Length; i++)
                {
                    string[] f = entries[i].Split(',');
                    if (f.Length >= 5)
                    {
                        parsed.Add(f);
                        Console.WriteLine(string.Format("  [{0}] {1}  |  Code: {2}  |  Map: {3}  |  Players: {4}/{5}",
                            parsed.Count, f[1], f[0], f[2], f[3], f[4]));
                    }
                }
                Console.WriteLine("  [0] Back");
                Console.Write("\nPick room number to join: ");
                string pickStr = Console.ReadLine();
                int pickIdx;
                if (int.TryParse(pickStr, out pickIdx) && pickIdx >= 1 && pickIdx <= parsed.Count)
                {
                    string[] chosen = parsed[pickIdx - 1];
                    roomCode = chosen[0];
                    targetMap = MapNameToPath(chosen[2]);
                    Console.Write("Your Player Name [Enter for " + playerName + "]: ");
                    string pn = Console.ReadLine();
                    if (!string.IsNullOrWhiteSpace(pn)) playerName = pn.Trim();
                    team = -1;
                    return true;
                }
                continue;
            }

            if (ch == "3")
            {
                Console.Write("\nEnter Room Name (e.g. Chill 3v3): ");
                string rName = Console.ReadLine();
                if (string.IsNullOrWhiteSpace(rName)) rName = playerName + "'s Room";
                rName = rName.Trim();

                string genCode = "ROOM-" + new Random().Next(1000, 9999);
                Console.Write("Room Code [Enter for " + genCode + "]: ");
                string rCodeIn = Console.ReadLine();
                roomCode = string.IsNullOrWhiteSpace(rCodeIn) ? genCode : rCodeIn.Trim().ToUpperInvariant();

                Console.Write("Visibility [1 = Public (Listed in Browser), 2 = Private (Code Only), Enter for 1]: ");
                string visIn = Console.ReadLine();
                string isPub = (visIn != null && visIn.Trim() == "2") ? "0" : "1";

                Console.Write("Map [1 = Siege Arena (Recommended), 2 = 3-Lane Arena, Enter for 1]: ");
                string mapIn = Console.ReadLine();
                string mapLabel = (mapIn != null && mapIn.Trim() == "2") ? "3-Lane Arena" : "Siege Arena";
                targetMap = MapNameToPath(mapLabel);

                Console.Write("Your Player Name [Enter for " + playerName + "]: ");
                string pn = Console.ReadLine();
                if (!string.IsNullOrWhiteSpace(pn)) playerName = pn.Trim();

                string createResp = SendUdpQuery(serverAddr, string.Format("CREATE|{0}|{1}|{2}|{3}", roomCode, rName, mapLabel, isPub));
                if (createResp != null && createResp.StartsWith("CREATED|"))
                {
                    Console.ForegroundColor = ConsoleColor.Green;
                    Console.WriteLine("[OK] Room created! Share code: " + roomCode);
                    Console.ResetColor();
                    Thread.Sleep(800);
                }
                else
                {
                    Console.ForegroundColor = ConsoleColor.Yellow;
                    Console.WriteLine("[WARN] Relay server did not confirm room creation (check if server is running). Launching anyway...");
                    Console.ResetColor();
                    Thread.Sleep(1000);
                }

                Console.Write("Join as [1 = Player (Team 1), 2 = Spectator (Free-Cam, 0 Slots), Enter for 1]: ");
                string roleIn = Console.ReadLine();
                team = (roleIn != null && roleIn.Trim() == "2") ? 2 : 0;
                return true;
            }

            if (ch == "4")
            {
                Console.Write("\nEnter Room Code to join: ");
                string rc = Console.ReadLine();
                if (string.IsNullOrWhiteSpace(rc)) continue;
                roomCode = rc.Trim().ToUpperInvariant();

                Console.Write("Your Player Name [Enter for " + playerName + "]: ");
                string pn = Console.ReadLine();
                if (!string.IsNullOrWhiteSpace(pn)) playerName = pn.Trim();

                Console.Write("Choose Role [Enter for Auto-Balance, 0 = Team 1, 1 = Team 2, 2 = Spectator]: ");
                string tIn = Console.ReadLine();
                team = -1;
                if (tIn != null && tIn.Trim() == "0") team = 0;
                else if (tIn != null && tIn.Trim() == "1") team = 1;
                else if (tIn != null && tIn.Trim() == "2") team = 2;

                targetMap = "/Game/Maps/Assault/Meta_Assault_AI";
                return true;
            }
        }
    }



    private static bool IsPortInUse(int port)

    {

        try

        {

            using (TcpClient tcpClient = new TcpClient())

            {

                IAsyncResult asyncResult = tcpClient.BeginConnect("127.0.0.1", port, null, null);

                bool success = asyncResult.AsyncWaitHandle.WaitOne(TimeSpan.FromMilliseconds(200));

                if (success && tcpClient.Connected)

                {

                    tcpClient.EndConnect(asyncResult);

                    return true;

                }

            }

        }

        catch { return false; }

        return false;

    }

}

