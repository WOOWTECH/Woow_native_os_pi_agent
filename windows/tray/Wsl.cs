// WSL: which distribution holds Pi Agent, the kit's own `pi-agent` command run inside it, and the keepalive that keeps
// the distribution running while the tray runs. New for the kit; upstream Pi Web's Windows app runs a Windows node.exe
// and has none of this.

using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace PiAgentTray
{
    sealed class RunResult
    {
        public int Code = -1;
        public string Out = "";
        public string Err = "";
        public bool TimedOut;
        public string Error;

        public bool Ok { get { return Code == 0 && !TimedOut && Error == null; } }

        /// The first lines of what the command printed, for a dialog or the log.
        public string Text(int lines)
        {
            var all = (Out + "\n" + Err).Replace("\r", "").Split('\n');
            var kept = new List<string>();
            foreach (var line in all)
            {
                if (line.Trim().Length == 0) continue;
                kept.Add(line);
                if (kept.Count >= lines) break;
            }
            if (Error != null) kept.Add(Error);
            if (TimedOut) kept.Add("(timed out)");
            return string.Join("\n", kept);
        }
    }

    sealed class Distro
    {
        public string Name;
        public string State;
        public int Version;
        public bool IsDefault;
    }

    static class Wsl
    {
        /// System32\wsl.exe; a 32-bit process reaches it through Sysnative (the tray is AnyCPU, 64-bit, so normally not).
        public static string Exe
        {
            get
            {
                var windows = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
                var system = Path.Combine(windows, "System32", "wsl.exe");
                if (File.Exists(system)) return system;
                var sysnative = Path.Combine(windows, "Sysnative", "wsl.exe");
                return File.Exists(sysnative) ? sysnative : null;
            }
        }

        /// The MSVCRT / CommandLineToArgvW quoting, which wsl.exe parses back into the same argv it passes to Linux.
        public static string Quote(string arg)
        {
            if (arg.Length > 0 && arg.IndexOfAny(new[] { ' ', '\t', '\n', '\v', '"' }) < 0) return arg;
            var sb = new StringBuilder("\"");
            var slashes = 0;
            foreach (var c in arg)
            {
                if (c == '\\') { slashes++; continue; }
                if (c == '"') { sb.Append('\\', slashes * 2 + 1); sb.Append('"'); }
                else { sb.Append('\\', slashes); sb.Append(c); }
                slashes = 0;
            }
            sb.Append('\\', slashes * 2);
            sb.Append('"');
            return sb.ToString();
        }

        public static RunResult Run(IList<string> args, int timeoutMs)
        {
            var result = new RunResult();
            var exe = Exe;
            if (exe == null) { result.Error = "wsl.exe not found"; return result; }
            var line = new StringBuilder();
            foreach (var a in args) { if (line.Length > 0) line.Append(' '); line.Append(Quote(a)); }
            var info = new ProcessStartInfo(exe, line.ToString())
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                RedirectStandardInput = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8,
            };
            // wsl.exe's own messages (--list, errors) are UTF-16 unless WSL_UTF8 is set; Linux output is passed through.
            info.EnvironmentVariables["WSL_UTF8"] = "1";
            var output = new StringBuilder();
            var error = new StringBuilder();
            try
            {
                using (var process = new Process { StartInfo = info })
                {
                    process.OutputDataReceived += (s, e) => { if (e.Data != null) lock (output) output.AppendLine(e.Data); };
                    process.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (error) error.AppendLine(e.Data); };
                    process.Start();
                    process.StandardInput.Close();
                    process.BeginOutputReadLine();
                    process.BeginErrorReadLine();
                    if (!process.WaitForExit(timeoutMs))
                    {
                        result.TimedOut = true;
                        try { process.Kill(); } catch (InvalidOperationException) { } catch (Win32Exception) { }
                        process.WaitForExit(5000);
                    }
                    else
                    {
                        process.WaitForExit();  // drains the asynchronous readers
                        result.Code = process.ExitCode;
                    }
                }
            }
            catch (Win32Exception e) { result.Error = e.Message; }
            catch (InvalidOperationException e) { result.Error = e.Message; }
            lock (output) result.Out = output.ToString().Replace("\0", "");
            lock (error) result.Err = error.ToString().Replace("\0", "");
            return result;
        }

        /// `wsl.exe --list --verbose`: "* Ubuntu-24.04    Running    2", the default marked with a star.
        public static List<Distro> List()
        {
            var found = new List<Distro>();
            var r = Run(new[] { "--list", "--verbose" }, 30000);
            if (!r.Ok) return found;
            var row = new Regex(@"^\s*(\*)?\s*(\S+)\s+(\S+)\s+(\d+)\s*$");
            var first = true;
            foreach (var raw in r.Out.Replace("\r", "").Split('\n'))
            {
                var m = row.Match(raw);
                if (!m.Success) continue;
                if (first && m.Groups[2].Value.Equals("NAME", StringComparison.OrdinalIgnoreCase)) { first = false; continue; }
                first = false;
                found.Add(new Distro
                {
                    IsDefault = m.Groups[1].Success,
                    Name = m.Groups[2].Value,
                    State = m.Groups[3].Value,
                    Version = int.Parse(m.Groups[4].Value, CultureInfo.InvariantCulture),
                });
            }
            return found;
        }

        public static string State(string name)
        {
            foreach (var d in List()) if (string.Equals(d.Name, name, StringComparison.OrdinalIgnoreCase)) return d.State;
            return null;
        }

        /// The distribution asked for (--distro or the saved one), else the dedicated "PiAgent" one of the WSL2 preview
        /// installer when it exists, else WSL's default. Null when none.
        public static Distro Resolve(string wanted, List<Distro> all)
        {
            Func<string, Distro> byName = name =>
            {
                foreach (var d in all) if (string.Equals(d.Name, name, StringComparison.OrdinalIgnoreCase)) return d;
                return null;
            };
            if (!string.IsNullOrEmpty(wanted)) return byName(wanted);
            var dedicated = byName("PiAgent");
            if (dedicated != null) return dedicated;
            foreach (var d in all) if (d.IsDefault) return d;
            return all.Count > 0 ? all[0] : null;
        }
    }

    /// The Pi Agent install in one distribution, driven through its own `pi-agent` command, so the tray follows the kit's
    /// rules (the port checks, the WSL2 refusal of remote access, the release feed) instead of copying them.
    sealed class Kit
    {
        public readonly string Distro;
        public readonly string User;

        public Kit(string distro, string user)
        {
            Distro = distro;
            User = string.IsNullOrEmpty(user) ? null : user;
        }

        /// The user's systemd bus first: `wsl.exe --exec` starts no login session, so XDG_RUNTIME_DIR is not always set,
        /// and without it `systemctl --user` fails and pi-agent would fall back to a foreground run. Right after the
        /// distribution starts, the user's systemd (linger) may need a few seconds to open the bus.
        const string Preamble =
            "export XDG_RUNTIME_DIR=\"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}\"; " +
            "if [ -d /run/systemd/system ]; then i=0; while [ ! -S \"$XDG_RUNTIME_DIR/bus\" ] && [ $i -lt 20 ]; do sleep 1; i=$((i+1)); done; fi; " +
            "if [ -S \"$XDG_RUNTIME_DIR/bus\" ]; then export DBUS_SESSION_BUS_ADDRESS=\"${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}\"; fi; " +
            "PA=\"${PI_AGENT_HOME:-$HOME/.local/share/pi-agent}/bin/pi-agent\"; ";

        const string PiAgentScript = Preamble +
            "if [ ! -x \"$PA\" ]; then echo \"pi-agent: not installed in this WSL distribution ($PA); install Pi Agent inside WSL first (docs/WSL2.md)\" >&2; exit 127; fi; " +
            "exec \"$PA\" \"$@\"";

        List<string> Prefix()
        {
            var args = new List<string> { "-d", Distro };
            if (User != null) { args.Add("-u"); args.Add(User); }
            return args;
        }

        /// pi-agent ARGS inside the distribution (no shell parses the arguments: --exec, then "$@").
        public RunResult PiAgent(int timeoutMs, params string[] piArgs)
        {
            var args = Prefix();
            args.AddRange(new[] { "--exec", "/bin/sh", "-c", PiAgentScript, "pi-agent" });
            args.AddRange(piArgs);
            return Wsl.Run(args, timeoutMs);
        }

        /// A fixed script of the tray's own (never user input) with the same environment as PiAgent.
        public RunResult Shell(int timeoutMs, string script)
        {
            var args = Prefix();
            args.AddRange(new[] { "--exec", "/bin/sh", "-c", Preamble + script });
            return Wsl.Run(args, timeoutMs);
        }

        /// The port pi-agent serves on, from `pi-agent url` (http://127.0.0.1:PORT). Null when it cannot be told.
        public string Port(out RunResult result)
        {
            result = PiAgent(60000, "url");
            if (!result.Ok) return null;
            var m = Regex.Match(result.Out, @"http://127\.0\.0\.1:(\d{2,5})");
            return m.Success ? m.Groups[1].Value : null;
        }

        /// The keepalive's command line: one `sleep infinity` that WSL counts as a running program.
        public string[] KeepaliveArgs()
        {
            var args = Prefix();
            args.AddRange(new[] { "--exec", "/usr/bin/sleep", "infinity" });
            return args.ToArray();
        }
    }

    /// Keeps the distribution running while the tray runs. WSL stops a distribution some seconds after its last
    /// Windows-side program ends, and systemd services (Pi Web's among them) do not count, so the tray holds one
    /// `wsl.exe ... sleep infinity`, started again with a back-off if it ends (wsl --shutdown, a crash). It sits in a
    /// kill-on-close Job Object that only the tray holds: however the tray ends (Quit, a crash, Task Manager), Windows
    /// ends that wsl.exe, and the distribution is no longer held. This replaces keepalive.ps1 of the WSL2 preview line.
    sealed class KeepAlive : IDisposable
    {
        readonly Kit kit;
        readonly Action<string> log;
        readonly object gate = new object();
        IntPtr job = IntPtr.Zero;
        Process current;
        Thread watcher;
        volatile bool stopping;

        public int Starts { get; private set; }
        public bool JobOk { get; private set; }

        /// Called after each start of the keepalive (the tray rewrites its state file).
        public Action Started;

        public KeepAlive(Kit kit, Action<string> log)
        {
            this.kit = kit;
            this.log = log;
        }

        public int Pid
        {
            get
            {
                lock (gate)
                {
                    try { return current != null && !current.HasExited ? current.Id : 0; }
                    catch (InvalidOperationException) { return 0; }
                }
            }
        }

        /// Whether the current wsl.exe is in the tray's job (IsProcessInJob), for the self-test and the state file.
        public bool InJob
        {
            get
            {
                lock (gate)
                {
                    if (current == null || job == IntPtr.Zero) return false;
                    try
                    {
                        bool inJob;
                        return !current.HasExited && Native.IsProcessInJob(current.Handle, job, out inJob) && inJob;
                    }
                    catch (InvalidOperationException) { return false; }
                    catch (Win32Exception) { return false; }
                }
            }
        }

        public void Start()
        {
            job = Native.CreateJobObject(IntPtr.Zero, null);
            if (job == IntPtr.Zero) log("[tray] CreateJobObject failed (Windows error " + Marshal.GetLastWin32Error() + ")");
            else
            {
                var limits = new Native.JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
                limits.BasicLimitInformation.LimitFlags = Native.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
                    | Native.JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK;
                var size = Marshal.SizeOf(typeof(Native.JOBOBJECT_EXTENDED_LIMIT_INFORMATION));
                var buffer = Marshal.AllocHGlobal(size);
                try
                {
                    Marshal.StructureToPtr(limits, buffer, false);
                    JobOk = Native.SetInformationJobObject(job, Native.JobObjectExtendedLimitInformation, buffer, (uint)size);
                    if (!JobOk) log("[tray] SetInformationJobObject failed (Windows error " + Marshal.GetLastWin32Error() + ")");
                }
                finally { Marshal.FreeHGlobal(buffer); }
            }
            Spawn();
            watcher = new Thread(Watch) { IsBackground = true, Name = "keepalive" };
            watcher.Start();
        }

        /// The wsl.exe is created suspended, put in the job, and only then resumed: there is no moment in which the tray
        /// could end and leave a wsl.exe outside the job holding the distribution. It gets a hidden console of its own and
        /// inherits no handle of the tray (sleep prints nothing; its exit code is logged by Watch).
        void Spawn()
        {
            var exe = Wsl.Exe;
            if (exe == null) throw new Win32Exception(2, "wsl.exe not found");
            var line = new StringBuilder(Wsl.Quote(exe));
            foreach (var a in kit.KeepaliveArgs()) { line.Append(' '); line.Append(Wsl.Quote(a)); }
            lock (gate)
            {
                if (stopping) return;
                var si = new Native.STARTUPINFO { cb = Marshal.SizeOf(typeof(Native.STARTUPINFO)) };
                Native.PROCESS_INFORMATION pi;
                if (!Native.CreateProcess(exe, line, IntPtr.Zero, IntPtr.Zero, false,
                        Native.CREATE_SUSPENDED | Native.CREATE_NO_WINDOW, IntPtr.Zero, null, ref si, out pi))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                Process process = null;
                var joined = false;
                try
                {
                    joined = JobOk && Native.AssignProcessToJobObject(job, pi.hProcess);
                    if (JobOk && !joined)
                        log("[tray] AssignProcessToJobObject failed (Windows error " + Marshal.GetLastWin32Error()
                            + "): the keepalive outlives the tray if the tray ends without Quit");
                    process = Process.GetProcessById(pi.dwProcessId);
                    var handle = process.Handle;  // Process keeps its own handle from now on: ExitCode stays readable
                    if (handle == IntPtr.Zero || Native.ResumeThread(pi.hThread) == uint.MaxValue)
                        throw new Win32Exception(Marshal.GetLastWin32Error());
                }
                catch (Exception e) when (e is Win32Exception || e is ArgumentException || e is InvalidOperationException)
                {
                    Native.TerminateProcess(pi.hProcess, 1);
                    if (process != null) process.Dispose();
                    throw new Win32Exception("the keepalive could not be started: " + e.Message);
                }
                finally
                {
                    Native.CloseHandle(pi.hThread);
                    Native.CloseHandle(pi.hProcess);
                }
                current = process;
                Starts++;
                log("[keepalive] wsl.exe pid " + process.Id + " holds " + kit.Distro + " (start " + Starts + ", in the job before it ran: "
                    + joined + ")");
            }
            var started = Started;
            if (started != null) started();
        }

        /// As keepalive.ps1: wait 5 s before starting it again, doubling up to 60 s while it keeps ending within 10 s.
        void Watch()
        {
            var delay = 5;
            while (!stopping)
            {
                Process process;
                lock (gate) process = current;
                if (process == null) return;
                var started = DateTime.UtcNow;
                process.WaitForExit();
                if (stopping) return;
                var ran = (DateTime.UtcNow - started).TotalSeconds;
                int code;
                try { code = process.ExitCode; } catch (InvalidOperationException) { code = -1; }
                delay = ran < 10 ? Math.Min(60, delay * 2) : 5;
                log("[keepalive] wsl.exe ended (exit " + code + ") after " + (int)ran + " s; again in " + delay + " s");
                for (var i = 0; i < delay * 10 && !stopping; i++) Thread.Sleep(100);
                if (stopping) return;
                try { Spawn(); }
                catch (Win32Exception e) { log("[keepalive] could not start wsl.exe: " + e.Message); }
            }
        }

        /// Closing the job ends the wsl.exe in it; Kill covers a job that did not take.
        public void Dispose()
        {
            stopping = true;
            Process process;
            lock (gate) { process = current; current = null; }
            if (job != IntPtr.Zero) { Native.CloseHandle(job); job = IntPtr.Zero; }
            if (process != null)
            {
                try { if (!process.WaitForExit(3000)) process.Kill(); } catch (InvalidOperationException) { } catch (Win32Exception) { }
            }
        }
    }
}
