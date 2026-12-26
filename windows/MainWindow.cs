using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

namespace Eurozone
{
    sealed class MainWindow : Form
    {
        public IntPtr Target;
        public bool Active { get; private set; }
        readonly Button toggle;
        readonly Label status, description, version;
        readonly LinkLabel disableStartup;
        readonly TextBox test;
        readonly NotifyIcon tray;
        readonly ContextMenuStrip menu;
        readonly Timer idle = new Timer { Interval = 15000 };
        readonly Color ink = Color.FromArgb(23, 43, 74);
        readonly Color blue = Color.FromArgb(22, 79, 199);
        bool warned;

        public MainWindow()
        {
            Text = "Eurozone";
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            Font = new Font("Segoe UI", 10f);
            ForeColor = ink;
            BackColor = Color.White;
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            AutoScaleDimensions = new SizeF(96f, 96f);
            AutoScaleMode = AutoScaleMode.Dpi;
            ClientSize = new Size(440, 352);

            AddLabel("Shift + 4   →   €", 22, 20, 275, 48, 20, FontStyle.Bold);
            status = AddLabel("", 299, 28, 115, 32, 11, FontStyle.Bold);
            status.TextAlign = ContentAlignment.MiddleCenter;
            description = AddLabel("", 24, 78, 392, 62, 10, FontStyle.Regular);
            toggle = new Button {
                Location = new Point(24, 148), Size = new Size(392, 46), FlatStyle = FlatStyle.Flat,
                BackColor = blue, ForeColor = Color.White, Cursor = Cursors.Hand,
                Font = new Font(Font, FontStyle.Bold), TabIndex = 0
            };
            toggle.FlatAppearance.BorderSize = 0;
            toggle.Click += delegate { if (Switch(!Active) && Active) test.Focus(); };
            Controls.Add(toggle);
            AddLabel("Try Shift + 4 here", 24, 211, 390, 26, 10, FontStyle.Regular);
            test = new TextBox {
                Location = new Point(24, 241), Width = 392, Font = new Font("Segoe UI", 13),
                AccessibleName = "Test Shift + 4", TabIndex = 1
            };
            Controls.Add(test);
            var region = new LinkLabel {
                Location = new Point(22, 300), AutoSize = true, Text = "Regional settings…",
                LinkColor = blue, TabIndex = 2
            };
            region.LinkClicked += delegate {
                try { Process.Start(Path.Combine(Program.Folder, "eurozone.cmd"), "--menu"); }
                catch (Exception ex) { MessageBox.Show(this, ex.Message, Text); }
            };
            Controls.Add(region);
            version = AddLabel("Eurozone  " + new Version(Application.ProductVersion).ToString(3),
                242, 299, 174, 24, 9, FontStyle.Regular);
            version.TextAlign = ContentAlignment.MiddleRight;
            disableStartup = new LinkLabel {
                Location = new Point(269, 300), AutoSize = true, Text = "Turn off at sign-in",
                LinkColor = blue, TabIndex = 3
            };
            disableStartup.LinkClicked += delegate { Switch(false); };
            Controls.Add(disableStartup);

            menu = new ContextMenuStrip();
            menu.Items.Add("Open Eurozone", null, delegate { Open(); });
            menu.Items.Add("Turn off Shift+4", null, delegate { if (!Switch(false)) Open(); });
            tray = new NotifyIcon { Icon = Icon, ContextMenuStrip = menu, Text = "Eurozone · Shift+4 types €" };
            tray.MouseClick += delegate(object sender, MouseEventArgs e) { if (e.Button == MouseButtons.Left) Open(); };
            // A CLI caller might disappear between spawning the host and sending Enable.
            idle.Tick += delegate { if (!Visible && !Active) Quit(); };
            idle.Start();
            RefreshState("");
        }

        Label AddLabel(string text, int x, int y, int width, int height, int points, FontStyle style)
        {
            var label = new Label {
                Location = new Point(x, y), Size = new Size(width, height), Text = text,
                Font = new Font(Font.FontFamily, points, style), TextAlign = ContentAlignment.MiddleLeft
            };
            Controls.Add(label);
            return label;
        }

        void RefreshState(string error)
        {
            tray.Visible = Active;
            status.Text = Active ? "ON" : "OFF";
            status.BackColor = Active ? Color.FromArgb(220, 248, 236) : Color.FromArgb(236, 241, 249);
            status.ForeColor = Active ? Color.FromArgb(0, 105, 74) : ink;
            toggle.Text = Active ? "Turn off" : "Turn on";
            // A saved On choice may have failed at login, e.g. a key conflict.
            disableStartup.Visible = !Active && error.Length > 0;
            version.Visible = Active || error.Length == 0;
            description.ForeColor = error.Length > 0 ? Color.Firebrick : ink;
            description.Text = error.Length > 0 ? error : Active
                ? "Starts when you sign in. Close this window to keep Eurozone running in the notification area."
                : "Turn on to type € after every sign-in. This replaces the usual Shift + 4 character, even on layouts where it types 4.";
        }

        public void Open()
        {
            idle.Stop();
            Show();
            WindowState = FormWindowState.Normal;
            Activate();
            test.Focus();
        }

        public bool Switch(bool on)
        {
            try
            {
                bool changed = on != Active;
                if (changed)
                {
                    if (on) Hotkey.Register(Target);
                    else Hotkey.Release(Target);
                    Active = on;
                }
                try { Program.Save(on); }
                catch
                {
                    if (changed)
                    {
                        if (on) Hotkey.Release(Target);
                        else Hotkey.Register(Target);
                        Active = !on;
                    }
                    throw;
                }
                warned = false;
                idle.Stop();
                RefreshState("");
                if (!on && !Visible) Quit();
                return true;
            }
            catch (Exception ex)
            {
                Program.Log(ex.Message);
                RefreshState(ex.Message);
                return false;
            }
        }

        public void TypeEuro()
        {
            if (Hotkey.SendEuro() || warned) return;
            warned = true;
            const string message = "Windows blocked typing €. Try a regular window. Administrator windows may block Eurozone.";
            Program.Log(message);
            RefreshState(message);
            tray.ShowBalloonTip(5000, Text, message, ToolTipIcon.Warning);
        }

        public void Quit()
        {
            tray.Visible = false;
            Application.ExitThread();
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            // WinForms reports a bare WM_CLOSE (including some shell close
            // commands) as TaskManagerClosing. Do not dispose the tray's form
            // while the message loop and hotkey still belong to this process.
            if (Active && (e.CloseReason == CloseReason.UserClosing ||
                           e.CloseReason == CloseReason.TaskManagerClosing))
            {
                e.Cancel = true;
                test.Clear();
                Hide();
            }
            base.OnFormClosing(e);
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            base.OnFormClosed(e);
            Quit();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) { idle.Dispose(); tray.Dispose(); menu.Dispose(); }
            base.Dispose(disposing);
        }
    }
}
