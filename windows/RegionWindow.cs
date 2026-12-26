using System;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace Eurozone
{
    sealed class RegionWindow : Form
    {
        sealed class Profile
        {
            public string Id, Name, Culture;
            public override string ToString() { return Name + "   ·   " + Culture; }
        }

        readonly ComboBox countries;
        readonly Label summary, saved, message;
        readonly Button apply, check, restore;
        readonly string activeFile = Path.Combine(Program.Config, "profile.active");
        readonly string backupFile = Path.Combine(Program.Config, "profile.backup.reg");
        bool busy;

        public RegionWindow(Icon icon)
        {
            Text = "Eurozone regional settings";
            Icon = icon;
            Font = new Font("Segoe UI", 10);
            ForeColor = Color.FromArgb(23, 43, 74);
            BackColor = Color.White;
            StartPosition = FormStartPosition.CenterParent;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            AutoScaleDimensions = new SizeF(96f, 96f);
            AutoScaleMode = AutoScaleMode.Dpi;
            ClientSize = new Size(484, 470);
            AddLabel("Regional settings", 14, 42, 17, FontStyle.Bold);
            saved = AddLabel("", 57, 28, 10, FontStyle.Regular);
            countries = new ComboBox {
                Location = new Point(24, 99), Width = 436, DropDownStyle = ComboBoxStyle.DropDownList,
                AccessibleName = "Country formats", TabIndex = 0, MaxDropDownItems = 12
            };
            Controls.Add(countries);
            summary = AddLabel("", 144, 82, 11, FontStyle.Regular);
            summary.Padding = new Padding(12, 4, 8, 4);
            summary.BackColor = Color.FromArgb(240, 245, 255);
            AddLabel("Sets formats, home country, 24-hour time, metric units, A4 and Monday-first weeks. Keeps your language, keyboard and time zone.", 236, 68, 10, FontStyle.Regular);
            apply = AddButton("Apply", 24, 1);
            apply.BackColor = Color.FromArgb(22, 79, 199);
            apply.ForeColor = Color.White;
            check = AddButton("Check saved", 174, 2);
            restore = AddButton("Restore", 324, 3);
            message = AddLabel("The first change saves your original settings for Restore.", 374, 78, 10, FontStyle.Regular);
            string selected = SavedId() ?? "IE-EN";
            foreach (string row in File.ReadLines(Path.Combine(Program.Folder, "eurozone-profiles.tsv")))
            {
                string[] fields = row.Split('|');
                if (fields.Length != 3 || !Regex.IsMatch(fields[0], @"^[A-Z]{2}(-[A-Z]{2})?$")) continue;
                int index = countries.Items.Add(new Profile { Id = fields[0], Name = fields[1], Culture = fields[2] });
                if (fields[0] == selected) countries.SelectedIndex = index;
            }
            if (countries.Items.Count == 0) throw new InvalidDataException("The country catalog is empty.");
            if (countries.SelectedIndex < 0) countries.SelectedIndex = 0;
            countries.SelectedIndexChanged += delegate { Preview(); };
            apply.Click += async delegate {
                var country = (Profile)countries.SelectedItem;
                if (Confirm("Apply " + country.Name + " formats and home country to your Windows account?"))
                    await Run("--profile " + country.Id, "Applied " + country.Name + ". Restart open apps or sign out to refresh their formats.");
            };
            restore.Click += async delegate {
                if (Confirm("Restore your original formats and home country? This also undoes later edits to those settings."))
                    await Run("--restore-profile", "Original formats restored. Restart open apps or sign out to refresh their formats.");
            };
            check.Click += async delegate {
                await Run("--verify-profile", "Windows formats and home country match the saved profile.");
            };
            RefreshSaved();
            Preview();
        }

        Label AddLabel(string text, int y, int height, int points, FontStyle style)
        {
            var label = new Label {
                Text = text, Location = new Point(24, y), Size = new Size(436, height),
                Font = new Font(Font.FontFamily, points, style), TextAlign = ContentAlignment.MiddleLeft
            };
            Controls.Add(label);
            return label;
        }

        Button AddButton(string text, int x, int index)
        {
            var button = new Button {
                Text = text, Location = new Point(x, 318), Size = new Size(136, 44),
                BackColor = Color.FromArgb(240, 245, 255), ForeColor = Color.FromArgb(22, 79, 199),
                FlatStyle = FlatStyle.Flat, Cursor = Cursors.Hand, TabIndex = index
            };
            button.FlatAppearance.BorderSize = 0;
            Controls.Add(button);
            return button;
        }

        bool Confirm(string question)
        {
            return MessageBox.Show(this, question, Text, MessageBoxButtons.OKCancel, MessageBoxIcon.Question,
                MessageBoxDefaultButton.Button2) == DialogResult.OK;
        }

        string SavedId()
        {
            return File.Exists(activeFile) ? File.ReadAllText(activeFile).Split('|')[0].Trim() : null;
        }

        void RefreshSaved()
        {
            string id = SavedId();
            saved.Text = id == null ? "No Eurozone profile applied" : "Saved profile   " + id;
            restore.Enabled = !busy && File.Exists(backupFile);
            check.Enabled = !busy && id != null;
        }

        void Preview()
        {
            try
            {
                var country = (Profile)countries.SelectedItem;
                var culture = new CultureInfo(country.Culture, false);
                culture.NumberFormat.CurrencySymbol = "€";
                culture.NumberFormat.CurrencyDecimalDigits = 2;
                culture.DateTimeFormat.TimeSeparator = ":";
                var sample = new DateTime(2026, 12, 31, 17, 45, 30);
                summary.Text = sample.ToString("d", culture) + "     " + sample.ToString("HH:mm:ss", culture) +
                    "\r\n" + 1234567.89m.ToString("N2", culture) + "     " + (-1234.56m).ToString("C", culture);
                apply.Enabled = !busy;
            }
            catch (CultureNotFoundException)
            {
                summary.Text = "This version of Windows does not support this locale.";
                apply.Enabled = false;
            }
        }

        async Task Run(string command, string success)
        {
            if (busy) return;
            busy = true;
            countries.Enabled = apply.Enabled = check.Enabled = restore.Enabled = false;
            message.ForeColor = ForeColor;
            message.Text = "Checking your Windows settings…";
            try
            {
                string powershell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
                string script = Path.Combine(Program.Folder, "eurozone.ps1");
                var info = new ProcessStartInfo(powershell,
                    "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + script + "\" " + command) {
                    CreateNoWindow = true, UseShellExecute = false, RedirectStandardOutput = true,
                    StandardOutputEncoding = Encoding.UTF8
                };
                info.EnvironmentVariables["EUROZONE_GUI"] = "1";
                using (var child = Process.Start(info))
                {
                    string output = await child.StandardOutput.ReadToEndAsync();
                    await Task.Run((Action)child.WaitForExit);
                    if (child.ExitCode != 0)
                        throw new IOException(output.Trim().Length > 0 ? output.Trim() : "Could not finish. Check the regional settings from eurozone.cmd --menu.");
                }
                message.Text = success;
            }
            catch (Exception ex)
            {
                message.ForeColor = Color.Firebrick;
                message.Text = ex.Message;
                if (message.Text.Length > 145) MessageBox.Show(this, ex.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally
            {
                busy = false;
                countries.Enabled = true;
                RefreshSaved();
                Preview();
            }
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (busy && e.CloseReason == CloseReason.UserClosing) e.Cancel = true;
            base.OnFormClosing(e);
        }
    }
}
