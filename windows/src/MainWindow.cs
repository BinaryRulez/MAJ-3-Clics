using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Threading;
using System.Windows.Forms;

namespace Maj3Clics
{
    /// <summary>La fenêtre : un seul grand bouton, qui devient Rechercher, Tout mettre à jour puis Redémarrer.
    /// Un second bouton, plus discret, relance la recherche quand le grand sert à autre chose.
    /// À gauche les applis et les pilotes, à droite Windows, puis les réglages de Windows Update quand on les demande.</summary>
    sealed class MainWindow : Flyout
    {
        enum Step { Search, Searching, Install, Installing, Reboot, Finished }

        const int W = 828, H = 720, MinH = 480, Settings = 460, Pad = 24, Gap = 20, Lists = 254;
        readonly Ring _ring = new Ring();
        readonly PillButton _main = new PillButton(), _again = new PillButton { Quiet = true };
        readonly CardList _apps = new CardList { AccessibleName = "Applis et pilotes" }, _windows = new CardList { AccessibleName = "Windows" };
        readonly PillButton _toggle = new PillButton { Quiet = true }, _allApps = new PillButton { Quiet = true, Visible = false }, _allWindows = new PillButton { Quiet = true, Visible = false };
        readonly UpdatePanel _settings = new UpdatePanel { Visible = false };
        readonly ContextMenuStrip _menu = new ContextMenuStrip();
        bool _open;
        readonly LinkLabel _journal = new LinkLabel();
        readonly Font _headline = Theme.Font(24, FontStyle.Regular, true), _text = Theme.Font(13.5f), _column = Theme.Font(16, FontStyle.Regular, true);
        List<Entry> _entries = new List<Entry>();
        Step _step = Step.Search;
        string _head = "Prêt", _detail = "";
        /// <summary>Un redémarrage est attendu : une nouvelle recherche ne doit pas le faire oublier.</summary>
        bool _reboot;
        volatile bool _stop;

        public bool Busy => _step == Step.Searching || _step == Step.Installing;
        /// <summary>Vrai pendant un blocage ou un rétablissement de Windows Update : ne pas fermer l'appli.</summary>
        public bool ChangingSettings => _settings.Changing;
        public bool Installing => _step == Step.Installing;
        /// <summary>Vrai tant qu'un programme est en train d'être retiré : l'appli reste utilisable, mais ne doit pas se fermer.</summary>
        public bool Uninstalling => _removing > 0;
        int _removing;
        /// <summary>Nombre de mises à jour prêtes après une recherche.</summary>
        public event Action<int> SearchFinished;
        public event Action<string> InstallFinished;
        /// <summary>Nombre de mises à jour encore prêtes, et résultat en une phrase.</summary>
        public event Action<int, string> UninstallFinished;
        public event Action StateChanged;

        public MainWindow(Icon icon) : base(icon, "MAJ 3 Clics", W, H, MinH)
        {
            _ring.Picture = Picture;
            _main.Font = Theme.Font(17, FontStyle.Regular, true);
            _toggle.Font = _allApps.Font = _allWindows.Font = Theme.Font(12.5f, FontStyle.Regular, true);
            _again.Font = Theme.Font(13.5f, FontStyle.Regular, true);
            _again.Text = _again.AccessibleName = "Rechercher à nouveau";
            _journal.Text = "Journal"; _journal.Font = Theme.Font(12.5f); _journal.AutoSize = true;
            _journal.LinkColor = Theme.Dim; _journal.ActiveLinkColor = Theme.Text; _journal.LinkBehavior = LinkBehavior.HoverUnderline;
            _journal.LinkClicked += (s, e) => Open(Log.FilePath);
            Controls.AddRange(new Control[] { _ring, _main, _again, _allApps, _apps, _allWindows, _toggle, _windows, _journal, _settings });
            FirstFocus = _main;

            _main.Click += (s, e) => OnMain();
            _again.Click += (s, e) => { _main.Focus(); StartSearch(); };
            _apps.Toggled += OnToggled; _windows.Toggled += OnToggled;
            _apps.MenuWanted += ShowMenu; _windows.MenuWanted += ShowMenu;
            _allApps.Click += (s, e) => ToggleAll(false);
            _allWindows.Click += (s, e) => ToggleAll(true);
            _toggle.Click += (s, e) => ShowSettings(!_open);
            _settings.Elsewhere = () => Busy;
            _apps.EmptyText = "Les applis et les pilotes à mettre à jour s'afficheront ici.";
            _windows.EmptyText = "Les mises à jour de Windows s'afficheront ici.";
            ShowSettings(false);
            Show(Step.Search, "Prêt", "Un clic pour tout vérifier : Windows, pilotes et applis.");
        }

