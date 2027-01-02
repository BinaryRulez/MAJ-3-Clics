using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading;

namespace Maj3Clics
{
    public sealed class Entry
    {
        public readonly IProvider Provider;
        public readonly UpdateItem Item;
        public Entry(IProvider p, UpdateItem i) { Provider = p; Item = i; }
    }

    public sealed class InstallSummary { public int Done, Failed, Total; public bool Stopped, Reboot, RestorePoint; }

    /// <summary>Recherche puis installation, sans rien savoir de l'écran.</summary>
    public static class Engine
    {
        static IEnumerable<IProvider> Providers()
        {
#if DEMO
            return Demo.Providers();
#else
            var nvidia = new NvidiaProvider();
            var intel = new IntelProvider();
            // Les fabricants passent avant Windows Update, qui saute alors leurs pilotes plus anciens.
            return new IProvider[] { new WingetProvider(), new StoreProvider(), nvidia, intel, new WindowsUpdateProvider
                { VendorDisplayDrivers = () => new[] { nvidia.Answered ? "NVIDIA" : null, intel.Answered ? "Intel" : null }.Where(v => v != null) } };
#endif
        }

        public static string Reason(Exception ex) => (ex is AggregateException a ? a.GetBaseException() : ex.InnerException ?? ex).Message;

        public static List<Entry> Scan(Action<string> step)
        {
            Log.Write("=== Recherche, version " + typeof(Engine).Assembly.GetName().Version.ToString(3) + " ===");
            var found = new List<Entry>();
            foreach (var p in Providers())
            {
                step(p.Name);
                Log.Copy = new StringBuilder();
                try { found.AddRange(p.Scan().Select(i => new Entry(p, i))); }
                catch (Exception ex)
                {
                    Log.Write(p.Name + " : " + ex);
                    var bad = new UpdateItem { Group = p.Name, Title = p.Name, Installable = false, Selected = false, State = State.Failed, Message = "Non vérifié : " + Reason(ex) };
                    bad.Detail = Report.Build("Recherche", bad, bad.Message, Log.Copy.ToString());
                    found.Add(new Entry(p, bad));
                }
                finally { Log.Copy = null; }
            }
            foreach (var f in found) Log.Write("Trouvé : " + f.Item.Title + " | " + f.Item.Current + " -> " + f.Item.Available + (f.Item.Installable ? "" : " (non installable)") + (f.Item.Selected ? "" : " (non coché)"));
            return found;
        }

        /// <summary>Un seul programme installé ou retiré à la fois : Windows Installer refuse les autres.</summary>
        static readonly SemaphoreSlim Gate = new SemaphoreSlim(1);

        public static Result Uninstall(Entry e, Action<string> progress)
        {
            while (!Gate.Wait(500)) progress("Désinstallation en attente");
            Log.Copy = new StringBuilder();
            Log.Write("=== Désinstallation : " + e.Item.Title + " " + e.Item.Current + " ===");
            Native.KeepAwake(true);
            Result r;
            try { r = ((IUninstaller)e.Provider).Uninstall(e.Item, progress); }
            catch (Exception ex) { Log.Write(e.Item.Title + " : " + ex); r = new Result(State.Failed, Reason(ex)); }
            finally { Native.KeepAwake(false); Gate.Release(); }
            Log.Write(e.Item.Title + " : " + r.State + ", " + r.Message);
            if (r.State == State.Failed) e.Item.Detail = Report.Build("Désinstallation", e.Item, r.Message, Log.Copy.ToString());
            Log.Copy = null;
            return r;
        }

        /// <param name="changed">Élément modifié, rang, avancement de l'élément en % (-1 si inconnu).</param>
        public static InstallSummary Install(List<Entry> entries, Func<bool> stop, Action<string> step, Action<Entry, int, int> changed)
        {
            var sum = new InstallSummary { Total = entries.Count };
            Log.Write("=== Installation de " + entries.Count + " éléments ===");
            Native.KeepAwake(true);
            try
            {
                step("Création d'un point de restauration");
#if DEMO
                sum.RestorePoint = true;
#else
                sum.RestorePoint = RestorePoint.Create();
#endif
                var ordered = entries.OrderBy(e => e.Item.Order).ToList();
                for (int n = 0; n < ordered.Count; n++)
                {
                    if (stop()) { sum.Stopped = true; break; }
                    var e = ordered[n];
                    int rank = n;
                    Action<string, int> progress = (msg, pct) =>
                    {
                        e.Item.State = State.Running; e.Item.Problem = false; e.Item.Detail = null;
                        e.Item.Message = pct >= 0 ? msg + ", " + pct + " %" : msg;
                        changed(e, rank, pct);
                    };
                    step(e.Item.Title);
                    progress("Préparation", -1);
                    while (!Gate.Wait(500))
                    {
                        if (stop()) { sum.Stopped = true; break; }
                        progress("Attend la fin de la désinstallation", -1);
                    }
                    if (sum.Stopped) { e.Item.State = State.Waiting; e.Item.Message = ""; changed(e, rank, 0); break; }
                    Result r;
                    Log.Copy = new StringBuilder();
                    try { r = e.Provider.Install(e.Item, progress); }
                    catch (Exception ex) { Log.Write(e.Item.Title + " : " + ex); r = new Result(State.Failed, Reason(ex)); }
                    finally { Gate.Release(); }
                    Log.Write(e.Item.Title + " : " + r.State + ", " + r.Message);
                    if (r.State == State.Failed) e.Item.Detail = Report.Build("Mise à jour", e.Item, r.Message, Log.Copy.ToString());
                    Log.Copy = null;
                    e.Item.State = r.State; e.Item.Message = r.Message;
                    if (r.State == State.Done || r.State == State.NeedsReboot) sum.Done++;
                    if (r.State == State.Failed) sum.Failed++;
                    if (r.State == State.NeedsReboot) sum.Reboot = true;
                    changed(e, rank, 100);
                }
#if !DEMO
                sum.Reboot |= WindowsUpdateProvider.RebootPending();
#endif
            }
            finally { Native.KeepAwake(false); }
            return sum;
        }
    }
}
