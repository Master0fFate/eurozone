using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

namespace Eurozone
{
    static class Setup
    {

        public static int Install(bool interactive)
        {
            if (interactive) Application.EnableVisualStyles();
            const string prompt = "Install or update Eurozone for your Windows account?\n\n" +
                "Open Eurozone from Start to toggle the euro shortcut or convert currencies and units. Regional settings stay unchanged.";
            if (interactive && MessageBox.Show(prompt, "Eurozone Setup", MessageBoxButtons.OKCancel,
                               MessageBoxIcon.Information) != DialogResult.OK) return 0;
            string stage = Directory.CreateDirectory(Path.Combine(Path.GetTempPath(), "Eurozone-" + Guid.NewGuid().ToString("N"))).FullName;
            try
            {
                var assembly = Assembly.GetExecutingAssembly();
                foreach (string name in new[] { "eurozone.ps1", "eurozone.cmd", "eurozone-profiles.tsv", "Eurozone-Converter.html" })
                {
                    using (var input = assembly.GetManifestResourceStream(name))
                    using (var output = File.Create(Path.Combine(stage, name)))
                        input.CopyTo(output);
                }
                File.Copy(Application.ExecutablePath, Path.Combine(stage, "Eurozone.exe"));
                string powershell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
                var info = new ProcessStartInfo(powershell, "-NoProfile -STA -ExecutionPolicy Bypass -File \"" +
                    Path.Combine(stage, "eurozone.ps1") + "\" " + (interactive ? "--app" : "--install")) {
                    CreateNoWindow = true, UseShellExecute = false, RedirectStandardOutput = true
                };
                using (var child = Process.Start(info))
                {
                    string output = child.StandardOutput.ReadToEnd();
                    child.WaitForExit();
                    if (child.ExitCode != 0)
                        throw new IOException("Setup failed. " + output.Trim());
                }
            }
            finally { Directory.Delete(stage, true); }
            return 0;
        }
    }
}