        // ---------- Colonnes ----------

        /// <summary>Ouvre ou ferme la troisième colonne. La fenêtre s'élargit vers la gauche si la place manque à droite.</summary>
        public void ShowSettings(bool open)
        {
            _toggle.Text = open ? "Fermer" : "Réglages";
            _toggle.AccessibleName = open ? "Fermer les réglages" : "Réglages Windows Update";
            if (open != _open)
            {
                _open = open;
                var a = Screen.FromControl(this).WorkingArea;
                int right = Right, w = Math.Min(Theme.S(open ? W + Gap + Settings : W), a.Width - Theme.S(24));
                _settings.Visible = open;
                SetBounds(Math.Max(a.Left + Theme.S(12), right - w), Top, w, Height);
                PerformLayout();
            }
            if (open) _settings.Check();
        }

        /// <summary>Largeur d'une des deux colonnes de mises à jour.</summary>
        int Column => (ClientSize.Width - 2 * Theme.S(Pad) - Theme.S(Gap) - (_open ? SettingsWidth + Theme.S(Gap) - Theme.S(Pad) : 0)) / 2;
        int SettingsWidth => Math.Min(Theme.S(Settings + Pad), ClientSize.Width * 2 / 5);
        /// <summary>Largeur des deux colonnes de mises à jour ensemble.</summary>
        int Both => 2 * Column + Theme.S(Gap);
        int HeadX => Theme.S(Pad + 136 + 24);

        protected override void OnLayout(LayoutEventArgs e)
        {
            base.OnLayout(e);
            int x = Theme.S(Pad), col = Column, second = x + col + Theme.S(Gap), top = Theme.S(Lists), h = Math.Max(0, ClientSize.Height - Theme.S(48) - top);
            _ring.Bounds = new Rectangle(x, Theme.S(58), Theme.S(136), Theme.S(136));
            int room = x + Both - HeadX, main = Math.Min(Theme.S(320), (room - Theme.S(12)) * 3 / 5);
            _main.Bounds = new Rectangle(HeadX, Theme.S(136), main, Theme.S(50));
            _again.Bounds = new Rectangle(HeadX + main + Theme.S(12), Theme.S(143), Math.Min(Theme.S(200), room - main - Theme.S(12)), Theme.S(36));
            _apps.Bounds = new Rectangle(x, top, col, h);
            _windows.Bounds = new Rectangle(second, top, col, h);
            int y = top - Theme.S(42), line = Theme.S(32), settings = Theme.S(84), all = Theme.S(122), gap = Theme.S(8);
            _toggle.Bounds = new Rectangle(second + col - settings, y, settings, line);
            _allWindows.Bounds = new Rectangle(_toggle.Left - gap - all, y, all, line);
            _allApps.Bounds = new Rectangle(x + col - all, y, all, line);
            _journal.Location = new Point(x, ClientSize.Height - Theme.S(34));
            int panel = x + Both + Theme.S(Gap), edge = Theme.S(8);
            _settings.Bounds = new Rectangle(panel, Theme.S(52), Math.Max(0, ClientSize.Width - panel - 1), Math.Max(0, ClientSize.Height - Theme.S(52) - edge));
        }

        static bool IsWindows(Entry e) => e.Item.Group.StartsWith("Windows", StringComparison.Ordinal);

        void SetRows()
        {
            _windows.SetRows(_entries.Where(IsWindows).ToList());
            _apps.SetRows(_entries.Where(e => !IsWindows(e)).ToList());
        }

        void OnMain()
        {
            switch (_step)
            {
                case Step.Search: case Step.Finished: StartSearch(); break;
                case Step.Install: StartInstall(); break;
                case Step.Installing:
                    Stop(); break;
                case Step.Reboot: Reboot(); break;
            }
        }

        /// <summary>L'élément commencé va jusqu'au bout : le couper pourrait laisser un programme à moitié installé.</summary>
        void Stop()
        {
            _stop = true;
            _apps.Stopping = _windows.Stopping = true;
            _main.Enabled = false; _main.Text = _main.AccessibleName = "Arrêt en cours…";
            _again.Visible = false;
            bool started = _entries.Any(e => e.Item.State == State.Running && !e.Item.Removing);
            int left = Ready().Count;
            _stopText = (started ? "La mise à jour déjà commencée se termine, puis tout s'arrête." : "La préparation se termine, puis tout s'arrête.")
                + (left > 1 ? " Les " + left + " suivantes ne se feront pas." : left == 1 ? " La suivante ne se fera pas." : "");
            _apps.Invalidate(); _windows.Invalidate(); Invalidate();
        }
        string _stopText = "";

