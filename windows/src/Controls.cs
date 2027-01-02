using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Linq;
using System.Windows.Forms;

namespace Maj3Clics
{
    static class Theme
    {
        public static readonly Color Back = Color.FromArgb(15, 18, 25), Card = Color.FromArgb(26, 31, 41), CardHover = Color.FromArgb(34, 40, 53),
            Line = Color.FromArgb(48, 56, 72), Text = Color.FromArgb(240, 243, 248), Dim = Color.FromArgb(152, 163, 182),
            Green = Color.FromArgb(34, 197, 110), GreenDeep = Color.FromArgb(14, 159, 96), Red = Color.FromArgb(248, 96, 104),
            Amber = Color.FromArgb(250, 184, 74), Blue = Color.FromArgb(96, 156, 255), Violet = Color.FromArgb(168, 132, 255);

        public static float Scale = 1;
        public static int S(float v) => (int)Math.Round(v * Scale);
        public static Font Font(float px, FontStyle style = FontStyle.Regular, bool semi = false) =>
            new Font(semi ? "Segoe UI Semibold" : "Segoe UI", px * Scale, style, GraphicsUnit.Pixel);

        public static GraphicsPath Round(RectangleF r, float radius)
        {
            var p = new GraphicsPath();
            float d = Math.Max(1, Math.Min(radius * 2, Math.Min(r.Width, r.Height)));
            p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static void Fill(Graphics g, RectangleF r, float radius, Color c)
        {
            using (var p = Round(r, radius)) using (var b = new SolidBrush(c)) g.FillPath(b, p);
        }

        public static void Smooth(Graphics g)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        }

        static bool Fits(Graphics g, string text, Font f, int width) =>
            TextRenderer.MeasureText(g, text, f, new Size(int.MaxValue, int.MaxValue), TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine).Width <= width;

        /// <summary>Une ligne. Un texte trop long finit par des points de suspension et se lit en entier au survol.</summary>
        public static void Write(Graphics g, string text, Font f, Color c, Rectangle r, TextFormatFlags extra = TextFormatFlags.Left)
        {
            if (!Fits(g, text, f, r.Width)) FullText.Note(text, r);
            TextRenderer.DrawText(g, text, f, r, c, TextFormatFlags.NoPadding | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.VerticalCenter | extra);
        }

        /// <summary>Un titre et son détail dans une ligne de liste. Le plus utile des deux prend une deuxième ligne quand il ne tient pas.</summary>
        public static void WritePair(Graphics g, string title, Font titleFont, Color titleInk, string sub, Font subFont, Color subInk, Rectangle r)
        {
            FullText.Zone(r);
            bool longSub = !Fits(g, sub, subFont, r.Width), longTitle = !longSub && !Fits(g, title, titleFont, r.Width);
            int a = titleFont.Height * (longTitle ? 2 : 1), b = subFont.Height * (longSub ? 2 : 1), gap = longSub || longTitle ? 0 : S(2), y = r.Y + (r.Height - a - b - gap) / 2;
            Rectangle first = new Rectangle(r.X, y, r.Width, a), second = new Rectangle(r.X, y + a + gap, r.Width, b);
            if (longTitle) WriteTwo(g, title, titleFont, titleInk, first); else Write(g, title, titleFont, titleInk, first);
            if (longSub) WriteTwo(g, sub, subFont, subInk, second); else Write(g, sub, subFont, subInk, second);
        }

        static void WriteTwo(Graphics g, string text, Font f, Color c, Rectangle r)
        {
            const TextFormatFlags flags = TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.WordBreak;
            var need = TextRenderer.MeasureText(g, text, f, new Size(r.Width, int.MaxValue), flags);
            if (need.Height > r.Height + 2 || need.Width > r.Width) FullText.Note(text, r);
            TextRenderer.DrawText(g, text, f, r, c, flags | TextFormatFlags.EndEllipsis | TextFormatFlags.TextBoxControl);
        }

        public static void Check(Graphics g, RectangleF r, Color c, float width)
        {
            using (var pen = new Pen(c, width) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
                g.DrawLines(pen, new[] { new PointF(r.X + r.Width * .22f, r.Y + r.Height * .53f), new PointF(r.X + r.Width * .42f, r.Y + r.Height * .72f), new PointF(r.X + r.Width * .78f, r.Y + r.Height * .3f) });
        }
    }

