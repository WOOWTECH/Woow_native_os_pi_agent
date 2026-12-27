// Pi Agent Tray.exe: the Windows tray of Pi Agent on WSL2 (docs/WSL2.md).
//
//   Pi Agent Tray.exe                         this, the tray icon (no window of its own)
//     ├─ wsl.exe -d <distro> sleep infinity   the keepalive, in a kill-on-close Job Object only the tray holds
//     └─ wsl.exe -d <distro> pi-agent ...     the kit's own command for every action (start, stop, restart, port,
//                                             remote status, update-check, url), then it ends
//   inside WSL: systemd --user pi-web.service, the kit's service, which the tray never runs or owns itself
//
// The status in the menu follows changes made outside the tray (pi-agent stop / port in a WSL terminal, a crash): it is
// read again every 30 s, when the menu opens and before a page is opened; after each new start of the keepalive (wsl
// --shutdown) the tray also runs pi-agent start if Pi Web does not come back by itself (pi-agent autostart off).
//
// Forked from upstream Pi Web's Windows launcher (packaging/windows/launcher/Program.cs, v0.25.0, 167d493, MIT,
// (c) 2026 agegr; THIRD_PARTY_NOTICES.md). Upstream's app runs its own unpatched Pi Web with a Windows node.exe and
// replaces it from upstream's releases; that must not happen to the kit (the Omnigent, Agent Connect and AI 帳號 parts
// would be gone), so this fork owns no server: it keeps the WSL distribution running and drives the service that the
// kit installed inside it. Kept from upstream: the tray menu and its single instance, the port dialog with the Windows
// side check, Start at Login in the Run key (with StartupApproved), the daily update check with a red dot, the dialogs.
//
// Arguments: --distro NAME and --user NAME (saved for the next starts), --login (from the Run key: opens no page),
// --selftest REPORT.json [--selftest-port N] (exercise every action without dialogs, write a report, quit; CI),
// --screenshots DIR (draw the menu and the dialogs on the desktop, save pictures of them, quit; CI).

