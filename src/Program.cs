using System;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Threading;
using System.Windows.Forms;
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
                if (has("--install")) return Setup.Install(has("--quiet"));
                if (has("--uninstall")) return Setup.Uninstall(has("--quiet"));
                if (has("--tray") || has("--show")) return Run(has("--show"));
                // Double-clic : l'appli installée s'ouvre par sa tâche, sans nouvelle question de Windows.
                return Setup.IsInstalledCopy ? Setup.OpenInstalled() : Setup.Install(false);
#endif
            }
            catch (Exception ex)
            {
                Log.Write("Erreur : " + ex);
                if (!has("--quiet")) MessageBox.Show("MAJ 3 Clics n'a pas pu démarrer : " + ex.Message, "MAJ 3 Clics", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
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
        DateTime _last = DateTime.MinValue;

        public TrayApp(bool show)
        {
            _window = new MainWindow(_large);
            var ui = SynchronizationContext.Current;
            var menu = new ContextMenuStrip();
            menu.Items.Add("Ouvrir MAJ 3 Clics", null, (s, e) => _window.BringUp()).Font = new Font(menu.Font, FontStyle.Bold);
            menu.Items.Add(_search = new ToolStripMenuItem("Rechercher", null, (s, e) => { _window.BringUp(); _window.StartSearch(); }));
            menu.Items.Add(_install = new ToolStripMenuItem("Tout mettre à jour", null, (s, e) => { _window.BringUp(); _window.StartInstall(); }) { Enabled = false });
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Quitter", null, (s, e) => Quit(false));

            _tray = new NotifyIcon { Icon = _small, Text = "MAJ 3 Clics", ContextMenuStrip = menu };
            _tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) { if (_window.Visible) _window.Hide(); else _window.BringUp(); } };
            _tray.BalloonTipClicked += (s, e) => _window.BringUp();
            _tray.Visible = true;

            int ready = 0;
            _window.SearchFinished += n =>
            {
                ready = n; _last = DateTime.Now; _install.Enabled = n > 0;
                _tray.Text = n == 0 ? "MAJ 3 Clics : tout est à jour" : "MAJ 3 Clics : " + n + " à installer";
                if (n > 0 && !_window.Visible) Notify(n + (n > 1 ? " mises à jour prêtes." : " mise à jour prête.") + " Clique ici pour les installer.");
            };
            _window.InstallFinished += text => { ready = 0; _tray.Text = "MAJ 3 Clics"; if (!_window.Visible) Notify(text); };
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
                if (!_window.Visible && !_window.Busy && DateTime.Now - _last > TimeSpan.FromHours(24)) { _last = DateTime.Now; _window.StartSearch(); }
            };
            _daily.Start();
#endif
            if (show) _window.BringUp();
        }

        void Notify(string text) => _tray.ShowBalloonTip(6000, "MAJ 3 Clics", text, ToolTipIcon.None);

        void Quit(bool silent)
        {
            if (_window.Installing)
            {
                if (!silent) { _window.BringUp(); MessageBox.Show(_window, "Une installation est en cours. Clique sur « Arrêter » et attends la fin de l'élément.", "MAJ 3 Clics"); }
                return;
            }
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
