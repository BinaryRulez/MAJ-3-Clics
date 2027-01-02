using System;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using BinaryRulez;
using Timer = System.Windows.Forms.Timer;

namespace Maj3Clics
{
    static class Program
    {
        public static Icon LoadIcon(int size)
        {
            using (var s = typeof(Program).Assembly.GetManifestResourceStream("app.ico")) return new Icon(s, size, size);
        }

        [STAThread]
        static int Main(string[] args)
        {
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Func<string, bool> has = a => args.Contains(a, StringComparer.OrdinalIgnoreCase);
            try
            {
#if DEMO
                return Run(true);
#else
                if (has("--install")) return Setup.Install(has("--quiet"), !has("--no-start"));
                if (has("--uninstall")) return Setup.Uninstall(has("--quiet"));
                if (has("--update")) return Update();
                int wu = Array.FindIndex(args, a => a.StartsWith("--windows-update", StringComparison.OrdinalIgnoreCase));
                if (wu >= 0) return WindowsUpdate(args[wu], args.Length > wu + 1 ? args[wu + 1] : "", ValueOf(args, "--user"), ValueOf(args, "--only")?.Split(','));
                if (has("--tray") || has("--show")) return Run(has("--show"));
                // Double-clic : l'appli installée s'ouvre par sa tâche, sans nouvelle question de Windows.
                return Setup.IsInstalledCopy ? Setup.OpenInstalled() : Setup.Install(false, true);
#endif
            }
            catch (Exception ex)
            {
                Log.Write("Erreur : " + ex);
                if (!has("--quiet")) MessageBox.Show("MAJ 3 Clics n'a pas pu démarrer : " + ex.Message, "MAJ 3 Clics", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }

        /// <summary>« --update », en administrateur : installe la dernière version sans passer par le menu.</summary>
        static int Update()
        {
            var version = Updater.Check();
            if (version != null) Updater.Launch(Updater.Download(version, Setup.Folder));
            return 0;
        }

        static string ValueOf(string[] args, string option)
        {
            int i = Array.FindIndex(args, a => a.Equals(option, StringComparison.OrdinalIgnoreCase));
            return i >= 0 && i + 1 < args.Length ? args[i + 1] : null;
        }

        /// <summary>
        /// « --windows-update on|off|status », en administrateur. « --only a,b » limite « on » et « off » à ces éléments.
        /// « status » écrit l'état et rend le nombre de blocages. Les autres rendent 0, 10 (redémarrer pour finir) ou 11 (incomplet).
        /// </summary>
        static int WindowsUpdate(string option, string what, string user, string[] only)
        {
            if (user != null && Regex.IsMatch(user, @"^S-1(-\d+)+$")) UpdateLock.UserSid = user;
            if (option.EndsWith("-system", StringComparison.OrdinalIgnoreCase)) return UpdateLock.RunSystemPart(what == "on", only);
            if (what == "status")
            {
                var parts = UpdateLock.Snapshot();
                foreach (var p in parts) Console.WriteLine($"{p.Health,-8} {p.Id,-17} {p.Detail}");
                return UpdateLock.CountBlocked(parts);
            }
            return what == "on" || what == "off" ? UpdateLock.Apply(what == "on", only) : 1;
        }

        static int Run(bool show)
        {
            using (var mutex = new Mutex(true, Setup.MutexName, out bool first))
            {
                if (!first)
                {
                    if (show && EventWaitHandle.TryOpenExisting(Setup.ShowEvent, out var ev)) using (ev) ev.Set();
                    return 0;
                }
                using (var g = Graphics.FromHwnd(IntPtr.Zero)) Theme.Scale = g.DpiX / 96f;
                using (var app = new TrayApp(show)) Application.Run(app);
                GC.KeepAlive(mutex);
                return 0;
            }
        }
    }

    /// <summary>L'icône près de l'horloge.</summary>
    sealed class TrayApp : ApplicationContext
    {
        readonly Icon _small = Program.LoadIcon(SystemInformation.SmallIconSize.Width), _large = Program.LoadIcon(128);
        readonly NotifyIcon _tray;
        readonly MainWindow _window;
        readonly Timer _daily = new Timer { Interval = 3 * 60 * 1000 };
        readonly EventWaitHandle _show, _quit;
        readonly RegisteredWaitHandle _showWait, _quitWait;
        readonly ToolStripMenuItem _search, _install;
        DateTime _last = DateTime.MinValue, _lastUpdate = DateTime.MinValue;
        readonly UpdateMenu _updates;

        public TrayApp(bool show)
        {
            _window = new MainWindow(_large);
            var ui = SynchronizationContext.Current;
            var menu = new ContextMenuStrip();
            _tray = new NotifyIcon { Icon = _small, Text = "MAJ 3 Clics", ContextMenuStrip = menu };
            _updates = new UpdateMenu(_tray, "MAJ 3 Clics", Updater.Current, FindUpdate, () => true)
            {
                Subject = () => " de MAJ 3 Clics",
                Obstacle = () => _window.Busy || _window.Uninstalling || _window.ChangingSettings ? "Attends la fin du travail en cours, puis réessaie." : null,
                Reason = Engine.Reason,
                LogError = (what, ex) => Log.Write("Nouvelle version : " + ex),
            };
            menu.Items.Add("Ouvrir MAJ 3 Clics", null, (s, e) => _window.BringUp()).Font = new Font(menu.Font, FontStyle.Bold);
            menu.Items.Add(_search = new ToolStripMenuItem("Rechercher", null, (s, e) => { _window.BringUp(); _window.StartSearch(); }));
            menu.Items.Add(_install = new ToolStripMenuItem("Tout mettre à jour", null, (s, e) => { _window.BringUp(); _window.StartInstall(); }) { Enabled = false });
            var windowsUpdate = menu.Items.Add("Windows Update…", null, (s, e) => OpenWindowsUpdate());
            menu.Opening += (s, e) => windowsUpdate.Text = UpdateLock.LooksBlocked ? "Windows Update (bloqué)…" : "Windows Update…";
            menu.Items.Add(new ToolStripSeparator());
            _updates.AddTo(menu.Items);
            var daily = new ToolStripMenuItem("La rechercher chaque jour") { Checked = Updater.Daily, CheckOnClick = true };
            daily.CheckedChanged += (s, e) => Updater.Daily = daily.Checked;
            menu.Items.Add(daily);
            menu.Items.Add("MAJ 3 Clics " + Updater.Current + " sur GitHub", null, (s, e) => MainWindow.Open(Updater.Site));
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Quitter", null, (s, e) => Quit(false));

            _tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) { if (_window.Visible) _window.Hide(); else _window.BringUp(); } };
            _tray.Visible = true;

            int ready = 0;
            _window.SearchFinished += n =>
            {
                ready = n; _last = DateTime.Now; _install.Enabled = n > 0;
                _tray.Text = n == 0 ? "MAJ 3 Clics : tout est à jour" : "MAJ 3 Clics : " + n + " à installer";
                if (n > 0 && !_window.Visible) Notify(n + (n > 1 ? " mises à jour prêtes." : " mise à jour prête.") + " Clique ici pour les installer.");
            };
            _window.InstallFinished += text => { ready = 0; _tray.Text = "MAJ 3 Clics"; if (!_window.Visible) Notify(text); };
            _window.UninstallFinished += (n, text) =>
            {
                if (!_window.Busy)
                {
                    ready = n; _install.Enabled = n > 0;
                    _tray.Text = n == 0 ? "MAJ 3 Clics" : "MAJ 3 Clics : " + n + " à installer";
                }
                if (!_window.Visible) Notify(text);
            };
            _window.StateChanged += () => { _search.Enabled = !_window.Busy; _install.Enabled = !_window.Busy && ready > 0; };

            _show = new EventWaitHandle(false, EventResetMode.AutoReset, Setup.ShowEvent);
            _quit = new EventWaitHandle(false, EventResetMode.AutoReset, Setup.QuitEvent);
            _showWait = ThreadPool.RegisterWaitForSingleObject(_show, (s, t) => ui.Post(_ => _window.BringUp(), null), null, Timeout.Infinite, false);
            _quitWait = ThreadPool.RegisterWaitForSingleObject(_quit, (s, t) => ui.Post(_ => Quit(true), null), null, Timeout.Infinite, false);

#if !DEMO
            // Recherche discrète peu après le démarrage, puis une fois par jour. N'installe jamais seule.
            _daily.Tick += (s, e) =>
            {
                _daily.Interval = 30 * 60 * 1000;
                Updater.CleanUp(Setup.Folder);
                if (Updater.Daily && !_window.Busy && DateTime.Now - _lastUpdate > TimeSpan.FromHours(24)) CheckUpdate();
                if (!_window.Visible && !_window.Busy && DateTime.Now - _last > TimeSpan.FromHours(24)) { _last = DateTime.Now; _window.StartSearch(); }
            };
            _daily.Start();
#endif
#if DEMO
            if (Environment.CommandLine.Contains("--windows-update")) { OpenWindowsUpdate(); return; }
#endif
            if (show) _window.BringUp();
        }