        void Show(Step step, string head, string detail)
        {
            _step = step; _head = head; _detail = detail;
            _main.Enabled = step != Step.Searching && (step != Step.Install || Ready().Count > 0);
            _main.Quiet = step == Step.Installing;
            _apps.Locked = _windows.Locked = Busy;
            _apps.Installing = _windows.Installing = Installing;
            _apps.Stopping = _windows.Stopping = false; _stopText = "";
            _settings.FollowWork();
            // Pas de relecture de _again.Visible : il répond toujours faux quand la fenêtre est cachée.
            bool again = step == Step.Install || step == Step.Installing || step == Step.Reboot;
            _again.Visible = again; _again.Enabled = !Busy;
            int n = Ready().Count;
            _main.Text = step == Step.Searching ? "Recherche en cours…" : step == Step.Install ? (n < 2 ? "Mettre à jour" : Waiting(e => !e.Item.Firmware).All(e => e.Item.Selected) ? "Tout mettre à jour (" + n + ")" : "Mettre à jour (" + n + ")")
                : step == Step.Installing ? "Arrêter" : step == Step.Reboot ? "Redémarrer le PC" : step == Step.Finished ? "Vérifier à nouveau" : "Rechercher";
            _main.AccessibleName = _main.Text;
            ShowAll(_allApps, "Applis et pilotes", Waiting(e => !IsWindows(e)));
            ShowAll(_allWindows, "Windows", Waiting(IsWindows));
            bool failed = _entries.Any(e => e.Item.State == State.Failed || e.Item.Problem);
            if (step == Step.Searching) _ring.Set(-1, Theme.Blue, true);
            else if (step == Step.Installing) _ring.Set(Math.Max(0, _ring.Value), Theme.Green, true);
            else if (step == Step.Search) _ring.Set(0, Theme.Green, false);
            else _ring.Set(1, step == Step.Install ? Theme.Blue : failed || step == Step.Reboot ? Theme.Amber : Theme.Green, false);
            _apps.Invalidate(); _windows.Invalidate(); _main.Invalidate(); Invalidate();
            StateChanged?.Invoke();
        }

        /// <summary>Les mises à jour qui ont un interrupteur, activé ou non.</summary>
        List<Entry> Waiting(Func<Entry, bool> which) => _entries.Where(e => e.Item.Installable && e.Item.State == State.Waiting && which(e)).ToList();
        List<Entry> Ready() => Waiting(e => e.Item.Selected);

        // ---------- Recherche ----------

        public void StartSearch()
        {
            if (Busy || Waiting()) return;
            // Un programme en train d'être retiré garde sa ligne pendant et après la recherche.
            var kept = _entries.Where(e => e.Item.Removing).ToList();
            _entries = kept.ToList();
            _apps.EmptyText = _windows.EmptyText = ""; SetRows();
            Show(Step.Searching, "Recherche…", "Compte environ une minute.");
            Worker(() =>
            {
                var found = Engine.Scan(name => Ui(() => { _detail = "Vérification : " + name; Invalidate(); }));
                Ui(() =>
                {
                    // Prêt d'abord, puis les choix facultatifs, puis les problèmes.
                    Func<Entry, Entry, bool> same = (a, b) => a.Provider.Name == b.Provider.Name && Equals(a.Item.Tag ?? a.Item.Title, b.Item.Tag ?? b.Item.Title);
                    _entries = found.Where(e => !kept.Any(k => same(k, e))).Concat(kept.Where(_entries.Contains)).OrderBy(e => e.Item.State == State.Failed ? 2 : e.Item.Selected ? 0 : 1).ToList();
                    _apps.EmptyText = "Applis et pilotes à jour.";
                    _windows.EmptyText = "Windows est à jour.";
                    SetRows();
                    ShowReady();
                    SearchFinished?.Invoke(Ready().Count);
                });
            });
        }

        bool Waiting()
        {
            if (!_settings.Changing) return false;
            _detail = "Attends la fin du changement de Windows Update."; Invalidate();
            return true;
        }

        void ShowAll(PillButton button, string column, List<Entry> entries)
        {
            button.Visible = _step != Step.Searching && entries.Count > 0; button.Enabled = !Busy;
            button.Text = entries.Any(e => e.Item.Selected) ? "Tout désactiver" : "Tout activer";
            button.AccessibleName = button.Text + ", " + column;
            button.Invalidate();
        }