    /// <summary>Bouton arrondi. Reste un vrai bouton : Tab, Entrée et lecteurs d'écran fonctionnent.</summary>
    sealed class PillButton : Button
    {
        bool _hover, _down;
        public Color From = Theme.Green, To = Theme.GreenDeep, Ink = Color.FromArgb(5, 24, 14);
        public bool Quiet;

        public PillButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);
            FlatStyle = FlatStyle.Flat; FlatAppearance.BorderSize = 0; Cursor = Cursors.Hand; BackColor = Theme.Back;
        }

        protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _hover = _down = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { _down = true; Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { _down = false; Invalidate(); base.OnMouseUp(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            FullText.Begin(this);
            Theme.Smooth(g);
            g.Clear(BackColor);
            var r = new RectangleF(1, 1, Width - 2, Height - 2);
            Color a = From, b = To, ink = Ink;
            if (Quiet || !Enabled) { a = b = _hover && Enabled ? Theme.CardHover : Theme.Card; ink = Enabled ? Theme.Text : Theme.Dim; }
            else if (_down) a = b;
            else if (_hover) { a = ControlPaint.Light(a, .25f); b = ControlPaint.Light(b, .15f); }
            using (var p = Theme.Round(r, Height / 2f))
            using (var br = new LinearGradientBrush(r, a, b, 20f))
            {
                g.FillPath(br, p);
                if (Focused && ShowFocusCues) using (var pen = new Pen(Theme.Text, Theme.S(2))) g.DrawPath(pen, p);
            }
            Theme.Write(g, Text, Font, ink, ClientRectangle, TextFormatFlags.HorizontalCenter);
        }
    }

    /// <summary>Anneau d'avancement avec l'icône de l'appli au centre.</summary>
    sealed class Ring : Control
    {
        readonly Timer _timer = new Timer { Interval = 30 };
        float _angle, _shown;
        /// <summary>0 à 1 ; négatif : attente sans durée connue.</summary>
        public float Value;
        public Color Tint = Theme.Green;
        public Image Picture;

        public Ring()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);
            SetStyle(ControlStyles.Selectable, false);
            BackColor = Theme.Back;
            _timer.Tick += (s, e) =>
            {
                _angle = (_angle + 7) % 360;
                _shown += (Math.Max(0, Value) - _shown) * .18f;
                Invalidate();
            };
        }

        public void Set(float value, Color tint, bool animate)
        {
            Value = value; Tint = tint; _timer.Enabled = animate;
            if (!animate) _shown = Math.Max(0, value);
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Theme.Smooth(g);
            float w = Theme.S(8);
            var r = new RectangleF(w, w, Width - 2 * w, Height - 2 * w);
            using (var pen = new Pen(Theme.Card, w)) g.DrawEllipse(pen, r);
            using (var pen = new Pen(Tint, w) { StartCap = LineCap.Round, EndCap = LineCap.Round })
            {
                if (Value < 0) g.DrawArc(pen, r, _angle, 80);
                else if (_shown > .995f) g.DrawEllipse(pen, r);
                else if (_shown > .005f) g.DrawArc(pen, r, -90, 360 * _shown);
            }
            if (Picture != null)
            {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                float s = Width * .5f;
                g.DrawImage(Picture, (Width - s) / 2, (Height - s) / 2, s, s);
            }
        }

