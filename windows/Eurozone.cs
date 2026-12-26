// Windows 10/11, .NET Framework 4.x. No global keyboard listener or clipboard.
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: System.Reflection.AssemblyTitle("Eurozone")]
[assembly: System.Reflection.AssemblyProduct("Eurozone")]
[assembly: System.Reflection.AssemblyVersion("3.1.0.0")]

namespace Eurozone
{
    static class Program
    {
        public static readonly string Folder = AppDomain.CurrentDomain.BaseDirectory;
        static readonly string ConfigPath = Path.Combine(Folder, "config.path");
        public static string Config;
        public static string ModeFile { get { return Path.Combine(Config, "mode"); } }
        const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
        const string Approved = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
        const string Name = "eurozone";
        static string Startup { get { return "\"" + Application.ExecutablePath + "\" --startup"; } }

        public static bool SavedOn()
        {
            return File.Exists(ModeFile) && File.ReadAllText(ModeFile).Trim() == "euro";
        }

        public static void Save(bool on)
        {
            if (on)
            {
                if (Startup.Length > 260)
                    throw new IOException("The startup path is too long. Install in a shorter folder.");
                using (var key = Registry.CurrentUser.OpenSubKey(Approved))
                {
                    var data = key == null ? null : key.GetValue(Name) as byte[];
                    if (data != null && data.Length > 0 && (data[0] == 3 || data[0] == 7))
                        throw new IOException("Windows has disabled Eurozone. Enable it in Settings > Apps > Startup, then try again.");
                }
            }
            Directory.CreateDirectory(Config);
            string staged = Path.Combine(Config, ".mode-" + Guid.NewGuid().ToString("N"));
            using (var key = Registry.CurrentUser.CreateSubKey(Run))
            {
                string previous = key.GetValue(Name) as string;
                try
                {
                    File.WriteAllText(staged, on ? "euro\r\n" : "dollar\r\n");
                    if (on) key.SetValue(Name, Startup);
                    else key.DeleteValue(Name, false);
                    if ((string)key.GetValue(Name) != (on ? Startup : null))
                        throw new IOException("Windows did not save the startup setting.");
                    if (File.Exists(ModeFile)) File.Replace(staged, ModeFile, null);
                    else File.Move(staged, ModeFile);
                }
                catch
                {
                    if (previous != null) key.SetValue(Name, previous);
                    else key.DeleteValue(Name, false);
                    throw;
                }
                finally { if (File.Exists(staged)) File.Delete(staged); }
            }
        }

        public static void Log(string error)
        {
            try
            {
                Directory.CreateDirectory(Config);
                File.WriteAllText(Path.Combine(Config, "hook.log"), DateTime.Now.ToString("s") + " " + error);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }

        // A message-only window is scoped to this desktop. Commands carry no
        // paths, text or pointers. Wait for the actual registration result.
        const string WindowName = "Eurozone.Shift4.5A8349E8";
        static readonly IntPtr MessageOnly = new IntPtr(-3);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string name);
        [DllImport("user32.dll", SetLastError = true)]
        static extern bool PostMessage(IntPtr hwnd, int msg, IntPtr w, IntPtr l);
        [DllImport("user32.dll", SetLastError = true)]
        static extern IntPtr SendMessageTimeout(IntPtr hwnd, int msg, IntPtr w, IntPtr l, int flags, int ms, out IntPtr result);
        public const int Show = 0x8001, Enable = 0x8002, Disable = 0x8003, Status = 0x8004, Shutdown = 0x8005;

        public class Endpoint : NativeWindow, IDisposable
        {
            readonly MainWindow app;
            public Endpoint(MainWindow window)
            {
                app = window;
                CreateHandle(new CreateParams { Parent = MessageOnly, Caption = WindowName });
            }
            protected override void WndProc(ref Message m)
            {
                bool ok = true;
                switch (m.Msg)
                {
                    case Show: app.Open(); break;
                    case Enable: ok = app.Switch(true); break;
                    case Disable: ok = app.Switch(false); break;
                    case Status: ok = app.Active; break;
                    case Shutdown: app.Quit(); break;
                    case 0x0312: // WM_HOTKEY
                        if (app.Active && m.WParam.ToInt32() == Hotkey.Id) app.TypeEuro();
                        break;
                    default: base.WndProc(ref m); return;
                }
                m.Result = ok ? new IntPtr(1) : IntPtr.Zero;
            }
            protected override void OnThreadException(Exception error)
            {
                Log(error.ToString());
                Application.ExitThread();
            }
            public void Dispose() { DestroyHandle(); }
        }

        static int Send(IntPtr hwnd, int request)
        {
            if (request == 0) return 0;
            // Window activation and shutdown can themselves send messages.
            // Let the UI thread handle them outside the caller's SendMessage.
            if (request == Show || request == Shutdown)
            {
                if (!PostMessage(hwnd, request, IntPtr.Zero, IntPtr.Zero))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                return 0;
            }
            IntPtr result;
            if (SendMessageTimeout(hwnd, request, IntPtr.Zero, IntPtr.Zero, 2, 8000, out result) == IntPtr.Zero)
                throw new TimeoutException("Eurozone is not responding.");
            return result == IntPtr.Zero ? 1 : 0;
        }

