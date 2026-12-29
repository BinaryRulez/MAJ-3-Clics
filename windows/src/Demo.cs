#if DEMO
using System;
using System.Collections.Generic;
using System.Threading;

namespace Maj3Clics
{
    /// <summary>Données fictives pour essayer l'écran sans rien installer.</summary>
    static class Demo
    {
        sealed class Fake : IProvider
        {
            public string Name { get; set; }
            public List<UpdateItem> Items = new List<UpdateItem>();
            public bool Broken;
            public List<UpdateItem> Scan() { Thread.Sleep(150); if (Broken) throw new InvalidOperationException("pas de connexion"); return Items; }
            public Result Install(UpdateItem i, Action<string, int> p)
            {
                for (int k = 0; k <= 100; k += 25) { p("Téléchargement 12 Mo", k); Thread.Sleep(60); }
                if (i.Title.StartsWith("VLC")) return WingetProvider.Explain(unchecked((int)0x8A150103));
                if (i.Title.Contains("GTX")) return new Result(State.NeedsReboot, "Installé, redémarrage nécessaire");
                return new Result(State.Done, "À jour");
            }
        }

        /// <summary>0 : actif ; 1 : bloqué par autre chose ; 2 : désactivé ici.</summary>
        public static int UpdateState = 1;

        public static List<Blocker> Blockers()
        {
            var list = new List<Blocker>();
            if (UpdateState > 0)
            {
                list.Add(new Blocker("Service Windows Update", "Désactivé"));
                list.Add(new Blocker("Service Réparateur de Windows Update", "Désactivé"));
                list.Add(new Blocker("Stratégies de Windows", "NoAutoUpdate"));
                list.Add(new Blocker("Tâches planifiées", "2 désactivées"));
            }
            return list;
        }

        public static IEnumerable<IProvider> Providers()
        {
            var apps = new Fake { Name = "Applications" };
            apps.Items.Add(new UpdateItem { Group = "Applications", Title = "Google Chrome", Current = "142.0.1", Available = "143.0.2", Note = "winget" });
            apps.Items.Add(new UpdateItem { Group = "Applications", Title = "VLC media player", Current = "3.0.20", Available = "3.0.21", Note = "winget" });
            var drv = new Fake { Name = "Pilotes" };
            drv.Items.Add(new UpdateItem { Group = "Pilotes", Title = "NVIDIA GeForce GTX 1650", Current = "595.79", Available = "621.47", Note = "nvidia.com" });
            drv.Items.Add(new UpdateItem { Group = "Pilotes", Title = "Intel(R) UHD Graphics 630", Current = "31.0.101.2145", Available = "31.0.101.2146", Note = "intel.com" });
            drv.Items.Add(new UpdateItem { Group = "Pilotes", Title = "Insyde Software - Firmware - 5.34.1.33", Firmware = true, Selected = false, Note = "BIOS : à activer toi-même" });
            var win = new Fake { Name = "Windows" };
            win.Items.Add(new UpdateItem { Group = "Windows", Title = "Mise à jour cumulative pour Windows 10 Version 22H2 (exemple)", Note = "Windows Update" });
            return new IProvider[] { apps, drv, win, new Fake { Name = "Microsoft Store", Broken = true } };
        }
    }
}
#endif
