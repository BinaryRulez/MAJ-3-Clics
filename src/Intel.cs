using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Management;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace Maj3Clics
{
    public sealed class Device { public string Id, Name, Version; }

    public sealed class IntelOffer
    {
        public Device Device;
        public string Kind, Version, Url, Sha1;
    }

    /// <summary>
    /// Pilotes Intel graphique, Wi-Fi et Bluetooth, d'après la liste que lit l'assistant officiel d'Intel.
    /// Cette liste n'est pas documentée : si elle change, la recherche le signale au lieu de deviner.
    /// </summary>
    public sealed class IntelProvider : IProvider
    {
        public string Name => "Pilotes Intel";
        /// <summary>Vrai si la liste Intel couvre la puce graphique de ce PC.</summary>
        public bool Answered { get; private set; }
        const string Feed = "https://dsadata.intel.com/data/en";
        /// <summary>Première version dont Intel documente l'installation silencieuse du Bluetooth.</summary>
        static readonly Version QuietBluetooth = new Version(24, 50);

        public List<UpdateItem> Scan()
        {
            Answered = false;
            var devices = Devices();
            if (devices.Count == 0) return new List<UpdateItem>();
            string json;
            using (var zip = new ZipArchive(new MemoryStream(Web.GetBytes(Feed))))
            {
                var entry = zip.Entries.FirstOrDefault(e => e.Name == "software-configurations.json");
                if (entry == null) throw new InvalidOperationException("La liste d'Intel a changé de forme.");
                using (var r = new StreamReader(entry.Open())) json = r.ReadToEnd();
            }
            var offers = Match(json, devices, OsKey());
            Answered = offers.Any(o => o.Kind == "Graphics");
            foreach (var o in offers) Log.Write("Intel : " + o.Device.Name + ", installé " + o.Device.Version + ", proposé " + o.Version);
            return offers.Where(o => IsNewer(o.Version, o.Device.Version)).Select(Item).ToList();
        }

        static UpdateItem Item(IntelOffer o)
        {
            bool window = NeedsWindow(o);
            return new UpdateItem
            {
                Group = "Pilotes", Title = o.Device.Name, Current = o.Device.Version, Available = o.Version, Tag = o,
                Selected = !window, Note = window ? "ouvre l'installeur Intel" : "intel.com",
                Order = o.Kind == "Wireless" ? 2 : o.Kind == "Bluetooth" ? 3 : 0
            };
        }

        public static bool NeedsWindow(IntelOffer o) => o.Kind == "Bluetooth" && Version.Parse(o.Version) < QuietBluetooth;

        public static bool IsNewer(string offered, string installed) =>
            Version.TryParse(offered, out var o) && Version.TryParse(installed, out var i) && o > i;

        static List<Device> Devices()
        {
            var list = new List<Device>();
            using (var s = new ManagementObjectSearcher("SELECT DeviceID, DeviceName, DriverVersion FROM Win32_PnPSignedDriver WHERE DeviceID LIKE '%VEN_8086%' OR DeviceID LIKE '%VID_8087%'"))
                foreach (ManagementObject o in s.Get())
                    using (o) if (o["DriverVersion"] is string v && v.Length > 0) list.Add(new Device { Id = (string)o["DeviceID"], Name = o["DeviceName"] as string ?? "Pilote Intel", Version = v });
            return list;
        }

        static string OsKey()
        {
            var release = Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion", "DisplayVersion", "") as string ?? "";
            return "windows-" + (Hardware.WindowsBuild() >= 22000 ? "11" : "10") + "-" + release.ToLowerInvariant() + "-64";
        }

        /// <summary>« VEN_8086&amp;DEV_2723&amp;SUBSYS_*8086 » : l'étoile remplace n'importe quels caractères du même bloc.</summary>
        public static bool Matches(string deviceId, string pattern) =>
            Regex.IsMatch(deviceId, Regex.Escape(pattern).Replace("\\*", @"[^&\\]*"), RegexOptions.IgnoreCase);

        /// <summary>La version la plus haute pour chaque matériel présent et ce Windows.</summary>
        public static List<IntelOffer> Match(string json, List<Device> devices, string os)
        {
            var best = new Dictionary<string, IntelOffer>();
            var root = new JavaScriptSerializer { MaxJsonLength = 60000000 }.DeserializeObject(json) as IEnumerable;
            if (root == null) throw new InvalidOperationException("La liste d'Intel a changé de forme.");
            foreach (var soft in root.OfType<Dictionary<string, object>>())
            {
                if (True(soft, "IsBeta") || True(soft, "IntelSystemOnly") || List(soft, "BoardNumbers").Any() || List(soft, "ModelNumbers").Any()) continue;
                var file = List(soft, "Files").OfType<Dictionary<string, object>>()
                    .FirstOrDefault(f => List(f, "OperatingSystems").OfType<string>().Contains(os, StringComparer.OrdinalIgnoreCase));
                if (file == null) continue;
                foreach (var c in List(soft, "Components").OfType<Dictionary<string, object>>())
                {
                    string kind = Text(c, "Category"), version = Text(c, "Version");
                    if ((kind != "Graphics" && kind != "Wireless" && kind != "Bluetooth") || !Version.TryParse(version, out var v)) continue;
                    var patterns = List(c, "DetectionValues").OfType<string>().Where(p => p.Length > 0).ToList();
                    foreach (var d in devices.Where(d => patterns.Any(p => Matches(d.Id, p))))
                        if (!best.TryGetValue(d.Id, out var old) || v > Version.Parse(old.Version))
                            best[d.Id] = new IntelOffer { Device = d, Kind = kind, Version = version, Url = Text(file, "Url"), Sha1 = Text(file, "Hash") };
                }
            }
            return best.Values.ToList();
        }

        static bool True(Dictionary<string, object> d, string k) => d.TryGetValue(k, out var v) && v is bool b && b;
        static string Text(Dictionary<string, object> d, string k) => d.TryGetValue(k, out var v) ? v as string ?? "" : "";
        static IEnumerable<object> List(Dictionary<string, object> d, string k) => d.TryGetValue(k, out var v) && v is object[] a ? a : new object[0];

        public Result Install(UpdateItem item, Action<string, int> progress)
        {
            var o = (IntelOffer)item.Tag;
            var file = Web.Download(o.Url, "intel.com", progress);
            using (var sha = SHA1.Create()) using (var s = File.OpenRead(file))
                if (!BitConverter.ToString(sha.ComputeHash(s)).Replace("-", "").Equals(o.Sha1, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("Fichier différent de celui annoncé par Intel, refusé.");
            Signature.Require(file, "Intel Corporation");

            bool window = NeedsWindow(o);
            progress(window ? "Suis la fenêtre d'Intel" : o.Kind == "Wireless" ? "Installation, le Wi-Fi peut couper un instant" : "Installation, l'écran peut clignoter", -1);
            var args = window ? "" : o.Kind == "Graphics" ? "-s" : o.Kind == "Wireless" ? "-q -s" : "/quiet /norestart";
            var r = Runner.Run(file, args, 40, capture: false);
            Web.Cleanup(file);

            // Les codes d'Intel varient (1000 pour un succès graphique) : seule la version active compte.
            var now = Devices().FirstOrDefault(d => d.Id == o.Device.Id);
            bool restart = r.ExitCode == 1000 || r.ExitCode == 3010 || r.ExitCode == 1641;
            if (now != null && !IsNewer(o.Version, now.Version)) return new Result(restart ? State.NeedsReboot : State.Done, restart ? "Installé, redémarrage nécessaire" : "À jour");
            if (now != null && IsNewer(now.Version, o.Device.Version)) return new Result(State.Done, "Installé en " + now.Version);
            if (restart) return new Result(State.NeedsReboot, "À confirmer après redémarrage");
            return new Result(State.Failed, "Version inchangée (code Intel " + r.ExitCode + ")");
        }
    }
}
