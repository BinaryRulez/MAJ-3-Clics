using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace Maj3Clics
{
    /// <summary>L'écran Windows Update : ce qui le bloque, tout réactiver, tout désactiver.</summary>
    sealed class UpdateWindow : Flyout
    {
        const int W = 480, H = 600, Pad = 24;
        readonly PillButton _on = new PillButton { Text = "Tout réactiver", AccessibleName = "Tout réactiver" }, _off = new PillButton { Text = "Tout désactiver", AccessibleName = "Tout désactiver", Quiet = true };
        readonly CardList _list = new CardList { Locked = true, AccessibleName = "Blocages trouvés" };
        readonly LinkLabel _journal = new LinkLabel();
        readonly Font _headline = Theme.Font(24, FontStyle.Regular, true), _text = Theme.Font(13.5f);
        string _head = "", _detail = "";
        Color _ink = Theme.Text;
        bool _checking;

        /// <summary>Vrai pendant un changement : ne pas fermer l'appli.</summary>
        public bool Changing { get; private set; }
        /// <summary>Vrai pendant une recherche ou une installation dans l'autre écran.</summary>
        public Func<bool> Elsewhere = () => false;

        public UpdateWindow(Icon icon) : base(icon, "Windows Update", W, H)
        {
            int w = ClientSize.Width - 2 * Theme.S(Pad);
            _on.Bounds = _off.Bounds = new Rectangle(Theme.S(Pad), Theme.S(146), w, Theme.S(54));
            _on.Font = _off.Font = Theme.Font(17, FontStyle.Regular, true);
            _journal.Text = "Journal"; _journal.Font = Theme.Font(12.5f); _journal.AutoSize = true;
            _journal.LinkColor = Theme.Dim; _journal.ActiveLinkColor = Theme.Text; _journal.LinkBehavior = LinkBehavior.HoverUnderline;
            _journal.Location = new Point(Theme.S(Pad), ClientSize.Height - Theme.S(34));
            _journal.LinkClicked += (s, e) => MainWindow.Open(Log.FilePath);
            Controls.AddRange(new Control[] { _on, _off, _list, _journal });
            FirstFocus = _list;
            _on.Click += (s, e) => Change(true);
            _off.Click += (s, e) => Change(false);
            Say("Vérification…", "", Theme.Text); Arrange(false, false);
        }

        void Say(string head, string detail, Color ink) { _head = head; _detail = detail; _ink = ink; Invalidate(); }

        void Arrange(bool on, bool off)
        {
            _on.Visible = on; _off.Visible = off;
            int second = Theme.S(on && off ? 210 : 146);
            _off.Bounds = new Rectangle(_on.Left, second, _on.Width, _on.Height);
            int top = Theme.S(on && off ? 284 : 220);
            _list.Bounds = new Rectangle(_on.Left, top, _on.Width, ClientSize.Height - Theme.S(48) - top);
        }

        public async void Check()
        {
            if (Changing || _checking) return;
            _checking = true;
            Say("Vérification…", "Services, stratégies, tâches, fichiers et pare-feu.", Theme.Text); Arrange(false, false);
            _list.EmptyText = ""; _list.SetRows(new List<Entry>());
            try { await Refresh(null); }
            finally { _checking = false; }
        }

        /// <param name="asked">Ce que l'utilisateur vient de demander, ou null.</param>
        async Task Refresh(bool? asked, bool reboot = false)
        {
            List<Blocker> found = null; bool off = false;
            await Task.Run(() => { found = UpdateLock.Find(); off = UpdateLock.FullyOff(); });
            _list.EmptyText = found.Count == 0 ? "Rien ne bloque Windows Update sur ce PC." : "";
            _list.SetRows(found.Select(b => new Entry(null, new UpdateItem { Group = "Windows", Title = b.Title, Note = b.Detail, Installable = false })).ToList());
            string count = found.Count + (found.Count > 1 ? " blocages trouvés" : " blocage trouvé");
            string later = "Redémarre le PC pour terminer.";
            if (found.Count == 0) Say("Windows Update est actif", reboot ? later : "Aucun blocage trouvé.", reboot ? Theme.Amber : Theme.Green);
            else if (off) Say("Windows Update est désactivé", reboot ? later : "Plus aucune mise à jour de Windows, sécurité comprise.", Theme.Amber);
            else if (asked == true) Say("Encore bloqué", (found.Count > 1 ? found.Count + " blocages restent" : "Un blocage reste") + (reboot ? ". Redémarre, puis réessaie." : ", voir la liste et le journal."), Theme.Red);
            else if (asked == false) Say("Désactivé en partie", reboot ? later : "Certains réglages ont résisté, voir le journal.", Theme.Amber);
            else Say("Windows Update est bloqué", count + ".", Theme.Amber);
            Arrange(found.Count > 0, !off);
        }

        async void Change(bool enable)
        {
            if (Changing || _checking) return;
            if (Elsewhere()) { _detail = "Attends la fin du travail en cours dans l'autre écran."; Invalidate(); return; }
            if (!enable && MessageBox.Show(this,
                "Windows ne recevra plus aucune mise à jour, même de sécurité.\n\nLe Microsoft Store et MAJ 3 Clics ne pourront plus installer ce qui passe par Windows Update.\n\nTu pourras tout réactiver ici. Continuer ?",
                Text, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            Changing = true;
            _on.Enabled = _off.Enabled = false;
            Say(enable ? "Réactivation…" : "Désactivation…", "Compte jusqu'à deux minutes.", Theme.Text);
            try
            {
                bool reboot = await Task.Run(() => UpdateLock.Apply(enable));
                await Refresh(enable, reboot);
            }
            catch (Exception ex)
            {
                Log.Write("Windows Update : " + ex);
                await Refresh(null);
                Say("Changement impossible", Engine.Reason(ex), Theme.Red);
            }
            finally { Changing = false; _on.Enabled = _off.Enabled = true; }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            int w = ClientSize.Width - 2 * Theme.S(Pad);
            Theme.Write(e.Graphics, _head, _headline, _ink, new Rectangle(Theme.S(Pad), Theme.S(64), w, Theme.S(34)), TextFormatFlags.HorizontalCenter);
            Theme.Write(e.Graphics, _detail, _text, Theme.Dim, new Rectangle(Theme.S(Pad), Theme.S(102), w, Theme.S(24)), TextFormatFlags.HorizontalCenter);
        }

        protected override void Dispose(bool disposing)
        {
            base.Dispose(disposing);
            if (disposing) { _headline.Dispose(); _text.Dispose(); }
        }
    }
}
