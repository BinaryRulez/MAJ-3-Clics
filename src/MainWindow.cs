using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace Maj3Clics
{
    /// <summary>La fenêtre : un seul grand bouton, qui devient Rechercher, Tout mettre à jour puis Redémarrer.
    /// Un second bouton, plus discret, relance la recherche quand le grand sert à autre chose.</summary>
    sealed class MainWindow : Form
    {
        enum Step { Search, Searching, Install, Installing, Reboot, Finished }

        const int W = 480, H = 720, Pad = 24;
        readonly Ring _ring = new Ring();
        readonly PillButton _main = new PillButton(), _again = new PillButton { Quiet = true };
        readonly CardList _list = new CardList();
        readonly LinkLabel _journal = new LinkLabel();
        readonly Font _brand = Theme.Font(15, FontStyle.Regular, true), _headline = Theme.Font(24, FontStyle.Regular, true), _text = Theme.Font(13.5f);
        readonly Image _picture;
        List<Entry> _entries = new List<Entry>();
        Step _step = Step.Search;
        string _head = "Prêt", _detail = "";
        bool _hoverClose;
        /// <summary>Un redémarrage est attendu : une nouvelle recherche ne doit pas le faire oublier.</summary>
        bool _reboot;
        volatile bool _stop;

        public bool Busy => _step == Step.Searching || _step == Step.Installing;
        public bool Installing => _step == Step.Installing;
        /// <summary>Nombre de mises à jour prêtes après une recherche.</summary>
        public event Action<int> SearchFinished;
        public event Action<string> InstallFinished;
        public event Action StateChanged;

        public MainWindow(Icon icon)
        {
            Text = "MAJ 3 Clics"; Icon = icon;
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            BackColor = Theme.Back; ForeColor = Theme.Text; DoubleBuffered = true; KeyPreview = true;
            var area = Screen.PrimaryScreen.WorkingArea;
            ClientSize = new Size(Theme.S(W), Math.Min(Theme.S(H), area.Height - Theme.S(24)));

            using (var big = new Icon(icon, 128, 128)) _picture = big.ToBitmap();
            _ring.Picture = _picture;
            _ring.Bounds = new Rectangle((ClientSize.Width - Theme.S(136)) / 2, Theme.S(62), Theme.S(136), Theme.S(136));
            _main.Bounds = new Rectangle(Theme.S(Pad), Theme.S(280), ClientSize.Width - 2 * Theme.S(Pad), Theme.S(54));
            _main.Font = Theme.Font(17, FontStyle.Regular, true);
            _again.Bounds = new Rectangle((ClientSize.Width - Theme.S(220)) / 2, Theme.S(344), Theme.S(220), Theme.S(36));
            _again.Font = Theme.Font(13.5f, FontStyle.Regular, true);
            _again.Text = _again.AccessibleName = "Rechercher à nouveau";
            _journal.Text = "Journal"; _journal.Font = Theme.Font(12.5f); _journal.AutoSize = true;
            _journal.LinkColor = Theme.Dim; _journal.ActiveLinkColor = Theme.Text; _journal.LinkBehavior = LinkBehavior.HoverUnderline;
            _journal.Location = new Point(Theme.S(Pad), ClientSize.Height - Theme.S(34));
            _journal.LinkClicked += (s, e) => Open(Log.FilePath);
            Controls.AddRange(new Control[] { _ring, _main, _again, _list, _journal });

            _main.Click += (s, e) => OnMain();
            _again.Click += (s, e) => { _main.Focus(); StartSearch(); };
            _list.Toggled += OnToggled;
            Show(Step.Search, "Prêt", "Un clic pour tout vérifier : Windows, pilotes et applis.");
        }

        protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ClassStyle |= 0x20000; return p; } } // ombre

        /// <summary>S'ouvre près de l'horloge, comme les panneaux de Windows.</summary>
        public void BringUp()
        {
            if (!Visible)
            {
                var a = Screen.PrimaryScreen.WorkingArea;
                Location = new Point(a.Right - Width - Theme.S(12), a.Bottom - Height - Theme.S(12));
                Show();
            }
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            Activate();
            _main.Focus();
        }

        void OnMain()
        {
            switch (_step)
            {
                case Step.Search: case Step.Finished: StartSearch(); break;
                case Step.Install: StartInstall(); break;
                case Step.Installing:
                    _stop = true; _main.Enabled = false; _main.Text = "Arrêt après cet élément…"; break;
                case Step.Reboot: Reboot(); break;
            }
        }

        void Show(Step step, string head, string detail)
        {
            _step = step; _head = head; _detail = detail;
            _main.Enabled = step != Step.Searching;
            _main.Quiet = step == Step.Installing;
            _list.Locked = Busy;
            // Pas de relecture de _again.Visible : il répond toujours faux quand la fenêtre est cachée.
            bool again = step == Step.Install || step == Step.Reboot;
            _again.Visible = again;
            int top = Theme.S(again ? 394 : 354);
            _list.Bounds = new Rectangle(Theme.S(Pad), top, ClientSize.Width - 2 * Theme.S(Pad), ClientSize.Height - Theme.S(48) - top);
            int n = Ready().Count;
            _main.Text = step == Step.Searching ? "Recherche en cours…" : step == Step.Install ? (n > 1 ? "Tout mettre à jour (" + n + ")" : "Mettre à jour")
                : step == Step.Installing ? "Arrêter" : step == Step.Reboot ? "Redémarrer le PC" : step == Step.Finished ? "Vérifier à nouveau" : "Rechercher";
            _main.AccessibleName = _main.Text;
            bool failed = _entries.Any(e => e.Item.State == State.Failed);
            if (step == Step.Searching) _ring.Set(-1, Theme.Blue, true);
            else if (step == Step.Installing) _ring.Set(Math.Max(0, _ring.Value), Theme.Green, true);
            else if (step == Step.Search) _ring.Set(0, Theme.Green, false);
            else _ring.Set(1, step == Step.Install ? Theme.Blue : failed || step == Step.Reboot ? Theme.Amber : Theme.Green, false);
            _list.Invalidate(); _main.Invalidate(); Invalidate();
            StateChanged?.Invoke();
        }

        List<Entry> Ready() => _entries.Where(e => e.Item.Selected && e.Item.Installable && e.Item.State == State.Waiting).ToList();

        // ---------- Recherche ----------

        public void StartSearch()
        {
            if (Busy) return;
            _entries = new List<Entry>();
            _list.EmptyText = ""; _list.SetRows(_entries);
            Show(Step.Searching, "Recherche…", "Compte environ une minute.");
            Worker(() =>
            {
                var found = Engine.Scan(name => Ui(() => { _detail = "Vérification : " + name; Invalidate(); }));
                Ui(() =>
                {
                    // Prêt d'abord, puis les choix facultatifs, puis les problèmes.
                    _entries = found.OrderBy(e => e.Item.State == State.Failed ? 2 : e.Item.Selected ? 0 : 1).ToList();
                    _list.EmptyText = "Rien à installer. Reviens quand tu veux, je vérifie aussi une fois par jour.";
                    _list.SetRows(_entries);
                    ShowReady();
                    SearchFinished?.Invoke(Ready().Count);
                });
            });
        }

        void ShowReady()
        {
            int n = Ready().Count, bad = _entries.Count(e => e.Item.State == State.Failed);
            string problems = bad > 0 ? bad + (bad > 1 ? " vérifications ont échoué, voir la liste." : " vérification a échoué, voir la liste.") : null;
            if (n > 0) Show(Step.Install, n + (n > 1 ? " mises à jour prêtes" : " mise à jour prête"), problems ?? "Un clic installe tout ce qui est activé.");
            else if (_reboot) Show(Step.Reboot, "Redémarrage nécessaire", problems ?? "Rien d'autre à installer. Enregistre ton travail, puis redémarre.");
            else Show(Step.Finished, bad > 0 ? "Vérification incomplète" : "Tout est à jour", problems ?? "Vérifié à " + DateTime.Now.ToString("HH:mm") + ".");
        }

        void OnToggled(Entry e)
        {
            var it = e.Item;
            if (!it.Selected && it.Firmware && MessageBox.Show(this,
                "Une mise à jour du BIOS coupée en route peut empêcher le PC de démarrer.\n\nGarde le PC branché et ne l'éteins pas, même si l'écran reste noir plusieurs minutes. Elle se termine au redémarrage.\n\nL'ajouter quand même ?",
                "Mise à jour du BIOS", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            it.Selected = !it.Selected;
            ShowReady();
        }

        // ---------- Installation ----------

        public void StartInstall()
        {
            var ready = Ready();
            if (Busy || ready.Count == 0) return;
#if !DEMO
            var power = SystemInformation.PowerStatus;
            if (power.PowerLineStatus == PowerLineStatus.Offline)
            {
                BringUp();
                _detail = "Branche le PC sur secteur, puis clique à nouveau."; Invalidate();
                return;
            }
            if (ready.Any(e => e.Item.Firmware) && power.BatteryLifePercent < .3f)
            {
                BringUp();
                _detail = "Batterie sous 30 % : attends un peu pour le BIOS, ou désactive-le."; Invalidate();
                return;
            }
#endif
            _stop = false;
            _ring.Value = 0;
            Show(Step.Installing, "Installation…", "Garde le PC branché. L'écran peut clignoter.");
            Worker(() =>
            {
                var sum = Engine.Install(ready, () => _stop, name => Ui(() => { _detail = name; Invalidate(); }), (e, rank, pct) => Ui(() =>
                {
                    _head = "Installation " + (rank + 1) + " sur " + ready.Count;
                    _ring.Value = (rank + Math.Max(0, pct) / 100f) / ready.Count;
                    _list.Reveal(e); Invalidate();
                }));
                Ui(() =>
                {
                    _reboot |= sum.Reboot;
                    string head = sum.Stopped ? "Arrêté" : sum.Failed > 0 ? "Terminé, " + sum.Failed + " en échec" : "Terminé";
                    string text = sum.Done + " sur " + sum.Total + (sum.Done > 1 ? " installées. " : " installée. ") + (_reboot ? "Enregistre ton travail, puis redémarre." : "Pas besoin de redémarrer.");
                    if (!sum.RestorePoint) Log.Write("Installation faite sans nouveau point de restauration.");
                    Show(_reboot ? Step.Reboot : Step.Finished, head, text);
                    InstallFinished?.Invoke(head + ". " + text);
                });
            });
        }

        void Reboot()
        {
            if (MessageBox.Show(this, "Redémarrer maintenant ? Enregistre ton travail avant.", Text, MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
#if !DEMO
            Runner.Run(System.IO.Path.Combine(Environment.SystemDirectory, "shutdown.exe"), "/r /t 5", 1);
#endif
        }

        // ---------- Fenêtre ----------

        Rectangle CloseBox => new Rectangle(ClientSize.Width - Theme.S(52), Theme.S(8), Theme.S(40), Theme.S(36));

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Theme.Smooth(g);
            using (var pen = new Pen(Theme.Line)) g.DrawRectangle(pen, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            g.DrawImage(_picture, Theme.S(18), Theme.S(15), Theme.S(22), Theme.S(22));
            Theme.Write(g, "MAJ 3 Clics", _brand, Theme.Text, new Rectangle(Theme.S(50), Theme.S(12), Theme.S(240), Theme.S(28)));
            var c = CloseBox;
            if (_hoverClose) Theme.Fill(g, c, Theme.S(10), Theme.CardHover);
            using (var pen = new Pen(_hoverClose ? Theme.Text : Theme.Dim, Theme.S(1.6f)))
            {
                float m = Theme.S(5), cx = c.X + c.Width / 2f, cy = c.Y + c.Height / 2f;
                g.DrawLine(pen, cx - m, cy - m, cx + m, cy + m); g.DrawLine(pen, cx - m, cy + m, cx + m, cy - m);
            }
            int w = ClientSize.Width - 2 * Theme.S(Pad);
            Theme.Write(g, _head, _headline, Theme.Text, new Rectangle(Theme.S(Pad), Theme.S(206), w, Theme.S(34)), TextFormatFlags.HorizontalCenter);
            Theme.Write(g, _detail, _text, Theme.Dim, new Rectangle(Theme.S(Pad), Theme.S(242), w, Theme.S(24)), TextFormatFlags.HorizontalCenter);
            Theme.Write(g, "Version " + typeof(MainWindow).Assembly.GetName().Version.ToString(3), _text, Theme.Dim,
                new Rectangle(ClientSize.Width / 2, ClientSize.Height - Theme.S(38), ClientSize.Width / 2 - Theme.S(Pad), Theme.S(24)), TextFormatFlags.Right);
        }

        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left && !CloseBox.Contains(e.Location) && e.Y < Theme.S(52)) { ReleaseCapture(); SendMessage(Handle, 0xA1, (IntPtr)2, IntPtr.Zero); }
            base.OnMouseDown(e);
        }
        protected override void OnMouseClick(MouseEventArgs e) { if (CloseBox.Contains(e.Location)) Hide(); base.OnMouseClick(e); }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            bool h = CloseBox.Contains(e.Location);
            if (h != _hoverClose) { _hoverClose = h; Invalidate(CloseBox); }
            base.OnMouseMove(e);
        }
        protected override void OnMouseLeave(EventArgs e) { _hoverClose = false; Invalidate(CloseBox); base.OnMouseLeave(e); }
        protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Escape) Hide(); base.OnKeyDown(e); }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            // Fermer range l'appli près de l'horloge ; « Quitter » est dans son menu.
            if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); }
            base.OnFormClosing(e);
        }

        public static void Open(string target)
        {
            // Par l'Explorateur, pour ne rien ouvrir avec les droits administrateur.
            try { using (Process.Start("explorer.exe", "\"" + target + "\"")) { } }
            catch (Exception ex) { Log.Write("Ouverture impossible : " + ex.Message); }
        }

        void Ui(Action a) { if (!IsDisposed && IsHandleCreated) try { BeginInvoke(a); } catch (InvalidOperationException) { } }

        void Worker(Action a)
        {
            var h = Handle; // crée la fenêtre même cachée, pour que Ui() fonctionne
            new Thread(() =>
            {
                try { a(); }
                catch (Exception ex)
                {
                    Log.Write("Erreur inattendue : " + ex);
                    Ui(() => Show(Step.Search, "Erreur inattendue", Engine.Reason(ex)));
                }
            }) { IsBackground = true }.Start();
        }

        protected override void Dispose(bool disposing)
        {
            base.Dispose(disposing);
            if (disposing) { _picture.Dispose(); _brand.Dispose(); _headline.Dispose(); _text.Dispose(); }
        }
    }
}
