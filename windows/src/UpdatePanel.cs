using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace Maj3Clics
{
    /// <summary>Les réglages de Windows Update, troisième colonne de la fenêtre : l'état de chaque élément, le blocage et le rétablissement, en entier ou un par un.</summary>
    sealed class UpdatePanel : Panel
    {
        const int Pad = 20, Buttons = 88;
        const string Title = "Windows Update";
        readonly PillButton _restore = new PillButton { Text = "Tout rétablir", AccessibleName = "Tout rétablir" }, _block = new PillButton { Text = "Tout bloquer", AccessibleName = "Tout bloquer", Quiet = true };
        readonly Panel _list = new Panel { AutoScroll = true, BackColor = Theme.Back, AccessibleName = "État de Windows Update" };
        readonly LinkLabel _again = new LinkLabel();
        readonly Font _headline = Theme.Font(24, FontStyle.Regular, true), _text = Theme.Font(13.5f), _title = Theme.Font(14.5f, FontStyle.Regular, true), _small = Theme.Font(12.5f);
        string _head = "", _detail = "";
        Color _ink = Theme.Text;
        bool _checking;

        /// <summary>Vrai pendant un changement : ne pas fermer l'appli.</summary>
        public bool Changing { get; private set; }
        /// <summary>Vrai pendant une recherche ou une installation des mises à jour.</summary>
        public Func<bool> Elsewhere = () => false;

        public UpdatePanel()
        {
            BackColor = Theme.Back; DoubleBuffered = true; ResizeRedraw = true;
            AccessibleName = "Réglages de Windows Update";
            _restore.Font = _block.Font = Theme.Font(16, FontStyle.Regular, true);
            _list.HandleCreated += (s, e) => Native.DarkScrollBar(_list.Handle);
            _again.Text = "Vérifier à nouveau"; _again.Font = _small; _again.AutoSize = true;
            _again.LinkColor = Theme.Dim; _again.ActiveLinkColor = Theme.Text; _again.DisabledLinkColor = Theme.Line; _again.LinkBehavior = LinkBehavior.HoverUnderline;
            _again.LinkClicked += (s, e) => Check();
            Controls.AddRange(new Control[] { _restore, _block, _list, _again });
            _restore.Click += (s, e) => Change(true, null);
            _block.Click += (s, e) => Change(false, null);
            Arrange(false, false);
        }

        void Say(string head, string detail, Color ink) { _head = head; _detail = detail; _ink = ink; Invalidate(); }

        bool _canRestore, _canBlock;

        void Arrange(bool restore, bool block)
        {
            _canRestore = restore; _canBlock = block;
            _restore.Visible = restore; _block.Visible = block;
            PerformLayout();
        }

        int Inner => Math.Max(Theme.S(200), ClientSize.Width - 2 * Theme.S(Pad));

        protected override void OnLayout(LayoutEventArgs e)
        {
            base.OnLayout(e);
            int x = Theme.S(Pad), y = Theme.S(Buttons), h = Theme.S(48), w = Inner, gap = Theme.S(12), half = (w - gap) / 2, top = Theme.S(154);
            bool both = _canRestore && _canBlock;
            _restore.Bounds = new Rectangle(x, y, both ? half : w, h);
            _block.Bounds = new Rectangle(both ? x + half + gap : x, y, both ? half : w, h);
            // La barre de défilement tient dans la marge de droite.
            _list.Bounds = new Rectangle(x, top, w + Theme.S(Pad), Math.Max(0, ClientSize.Height - Theme.S(40) - top));
            foreach (Control c in _list.Controls) c.Width = w;
            _again.Location = new Point(x, ClientSize.Height - Theme.S(26));
        }

        void Lock(bool on)
        {
            _again.Enabled = !on;
            on |= Elsewhere();
            _restore.Enabled = _block.Enabled = !on;
            foreach (var r in _list.Controls.OfType<Row>()) r.Enabled = !on;
        }

        /// <summary>Grise ou rend les boutons quand une recherche ou une installation commence ou finit.</summary>
        public void FollowWork() { if (!Changing && !_checking) Lock(false); }

        public async void Check()
        {
            if (Changing || _checking) return;
            _checking = true; Lock(true);
            Say("Vérification…", "Services, réglages, tâches, fichiers et réseau.", Theme.Text);
            try { await ShowState(false); }
            finally { _checking = false; Lock(false); }
        }

        async Task<List<UpdatePart>> ShowState(bool reboot)
        {
            var parts = await Task.Run(() => UpdateLock.Snapshot());
            Fill(parts);
            int blocked = UpdateLock.CountBlocked(parts), others = parts.Count(p => p.Health != Health.Good) - blocked;
            bool all = UpdateLock.FullyBlocked(parts);
            string after = reboot ? "Redémarre le PC pour terminer." : null;
            if (all) Say("Les mises à jour sont bloquées", after ?? "Plus aucune mise à jour de Windows, sécurité comprise.", Theme.Red);
            else if (blocked > 0) Say("Windows Update est entravé", after ?? "Éléments bloqués : " + blocked + ".", Theme.Amber);
            else Say("Windows peut se mettre à jour", after ?? (others > 0 ? "Rien ne bloque, points à vérifier : " + others + "." : "Rien ne s'y oppose."), others > 0 || reboot ? Theme.Amber : Theme.Green);
            Arrange(parts.Any(p => p.Restorable), !all);
            return parts;
        }

        /// <param name="ids">Les éléments à changer, ou null pour tous.</param>
        async void Change(bool enable, string[] ids)
        {
            if (Changing || _checking) return;
            if (Elsewhere()) { _detail = "Attends la fin du travail en cours."; Invalidate(); return; }
            if (!enable && MessageBox.Show(FindForm(),
                "Windows ne recevra plus aucune mise à jour, même de sécurité.\n\nLe Microsoft Store et MAJ 3 Clics ne pourront plus installer ce qui passe par Windows Update.\n\nTu pourras tout rétablir ici. Continuer ?",
                Title, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            Changing = true; Lock(true);
            Say(enable ? "Rétablissement…" : "Blocage…", "Compte jusqu'à deux minutes.", Theme.Text);
            try
            {
                int code = await Task.Run(() => UpdateLock.Apply(enable, ids));
                var parts = await ShowState(code == UpdateLock.RebootCode);
                if (code == UpdateLock.IncompleteCode)
                    Say("Changement incomplet", "Éléments qui ont résisté : " + parts.Count(p => UpdateLock.Resisted(p, enable, ids)) + ". Le détail est dans le journal.", Theme.Red);
            }
            catch (Exception ex)
            {
                Log.Write("Windows Update : " + ex);
                await ShowState(false);
                Say("Changement impossible", Engine.Reason(ex), Theme.Red);
            }
            finally { Changing = false; Lock(false); }
        }

        void Fill(List<UpdatePart> parts)
        {
            int scroll = -_list.AutoScrollPosition.Y;
            _list.SuspendLayout();
            foreach (var c in _list.Controls.Cast<Control>().ToList()) c.Dispose();
            _list.AutoScrollPosition = Point.Empty;
            int y = 0, w = Inner;
            foreach (var section in parts.GroupBy(p => p.Section))
            {
                _list.Controls.Add(new Label { AutoEllipsis = true, Text = section.Key, Font = _small, ForeColor = Theme.Dim, Bounds = new Rectangle(0, y + Theme.S(4), w, Theme.S(22)) });
                y += Theme.S(30);
                foreach (var p in section)
                {
                    _list.Controls.Add(new Row(this, p) { Bounds = new Rectangle(0, y, w, Theme.S(58)) });
                    y += Theme.S(64);
                }
            }
            _list.ResumeLayout();
            _list.AutoScrollPosition = new Point(0, scroll);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            FullText.Begin(this);
            using (var pen = new Pen(Theme.Line)) e.Graphics.DrawLine(pen, 0, 0, 0, ClientSize.Height);
            Theme.Write(e.Graphics, _head, _headline, _ink, new Rectangle(Theme.S(Pad), Theme.S(8), Inner, Theme.S(34)), TextFormatFlags.HorizontalCenter);
            Theme.Write(e.Graphics, _detail, _text, Theme.Dim, new Rectangle(Theme.S(Pad), Theme.S(46), Inner, Theme.S(24)), TextFormatFlags.HorizontalCenter);
        }

        protected override void Dispose(bool disposing)
        {
            base.Dispose(disposing);
            if (disposing) { _headline.Dispose(); _text.Dispose(); _title.Dispose(); _small.Dispose(); }
        }

        /// <summary>Un élément : pastille d'état, nom, détail, et le bouton qui agit sur lui seul.</summary>
        sealed class Row : Panel
        {
            readonly UpdatePanel _owner;
            readonly UpdatePart _part;
            readonly PillButton _action;

            public Row(UpdatePanel owner, UpdatePart part)
            {
                _owner = owner; _part = part;
                BackColor = Theme.Back; DoubleBuffered = true;
                AccessibleName = part.Title + ", " + part.Detail;
                bool restore = part.Health == Health.Blocked;
                if (!(restore ? part.Restorable : part.Blockable && part.Health == Health.Good)) return;
                _action = new PillButton { Text = restore ? "Rétablir" : "Bloquer", Font = owner._small, BackColor = Theme.Card, From = Theme.Line, To = Theme.Line, Ink = Theme.Text };
                _action.AccessibleName = _action.Text + ", " + part.Title;
                _action.Click += (s, e) => owner.Change(restore, new[] { part.Id });
                Controls.Add(_action);
            }

            protected override void OnLayout(LayoutEventArgs e)
            {
                base.OnLayout(e);
                _action?.SetBounds(Width - Theme.S(108), (Height - Theme.S(32)) / 2, Theme.S(94), Theme.S(32));
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                var g = e.Graphics;
                FullText.Begin(this);
                Theme.Smooth(g);
                Theme.Fill(g, new RectangleF(0, 0, Width, Height), Theme.S(14), Theme.Card);
                var ink = _part.Health == Health.Good ? Theme.Green : _part.Health == Health.Blocked ? Theme.Red : _part.Health == Health.Warning ? Theme.Amber : Theme.Dim;
                Mark(g, new RectangleF(Theme.S(16), (Height - Theme.S(22)) / 2f, Theme.S(22), Theme.S(22)), ink);
                int x = Theme.S(52), w = Width - x - Theme.S(_action == null ? 14 : 118);
                Theme.WritePair(g, _part.Title, _owner._title, Theme.Text, _part.Detail, _owner._small, _part.Health == Health.Good ? Theme.Dim : ink, new Rectangle(x, 0, w, Height));
            }

            /// <summary>Une forme par état, pour ne pas compter sur la seule couleur.</summary>
            void Mark(Graphics g, RectangleF r, Color ink)
            {
                Theme.Fill(g, r, r.Height / 2, ink);
                if (_part.Health == Health.Good) { Theme.Check(g, r, Theme.Back, Theme.S(2.4f)); return; }
                float u = r.Width / 20f;
                Func<float, float, PointF> at = (x, y) => new PointF(r.X + x * u, r.Y + y * u);
                using (var pen = new Pen(Theme.Back, 2.2f * u) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                {
                    if (_part.Health == Health.Blocked) { g.DrawLine(pen, at(7, 7), at(13, 13)); g.DrawLine(pen, at(13, 7), at(7, 13)); }
                    else if (_part.Health == Health.Warning) { g.DrawLine(pen, at(10, 5.5f), at(10, 10.8f)); g.DrawLine(pen, at(10, 14.2f), at(10, 14.3f)); }
                    else g.DrawLine(pen, at(6.5f, 10), at(13.5f, 10));
                }
            }
        }
    }
}
