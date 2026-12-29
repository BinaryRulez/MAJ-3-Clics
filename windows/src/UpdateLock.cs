using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32;

namespace Maj3Clics
{
    /// <summary>Une chose qui empêche Windows Update de marcher.</summary>
    public sealed class Blocker
    {
        public readonly string Title, Detail;
        public Blocker(string title, string detail) { Title = title; Detail = detail; }
    }

    /// <summary>
    /// Trouve ce qui bloque Windows Update, l'enlève, ou bloque Windows Update proprement.
    /// Les outils et astuces connus touchent aux services, aux stratégies, aux tâches, aux fichiers, au fichier hosts et au pare-feu.
    /// Les réparations passent par une tâche temporaire lancée par le compte SYSTEM : certaines tâches et clés sont fermées aux administrateurs.
    /// </summary>
    public static class UpdateLock
    {
        sealed class Service
        {
            public string Name, Title, Start, Dll, Group;
            /// <summary>Arrêté par « Tout désactiver ». Les autres servent aussi au reste de Windows.</summary>
            public bool Ours;
            /// <summary>Absent de certaines éditions de Windows.</summary>
            public bool Optional;
            public string Key => @"SYSTEM\CurrentControlSet\Services\" + Name;
        }

        static readonly Service[] Services =
        {
            new Service { Name = "wuauserv", Title = "Windows Update", Start = "demand", Dll = "wuaueng.dll", Group = "netsvcs", Ours = true },
            new Service { Name = "UsoSvc", Title = "Orchestrateur des mises à jour", Start = "delayed-auto", Dll = "usosvc.dll", Group = "netsvcs", Ours = true, Optional = true },
            new Service { Name = "WaaSMedicSvc", Title = "Réparateur de Windows Update", Start = "demand", Dll = "WaaSMedicSvc.dll", Group = "wusvcs", Ours = true, Optional = true },
            new Service { Name = "BITS", Title = "Téléchargement en arrière-plan", Start = "demand", Dll = "qmgr.dll", Group = "netsvcs" },
            new Service { Name = "DoSvc", Title = "Optimisation de la distribution", Start = "delayed-auto", Optional = true },
            new Service { Name = "CryptSvc", Title = "Services de chiffrement", Start = "auto" },
            new Service { Name = "TrustedInstaller", Title = "Installation des modules Windows", Start = "demand" },
            new Service { Name = "uhssvc", Title = "Microsoft Update Health", Start = "delayed-auto", Optional = true }
        };

        const string Wu = @"SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate", Au = Wu + @"\AU",
            Explorer = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer", UserWu = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\WindowsUpdate",
            Ux = @"SOFTWARE\Microsoft\WindowsUpdate\UX\Settings", Ifeo = @"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\";

        static readonly string[] WuValues = { "DisableWindowsUpdateAccess", "SetDisableUXWUAccess", "DoNotConnectToWindowsUpdateInternetLocations", "WUServer", "WUStatusServer",
            "UpdateServiceUrlAlternate", "PauseFeatureUpdates", "PauseQualityUpdates" };
        static readonly string[] AuValues = { "NoAutoUpdate", "UseWUServer", "AUOptions" };
        static readonly string[] Programs = { "wuauclt.exe", "UsoClient.exe", "MoUsoCoreWorker.exe", "usocoreworker.exe", "MusNotification.exe", "MusNotificationUx.exe", "upfc.exe", "SIHClient.exe", "WaaSMedicAgent.exe" };
        /// <summary>Seules tâches actives d'office sur tous les Windows. D'autres sont désactivées par Microsoft : elles ne prouvent rien.</summary>
        static readonly string[] Tasks = { @"\Microsoft\Windows\WindowsUpdate\Scheduled Start", @"\Microsoft\Windows\UpdateOrchestrator\Schedule Scan" };
        /// <summary>Protégée par Windows : on essaie, sans en faire une erreur.</summary>
        const string MedicTask = @"\Microsoft\Windows\WaaSMedic\PerformRemediation";

        static string Sys32 => Environment.SystemDirectory;
        static string Hosts => Path.Combine(Sys32, @"drivers\etc\hosts");
        static string PolicyFile => Path.Combine(Sys32, @"GroupPolicy\Machine\Registry.pol");

        // ---------- Recherche des blocages ----------

