using System;
using System.Collections.Generic;
using System.Management;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;

namespace Maj3Clics
{
    /// <summary>Windows, Office, Defender et pilotes certifiés, via l'API officielle de Windows Update.</summary>
    public sealed class WindowsUpdateProvider : IProvider
    {
        public string Name => "Windows et pilotes";
        const string MicrosoftUpdate = "7971f918-a847-4430-9279-4a52d1efe18d";
        /// <summary>Marques d'écran prises directement chez le fabricant (NVIDIA).</summary>
        public Func<IEnumerable<string>> VendorDisplayDrivers = () => new string[0];

        static dynamic Create(string progId) => Activator.CreateInstance(Type.GetTypeFromProgID(progId, true));

        static dynamic Session()
        {
            dynamic s = Create("Microsoft.Update.Session");
            s.ClientApplicationID = "MAJ 3 Clics";
            return s;
        }

        public static bool IsFirmware(string title, string driverClass) =>
            string.Equals(driverClass, "Firmware", StringComparison.OrdinalIgnoreCase) ||
            Regex.IsMatch(title ?? "", @"\b(BIOS|UEFI|Firmware|Microprogramme)\b", RegexOptions.IgnoreCase);

        /// <summary>Changement de version de Windows (ex. passage à Windows 11) : jamais coché d'office.</summary>
        public static bool IsFeatureUpgrade(string title, bool categoryUpgrade) =>
            categoryUpgrade || Regex.IsMatch(title ?? "", @"(mise à niveau|upgrade) (vers|to) Windows|^Windows 1\d, version|^Windows 11 Insider", RegexOptions.IgnoreCase);

        public List<UpdateItem> Scan()
        {
            if (UpdateLock.ServiceOff) throw new InvalidOperationException("Windows Update est désactivé");
            try { return Search(); }
            catch (Exception ex) when (UpdateLock.CountBlocked(UpdateLock.Snapshot()) > 0)
            {
                Log.Write("Windows Update bloqué : " + ex);
                throw new InvalidOperationException("Windows Update est bloqué");
            }
        }

        List<UpdateItem> Search()
        {
            dynamic searcher = Session().CreateUpdateSearcher();
            searcher.Online = true;
            try
            {
                dynamic mgr = Create("Microsoft.Update.ServiceManager");
                mgr.ClientApplicationID = "MAJ 3 Clics";
                mgr.AddService2(MicrosoftUpdate, 7, "");
                searcher.ServerSelection = 3;
                searcher.ServiceID = MicrosoftUpdate;
            }
            catch (Exception ex) when (ex is COMException || ex is UnauthorizedAccessException)
            {
                Log.Write("Microsoft Update indisponible, Windows Update seul : " + ex.Message);
                searcher = Session().CreateUpdateSearcher();
            }

            dynamic result = searcher.Search("IsInstalled=0 and IsHidden=0");
            if ((int)result.ResultCode != 2 && (int)result.ResultCode != 3)
                throw new InvalidOperationException("Windows Update n'a pas terminé la recherche.");

            var items = new List<UpdateItem>();
            var vendors = new List<string>(VendorDisplayDrivers());
            for (int i = 0; i < (int)result.Updates.Count; i++)
            {
                dynamic u = result.Updates.Item(i);
                string title = u.Title;
                bool isDriver = (int)u.Type == 2;
                string cls = "", maker = "", date = "";
                if (isDriver)
                {
                    try
                    {
                        cls = u.DriverClass ?? ""; maker = u.DriverManufacturer ?? "";
                        date = ((DateTime)u.DriverVerDate).ToString("dd/MM/yyyy");
                    }
                    catch (COMException) { }
                }
                if (cls.Equals("Display", StringComparison.OrdinalIgnoreCase) &&
                    vendors.Exists(v => (title + " " + maker).IndexOf(v, StringComparison.OrdinalIgnoreCase) >= 0))
                {
                    Log.Write("Ignoré (pris chez le fabricant) : " + title);
                    continue;
                }

                var item = new UpdateItem
                {
                    Group = isDriver ? "Pilotes" : "Windows",
                    Title = title, Available = date, Tag = u,
                    Note = "Windows Update"
                };
                if (IsFirmware(title, cls))
                {
                    item.Firmware = true; item.Order = 1; item.Selected = false;
                    item.Note = "BIOS : à activer toi-même";
                }
                else if (!isDriver && IsFeatureUpgrade(title, HasUpgradeCategory(u)))
                {
                    item.Selected = false;
                    item.Note = "Nouvelle version de Windows, au choix";
                }
                else if (!isDriver && IsOptional(u))
                {
                    item.Selected = false;
                    item.Note = "Facultatif";
                }
                items.Add(item);
            }
            return items;
        }

