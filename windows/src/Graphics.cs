using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Management;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Xml.Linq;
using Microsoft.Win32;

namespace Maj3Clics
{
    public sealed class Gpu { public string Name, Driver; }

    public static class Hardware
    {
        public static List<Gpu> Gpus()
        {
            var list = new List<Gpu>();
            using (var s = new ManagementObjectSearcher("SELECT Name, DriverVersion FROM Win32_VideoController"))
                foreach (ManagementObject o in s.Get())
                    using (o) list.Add(new Gpu { Name = o["Name"] as string ?? "", Driver = o["DriverVersion"] as string ?? "" });
            return list;
        }

        public static bool IsLaptop()
        {
            var laptop = new HashSet<ushort> { 8, 9, 10, 14, 30, 31, 32 };
            using (var s = new ManagementObjectSearcher("SELECT ChassisTypes FROM Win32_SystemEnclosure"))
                foreach (ManagementObject o in s.Get())
                    using (o)
                        if (o["ChassisTypes"] is ushort[] t && t.Any(laptop.Contains)) return true;
            return false;
        }

        public static int WindowsBuild() =>
            int.TryParse(Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion", "CurrentBuildNumber", "0") as string, out var b) ? b : 0;
    }

    /// <summary>Pilote GeForce, demandé directement au service de NVIDIA.</summary>
    public sealed class NvidiaProvider : IProvider
    {
        public string Name => "Pilote NVIDIA";
        /// <summary>Vrai quand NVIDIA a répondu : Windows Update n'a alors plus à proposer le sien.</summary>
        public bool Answered { get; private set; }

        const string Lookup = "https://www.nvidia.com/Download/API/lookupValueSearch.aspx?TypeID=";
        const string Service = "https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup";

        public List<UpdateItem> Scan()
        {
            Answered = false;
            var items = new List<UpdateItem>();
            var gpu = Hardware.Gpus().FirstOrDefault(g => g.Name.IndexOf("NVIDIA", StringComparison.OrdinalIgnoreCase) >= 0);
            if (gpu == null) return items;

            var product = FindProduct(Web.GetString(Lookup + "2"), Web.GetString(Lookup + "3"), gpu.Name, Hardware.IsLaptop());
            if (product == null) throw new InvalidOperationException("carte « " + gpu.Name + " » inconnue du service NVIDIA.");
            var os = Hardware.WindowsBuild() >= 22000 ? "135" : "57";
            var json = Web.GetString(Service + "&pfid=" + product + "&osID=" + os + "&dch=1&numberOfResults=10&languageCode=1033");
            var latest = ParseLatest(json);
            if (latest == null) throw new InvalidOperationException("NVIDIA n'a rendu aucun pilote.");
            Answered = true;

            var current = PublicVersion(gpu.Driver);
            if (IsNewer(latest.Item1, current))
                items.Add(new UpdateItem
                {
                    Group = "Pilotes", Title = gpu.Name, Current = current, Available = latest.Item1,
                    Note = "nvidia.com", Tag = latest.Item2
                });
            return items;
        }

        /// <summary>32.0.16.2147 (Windows) devient 621.47 (NVIDIA).</summary>
        public static string PublicVersion(string windows)
        {
            var digits = Regex.Replace(windows ?? "", @"\D", "");
            if (digits.Length < 5) return "";
            var d = digits.Substring(digits.Length - 5);
            return d.Substring(0, 3) + "." + d.Substring(3);
        }

        public static bool IsNewer(string latest, string current) =>
            Version.TryParse(latest, out var l) && (!Version.TryParse(current, out var c) || l > c);

        /// <summary>Le même nom existe en fixe et en portable : la série (parent) les départage.</summary>
        public static string FindProduct(string seriesXml, string productsXml, string gpuName, bool laptop)
        {
            Func<string, string> norm = s => Regex.Replace(Regex.Replace(s, @"\b(NVIDIA|Laptop GPU|with Max-Q Design)\b", "", RegexOptions.IgnoreCase), @"\s+", " ").Trim();
            var notebook = new HashSet<string>(XDocument.Parse(seriesXml).Descendants("LookupValue")
                .Where(v => ((string)v.Element("Name") ?? "").IndexOf("Notebook", StringComparison.OrdinalIgnoreCase) >= 0)
                .Select(v => (string)v.Element("Value")));
            var hits = XDocument.Parse(productsXml).Descendants("LookupValue")
                .Where(v => norm((string)v.Element("Name") ?? "").Equals(norm(gpuName), StringComparison.OrdinalIgnoreCase)).ToList();
            var best = hits.FirstOrDefault(v => notebook.Contains((string)v.Attribute("ParentID") ?? "") == laptop);
            return (string)best?.Element("Value");
        }

        /// <summary>Version et adresse du dernier pilote « Game Ready » (pas « Studio »).</summary>
        public static Tuple<string, string> ParseLatest(string json)
        {
            var root = new JavaScriptSerializer { MaxJsonLength = 20000000 }.DeserializeObject(json) as Dictionary<string, object>;
            if (root == null || !root.TryGetValue("IDS", out var ids) || !(ids is IEnumerable list)) return null;
            return list.OfType<Dictionary<string, object>>()
                .Select(d => d.TryGetValue("downloadInfo", out var i) ? i as Dictionary<string, object> : null)
                .Where(i => i != null && i.ContainsKey("Version") && i.ContainsKey("DownloadURL"))
                .Where(i => !i.TryGetValue("IsCRD", out var crd) || Convert.ToString(crd) != "1")
                .Select(i => Tuple.Create(Convert.ToString(i["Version"]), Convert.ToString(i["DownloadURL"])))
                .Where(t => Version.TryParse(t.Item1, out _))
                .OrderByDescending(t => Version.Parse(t.Item1)).FirstOrDefault();
        }

        public Result Install(UpdateItem item, Action<string, int> progress)
        {
            var file = Web.Download((string)item.Tag, "nvidia.com", progress);
            Signature.Require(file, "NVIDIA Corporation");
            progress("Installation, l'écran peut clignoter", -1);
            var r = Runner.Run(file, "-s -noreboot", 40, capture: false);
            Web.Cleanup(file);
            var now = Hardware.Gpus().FirstOrDefault(g => g.Name == item.Title);
            // Le code de sortie seul ne suffit pas : on relit la version réellement active.
            bool active = now != null && PublicVersion(now.Driver) == item.Available;
            // Vu sur l'Acer : NVIDIA peut rendre « accès refusé » alors que le pilote est bien installé.
            if (active && r.ExitCode != 0) Log.Write("Pilote actif malgré le code " + r.ExitCode.ToString("X8"));
            if (active) return new Result(r.ExitCode == 1 ? State.NeedsReboot : State.Done, r.ExitCode == 1 ? "Installé, redémarrage nécessaire" : "À jour");
            if (r.ExitCode == 0 || r.ExitCode == 1) return new Result(State.NeedsReboot, "Installé, redémarrage nécessaire");
            return new Result(State.Failed, "Échec NVIDIA (code 0x" + r.ExitCode.ToString("X8") + ")");
        }
    }
}
