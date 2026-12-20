using System;
using System.IO;
using System.Diagnostics;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Media;
using System.Threading;

namespace SlimeCore
{
    public class HeroData
    {
        public string Key;
        public string Name;
        public string Title;
        public string Role;
        public string ColorHex;
        public int Damage;
        public int Mobility;
        public int Defense;
        public int Control;
        public string WeaponName;
        public string WeaponDesc;
        public string SkillName;
        public string SkillDesc;
        public string UltName;
        public string UltDesc;
        public string Asset;
        public string PawnClass;
        public byte[] SiegeBytes;
        public string ImageFile;

        public Color GetColor()
        {
            return (Color)ColorConverter.ConvertFromString(ColorHex);
        }
    }

    public class CorehunterStudioApp : Application
    {
        [STAThread]
        public static void Main()
        {
            CorehunterStudioApp app = new CorehunterStudioApp();
            app.Run(new MainWindow());
        }
    }

    public class MainWindow : Window
    {
        private string rootDir;
        private string binDir;
        private string gameExe;
        private string assetsDir;
        private List<HeroData> heroes;
        private HeroData selectedHero;

        // UI Controls
        private Image heroImage;
        private TextBlock heroNameText;
        private TextBlock heroTitleText;
        private TextBlock activeHeroStatus;
        private ProgressBar barDamage;
        private ProgressBar barMobility;
        private ProgressBar barDefense;
        private ProgressBar barControl;
        private TextBlock valDamage;
        private TextBlock valMobility;
        private TextBlock valDefense;
        private TextBlock valControl;
        private TextBlock weaponDescText;
        private TextBlock skillDescText;
        private TextBlock ultDescText;
        private TextBlock statusMessage;
        private ComboBox modeCombo;
        private List<Border> heroCards = new List<Border>();

        public MainWindow()
        {
            InitEnvironment();
            InitHeroes();
            BuildUI();
            HeroData active = DetectActiveHero();
            activeHeroStatus.Text = "ACTIVE IN MATCHES: " + active.Name.ToUpperInvariant();
            SelectHero(active, false);
        }

