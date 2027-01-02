using System;
using System.Linq;
using Maj3Clics;
static class T
{
    static int bad, n;
    static void Eq(object want, object got, string what) { n++; if (!Equals(want, got)) { bad++; Console.WriteLine("ECHEC " + what + " : attendu " + want + ", obtenu " + got); } }
    static int Main(string[] args)
    {
        // « uninstall <id> » : vraie désinstallation, puis même contrôle sans droits administrateur.
        if (args.Length == 2 && args[0] == "uninstall")
        {
            var app = new UpdateItem { Title = args[1], Tag = args[1] };
            var res = new WingetProvider().Uninstall(app, Console.WriteLine);
            Console.WriteLine(res.State + " : " + res.Message);
            Eq(State.Done, res.State, "desinstallation");
            Eq(unchecked((int)0x8A150014), AsUser.Run("winget.exe list --id " + args[1] + " --exact --source winget --accept-source-agreements --disable-interactivity", 3), "code rendu sans droits administrateur");
            return bad;
        }
        var fr = "   - \r   \\ \rNom                 ID                   Version   Disponible\r\n" +
                 "--------------------------------------------------------------\r\n" +
                 "Google Chrome       Google.Chrome        142.0.1   143.0.2\r\n" +
                 "微信 app            Tencent.WeChat       3.9       4.0\r\n" +
                 "Microsoft Visual C… Microsoft.VCRedist.… < 14.40   14.44.35211.0\r\n" +
                 "3 mises à niveau disponibles.\r\n\r\n" +
                 "Les packages suivants ont une mise à niveau disponible, mais nécessitent un ciblage explicite pour la mise à niveau :\r\n" +
                 "Nom     ID              Version Disponible Source\r\n" +
                 "-------------------------------------------------\r\n" +
                 "Discord Discord.Discord 1.0.1   1.0.9      winget\r\n";
        var r = WingetTable.Parse(fr);
        Eq(4, r.Count, "lignes winget");
        if (r.Count == 4)
        {
            Eq("Google.Chrome", r[0].Id, "id"); Eq("143.0.2", r[0].Available, "dispo"); Eq("142.0.1", r[0].Version, "version");
            Eq("Tencent.WeChat", r[1].Id, "caracteres larges"); Eq("微信 app", r[1].Name, "nom large");
            Eq("Microsoft.VCRedist.…", r[2].Id, "id coupe"); Eq("< 14.40", r[2].Version, "version inconnue");
            Eq(true, r[3].Explicit, "explicite"); Eq("1.0.9", r[3].Available, "source"); Eq(false, r[0].Explicit, "non explicite");
        }
        Eq(0, WingetTable.Parse("Aucune mise à niveau disponible.\r\n").Count, "vide");
        Eq(State.NeedsReboot, WingetProvider.Explain(unchecked((int)0x8A150109)).State, "reboot winget");

        var wg = new WingetProvider();
        Eq(true, wg.CanUninstall(new UpdateItem { Tag = "VideoLAN.VLC" }), "desinstallable"); Eq(false, wg.CanUninstall(new UpdateItem()), "sans identifiant");
        Eq(false, wg.CanUninstall(new UpdateItem { Tag = "Microsoft.AppInstaller" }), "winget reste"); Eq(false, wg.CanUninstall(new UpdateItem { Tag = "a & b" }), "identifiant dangereux");
        Eq(true, WingetProvider.IsSharedId("Microsoft.VCRedist.2015+.x64"), "visual c++"); Eq(true, WingetProvider.IsSharedId("Microsoft.DotNet.DesktopRuntime.8"), ".net"); Eq(false, WingetProvider.IsSharedId("Google.Chrome"), "pas partage");

        var clean1 = Report.Clean("12:00:00  Commande\r\n   - \r\n  ██▒▒ 1 MB / 9 MB\r\nc:\\users\\ben\\x.exe a échoué : 1603\r\n", @"C:\Users\Ben");
        Eq("12:00:00  Commande" + Environment.NewLine + @"%USERPROFILE%\x.exe a échoué : 1603", clean1, "detail nettoye");
        Eq(true, Report.Clean(new string('a', 30000) + "fin", "").EndsWith("fin"), "detail garde la fin");
        var rep = Report.Build("Mise à jour", new UpdateItem { Title = "VLC", Tag = "VideoLAN.VLC", Current = "1", Available = "2" }, "Échec winget 0x1", "x");
        Eq(true, rep.Contains("VideoLAN.VLC") && rep.Contains("Version proposée : 2") && rep.Contains("Échec winget 0x1"), "detail complet");

        Eq("621.47", NvidiaProvider.PublicVersion("32.0.16.2147"), "version nvidia");
        Eq("595.79", NvidiaProvider.PublicVersion("32.0.15.9579"), "version nvidia 2");
        Eq(true, NvidiaProvider.IsNewer("621.47", "595.79"), "plus recent"); Eq(false, NvidiaProvider.IsNewer("621.47", "621.47"), "egal");
        var series = "<LookupValueSearch><LookupValues><LookupValue ParentID=\"1\"><Name>GeForce 16 Series</Name><Value>112</Value></LookupValue><LookupValue ParentID=\"1\"><Name>GeForce GTX 16 Series (Notebooks)</Name><Value>115</Value></LookupValue></LookupValues></LookupValueSearch>";
        var prods = "<LookupValueSearch><LookupValues><LookupValue ParentID=\"112\"><Name>GeForce GTX 1650</Name><Value>897</Value></LookupValue><LookupValue ParentID=\"115\"><Name>GeForce GTX 1650</Name><Value>898</Value></LookupValue><LookupValue ParentID=\"115\"><Name>GeForce GTX 1650 Ti</Name><Value>921</Value></LookupValue></LookupValues></LookupValueSearch>";
        Eq("898", NvidiaProvider.FindProduct(series, prods, "NVIDIA GeForce GTX 1650", true), "portable");
        Eq("897", NvidiaProvider.FindProduct(series, prods, "NVIDIA GeForce GTX 1650", false), "fixe");
        Eq(null, NvidiaProvider.FindProduct(series, prods, "NVIDIA GeForce GTX 9999", true), "inconnue");
        var json = "{\"Success\":\"1\",\"IDS\":[{\"downloadInfo\":{\"Version\":\"622.10\",\"DownloadURL\":\"https://us.download.nvidia.com/s.exe\",\"IsCRD\":\"1\"}},{\"downloadInfo\":{\"Version\":\"621.47\",\"DownloadURL\":\"https://us.download.nvidia.com/a.exe\",\"IsCRD\":\"0\"}},{\"downloadInfo\":{\"Version\":\"610.74\",\"DownloadURL\":\"https://us.download.nvidia.com/b.exe\",\"IsCRD\":\"0\"}}]}";
        Eq("621.47", NvidiaProvider.ParseLatest(json).Item1, "json"); Eq(null, NvidiaProvider.ParseLatest("{\"Success\":\"0\"}"), "json vide");

        Eq(true, Web.HostAllowed(new Uri("https://us.download.nvidia.com/x"), "nvidia.com"), "hote");
        Eq(false, Web.HostAllowed(new Uri("https://evilnvidia.com/x"), "nvidia.com"), "faux hote");
        Eq(false, Web.HostAllowed(new Uri("http://us.download.nvidia.com/x"), "nvidia.com"), "http");
        Eq(true, Signature.IsPublisher("CN=NVIDIA Corporation\r\nO=NVIDIA Corporation\r\nC=US", "NVIDIA Corporation"), "editeur");
        Eq(false, Signature.IsPublisher("CN=x\r\nO=Fake O=NVIDIA Corporation", "NVIDIA Corporation"), "faux editeur");

        Eq(true, WindowsUpdateProvider.IsFirmware("Acer Inc. - Firmware - 1.33", ""), "bios"); Eq(true, WindowsUpdateProvider.IsFirmware("Acer 1.33", "Firmware"), "bios classe");
        Eq(false, WindowsUpdateProvider.IsFirmware("Intel - net - 22.1", "Net"), "pas bios");
        Eq(true, WindowsUpdateProvider.IsFeatureUpgrade("Windows 11, version 25H2", false), "win11");
        Eq(false, WindowsUpdateProvider.IsFeatureUpgrade("Mise à jour cumulative pour Windows 10 Version 22H2 (KB1)", false), "cumulative");
        const string osk = "windows-10-22h2-64";
        Func<string, string, string, string, string, string> soft = (kind, ver, val, url, os) => "{\"IsBeta\":false,\"IntelSystemOnly\":false,\"BoardNumbers\":[],\"ModelNumbers\":[],\"Files\":[{\"Url\":\"" + url + "\",\"Hash\":\"ab\",\"OperatingSystems\":[\"" + os + "\"]}],\"Components\":[{\"Category\":\"" + kind + "\",\"Version\":\"" + ver + "\",\"DetectionValues\":[\"" + val + "\"]}]}";
        var feed = "[" + string.Join(",", soft("Graphics", "31.0.101.2115", "VEN_8086\\u0026DEV_3E9B", "old", osk), soft("Graphics", "31.0.101.2145", "VEN_8086\\u0026DEV_3E9B", "gfx", osk),
            soft("Wireless", "24.20.2.1", "VEN_8086\\u0026DEV_2723\\u0026SUBSYS_*8086", "wifi", osk), soft("Bluetooth", "24.10.0.4", "VID_8087\\u0026PID_0029", "bt", osk), soft("Wireless", "99.0.0.1", "VEN_8086\\u0026DEV_2723", "w11", "windows-11-25h2-64")) + "]";
        var dev = new System.Collections.Generic.List<Device> { new Device { Id = @"PCI\VEN_8086&DEV_3E9B&SUBSYS_13331025&REV_00\3&11583659&0&10", Version = "31.0.101.2146" },
            new Device { Id = @"PCI\VEN_8086&DEV_2723&SUBSYS_00848086&REV_1A\4&19B2571D&0&00EE", Version = "22.10.0.7" }, new Device { Id = @"USB\VID_8087&PID_0029\5&1E5150F2&0&14", Version = "21.90.2.1" } };
        var off = IntelProvider.Match(feed, dev, osk);
        Eq(3, off.Count, "offres intel"); Eq("gfx", off[0].Url, "graphique la plus haute"); Eq("wifi", off[1].Url, "wifi avec etoile"); Eq("bt", off[2].Url, "bluetooth");
        Eq(false, IntelProvider.IsNewer(off[0].Version, dev[0].Version), "pas de retour en arriere"); Eq(true, IntelProvider.IsNewer(off[1].Version, dev[1].Version), "wifi plus recent");
        Eq(true, IntelProvider.NeedsWindow(off[2]), "bluetooth avec fenetre"); Eq(false, IntelProvider.NeedsWindow(off[1]), "wifi silencieux");
        Eq(false, IntelProvider.Matches(@"PCI\VEN_8086&DEV_2723&SUBSYS_00841234&REV_1A\8086", "VEN_8086&DEV_2723&SUBSYS_*8086"), "etoile limitee au bloc");
        Eq(new Version(3, 2, 0), Updater.ParseVersion("https://github.com/BinaryRulez/MAJ-3-Clics/releases/tag/v3.2.0"), "version github");
        Eq(null, Updater.ParseVersion("https://github.com/BinaryRulez/MAJ-3-Clics/releases"), "aucune version"); Eq(null, Updater.ParseVersion(null), "pas d'adresse");
        Eq("abc", Updater.ParseHash("def  install.ps1\r\nabc  MAJ-3-Clics.exe\r\n"), "empreinte"); Eq(null, Updater.ParseHash("abc  autre.exe\n"), "empreinte absente");
        Eq("", UpdateLock.ShowPage("hide:windowsupdate"), "page seule"); Eq("hide:about;sound", UpdateLock.ShowPage("hide:about;windowsupdate-action;sound"), "page parmi d'autres");
        Eq(null, UpdateLock.ShowPage("hide:about"), "autre page"); Eq(null, UpdateLock.ShowPage("showonly:about"), "showonly"); Eq(null, UpdateLock.ShowPage(null), "pas de page");
        Eq("D:(A;;CCLC;;;SY)S:(AU;FA;WD;;;WD)", UpdateLock.StripDeny("D:(D;;GA;;;SY)(A;;CCLC;;;SY)S:(AU;FA;WD;;;WD)"), "interdiction"); Eq(null, UpdateLock.StripDeny("D:(A;;CCLC;;;SY)"), "pas d'interdiction");
        Eq("D:AI(D;;RP;;;SY)(A;;CCLC;;;SY)S:(AU;FA;WD;;;WD)", UpdateLock.AddDeny("D:AI(A;;CCLC;;;SY)S:(AU;FA;WD;;;WD)", "(D;;RP;;;SY)"), "verrou de service");
        var hosts = "# 0.0.0.0 windowsupdate.com\r\n127.0.0.1 localhost\r\n0.0.0.0 fe2.update.microsoft.com\r\n\t::1  dl.delivery.mp.microsoft.com # x\r\n0.0.0.0 notwindowsupdate.community\r\n0.0.0.0 pub.example";
        var clean = UpdateLock.CleanHosts(hosts, out int cut);
        Eq(2, cut, "lignes hosts"); Eq(true, clean.Contains("\n# MAJ 3 Clics : 0.0.0.0 fe2."), "hosts commente"); Eq(true, clean.Contains("\r\n127.0.0.1 localhost\r\n"), "hosts garde"); UpdateLock.CleanHosts(clean, out cut); Eq(0, cut, "hosts deja propre");
        const string wu = @"Software\Policies\Microsoft\Windows\WindowsUpdate";
        Func<string, string, int, byte[]> pol = (key, name, val) =>
        {
            Func<string, byte[]> u = System.Text.Encoding.Unicode.GetBytes;
            return u("[" + key + "\0;" + name + "\0;").Concat(BitConverter.GetBytes(4)).Concat(u(";")).Concat(BitConverter.GetBytes(4)).Concat(u(";")).Concat(BitConverter.GetBytes(val)).Concat(u("]")).ToArray();
        };
        var head = new byte[] { 0x50, 0x52, 0x65, 0x67, 1, 0, 0, 0 };
        byte[] keep = pol(@"Software\Policies\Autre", "NoAutoUpdate", 1), three = pol(wu + @"\AU", "AUOptions", 4);
        var file = head.Concat(keep).Concat(pol(wu + @"\AU", "NoAutoUpdate", 1)).Concat(three).Concat(pol(wu, "DisableWindowsUpdateAccess", 1)).ToArray();
        var filtered = UpdateLock.PolicyFileFilter(file, UpdateLock.IsBlockingPolicy, out cut);
        Eq(2, cut, "strategies retirees"); Eq(true, filtered.SequenceEqual(head.Concat(keep).Concat(three)), "strategies gardees");
        Eq(null, UpdateLock.PolicyFileFilter(file.Take(file.Length - 3).ToArray(), UpdateLock.IsBlockingPolicy, out cut), "fichier coupe");
        Eq(true, UpdateLock.IsBlockingPolicy(@"SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU", "AUOptions", 2), "prevenir seulement"); Eq(false, UpdateLock.IsBlockingPolicy(@"SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate", "WUServer", ""), "serveur vide");
        Console.WriteLine((n - bad) + "/" + n + " tests OK"); return bad;
    }
}
