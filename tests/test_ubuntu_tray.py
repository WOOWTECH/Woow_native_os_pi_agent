#!/usr/bin/env python3
"""The Ubuntu tray (linux/tray/pi-agent-tray, native 0.2.28) without GTK: its words, its checks, how it runs the install's
pi-agent, and every menu item against a stand-in pi-agent that writes down each call. Offline and hermetic: a temporary
HOME and PI_AGENT_HOME, listeners only on 127.0.0.1. The GTK front is tested by tests/ubuntu-tray.sh (under Xvfb, when
python3-gi is installed) and by .github/workflows/ubuntu-tray.yml against a real install.

  python3 -B tests/test_ubuntu_tray.py
"""
import importlib.machinery
import importlib.util
import json
import os
import queue
import re
import shutil
import signal
import socket
import stat
import tempfile
import textwrap
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCE = os.path.join(os.path.dirname(HERE), "linux", "tray", "pi-agent-tray")


def load_tray():
    loader = importlib.machinery.SourceFileLoader("pi_agent_tray", SOURCE)
    spec = importlib.util.spec_from_loader("pi_agent_tray", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


tray = load_tray()


class FakeFront:
    """The GTK front's part the core uses, with a main thread of its own (a queue instead of GLib's main loop)."""

    def __init__(self):
        self.jobs = queue.Queue()
        self.model = None
        self.renders = 0
        self.opened, self.copied, self.shown, self.badges = [], [], [], []
        self.quitted = False
        self.ready = threading.Event()
        self.thread = threading.Thread(target=self._loop, daemon=True)
        self.thread.start()
        self.ready.wait()

    def _loop(self):
        self.ident = threading.get_ident()
        self.ready.set()
        while True:
            job = self.jobs.get()
            if job is None:
                return
            job()

    def on_main_thread(self):
        return threading.get_ident() == self.ident

    def post(self, fn):
        self.jobs.put(fn)

    def call_sync(self, fn):
        if self.on_main_thread():
            return fn()
        done, box = threading.Event(), {}

        def run():
            try:
                box["value"] = fn()
            except BaseException as error:  # carried to the caller
                box["error"] = error
            done.set()
        self.jobs.put(run)
        if not done.wait(120):
            raise TimeoutError("the main thread did not run the call within 120 s")
        if "error" in box:
            raise box["error"]
        return box.get("value")

    def render(self, model):
        self.model = model
        self.renders += 1

    def open_uri(self, uri):
        self.opened.append(uri)

    def show_file(self, path):
        self.shown.append(path)

    def copy(self, text):
        self.copied.append(text)

    def set_badge(self, on):
        self.badges.append(on)

    def quit(self):
        self.quitted = True

    def stop(self):
        self.jobs.put(None)


STAND_IN = r"""#!/bin/bash
# The stand-in pi-agent of tests/test_ubuntu_tray.py: writes down each call (and any secret it inherited) and acts on files.
S="__STATE__"
echo "$*" >> "$S/calls"
env | grep -E '^(PI_WEB_PASSWORD|PI_WEB_HOSTNAME|PI_WEB_PORT|PI_CODING_AGENT_DIR)=' >> "$S/leaked" || true
hang() {
  if [ -e "$S/hang" ]; then
    sleep 300 & echo $! >> "$S/children"
    ( trap '' TERM; exec sleep 300 ) & echo $! >> "$S/children"
    sleep 300
  fi
}
case "$1" in
  url) hang; echo "http://127.0.0.1:$(cat "$S/port" 2>/dev/null || echo 30141)" ;;
  status) hang
    if [ -e "$S/running" ]; then
      printf '* pi-web.service - Pi Web\n     Loaded: loaded (/x/pi-web.service; enabled)\n     Active: active (running) since now\n   Main PID: %s (node)\n' "$(cat "$S/running")"
    else
      printf '* pi-web.service - Pi Web\n     Loaded: loaded (/x/pi-web.service; enabled)\n     Active: inactive (dead)\n'
    fi ;;
  open) [ -e "$S/open-fails" ] && { echo "no browser"; exit 3; }; exit 0 ;;
  restart) [ -e "$S/slow" ] && sleep 3; echo $((RANDOM + 100)) > "$S/running" ;;
  start) echo 4242 > "$S/running" ;;
  port) echo "$2" > "$S/port"; echo "saved: Pi Web uses port $2" ;;
  remote)
    case "$2" in
      password) umask 077; cat > "$S/pw.in"; head -n 1 "$S/pw.in" | tr -d '\n' > "$PI_AGENT_HOME/remote-access-password"; rm -f "$S/pw.in"
                chmod 600 "$PI_AGENT_HOME/remote-access-password" ;;
      on) echo on > "$PI_AGENT_HOME/remote-access" ;;
      off) rm -f "$PI_AGENT_HOME/remote-access" ;;
    esac ;;
  update-check) echo '{"installed":"0.2.28","latest":"0.2.27","updateAvailable":false,"url":"https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/tag/v0.2.27"}' ;;
  tray)
    f="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/pi-agent-tray.desktop"
    case "$3" in
      on) mkdir -p "$(dirname "$f")"; printf '[Desktop Entry]\nType=Application\nName=Pi Agent Tray\nExec=x --login\nX-Pi-Agent-Home=%s\n' "$PI_AGENT_HOME" > "$f" ;;
      off) rm -f "$f" ;;
    esac ;;
  *) echo "unknown $*"; exit 2 ;;
esac
"""


class Fixture:
    def __init__(self, test):
        self.dir = tempfile.mkdtemp(prefix="pa-tray-test.")
        test.addCleanup(self.cleanup)
        self.home = os.path.join(self.dir, "home")
        self.pa = os.path.join(self.dir, "pa")
        self.state = os.path.join(self.dir, "state")
        self.data = os.path.join(self.dir, "data")
        for d in (self.home, os.path.join(self.pa, "bin"), self.state, self.data):
            os.makedirs(d)
        cli = os.path.join(self.pa, "bin", "pi-agent")
        with open(cli, "w") as handle:
            handle.write(STAND_IN.replace("__STATE__", self.state))
        os.chmod(cli, 0o755)
        with open(os.path.join(self.pa, "VERSION"), "w") as handle:
            handle.write("0.2.28\n")
        self.env = {"HOME": self.home, "PI_AGENT_HOME": self.pa, "LANG": "C.UTF-8", "PATH": "/usr/bin:/bin",
                    "XDG_CONFIG_HOME": os.path.join(self.home, ".config"), "PI_WEB_PASSWORD": "inherited-secret-1",
                    "PI_WEB_HOSTNAME": "0.0.0.0", "PI_WEB_PORT": "1", "PI_CODING_AGENT_DIR": "/nope"}

    def cleanup(self):
        for line in self.read("children").split():
            try:
                os.kill(int(line), signal.SIGKILL)
            except (ValueError, ProcessLookupError):
                pass
        shutil.rmtree(self.dir, ignore_errors=True)

    def read(self, name):
        try:
            with open(os.path.join(self.state, name)) as handle:
                return handle.read()
        except OSError:
            return ""

    def touch(self, name, text=""):
        with open(os.path.join(self.state, name), "w") as handle:
            handle.write(text)

    def calls(self):
        return [line for line in self.read("calls").splitlines() if line]

    def actions(self):
        return [c for c in self.calls() if c not in ("url", "status")]


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Words(unittest.TestCase):
    def test_tables_have_the_same_keys_and_every_key_is_used(self):
        self.assertEqual(tray.missing_keys(), [])
        with open(SOURCE, encoding="utf-8") as handle:
            source = handle.read()
        body = source[source.index("def pick_language"):]
        for key in tray.EN:
            self.assertIn('"%s"' % key, body, "key %s is not used" % key)
        used = set(re.findall(r'T\("([a-zA-Z]+\.[a-zA-Z]+)"', body)) | set(re.findall(r'\("([a-z]+\.[a-zA-Z]+)",?\)?', body))
        for key in used:
            if key.split(".")[0] in ("status", "menu", "port", "login", "remote", "remoteOff", "restart", "update",
                                     "button", "error", "app", "deps", "switch"):
                self.assertIn(key, tray.EN, "%s is used but not in the tables" % key)

    def test_the_same_placeholders(self):
        for key, text in tray.EN.items():
            self.assertEqual(text.count("%s"), tray.ZH[key].count("%s"), key)

    def test_taiwan_terms_and_no_simplified_characters(self):
        chinese = "".join(tray.ZH.values())
        for word in ("連接埠", "紀錄", "托盤", "裝置", "密碼"):
            self.assertIn(word, chinese)
        for char in "设这们启关闭络访问认证录选项输检无应软件档端口":
            if char in "端口件":
                continue  # Traditional too; 連接埠 is checked above, and 套件 is the Taiwan word for a package
            self.assertNotIn(char, chinese, "simplified character %s" % char)
        self.assertNotIn("Mac", chinese)
        self.assertNotIn("Mac", "".join(tray.EN.values()))

    def test_language(self):
        self.assertEqual(tray.pick_language({"LANG": "zh_TW.UTF-8"}), "zh-Hant")
        self.assertEqual(tray.pick_language({"LANG": "zh_HK.UTF-8"}), "zh-Hant")
        self.assertEqual(tray.pick_language({"LANGUAGE": "zh_TW:en", "LANG": "en_US.UTF-8"}), "zh-Hant")
        self.assertEqual(tray.pick_language({"LC_ALL": "en_US.UTF-8", "LANG": "zh_TW.UTF-8"}), "en")
        self.assertEqual(tray.pick_language({"LANG": "zh_CN.UTF-8"}), "en")
        self.assertEqual(tray.pick_language({"LANG": "zh_TW.UTF-8", "PI_AGENT_TRAY_LANG": "en"}), "en")
        self.assertEqual(tray.pick_language({"PI_AGENT_TRAY_LANG": "zh-Hant"}), "zh-Hant")
        self.assertEqual(tray.Words("zh-Hant")("port.menu", "30141"), "連接埠：30141…")


class Checks(unittest.TestCase):
    def test_ports(self):
        self.assertIsNone(tray.port_problem_key("30141"))
        self.assertIsNone(tray.port_problem_key("1024"))
        for bad in ("", "80", "1023", "65536", "030141", "30a41", "３０１４１", "-1"):
            self.assertEqual(tray.port_problem_key(bad), ("port.invalid",), bad)
        for reserved in ("6000", "10080", "6667"):
            self.assertEqual(tray.port_problem_key(reserved), ("port.unavailable", reserved))

    def test_passwords(self):
        self.assertEqual(tray.password_problem_key("short", "short"), ("remote.tooShort", 8))
        self.assertEqual(tray.password_problem_key("long enough", "long enougj"), ("remote.mismatch",))
        self.assertIsNone(tray.password_problem_key("long enough", "long enough"))

    def test_service_state(self):
        s = tray.ServiceState.parse("* pi-web.service\n     Loaded: loaded (x)\n     Active: active (running) since x\n"
                                    "   Main PID: 77 (node)\n")
        self.assertEqual((s.active, s.pid, s.systemd, s.running), ("active", "77", True, True))
        s = tray.ServiceState.parse("     Active: inactive (dead)\nnot running under systemd\n")
        self.assertEqual((s.active, s.running), ("inactive", False))
        s = tray.ServiceState.parse("     Active: failed (Result: exit-code)\n")
        self.assertEqual((s.active, s.sub, s.running), ("failed", "Result: exit-code", False))
        s = tray.ServiceState.parse("     Active: activating (auto-restart) (Result: exit-code) since x\n")
        self.assertEqual((s.active, s.sub, s.running), ("activating", "auto-restart", True))
        s = tray.ServiceState.parse("not running under systemd\n")
        self.assertEqual((s.active, s.systemd, s.running), ("unknown", False, False))

    def test_status_line_for_each_systemd_state(self):
        f = Fixture(self)
        core, front = make_core(f)
        core.state.read, core.state.installed, core.state.port = True, True, "30141"
        for active, sub, want in (("active", "running", "Pi Web is starting on port 30141…"),
                                  ("activating", "start", "Pi Web is starting on port 30141…"),
                                  ("activating", "auto-restart", "Pi Web does not answer on port 30141"),
                                  ("deactivating", "stop-sigterm", "Pi Web does not answer on port 30141"),
                                  ("failed", "Result: exit-code", "Pi Web is stopped"),
                                  ("inactive", "dead", "Pi Web is stopped"),
                                  ("unknown", "", "Pi Web is stopped")):
            core.state.service = tray.ServiceState(active, None, True, sub)
            self.assertEqual(core.status_text(), want, (active, sub))
        core.state.answering = True
        self.assertEqual(core.status_text(), "Pi Web is running on port 30141")
        core.state.remote_listening = True
        self.assertEqual(core.status_text(), "Pi Web is running on port 30141 (other devices allowed)")

    def test_update_info(self):
        info = tray.UpdateInfo.parse('pi-agent: x\n{"installed":"0.2.28","latest":"0.2.29","updateAvailable":true,'
                                     '"url":"https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/tag/v0.2.29"}')
        self.assertEqual((info.installed, info.latest, info.available), ("0.2.28", "0.2.29", True))
        self.assertTrue(info.url.endswith("v0.2.29"))
        info = tray.UpdateInfo.parse('{"installed":"1","latest":"2","updateAvailable":true,"url":"https://evil.example/x"}')
        self.assertIsNone(info.url, "only the kit's own releases are opened")
        self.assertIsNone(tray.UpdateInfo.parse("not json"))
        self.assertIsNone(tray.UpdateInfo.parse('{"latest":"2","updateAvailable":"yes"}'))

    def test_redaction(self):
        self.assertEqual(tray.redacted("token " + "a" * 40 + " end"), "token <redacted> end")

    def test_listening_everywhere_reads_the_socket_tables(self):
        with tempfile.TemporaryDirectory() as proc:
            header = "  sl  local_address rem_address   st\n"
            with open(os.path.join(proc, "tcp"), "w") as handle:
                handle.write(header + "   0: 0100007F:7595 00000000:0000 0A\n   1: 00000000:7596 00000000:0000 0A\n"
                             "   2: 00000000:7597 0100007F:1234 01\n")
            with open(os.path.join(proc, "tcp6"), "w") as handle:
                handle.write(header + "   0: %s:7598 %s:0000 0A\n" % ("0" * 32, "0" * 32))
            self.assertFalse(tray.listening_everywhere("30101", proc))   # 0x7595: 127.0.0.1 only
            self.assertTrue(tray.listening_everywhere("30102", proc))    # 0x7596: 0.0.0.0
            self.assertFalse(tray.listening_everywhere("30103", proc))   # 0x7597: not listening
            self.assertTrue(tray.listening_everywhere("30104", proc))    # 0x7598: ::
            self.assertFalse(tray.listening_everywhere("nope", proc))

    def test_addresses_are_not_loopback(self):
        for address in tray.addresses():
            self.assertFalse(address.startswith("127."))
            socket.inet_aton(address)


class Install(unittest.TestCase):
    def test_child_environment_carries_no_secret_and_no_port(self):
        f = Fixture(self)
        kit = tray.Kit(f.env)
        env = kit.child_environment()
        for name in ("PI_WEB_PASSWORD", "PI_WEB_HOSTNAME", "PI_WEB_PORT", "PI_CODING_AGENT_DIR"):
            self.assertNotIn(name, env)
        self.assertEqual(env["PI_AGENT_HOME"], f.pa)
        self.assertEqual(env["HOME"], f.home)
        self.assertTrue(kit.run(["url"]).ok)
        self.assertEqual(f.read("leaked"), "", "an inherited secret reached pi-agent")

    def test_locate_home(self):
        f = Fixture(self)
        self.assertEqual(tray.Kit(f.env).home, f.pa)
        env = dict(f.env)
        del env["PI_AGENT_HOME"]
        own = os.path.join(f.pa, "bin", "pi-agent-tray")
        shutil.copy(SOURCE, own)
        self.assertEqual(tray.Kit(env, own_path=own).home, f.pa, "the install this file belongs to")
        unit_dir = os.path.join(f.home, ".config", "systemd", "user")
        os.makedirs(unit_dir)
        with open(os.path.join(unit_dir, "pi-web.service"), "w") as handle:
            handle.write('[Service]\nEnvironment="PI_AGENT_HOME=/opt/pa 100%%"\n')
        self.assertEqual(tray.Kit(env).home, "/opt/pa 100%", "the unit's (quoted)")
        with open(os.path.join(unit_dir, "pi-web.service"), "w") as handle:
            handle.write("[Service]\nEnvironment=PI_AGENT_HOME=/opt/pa\n")
        self.assertEqual(tray.Kit(env).home, "/opt/pa")
        os.remove(os.path.join(unit_dir, "pi-web.service"))
        self.assertEqual(tray.Kit(env).home, os.path.join(f.home, ".local", "share", "pi-agent"))
        self.assertFalse(tray.Kit(env).installed)

    def test_stand_in_only_when_private(self):
        f = Fixture(self)
        other = os.path.join(f.dir, "other-cli")
        shutil.copy(os.path.join(f.pa, "bin", "pi-agent"), other)
        os.chmod(other, 0o755)
        env = dict(f.env, PI_AGENT_TRAY_CLI=other)
        self.assertTrue(tray.Kit(env).cli_is_stand_in)
        os.chmod(other, 0o775)
        self.assertFalse(tray.Kit(env).cli_is_stand_in, "a group-writable stand-in is refused")
        os.chmod(other, 0o755)
        self.assertFalse(tray.Kit(dict(f.env, PI_AGENT_TRAY_CLI="other-cli")).cli_is_stand_in, "a relative path")
        link = os.path.join(f.dir, "link")
        os.symlink(other, link)
        self.assertFalse(tray.Kit(dict(f.env, PI_AGENT_TRAY_CLI=link)).cli_is_stand_in, "a link")

    def test_settings_read_like_pi_agent_settings(self):
        f = Fixture(self)
        kit = tray.Kit(f.env)
        self.assertFalse(kit.remote_configured)
        with open(os.path.join(f.pa, "remote-access"), "w") as handle:
            handle.write("on\n")
        self.assertTrue(kit.remote_configured)
        pw = os.path.join(f.pa, "remote-access-password")
        with open(pw, "w") as handle:
            handle.write("12345678")
        os.chmod(pw, 0o644)
        self.assertFalse(kit.password_usable, "mode 644")
        os.chmod(pw, 0o600)
        self.assertTrue(kit.password_usable)
        with open(pw, "w") as handle:
            handle.write("1234567")
        self.assertFalse(kit.password_usable, "7 bytes")
        self.assertEqual(kit.version, "0.2.28")
        self.assertFalse(kit.login_enabled)
        os.makedirs(os.path.dirname(kit.autostart_file))
        with open(kit.autostart_file, "w") as handle:
            handle.write("[Desktop Entry]\nX-Pi-Agent-Home=/elsewhere\n")
        self.assertFalse(kit.login_enabled, "another install's entry")
        with open(kit.autostart_file, "w") as handle:
            handle.write("[Desktop Entry]\nX-Pi-Agent-Home=%s\n" % f.pa)
        self.assertTrue(kit.login_enabled)


def alive(pid):
    try:
        with open("/proc/%d/stat" % pid) as handle:
            return handle.read().split(") ")[1].split()[0] != "Z"
    except (OSError, IndexError):
        return False


class Packages(unittest.TestCase):
    def test_missing_packages_and_the_apt_command(self):
        try:
            import gi  # noqa: F401
            have_gi = True
        except ImportError:
            have_gi = False
        if have_gi:
            self.assertEqual(tray.missing_packages(None, None), ["gir1.2-gtk-3.0", "gir1.2-ayatanaappindicator3-0.1"])
            self.assertEqual(tray.missing_packages(object(), None), ["gir1.2-ayatanaappindicator3-0.1"])
            self.assertEqual(tray.missing_packages(object(), object()), [])
        else:
            self.assertEqual(tray.missing_packages(None, None), list(tray.PACKAGES))
        self.assertEqual(tray.apt_command(["gir1.2-ayatanaappindicator3-0.1"]),
                         "sudo apt install gir1.2-ayatanaappindicator3-0.1")

    def test_missing_packages_flag_prints_one_line(self):
        import subprocess
        done = subprocess.run(["/usr/bin/python3", "-I", SOURCE, "--missing-packages"], stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, timeout=60, env={"PATH": "/usr/bin:/bin", "HOME": "/nonexistent"})
        self.assertEqual(done.returncode, 0, done.stderr)
        words = done.stdout.decode().split()
        self.assertTrue(set(words) <= set(tray.PACKAGES), words)
        self.assertEqual(done.stdout.decode().count("\n"), 1)

    def test_on_path(self):
        d = tempfile.mkdtemp(prefix="pa-tray-path.")
        self.addCleanup(shutil.rmtree, d, True)
        self.assertFalse(tray.on_path("pkexec", {"PATH": d}))
        with open(os.path.join(d, "pkexec"), "w") as handle:
            handle.write("#!/bin/sh\n")
        os.chmod(os.path.join(d, "pkexec"), 0o755)
        self.assertTrue(tray.on_path("pkexec", {"PATH": "relative:" + d}))


class Spawn(unittest.TestCase):
    def test_timeout_stops_the_group_and_nothing_else(self):
        with tempfile.TemporaryDirectory() as d:
            unrelated = __import__("subprocess").Popen(["sleep", "60"], start_new_session=True)
            self.addCleanup(lambda: (unrelated.kill(), unrelated.wait()))
            script = os.path.join(d, "hang")
            with open(script, "w") as handle:
                handle.write(textwrap.dedent("""\
                    #!/bin/bash
                    sleep 300 & echo $! >> "$1"
                    ( trap '' TERM; exec sleep 300 ) & echo $! >> "$1"
                    echo started
                    sleep 300
                    """))
            os.chmod(script, 0o755)
            pids = os.path.join(d, "pids")
            began = time.monotonic()
            status, output, timed_out, left = tray.spawn([script, pids], dict(os.environ), d, timeout=1.5)
            took = time.monotonic() - began
            self.assertTrue(timed_out)
            self.assertFalse(left)
            self.assertIn("started", output)
            self.assertLess(took, 1.5 + tray.KILL_GRACE_S + 2)
            time.sleep(0.3)
            for pid in open(pids).read().split():
                self.assertFalse(alive(int(pid)), "process %s of the command outlived it" % pid)
            self.assertTrue(alive(unrelated.pid), "a process the tray did not start was stopped")

    def test_open_is_left_running(self):
        with tempfile.TemporaryDirectory() as d:
            began = time.monotonic()
            status, output, timed_out, left = tray.spawn(["bash", "-c", "echo opening; echo $$ > %s/pid; sleep 30" % d],
                                                         dict(os.environ), d, timeout=1, kill_on_timeout=False)
            self.assertTrue(timed_out and left)
            self.assertEqual(status, 0)
            pid = int(open(os.path.join(d, "pid")).read())
            self.assertTrue(alive(pid), "pi-agent open (its opener can be the browser) is not stopped")
            os.kill(pid, signal.SIGKILL)
            self.assertLess(time.monotonic() - began, 3)

    def test_a_program_left_behind_does_not_hold_the_call(self):
        with tempfile.TemporaryDirectory() as d:
            began = time.monotonic()
            status, output, timed_out, left = tray.spawn(
                ["bash", "-c", "echo done; (sleep 20; echo late) & echo $! > %s/pid; exit 4" % d], dict(os.environ), d,
                timeout=10)
            self.assertEqual((status, timed_out), (4, False))
            self.assertIn("done", output)
            self.assertLess(time.monotonic() - began, 2, "the call waited for the pipe, not for the command")
            pid = int(open(os.path.join(d, "pid")).read())
            self.assertTrue(alive(pid), "a program the command left behind is not stopped when it ends in time")
            os.kill(pid, signal.SIGKILL)


def make_core(f, env=None, wait=0.0):
    env = dict(f.env, **(env or {}))
    front = FakeFront()
    words = tray.Words("en")
    kit = tray.Kit(env)
    prompts = tray.ScriptedPrompts(env, words)
    core = tray.TrayCore(kit, prompts, front, words, wait_seconds=wait, data_dir=f.data)
    front.call_sync(core.update_menu)
    return core, front


def wait_for(predicate, seconds=30):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.05)
    return False