        public static List<Blocker> Find()
        {
#if DEMO
            return Demo.Blockers();
#else
            var found = new List<Blocker>();
            foreach (var s in Services) Look(s.Title, () => found.AddRange(FindService(s)));
            foreach (var s in Services.Where(s => s.Dll != null))
                Look(s.Dll, () => { if (KeyExists(s.Key) && !File.Exists(Path.Combine(Sys32, s.Dll))) found.Add(new Blocker("Fichier " + s.Dll, FindBackup(s.Dll) != null ? "Renommé" : "Absent, à réparer avec sfc /scannow")); });
            Look("Stratégies", () =>
            {
                var names = MachinePolicies().Concat(UserPolicies()).ToList();
                if (names.Count > 0) found.Add(new Blocker("Stratégies de Windows", string.Join(", ", names)));
                if (File.Exists(PolicyFile) && PolicyFileFilter(File.ReadAllBytes(PolicyFile), IsBlockingPolicy, out int n) != null && n > 0) found.Add(new Blocker("Éditeur de stratégie de groupe", n + (n > 1 ? " réglages bloquants" : " réglage bloquant")));
            });
            Look("Pause", () =>
            {
                var until = Value(Ux, "PauseUpdatesExpiryTime") as string;
                if (DateTime.TryParse(until, out var d) && d > DateTime.Now) found.Add(new Blocker("Mises à jour en pause", "Jusqu'au " + d.ToString("dd/MM/yyyy")));
            });
            Look("Tâches", () =>
            {
                int off = Tasks.Count(t => TaskEnabled(t) == false);
                if (off > 0) found.Add(new Blocker("Tâches planifiées", off + (off > 1 ? " désactivées" : " désactivée")));
            });
            Look("Programmes", () => { foreach (var p in Programs.Where(p => Value(Ifeo + p, "Debugger") != null)) found.Add(new Blocker("Programme " + p, "Empêché de démarrer")); });
            Look("Fichier hosts", () =>
            {
                if (!File.Exists(Hosts)) return;
                CleanHosts(ReadRaw(Hosts), out int n);
                if (n > 0) found.Add(new Blocker("Fichier hosts", n + (n > 1 ? " adresses de Microsoft bloquées" : " adresse de Microsoft bloquée")));
            });
            Look("Pare-feu", () => { foreach (var r in FirewallRules()) found.Add(new Blocker("Pare-feu", "Règle « " + (string)r.Name + " »")); });
            return found;
#endif
        }

        /// <summary>Vrai si tout ce que « Tout désactiver » règle l'est déjà.</summary>
        public static bool FullyOff()
        {
#if DEMO
            return Demo.UpdateState == 2;
#else
            return Services.Where(s => s.Ours && KeyExists(s.Key)).All(s => Dword(s.Key, "Start") == 4) && Dword(Au, "NoAutoUpdate") == 1 && Dword(Wu, "DisableWindowsUpdateAccess") == 1;
#endif
        }

        /// <summary>Vrai si le service est désactivé. À vérifier avant d'interroger Windows Update, qui réactiverait le service.</summary>
        public static bool ServiceOff => Dword(Services[0].Key, "Start") == 4;

        /// <summary>Une vérification impossible ne doit pas cacher les autres.</summary>
        static void Look(string what, Action a)
        {
            try { a(); }
            catch (Exception ex) { Log.Write("Blocages, " + what + " : " + ex.Message); }
        }

        static IEnumerable<Blocker> FindService(Service s)
        {
            string title = "Service " + s.Title;
            bool off = Dword(s.Key, "Start") == 4;
            if (KeyLocked(s.Key) || (s.Dll != null && StripDeny(ServiceSddl(s.Name)) != null)) yield return new Blocker(title, off ? "Désactivé et verrouillé" : "Réglages verrouillés");
            else if (off) yield return new Blocker(title, "Désactivé");
            if (!KeyExists(s.Key))
            {
                if (!s.Optional) yield return new Blocker(title, "Absent de Windows, à réparer par une réinstallation");
                yield break;
            }
            if (s.Dll == null) yield break;
            var image = Value(s.Key, "ImagePath") as string ?? "";
            if (image.IndexOf("svchost.exe -k " + s.Group, StringComparison.OrdinalIgnoreCase) < 0) yield return new Blocker(title, "Commande de démarrage modifiée");
            var dll = Value(s.Key + @"\Parameters", "ServiceDll") as string ?? "";
            if (!string.Equals(Path.GetFileName(dll), s.Dll, StringComparison.OrdinalIgnoreCase)) yield return new Blocker(title, "Fichier du service modifié");
            if (!string.Equals(Value(s.Key, "ObjectName") as string ?? "LocalSystem", "LocalSystem", StringComparison.OrdinalIgnoreCase)) yield return new Blocker(title, "Compte de démarrage modifié");
        }

