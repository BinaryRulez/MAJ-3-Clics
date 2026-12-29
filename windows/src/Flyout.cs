using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace Maj3Clics
{
    /// <summary>Fenêtre sans bord qui s'ouvre près de l'horloge, comme les panneaux de Windows. Fermer la range, sans quitter l'appli.</summary>
    class Flyout : Form
    {
        readonly Font _brand = Theme.Font(15, FontStyle.Regular, true);
        protected readonly Image Picture;
        protected Control FirstFocus;
        bool _hoverClose;

        protected Flyout(Icon icon, string title, int width, int height)
        {
            Text = title; Icon = icon;
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            BackColor = Theme.Back; ForeColor = Theme.Text; DoubleBuffered = true; KeyPreview = true;
            ClientSize = new Size(Theme.S(width), Math.Min(Theme.S(height), Screen.PrimaryScreen.WorkingArea.Height - Theme.S(24)));
            using (var big = new Icon(icon, 128, 128)) Picture = big.ToBitmap();
        }

        protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ClassStyle |= 0x20000; return p; } } // ombre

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
            FirstFocus?.Focus();
        }

        Rectangle CloseBox => new Rectangle(ClientSize.Width - Theme.S(52), Theme.S(8), Theme.S(40), Theme.S(36));

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Theme.Smooth(g);
            using (var pen = new Pen(Theme.Line)) g.DrawRectangle(pen, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            g.DrawImage(Picture, Theme.S(18), Theme.S(15), Theme.S(22), Theme.S(22));
            Theme.Write(g, Text, _brand, Theme.Text, new Rectangle(Theme.S(50), Theme.S(12), Theme.S(240), Theme.S(28)));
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