        /// <summary>Désactive toute la colonne si une mise à jour y est activée, sinon l'active en entier.</summary>
        void ToggleAll(bool windows)
        {
            if (Busy) return;
            var entries = Waiting(e => IsWindows(e) == windows);
            bool on = !entries.Any(e => e.Item.Selected);
            bool firmware = on && entries.Any(e => e.Item.Firmware) && AcceptFirmware();
            foreach (var e in entries) e.Item.Selected = on && (!e.Item.Firmware || firmware);
            ShowReady(true);
        }

        /// <param name="chosen">Vrai quand l'utilisateur vient de changer un interrupteur.</param>
        void ShowReady(bool chosen = false)
        {
            int n = Ready().Count, bad = _entries.Count(e => e.Item.State == State.Failed);
            string problems = bad > 0 ? bad + (bad > 1 ? " vérifications ont échoué, voir la liste." : " vérification a échoué, voir la liste.") : null;
            if (n > 0) Show(Step.Install, n + (n > 1 ? " mises à jour prêtes" : " mise à jour prête"), problems ?? "Un clic installe tout ce qui est activé.");
            else if (_reboot) Show(Step.Reboot, "Redémarrage nécessaire", problems ?? "Rien d'autre à installer. Enregistre ton travail, puis redémarre.");
            else if (chosen && Waiting(e => true).Count > 0) Show(Step.Install, "Rien de choisi", "Active les mises à jour que tu veux installer.");
            else Show(Step.Finished, bad > 0 ? "Vérification incomplète" : "Tout est à jour", problems ?? "Vérifié à " + DateTime.Now.ToString("HH:mm") + ".");
        }

        void OnToggled(Entry e)
        {
            var it = e.Item;
            if (!it.Selected && it.Firmware && !AcceptFirmware()) return;
            it.Selected = !it.Selected;
            ShowReady(true);
        }

        bool AcceptFirmware() => MessageBox.Show(this,
                "Une mise à jour du BIOS coupée en route peut empêcher le PC de démarrer.\n\nGarde le PC branché et ne l'éteins pas, même si l'écran reste noir plusieurs minutes. Elle se termine au redémarrage.\n\nL'ajouter quand même ?",
                "Mise à jour du BIOS", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) == DialogResult.Yes;

        // ---------- Installation ----------