        static List<string> MachinePolicies()
        {
            var list = WuValues.Where(v => IsBlockingPolicy(Wu, v, Value(Wu, v))).Concat(AuValues.Where(v => IsBlockingPolicy(Au, v, Value(Au, v)))).ToList();
            AddCommon(list, Registry.LocalMachine);
            return list;
        }

        static List<string> UserPolicies()
        {
            var list = new List<string>();
            AddCommon(list, Registry.CurrentUser);
            using (var k = Registry.CurrentUser.OpenSubKey(UserWu)) if (Set(k?.GetValue("DisableWindowsUpdateAccess"))) list.Add("DisableWindowsUpdateAccess");
            return list;
        }

        static void AddCommon(List<string> list, RegistryKey root)
        {
            using (var k = root.OpenSubKey(Explorer))
            {
                if (Set(k?.GetValue("NoWindowsUpdate"))) list.Add("NoWindowsUpdate");
                if (ShowPage(k?.GetValue("SettingsPageVisibility") as string) != null) list.Add("SettingsPageVisibility");
            }
        }

        static bool Set(object v) => v is int i ? i != 0 : v is string s && s.Trim().Length > 0;

        public static bool IsBlockingPolicy(string key, string name, object value)
        {
            if (key.Equals(Au, StringComparison.OrdinalIgnoreCase) && AuValues.Contains(name, StringComparer.OrdinalIgnoreCase))
                // AUOptions : 1 = jamais, 2 = prévenir sans rien télécharger. Les autres valeurs laissent les mises à jour arriver.
                return name.Equals("AUOptions", StringComparison.OrdinalIgnoreCase) ? value is int o && (o == 1 || o == 2) : Set(value);
            return key.Equals(Wu, StringComparison.OrdinalIgnoreCase) && WuValues.Contains(name, StringComparer.OrdinalIgnoreCase) && Set(value);
        }

        // ---------- Fonctions sans effet, vérifiées par les tests ----------

        /// <summary>« hide:about;windowsupdate » : rend la valeur sans la page Windows Update, "" s'il ne reste rien, ou null si elle n'y est pas.</summary>
        public static string ShowPage(string value)
        {
            if (value == null || !value.StartsWith("hide:", StringComparison.OrdinalIgnoreCase)) return null;
            var pages = value.Substring(5).Split(';');
            var kept = pages.Where(p => !p.Trim().StartsWith("windowsupdate", StringComparison.OrdinalIgnoreCase)).ToArray();
            return kept.Length == pages.Length ? null : kept.Any(p => p.Trim().Length > 0) ? "hide:" + string.Join(";", kept) : "";
        }

        /// <summary>Retire les interdictions d'un descripteur de sécurité, ou rend null s'il n'y en a pas.</summary>
        public static string StripDeny(string sddl)
        {
            if (sddl == null) return null;
            var clean = Regex.Replace(sddl, @"\(D;[^()]*\)", "");
            return clean == sddl ? null : clean;
        }

        /// <summary>Ajoute des interdictions en tête des droits, là où Windows les attend.</summary>
        public static string AddDeny(string sddl, string aces) => new Regex(@"D:([A-Z]*)(?=\()").Replace(sddl, "D:$1" + aces, 1);

        /// <summary>Met en commentaire les lignes qui détournent les serveurs de Windows Update.</summary>
        public static string CleanHosts(string text, out int count)
        {
            int n = 0;
            var clean = Regex.Replace(text, @"^(?=[ \t]*[0-9a-fA-F:.]+[ \t]+[^#\r\n]*\b(windowsupdate\.com|update\.microsoft\.com|(mp|do\.dsp\.mp)\.microsoft\.com|wustat\.windows\.com|ntservicepack\.microsoft\.com|download\.microsoft\.com)\b)",
                m => { n++; return "# MAJ 3 Clics : "; }, RegexOptions.Multiline | RegexOptions.IgnoreCase);
            count = n;
            return clean;
        }

