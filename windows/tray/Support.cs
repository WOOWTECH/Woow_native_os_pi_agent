// The tray's settings, Start at Login, the Windows side of the port, the reachability probe and the dialogs.
//
// Forked from upstream Pi Web's packaging/windows/launcher/Support.cs and the dialog part of Program.cs (v0.25.0,
// 167d493, MIT, (c) 2026 agegr; THIRD_PARTY_NOTICES.md). Changed for the kit: the settings key and folder are Pi Agent
// Tray's; the port is saved by the kit inside WSL (pi-agent port), so only the Windows-side check stays here; remote
// access and its DPAPI password are gone (the kit refuses remote access on WSL2); the update check asks the kit
// (pi-agent update-check) instead of downloading upstream's zip; a probe tells whether Pi Web answers from Windows.

using System;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;
using Microsoft.Win32;

namespace PiAgentTray
{
    /// HKCU\Software\WOOWTECH\Pi Agent Tray for switches, %LOCALAPPDATA%\Pi Agent Tray for files (its log, the state
    /// file, the copy of Pi Web's log). Nothing of Pi Agent itself is kept on the Windows side: that stays in WSL.
    static class Settings
    {
        public const string Name = "Pi Agent Tray";
        const string Key = @"Software\WOOWTECH\Pi Agent Tray";