        static int RunApp(string command)
        {
            int request;
            switch (command)
            {
                case "--app": request = Show; break;
                case "--on": request = Enable; break;
                case "--off": request = Disable; break;
                case "--status": request = Status; break;
                case "--shutdown": request = Shutdown; break;
                case "--startup": request = 0; break;
                case "--background": request = 0; break;
                default: return 2;
            }

            // Serialize the find/create step, including a simultaneous login
            // and Start menu launch. Release the gate before sending messages.
            using (var gate = new Mutex(false, @"Local\Eurozone.Shift4.5A8349E8"))
            {
                try { if (!gate.WaitOne(10000)) throw new TimeoutException("Eurozone is busy."); }
                catch (AbandonedMutexException) { }
                IntPtr hwnd = FindWindowEx(MessageOnly, IntPtr.Zero, null, WindowName);
                if (hwnd != IntPtr.Zero)
                {
                    gate.ReleaseMutex();
                    return Send(hwnd, request);
                }
                if (request == Status || request == Shutdown || request == Disable)
                {
                    if (request == Disable) Save(false);
                    gate.ReleaseMutex();
                    return request == Status ? 1 : 0;
                }
                if (request == Enable)
                {
                    gate.ReleaseMutex();
                    using (var child = Process.Start(Application.ExecutablePath, "--background"))
                    {
                        var clock = Stopwatch.StartNew();
                        while ((hwnd = FindWindowEx(MessageOnly, IntPtr.Zero, null, WindowName)) == IntPtr.Zero)
                        {
                            if (clock.ElapsedMilliseconds > 10000 || child.HasExited)
                                throw new IOException("Eurozone could not start. Try opening it from Start.");
                            Thread.Sleep(50);
                        }
                    }
                    return Send(hwnd, request);
                }
                bool restore = command != "--background" && SavedOn();
                if (command == "--startup" && !restore) { gate.ReleaseMutex(); return 0; }
                using (var window = new MainWindow())
                using (var endpoint = new Endpoint(window))
                {
                    window.Target = endpoint.Handle;
                    gate.ReleaseMutex();
                    if (restore) window.Switch(true);
                    if (request == Show || (restore && !window.Active)) window.Open();
                    Application.Run();
                }
            }
            return 0;
        }

        [STAThread]
        static int Main(string[] args)
        {
            Application.ThreadException += delegate(object sender, ThreadExceptionEventArgs e) {
                Log(e.Exception.ToString());
                Application.ExitThread();
            };
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try
            {
                if (args.Length > 1) return 2;
                if (args.Length == 1 && args[0] == "--install") return Setup.Install(false);
                if (args.Length == 0 && !File.Exists(ConfigPath)) return Setup.Install(true);
                Config = File.Exists(ConfigPath) ? File.ReadAllText(ConfigPath).Trim() :
                    Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "eurozone");
                return RunApp(args.Length == 0 ? "--app" : args[0]);
            }
            catch (Exception ex)
            {
                if (Config != null) Log(ex.Message);
                if (args.Length == 0 || args[0] == "--app" || args[0] == "--startup")
                    MessageBox.Show(ex.Message, "Eurozone", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
    }

    static class Hotkey
    {
        public const int Id = 0x45A4;
        [DllImport("user32.dll", SetLastError = true)]
        static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);
        [DllImport("user32.dll", SetLastError = true)]
        static extern bool UnregisterHotKey(IntPtr window, int id);
        [DllImport("user32.dll", SetLastError = true)]
        static extern uint SendInput(uint count, Input[] inputs, int size);

        [StructLayout(LayoutKind.Sequential)]
        struct Keyboard { public ushort vk, scan; public uint flags, time; public UIntPtr extra; }
        [StructLayout(LayoutKind.Sequential)]
        struct Mouse { public int x, y; public uint data, flags, time; public UIntPtr extra; }
        [StructLayout(LayoutKind.Explicit)]
        struct Payload
        {
            [FieldOffset(0)] public Keyboard key;
            [FieldOffset(0)] public Mouse mouse; // dictates native INPUT union size on x86 and x64
        }
        [StructLayout(LayoutKind.Sequential)]
        struct Input { public uint type; public Payload data; }

        public static void Register(IntPtr window)
        {
            if (RegisterHotKey(window, Id, 0x4004, 0x34)) return; // MOD_NOREPEAT | MOD_SHIFT, VK_4
            int error = Marshal.GetLastWin32Error();
            if (error == 1409) throw new IOException("Shift+4 is already in use. Close the other shortcut app and try again.");
            throw new Win32Exception(error);
        }
        public static void Release(IntPtr window)
        {
            if (!UnregisterHotKey(window, Id)) throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        public static bool SendEuro()
        {
            var inputs = new Input[2];
            for (int i = 0; i < inputs.Length; i++)
            {
                inputs[i].type = 1; // INPUT_KEYBOARD
                inputs[i].data.key.scan = 0x20AC;
                inputs[i].data.key.flags = i == 0 ? 4u : 6u; // UNICODE, then UNICODE | KEYUP
            }
            return SendInput(2, inputs, Marshal.SizeOf(typeof(Input))) == 2;
        }
    }
}
