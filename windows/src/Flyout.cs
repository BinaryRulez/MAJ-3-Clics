using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Win32;

namespace Maj3Clics
{
    /// <summary>Fenêtre sans bord qui s'ouvre près de l'horloge, comme les panneaux de Windows. Fermer la range, sans quitter l'appli.</summary>
    class Flyout : Form
    {
        readonly Font _brand = Theme.Font(15, FontStyle.Regular, true);
        protected readonly Image Picture;
        protected Control FirstFocus;
        bool _hoverClose;
        readonly int _minHeight;

        protected Flyout(Icon icon, string title, int width, int height, int minHeight)
        {
            Text = title; Icon = icon;
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            BackColor = Theme.Back; ForeColor = Theme.Text; DoubleBuffered = true; KeyPreview = true; ResizeRedraw = true;
            _minHeight = Theme.S(minHeight);
            int saved = SavedHeight;
            ClientSize = new Size(Math.Min(Theme.S(width), Screen.PrimaryScreen.WorkingArea.Width - Theme.S(24)), Fit(Theme.S(saved > 0 ? saved : height)));
            using (var big = new Icon(icon, 128, 128)) Picture = big.ToBitmap();
        }

        protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ClassStyle |= 0x20000; return p; } } // ombre

        // ---------- Hauteur réglable : on tire le bord du haut ou du bas ----------

        /// <summary>Hauteur choisie, sans l'échelle de l'écran ; 0 si jamais changée.</summary>
        static int SavedHeight
        {
            get { try { return Registry.GetValue(@"HKEY_CURRENT_USER\" + Updater.SettingsKey, "Height", 0) as int? ?? 0; } catch (Exception ex) { Log.Write("Hauteur non lue : " + ex.Message); return 0; } }
            set { try { Registry.SetValue(@"HKEY_CURRENT_USER\" + Updater.SettingsKey, "Height", value); } catch (Exception ex) { Log.Write("Hauteur non retenue : " + ex.Message); } }
        }

        int Fit(int height) => Math.Min(Math.Max(height, _minHeight), Screen.PrimaryScreen.WorkingArea.Height - Theme.S(24));

        protected override void WndProc(ref Message m)
        {
            base.WndProc(ref m);
            if (m.Msg == 0x84 && (int)m.Result == 1) // WM_NCHITTEST, sur le fond de la fenêtre
            {
                int y = PointToClient(new Point(unchecked((short)(long)m.LParam), unchecked((short)((long)m.LParam >> 16)))).Y, edge = Theme.S(7);
                if (y < edge) m.Result = (IntPtr)12; else if (y >= ClientSize.Height - edge) m.Result = (IntPtr)15;
            }
            else if (m.Msg == 0x24) // WM_GETMINMAXINFO : hauteur la plus petite
                Marshal.WriteInt32(m.LParam, 28, _minHeight);
        }

        protected override void OnResizeEnd(EventArgs e)
        {
            base.OnResizeEnd(e);
            int h = (int)Math.Round(Height / Theme.Scale);
            if (h != _lastHeight) SavedHeight = _lastHeight = h;
        }
        protected override void OnResizeBegin(EventArgs e) { _lastHeight = (int)Math.Round(Height / Theme.Scale); base.OnResizeBegin(e); }
        int _lastHeight;

        public void BringUp()
        {
            if (!Visible)
            {
                var a = Screen.PrimaryScreen.WorkingArea;
                Height = Fit(Height);
                Location = new Point(a.Right - Width - Theme.S(12), a.Bottom - Height - Theme.S(12));
                Show();
            }
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            Activate();
            FirstFocus?.Focus();
        }

        Rectangle CloseBox => new Rectangle(ClientSize.Width - Theme.S(52), Theme.S(8), Theme.S(40), Theme.S(36));

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            FullText.Begin(this);
            Theme.Smooth(g);
            using (var pen = new Pen(Theme.Line)) g.DrawRectangle(pen, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            g.DrawImage(Picture, Theme.S(18), Theme.S(15), Theme.S(22), Theme.S(22));
            Theme.Write(g, Text, _brand, Theme.Text, new Rectangle(Theme.S(50), Theme.S(12), Theme.S(240), Theme.S(28)));
            Theme.Fill(g, new RectangleF(ClientSize.Width / 2f - Theme.S(22), ClientSize.Height - Theme.S(7), Theme.S(44), Theme.S(3)), Theme.S(2), Theme.Line); // poignée
            var c = CloseBox;
            if (_hoverClose) Theme.Fill(g, c, Theme.S(10), Theme.CardHover);
            using (var pen = new Pen(_hoverClose ? Theme.Text : Theme.Dim, Theme.S(1.6f)))
            {
                float m = Theme.S(5), cx = c.X + c.Width / 2f, cy = c.Y + c.Height / 2f;
                g.DrawLine(pen, cx - m, cy - m, cx + m, cy + m); g.DrawLine(pen, cx - m, cy + m, cx + m, cy - m);
            }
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

        protected void Ui(Action a) { if (!IsDisposed && IsHandleCreated) try { BeginInvoke(a); } catch (InvalidOperationException) { } }

        protected override void Dispose(bool disposing)
        {
            base.Dispose(disposing);
            if (disposing) { Picture.Dispose(); _brand.Dispose(); }
        }
    }
}
