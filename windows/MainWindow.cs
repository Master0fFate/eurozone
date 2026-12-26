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
        Button toggle;
        Label heading, status, description, testLabel;
        CheckBox useControl;
        LinkLabel disableStartup;
        TextBox test;
        readonly NotifyIcon tray;
        readonly ContextMenuStrip menu;
        readonly Timer idle = new Timer { Interval = 15000 };
        readonly Color ink = Color.FromArgb(23, 43, 74);
        readonly Color blue = Color.FromArgb(22, 79, 199);
        bool warned;
        string lastError = "";

        public MainWindow()
        {
            Text = "Eurozone";
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            menu = new ContextMenuStrip();
            menu.Items.Add("Open Eurozone", null, delegate { Open(); });
            menu.Items.Add("Currency and unit converter", null, delegate { OpenConverter(); });
            menu.Items.Add("Turn off shortcut", null, delegate { if (!Switch(false)) Open(); });
            tray = new NotifyIcon { Icon = Icon, ContextMenuStrip = menu, Text = "Eurozone" };
            tray.MouseClick += delegate(object sender, MouseEventArgs e) { if (e.Button == MouseButtons.Left) Open(); };
            idle.Tick += delegate { if (!Visible && !Active) Quit(); };
            idle.Start();
        }

        void OpenConverter()
        {
            try
            {
                string page = Path.Combine(Program.Folder, "Eurozone-Converter.html");
                if (!File.Exists(page)) throw new IOException("Reinstall Eurozone to restore the converter.");
                Process.Start(new ProcessStartInfo(page) { UseShellExecute = true });
            }
            catch (Exception ex) { MessageBox.Show(ex.Message, "Eurozone", MessageBoxButtons.OK, MessageBoxIcon.Error); }
        }

        void ToolButton(string text, int x, int index, EventHandler click)
        {
            var button = new Button {
                Text = text, ForeColor = blue, BackColor = Color.FromArgb(240, 245, 255),
                Location = new Point(x, 336), Size = new Size(202, 44),
                Cursor = Cursors.Hand, FlatStyle = FlatStyle.Flat, TabIndex = index
            };
            button.FlatAppearance.BorderSize = 0;
            button.Click += click;
            Controls.Add(button);
        }

        void BuildWindow()
        {
            Font = new Font("Segoe UI", 10f);
            ForeColor = ink;
            BackColor = Color.White;
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            AutoScaleDimensions = new SizeF(96f, 96f);
            AutoScaleMode = AutoScaleMode.Dpi;
            ClientSize = new Size(464, 431);

            heading = AddLabel("", 22, 16, 313, 48, 19, FontStyle.Bold);
            status = AddLabel("", 339, 25, 101, 32, 11, FontStyle.Bold);
            status.TextAlign = ContentAlignment.MiddleCenter;
            description = AddLabel("", 24, 69, 416, 62, 10, FontStyle.Regular);
            useControl = new CheckBox {
                Text = "Use Ctrl + Shift + 4 to keep Shift + 4 free",
                Location = new Point(24, 134), Size = new Size(416, 28),
                TabIndex = 0, Checked = Program.UseControl
            };
            useControl.CheckedChanged += delegate {
                try { Program.SelectShortcut(useControl.Checked); RefreshState(""); }
                catch (Exception ex) { useControl.Checked = Program.UseControl; RefreshState(ex.Message); }
            };
            Controls.Add(useControl);
            toggle = new Button {
                Location = new Point(24, 176), Size = new Size(416, 46), FlatStyle = FlatStyle.Flat,
                BackColor = blue, ForeColor = Color.White, Cursor = Cursors.Hand,
                Font = new Font(Font, FontStyle.Bold), TabIndex = 1
            };
            toggle.FlatAppearance.BorderSize = 0;
            toggle.Click += delegate { if (Switch(!Active) && Active) test.Focus(); };
            Controls.Add(toggle);
            testLabel = AddLabel("", 24, 238, 416, 26, 10, FontStyle.Regular);
            test = new TextBox {
                Location = new Point(24, 270), Width = 416, Font = new Font("Segoe UI", 13),
                TabIndex = 2
            };
            Controls.Add(test);
            ToolButton("Regional settings", 24, 3, delegate {
                try { using (var dialog = new RegionWindow(Icon)) dialog.ShowDialog(this); }
                catch (Exception ex) { MessageBox.Show(this, ex.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Error); }
            });
            ToolButton("Converter", 238, 4, delegate { OpenConverter(); });
            var version = AddLabel("Eurozone  " + new Version(Application.ProductVersion).ToString(3),
                264, 392, 174, 24, 9, FontStyle.Regular);
            version.TextAlign = ContentAlignment.MiddleRight;
            disableStartup = new LinkLabel {
                Location = new Point(24, 394), AutoSize = true, Text = "Turn off at sign-in",
                LinkColor = blue, TabIndex = 5
            };
            disableStartup.LinkClicked += delegate { Switch(false); };
            Controls.Add(disableStartup);

            RefreshState(lastError);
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
            tray.Text = "Eurozone · " + Program.Chord + " types €";
            tray.Visible = Active;
            lastError = error;
            if (toggle == null) return;
            heading.Text = Program.Chord.Replace("+", " + ") + "   →   €";
            testLabel.Text = "Try " + Program.Chord + " here";
            test.AccessibleName = testLabel.Text;
            useControl.Enabled = !Active;
            status.Text = Active ? "ON" : "OFF";
            status.BackColor = Active ? Color.FromArgb(220, 248, 236) : Color.FromArgb(236, 241, 249);
            status.ForeColor = Active ? Color.FromArgb(0, 105, 74) : ink;
            toggle.Text = Active ? "Turn off" : "Turn on";
            disableStartup.Visible = !Active && error.Length > 0;
            description.ForeColor = error.Length > 0 ? Color.Firebrick : ink;
            description.Text = error.Length > 0 ? error : Active
                ? "Starts at sign-in. Close this window to leave the shortcut on in the tray. Turn it off to change keys."
                : Program.UseControl
                    ? "Turn on to type € after every sign-in. This replaces Ctrl+Shift+4 in apps that already use it."
                    : "Turn on to type € after every sign-in. This replaces Shift+4, including on layouts where it types the digit 4.";
        }

        public void Open()
        {
            idle.Stop();
            if (toggle == null) BuildWindow();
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
