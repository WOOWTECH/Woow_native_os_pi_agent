// Pi Agent Tray.exe --selftest REPORT.json [--selftest-port N]: every menu action once, the way the menu runs it but
// without its dialogs, against the real kit inside WSL; then Quit, and a check that the keepalive ended with the tray.
// Writes a JSON report and exits 0 only when every step passed. For CI (.github/workflows/windows-tray.yml); safe on a
// user's machine too: it puts the port and the Start at Login entry back as it found them.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;

namespace PiAgentTray
{
    sealed class SelfTest
    {
        readonly TrayApp app;
        readonly Options options;
        readonly List<string> steps = new List<string>();
        bool allOk = true;

        public SelfTest(TrayApp app, Options options)
        {
            this.app = app;
            this.options = options;
        }

        void Step(string name, bool ok, string detail)
        {
            if (!ok) allOk = false;
            app.Log("[selftest] " + (ok ? "PASS " : "FAIL ") + name + ": " + detail);
            steps.Add("    {\"name\": " + Json.Str(name) + ", \"ok\": " + Json.Bool(ok) + ", \"detail\": " + Json.Str(detail) + "}");
        }

        /// A step that may only warn: it ran, but a service outside the runner did not answer (GitHub's API).
        void Warn(string name, string detail)
        {
            app.Log("[selftest] WARN " + name + ": " + detail);
            steps.Add("    {\"name\": " + Json.Str(name) + ", \"ok\": true, \"warning\": true, \"detail\": " + Json.Str(detail) + "}");
        }

        static string ServicePid(Kit kit)
        {
            var r = kit.Shell(30000, "systemctl --user show -p MainPID --value pi-web.service");
            return r.Ok ? r.Out.Trim() : "?";
        }

        static bool Gone(int pid, int timeoutMs)
        {
            if (pid <= 0) return false;
            try
            {
                using (var p = Process.GetProcessById(pid)) return p.WaitForExit(timeoutMs);
            }
            catch (ArgumentException) { return true; }  // no such process any more
        }