        /// <summary>Registry.pol, où l'éditeur de stratégie de groupe garde ses réglages et d'où Windows les remet. Rend le fichier sans les réglages bloquants, ou null s'il est illisible.</summary>
        public static byte[] PolicyFileFilter(byte[] file, Func<string, string, object, bool> blocking, out int removed)
        {
            removed = 0;
            if (file.Length < 8 || Encoding.ASCII.GetString(file, 0, 4) != "PReg") return null;
            var output = new MemoryStream();
            output.Write(file, 0, 8);
            int p = 8;
            // [clé;valeur;type;taille;données] en UTF-16, type et taille sur 4 octets.
            Func<char, bool> skip = c => { bool ok = p + 2 <= file.Length && BitConverter.ToChar(file, p) == c; p += 2; return ok; };
            Func<string> text = () =>
            {
                var sb = new StringBuilder();
                while (p + 2 <= file.Length && BitConverter.ToChar(file, p) != '\0') { sb.Append(BitConverter.ToChar(file, p)); p += 2; }
                p += 2;
                return sb.ToString();
            };
            while (p < file.Length)
            {
                int start = p;
                if (!skip('[')) return null;
                var key = text(); if (!skip(';')) return null;
                var name = text(); if (!skip(';') || p + 4 > file.Length) return null;
                int type = BitConverter.ToInt32(file, p); p += 4; if (!skip(';') || p + 4 > file.Length) return null;
                int size = BitConverter.ToInt32(file, p); p += 4; if (!skip(';') || size < 0 || size > file.Length - p) return null;
                object value = type == 4 && size == 4 ? BitConverter.ToInt32(file, p) : type == 1 || type == 2 ? (object)Encoding.Unicode.GetString(file, p, size).TrimEnd('\0') : null;
                p += size; if (!skip(']')) return null;
                if (blocking(key, name, value)) removed++;
                else output.Write(file, start, p - start);
            }
            return output.ToArray();
        }

        // ---------- Changements ----------

        const int RebootCode = 10;
        static bool _reboot;

        /// <summary>Tout réactiver, ou tout désactiver. Rend vrai s'il faut redémarrer pour finir.</summary>
        public static bool Apply(bool enable)
        {
#if DEMO
            Thread.Sleep(1200); Demo.UpdateState = enable ? 0 : 2;
            return false;
#else
            Log.Write("=== Windows Update : " + (enable ? "tout réactiver" : "tout désactiver") + " ===");
            LogState("Avant");
            if (enable) Step("Stratégies de l'utilisateur", () => ClearCommon(Registry.CurrentUser, UserWu));
            int code = RunAsSystem("--windows-update-system " + (enable ? "on" : "off"));
            if (code != 0 && code != RebootCode) throw new InvalidOperationException("Changement interrompu (code " + code + "), voir le journal.");
            LogState("Après");
            return code == RebootCode;
#endif
        }

        /// <summary>Écrit l'état au journal et rend le nombre de blocages.</summary>
        public static int LogState(string when)
        {
            var found = Find();
            Log.Write(when + " : " + (found.Count == 0 ? "rien ne bloque Windows Update." : string.Join(" | ", found.Select(b => b.Title + " : " + b.Detail))));
            return found.Count;
        }

        /// <summary>La partie lancée par le compte SYSTEM.</summary>
        public static int RunSystemPart(bool enable)
        {
            using (var id = WindowsIdentity.GetCurrent()) if (!id.IsSystem) return 5;
            foreach (var p in new[] { "SeTakeOwnershipPrivilege", "SeRestorePrivilege", "SeBackupPrivilege" }) Native.EnablePrivilege(p);
            if (enable) Enable(); else Disable();
            return _reboot ? RebootCode : 0;
        }

        static void Step(string what, Action a)
        {
            try { a(); }
            catch (Exception ex) { Log.Write("Échec, " + what + " : " + ex); }
        }

