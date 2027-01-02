using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace Maj3Clics
{
    /// <summary>Tout texte coupé à l'écran se lit en entier au survol. Chaque contrôle note en se dessinant ce qui n'a pas tenu.
    /// On suit la souris avec une minuterie : un contrôle grisé ne reçoit pas ses mouvements.</summary>
    static class FullText
    {
        sealed class Cut { public Rectangle Zone; public string Text; }

        static readonly Dictionary<Control, List<Cut>> Cuts = new Dictionary<Control, List<Cut>>();
        static List<Cut> _current;
        static Rectangle? _zone;
        static Timer _timer;
        static Bubble _bubble;
        static string _last;

        /// <summary>À appeler au début de chaque dessin.</summary>
        public static void Begin(Control c)
        {
            if (!Cuts.TryGetValue(c, out _current))
            {
                Cuts[c] = _current = new List<Cut>();
                c.Disposed += (s, e) => Cuts.Remove(c);
            }
            _current.Clear(); _zone = null;
            if (_timer != null) return;
            _timer = new Timer { Interval = 200 };
            _timer.Tick += (s, e) => Look();
            _timer.Start();
        }

        /// <summary>Les textes suivants se lisent en survolant toute cette zone, pas seulement leur propre place.</summary>
        public static void Zone(Rectangle r) => _zone = r;

        public static void Note(string text, Rectangle r) => _current?.Add(new Cut { Zone = _zone ?? r, Text = text });

        static void Look()
        {
            string text = null; var zone = Rectangle.Empty;
            var at = Cursor.Position;
            var root = GetAncestor(WindowFromPoint(at), 2);
            foreach (var pair in Cuts)
            {
                var c = pair.Key;
                if (pair.Value.Count == 0 || !c.IsHandleCreated || !c.Visible || c.FindForm()?.Handle != root) continue;
                var p = c.PointToClient(at);
                if (!c.ClientRectangle.Contains(p)) continue;
                var hits = pair.Value.Where(x => x.Zone.Contains(p)).ToList();
                if (hits.Count == 0) continue;
                text = string.Join("\n", hits.Select(x => x.Text)); zone = c.RectangleToScreen(hits[0].Zone);
            }
            // Deux passages au même endroit : la bulle n'apparaît pas quand la souris ne fait que traverser.
            bool still = text == _last; _last = text;
            if (text == null) _bubble?.Hide();
            else if (still) { if (_bubble == null) _bubble = new Bubble(); _bubble.Open(text, zone); }
            else _bubble?.Hide();
        }

        [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point p);
        [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, int kind);

        /// <summary>La bulle : aux couleurs de l'appli, sur plusieurs lignes, toujours dans l'écran. La souris passe au travers.</summary>
        sealed class Bubble : Form
        {
            const TextFormatFlags Flags = TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix;
            readonly Font _font = Theme.Font(13.5f);

            public Bubble()
            {
                FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
                AutoScaleMode = AutoScaleMode.None; BackColor = Theme.CardHover; DoubleBuffered = true;
            }

            protected override bool ShowWithoutActivation => true;
            // Au premier plan, sans activation, transparente aux clics, absente d'Alt+Tab.
            protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x8 | 0x08000000 | 0x80000 | 0x20 | 0x80; return p; } }
            protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); SetLayeredWindowAttributes(Handle, 0, 255, 2); }

            public void Open(string text, Rectangle zone)
            {
                if (Visible && Text == text) return;
                Text = text;
                int pad = Theme.S(10);
                var size = TextRenderer.MeasureText(text, _font, new Size(Theme.S(420), int.MaxValue), Flags);
                var area = Screen.FromRectangle(zone).WorkingArea;
                int w = size.Width + 2 * pad, h = size.Height + 2 * pad, y = zone.Bottom + Theme.S(4);
                if (y + h > area.Bottom) y = zone.Top - h - Theme.S(4);
                Bounds = new Rectangle(Math.Max(area.Left, Math.Min(zone.Left, area.Right - w)), Math.Max(area.Top, y), w, h);
                Invalidate();
                if (!Visible) Show();
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                int pad = Theme.S(10);
                TextRenderer.DrawText(e.Graphics, Text, _font, new Rectangle(pad, pad, ClientSize.Width - 2 * pad, ClientSize.Height - 2 * pad), Theme.Text, Flags);
                using (var pen = new Pen(Theme.Dim)) e.Graphics.DrawRectangle(pen, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            }

            [DllImport("user32.dll")] static extern bool SetLayeredWindowAttributes(IntPtr h, int key, byte alpha, int flags);
        }
    }
}