        void OpenWindowsUpdate() { _window.BringUp(); _window.ShowSettings(true); }

        void Notify(string text) => _updates.Notify("MAJ 3 Clics", text, ToolTipIcon.None, _window.BringUp);

        // ---------- Nouvelle version de l'appli elle-même ----------

        async void CheckUpdate()
        {
            _lastUpdate = DateTime.Now;
            await _updates.Search(false);
        }

        AppUpdate FindUpdate()
        {
            var version = Updater.Check();
            return version == null ? null : new AppUpdate(version, () =>
            {
                var file = Updater.Download(version, Setup.Folder);
                if (_window.Installing || _window.Uninstalling || _window.ChangingSettings) throw new InvalidOperationException("une installation est en cours.");
                Updater.Launch(file);
            });
        }

        void Quit(bool silent)
        {
            if (_window.Installing || _window.Uninstalling)
            {
                if (!silent) { _window.BringUp(); MessageBox.Show(_window, !_window.Installing ? "Une désinstallation est en cours. Attends qu'elle se termine." : "Une installation est en cours. Clique sur « Arrêter » et attends la fin de l'élément.", "MAJ 3 Clics"); }
                return;
            }
            if (_window.ChangingSettings) { if (!silent) OpenWindowsUpdate(); return; }
            _tray.Visible = false;
            _window.Hide();
            ExitThread();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                _showWait.Unregister(null); _quitWait.Unregister(null); _show.Dispose(); _quit.Dispose();
                _daily.Dispose(); _tray.Dispose(); _window.Dispose(); _small.Dispose(); _large.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