        protected override void Dispose(bool disposing) { if (disposing) _timer.Dispose(); base.Dispose(disposing); }
    }

    /// <summary>Liste des mises à jour, une carte par élément avec un interrupteur.</summary>
    sealed class CardList : Control
    {
        List<Entry> _rows = new List<Entry>();
        int _scroll, _hover = -1, _focus = -1, _hoverCopy = -1;
        bool _drag;
        readonly Font _title = Theme.Font(14.5f, FontStyle.Regular, true), _sub = Theme.Font(12.5f);
        public bool Locked;
        /// <summary>Mises à jour en cours : les interrupteurs restent visibles mais verrouillés, et chaque ligne dit ce qui l'attend.</summary>
        public bool Installing;
        /// <summary>Arrêt demandé : ce qui n'a pas commencé ne sera pas installé.</summary>
        public bool Stopping;
        public string EmptyText = "";
        /// <summary>L'utilisateur veut changer l'interrupteur.</summary>
        public event Action<Entry> Toggled;
        /// <summary>Clic droit sur une ligne, ou touche Menu.</summary>
        public event Action<Entry, Point> MenuWanted;

        static int RowH => Theme.S(66);
        static int Gap => Theme.S(8);
        /// <summary>Une ligne en échec est plus haute, pour son bouton « Copier le détail ».</summary>
        int HeightOf(int i) => RowH + (_rows[i].Item.Detail != null ? Theme.S(34) : 0);
        int TopOf(int i) { int y = 0; for (int k = 0; k < i; k++) y += HeightOf(k) + Gap; return y; }
        int Total => TopOf(_rows.Count);
        Rectangle CopyBox(int i) => new Rectangle(Theme.S(62), TopOf(i) - _scroll + RowH - Theme.S(4), Theme.S(132), Theme.S(28));
        int CopyAt(Point p) { int i = At(p); return i >= 0 && _rows[i].Item.Detail != null && CopyBox(i).Contains(p) ? i : -1; }
        int MaxScroll => Math.Max(0, Total - Gap - Height);

        public CardList()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Selectable, true);
            BackColor = Theme.Back; TabStop = true;
            _copyTimer.Tick += (s, e) => { _copyTimer.Stop(); _copied = null; Invalidate(); };
            AccessibleRole = AccessibleRole.List; AccessibleName = "Mises à jour";
        }

        public void SetRows(List<Entry> rows) { _rows = rows; _scroll = 0; _hover = _focus = -1; Invalidate(); }

        /// <summary>Retire une ligne sans bouger les autres plus que nécessaire.</summary>
        public void Remove(Entry e) { _rows.Remove(e); _hover = _focus = -1; ScrollTo(_scroll); }

        public void Reveal(Entry e)
        {
            int i = _rows.IndexOf(e);
            if (i < 0) return;
            int top = TopOf(i), height = HeightOf(i);
            if (top < _scroll) _scroll = top;
            else if (top + height > _scroll + Height) _scroll = top + height - Height;
            Invalidate();
        }

        void ScrollTo(int v) { _scroll = Math.Max(0, Math.Min(MaxScroll, v)); Invalidate(); }
        protected override void OnResize(EventArgs e) { ScrollTo(_scroll); base.OnResize(e); }
        protected override void OnMouseWheel(MouseEventArgs e) { ScrollTo(_scroll - Math.Sign(e.Delta) * (RowH + Gap)); base.OnMouseWheel(e); }
        int At(Point p)
        {
            int y = p.Y + _scroll;
            for (int i = 0; i < _rows.Count && y >= 0; y -= HeightOf(i) + Gap, i++) if (y < HeightOf(i)) return i;
            return -1;
        }

        Entry _copied;
        string _copyText;
        readonly Timer _copyTimer = new Timer { Interval = 2000 };

        public void CopyDetail(Entry e)
        {
            if (e.Item.Detail == null) return;
            // Un autre programme peut tenir le presse-papiers un instant : quelques essais.
            try { Clipboard.SetDataObject(e.Item.Detail, true, 5, 100); _copyText = "Copié"; }
            catch (System.Runtime.InteropServices.ExternalException ex) { Log.Write("Copie impossible : " + ex.Message); _copyText = "Échec, réessaie"; }
            _copied = e; _copyTimer.Stop(); _copyTimer.Start(); Invalidate();
        }


        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (_drag) { ScrollTo((int)((long)(e.Y - Height * Height / Math.Max(1, Total) / 2) * Total / Math.Max(1, Height))); return; }
            int h = At(e.Location);
            int copy = CopyAt(e.Location);
            if (h != _hover || copy != _hoverCopy) { _hover = h; _hoverCopy = copy; Invalidate(); }
            Cursor = copy >= 0 || h >= 0 && CanToggle(_rows[h]) ? Cursors.Hand : Cursors.Default;
            base.OnMouseMove(e);
        }

        protected override void OnMouseLeave(EventArgs e) { _hover = _hoverCopy = -1; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { Focus(); _drag = MaxScroll > 0 && e.X > Width - Theme.S(12); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e)
        {
            if (!_drag && e.Button == MouseButtons.Left)
            {
                int copy = CopyAt(e.Location);
                if (copy >= 0) CopyDetail(_rows[copy]); else Toggle(At(e.Location));
            }
            if (!_drag && e.Button == MouseButtons.Right) AskMenu(At(e.Location), e.Location);
            _drag = false;
            base.OnMouseUp(e);
        }

        bool CanToggle(Entry e) => !Locked && e.Item.Installable && e.Item.State == State.Waiting;
        void Toggle(int i) { if (i >= 0 && CanToggle(_rows[i])) { _focus = i; Toggled?.Invoke(_rows[i]); Invalidate(); } }
        void AskMenu(int i, Point at) { if (i >= 0 && !Locked) { _focus = i; Invalidate(); MenuWanted?.Invoke(_rows[i], at); } }
        protected override bool IsInputKey(Keys k) => k == Keys.Up || k == Keys.Down || base.IsInputKey(k);
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if ((e.KeyCode == Keys.Down || e.KeyCode == Keys.Up) && _rows.Count > 0)
            {
                _focus = Math.Max(0, Math.Min(_rows.Count - 1, _focus + (e.KeyCode == Keys.Down ? 1 : -1)));
                Reveal(_rows[_focus]);
            }
            else if (e.KeyCode == Keys.Space) Toggle(_focus);
            else if (e.KeyCode == Keys.C && e.Control && _focus >= 0) CopyDetail(_rows[_focus]);
            else if ((e.KeyCode == Keys.Apps || e.KeyCode == Keys.F10 && e.Shift) && _focus >= 0)
            {
                Reveal(_rows[_focus]);
                AskMenu(_focus, new Point(Theme.S(62), TopOf(_focus) - _scroll + RowH / 2));
                e.Handled = true;
            }
            base.OnKeyDown(e);
        }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

        static void Kind(UpdateItem i, out Color c, out string glyph)
        {
            if (i.Firmware) { c = Theme.Amber; glyph = "B"; }
            else if (i.Group == "Pilotes") { c = Theme.Green; glyph = "P"; }
            else if (i.Group == "Windows") { c = Theme.Blue; glyph = "W"; }
            else if (i.Group == "Applications") { c = Theme.Violet; glyph = "A"; }
            else { c = Theme.Dim; glyph = "?"; }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            FullText.Begin(this);
            Theme.Smooth(g);
            if (_rows.Count == 0)
            {
                TextRenderer.DrawText(g, EmptyText, _sub, new Rectangle(Theme.S(30), 0, Width - Theme.S(60), Theme.S(120)), Theme.Dim,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak);
                return;
            }
            _scroll = Math.Min(_scroll, MaxScroll); // une ligne a pu raccourcir
            int bar = MaxScroll > 0 ? Theme.S(12) : 0;
            for (int i = 0; i < _rows.Count; i++)
            {
                int y = TopOf(i) - _scroll, h = HeightOf(i);
                if (y > Height || y + h < 0) continue;
                PaintRow(g, _rows[i].Item, new Rectangle(0, y, Width - bar, h), i);
            }
            if (bar > 0)
            {
                float h = Math.Max(Theme.S(30), (float)Height * Height / Total), y = (Height - h) * _scroll / MaxScroll;
                Theme.Fill(g, new RectangleF(Width - Theme.S(6), y, Theme.S(4), h), Theme.S(2), Theme.Line);
            }
        }

        void PaintRow(Graphics g, UpdateItem it, Rectangle r, int index)
        {
            Theme.Fill(g, r, Theme.S(14), index == _hover ? Theme.CardHover : Theme.Card);
            if (index == _focus && Focused)
                using (var p = Theme.Round(new RectangleF(r.X + 1, r.Y + 1, r.Width - 2, r.Height - 2), Theme.S(14))) using (var pen = new Pen(Theme.Dim, 1)) g.DrawPath(pen, p);

            bool waits = Installing && it.State == State.Waiting && it.Installable, skipped = waits && (Stopping || !it.Selected);
            bool updating = Installing && it.State == State.Running && !it.Removing;
            if (updating)
                using (var p = Theme.Round(new RectangleF(r.X + 1, r.Y + 1, r.Width - 2, r.Height - 2), Theme.S(14))) using (var pen = new Pen(Theme.Blue, Theme.S(1.5f))) g.DrawPath(pen, p);
            if (it.Detail != null)
            {
                var box = CopyBox(index);
                Theme.Fill(g, box, box.Height / 2f, index == _hoverCopy ? Theme.Dim : Theme.Line);
                FullText.Zone(box);
                Theme.Write(g, _rows[index] == _copied ? _copyText : "Copier le détail", _sub, index == _hoverCopy ? Theme.Back : Theme.Text, box, TextFormatFlags.HorizontalCenter);
            }
            r.Height = RowH; // le reste se place comme sur une ligne ordinaire
            Kind(it, out var tint, out var glyph);
            if (it.Removing || skipped) tint = Theme.Dim;
            int d = Theme.S(36);
            var badge = new Rectangle(r.X + Theme.S(14), r.Y + (r.Height - d) / 2, d, d);
            Theme.Fill(g, badge, Theme.S(11), Color.FromArgb((tint.R + 2 * Theme.Card.R) / 3, (tint.G + 2 * Theme.Card.G) / 3, (tint.B + 2 * Theme.Card.B) / 3));
            Theme.Write(g, glyph, _title, tint, badge, TextFormatFlags.HorizontalCenter);

            int right = Theme.S(60), x = badge.Right + Theme.S(12), w = r.Right - right - x;
            string plan = !waits ? null : !skipped ? "Sera mis à jour" : it.Selected ? "Arrêt demandé, ne sera pas mis à jour" : "Ne sera pas mis à jour";
            string sub = it.Message.Length > 0 ? it.Message
                : string.Join("  ·  ", new[] { plan, it.Current.Length > 0 && it.Available.Length > 0 ? it.Current + " → " + it.Available : it.Available, it.Note }.Where(t => !string.IsNullOrEmpty(t)));
            var ink = it.State == State.Failed || it.Problem ? Theme.Red : it.State == State.NeedsReboot || it.State == State.Skipped ? Theme.Amber
                : it.State == State.Done ? Theme.Green : it.State == State.Running && !it.Removing ? Theme.Blue : Theme.Dim;
            Theme.WritePair(g, it.Title, _title, it.Removing || skipped ? Theme.Dim : Theme.Text, sub, _sub, ink, new Rectangle(x, r.Y, w, r.Height));

            var spot = new RectangleF(r.Right - Theme.S(48), r.Y + r.Height / 2f - Theme.S(11), Theme.S(22), Theme.S(22));
            if (it.State == State.Waiting || updating)
            {
                if (!it.Installable) return;
                var sw = new RectangleF(r.Right - Theme.S(54), r.Y + r.Height / 2f - Theme.S(11), Theme.S(40), Theme.S(22));
                Theme.Fill(g, sw, sw.Height / 2, Installing ? Mix(it.Selected ? Theme.Green : Theme.Line) : it.Selected ? Theme.Green : Theme.Line);
                float k = Theme.S(16), m = Theme.S(3);
                var knob = new RectangleF(it.Selected ? sw.Right - k - m : sw.X + m, sw.Y + m, k, k);
                using (var b = new SolidBrush(Installing ? Theme.Dim : Color.White)) g.FillEllipse(b, knob);
                if (Installing) Padlock(g, knob);
            }
            else if (it.State == State.Done || it.State == State.NeedsReboot)
            {
                Theme.Fill(g, spot, spot.Height / 2, it.State == State.Done ? Theme.Green : Theme.Amber);
                Theme.Check(g, spot, Theme.Back, Theme.S(2.4f));
            }
            else if (it.State == State.Running)
                using (var b = new SolidBrush(ink)) for (int k = 0; k < 3; k++) g.FillEllipse(b, spot.X + k * Theme.S(8), spot.Y + Theme.S(9), Theme.S(5), Theme.S(5));
            else Theme.Write(g, "!", _title, ink, Rectangle.Round(spot), TextFormatFlags.HorizontalCenter);
        }

        /// <summary>La même couleur, éteinte.</summary>
        static Color Mix(Color c) => Color.FromArgb((c.R + Theme.Card.R) / 2, (c.G + Theme.Card.G) / 2, (c.B + Theme.Card.B) / 2);

        static void Padlock(Graphics g, RectangleF r)
        {
            float u = r.Width / 16f;
            using (var pen = new Pen(Theme.Back, 1.5f * u)) g.DrawArc(pen, r.X + 5.6f * u, r.Y + 3.2f * u, 4.8f * u, 7 * u, 180, 180);
            using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, r.X + 4.3f * u, r.Y + 7 * u, 7.4f * u, 5.4f * u);
        }

        protected override void Dispose(bool disposing) { if (disposing) { _title.Dispose(); _sub.Dispose(); _copyTimer.Dispose(); } base.Dispose(disposing); }
    }
}
