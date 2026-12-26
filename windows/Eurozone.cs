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
[assembly: System.Reflection.AssemblyVersion("3.2.0.0")]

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

        static string ShortcutFile { get { return Path.Combine(Config, "shortcut"); } }
        public static bool UseControl { get; private set; }
        public static string Chord { get { return UseControl ? "Ctrl+Shift+4" : "Shift+4"; } }

        public static void SelectShortcut(bool control)
        {
            if (UseControl == control) return;
            Directory.CreateDirectory(Config);
            string temp = Path.Combine(Config, ".shortcut-" + Guid.NewGuid().ToString("N"));
            try
            {
                File.WriteAllText(temp, control ? "ctrl-shift-4" : "shift-4");
                if (File.Exists(ShortcutFile)) File.Replace(temp, ShortcutFile, null);
                else File.Move(temp, ShortcutFile);
                UseControl = control;
            }
            finally { if (File.Exists(temp)) File.Delete(temp); }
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
            string target = on ? Startup : null;
            string mode = on ? "euro" : "dollar";
            bool saveMode = !File.Exists(ModeFile) || File.ReadAllText(ModeFile).Trim() != mode;
            string previous;
            using (var key = Registry.CurrentUser.OpenSubKey(Run))
                previous = key == null ? null : key.GetValue(Name) as string;
            if (!saveMode && previous == target) return;

            string staged = null;
            try
            {
                if (saveMode)
                {
                    Directory.CreateDirectory(Config);
                    staged = Path.Combine(Config, ".mode-" + Guid.NewGuid().ToString("N"));
                    File.WriteAllText(staged, mode + "\r\n");
                }
                if (previous != target) SetStartup(target);
                if (saveMode)
                {
                    if (File.Exists(ModeFile)) File.Replace(staged, ModeFile, null);
                    else File.Move(staged, ModeFile);
                }
            }
            catch
            {
                if (previous != target) SetStartup(previous);
                throw;
            }
            finally { if (staged != null && File.Exists(staged)) File.Delete(staged); }
        }

        static void SetStartup(string command)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(Run))
            {
                if (command == null) key.DeleteValue(Name, false);
                else key.SetValue(Name, command);
                if ((string)key.GetValue(Name) != command)
                    throw new IOException("Windows did not save the startup setting.");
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

        const string WindowName = "Eurozone.Shift4.5A8349E8";
        const string GateName = @"Local\" + WindowName;
        const string ReadyName = GateName + ".Ready";
        const int WmHotkey = 0x0312;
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
                    case WmHotkey:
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

            using (var gate = new Mutex(false, GateName))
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
                    using (var ready = new EventWaitHandle(false, EventResetMode.ManualReset, ReadyName))
                    {
                        gate.ReleaseMutex();
                        using (Process.Start(Application.ExecutablePath, "--background"))
                        {
                            if (!ready.WaitOne(10000))
                                throw new TimeoutException("Eurozone did not start. Try opening it from Start.");
                        }
                        hwnd = FindWindowEx(MessageOnly, IntPtr.Zero, null, WindowName);
                        if (hwnd == IntPtr.Zero) throw new IOException("Eurozone exited before activation.");
                    }
                    return Send(hwnd, request);
                }
                UseControl = File.Exists(ShortcutFile) && File.ReadAllText(ShortcutFile).Trim() == "ctrl-shift-4";
                bool restore = command != "--background" && SavedOn();
                if (command == "--startup" && !restore) { gate.ReleaseMutex(); return 0; }
                Application.ThreadException += delegate(object sender, ThreadExceptionEventArgs e) {
                    Log(e.Exception.ToString());
                    Application.ExitThread();
                };
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                using (var window = new MainWindow())
                using (var endpoint = new Endpoint(window))
                {
                    window.Target = endpoint.Handle;
                    EventWaitHandle ready;
                    if (EventWaitHandle.TryOpenExisting(ReadyName, out ready))
                        using (ready) ready.Set();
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
        const uint ShiftNoRepeat = 0x4004, Key4 = 0x34;
        const uint KeyboardInput = 1, Unicode = 4, KeyUp = 2;
        static readonly int InputSize = Marshal.SizeOf(typeof(Input));
        static readonly Input[] Euro = { Key(Unicode), Key(Unicode | KeyUp) };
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
            [FieldOffset(0)] public Mouse mouse;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct Input { public uint type; public Payload data; }

        public static void Register(IntPtr window)
        {
            uint modifiers = Program.UseControl ? ShiftNoRepeat | 2U : ShiftNoRepeat;
            if (RegisterHotKey(window, Id, modifiers, Key4)) return;
            int error = Marshal.GetLastWin32Error();
            if (error == 1409) throw new IOException(Program.Chord + " is already in use. Choose another shortcut or close the conflicting app.");
            throw new Win32Exception(error);
        }
        public static void Release(IntPtr window)
        {
            if (!UnregisterHotKey(window, Id)) throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        static Input Key(uint flags)
        {
            var input = new Input { type = KeyboardInput };
            input.data.key.scan = 0x20AC;
            input.data.key.flags = flags;
            return input;
        }

        public static bool SendEuro()
        {
            return SendInput(2, Euro, InputSize) == 2;
        }
    }
}