        public static string DataDir
        {
            get
            {
                var overridden = Environment.GetEnvironmentVariable("PI_AGENT_TRAY_DATA");
                if (!string.IsNullOrEmpty(overridden)) return overridden;
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), Name);
            }
        }

        public static string Get(string name)
        {
            using (var key = Registry.CurrentUser.OpenSubKey(Key))
                return key == null ? null : key.GetValue(name) as string;
        }

        public static void Set(string name, string value)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(Key))
            {
                if (value == null) key.DeleteValue(name, false);
                else key.SetValue(name, value);
            }
        }

        /// The WSL distribution and Linux user the tray drives (saved when given with --distro / --user).
        public static string Distro { get { return Get("Distro"); } set { Set("Distro", value); } }
        public static string User { get { return Get("User"); } set { Set("User", value); } }
        public static string SeenUpdateVersion { get { return Get("SeenUpdateVersion"); } set { Set("SeenUpdateVersion", value); } }
    }

    /// Start at Login: the tray in the user's Run key (upstream's LoginItem, unchanged but for the name). Task Manager
    /// and Settings list it and turn it off in a key of their own (StartupApproved, an odd first byte), so the menu reads
    /// both. Pi Web itself needs no entry: WSL's systemd starts it (linger) as soon as the tray starts the distribution.
    static class LoginItem
    {
        public const string Argument = "--login";
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        const string ApprovedKey = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";

        public static string Command { get { return "\"" + Application.ExecutablePath + "\" " + Argument; } }

        public static bool Enabled
        {
            get
            {
                var approved = Read(ApprovedKey) as byte[];
                return Read(RunKey) != null && (approved == null || approved.Length == 0 || approved[0] % 2 == 0);
            }
            set
            {
                using (var key = Registry.CurrentUser.CreateSubKey(ApprovedKey)) key.DeleteValue(Settings.Name, false);
                using (var key = Registry.CurrentUser.CreateSubKey(RunKey))
                {
                    if (value) key.SetValue(Settings.Name, Command);
                    else key.DeleteValue(Settings.Name, false);
                }
            }
        }

        /// What the Run key holds now (the self-test reads it back).
        public static string RunValue { get { return Read(RunKey) as string; } }

        /// The Run and StartupApproved values exactly as they are (value and kind), for the self-test to put back.
        public static object[] Snapshot()
        {
            return new object[] { Read(RunKey), Kind(RunKey), Read(ApprovedKey), Kind(ApprovedKey) };
        }

        public static void Restore(object[] snapshot)
        {
            Put(RunKey, snapshot[0], (RegistryValueKind)snapshot[1]);
            Put(ApprovedKey, snapshot[2], (RegistryValueKind)snapshot[3]);
        }

        static void Put(string path, object value, RegistryValueKind kind)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(path))
            {
                if (value == null) key.DeleteValue(Settings.Name, false);
                else key.SetValue(Settings.Name, value, kind);
            }
        }

        static RegistryValueKind Kind(string path)
        {
            using (var key = Registry.CurrentUser.OpenSubKey(path))
            {
                if (key == null || key.GetValue(Settings.Name) == null) return RegistryValueKind.Unknown;
                return key.GetValueKind(Settings.Name);
            }
        }

        /// The copy the user opened last is the one that starts (the folder may have moved).
        public static void Refresh()
        {
            try
            {
                var current = Read(RunKey);
                if (current == null || Equals(current, Command)) return;
                using (var key = Registry.CurrentUser.CreateSubKey(RunKey)) key.SetValue(Settings.Name, Command);
            }
            catch (Exception error) when (error is IOException || error is UnauthorizedAccessException) { }
        }

        static object Read(string path)
        {
            using (var key = Registry.CurrentUser.OpenSubKey(path))
                return key == null ? null : key.GetValue(Settings.Name);
        }
    }

    /// The Windows side of a new port: upstream's check, kept because WSL forwards Pi Web's port to Windows' localhost,
    /// where another program, or Hyper-V's and WSL's reserved ranges, can already hold it. The kit checks the Linux side
    /// (pi-agent port) and saves the port there.
    static class Port
    {
        public const int Min = 1024;
        public const int Max = 65535;

        /// The Fetch standard's bad ports (the same list as the kit's pi-agent-settings.sh).
        static readonly int[] Reserved =
        {
            1719, 1720, 1723, 2049, 3659, 4045, 4190, 5060, 5061, 6000, 6566, 6665, 6666, 6667, 6668, 6669, 6679, 6697, 10080,
        };

        public static bool Allowed(int number)
        {
            return number >= Min && number <= Max && !Reserved.Contains(number);
        }

        public static string Text(int number)
        {
            return number.ToString(CultureInfo.InvariantCulture);
        }

        public static bool InUse(int number)
        {
            using (var client = new TcpClient())
            {
                try
                {
                    var attempt = client.BeginConnect("127.0.0.1", number, null, null);
                    if (attempt.AsyncWaitHandle.WaitOne(500) && client.Connected) return true;
                }
                catch (SocketException) { }
            }
            var listener = new TcpListener(IPAddress.Loopback, number);
            try
            {
                listener.Start();
                return false;
            }
            catch (SocketException) { return true; }
            finally { listener.Stop(); }
        }

        public static bool Available(int number)
        {
            return Allowed(number) && !InUse(number);
        }
    }

    /// Whether Pi Web answers from the Windows side, the way a browser on this computer reaches it: WSL forwards the
    /// distribution's localhost to Windows' localhost (NAT mode's localhostForwarding, or mirrored networking).
    static class Probe
    {
        /// The address that answers, or null: http://localhost:PORT, the address the tray opens, as soon as it answers;
        /// http://127.0.0.1:PORT only when it alone has answered for 10 s (localhost can resolve to ::1 first, which WSL
        /// may forward a moment later than 127.0.0.1), so the page does not flip between two origins (cookies, theme).
        public static string Find(string port, int timeoutMs)
        {
            var until = DateTime.UtcNow.AddMilliseconds(timeoutMs);
            DateTime? loopbackSince = null;
            while (true)
            {
                if (Answers("http://localhost:" + port)) return "http://localhost:" + port;
                if (Answers("http://127.0.0.1:" + port))
                {
                    if (loopbackSince == null) loopbackSince = DateTime.UtcNow;
                    if ((DateTime.UtcNow - loopbackSince.Value).TotalSeconds >= 10 || DateTime.UtcNow >= until) return "http://127.0.0.1:" + port;
                }
                else loopbackSince = null;
                if (DateTime.UtcNow >= until) return null;
                System.Threading.Thread.Sleep(1000);
            }
        }

        /// Any HTTP answer from Pi Web's /api/home (200, or a redirect to /login or 401 behind a password) counts.
        public static bool Answers(string url)
        {
            try
            {
                var request = (HttpWebRequest)WebRequest.Create(url + "/api/home");
                request.Timeout = 3000;
                request.ReadWriteTimeout = 3000;
                request.AllowAutoRedirect = false;
                request.Proxy = null;
                using (var response = (HttpWebResponse)request.GetResponse()) return (int)response.StatusCode < 500;
            }
            catch (WebException e)
            {
                var response = e.Response as HttpWebResponse;
                if (response == null) return false;
                using (response) return (int)response.StatusCode < 500;
            }
            catch (Exception) { return false; }
        }
    }

    /// A message with buttons of its own words (MessageBox only has OK, Yes, No...). Returns the index of the button
    /// clicked, or the last one when the window is closed. Upstream's, with the tray's name.
    static class Dialog
    {
        public static int Show(string title, string text, params string[] buttons)
        {
            var result = buttons.Length - 1;
            using (var form = Build(title, text, buttons, index => result = index)) form.ShowDialog();
            return result;
        }

        /// The dialog of Show, not shown yet (the screenshots draw it without waiting for a click).
        public static Form Build(string title, string text, string[] buttons, Action<int> chosen)
        {
            var form = NewForm();
            var layout = NewLayout(form, title, text);
            AddButtons(form, layout, buttons, chosen);
            return form;
        }

        public static Form NewForm()
        {
            var form = new Form
            {
                Text = L.T("app.name"),
                FormBorderStyle = FormBorderStyle.FixedDialog,
                StartPosition = FormStartPosition.CenterScreen,
                MaximizeBox = false,
                MinimizeBox = false,
                ShowInTaskbar = true,
                TopMost = true,
                AutoSize = true,
                AutoSizeMode = AutoSizeMode.GrowAndShrink,
                Font = SystemFonts.MessageBoxFont,
            };
            form.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            return form;
        }

        public static FlowLayoutPanel NewLayout(Form form, string title, string text)
        {
            var layout = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, Padding = new Padding(16) };
            layout.Controls.Add(new Label
            {
                Text = title,
                AutoSize = true,
                MaximumSize = new Size(440, 0),
                Font = new Font(form.Font.FontFamily, form.Font.Size * 1.2f, FontStyle.Bold),
                Margin = new Padding(0, 0, 0, 8),
            });
            if (text != "") layout.Controls.Add(new Label { Text = text, AutoSize = true, MaximumSize = new Size(440, 0) });
            form.Controls.Add(layout);
            return layout;
        }

        public static void AddProblem(FlowLayoutPanel layout, string problem)
        {
            layout.Controls.Add(new Label
            {
                Text = problem,
                AutoSize = true,
                MaximumSize = new Size(440, 0),
                ForeColor = Color.Firebrick,
                Margin = new Padding(0, 8, 0, 0),
            });
        }

        /// The first button is the default (Enter), the last one Esc.
        public static void AddButtons(Form form, FlowLayoutPanel layout, string[] buttons, Action<int> chosen)
        {
            var row = new FlowLayoutPanel
            {
                FlowDirection = FlowDirection.RightToLeft,
                AutoSize = true,
                Margin = new Padding(0, 16, 0, 0),
                MinimumSize = new Size(440, 0),
            };
            for (var i = 0; i < buttons.Length; i++)
            {
                var index = i;
                var button = new Button { Text = buttons[i], AutoSize = true, MinimumSize = new Size(88, 0) };
                button.Click += (s, e) => { chosen(index); form.Close(); };
                row.Controls.Add(button);
                if (i == 0) form.AcceptButton = button;
                if (i == buttons.Length - 1 && i > 0) form.CancelButton = button;
            }
            layout.Controls.Add(row);
        }
    }

    /// A port that is free on the Windows side, or the current one unchanged (upstream's PortDialog).
    static class PortDialog
    {
        public static Form Build(string title, string detail, string button, string text, string problem, Action<int> chosen, out TextBox box)
        {
            var form = Dialog.NewForm();
            var layout = Dialog.NewLayout(form, title, detail);
            if (problem != null) Dialog.AddProblem(layout, problem);
            box = new TextBox { Text = text, Width = 300, Margin = new Padding(0, 12, 0, 0) };
            layout.Controls.Add(box);
            Dialog.AddButtons(form, layout, new[] { button, L.T("button.cancel") }, chosen);
            form.ActiveControl = box;
            return form;
        }

        public static string Ask(string title, string detail, string button, string initial, string current)
        {
            var text = initial;
            string problem = null;
            while (true)
            {
                var ok = false;
                TextBox box;
                using (var form = Build(title, detail, button, text, problem, index => ok = index == 0, out box))
                {
                    form.ShowDialog();
                    if (!ok) return null;
                    text = box.Text.Trim();
                }
                int number;
                if (!int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out number) || !Port.Allowed(number))
                    problem = L.T("port.invalid");
                else if (Port.Text(number) == current || Port.Available(number))
                    return Port.Text(number);
                else
                    problem = L.T("port.unavailable", Port.Text(number));
            }
        }
    }

    /// A small JSON writer for the state file and the self-test report (strings, numbers, booleans).
    static class Json
    {
        public static string Str(string value)
        {
            if (value == null) return "null";
            var sb = new StringBuilder("\"");
            foreach (var c in value)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 0x20) sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                        else sb.Append(c);
                        break;
                }
            }
            return sb.Append('"').ToString();
        }

        public static string Bool(bool value) { return value ? "true" : "false"; }

        public static void WriteAtomic(string path, string text)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            var temp = path + ".tmp";
            File.WriteAllText(temp, text, new UTF8Encoding(false));
            if (File.Exists(path)) File.Delete(path);
            File.Move(temp, path);
        }
    }

    static class Native
    {
        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool DestroyIcon(IntPtr icon);

        public const int JobObjectExtendedLimitInformation = 9;
        public const uint JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x2000;
        public const uint JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK = 0x1000;

        [StructLayout(LayoutKind.Sequential)]
        public struct JOBOBJECT_BASIC_LIMIT_INFORMATION
        {
            public long PerProcessUserTimeLimit;
            public long PerJobUserTimeLimit;
            public uint LimitFlags;
            public UIntPtr MinimumWorkingSetSize;
            public UIntPtr MaximumWorkingSetSize;
            public uint ActiveProcessLimit;
            public UIntPtr Affinity;
            public uint PriorityClass;
            public uint SchedulingClass;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct IO_COUNTERS
        {
            public ulong ReadOperationCount;
            public ulong WriteOperationCount;
            public ulong OtherOperationCount;
            public ulong ReadTransferCount;
            public ulong WriteTransferCount;
            public ulong OtherTransferCount;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION
        {
            public JOBOBJECT_BASIC_LIMIT_INFORMATION BasicLimitInformation;
            public IO_COUNTERS IoInfo;
            public UIntPtr ProcessMemoryLimit;
            public UIntPtr JobMemoryLimit;
            public UIntPtr PeakProcessMemoryUsed;
            public UIntPtr PeakJobMemoryUsed;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        public static extern IntPtr CreateJobObject(IntPtr attributes, string name);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool SetInformationJobObject(IntPtr job, int infoClass, IntPtr info, uint length);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool IsProcessInJob(IntPtr process, IntPtr job, out bool result);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool CloseHandle(IntPtr handle);

        // CreateProcess with CREATE_SUSPENDED, for the keepalive: it joins the tray's job before it runs (Wsl.cs).
        public const uint CREATE_SUSPENDED = 0x00000004;
        public const uint CREATE_NO_WINDOW = 0x08000000;

        [StructLayout(LayoutKind.Sequential)]
        public struct STARTUPINFO
        {
            public int cb;
            public IntPtr lpReserved;
            public IntPtr lpDesktop;
            public IntPtr lpTitle;
            public int dwX;
            public int dwY;
            public int dwXSize;
            public int dwYSize;
            public int dwXCountChars;
            public int dwYCountChars;
            public int dwFillAttribute;
            public int dwFlags;
            public short wShowWindow;
            public short cbReserved2;
            public IntPtr lpReserved2;
            public IntPtr hStdInput;
            public IntPtr hStdOutput;
            public IntPtr hStdError;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct PROCESS_INFORMATION
        {
            public IntPtr hProcess;
            public IntPtr hThread;
            public int dwProcessId;
            public int dwThreadId;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        public static extern bool CreateProcess(string applicationName, StringBuilder commandLine, IntPtr processAttributes,
            IntPtr threadAttributes, bool inheritHandles, uint creationFlags, IntPtr environment, string currentDirectory,
            ref STARTUPINFO startupInfo, out PROCESS_INFORMATION processInformation);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern uint ResumeThread(IntPtr thread);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool TerminateProcess(IntPtr process, uint exitCode);
    }
}