        static bool IsOptional(dynamic u)
        {
            try { return (bool)u.BrowseOnly; }
            catch (Microsoft.CSharp.RuntimeBinder.RuntimeBinderException) { return false; }
            catch (COMException) { return false; }
        }

        static bool HasUpgradeCategory(dynamic u)
        {
            for (int i = 0; i < (int)u.Categories.Count; i++)
                if (string.Equals((string)u.Categories.Item(i).CategoryID, "3689bdc8-b205-4af4-8d4a-a63924c5e9d5", StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }

        public Result Install(UpdateItem item, Action<string, int> progress)
        {
            dynamic u = item.Tag;
            if (!(bool)u.EulaAccepted) u.AcceptEula();
            dynamic session = Session();
            dynamic coll = Create("Microsoft.Update.UpdateColl");
            coll.Add(u);

            if (!(bool)u.IsDownloaded)
            {
                progress("Téléchargement", -1);
                dynamic dl = session.CreateUpdateDownloader();
                dl.Updates = coll;
                dynamic dr = dl.Download();
                if ((int)dr.ResultCode != 2) return Fail("Téléchargement", (int)dr.GetUpdateResult(0).HResult);
            }

            progress("Installation", -1);
            dynamic ins = session.CreateUpdateInstaller();
            if ((bool)ins.IsBusy) return new Result(State.Failed, "Windows Update est déjà occupé, relance plus tard");
            ins.Updates = coll;
            try { ins.ForceQuiet = true; } catch (COMException) { }
            dynamic ir = ins.Install();
            dynamic one = ir.GetUpdateResult(0);
            if ((int)one.ResultCode != 2) return Fail("Installation", (int)one.HResult);
            return (bool)ir.RebootRequired
                ? new Result(State.NeedsReboot, "Installé, redémarrage nécessaire")
                : new Result(State.Done, "À jour");
        }

        static Result Fail(string step, int hr) =>
            new Result(State.Failed, step + " refusé par Windows Update (0x" + hr.ToString("X8") + ")");

        public static bool RebootPending()
        {
            try { return (bool)Create("Microsoft.Update.SystemInfo").RebootRequired; }
            catch (Exception ex) { Log.Write("État de redémarrage inconnu : " + ex.Message); return false; }
        }
    }

    /// <summary>Demande au Microsoft Store de mettre à jour ses applications.</summary>
    public sealed class StoreProvider : IProvider
    {
        public string Name => "Microsoft Store";
        const string Scope = @"root\cimv2\mdm\dmmap", Class = "MDM_EnterpriseModernAppManagement_AppManagement01";

        static List<ManagementObject> Find()
        {
            var list = new List<ManagementObject>();
            using (var s = new ManagementObjectSearcher(Scope, "SELECT * FROM " + Class))
                foreach (ManagementObject o in s.Get()) list.Add(o);
            return list;
        }

        public List<UpdateItem> Scan()
        {
            var items = new List<UpdateItem>();
            if (Find().Count > 0)
                items.Add(new UpdateItem { Group = "Applications", Title = "Applications du Microsoft Store", Available = "Dernières versions", Note = "Le Store travaille en arrière-plan" });
            return items;
        }

        public Result Install(UpdateItem item, Action<string, int> progress)
        {
            foreach (var o in Find())
                using (o)
                {
                    var code = Convert.ToUInt32(o.InvokeMethod("UpdateScanMethod", null, null)["ReturnValue"]);
                    if (code != 0) return new Result(State.Failed, "Le Store a répondu " + code);
                }
            return new Result(State.Done, "Lancé, le Store continue seul");
        }
    }

    public static class RestorePoint
    {
        /// <summary>Vrai si Windows a accepté. Windows peut réutiliser un point de moins de 24 h.</summary>
        public static bool Create()
        {
            try
            {
                using (var c = new ManagementClass(@"root\default", "SystemRestore", null))
                {
                    var p = c.GetMethodParameters("CreateRestorePoint");
                    p["Description"] = "Avant MAJ 3 Clics"; p["RestorePointType"] = 10; p["EventType"] = 100;
                    var code = Convert.ToUInt32(c.InvokeMethod("CreateRestorePoint", p, null)["ReturnValue"]);
                    Log.Write("Point de restauration : " + code);
                    return code == 0;
                }
            }
            catch (Exception ex) { Log.Write("Point de restauration impossible : " + ex.Message); return false; }
        }
    }
}
