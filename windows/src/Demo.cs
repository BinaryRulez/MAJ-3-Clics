#if DEMO
using System;
using System.Collections.Generic;
using System.Threading;

namespace Maj3Clics
{
    /// <summary>Données fictives pour essayer l'écran sans rien installer.</summary>
    static class Demo
    {
        sealed class Fake : IProvider, IUninstaller
        {
            public string Name { get; set; }
            public List<UpdateItem> Items = new List<UpdateItem>();
            public bool Broken;
            public List<UpdateItem> Scan() { Thread.Sleep(150); if (Broken) throw new InvalidOperationException("pas de connexion"); return Items; }
            public bool CanUninstall(UpdateItem i) => i.Group == "Applications";
            public bool IsShared(UpdateItem i) => false;
            public Result Uninstall(UpdateItem i, Action<string> p)
            {
                p("Désinstallation, suis sa fenêtre si elle s'ouvre"); Thread.Sleep(4000);
                return i.Title.StartsWith("VLC") ? new Result(State.Failed, WingetProvider.ExplainUninstall(0)) : new Result(State.Done, "Désinstallé");
            }
            public Result Install(UpdateItem i, Action<string, int> p)
            {
                for (int k = 0; k <= 100; k += 25) { p("Téléchargement 12 Mo", k); Thread.Sleep(400); }
                if (i.Title.StartsWith("VLC")) return WingetProvider.Explain(unchecked((int)0x8A150103));
                if (i.Title.Contains("GTX")) return new Result(State.NeedsReboot, "Installé, redémarrage nécessaire");
                return new Result(State.Done, "À jour");
            }
        }

        static readonly HashSet<string> Off = new HashSet<string> { "wuauserv", "WaaSMedicSvc", "policies", "hosts" };

        public static List<UpdatePart> Parts()
        {
            Thread.Sleep(300);
            var list = new List<UpdatePart>();
            Action<string, string, string, string, string, bool> add = (section, id, title, good, bad, blockable) => list.Add(new UpdatePart
            {
                Section = section, Id = id, Title = title, Detail = Off.Contains(id) ? bad : good, Blockable = blockable,
                Health = Off.Contains(id) ? Health.Blocked : Health.Good, Restorable = Off.Contains(id)
            });
            add("Services de mise à jour", "wuauserv", "Windows Update", "En marche", "Désactivé · Verrouillé", true);
            add("Services de mise à jour", "UsoSvc", "Orchestrateur des mises à jour", "En marche", "Désactivé", true);
            add("Services de mise à jour", "WaaSMedicSvc", "Réparateur de Windows Update", "Prêt, démarre à la demande", "Désactivé", true);
            add("Réglages et tâches", "policies", "Stratégies de Windows", "Aucun réglage bloquant", "NoAutoUpdate, DisableWindowsUpdateAccess", true);
            add("Réglages et tâches", "tasks", "Tâches planifiées", "Actives", "Désactivées : 2", true);
            add("Fichiers et réseau", "hosts", "Fichier hosts", "Aucune adresse de Microsoft bloquée", "Adresses de Microsoft bloquées : 2", false);
            add("Services partagés avec Windows (jamais bloqués ici)", "BITS", "Transfert en arrière-plan (BITS)", "En marche", "Désactivé", false);
            list.Add(new UpdatePart { Section = "Conditions", Id = "disk", Title = "Espace disque libre", Detail = "7 Go, les grosses mises à jour en demandent au moins 10", Health = Health.Warning });
            return list;
        }

        public static void Change(bool enable, string[] ids)
        {
            foreach (var p in Parts())
                if (ids == null || Array.IndexOf(ids, p.Id) >= 0)
                    if (enable) Off.Remove(p.Id); else if (p.Blockable) Off.Add(p.Id);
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
            win.Items.Add(new UpdateItem { Group = "Windows", Title = "Mise à jour cumulative pour Windows 10 Version 22H2 pour les systèmes x64, avec les correctifs de sécurité du mois et la pile de maintenance (exemple)", Note = "Windows Update" });
            return new IProvider[] { apps, drv, win, new Fake { Name = "Microsoft Store", Broken = true } };
        }
    }
}
#endif