        private HeroData DetectActiveHero()
        {
            try
            {
                string savedHeroFile = System.IO.Path.Combine(rootDir, "GASShooter", "Saved", "SaveGames", "SelectedHero.txt");
                if (File.Exists(savedHeroFile))
                {
                    string saved = File.ReadAllText(savedHeroFile).Trim();
                    if (!string.IsNullOrEmpty(saved))
                    {
                        string savedBase = saved.Split('(')[0].Trim();
                        foreach (HeroData h in heroes)
                        {
                            if (saved.Equals(h.Key, StringComparison.OrdinalIgnoreCase) ||
                                saved.StartsWith(h.Name, StringComparison.OrdinalIgnoreCase) ||
                                (!string.IsNullOrEmpty(savedBase) && h.Name.IndexOf(savedBase, StringComparison.OrdinalIgnoreCase) >= 0))
                            {
                                return h;
                            }
                        }
                    }
                }
                string exePath = System.IO.Path.Combine(rootDir, "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe");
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
                                foreach (HeroData h in heroes)
                                {
                                    if (binStr.IndexOf(h.Key, StringComparison.OrdinalIgnoreCase) >= 0 ||
                                        binStr.IndexOf(h.Asset, StringComparison.OrdinalIgnoreCase) >= 0)
                                    {
                                        return h;
                                    }
                                }
                            }
                        }
                    }
                    catch { }
                }
                string defaultGameIni = System.IO.Path.Combine(rootDir, "GASShooter", "Config", "DefaultGame.ini");
                if (File.Exists(defaultGameIni))
                {
                    string[] lines = File.ReadAllLines(defaultGameIni);
                    foreach (string line in lines)
                    {
                        if (line.Trim().StartsWith("DefaultPawnData=", StringComparison.OrdinalIgnoreCase))
                        {
                            string val = line.Substring(line.IndexOf('=') + 1).Trim();
                            foreach (HeroData h in heroes)
                            {
                                if (val.IndexOf(h.Key, StringComparison.OrdinalIgnoreCase) >= 0 ||
                                    h.Asset.Equals(val, StringComparison.OrdinalIgnoreCase))
                                {
                                    return h;
                                }
                            }
                        }
                    }
                }
            }
            catch { }
            return heroes[0];
        }

        private void InitEnvironment()
        {
            rootDir = AppDomain.CurrentDomain.BaseDirectory;
            if (!Directory.Exists(System.IO.Path.Combine(rootDir, "GASShooter")) && Directory.Exists(System.IO.Path.Combine(rootDir, "SLIMECORE Playtest", "GASShooter")))
            {
                rootDir = System.IO.Path.Combine(rootDir, "SLIMECORE Playtest");
            }
            binDir = System.IO.Path.Combine(rootDir, "GASShooter", "Binaries", "Win64");
            gameExe = System.IO.Path.Combine(binDir, "GASShooterClient-Win64-Test.exe");
            assetsDir = System.IO.Path.Combine(rootDir, "CorehunterStudio_Assets");
        }

        private static byte[] HexToBytes(string hex)
        {
            byte[] bytes = new byte[hex.Length / 2];
            for (int i = 0; i < bytes.Length; i++)
            {
                bytes[i] = Convert.ToByte(hex.Substring(i * 2, 2), 16);
            }
            return bytes;
        }

        private void InitHeroes()
        {
            heroes = new List<HeroData>
            {
                new HeroData
                {
                    Key = "selector",
                    Name = "Nova / Selector",
                    Title = "Energy Mage / Crowd Control",
                    Role = "RANGED CONTROLLER",
                    ColorHex = "#00E5FF",
                    Damage = 9,
                    Mobility = 6,
                    Defense = 4,
                    Control = 10,
                    WeaponName = "Pulse Beam Blaster",
                    WeaponDesc = "High-velocity harmonic energy projection that pierces shields.",
                    SkillName = "Soundstorm Aura",
                    SkillDesc = "Emits expanding sonic ripples that silence and slow enemies.",
                    UltName = "Beatblast Resonance",
                    UltDesc = "Unleashes a massive area denial seismic shockwave.",
                    Asset = "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector",
                    PawnClass = "/Game/Characters/Heroes/Selector/BP_Selector.BP_Selector_C",
                    SiegeBytes = HexToBytes("0500000000000000310000000000000000000000"),
                    ImageFile = "Nova.png"
                },
                new HeroData
                {
                    Key = "miku",
                    Name = "Hatsune Miku",
                    Title = "Nova Skin — Energy Mage / Crowd Control",
                    Role = "RANGED CONTROLLER (SKIN)",
                    ColorHex = "#39C5BB",
                    Damage = 9,
                    Mobility = 6,
                    Defense = 4,
                    Control = 10,
                    WeaponName = "Pulse Beam Blaster",
                    WeaponDesc = "High-velocity harmonic energy projection that pierces shields.",
                    SkillName = "Soundstorm Aura",
                    SkillDesc = "Emits expanding sonic ripples that silence and slow enemies.",
                    UltName = "Beatblast Resonance",
                    UltDesc = "Unleashes a massive area denial seismic shockwave.",
                    Asset = "/Game/Characters/Heroes/Glutton/PawnData_Glutton.PawnData_Glutton",
                    PawnClass = "/Game/Characters/Heroes/Glutton/BP_Glutton.BP_Glutton_C",
                    SiegeBytes = HexToBytes("0500000000000000310000000000000000000000"),
                    ImageFile = "Miku.png"
                },
                new HeroData
                {
                    Key = "basil",
                    Name = "Basil",
                    Title = "Heavy Support / Frontline Tank",
                    Role = "VANGUARD / JUGGERNAUT",
                    ColorHex = "#FF9100",
                    Damage = 7,
                    Mobility = 5,
                    Defense = 10,
                    Control = 8,
                    WeaponName = "Hydro-Cannon",
                    WeaponDesc = "Heavy slime burst projector with high impact knockback.",
                    SkillName = "Fortified Bulwark",
                    SkillDesc = "Deploys an impenetrable barrier while granting shield to allies.",
                    UltName = "Tidal Slam",
                    UltDesc = "Crashes into target area, knocking up and stunning all opponents.",
                    Asset = "/Game/Characters/Heroes/Basil/PawnData_Basil.PawnData_Basil",
                    PawnClass = "/Game/Characters/Heroes/Basil/BP_Basil.BP_Basil_C",
                    SiegeBytes = HexToBytes("01000000000000002d0000000000000000000000"),
                    ImageFile = "Basil.png"
                },
                new HeroData
                {
                    Key = "calico",
                    Name = "Calico",
                    Title = "Stealth Assassin / High Agility",
                    Role = "SHADOW INFILTRATOR",
                    ColorHex = "#00E676",
                    Damage = 10,
                    Mobility = 10,
                    Defense = 3,
                    Control = 5,
                    WeaponName = "Dual Slime Blades",
                    WeaponDesc = "Hyper-fast melee slashes with scaling critical execute chance.",
                    SkillName = "Shadow Blink",
                    SkillDesc = "Instantly teleports behind target while entering brief cloaking.",
                    UltName = "Powder Keg Storm",
                    UltDesc = "Chains explosive charges across the battlefield with devastating burst.",
                    Asset = "/Game/Characters/Heroes/Calico/PawnData_Calico.PawnData_Calico",
                    PawnClass = "/Game/Characters/Heroes/Calico/BP_Calico.BP_Calico_C",
                    SiegeBytes = HexToBytes("02000000000000002e0000000000000000000000"),
                    ImageFile = "Calico.png"
                },
                new HeroData
                {
                    Key = "perfectcell",
                    Name = "Perfect Cell",
                    Title = "Momo / Calico Skin — Ultimate Android Assassin",
                    Role = "SHADOW INFILTRATOR (SKIN)",
                    ColorHex = "#76FF03",
                    Damage = 10,
                    Mobility = 10,
                    Defense = 3,
                    Control = 5,
                    WeaponName = "Dual Slime Blades",
                    WeaponDesc = "Hyper-fast melee slashes with scaling critical execute chance.",
                    SkillName = "Shadow Blink",
                    SkillDesc = "Instantly teleports behind target while entering brief cloaking.",
                    UltName = "Powder Keg Storm",
                    UltDesc = "Chains explosive charges across the battlefield with devastating burst.",
                    Asset = "/Game/Characters/Heroes/PerfectCell/PawnData_PerfectCell.PawnData_PerfectCell",
                    PawnClass = "/Game/Characters/Heroes/PerfectCell/BP_PerfectCell.BP_PerfectCell_C",
                    SiegeBytes = HexToBytes("02000000000000002e0000000000000000000000"),
                    ImageFile = "PerfectCell.png"
                },
                new HeroData
                {
                    Key = "rem",
                    Name = "Rem",
                    Title = "Momo / Calico Skin — Deadlock Dream Familiar",
                    Role = "SHADOW INFILTRATOR (SKIN)",
                    ColorHex = "#64B5F6",
                    Damage = 10,
                    Mobility = 10,
                    Defense = 3,
                    Control = 5,
                    WeaponName = "Dual Slime Blades",
                    WeaponDesc = "Hyper-fast melee slashes with scaling critical execute chance.",
                    SkillName = "Shadow Blink",
                    SkillDesc = "Instantly teleports behind target while entering brief cloaking.",
                    UltName = "Powder Keg Storm",
                    UltDesc = "Chains explosive charges across the battlefield with devastating burst.",
                    Asset = "/Game/Characters/Heroes/Rem/PawnData_Rem.PawnData_Rem",
                    PawnClass = "/Game/Characters/Heroes/Rem/BP_Rem.BP_Rem_C",
                    SiegeBytes = HexToBytes("02000000000000002e0000000000000000000000"),
                    ImageFile = "Rem.png"
                },
                new HeroData
                {
                    Key = "knight",
                    Name = "Knight / Claypool",
                    Title = "Melee Defender / Sword & Shield",
                    Role = "GUARDIAN BRAWLER",
                    ColorHex = "#FFD700",
                    Damage = 8,
                    Mobility = 6,
                    Defense = 9,
                    Control = 7,
                    WeaponName = "Plasma Greatsword",
                    WeaponDesc = "Wide sweeping melee cleave that reflects oncoming projectiles.",
                    SkillName = "Shield Charge",
                    SkillDesc = "Charges forward, pinning the first enemy struck against walls.",
                    UltName = "Aegis Dome",
                    UltDesc = "Creates a protective fortress that renders allies inside immune to burst.",
                    Asset = "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight",
                    PawnClass = "/Game/Characters/Heroes/Cilantro/BP_Knight.BP_Knight_C",
                    SiegeBytes = HexToBytes("03000000000000002f0000000000000000000000"),
                    ImageFile = "Knight.png"
                },
                new HeroData
                {
                    Key = "scanner",
                    Name = "Scanner",
                    Title = "Tech Recon / Sniper / Long Range",
                    Role = "MARKSMAN / RECON",
                    ColorHex = "#2979FF",
                    Damage = 10,
                    Mobility = 4,
                    Defense = 4,
                    Control = 8,
                    WeaponName = "Rail Recon Rifle",
                    WeaponDesc = "Pinpoint hitscan rifle with variable magnification zoom.",
                    SkillName = "Sonar Dart",
                    SkillDesc = "Reveals enemy positions through walls for the entire team.",
                    UltName = "Orbital Particle Strike",
                    UltDesc = "Calls down a devastating satellite laser beam from orbit.",
                    Asset = "/Game/Characters/Heroes/Scanner/PawnData_Scanner.PawnData_Scanner",
                    PawnClass = "/Game/Characters/Heroes/Scanner/BP_Scanner.BP_Scanner_C",
                    SiegeBytes = HexToBytes("0400000000000000300000000000000000000000"),
                    ImageFile = "Scanner.png"
                },
                new HeroData
                {
                    Key = "operator",
                    Name = "Operator",
                    Title = "Tactical Marksman / Heavy Firepower",
                    Role = "ASSAULT MARKSMAN",
                    ColorHex = "#38BDF8",
                    Damage = 9,
                    Mobility = 7,
                    Defense = 6,
                    Control = 6,
                    WeaponName = "Tactical Carbine Rifle",
                    WeaponDesc = "Precision automatic rifle with high sustained DPS and grenade launcher alt-fire.",
                    SkillName = "Tactical Recon Dash",
                    SkillDesc = "Rapid lateral boost that reloads primary weapon mid-dash.",
                    UltName = "Suppressive Barrage",
                    UltDesc = "Unleashes an armor-shredding volley across the choke point.",
                    Asset = "/Game/Characters/Heroes/Operator/PawnData_Operator.PawnData_Operator",
                    PawnClass = "/Game/Characters/Heroes/Operator/BP_Operator_Eh.BP_Operator_Eh_C",
                    SiegeBytes = HexToBytes("0400000000000000300000000000000000000000"),
                    ImageFile = "Scanner.png"
                },
                new HeroData
                {
                    Key = "toxic",
                    Name = "Fugu (Toxic)",
                    Title = "Area Denial Chemist / Poison Control",
                    Role = "TOXIC CHEMIST",
                    ColorHex = "#A3E635",
                    Damage = 8,
                    Mobility = 6,
                    Defense = 6,
                    Control = 10,
                    WeaponName = "Venom Scatter Injector",
                    WeaponDesc = "Fires corrosive bio-slime bolts that apply stacking damage over time.",
                    SkillName = "Toxin Cloud Canister",
                    SkillDesc = "Deploys a lingering chemical fog that obscures sightlines and damages enemies.",
                    UltName = "Pandemic Meltdown",
                    UltDesc = "Floods a wide zone with virulent acid pools that melt enemy shields.",
                    Asset = "/Game/Characters/Heroes/ToxicPersonality/PawnData_ToxicPersonality.PawnData_ToxicPersonality",
                    PawnClass = "/Game/Characters/Heroes/ToxicPersonality/BP_Toxic.BP_Toxic_C",
                    SiegeBytes = HexToBytes("0500000000000000310000000000000000000000"),
                    ImageFile = "Nova.png"
                },
                new HeroData
                {
                    Key = "arms",
                    Name = "Arms",
                    Title = "Heavy Brawler / Close-Quarters Bruiser",
                    Role = "HEAVY BRAWLER",
                    ColorHex = "#F97316",
                    Damage = 9,
                    Mobility = 6,
                    Defense = 9,
                    Control = 8,
                    WeaponName = "Pneumatic Gauntlets",
                    WeaponDesc = "Crushing close-range gauntlets delivering staggering kinetic strikes.",
                    SkillName = "Seismic Grapple Slam",
                    SkillDesc = "Lunges onto targets and slams the arena floor to launch nearby foes.",
                    UltName = "Titan Overdrive",
                    UltDesc = "Massive damage reduction and unstoppable knockout flurry.",
                    Asset = "/Game/Characters/Heroes/Arms/PawnData_Arms.PawnData_Arms",
                    PawnClass = "/Game/Characters/Heroes/Arms/BP_Arms_Eh.BP_Arms_Eh_C",
                    SiegeBytes = HexToBytes("01000000000000002d0000000000000000000000"),
                    ImageFile = "Basil.png"
                },
                new HeroData
                {
                    Key = "buster",
                    Name = "Pop (Buster)",
                    Title = "Demolition Expert / Trap Specialist",
                    Role = "DEMOLITION / TRAPPER",
                    ColorHex = "#EF4444",
                    Damage = 10,
                    Mobility = 5,
                    Defense = 6,
                    Control = 8,
                    WeaponName = "Sticky Detonator Launcher",
                    WeaponDesc = "Launches proximity and remote-detonated slime charges with huge splash.",
                    SkillName = "Cluster Mine Trap",
                    SkillDesc = "Places concealed bounce mines that erupt when enemies push.",
                    UltName = "Mega Carpet Bomb",
                    UltDesc = "Rains chained explosive ordnance across the active objective.",
                    Asset = "/Game/Characters/Heroes/Buster/PawnData_Buster.PawnData_Buster",
                    PawnClass = "/Game/Characters/Heroes/Buster/BP_Buster_Eh.BP_Buster_Eh_C",
                    SiegeBytes = HexToBytes("03000000000000002f0000000000000000000000"),
                    ImageFile = "Knight.png"
                },
                new HeroData
                {
                    Key = "anise",
                    Name = "Anise / Vandal",
                    Title = "Starter Scout / Balanced Skirmisher",
                    Role = "VERSATILE FLANKER",
                    ColorHex = "#FF4081",
                    Damage = 7,
                    Mobility = 9,
                    Defense = 6,
                    Control = 6,
                    WeaponName = "Dual SMG Spray",
                    WeaponDesc = "High fire-rate dual submachine guns optimal for hit-and-run.",
                    SkillName = "Acrobatic Vault",
                    SkillDesc = "Performs an agile wall launch resetting jump momentum.",
                    UltName = "Overdrive Surge",
                    UltDesc = "Supercharges attack rate, movespeed, and reload velocity.",
                    Asset = "/Game/Characters/Heroes/Anise/PawnData_Anise.PawnData_Anise",
                    PawnClass = "/Game/Characters/Heroes/Anise/BP_Anise.BP_Anise_C",
                    SiegeBytes = HexToBytes("00000000000000002c0000000000000000000000"),
                    ImageFile = "Anise.png"
                },
                new HeroData
                {
                    Key = "hercule",
                    Name = "Hercule",
                    Title = "Vandal Skin — World Champion / Balanced Skirmisher",
                    Role = "VERSATILE FLANKER (SKIN)",
                    ColorHex = "#D4A017",
                    Damage = 7,
                    Mobility = 9,
                    Defense = 6,
                    Control = 6,
                    WeaponName = "Dual SMG Spray",
                    WeaponDesc = "High fire-rate dual submachine guns optimal for hit-and-run.",
                    SkillName = "Acrobatic Vault",
                    SkillDesc = "Performs an agile wall launch resetting jump momentum.",
                    UltName = "Overdrive Surge",
                    UltDesc = "Supercharges attack rate, movespeed, and reload velocity.",
                    Asset = "/Game/Characters/Heroes/Hercule/PawnData_Hercule.PawnData_Hercule",
                    PawnClass = "/Game/Characters/Heroes/Hercule/BP_Hercule.BP_Hercule_C",
                    SiegeBytes = HexToBytes("00000000000000002c0000000000000000000000"),
                    ImageFile = "Hercule.png"
                }
            };
        }

        private void BuildUI()
        {
            Title = "SLiMECORE — Corehunter Selection Lounge";
            Width = 1260;
            Height = 820;
            MinWidth = 1024;
            MinHeight = 680;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Background = new SolidColorBrush(Color.FromRgb(11, 14, 20));

            Grid root = new Grid();
            root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(60) });  // Header
            root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) }); // Content
            root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(56) });  // Debug & All-Bot Bar
            root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(75) });  // Bottom Bar

            // Ambient background image if exists
            string bgPath = System.IO.Path.Combine(assetsDir, "HeroSelect_Background.png");
            if (File.Exists(bgPath))
            {
                Image bg = new Image
                {
                    Source = new BitmapImage(new Uri(bgPath, UriKind.Absolute)),
                    Stretch = Stretch.UniformToFill,
                    Opacity = 0.22
                };
                Grid.SetRowSpan(bg, 4);
                root.Children.Add(bg);
            }

            // HEADER
            Border header = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(200, 15, 20, 30)),
                BorderBrush = new SolidColorBrush(Color.FromArgb(100, 0, 229, 255)),
                BorderThickness = new Thickness(0, 0, 0, 1),
                Padding = new Thickness(20, 8, 20, 8)
            };

            Grid headerGrid = new Grid();
            headerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            headerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            headerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            StackPanel titleStack = new StackPanel { Orientation = Orientation.Horizontal };
            TextBlock brand = new TextBlock
            {
                Text = "SLiMECORE",
                FontSize = 24,
                FontWeight = FontWeights.Bold,
                Foreground = new SolidColorBrush(Color.FromRgb(0, 229, 255)),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 12, 0)
            };
            TextBlock subBrand = new TextBlock
            {
                Text = "COREHUNTER SELECTION LOUNGE",
                FontSize = 14,
                FontWeight = FontWeights.SemiBold,
                Foreground = new SolidColorBrush(Color.FromRgb(200, 210, 230)),
                VerticalAlignment = VerticalAlignment.Center
            };
            titleStack.Children.Add(brand);
            titleStack.Children.Add(subBrand);
            headerGrid.Children.Add(titleStack);

            // Active hero indicator in header
            activeHeroStatus = new TextBlock
            {
                Text = "ACTIVE IN MATCHES: NOVA / SELECTOR",
                FontSize = 13,
                FontWeight = FontWeights.Bold,
                Foreground = new SolidColorBrush(Color.FromRgb(255, 215, 0)),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(activeHeroStatus, 2);
            headerGrid.Children.Add(activeHeroStatus);

            header.Child = headerGrid;
            Grid.SetRow(header, 0);
            root.Children.Add(header);

            // MAIN CONTENT (Split Left: Showcase, Right: Roster)
            Grid contentGrid = new Grid { Margin = new Thickness(15, 10, 15, 5) };
            contentGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(3, GridUnitType.Star) }); // Showcase
            contentGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(2, GridUnitType.Star) }); // Roster

            // LEFT SHOWCASE PANEL
            Border showcaseBorder = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(160, 12, 16, 24)),
                CornerRadius = new CornerRadius(10),
                BorderBrush = new SolidColorBrush(Color.FromArgb(80, 255, 255, 255)),
                BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, 10, 0),
                ClipToBounds = true
            };

            Grid showcaseGrid = new Grid();
            heroImage = new Image
            {
                Stretch = Stretch.UniformToFill,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Opacity = 0.95
            };
            showcaseGrid.Children.Add(heroImage);

            // Gradient Overlay on bottom of showcase
            LinearGradientBrush overlayBrush = new LinearGradientBrush
            {
                StartPoint = new Point(0, 0),
                EndPoint = new Point(0, 1)
            };
            overlayBrush.GradientStops.Add(new GradientStop(Color.FromArgb(0, 10, 14, 22), 0.3));
            overlayBrush.GradientStops.Add(new GradientStop(Color.FromArgb(230, 8, 11, 18), 0.85));
            overlayBrush.GradientStops.Add(new GradientStop(Color.FromArgb(255, 6, 8, 14), 1.0));

            Rectangle gradientRect = new Rectangle { Fill = overlayBrush };
            showcaseGrid.Children.Add(gradientRect);

            // Info Stack on bottom
            StackPanel infoStack = new StackPanel
            {
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(25, 0, 25, 15)
            };

            heroNameText = new TextBlock
            {
                Text = "NOVA / SELECTOR",
                FontSize = 32,
                FontWeight = FontWeights.ExtraBold,
                Foreground = new SolidColorBrush(Color.FromRgb(0, 229, 255))
            };
            heroTitleText = new TextBlock
            {
                Text = "ENERGY MAGE / CROWD CONTROL",
                FontSize = 15,
                FontWeight = FontWeights.Bold,
                Foreground = new SolidColorBrush(Color.FromRgb(180, 195, 215)),
                Margin = new Thickness(0, 2, 0, 12)
            };

            // Stat bars grid
            Grid statsGrid = new Grid { Margin = new Thickness(0, 0, 0, 12) };
            statsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            statsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            statsGrid.RowDefinitions.Add(new RowDefinition());
            statsGrid.RowDefinitions.Add(new RowDefinition());

            barDamage = CreateStatBar(out valDamage);
            barMobility = CreateStatBar(out valMobility);
            barDefense = CreateStatBar(out valDefense);
            barControl = CreateStatBar(out valControl);

            statsGrid.Children.Add(CreateStatRow("DAMAGE", barDamage, valDamage, 0, 0));
            statsGrid.Children.Add(CreateStatRow("MOBILITY", barMobility, valMobility, 0, 1));
            statsGrid.Children.Add(CreateStatRow("DEFENSE", barDefense, valDefense, 1, 0));
            statsGrid.Children.Add(CreateStatRow("CONTROL", barControl, valControl, 1, 1));

            // Abilities preview box
            Border abBox = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(180, 16, 22, 32)),
                BorderBrush = new SolidColorBrush(Color.FromArgb(80, 0, 229, 255)),
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(12, 8, 12, 8)
            };
            StackPanel abStack = new StackPanel();
            weaponDescText = new TextBlock { Text = "Weapon: Pulse Beam Blaster", FontSize = 12, Foreground = Brushes.White, Margin = new Thickness(0, 2, 0, 2) };
            skillDescText = new TextBlock { Text = "Tactical: Soundstorm Aura", FontSize = 12, Foreground = Brushes.LightSkyBlue, Margin = new Thickness(0, 2, 0, 2) };
            ultDescText = new TextBlock { Text = "Ultimate: Beatblast Resonance", FontSize = 12, Foreground = Brushes.Gold, Margin = new Thickness(0, 2, 0, 2) };
            abStack.Children.Add(weaponDescText);
            abStack.Children.Add(skillDescText);
            abStack.Children.Add(ultDescText);
            abBox.Child = abStack;

            infoStack.Children.Add(heroNameText);
            infoStack.Children.Add(heroTitleText);
            infoStack.Children.Add(statsGrid);
            infoStack.Children.Add(abBox);

            showcaseGrid.Children.Add(infoStack);
            showcaseBorder.Child = showcaseGrid;
            Grid.SetColumn(showcaseBorder, 0);
            contentGrid.Children.Add(showcaseBorder);

            // RIGHT ROSTER LIST
            Border rosterBorder = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(160, 12, 16, 24)),
                CornerRadius = new CornerRadius(10),
                BorderBrush = new SolidColorBrush(Color.FromArgb(80, 255, 255, 255)),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10)
            };

            StackPanel rosterStack = new StackPanel();
            TextBlock rosterHeader = new TextBlock
            {
                Text = "SELECT COREHUNTER (ROSTER)",
                FontSize = 14,
                FontWeight = FontWeights.Bold,
                Foreground = new SolidColorBrush(Color.FromRgb(200, 220, 240)),
                Margin = new Thickness(5, 4, 0, 10)
            };
            rosterStack.Children.Add(rosterHeader);

            ScrollViewer scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            StackPanel listPanel = new StackPanel();

            foreach (var hero in heroes)
            {
                Border card = CreateHeroCard(hero);
                heroCards.Add(card);
                listPanel.Children.Add(card);
            }
            scroll.Content = listPanel;
            rosterStack.Children.Add(scroll);
            rosterBorder.Child = rosterStack;

            Grid.SetColumn(rosterBorder, 1);
            contentGrid.Children.Add(rosterBorder);

            Grid.SetRow(contentGrid, 1);
            root.Children.Add(contentGrid);

            // DEBUG & ALL-BOT LAB BAR
            Border debugBar = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(225, 18, 14, 30)),
                BorderBrush = new SolidColorBrush(Color.FromArgb(110, 168, 85, 247)),
                BorderThickness = new Thickness(0, 1, 0, 0),
                Padding = new Thickness(20, 8, 20, 8)
            };

            DockPanel debugPanel = new DockPanel { LastChildFill = false };

            TextBlock debugLabel = new TextBlock
            {
                Text = "DEBUG & ALL-BOT LAB:",
                FontSize = 12,
                FontWeight = FontWeights.ExtraBold,
                Foreground = new SolidColorBrush(Color.FromRgb(192, 132, 252)),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 14, 0)
            };
            DockPanel.SetDock(debugLabel, Dock.Left);
            debugPanel.Children.Add(debugLabel);

            StackPanel debugButtons = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            Button btnMockOnline = CreateDebugButton("MOCK ONLINE 3v3 SCRIMMAGE", Color.FromRgb(14, 165, 233), Brushes.White);
            btnMockOnline.ToolTip = "Starts Backend + Local UDP Relay + SyncBridge + 3v3 AI Scrimmage (Press F2 to skip warmup, F7 for sync status)";
            btnMockOnline.Click += (s, e) => { LaunchMockOnlineScrimmage(); };

            Button btnAllBots = CreateDebugButton("ALL-BOT 3v3 SPECTATE (6 BOTS)", Color.FromRgb(139, 92, 246), Brushes.White);
            btnAllBots.ToolTip = "Launches a 6-bot AI vs AI 3v3 match in Spectator Mode (LMB/N next bot, RMB/M free-cam)";
            btnAllBots.Click += (s, e) => { LaunchAllBotMatch(false); };

            Button btnEndlessBots = CreateDebugButton("24/7 ALL-BOT LOOP", Color.FromRgb(16, 185, 129), Brushes.Black);
            btnEndlessBots.ToolTip = "Runs continuous automated 3v3 AI vs AI matches for testing or streaming";
            btnEndlessBots.Click += (s, e) => { LaunchAllBotMatch(true); };

            Button btnRestoreBots = CreateDebugButton("RESTORE 3v3 BOTS", Color.FromRgb(51, 65, 85), Brushes.White);
            btnRestoreBots.ToolTip = "Restores normal 5-bot Play vs AI config and default timers";
            btnRestoreBots.Click += (s, e) => { RestoreNormalAI(); };

            Button btnStopAll = CreateDebugButton("STOP ALL", Color.FromRgb(220, 38, 38), Brushes.White);
            btnStopAll.ToolTip = "Closes SLiMECORE client, RelayServer, SyncBridge, and Backend";
            btnStopAll.Click += (s, e) => { StopAllSlimecoreProcesses(); };

            Button btnAutoUpdate = CreateDebugButton("AUTO-UPDATE", Color.FromRgb(245, 158, 11), Brushes.Black);
            btnAutoUpdate.ToolTip = "Checks GitHub (dionymonday/SLiMECORE-Offline-Addon) and installs the latest update";
            btnAutoUpdate.Click += (s, e) =>
            {
                string updBat = System.IO.Path.Combine(rootDir, "Update_SLiMECORE_Addon.bat");
                if (File.Exists(updBat))
                {
                    Process.Start(new ProcessStartInfo("cmd.exe", "/c \"\"" + updBat + "\"\"") { WorkingDirectory = rootDir });
                }
                else
                {
                    MessageBox.Show("Update_SLiMECORE_Addon.bat not found in " + rootDir, "Auto-Updater", MessageBoxButton.OK, MessageBoxImage.Warning);
                }
            };

            Button btnKofi = CreateDebugButton("SUPPORT ON KO-FI", Color.FromRgb(255, 94, 91), Brushes.White);
            btnKofi.ToolTip = "Support SLiMECORE Revival on Ko-fi (https://ko-fi.com/slimecorerevivial)";
            btnKofi.Click += (s, e) =>
            {
                try { Process.Start(new ProcessStartInfo("https://ko-fi.com/slimecorerevivial") { UseShellExecute = true }); } catch {}
            };

            debugButtons.Children.Add(btnMockOnline);
            debugButtons.Children.Add(btnAllBots);
            debugButtons.Children.Add(btnEndlessBots);
            debugButtons.Children.Add(btnRestoreBots);
            debugButtons.Children.Add(btnStopAll);
            debugButtons.Children.Add(btnAutoUpdate);
            debugButtons.Children.Add(btnKofi);

            DockPanel.SetDock(debugButtons, Dock.Left);
            debugPanel.Children.Add(debugButtons);

            debugBar.Child = debugPanel;
            Grid.SetRow(debugBar, 2);
            root.Children.Add(debugBar);

            // BOTTOM ACTION BAR
            Border bottomBar = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(220, 12, 16, 24)),
                BorderBrush = new SolidColorBrush(Color.FromArgb(80, 0, 229, 255)),
                BorderThickness = new Thickness(0, 1, 0, 0),
                Padding = new Thickness(20, 10, 20, 10)
            };

            Grid bottomGrid = new Grid();
            bottomGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            bottomGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            bottomGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            bottomGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            // Mode Selector
            StackPanel modeStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            TextBlock modeLabel = new TextBlock
            {
                Text = "TARGET MODE: ",
                FontWeight = FontWeights.Bold,
                Foreground = Brushes.LightGray,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 8, 0)
            };
            modeCombo = new ComboBox
            {
                Width = 260,
                Height = 32,
                FontSize = 13,
                FontWeight = FontWeights.SemiBold
            };
            modeCombo.Items.Add("Scrimmage 3v3 Match vs AI (Playable)");
            modeCombo.Items.Add("Main Menu & 3D Title Screen");
            modeCombo.Items.Add("Weapons Shooting Range");
            modeCombo.Items.Add("Movement Academy (Parkour)");
            modeCombo.Items.Add("3-Lane Combat Arena");
            modeCombo.SelectedIndex = 0;

            modeStack.Children.Add(modeLabel);
            modeStack.Children.Add(modeCombo);
            bottomGrid.Children.Add(modeStack);

            // Status message
            statusMessage = new TextBlock
            {
                Text = "Click any Corehunter to preview moveset and stats.",
                Foreground = new SolidColorBrush(Color.FromRgb(170, 190, 210)),
                FontSize = 13,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Center
            };
            Grid.SetColumn(statusMessage, 1);
            bottomGrid.Children.Add(statusMessage);

            // Secondary Action: Set Hero
            Button btnSetOnly = new Button
            {
                Content = "SET AS ACTIVE HERO",
                Height = 38,
                Padding = new Thickness(14, 0, 14, 0),
                FontSize = 12,
                FontWeight = FontWeights.Bold,
                Foreground = Brushes.White,
                Background = new SolidColorBrush(Color.FromRgb(40, 50, 70)),
                BorderBrush = new SolidColorBrush(Color.FromRgb(80, 110, 150)),
                Cursor = System.Windows.Input.Cursors.Hand,
                Margin = new Thickness(0, 0, 12, 0)
            };
            btnSetOnly.Click += (s, e) =>
            {
                ApplyHeroChoice(selectedHero, false);
            };
            Grid.SetColumn(btnSetOnly, 2);
            bottomGrid.Children.Add(btnSetOnly);

            // Primary Action: Lock In & Launch
            Button btnLockIn = new Button
            {
                Content = "⚡ LOCK IN & LAUNCH",
                Height = 44,
                Padding = new Thickness(20, 0, 20, 0),
                FontSize = 15,
                FontWeight = FontWeights.ExtraBold,
                Foreground = Brushes.Black,
                Background = new SolidColorBrush(Color.FromRgb(0, 229, 255)),
                BorderBrush = new SolidColorBrush(Color.FromRgb(255, 255, 255)),
                BorderThickness = new Thickness(2),
                Cursor = System.Windows.Input.Cursors.Hand
            };
            btnLockIn.Effect = new DropShadowEffect
            {
                Color = Color.FromRgb(0, 229, 255),
                BlurRadius = 16,
                ShadowDepth = 0,
                Opacity = 0.8
            };
            btnLockIn.Click += (s, e) =>
            {
                ApplyHeroChoice(selectedHero, true);
            };
            Grid.SetColumn(btnLockIn, 3);
            bottomGrid.Children.Add(btnLockIn);

            bottomBar.Child = bottomGrid;
            Grid.SetRow(bottomBar, 3);
            root.Children.Add(bottomBar);

            Content = root;
        }

        private Button CreateDebugButton(string label, Color bgColor, Brush fgBrush)
        {
            return new Button
            {
                Content = label,
                Height = 34,
                Padding = new Thickness(12, 0, 12, 0),
                Margin = new Thickness(0, 0, 10, 0),
                FontSize = 11,
                FontWeight = FontWeights.Bold,
                Foreground = fgBrush,
                Background = new SolidColorBrush(bgColor),
                BorderBrush = new SolidColorBrush(Color.FromArgb(140, 255, 255, 255)),
                BorderThickness = new Thickness(1),
                Cursor = System.Windows.Input.Cursors.Hand
            };
        }

        private void EnsureBackendRunning()
        {
            try
            {
                if (Process.GetProcessesByName("SLiMECORE_Backend").Length == 0)
                {
                    string backendExe = System.IO.Path.Combine(rootDir, "SLiMECORE_Backend.exe");
                    if (!File.Exists(backendExe))
                    {
                        backendExe = System.IO.Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "SLiMECORE_Backend.exe");
                    }
                    if (File.Exists(backendExe))
                    {
                        Process.Start(new ProcessStartInfo
                        {
                            FileName = backendExe,
                            WorkingDirectory = System.IO.Path.GetDirectoryName(backendExe),
                            WindowStyle = ProcessWindowStyle.Hidden,
                            CreateNoWindow = true,
                            UseShellExecute = false
                        });
                        Thread.Sleep(500);
                    }
                }
            }
            catch { }
        }

        private void RestoreNormalAI()
        {
            try
            {
                string ctrlPy = System.IO.Path.Combine(rootDir, "control_manager.py");
                if (File.Exists(ctrlPy))
                {
                    Process p = Process.Start(new ProcessStartInfo
                    {
                        FileName = "python",
                        Arguments = "\"" + ctrlPy + "\" --restore-ai",
                        WorkingDirectory = rootDir,
                        WindowStyle = ProcessWindowStyle.Hidden,
                        CreateNoWindow = true,
                        UseShellExecute = false
                    });
                    if (p != null) p.WaitForExit(4000);
                }
                statusMessage.Text = "✓ Restored normal 3v3 AI bot config (5 bots + default timers).";
                statusMessage.Foreground = new SolidColorBrush(Color.FromRgb(0, 230, 118));
            }
            catch (Exception ex)
            {
                statusMessage.Text = "Restore AI warning: " + ex.Message;
            }
        }

        private void LaunchMockOnlineScrimmage()
        {
            if (!File.Exists(gameExe))
            {
                MessageBox.Show("Game executable not found at: " + gameExe, "Error", MessageBoxButton.OK, MessageBoxImage.Error);
                return;
            }

            try
            {
                if (selectedHero != null) SetHeroInEngine(selectedHero);
                RestoreNormalAI();
                EnsureBackendRunning();

                string syncDir = System.IO.Path.Combine(rootDir, "GASShooter", "Saved", "OnlineSync");
                Directory.CreateDirectory(syncDir);

                foreach (var proc in Process.GetProcessesByName("SLiMECORE_RelayServer")) { try { proc.Kill(); } catch { } }
                foreach (var proc in Process.GetProcessesByName("SLiMECORE_SyncBridge")) { try { proc.Kill(); } catch { } }
                Thread.Sleep(300);

                string relayExe = System.IO.Path.Combine(rootDir, "SLiMECORE_RelayServer.exe");
                if (File.Exists(relayExe))
                {
                    Process.Start(new ProcessStartInfo
                    {
                        FileName = relayExe,
                        Arguments = "--port 7777",
                        WorkingDirectory = rootDir,
                        WindowStyle = ProcessWindowStyle.Minimized,
                        UseShellExecute = true
                    });
                    Thread.Sleep(400);
                }

                string bridgeExe = System.IO.Path.Combine(rootDir, "SLiMECORE_SyncBridge.exe");
                if (File.Exists(bridgeExe))
                {
                    string playerName = Environment.UserName;
                    Process.Start(new ProcessStartInfo
                    {
                        FileName = bridgeExe,
                        Arguments = "--server 127.0.0.1:7777 --room SCRIM1 --name \"" + playerName + "\" --team 0 --dir \"" + syncDir + "\"",
                        WorkingDirectory = rootDir,
                        WindowStyle = ProcessWindowStyle.Minimized,
                        UseShellExecute = true
                    });
                    Thread.Sleep(400);
                }

                ProcessStartInfo gamePsi = new ProcessStartInfo
                {
                    FileName = gameExe,
                    Arguments = "/Game/Maps/Assault/Meta_Assault_AI -game -windowed -ResX=1280 -ResY=720 -nosteam -ExecCmds=\"CHEAT_SetTeam 0; ResetIgnoreMoveInput; ResetIgnoreLookInput\"",
                    WorkingDirectory = binDir,
                    UseShellExecute = false
                };
                gamePsi.EnvironmentVariables["SLIMECORE_SYNC_DIR"] = syncDir;
                Process.Start(gamePsi);

                PlayLockInChord();
                statusMessage.Text = "Mock Online 3v3 Scrimmage LIVE (127.0.0.1:7777 | Room SCRIM1 | F2 Skip Warmup, F7 Sync)";
                statusMessage.Foreground = new SolidColorBrush(Color.FromRgb(56, 189, 248));
            }
            catch (Exception ex)
            {
                MessageBox.Show("Failed to launch Mock Online Scrimmage: " + ex.Message, "Launch Error", MessageBoxButton.OK, MessageBoxImage.Error);
            }
        }

        private void LaunchAllBotMatch(bool endlessLoop)
        {
            try
            {
                EnsureBackendRunning();
                string pyScript = System.IO.Path.Combine(rootDir, "stream_ai_manager.py");
                string psScript = System.IO.Path.Combine(rootDir, "Stream_AI_Manager.ps1");

                if (File.Exists(pyScript))
                {
                    string args = endlessLoop
                        ? "\"" + pyScript + "\" --res 1280x720 --timeout 600 --cam spectate"
                        : "\"" + pyScript + "\" --res 1280x720 --timeout 600 --cam spectate --manual-cam --once";

                    Process.Start(new ProcessStartInfo
                    {
                        FileName = "python",
                        Arguments = args,
                        WorkingDirectory = rootDir,
                        UseShellExecute = true
                    });
                }
                else if (File.Exists(psScript))
                {
                    string args = endlessLoop
                        ? "-ExecutionPolicy Bypass -NoProfile -File \"" + psScript + "\" -Res 1280x720 -Timeout 600 -Cam spectate"
                        : "-ExecutionPolicy Bypass -NoProfile -File \"" + psScript + "\" -Res 1280x720 -Timeout 600 -Cam spectate -ManualCam -Once";

                    Process.Start(new ProcessStartInfo
                    {
                        FileName = "powershell",
                        Arguments = args,
                        WorkingDirectory = rootDir,
                        UseShellExecute = true
                    });
                }
                else
                {
                    MessageBox.Show("Could not find stream_ai_manager.py or Stream_AI_Manager.ps1 in " + rootDir, "Missing Script", MessageBoxButton.OK, MessageBoxImage.Warning);
                    return;
                }

                PlayLockInChord();
                statusMessage.Text = endlessLoop
                    ? "24/7 All-Bot 3v3 Loop started! (6 AI bots auto-fighting)"
                    : "All-Bot 3v3 Spectator Match started! (LMB/N next bot, RMB/M free-cam)";
                statusMessage.Foreground = new SolidColorBrush(Color.FromRgb(192, 132, 252));
            }
            catch (Exception ex)
            {
                MessageBox.Show("Failed to launch All-Bot Match: " + ex.Message, "Launch Error", MessageBoxButton.OK, MessageBoxImage.Error);
            }
        }

        private void StopAllSlimecoreProcesses()
        {
            string[] targets = new string[]
            {
                "GASShooterClient-Win64-Test",
                "SLiMECORE_RelayServer",
                "SLiMECORE_SyncBridge",
                "SLiMECORE_Backend"
            };
            int killed = 0;
            foreach (string name in targets)
            {
                foreach (var proc in Process.GetProcessesByName(name))
                {
                    try { proc.Kill(); killed++; } catch { }
                }
            }
            statusMessage.Text = "Stopped " + killed + " SLiMECORE process(es).";
            statusMessage.Foreground = new SolidColorBrush(Color.FromRgb(248, 113, 113));
        }

        private Border CreateHeroCard(HeroData hero)
        {
            Border card = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(120, 20, 26, 38)),
                CornerRadius = new CornerRadius(6),
                BorderBrush = new SolidColorBrush(Color.FromArgb(60, 255, 255, 255)),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8),
                Margin = new Thickness(0, 0, 0, 8),
                Cursor = System.Windows.Input.Cursors.Hand,
                Tag = hero
            };

            Grid cardGrid = new Grid();
            cardGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(6, GridUnitType.Star) });
            cardGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(4, GridUnitType.Star) });

            StackPanel textStack = new StackPanel();
            TextBlock name = new TextBlock
            {
                Text = hero.Name,
                FontSize = 14,
                FontWeight = FontWeights.Bold,
                Foreground = new SolidColorBrush(hero.GetColor())
            };
            TextBlock role = new TextBlock
            {
                Text = hero.Role,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = Brushes.LightGray,
                Margin = new Thickness(0, 2, 0, 0)
            };
            textStack.Children.Add(name);
            textStack.Children.Add(role);
            cardGrid.Children.Add(textStack);

            // Small color tag
            Border tag = new Border
            {
                Background = new SolidColorBrush(hero.GetColor()),
                Width = 4,
                Height = 24,
                HorizontalAlignment = HorizontalAlignment.Right,
                CornerRadius = new CornerRadius(2)
            };
            Grid.SetColumn(tag, 1);
            cardGrid.Children.Add(tag);

            card.Child = cardGrid;

            card.MouseEnter += (s, e) =>
            {
                if (selectedHero != hero)
                {
                    card.Background = new SolidColorBrush(Color.FromArgb(180, 30, 40, 60));
                }
            };
            card.MouseLeave += (s, e) =>
            {
                if (selectedHero != hero)
                {
                    card.Background = new SolidColorBrush(Color.FromArgb(120, 20, 26, 38));
                }
            };
            card.MouseDown += (s, e) =>
            {
                SelectHero(hero, true);
            };

            return card;
        }

        private ProgressBar CreateStatBar(out TextBlock valText)
        {
            ProgressBar bar = new ProgressBar
            {
                Minimum = 0,
                Maximum = 10,
                Height = 8,
                Foreground = new SolidColorBrush(Color.FromRgb(0, 229, 255)),
                Background = new SolidColorBrush(Color.FromArgb(100, 30, 40, 60)),
                BorderThickness = new Thickness(0)
            };
            valText = new TextBlock
            {
                FontSize = 11,
                FontWeight = FontWeights.Bold,
                Foreground = Brushes.White,
                Margin = new Thickness(6, 0, 0, 0)
            };
            return bar;
        }

        private Grid CreateStatRow(string label, ProgressBar bar, TextBlock valText, int row, int col)
        {
            Grid g = new Grid { Margin = new Thickness(4, 2, 8, 2) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(65) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            TextBlock lbl = new TextBlock
            {
                Text = label,
                FontSize = 10,
                FontWeight = FontWeights.Bold,
                Foreground = Brushes.LightSlateGray,
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(lbl, 0);
            Grid.SetColumn(bar, 1);
            Grid.SetColumn(valText, 2);

            g.Children.Add(lbl);
            g.Children.Add(bar);
            g.Children.Add(valText);

            Grid.SetRow(g, row);
            Grid.SetColumn(g, col);
            return g;
        }

        private void SelectHero(HeroData hero, bool playAudio)
        {
            selectedHero = hero;

            heroNameText.Text = hero.Name.ToUpperInvariant();
            heroNameText.Foreground = new SolidColorBrush(hero.GetColor());
            heroTitleText.Text = hero.Title.ToUpperInvariant();

            barDamage.Value = hero.Damage;
            valDamage.Text = hero.Damage.ToString();
            barMobility.Value = hero.Mobility;
            valMobility.Text = hero.Mobility.ToString();
            barDefense.Value = hero.Defense;
            valDefense.Text = hero.Defense.ToString();
            barControl.Value = hero.Control;
            valControl.Text = hero.Control.ToString();

            // Set signature colors to stat bars
            barDamage.Foreground = new SolidColorBrush(hero.GetColor());
            barMobility.Foreground = new SolidColorBrush(hero.GetColor());
            barDefense.Foreground = new SolidColorBrush(hero.GetColor());
            barControl.Foreground = new SolidColorBrush(hero.GetColor());

            weaponDescText.Text = "✦ Weapon: " + hero.WeaponName + " — " + hero.WeaponDesc;
            skillDescText.Text = "✦ Tactical: " + hero.SkillName + " — " + hero.SkillDesc;
            ultDescText.Text = "✦ Ultimate: " + hero.UltName + " — " + hero.UltDesc;

            string imgPath = System.IO.Path.Combine(assetsDir, hero.ImageFile);
            if (File.Exists(imgPath))
            {
                heroImage.Source = new BitmapImage(new Uri(imgPath, UriKind.Absolute));
            }

            // Update roster cards active border
            foreach (var card in heroCards)
            {
                HeroData h = (HeroData)card.Tag;
                if (h == hero)
                {
                    card.BorderBrush = new SolidColorBrush(hero.GetColor());
                    card.BorderThickness = new Thickness(2);
                    card.Background = new SolidColorBrush(Color.FromArgb(190, 25, 35, 55));
                }
                else
                {
                    card.BorderBrush = new SolidColorBrush(Color.FromArgb(60, 255, 255, 255));
                    card.BorderThickness = new Thickness(1);
                    card.Background = new SolidColorBrush(Color.FromArgb(120, 20, 26, 38));
                }
            }

            statusMessage.Text = "Previewing " + hero.Name + " (" + hero.Role + ")";

            if (playAudio)
            {
                PlaySelectChime();
            }
        }

        private void ApplyHeroChoice(HeroData hero, bool launchGame)
        {
            if (hero == null) return;

            bool ok = SetHeroInEngine(hero);
            if (ok)
            {
                activeHeroStatus.Text = "ACTIVE IN MATCHES: " + hero.Name.ToUpperInvariant();
                statusMessage.Text = "✓ Saved: " + hero.Name + " is now your active Corehunter!";
                statusMessage.Foreground = new SolidColorBrush(Color.FromRgb(0, 230, 118));
                PlayLockInChord();
            }

            if (launchGame)
            {
                string targetMap;
                bool isMatch;
                int modeIdx = modeCombo.SelectedIndex;
                if (modeIdx == 0)
                {
                    targetMap = "/Game/Maps/Assault/Meta_Assault_AI";
                    isMatch = true;
                }
                else if (modeIdx == 1)
                {
                    targetMap = "/Game/Maps/SET_MainMenu/MainMenu";
                    isMatch = false;
                }
                else if (modeIdx == 2)
                {
                    targetMap = "/Game/Maps/SET_Training/ShootingRange/ShootingRange_P";
                    isMatch = true;
                }
                else if (modeIdx == 3)
                {
                    targetMap = "/Game/Maps/SET_Training/BasicTraining/Basic_Training_P";
                    isMatch = true;
                }
                else
                {
                    targetMap = "/Game/Maps/WhiteBoxes/MTRB/TomTest/3Lane_Map";
                    isMatch = true;
                }

                LaunchGameClient(targetMap, isMatch);
            }
        }

        private bool SetHeroInEngine(HeroData hero)
        {
            try
            {
                // 1. Patch BP_GameMode_Siege.uexp (both Slot 0 for Team 1 and Slot 5 for Team 2/AI Match)
                string siegeUexp = System.IO.Path.Combine(rootDir, "GASShooter", "Content", "Gameplay", "Modes", "MTRB", "ModeVariants", "BP_GameMode_Siege.uexp");
                if (File.Exists(siegeUexp))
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
                            if (hb[b] != hero.SiegeBytes[b]) { same = false; break; }
                        }
                        if (!same) otherHeroes.Add(hb);
                    }

                    // Slot 0 (offset 0x182) = Player (Team 1)
                    Array.Copy(hero.SiegeBytes, 0, data, 0x182, 20);
                    // Slots 1 & 2 = Team 1 bots
                    if (otherHeroes.Count > 0) Array.Copy(otherHeroes[0], 0, data, 0x182 + (1 * 20), 20);
                    if (otherHeroes.Count > 1) Array.Copy(otherHeroes[1], 0, data, 0x182 + (2 * 20), 20);
                    // Slots 3 & 4 = Team 2 bots
                    if (otherHeroes.Count > 2) Array.Copy(otherHeroes[2], 0, data, 0x182 + (3 * 20), 20);
                    if (otherHeroes.Count > 3) Array.Copy(otherHeroes[3], 0, data, 0x182 + (4 * 20), 20);
                    // Slot 5 (offset 0x1e6) = Player (Team 2 / AI Match local player)
                    Array.Copy(hero.SiegeBytes, 0, data, 0x182 + (5 * 20), 20);

                    File.WriteAllBytes(siegeUexp, data);
                }

                // 2. Patch DefaultGame.ini
                string defaultGameIni = System.IO.Path.Combine(rootDir, "GASShooter", "Config", "DefaultGame.ini");
                if (File.Exists(defaultGameIni))
                {
                    string[] lines = File.ReadAllLines(defaultGameIni);
                    bool foundData = false;
                    bool foundClass = false;
                    List<string> output = new List<string>();

                    foreach (string line in lines)
                    {
                        if (line.Trim().StartsWith("DefaultPawnData=", StringComparison.OrdinalIgnoreCase))
                        {
                            output.Add("DefaultPawnData=" + hero.Asset);
                            foundData = true;
                        }
                        else if (line.Trim().StartsWith("DefaultPawnClass=", StringComparison.OrdinalIgnoreCase))
                        {
                            output.Add("DefaultPawnClass=" + hero.PawnClass);
                            foundClass = true;
                        }
                        else
                        {
                            output.Add(line);
                        }
                    }

                    if (!foundData) output.Add("DefaultPawnData=" + hero.Asset);
                    if (!foundClass)
                    {
                        output.Add("[/Script/Engine.GameModeBase]");
                        output.Add("DefaultPawnClass=" + hero.PawnClass);
                    }

                    File.WriteAllLines(defaultGameIni, output.ToArray());
                }

                // 2b. Patch BP_GameMode.uexp spectator fix
                string bpGameModeUexp = System.IO.Path.Combine(rootDir, "GASShooter", "Content", "Gameplay", "Modes", "BP_GameMode.uexp");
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

                // 2c. Save persistent SelectedHero.txt
                try
                {
                    string saveDir = System.IO.Path.Combine(rootDir, "GASShooter", "Saved", "SaveGames");
                    Directory.CreateDirectory(saveDir);
                    File.WriteAllText(System.IO.Path.Combine(saveDir, "SelectedHero.txt"), hero.Name + " (" + hero.Title + ")");
                }
                catch { }

                // 3. Patch GASShooterClient-Win64-Test.exe
                string exePath = System.IO.Path.Combine(rootDir, "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe");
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
                            string assetPath = hero.Asset;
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
                    catch { }
                }

                return true;
            }
            catch (Exception ex)
            {
                statusMessage.Text = "Error saving hero: " + ex.Message;
                return false;
            }
        }

        private void LaunchGameClient(string targetMap, bool isMatch)
        {
            if (!File.Exists(gameExe))
            {
                MessageBox.Show("Game executable not found at: " + gameExe, "Error", MessageBoxButton.OK, MessageBoxImage.Error);
                return;
            }

            try
            {
                if (Process.GetProcessesByName("SLiMECORE_Backend").Length == 0)
                {
                    string backendExe = System.IO.Path.Combine(rootDir, "SLiMECORE_Backend.exe");
                    if (!File.Exists(backendExe))
                    {
                        backendExe = System.IO.Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "SLiMECORE_Backend.exe");
                    }
                    if (File.Exists(backendExe))
                    {
                        Process.Start(new ProcessStartInfo
                        {
                            FileName = backendExe,
                            WorkingDirectory = System.IO.Path.GetDirectoryName(backendExe),
                            WindowStyle = ProcessWindowStyle.Hidden,
                            CreateNoWindow = true,
                            UseShellExecute = false
                        });
                        Thread.Sleep(500);
                    }
                }
            }
            catch { }

            string extraArgs = "-windowed -ResX=1920 -ResY=1080 -nosteam";
            string arguments;
            if (isMatch)
            {
                string matchCmds = "CHEAT_SetTeam 0; ResetIgnoreMoveInput; ResetIgnoreLookInput";
                arguments = targetMap + " -game " + extraArgs + " -ExecCmds=\"" + matchCmds + "\"";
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

            try
            {
                Process.Start(gamePsi);
                statusMessage.Text = "🚀 SLiMECORE Launched into " + targetMap;
            }
            catch (Exception ex)
            {
                MessageBox.Show("Failed to launch game: " + ex.Message, "Launch Error", MessageBoxButton.OK, MessageBoxImage.Error);
            }
        }

        private void PlaySelectChime()
        {
            ThreadPool.QueueUserWorkItem((o) =>
            {
                try
                {
                    using (MemoryStream ms = CreateDualChimeWav(1300, 1750, 140))
                    {
                        SoundPlayer player = new SoundPlayer(ms);
                        player.PlaySync();
                    }
                }
                catch { }
            });
        }

        private void PlayLockInChord()
        {
            ThreadPool.QueueUserWorkItem((o) =>
            {
                try
                {
                    using (MemoryStream ms = CreateLockInWav(240))
                    {
                        SoundPlayer player = new SoundPlayer(ms);
                        player.PlaySync();
                    }
                }
                catch { }
            });
        }

        private MemoryStream CreateDualChimeWav(int f1, int f2, int msDuration)
        {
            int sampleRate = 44100;
            int numSamples = (sampleRate * msDuration) / 1000;
            short[] samples = new short[numSamples];
            int half = numSamples / 2;

            for (int i = 0; i < numSamples; i++)
            {
                double t = (double)i / sampleRate;
                double freq = i < half ? f1 : f2;
                double env = Math.Exp(-5.0 * ((double)(i % half) / half));
                double val = Math.Sin(2.0 * Math.PI * freq * t) * env * 14000;
                samples[i] = (short)Math.Max(-32768, Math.Min(32767, val));
            }
            return WritePcmWav(samples, sampleRate);
        }

        private MemoryStream CreateLockInWav(int msDuration)
        {
            int sampleRate = 44100;
            int numSamples = (sampleRate * msDuration) / 1000;
            short[] samples = new short[numSamples];

            for (int i = 0; i < numSamples; i++)
            {
                double t = (double)i / sampleRate;
                double env = Math.Exp(-3.5 * ((double)i / numSamples));
                // Major triad chord: 523Hz (C5), 659Hz (E5), 784Hz (G5), 1046Hz (C6)
                double val = (Math.Sin(2.0 * Math.PI * 523 * t) +
                              Math.Sin(2.0 * Math.PI * 659 * t) +
                              Math.Sin(2.0 * Math.PI * 784 * t) +
                              Math.Sin(2.0 * Math.PI * 1046 * t)) * 0.25 * env * 18000;
                samples[i] = (short)Math.Max(-32768, Math.Min(32767, val));
            }
            return WritePcmWav(samples, sampleRate);
        }

        private MemoryStream WritePcmWav(short[] samples, int sampleRate)
        {
            MemoryStream ms = new MemoryStream();
            BinaryWriter bw = new BinaryWriter(ms);
            bw.Write(new char[] { 'R', 'I', 'F', 'F' });
            bw.Write(36 + samples.Length * 2);
            bw.Write(new char[] { 'W', 'A', 'V', 'E' });
            bw.Write(new char[] { 'f', 'm', 't', ' ' });
            bw.Write(16);
            bw.Write((short)1);
            bw.Write((short)1);
            bw.Write(sampleRate);
            bw.Write(sampleRate * 2);
            bw.Write((short)2);
            bw.Write((short)16);
            bw.Write(new char[] { 'd', 'a', 't', 'a' });
            bw.Write(samples.Length * 2);
            for (int i = 0; i < samples.Length; i++)
            {
                bw.Write(samples[i]);
            }
            ms.Position = 0;
            return ms;
        }
    }
}