        static void Enable()
        {
            foreach (var s in Services.Where(s => s.Dll != null)) Step(s.Dll, () => RestoreFile(s.Dll));
            Step("Stratégies", () =>
            {
                using (var k = Registry.LocalMachine.OpenSubKey(Wu, true)) foreach (var v in WuValues) Delete(k, v);
                using (var k = Registry.LocalMachine.OpenSubKey(Au, true)) foreach (var v in AuValues) if (IsBlockingPolicy(Au, v, k?.GetValue(v))) Delete(k, v);
                ClearCommon(Registry.LocalMachine, null);
            });
            Step("Éditeur de stratégie", () =>
            {
                if (!File.Exists(PolicyFile)) return;
                var clean = PolicyFileFilter(File.ReadAllBytes(PolicyFile), IsBlockingPolicy, out int n);
                if (clean == null || n == 0) return;
                File.Copy(PolicyFile, Path.Combine(Log.Folder, "Registry.pol.avant"), true);
                File.WriteAllBytes(PolicyFile, clean);
                Log.Write("Éditeur de stratégie : " + n + " réglages retirés, copie dans " + Log.Folder);
            });
            Step("Pause", () =>
            {
                using (var k = Registry.LocalMachine.OpenSubKey(Ux, true))
                    foreach (var v in new[] { "PauseUpdatesExpiryTime", "PauseUpdatesStartTime", "PauseFeatureUpdatesStartTime", "PauseFeatureUpdatesEndTime", "PauseQualityUpdatesStartTime", "PauseQualityUpdatesEndTime" }) Delete(k, v);
            });
            foreach (var p in Programs) Step(p, () => { using (var k = Registry.LocalMachine.OpenSubKey(Ifeo + p, true)) Delete(k, "Debugger"); });
            Step("Fichier hosts", () =>
            {
                if (!File.Exists(Hosts)) return;
                var clean = CleanHosts(ReadRaw(Hosts), out int n);
                if (n == 0) return;
                var attributes = File.GetAttributes(Hosts);
                File.SetAttributes(Hosts, attributes & ~(FileAttributes.ReadOnly | FileAttributes.Hidden | FileAttributes.System));
                File.WriteAllText(Hosts, clean, Encoding.GetEncoding(28591));
                File.SetAttributes(Hosts, attributes);
                Log.Write("Fichier hosts : " + n + " lignes mises en commentaire");
            });
            Step("Pare-feu", () => { foreach (var r in FirewallRules()) { Log.Write("Pare-feu, règle désactivée : " + (string)r.Name); r.Enabled = false; } });
            foreach (var s in Services) Step(s.Title, () => EnableService(s));
            foreach (var t in Tasks.Concat(new[] { MedicTask })) Step(t, () => EnableTask(t, true));
            foreach (var name in new[] { "wuauserv", "UsoSvc" }) Step("Démarrage de " + name, () => StartService(name));
        }

        static void Disable()
        {
            Step("Stratégies", () =>
            {
                using (var k = Registry.LocalMachine.CreateSubKey(Wu)) k.SetValue("DisableWindowsUpdateAccess", 1);
                using (var k = Registry.LocalMachine.CreateSubKey(Au)) k.SetValue("NoAutoUpdate", 1);
            });
            foreach (var t in Tasks.Concat(new[] { MedicTask })) Step(t, () => EnableTask(t, false));
            // Le réparateur d'abord : c'est lui qui remet les autres en route.
            foreach (var s in Services.Where(s => s.Ours).OrderBy(s => s.Name == "WaaSMedicSvc" ? 0 : 1))
                Step(s.Title, () => { if (KeyExists(s.Key)) { SetStart(s, "disabled"); StopService(s.Name); LockService(s.Name); } });
        }