        public void StartInstall()
        {
            var ready = Ready();
            if (Busy || ready.Count == 0 || Waiting()) return;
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
                    _apps.Reveal(e); _windows.Reveal(e); Invalidate();
                }));
                Ui(() =>
                {
                    _reboot |= sum.Reboot;
                    // Une mise à jour ratée retrouve son interrupteur, pour pouvoir réessayer.
                    foreach (var e in ready.Where(e => e.Item.State == State.Failed)) { e.Item.State = State.Waiting; e.Item.Problem = true; e.Item.Selected = false; }
                    string head = sum.Stopped ? "Arrêté" : sum.Failed > 0 ? "Terminé, " + sum.Failed + " en échec" : "Terminé";
                    string text = sum.Done + " sur " + sum.Total + (sum.Done > 1 ? " installées. " : " installée. ") + (_reboot ? "Enregistre ton travail, puis redémarre." : "Pas besoin de redémarrer.");
                    if (!sum.RestorePoint) Log.Write("Installation faite sans nouveau point de restauration.");
                    Show(sum.Stopped && Ready().Count > 0 ? Step.Install : _reboot ? Step.Reboot : Step.Finished, head, text);
                    InstallFinished?.Invoke(head + ". " + text);
                });
            });
        }

        // ---------- Désinstallation ----------

        void ShowMenu(Entry e, Point at)
        {
            if (Busy || e.Item.State == State.Running) return;
            _menu.Items.Clear();
            var list = IsWindows(e) ? _windows : _apps;
            if (e.Item.Detail != null) _menu.Items.Add("Copier le détail", null, (s, a) => list.CopyDetail(e));
            if (e.Provider is IUninstaller u && u.CanUninstall(e.Item)) _menu.Items.Add("Désinstaller " + e.Item.Title.Replace("&", "&&") + "…", null, (s, a) => Uninstall(e, u.IsShared(e.Item)));
            if (_menu.Items.Count > 0) _menu.Show(list, at);
        }

        void Uninstall(Entry e, bool shared)
        {
            if (Busy || Waiting()) return;
            string name = e.Item.Title, version = e.Item.State == State.Waiting && !e.Item.Current.StartsWith("<") ? " " + e.Item.Current : "";
            string text = "Désinstaller " + name + version.TrimEnd() + " ?\n\n" +
                (shared ? "Attention : d'autres programmes s'en servent sans doute, et pourraient ne plus démarrer. Garde-le si tu as un doute.\n\n" : "") +
                "Ferme-le d'abord s'il est ouvert. Il n'y a pas de retour en arrière : il faudrait le réinstaller. Certains de ses réglages ou dossiers peuvent rester sur le PC.";
            if (MessageBox.Show(this, text, "Désinstaller un programme", MessageBoxButtons.YesNo, shared ? MessageBoxIcon.Warning : MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            // La recherche quotidienne a pu démarrer pendant la question.
            if (Busy || Waiting() || e.Item.State == State.Running || !_entries.Contains(e)) return;

            // Le reste de l'appli continue : seule cette ligne est prise.
            var it = e.Item;
            var old = it.State;
            it.State = State.Running; it.Removing = true; it.Selected = false; it.Problem = false; it.Detail = null; it.Message = "Désinstallation";
            _removing++;
            if (_step == Step.Install) ShowReady(true); else Show(_step, _head, _detail);
            Worker(() =>
            {
                var r = Engine.Uninstall(e, msg => Ui(() => { if (it.Removing) { it.Message = msg; _apps.Invalidate(); } }));
                Ui(() =>
                {
                    _removing--;
                    it.Removing = false;
                    bool gone = r.State != State.Failed;
                    if (gone) { _entries.Remove(e); _apps.Remove(e); }
                    else { it.State = old; it.Problem = true; it.Message = r.Message; }
                    _reboot |= r.State == State.NeedsReboot;
                    string text = gone ? name + " est désinstallé." + (r.State == State.NeedsReboot ? " Redémarre pour finir." : "") : name + " : " + char.ToLower(r.Message[0]) + r.Message.Substring(1) + ".";
                    // Une recherche ou une installation en cours garde son propre texte.
                    if (!Busy)
                    {
                        if (_step == Step.Install || !gone && old == State.Waiting) ShowReady(true);
                        else Show(_reboot && _step == Step.Finished ? Step.Reboot : _step, _head, "");
                        _detail = text;
                    }
                    Invalidate(); _apps.Invalidate();
                    UninstallFinished?.Invoke(Ready().Count, text);
                });
            });
        }

        void Reboot()
        {
            if (Uninstalling) { _detail = "Attends la fin de la désinstallation avant de redémarrer."; Invalidate(); return; }
            if (MessageBox.Show(this, "Redémarrer maintenant ? Enregistre ton travail avant.", Text, MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
#if !DEMO
            Runner.Run(System.IO.Path.Combine(Environment.SystemDirectory, "shutdown.exe"), "/r /t 5", 1);
#endif
        }

        // ---------- Fenêtre ----------

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            var g = e.Graphics;
            int x = Theme.S(Pad), col = Column, w = x + Both - HeadX;
            Theme.Write(g, _head, _headline, Theme.Text, new Rectangle(HeadX, Theme.S(62), w, Theme.S(34)));
            Theme.Write(g, _detail, _text, Theme.Dim, new Rectangle(HeadX, Theme.S(98), w, Theme.S(24)));
            if (_stopText.Length > 0) Theme.Write(g, _stopText, _text, Theme.Amber, new Rectangle(HeadX, Theme.S(188), w, Theme.S(22)));
            int y = Theme.S(Lists - 42), h = Theme.S(32);
            Theme.Write(g, "Applis et pilotes", _column, Theme.Text, new Rectangle(x, y, _allApps.Left - x, h));
            Theme.Write(g, "Windows", _column, Theme.Text, new Rectangle(x + col + Theme.S(Gap), y, _allWindows.Left - x - col - Theme.S(Gap), h));
            Theme.Write(g, "Version " + typeof(MainWindow).Assembly.GetName().Version.ToString(3), _text, Theme.Dim,
                new Rectangle(x + Both - Theme.S(160), ClientSize.Height - Theme.S(38), Theme.S(160), Theme.S(24)), TextFormatFlags.Right);
        }

        public static void Open(string target)
        {
            // Par l'Explorateur, pour ne rien ouvrir avec les droits administrateur.
            try { using (Process.Start("explorer.exe", "\"" + target + "\"")) { } }
            catch (Exception ex) { Log.Write("Ouverture impossible : " + ex.Message); }
        }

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
            if (disposing) { _headline.Dispose(); _text.Dispose(); _column.Dispose(); _menu.Dispose(); }
        }
    }
}