        public int Run()
        {
            var kit = app.Kit;
            var started = DateTime.UtcNow;
            try
            {
                var missing = L.MissingKeys();
                Step("strings", missing.Length == 0, missing.Length == 0 ? "en and zh-Hant have the same keys" : "missing: " + missing);

                Step("distro", Wsl.State(kit.Distro) == "Running", "distribution " + kit.Distro + " is " + Wsl.State(kit.Distro) + ", user " + (kit.User ?? "(default)"));

                var keepPid = app.KeepAlive.Pid;
                Step("keepalive", keepPid > 0 && app.KeepAlive.JobOk && app.KeepAlive.InJob,
                    "wsl.exe pid " + keepPid + ", job set up " + app.KeepAlive.JobOk + ", in the tray's kill-on-close job " + app.KeepAlive.InJob);

                app.Refresh(true);
                Step("port-read", app.Port != null, "pi-agent url -> port " + (app.Port ?? "none") + (app.LastProblem == null ? "" : "; " + app.LastProblem));
                if (app.Port == null) return Finish(started);
                var original = app.Port;
                Step("reachable", app.Reachable, "Pi Web from Windows: " + app.Url + (app.Reachable ? " answers" : " does not answer"));

                var status = kit.PiAgent(60000, "status");
                Step("status", status.Ok && status.Out.Contains("active (running)"), "pi-agent status: exit " + status.Code + "; " + FirstLine(status.Out, "Active:"));

                Step("open", app.OpenUrl(), "opened " + app.Url + " with the Windows default browser (ShellExecute)");

                var remote = app.RemoteStatus();
                var text = remote.Out + remote.Err;
                Step("remote-unavailable",
                    remote.Ok && text.Contains("not possible here") && text.Contains("WSL2") && text.Contains("access from other devices: off")
                        && !app.RemoteItem.Checked && app.RemoteItem.Text.Contains("WSL2"),
                    "menu item \"" + app.RemoteItem.Text + "\" (not a switch); pi-agent remote status: " + FirstLine(text, "not possible here"));

                var before = ServicePid(kit);
                var restart = app.Restart();
                var after = ServicePid(kit);
                Step("restart", restart.Ok && app.Reachable && before != after && after != "0",
                    "pi-agent restart: exit " + restart.Code + "; service MainPID " + before + " -> " + after + "; answers again at " + app.Url + " " + app.Reachable);

                var stop = app.StopService();
                var down = !Probe.Answers("http://127.0.0.1:" + original) && !Probe.Answers("http://localhost:" + original);
                for (var i = 0; i < 30 && !down; i++)
                {
                    Thread.Sleep(1000);
                    down = !Probe.Answers("http://127.0.0.1:" + original) && !Probe.Answers("http://localhost:" + original);
                }
                Step("stop", stop.Ok && down, "pi-agent stop: exit " + stop.Code + "; Pi Web " + (down ? "no longer answers" : "still answers") + " at port " + original);
                var start = app.StartService();
                Step("start", start.Ok && app.Reachable, "pi-agent start: exit " + start.Code + "; answers at " + app.Url + " " + app.Reachable);

                int other;
                if (int.TryParse(options.SelfTestPort, NumberStyles.None, CultureInfo.InvariantCulture, out other)
                    && Port.Allowed(other) && Port.Text(other) != original)
                {
                    var free = Port.Available(other);
                    var change = free ? app.ChangePortTo(Port.Text(other)) : null;
                    var oldGone = !Probe.Answers("http://127.0.0.1:" + original) && !Probe.Answers("http://localhost:" + original);
                    Step("port-change", free && change != null && change.Ok && app.Port == Port.Text(other) && app.Reachable && oldGone,
                        "Windows side free " + free + "; pi-agent port " + other + " --restart: exit " + (change == null ? "-" : change.Code.ToString(CultureInfo.InvariantCulture))
                        + "; answers at " + app.Url + " " + app.Reachable + "; old port " + original + " closed " + oldGone);
                    var back = app.ChangePortTo(original);
                    Step("port-restore", back.Ok && app.Port == original && app.Reachable, "pi-agent port " + original + " --restart: exit " + back.Code + "; answers at " + app.Url + " " + app.Reachable);
                }
                else Step("port-change", false, "no usable --selftest-port (" + options.SelfTestPort + ")");

                RunResult check;
                var info = app.CheckUpdates(out check);
                if (info != null)
                    Step("update-check", true, "installed " + info.Installed + ", newest release " + info.Latest + ", update available " + info.Available + ", page " + info.Url);
                else if ((check.Out + check.Err).Contains("could not ask GitHub"))
                    Warn("update-check", "the kit's update-check ran but GitHub's API did not answer this runner: " + check.Text(2));
                else Step("update-check", false, "pi-agent update-check --json: exit " + check.Code + "; " + check.Text(3));

                var wasOn = LoginItem.Enabled;
                var wasValue = LoginItem.RunValue;
                LoginItem.Enabled = true;
                var onOk = LoginItem.Enabled && LoginItem.RunValue == LoginItem.Command;
                var onValue = LoginItem.RunValue;
                LoginItem.Enabled = false;
                var offOk = !LoginItem.Enabled && LoginItem.RunValue == null;
                if (wasOn) LoginItem.Enabled = true;
                Step("login-item", onOk && offOk && LoginItem.Enabled == wasOn,
                    "Run key on: " + onValue + "; off: removed " + offOk + "; put back as it was (" + (wasValue ?? "none") + ")");

                RunResult logRun;
                var logPath = app.SaveServiceLog(out logRun);
                var logBytes = logPath != null && File.Exists(logPath) ? new FileInfo(logPath).Length : 0;
                Step("show-log", logRun.Ok && logBytes > 200, "Pi Web's journal copied to " + logPath + " (" + logBytes + " bytes)");

                keepPid = app.KeepAlive.Pid;
                app.Shutdown();
                Step("quit", Gone(keepPid, 15000), "after Quit the keepalive wsl.exe " + keepPid + " has ended (job closed)");
            }
            catch (Exception e)
            {
                Step("exception", false, e.ToString());
                app.Shutdown();
            }
            return Finish(started);
        }

        static string FirstLine(string text, string containing)
        {
            foreach (var line in text.Replace("\r", "").Split('\n'))
                if (line.Contains(containing)) return line.Trim();
            return "";
        }

        int Finish(DateTime started)
        {
            app.Shutdown();
            var sb = new StringBuilder("{\n");
            sb.Append("  \"tray\": ").Append(Json.Str(TrayApp.Version)).Append(",\n");
            sb.Append("  \"distro\": ").Append(Json.Str(app.Kit.Distro)).Append(",\n");
            sb.Append("  \"user\": ").Append(Json.Str(app.Kit.User)).Append(",\n");
            sb.Append("  \"seconds\": ").Append(((int)(DateTime.UtcNow - started).TotalSeconds).ToString(CultureInfo.InvariantCulture)).Append(",\n");
            sb.Append("  \"ok\": ").Append(Json.Bool(allOk)).Append(",\n");
            sb.Append("  \"steps\": [\n").Append(string.Join(",\n", steps)).Append("\n  ]\n}\n");
            try { Json.WriteAtomic(Path.GetFullPath(options.SelfTest), sb.ToString()); }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { return 4; }
            return allOk ? 0 : 1;
        }
    }
}