class Menu(unittest.TestCase):
    def test_selftest_chooses_every_item_and_runs_exactly_these_commands(self):
        f = Fixture(self)
        f.touch("running", "4242")
        pw = os.path.join(f.dir, "pw")
        with open(pw, "w") as handle:
            handle.write("correct horse battery\n")
        os.chmod(pw, 0o600)
        env = {"PI_AGENT_TRAY_TEST_PORT": "30155", "PI_AGENT_TRAY_TEST_PASSWORD_FILE": pw}
        core, front = make_core(f, env)
        out = os.path.join(f.dir, "selftest.json")
        code = tray.SelfTest(core, out, dict(f.env, **env)).run()
        report = json.load(open(out))
        failed = [c for c in report["checks"] if not c["ok"]]
        self.assertEqual(failed, [])
        self.assertEqual(code, 0)
        self.assertEqual(f.actions(), ["open", "port 30155 --restart", "open", "restart", "remote password --stdin",
                                       "remote on --restart", "remote off --restart", "update-check --json",
                                       "tray login on", "tray login off"])
        text = open(out).read() + f.read("calls") + json.dumps(front.model)
        self.assertNotIn("correct horse battery", text, "the password is in a report, an argument or the menu")
        self.assertEqual(open(os.path.join(f.pa, "remote-access-password")).read(), "correct horse battery",
                         "the password reached pi-agent on its stdin")
        self.assertEqual(f.read("leaked"), "")
        self.assertTrue(front.quitted)
        self.assertLess(max(report["menuOpenMs"]), 500)
        state = json.load(open(os.path.join(f.data, "state.json")))
        self.assertNotIn("correct horse", json.dumps(state))

    def test_menu_items_and_their_order(self):
        f = Fixture(self)
        f.touch("running", "4242")
        port = str(free_port())   # nothing listens there (30141 may be another Pi Web of this machine)
        f.touch("port", port)
        core, front = make_core(f)
        threading.Thread(target=core.refresh_now).start()
        self.assertTrue(wait_for(lambda: core.state.read))
        model = front.call_sync(core.menu_model)
        self.assertEqual([e["id"] for e in model], ["status", "setup", "open", "restart", "log", "sep1", "remote", "port",
                                                    "login", "sep2", "version", "update", "sep3", "quit"])
        labels = {e["id"]: e.get("label") for e in model}
        self.assertEqual(labels["status"], "Pi Web is starting on port %s…" % port, "active but not answering yet")
        self.assertEqual(labels["restart"], "Restart Pi Web…", "systemd runs it: Restart")
        self.assertEqual(labels["port"], "Port: %s…" % port)
        self.assertEqual(labels["version"], "Pi Agent 0.2.28")
        self.assertEqual(labels["quit"], "Quit Pi Agent Tray")
        # The switches say their state in words: GNOME Shell's AppIndicator extension draws no check marks.
        self.assertEqual(labels["remote"], "Allow Access from Other Devices: Off")
        self.assertEqual(labels["login"], "Start Tray at Login: Off")
        self.assertEqual([e["checked"] for e in model if e["id"] in ("remote", "login")], [False, False],
                         "still check items, for the desktops that draw the mark")
        autostart = os.path.join(f.env["XDG_CONFIG_HOME"], "autostart")
        os.makedirs(autostart)
        with open(os.path.join(autostart, "pi-agent-tray.desktop"), "w") as handle:
            handle.write("[Desktop Entry]\nType=Application\nName=Pi Agent Tray\nX-Pi-Agent-Home=%s\n" % f.pa)
        model = front.call_sync(core.menu_model)
        login = next(e for e in model if e["id"] == "login")
        self.assertEqual((login["label"], login["checked"]), ("Start Tray at Login: On", True))
        zh = tray.TrayCore(core.kit, core.prompts, front, tray.Words("zh-Hant"), data_dir=None)
        zh.state = core.state
        labels = {e["id"]: e.get("label") for e in front.call_sync(zh.menu_model)}
        self.assertEqual((labels["remote"], labels["login"]), ("允許其他裝置存取：關", "登入時啟動托盤：開"))
        setup = next(e for e in model if e["id"] == "setup")
        self.assertFalse(setup["visible"])
        os.remove(os.path.join(f.state, "running"))
        core.refresh_now()
        model = front.call_sync(core.menu_model)
        self.assertEqual(next(e for e in model if e["id"] == "restart")["label"], "Start Pi Web")
        self.assertEqual(model[0]["label"], "Pi Web is stopped")

    def test_running_pi_web_on_a_real_port(self):
        f = Fixture(self)
        port = free_port()
        f.touch("port", str(port))
        f.touch("running", "4242")
        server = socket.socket()
        server.bind(("127.0.0.1", port))
        server.listen()
        self.addCleanup(server.close)
        core, front = make_core(f)
        core.refresh_now()
        model = front.call_sync(core.menu_model)
        self.assertEqual(model[0]["label"], "Pi Web is running on port %d" % port)
        with open(os.path.join(f.pa, "remote-access"), "w") as handle:
            handle.write("on\n")
        core.refresh_now()
        model = front.call_sync(core.menu_model)
        ids = [e["id"] for e in model]
        self.assertIn("password", ids, "Change Password… while access is on")
        self.assertTrue(next(e for e in model if e["id"] == "remote")["checked"])
        self.assertEqual(next(e for e in model if e["id"] == "remote")["label"], "Allow Access from Other Devices: On")
        self.assertFalse(any(i.startswith("copy:") for i in ids), "no Copy line while Pi Web listens on 127.0.0.1 only")

    def test_not_installed(self):
        f = Fixture(self)
        os.remove(os.path.join(f.pa, "bin", "pi-agent"))
        core, front = make_core(f)
        core.refresh_now()
        model = {e["id"]: e for e in front.call_sync(core.menu_model)}
        self.assertEqual(model["status"]["label"], "Pi Agent is not set up on this computer")
        self.assertTrue(model["setup"]["visible"] and model["setup"]["enabled"])
        for id_ in ("open", "restart", "log", "remote", "port", "login", "update"):
            self.assertFalse(model[id_]["enabled"], id_)
        front.call_sync(lambda: core.activate("setup"))
        self.assertEqual(front.opened, [tray.SETUP_URL])

    def test_a_hung_pi_agent_does_not_freeze_the_menu(self):
        f = Fixture(self)
        f.touch("hang")
        core, front = make_core(f)
        began = time.monotonic()
        front.call_sync(core.refresh_in_background)
        opened = []
        for _ in range(5):
            def menu_opened():
                t = time.monotonic()
                core.menu_opened()
                return (time.monotonic() - t) * 1000
            opened.append(front.call_sync(menu_opened))
        self.assertLess(max(opened), 500, opened)
        self.assertEqual(front.model[0]["label"], "Reading the state of Pi Web…")
        self.assertTrue(wait_for(lambda: core.state.read, 30), "the read never ended")
        took = time.monotonic() - began
        self.assertLess(took, 2 * (tray.STATUS_TIMEOUT + tray.KILL_GRACE_S) + 3, took)
        self.assertGreaterEqual(took, 2 * tray.STATUS_TIMEOUT - 0.5)
        url_calls = [c for c in core.kit.trace if c["args"] in (["url"], ["status"])]
        self.assertTrue(all(c["timedOut"] for c in url_calls), url_calls)
        self.assertEqual(core.state.port, "30141", "the default port when url could not be read")
        time.sleep(0.3)
        children = [int(p) for p in f.read("children").split()]
        self.assertEqual(len(children), 4)
        for pid in children:
            self.assertFalse(alive(pid), "a program the hung command started outlived it (pid %d)" % pid)

    def test_busy_skips_status_reads_and_greys_out_changes(self):
        f = Fixture(self)
        f.touch("running", "4242")
        f.touch("slow")
        core, front = make_core(f)
        core.refresh_now()
        front.call_sync(lambda: core.activate("restart"))
        self.assertTrue(core.busy)
        model = {e["id"]: e for e in front.model}
        self.assertEqual(model["status"]["label"], "Working…")
        for id_ in ("restart", "remote", "port"):
            self.assertFalse(model[id_]["enabled"], id_)
        self.assertTrue(model["open"]["enabled"] and model["quit"]["enabled"])
        started = core.reads_started
        front.call_sync(core.refresh_in_background)
        front.call_sync(core.menu_opened)
        self.assertEqual(core.reads_started, started, "a status read started while a change ran")
        self.assertTrue(wait_for(lambda: not core.busy, 20))
        core.work.drain()
        self.assertEqual(f.actions(), ["restart"])
        self.assertTrue(front.call_sync(lambda: {e["id"]: e for e in core.menu_model()}["port"]["enabled"]))

    def test_cancelled_dialogs_run_nothing(self):
        f = Fixture(self)
        f.touch("running", "4242")
        core, front = make_core(f, {"PI_AGENT_TRAY_TEST_ANSWERS": ""})
        core.refresh_now()
        for id_ in ("port", "remote", "password"):
            front.call_sync(lambda: core.activate(id_))
        core.work.drain()
        self.assertEqual(f.actions(), [], "no answer to the port and password dialogs: nothing runs")

    def test_turning_access_on_with_a_saved_password_still_asks_first(self):
        # The warning (anyone on the network who has the password, plain HTTP) is shown even when no password has to be
        # typed, as in the Mac app: a password saved earlier is no consent to open Pi Web to the network now.
        f = Fixture(self)
        f.touch("running", "4242")
        saved = os.path.join(f.pa, "remote-access-password")
        with open(saved, "w") as handle:
            handle.write("saved password 1\n")
        os.chmod(saved, 0o600)
        answers = os.path.join(f.dir, "answers.json")
        with open(answers, "w") as handle:
            json.dump({"confirm": False}, handle)
        os.chmod(answers, 0o600)
        core, front = make_core(f, {"PI_AGENT_TRAY_TEST_ANSWERS": answers})
        core.refresh_now()
        self.assertTrue(core.kit.password_usable)
        front.call_sync(lambda: core.activate("remote"))
        core.work.drain()
        self.assertEqual(f.actions(), [], "access was turned on without the warning being accepted")
        self.assertEqual([(d["dialog"], d["title"], d["answer"]) for d in core.prompts.dialogs],
                         [("confirm", "Allow access from other devices?", "cancel")])
        self.assertFalse(front.call_sync(lambda: {e["id"]: e for e in core.menu_model()}["remote"]["checked"]))
        with open(answers, "w") as handle:
            json.dump({"confirm": True}, handle)
        front.call_sync(lambda: core.activate("remote"))
        self.assertTrue(wait_for(lambda: not core.busy, 20))
        core.work.drain()
        self.assertEqual(f.actions(), ["remote on --restart"], "with a saved password none is asked for or sent")
        self.assertNotIn("password", [d["dialog"] for d in core.prompts.dialogs])

    def test_the_port_dialog_probes_off_the_main_thread(self):
        # The check whether the port is in use (a connection attempt, up to half a second) never runs on the main thread:
        # the in-use check asserts it, and an assertion there reaches the caller (the test would fail).
        f = Fixture(self)
        f.touch("running", "4242")
        busy = socket.socket()
        busy.bind(("127.0.0.1", 0))
        busy.listen()
        self.addCleanup(busy.close)
        taken = str(busy.getsockname()[1])
        answers = os.path.join(f.dir, "answers.json")
        with open(answers, "w") as handle:
            json.dump({"port": taken}, handle)
        os.chmod(answers, 0o600)
        core, front = make_core(f, {"PI_AGENT_TRAY_TEST_ANSWERS": answers})
        core.refresh_now()
        front.call_sync(lambda: core.activate("port"))
        core.work.drain()
        self.assertEqual(f.actions(), [], "a port in use is refused in the dialog")
        self.assertEqual(core.prompts.dialogs[-1].get("refused"), "Port %s is in use or reserved. Choose another one." % taken)
        probed = []
        real = tray.answers

        def spy(host, port, timeout=0.5):
            probed.append(threading.get_ident() == front.ident)
            return real(host, port, timeout)
        tray.answers = spy
        self.addCleanup(setattr, tray, "answers", real)
        front.call_sync(lambda: core.activate("port"))
        core.work.drain()
        self.assertTrue(probed and not any(probed), "the port was probed on the main thread: %s" % probed)

    def test_answers_file_must_be_private(self):
        f = Fixture(self)
        f.touch("running", "4242")
        answers = os.path.join(f.dir, "answers.json")
        with open(answers, "w") as handle:
            json.dump({"port": "30160"}, handle)
        os.chmod(answers, 0o644)
        core, front = make_core(f, {"PI_AGENT_TRAY_TEST_ANSWERS": answers})
        core.refresh_now()
        front.call_sync(lambda: core.activate("port"))
        core.work.drain()
        self.assertEqual(f.actions(), [], "an answers file others can read is not used")
        os.chmod(answers, 0o600)
        front.call_sync(lambda: core.activate("port"))
        core.work.drain()
        self.assertTrue(wait_for(lambda: f.actions()[:1] == ["port 30160 --restart"]))

    def test_failed_command_is_shown(self):
        f = Fixture(self)
        f.touch("open-fails")
        core, front = make_core(f)
        front.call_sync(lambda: core.activate("open"))
        core.work.drain()
        self.assertTrue(wait_for(lambda: any(d["dialog"] == "notice" for d in core.prompts.dialogs)))
        notice = [d for d in core.prompts.dialogs if d["dialog"] == "notice"][-1]
        self.assertEqual(notice["title"], "Pi Agent could not do that")
        self.assertIn("pi-agent open ended with exit code 3", notice["detail"])

    def test_update_offer_and_daily_badge(self):
        f = Fixture(self)
        cli = os.path.join(f.pa, "bin", "pi-agent")
        text = open(cli).read().replace('"latest":"0.2.27","updateAvailable":false', '"latest":"0.2.30","updateAvailable":true')
        with open(cli, "w") as handle:
            handle.write(text)
        core, front = make_core(f, {"PI_AGENT_TRAY_TEST_UPDATE_CHOICE": "0"})
        front.call_sync(core.quiet_update_check)
        core.work.drain()
        self.assertTrue(wait_for(lambda: front.badges == [True]))
        self.assertEqual({e["id"]: e for e in front.model}["update"]["label"], "Pi Agent 0.2.30 Is Available…")
        front.call_sync(lambda: core.activate("update"))
        core.work.drain()
        self.assertTrue(wait_for(lambda: front.opened == [
            "https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/tag/v0.2.27"]), front.opened)
        self.assertEqual(front.badges[-1], False, "the badge goes once the offer was seen")

    def test_quit_stops_nothing(self):
        f = Fixture(self)
        f.touch("running", "4242")
        core, front = make_core(f)
        core.refresh_now()
        front.call_sync(lambda: core.activate("quit"))
        self.assertTrue(front.quitted)
        core.work.drain()
        self.assertEqual(f.actions(), [], "Quit runs no pi-agent stop (Pi Web keeps running)")

    def test_second_tray_lock(self):
        with tempfile.TemporaryDirectory() as d:
            env = {"XDG_RUNTIME_DIR": d}
            first = tray.take_single_instance_lock(env, d)
            self.assertIsNotNone(first)
            self.assertIsNone(tray.take_single_instance_lock(env, d))
            os.close(first)
            again = tray.take_single_instance_lock(env, d)
            self.assertIsNotNone(again)
            os.close(again)
            self.assertEqual(stat.S_IMODE(os.stat(os.path.join(d, "pi-agent-tray.lock")).st_mode), 0o600)


if __name__ == "__main__":
    unittest.main(verbosity=2)