        static void EnableService(Service s)
        {
            if (KeyLocked(s.Key)) UnlockKey(s.Key);
            if (!KeyExists(s.Key)) return;
            if (s.Dll != null)
            {
                var sddl = StripDeny(ServiceSddl(s.Name));
                if (sddl != null) Sc("sdset " + s.Name + " " + sddl);
                using (var k = Registry.LocalMachine.OpenSubKey(s.Key, true))
                {
                    var image = k.GetValue("ImagePath") as string ?? "";
                    if (image.IndexOf("svchost.exe -k " + s.Group, StringComparison.OrdinalIgnoreCase) < 0) { Write(k, "ImagePath", @"%systemroot%\system32\svchost.exe -k " + s.Group + " -p", RegistryValueKind.ExpandString); _reboot = true; }
                    if (!string.Equals(k.GetValue("ObjectName") as string ?? "LocalSystem", "LocalSystem", StringComparison.OrdinalIgnoreCase) && Sc("config " + s.Name + " obj= LocalSystem") != 0) { Write(k, "ObjectName", "LocalSystem", RegistryValueKind.String); _reboot = true; }
                    using (var p = k.CreateSubKey("Parameters"))
                        if (!string.Equals(Path.GetFileName(p.GetValue("ServiceDll") as string ?? ""), s.Dll, StringComparison.OrdinalIgnoreCase)) Write(p, "ServiceDll", @"%systemroot%\system32\" + s.Dll, RegistryValueKind.ExpandString);
                }
            }
            if (Dword(s.Key, "Start") == 4) SetStart(s, s.Start);
        }

        /// <summary>Par Windows d'abord, qui en tient compte tout de suite. Le réparateur refuse : le registre alors, lu au prochain démarrage.</summary>
        static void SetStart(Service s, string start)
        {
            int want = start == "disabled" ? 4 : start == "demand" ? 3 : 2;
            if (Dword(s.Key, "Start") == want) return;
            if (Sc("config " + s.Name + " start= " + start) == 0 && Dword(s.Key, "Start") == want) return;
            if (KeyLocked(s.Key)) UnlockKey(s.Key);
            using (var k = Registry.LocalMachine.OpenSubKey(s.Key, true))
            {
                Write(k, "Start", want, RegistryValueKind.DWord);
                if (start == "delayed-auto") Write(k, "DelayedAutostart", 1, RegistryValueKind.DWord);
            }
            _reboot = true;
        }

        /// <summary>
        /// Interdit de démarrer le service et de changer son démarrage. Sans ce verrou, un simple programme administrateur
        /// qui interroge Windows Update remet le service en route : Windows change lui-même son démarrage.
        /// </summary>
        static void LockService(string name)
        {
            var sddl = ServiceSddl(name);
            if (sddl == null || StripDeny(sddl) != null) return;
            // DC : changer la configuration ; RP : démarrer. Changer les droits reste permis, donc réactiver aussi.
            if (Sc("sdset " + name + " " + AddDeny(sddl, "(D;;DCRP;;;BA)(D;;DCRP;;;SY)")) != 0) Log.Write("Verrou refusé par Windows : " + name);
        }

        static void StartService(string name)
        {
            if (!KeyExists(Services.First(s => s.Name == name).Key)) return;
            using (var c = new ServiceController(name))
            {
                if (c.Status == ServiceControllerStatus.Running) return;
                try { c.Start(); c.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(30)); Log.Write("Service démarré : " + name); }
                catch (InvalidOperationException) { _reboot = true; throw; }
            }
        }

        static void StopService(string name)
        {
            using (var c = new ServiceController(name))
            {
                if (c.Status == ServiceControllerStatus.Stopped) return;
                try { c.Stop(); c.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(40)); Log.Write("Service arrêté : " + name); }
                catch (Exception ex) when (ex is InvalidOperationException || ex is System.ServiceProcess.TimeoutException) { _reboot = true; Log.Write(name + " s'arrêtera au redémarrage : " + ex.Message); }
            }
        }

        static void ClearCommon(RegistryKey root, string wu)
        {
            using (var k = root.OpenSubKey(Explorer, true))
            {
                Delete(k, "NoWindowsUpdate");
                var page = ShowPage(k?.GetValue("SettingsPageVisibility") as string);
                if (page == "") Delete(k, "SettingsPageVisibility"); else if (page != null) Write(k, "SettingsPageVisibility", page, RegistryValueKind.String);
            }
            if (wu != null) using (var k = root.OpenSubKey(wu, true)) Delete(k, "DisableWindowsUpdateAccess");
        }