using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace PiAgentTray
{
    sealed class Options
    {
        public bool AtLogin;
        public string Distro;
        public string User;
        public string SelfTest;
        public string SelfTestPort = "30142";
        public string Screenshots;
        public readonly List<string> Unknown = new List<string>();

        public static Options Parse(string[] args)
        {
            var o = new Options();
            for (var i = 0; i < args.Length; i++)
            {
                var a = args[i];
                Func<string> value = () => i + 1 < args.Length ? args[++i] : "";
                if (a == LoginItem.Argument) o.AtLogin = true;
                else if (a == "--distro") o.Distro = value();
                else if (a == "--user") o.User = value();
                else if (a == "--selftest") o.SelfTest = value();
                else if (a == "--selftest-port") o.SelfTestPort = value();
                else if (a == "--screenshots") o.Screenshots = value();
                else o.Unknown.Add(a);
            }
            return o;
        }
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            var options = Options.Parse(args);
            var app = new TrayApp(options);
            if (!app.Start()) return app.ExitCode;
            if (options.SelfTest != null) return new SelfTest(app, options).Run();
            if (options.Screenshots != null) return new Screens(app, options.Screenshots).Run();
            Application.Run(app);
            return app.ExitCode;
        }
    }

    sealed class UpdateInfo
    {
        public string Installed;
        public string Latest;
        public bool Available;
        public string Url;
    }

    sealed class TrayApp : ApplicationContext
    {
        public const string ReleasesUrl = "https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases";
        public const string GuideUrl = "https://github.com/WOOWTECH/Woow_native_os_pi_agent/blob/main/docs/WSL2.md";
        const string MutexName = @"Local\io.woowtech.pi-agent-tray";

        readonly Options options;
        readonly Control ui = new Control();
        readonly object gate = new object();
        readonly object stateGate = new object();
        Mutex single;
        Mutex keepaliveMutex;
        StreamWriter log;
        NotifyIcon tray;
        ToolStripMenuItem statusItem, restartItem, stopItem, startItem, portItem, remoteItem, loginItem, updateItem;
        System.Windows.Forms.Timer updateTimer, statusTimer;
        Icon plainIcon, badgedIcon;
        UpdateInfo available;
        // Kit calls run one at a time (work); actions counts the menu's commands queued or running (their items wait),
        // polls the status reads queued or running (they never grey out the menu).
        readonly object work = new object();
        int actions, polls;
        volatile bool quitting;
        public const int StatusPollMs = 30000;

        public Kit Kit { get; private set; }
        public KeepAlive KeepAlive { get; private set; }
        public int ExitCode { get; private set; }
        public string Port { get; private set; }
        public string Url { get; private set; }
        public bool Reachable { get; private set; }
        public string LastProblem { get; private set; }
        public ToolStripMenuItem RemoteItem { get { return remoteItem; } }
        public string StatusText { get { return statusItem.Text; } }
        public bool StartEnabled { get { return startItem.Enabled; } }
        bool Busy { get { return Volatile.Read(ref actions) > 0; } }
        bool Quiet { get { return options.SelfTest != null || options.Screenshots != null; } }
        public ContextMenuStrip Menu { get { return tray == null ? null : tray.ContextMenuStrip; } }

        public static string Version
        {
            get
            {
                var info = FileVersionInfo.GetVersionInfo(Application.ExecutablePath);
                return info.FileMajorPart + "." + info.FileMinorPart + "." + info.FileBuildPart;
            }
        }

        public static string StatePath { get { return Path.Combine(Settings.DataDir, "state.json"); } }

        public TrayApp(Options options)
        {
            this.options = options;
        }

        /// False when there is nothing to run: another copy runs (opening the tray again opens the page, as upstream),
        /// or WSL or the distribution is missing (ExitCode 2).
        public bool Start()
        {
            ui.CreateControl();
            OpenLog();
            Log("[tray] Pi Agent Tray " + Version + " starts (" + string.Join(" ", Environment.GetCommandLineArgs()) + ")");
            foreach (var a in options.Unknown) Log("[tray] unknown argument ignored: " + a);

            bool first;
            single = new Mutex(true, MutexName, out first);
            if (!first)
            {
                Log("[tray] another Pi Agent Tray runs already" + (options.AtLogin || Quiet ? "" : "; opening its page"));
                if (Quiet) { ExitCode = 3; return false; }
                if (!options.AtLogin) Open(UrlOfRunningTray());
                ExitCode = 0;
                return false;
            }

            if (Wsl.Exe == null) return Fatal(L.T("error.noWsl"));
            var all = Wsl.List();
            var wanted = options.Distro ?? Settings.Distro;
            var distro = Wsl.Resolve(wanted, all);
            if (distro == null) return Fatal(L.T("error.noDistro", wanted ?? "PiAgent / default"));
            if (distro.Version != 2) return Fatal(L.T("error.wsl1", distro.Name, distro.Name));
            var user = options.User ?? Settings.User;
            if (!Quiet)
            {
                if (options.Distro != null) Settings.Distro = distro.Name;
                if (options.User != null) Settings.User = options.User;
            }
            Kit = new Kit(distro.Name, user);
            Log("[tray] distribution " + distro.Name + " (WSL " + distro.Version + ", " + distro.State + "), user " + (user ?? "(the distribution's default)"));

            // The WSL2 preview line's keepalive.ps1 exits when this mutex exists, so the two never both hold the distro.
            bool created;
            keepaliveMutex = new Mutex(true, @"Local\PiAgentWslKeepalive-" + distro.Name, out created);
            if (!created) Log("[tray] a keepalive.ps1 of the WSL2 preview installer holds the distribution too; both are harmless");
            KeepAlive = new KeepAlive(Kit, Log);
            KeepAlive.Started = KeepAliveStarted;
            KeepAlive.Start();
            if (!Quiet) LoginItem.Refresh();

            BuildTray();
            WriteState();
            if (!Quiet)
            {
                Background(() => { Refresh(true); return (object)null; }, ignored => AfterFirstRefresh());
                StartUpdateChecks(options.AtLogin ? 5 * 60 * 1000 : 10000);
                statusTimer = new System.Windows.Forms.Timer { Interval = StatusPollMs };
                statusTimer.Tick += (s, e) => Poll();
                statusTimer.Start();
            }
            return true;
        }

        /// From the keepalive's watcher thread after each start of its wsl.exe. The first start is the tray's own (its
        /// first Refresh follows); a later one means WSL stopped the distribution (wsl --shutdown, a crash) and started it
        /// again: read the port again and start Pi Web if it does not come back by itself (pi-agent autostart off).
        void KeepAliveStarted()
        {
            WriteState();
            if (Quiet || KeepAlive == null || KeepAlive.Starts < 2 || quitting) return;
            try
            {
                ui.BeginInvoke(new Action(() =>
                {
                    if (quitting) return;
                    Log("[tray] the keepalive started again; checking Pi Web");
                    Background(() => { Refresh(true); return (object)null; }, null);
                }));
            }
            catch (InvalidOperationException) { }
        }

        bool Fatal(string message)
        {
            Log("[tray] cannot start: " + message);
            LastProblem = message;
            ExitCode = 2;
            if (!Quiet && Dialog.Show(L.T("error.title"), message, L.T("button.openDocs"), L.T("button.quit")) == 0) Open(GuideUrl);
            return false;
        }

        // MARK: Log and state

        void OpenLog()
        {
            try
            {
                Directory.CreateDirectory(Settings.DataDir);
                var path = Path.Combine(Settings.DataDir, "tray.log");
                var keep = File.Exists(path) && new FileInfo(path).Length < 1024 * 1024;
                log = new StreamWriter(path, keep, new UTF8Encoding(false)) { AutoFlush = true };
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { log = null; }
        }

        public void Log(string line)
        {
            lock (gate)
            {
                if (log == null) return;
                try { log.WriteLine(DateTime.Now.ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture) + " " + line); }
                catch (ObjectDisposedException) { }
            }
        }

        public void WriteState()
        {
            var sb = new StringBuilder("{\n");
            sb.Append("  \"pid\": ").Append(Process.GetCurrentProcess().Id).Append(",\n");
            sb.Append("  \"version\": ").Append(Json.Str(Version)).Append(",\n");
            sb.Append("  \"distro\": ").Append(Json.Str(Kit == null ? null : Kit.Distro)).Append(",\n");
            sb.Append("  \"user\": ").Append(Json.Str(Kit == null ? null : Kit.User)).Append(",\n");
            sb.Append("  \"port\": ").Append(Json.Str(Port)).Append(",\n");
            sb.Append("  \"url\": ").Append(Json.Str(Url)).Append(",\n");
            sb.Append("  \"reachable\": ").Append(Json.Bool(Reachable)).Append(",\n");
            sb.Append("  \"keepalivePid\": ").Append(KeepAlive == null ? 0 : KeepAlive.Pid).Append(",\n");
            sb.Append("  \"keepaliveInJob\": ").Append(Json.Bool(KeepAlive != null && KeepAlive.InJob)).Append(",\n");
            sb.Append("  \"keepaliveStarts\": ").Append(KeepAlive == null ? 0 : KeepAlive.Starts).Append(",\n");
            sb.Append("  \"jobOk\": ").Append(Json.Bool(KeepAlive != null && KeepAlive.JobOk)).Append(",\n");
            sb.Append("  \"problem\": ").Append(Json.Str(LastProblem)).Append(",\n");
            sb.Append("  \"updated\": ").Append(Json.Str(DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture))).Append("\n}\n");
            lock (stateGate)
            {
                try { Json.WriteAtomic(StatePath, sb.ToString()); }
                catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { Log("[tray] state file: " + e.Message); }
            }
        }

        public static string UrlOfRunningTray()
        {
            try
            {
                var m = Regex.Match(File.ReadAllText(StatePath), "\"url\":\\s*\"(http://(?:localhost|127\\.0\\.0\\.1):\\d{2,5})\"");
                if (m.Success) return m.Groups[1].Value;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { }
            return "http://localhost:30141";
        }

        // MARK: The kit's service, through pi-agent inside WSL (each call blocks: menu handlers run them in Background)

        /// The port from pi-agent, then whether Pi Web answers from Windows; with startIfDown, `pi-agent start` when it
        /// does not answer (the unit may be disabled with pi-agent autostart off, or the distribution only just started).
        public void Refresh(bool startIfDown)
        {
            RunResult r;
            var port = Kit.Port(out r);
            if (port == null)
            {
                LastProblem = r.Code == 127 ? L.T("error.noKit", Kit.Distro, r.Text(3)) : L.T("error.command", "url", r.Code.ToString(CultureInfo.InvariantCulture)) + "\n" + r.Text(5);
                Log("[tray] pi-agent url failed: " + r.Text(5));
                Reachable = false;
                WriteState();
                return;
            }
            if (Port != null && Port != port) Log("[tray] the port is now " + port + " (was " + Port + ")");
            if (Port != port) Url = null;
            Port = port;
            Url = Url ?? "http://localhost:" + port;
            if (WaitReachable(startIfDown ? 45000 : 5000)) { LastProblem = null; return; }
            if (!startIfDown) return;
            Log("[tray] Pi Web does not answer at port " + port + "; pi-agent start");
            var started = Kit.PiAgent(180000, "start");
            Log("[tray] pi-agent start: exit " + started.Code + " " + started.Text(3));
            if (WaitReachable(90000)) LastProblem = null;
            else LastProblem = L.T("notice.waiting", "http://localhost:" + port);
        }

        /// What the 30 s timer, the menu's opening and Open run (off the UI thread): the port again from pi-agent url and
        /// whether Pi Web answers, without starting anything, so a stop or a port change made outside the tray shows.
        /// The log and the state file change only when the status does (it runs every 30 s).
        public void PollStatus()
        {
            var wasReachable = Reachable;
            var wasUrl = Url;
            var wasPort = Port;
            var wasProblem = LastProblem;
            RunResult r;
            var port = Kit.Port(out r);
            if (port == null)
            {
                LastProblem = r.Code == 127 ? L.T("error.noKit", Kit.Distro, r.Text(3)) : L.T("error.command", "url", r.Code.ToString(CultureInfo.InvariantCulture)) + "\n" + r.Text(5);
                Reachable = false;
            }
            else
            {
                if (Port != port) Url = null;
                Port = port;
                // The address that answered before is kept while it answers, so the page does not move between origins.
                if (Url != null && Probe.Answers(Url)) Reachable = true;
                else
                {
                    var found = Probe.Find(port, 5000);
                    Reachable = found != null;
                    Url = found ?? "http://localhost:" + port;
                }
                if (Reachable) LastProblem = null;
            }
            if (Reachable == wasReachable && Url == wasUrl && Port == wasPort && LastProblem == wasProblem) return;
            Log("[tray] status changed: port " + (wasPort ?? "-") + " -> " + (Port ?? "-") + ", Pi Web "
                + (Reachable ? "answers at " + Url : "does not answer at " + (Url ?? "-")) + (port == null ? "; pi-agent url failed: " + r.Text(3) : ""));
            WriteState();
        }

        public bool WaitReachable(int timeoutMs)
        {
            var found = Port == null ? null : Probe.Find(Port, timeoutMs);
            Reachable = found != null;
            Url = found ?? "http://localhost:" + Port;
            Log("[tray] Pi Web " + (Reachable ? "answers at " + Url : "does not answer at port " + Port));
            WriteState();
            return Reachable;
        }

        public RunResult Restart()
        {
            var r = Kit.PiAgent(240000, "restart");
            Log("[tray] pi-agent restart: exit " + r.Code + " " + r.Text(3));
            WaitReachable(120000);
            return r;
        }

        public RunResult StopService()
        {
            var r = Kit.PiAgent(120000, "stop");
            Log("[tray] pi-agent stop: exit " + r.Code + " " + r.Text(3));
            Reachable = false;
            WriteState();
            return r;
        }

        public RunResult StartService()
        {
            var r = Kit.PiAgent(180000, "start");
            Log("[tray] pi-agent start: exit " + r.Code + " " + r.Text(3));
            WaitReachable(120000);
            return r;
        }

        /// pi-agent port N --restart: the kit checks the Linux side, saves the port, writes the unit and restarts.
        public RunResult ChangePortTo(string port)
        {
            var r = Kit.PiAgent(300000, "port", port, "--restart");
            Log("[tray] pi-agent port " + port + " --restart: exit " + r.Code + " " + r.Text(4));
            if (r.Ok)
            {
                Port = port;
                Url = null;
                WaitReachable(120000);
            }
            return r;
        }

        public RunResult RemoteStatus()
        {
            var r = Kit.PiAgent(60000, "remote", "status");
            Log("[tray] pi-agent remote status: exit " + r.Code);
            return r;
        }

        /// pi-agent update-check --json: {"installed":..,"latest":..,"updateAvailable":..,"url":..}; null when it failed.
        public UpdateInfo CheckUpdates(out RunResult r)
        {
            r = Kit.PiAgent(60000, "update-check", "--json");
            Log("[tray] pi-agent update-check --json: exit " + r.Code + " " + r.Text(2));
            if (!r.Ok) return null;
            var text = r.Out;
            Func<string, string> field = name =>
            {
                var m = Regex.Match(text, "\"" + name + "\":\"([^\"]*)\"");
                return m.Success ? m.Groups[1].Value : null;
            };
            var flag = Regex.Match(text, "\"updateAvailable\":(true|false)");
            if (!flag.Success || field("latest") == null) return null;
            var url = field("url");
            if (url == null || !url.StartsWith("https://github.com/", StringComparison.Ordinal)) url = ReleasesUrl;
            return new UpdateInfo { Installed = field("installed"), Latest = field("latest"), Available = flag.Groups[1].Value == "true", Url = url };
        }

        /// Pi Web's journal (or its log file without systemd), copied to a file Windows can open.
        public string SaveServiceLog(out RunResult r)
        {
            r = Kit.Shell(60000,
                "journalctl --user -u pi-web --no-pager -n 400 -o short-iso 2>/dev/null " +
                "|| tail -n 400 \"${PI_AGENT_HOME:-$HOME/.local/share/pi-agent}/logs/pi-web.log\"");
            var path = Path.Combine(Settings.DataDir, "pi-web.log");
            try
            {
                Directory.CreateDirectory(Settings.DataDir);
                File.WriteAllText(path, "# Pi Web's log inside WSL (" + Kit.Distro + "), copied by Pi Agent Tray at "
                    + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) + "\r\n"
                    + r.Out.Replace("\r\n", "\n").Replace("\n", "\r\n") + (r.Err.Length > 0 ? "\r\n" + r.Err : ""), new UTF8Encoding(false));
                return path;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                Log("[tray] could not write " + path + ": " + e.Message);
                return null;
            }
        }

        // MARK: Tray

        void BuildTray()
        {
            var menu = new ContextMenuStrip();
            var open = menu.Items.Add(L.T("menu.open"), null, (s, e) => OpenFresh());
            open.Font = new Font(open.Font, FontStyle.Bold);
            statusItem = new ToolStripMenuItem(L.T("menu.status.checking")) { Enabled = false };
            menu.Items.Add(statusItem);
            restartItem = new ToolStripMenuItem(L.T("menu.restart"), null, (s, e) => OnRestart());
            stopItem = new ToolStripMenuItem(L.T("menu.stop"), null, (s, e) => OnStop());
            startItem = new ToolStripMenuItem(L.T("menu.start"), null, (s, e) => OnStart());
            menu.Items.Add(restartItem);
            menu.Items.Add(stopItem);
            menu.Items.Add(startItem);
            menu.Items.Add(L.T("menu.showLog"), null, (s, e) => OnShowLog());
            menu.Items.Add(new ToolStripSeparator());
            // Never a switch on WSL2: the kit refuses remote access there (pi-agent remote on), so the item only explains.
            remoteItem = new ToolStripMenuItem(L.T("menu.remote"), null, (s, e) => OnRemote()) { Checked = false };
            menu.Items.Add(remoteItem);
            portItem = new ToolStripMenuItem("", null, (s, e) => OnPort());
            menu.Items.Add(portItem);
            loginItem = new ToolStripMenuItem(L.T("menu.login"), null, (s, e) => OnToggleLogin());
            menu.Items.Add(loginItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(L.T("menu.version", Version, Kit.Distro), null, (s, e) => Open(ReleasesUrl));
            updateItem = new ToolStripMenuItem(L.T("menu.checkUpdates"), null, (s, e) => OnCheckUpdates());
            menu.Items.Add(updateItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(L.T("menu.quit"), null, (s, e) => ExitThread());
            menu.Opening += (s, e) => { RefreshMenu(); Poll(); };
            RefreshMenu();

            plainIcon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            tray = new NotifyIcon { Icon = plainIcon, Text = L.T("app.name"), ContextMenuStrip = menu, Visible = true };
            tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) OpenFresh(); };
        }

        public void RefreshMenu()
        {
            var where = Url ?? "http://localhost:" + (Port ?? "…");
            statusItem.Text = Port == null && LastProblem == null ? L.T("menu.status.checking")
                : Reachable ? L.T("menu.status.running", where) : L.T("menu.status.down", where);
            portItem.Text = L.T("menu.port", Port ?? "…");
            var busy = Busy;
            restartItem.Enabled = stopItem.Enabled = !busy && Port != null;
            startItem.Enabled = !busy && Port != null && !Reachable;
            portItem.Enabled = !busy && Port != null;
            loginItem.Checked = LoginItem.Enabled;
            if (available != null && Settings.SeenUpdateVersion != available.Latest)
            {
                Settings.SeenUpdateVersion = available.Latest;
                ShowBadge(false);
            }
            if (tray != null)
            {
                var tip = L.T("app.name") + " - " + (Reachable ? where : statusItem.Text);
                tray.Text = tip.Length > 63 ? tip.Substring(0, 63) : tip;  // NotifyIcon's limit
            }
        }

        /// Runs a menu command's blocking kit calls off the UI thread, then `done` on the UI thread. Kit calls run one at a
        /// time; the menu's commands stay greyed out until every queued one has ended.
        void Background(Func<object> job, Action<object> done)
        {
            Queue(job, done, true);
        }

        void Queue(Func<object> job, Action<object> done, bool action)
        {
            if (action) Interlocked.Increment(ref actions); else Interlocked.Increment(ref polls);
            ThreadPool.QueueUserWorkItem(ignored =>
            {
                object result = null;
                try { if (!quitting) lock (work) { if (!quitting) result = job(); } }
                catch (Exception e) { Log("[tray] " + e); }
                try
                {
                    ui.BeginInvoke(new Action(() =>
                    {
                        if (action) Interlocked.Decrement(ref actions); else Interlocked.Decrement(ref polls);
                        if (!quitting) { if (done != null) done(result); RefreshMenu(); }
                    }));
                }
                catch (InvalidOperationException) { }
            });
        }

        /// A status read in the background unless one is queued already or a command runs (it reads the status itself).
        void Poll()
        {
            if (quitting || Volatile.Read(ref polls) > 0 || Busy) return;
            Queue(() => { PollStatus(); return null; }, null, false);
        }

        /// Open Pi Web (the menu's first item, a click on the icon): the port read again first, so a port changed in a
        /// terminal opens the new address.
        void OpenFresh()
        {
            Queue(() => { PollStatus(); return null; }, ignored => OpenUrl(), false);
        }

        void AfterFirstRefresh()
        {
            if (LastProblem == null)
            {
                if (!options.AtLogin) OpenUrl();
                return;
            }
            if (Dialog.Show(L.T("error.title"), LastProblem, L.T("button.ok"), L.T("button.openDocs")) == 1) Open(GuideUrl);
        }

        public bool OpenUrl()
        {
            return Open(Url ?? "http://localhost:" + (Port ?? "30141"));
        }

        static bool Open(string url)
        {
            try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); return true; }
            catch (Win32Exception) { return false; }
        }

        void OnRestart()
        {
            if (Dialog.Show(L.T("restart.title"), L.T("restart.detail"), L.T("button.restart"), L.T("button.cancel")) != 0) return;
            Background(() => Restart(), result => ReportCommand("restart", (RunResult)result));
        }

        void OnStop()
        {
            if (Dialog.Show(L.T("stop.title"), L.T("stop.detail"), L.T("button.stop"), L.T("button.cancel")) != 0) return;
            Background(() => StopService(), result => ReportCommand("stop", (RunResult)result));
        }

        void OnStart()
        {
            Background(() => StartService(), result => ReportCommand("start", (RunResult)result));
        }

        void ReportCommand(string what, RunResult r)
        {
            if (r == null) return;
            if (!r.Ok) Dialog.Show(L.T("error.command", what, r.Code.ToString(CultureInfo.InvariantCulture)), r.Text(8), L.T("button.ok"));
            else if (what != "stop" && !Reachable) Dialog.Show(L.T("notice.waiting", Url), "", L.T("button.ok"));
        }

        void OnShowLog()
        {
            Background(() => { RunResult r; return SaveServiceLog(out r); }, result =>
            {
                var path = result as string;
                if (path == null) return;
                try { Process.Start("notepad.exe", "\"" + path + "\""); }
                catch (Win32Exception) { Process.Start("explorer.exe", "/select,\"" + path + "\""); }
            });
        }

        void OnRemote()
        {
            Background(() => RemoteStatus(), result =>
            {
                var r = (RunResult)result;
                Dialog.Show(L.T("remote.title"), L.T("remote.detail", r == null ? "" : r.Text(8)), L.T("button.ok"));
            });
        }

        void OnPort()
        {
            var chosen = PortDialog.Ask(L.T("port.title"), L.T("port.detail"), L.T("button.change"), Port, Port);
            if (chosen == null || chosen == Port) return;
            Background(() => ChangePortTo(chosen), result =>
            {
                var r = (RunResult)result;
                if (r != null && !r.Ok) Dialog.Show(L.T("port.failed"), r.Text(8), L.T("button.ok"));
                else if (!Reachable) Dialog.Show(L.T("notice.waiting", Url), "", L.T("button.ok"));
            });
        }

        static void OnToggleLogin()
        {
            try { LoginItem.Enabled = !LoginItem.Enabled; }
            catch (Exception error) { Dialog.Show(L.T("login.failed"), error.Message, L.T("button.ok")); }
        }

        // MARK: Updates (the kit's releases, through pi-agent update-check; nothing is downloaded or replaced)

        void StartUpdateChecks(int delay)
        {
            updateTimer = new System.Windows.Forms.Timer { Interval = delay };
            updateTimer.Tick += (s, e) =>
            {
                updateTimer.Interval = 24 * 60 * 60 * 1000;
                if (Busy) return;
                Background(() => { RunResult r; return CheckUpdates(out r); }, result =>
                {
                    var info = result as UpdateInfo;
                    if (info != null && info.Available) UpdateFound(info);
                });
            };
            updateTimer.Start();
        }

        void OnCheckUpdates()
        {
            if (available != null) { OfferUpdate(available); return; }
            updateItem.Text = L.T("menu.checking");
            updateItem.Enabled = false;
            Background(() => { RunResult r; return CheckUpdates(out r); }, result =>
            {
                updateItem.Enabled = true;
                updateItem.Text = L.T("menu.checkUpdates");
                var info = result as UpdateInfo;
                if (info == null)
                {
                    if (Dialog.Show(L.T("update.failed"), L.T("update.tryLater"), L.T("button.ok"), L.T("button.openRelease")) == 1) Open(ReleasesUrl);
                    return;
                }
                if (!info.Available) { Dialog.Show(L.T("update.upToDate", info.Installed), "", L.T("button.ok")); return; }
                UpdateFound(info);
                OfferUpdate(info);
            });
        }

        void UpdateFound(UpdateInfo info)
        {
            available = info;
            updateItem.Text = L.T("menu.updateAvailable", info.Latest);
            Log("[tray] Pi Agent " + info.Latest + " is available (installed " + info.Installed + ")");
            if (Settings.SeenUpdateVersion != info.Latest) ShowBadge(true);
        }

        void OfferUpdate(UpdateInfo info)
        {
            if (Dialog.Show(L.T("update.title", info.Latest), L.T("update.detail", info.Installed), L.T("button.openRelease"), L.T("button.later")) == 0)
                Open(info.Url);
        }

        void ShowBadge(bool on)
        {
            if (tray == null) return;
            if (!on) { tray.Icon = plainIcon; return; }
            if (badgedIcon == null) badgedIcon = Badged(plainIcon);
            tray.Icon = badgedIcon;
        }

        /// The icon with a red dot in its top right corner, ringed in white (upstream's).
        static Icon Badged(Icon icon)
        {
            var size = SystemInformation.SmallIconSize;
            using (var bitmap = new Bitmap(size.Width, size.Height))
            {
                using (var graphics = Graphics.FromImage(bitmap))
                using (var plain = new Icon(icon, size))
                {
                    graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                    graphics.DrawIcon(plain, new Rectangle(Point.Empty, size));
                    var dot = size.Width * 0.45f;
                    var corner = new RectangleF(size.Width - dot, 0, dot, dot);
                    using (var ring = new SolidBrush(Color.White)) graphics.FillEllipse(ring, corner);
                    corner.Inflate(-dot * 0.15f, -dot * 0.15f);
                    using (var red = new SolidBrush(Color.FromArgb(0xE5, 0x39, 0x35))) graphics.FillEllipse(red, corner);
                }
                var handle = bitmap.GetHicon();
                using (var owner = Icon.FromHandle(handle))
                {
                    var copy = (Icon)owner.Clone();
                    Native.DestroyIcon(handle);
                    return copy;
                }
            }
        }

        // MARK: Quit

        /// Quit ends the keepalive (closing its job), not Pi Web: WSL stops the distribution some seconds later unless
        /// something else holds it (a WSL terminal, for one), and Pi Web stops with it.
        public void Shutdown()
        {
            if (quitting) return;
            quitting = true;
            Log("[tray] quitting; the keepalive ends and WSL may stop " + (Kit == null ? "the distribution" : Kit.Distro) + " soon after");
            if (updateTimer != null) updateTimer.Stop();
            if (statusTimer != null) statusTimer.Stop();
            if (KeepAlive != null) KeepAlive.Dispose();
            if (tray != null) tray.Visible = false;
            if (keepaliveMutex != null) { try { keepaliveMutex.ReleaseMutex(); } catch (ApplicationException) { } keepaliveMutex.Dispose(); }
            if (single != null) { try { single.ReleaseMutex(); } catch (ApplicationException) { } single.Dispose(); }
            lock (gate) { if (log != null) { log.Dispose(); log = null; } }
        }

        protected override void ExitThreadCore()
        {
            Shutdown();
            base.ExitThreadCore();
        }
    }
}