        // Chaque ancienne valeur va au journal, pour pouvoir la remettre à la main.
        static void Delete(RegistryKey k, string name)
        {
            var old = k?.GetValue(name);
            if (old == null) return;
            k.DeleteValue(name);
            Log.Write("Retiré : " + k.Name + @"\" + name + ", valait " + old);
        }

        static void Write(RegistryKey k, string name, object value, RegistryValueKind kind)
        {
            Log.Write("Modifié : " + k.Name + @"\" + name + ", " + (k.GetValue(name) ?? "absent") + " -> " + value);
            k.SetValue(name, value, kind);
        }

        // ---------- Fichiers renommés ----------

        /// <summary>« wuaueng_BAK.dll », « wuaueng.dll.old »...</summary>
        static string FindBackup(string dll)
        {
            var stem = Path.GetFileNameWithoutExtension(dll);
            return Directory.GetFiles(Sys32, stem + "*").FirstOrDefault(f => Regex.IsMatch(Path.GetFileName(f), "^" + Regex.Escape(stem) + @"([._-]?(bak|old|backup|disabled)\d*\.dll|(\.dll)?(\.\w+)?\.(bak|old|backup|disabled))$", RegexOptions.IgnoreCase));
        }

        static void RestoreFile(string dll)
        {
            var target = Path.Combine(Sys32, dll);
            var backup = File.Exists(target) ? null : FindBackup(dll);
            if (backup == null) return;
            var admins = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
            var system = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
            var sec = new FileSecurity(); sec.SetOwner(admins); File.SetAccessControl(backup, sec);
            sec = File.GetAccessControl(backup, AccessControlSections.Access);
            foreach (FileSystemAccessRule r in sec.GetAccessRules(true, false, typeof(SecurityIdentifier))) if (r.AccessControlType == AccessControlType.Deny) sec.RemoveAccessRuleSpecific(r);
            var full = new FileSystemAccessRule(system, FileSystemRights.FullControl, AccessControlType.Allow);
            sec.AddAccessRule(full);
            File.SetAccessControl(backup, sec);
            File.Move(backup, target);
            Log.Write("Fichier remis : " + backup + " -> " + target);
            // Comme les autres fichiers de Windows : lecture seule, propriété de TrustedInstaller.
            var ti = new SecurityIdentifier("S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464");
            sec = new FileSecurity();
            sec.SetAccessRuleProtection(true, false);
            sec.AddAccessRule(new FileSystemAccessRule(ti, FileSystemRights.FullControl, AccessControlType.Allow));
            foreach (var sid in new[] { admins, system, new SecurityIdentifier(WellKnownSidType.BuiltinUsersSid, null), new SecurityIdentifier("S-1-15-2-1") })
                sec.AddAccessRule(new FileSystemAccessRule(sid, FileSystemRights.ReadAndExecute, AccessControlType.Allow));
            sec.SetOwner(ti);
            File.SetAccessControl(target, sec);
            _reboot = true;
        }

        // ---------- Clés verrouillées ----------

        static bool KeyExists(string path)
        {
            try { using (var k = Registry.LocalMachine.OpenSubKey(path)) return k != null; }
            catch (SecurityException) { return true; }
        }

        /// <summary>Vrai si la clé porte une interdiction, ou n'est même plus lisible.</summary>
        static bool KeyLocked(string path)
        {
            try
            {
                using (var k = Registry.LocalMachine.OpenSubKey(path, RegistryKeyPermissionCheck.ReadSubTree, RegistryRights.ReadPermissions | RegistryRights.ReadKey))
                    return k != null && k.GetAccessControl(AccessControlSections.Access).GetAccessRules(true, true, typeof(SecurityIdentifier)).Cast<RegistryAccessRule>().Any(r => r.AccessControlType == AccessControlType.Deny);
            }
            catch (Exception ex) when (ex is SecurityException || ex is UnauthorizedAccessException) { return true; }
        }

        static void UnlockKey(string path)
        {
            var admins = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
            using (var k = Registry.LocalMachine.OpenSubKey(path, RegistryKeyPermissionCheck.ReadWriteSubTree, RegistryRights.TakeOwnership))
            {
                if (k == null) return;
                var s = new RegistrySecurity(); s.SetOwner(admins); k.SetAccessControl(s);
            }
            // Le propriétaire peut toujours changer les droits, même quand une interdiction le vise.
            using (var k = Registry.LocalMachine.OpenSubKey(path, RegistryKeyPermissionCheck.ReadWriteSubTree, RegistryRights.ChangePermissions | RegistryRights.ReadPermissions))
            {
                var s = k.GetAccessControl(AccessControlSections.Access);
                Log.Write("Verrou retiré : " + path + ", droits d'avant " + s.GetSecurityDescriptorSddlForm(AccessControlSections.Access));
                foreach (RegistryAccessRule r in s.GetAccessRules(true, false, typeof(SecurityIdentifier))) if (r.AccessControlType == AccessControlType.Deny) s.RemoveAccessRuleSpecific(r);
                foreach (var sid in new[] { admins, new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null) })
                    s.AddAccessRule(new RegistryAccessRule(sid, RegistryRights.FullControl, InheritanceFlags.ContainerInherit, PropagationFlags.None, AccessControlType.Allow));
                s.AddAccessRule(new RegistryAccessRule(new SecurityIdentifier(WellKnownSidType.BuiltinUsersSid, null), RegistryRights.ReadKey, InheritanceFlags.ContainerInherit, PropagationFlags.None, AccessControlType.Allow));
                k.SetAccessControl(s);
            }
        }

        // ---------- Tâches planifiées ----------

        static dynamic Scheduler() { dynamic s = Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service", true)); s.Connect(); return s; }

        static dynamic FindTask(string path)
        {
            int cut = path.LastIndexOf('\\');
            try { return Scheduler().GetFolder(path.Substring(0, cut)).GetTask(path.Substring(cut + 1)); }
            catch (Exception ex) when (ex is FileNotFoundException || ex is DirectoryNotFoundException || (ex is COMException c && (c.ErrorCode == unchecked((int)0x80070002) || c.ErrorCode == unchecked((int)0x80070003)))) { return null; }
        }

        /// <summary>Null si la tâche n'existe pas sur ce Windows.</summary>
        static bool? TaskEnabled(string path) { var t = FindTask(path); return t == null ? (bool?)null : (bool)t.Enabled; }

        static void EnableTask(string path, bool on)
        {
            var t = FindTask(path);
            if (t == null || (bool)t.Enabled == on) return;
            t.Enabled = on;
            Log.Write("Tâche " + (on ? "activée : " : "désactivée : ") + path);
        }

        static int RunAsSystem(string args)
        {
            const string name = "MAJ 3 Clics - Windows Update";
            var folder = Scheduler().GetFolder("\\");
            string xml = "<?xml version=\"1.0\" encoding=\"UTF-16\"?>\r\n<Task version=\"1.2\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\"><Triggers/>" +
                "<Principals><Principal id=\"Author\"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>" +
                "<Settings><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><ExecutionTimeLimit>PT0S</ExecutionTimeLimit><Priority>5</Priority></Settings>" +
                "<Actions Context=\"Author\"><Exec><Command>" + SecurityElement.Escape(typeof(UpdateLock).Assembly.Location) + "</Command><Arguments>" + args + "</Arguments></Exec></Actions></Task>";
            // 6 : créer ou remplacer ; 5 : compte de service.
            dynamic task = folder.RegisterTask(name, xml, 6, "SYSTEM", null, 5, null);
            try
            {
                dynamic running = task.Run(null);
                for (int t = 0; t < 600; t++)
                {
                    Thread.Sleep(500);
                    // 0x41303 : pas encore lancée ; 0x41301 : en cours.
                    int state = (int)task.State, result = (int)task.LastTaskResult;
                    if (state != 4 && state != 2 && result != 0x41303 && result != 0x41301) return result;
                }
                throw new System.TimeoutException("Toujours en cours après 5 minutes.");
            }
            finally { folder.DeleteTask(name, 0); }
        }

        // ---------- Petits outils ----------

        static object Value(string path, string name)
        {
            try { using (var k = Registry.LocalMachine.OpenSubKey(path)) return k?.GetValue(name); }
            catch (SecurityException) { return null; }
        }
        static int Dword(string path, string name) => Value(path, name) is int i ? i : -1;
        static string ReadRaw(string file) => File.ReadAllText(file, Encoding.GetEncoding(28591));
        static int Sc(string args) => Runner.Run(Path.Combine(Sys32, "sc.exe"), args, 1).ExitCode;
        static string ServiceSddl(string name)
        {
            var p = new ProcessStartInfo(Path.Combine(Sys32, "sc.exe"), "sdshow " + name) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true };
            using (var run = Process.Start(p)) { var text = run.StandardOutput.ReadToEnd().Trim(); run.WaitForExit(); return run.ExitCode == 0 ? text : null; }
        }

        /// <summary>Règles actives qui interdisent la sortie à un service de mise à jour.</summary>
        static List<dynamic> FirewallRules()
        {
            var list = new List<dynamic>();
            dynamic policy = Activator.CreateInstance(Type.GetTypeFromProgID("HNetCfg.FwPolicy2", true));
            foreach (dynamic r in policy.Rules)
                if ((int)r.Action == 0 && (int)r.Direction == 2 && (bool)r.Enabled && Services.Any(s => s.Dll != null && string.Equals((string)r.ServiceName, s.Name, StringComparison.OrdinalIgnoreCase))) list.Add(r);
            return list;
        }
    }
}
