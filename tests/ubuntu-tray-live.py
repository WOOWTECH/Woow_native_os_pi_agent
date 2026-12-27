#!/usr/bin/python3 -I
"""The Ubuntu tray against a real install (job "Tray on Ubuntu" of .github/workflows/ubuntu-tray.yml): run by
tests/ubuntu-tray-live.sh inside a D-Bus session of its own, with Xvfb and xfce4-panel (its StatusNotifier host) running.

  1. --selftest with Pi Web checked over 127.0.0.1 after each change, and from the network side (this runner's own address,
     curl) while access from other devices is on and after it is off;
  2. the real indicator, its menu read and clicked through com.canonical.dbusmenu, the interface the panel uses (the
     tray's dialogs answered by PI_AGENT_TRAY_TEST_ANSWERS): every item, each with its effect checked outside the tray
     (pi-agent, systemd, the settings files, the network side, the clipboard, the autostart entry, the browser opener);
  3. screenshots of the panel icon and the open menu in English and Traditional Chinese (the menu as the panel draws it,
     clicked with xdotool, and as GTK draws it, --screenshot-menu);
  4. a change made in a terminal (pi-agent stop) seen by the tray's 30 s status read, Start from the menu, one copy only
     (a second start opens Pi Web), and Quit leaves Pi Web running.

Writes EVID/tray-live.json (every check) and exits 1 when one failed. Environment: EVID, PI_AGENT_HOME (the install),
UPDATE_JSON (GitHub's answer for update-check, optional), BROWSER_LOG (the opener's log), PANEL (statusnotifier|systray).
"""
import importlib.machinery
import importlib.util
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time

import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

EVID = os.environ["EVID"]
PA = os.environ.get("PI_AGENT_HOME") or os.path.expanduser("~/.local/share/pi-agent")
TRAY = os.path.join(PA, "bin", "pi-agent-tray")
PI_AGENT = os.path.join(PA, "bin", "pi-agent")
WORK = os.path.join(EVID, "work")
SHOTS = os.path.join(EVID, "screenshots")
BROWSER_LOG = os.environ.get("BROWSER_LOG", os.path.join(EVID, "browser-opened.log"))
UPDATE_JSON = os.environ.get("UPDATE_JSON", "")
for d in (WORK, SHOTS):
    os.makedirs(d, exist_ok=True)
os.chmod(WORK, 0o700)

loader = importlib.machinery.SourceFileLoader("pi_agent_tray", TRAY)
spec = importlib.util.spec_from_loader("pi_agent_tray", loader)
tray = importlib.util.module_from_spec(spec)
loader.exec_module(tray)
EN, ZH = tray.Words("en"), tray.Words("zh-Hant")


def switch(words, key, on):
    """The label of a switch, which says its state in words ("Allow Access from Other Devices: On")."""
    return words(key, words("switch.on" if on else "switch.off"))

CHECKS = []
REPORT = {"checks": CHECKS, "home": PA, "panel": os.environ.get("PANEL", "")}
T0 = time.monotonic()


def log(text):
    line = "+%6.1fs %s" % (time.monotonic() - T0, text)
    print(line, flush=True)
    with open(os.path.join(EVID, "tray-live.log"), "a", encoding="utf-8") as handle:
        handle.write(line + "\n")


def check(name, ok, detail=None):
    entry = {"check": name, "ok": bool(ok), "at": round(time.monotonic() - T0, 1)}
    if detail is not None:
        entry["detail"] = detail
    CHECKS.append(entry)
    log("%s  %s%s" % ("PASS" if ok else "FAIL", name, "" if ok or detail is None else "  -- %s" % (detail,)))
    save()
    return ok


def save():
    with open(os.path.join(EVID, "tray-live.json"), "w", encoding="utf-8") as handle:
        json.dump(REPORT, handle, ensure_ascii=False, indent=1)


def wait_for(predicate, seconds, step=0.5):
    deadline = time.monotonic() + seconds
    while True:
        try:
            value = predicate()
        except Exception:
            value = None
        if value:
            return value
        if time.monotonic() >= deadline:
            return value
        time.sleep(step)


def sh(*args, stdin=None, timeout=300):
    done = subprocess.run(list(args), input=stdin, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout)
    return done.returncode, done.stdout.decode("utf-8", "replace")


def pa(*args, timeout=300):
    env = {k: v for k, v in os.environ.items() if not k.startswith(("PI_WEB_", "PI_CODING_AGENT_DIR"))}
    done = subprocess.run([PI_AGENT] + list(args), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout,
                          env=env)
    return done.returncode, done.stdout.decode("utf-8", "replace")


def kit_port():
    rc, out = pa("url")
    match = re.search(r":([0-9]+)\s*$", out)
    return match.group(1) if match else None


def main_pid():
    rc, out = sh("systemctl", "--user", "show", "-p", "MainPID", "--value", "pi-web.service")
    return out.strip()


def http_code(url, user_password=None):
    args = ["curl", "-s", "-o", "/dev/null", "-m", "10", "-w", "%{http_code} %{redirect_url}"]
    stdin = None
    if user_password is not None:
        args += ["-K", "-"]
        stdin = ('user = "pi:%s"\n' % user_password).encode()
    rc, out = sh(*args, url, stdin=stdin, timeout=30)
    return out.strip()


def lan_ips():
    rc, out = sh("hostname", "-I")
    return [a for a in out.split() if re.match(r"^[0-9.]+$", a) and not a.startswith("127.")]


def network_side(port, password, want_on):
    """From this runner's own network address: with access on, / is 307 to /login, /api/home 401 and 200 with the
    password; with it off, nothing answers there."""
    ok, detail = True, []
    for ip in lan_ips():
        page = http_code("http://%s:%s/" % (ip, port))
        api = http_code("http://%s:%s/api/home" % (ip, port)).split()[0]
        authed = http_code("http://%s:%s/api/home" % (ip, port), password).split()[0] if password else "-"
        detail.append("%s: / %s, /api/home %s, with the password %s" % (ip, page, api, authed))
        if want_on:
            ok = ok and page.startswith("307") and "/login" in page and api == "401" and authed == "200"
        else:
            ok = ok and page.split()[0] == "000" and api == "000"
    if not detail:
        return False, "no network address on this runner"
    return ok, "; ".join(detail)


def answers(port):
    return tray.answers("127.0.0.1", port, timeout=1)


def browser_lines():
    try:
        with open(BROWSER_LOG, encoding="utf-8") as handle:
            return handle.read().splitlines()
    except OSError:
        return []


def write_private(path, data):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(data)
    os.chmod(path, 0o600)


# ------------------------------------------------------------------------------------------------- screenshots ---
def screenshot(name, crop=None):
    path = os.path.join(SHOTS, name)
    args = ["import", "-window", "root"] + (["-crop", crop, "+repage"] if crop else []) + [path]
    rc, out = sh(*args, timeout=60)
    if rc != 0 or not os.path.isfile(path) or os.path.getsize(path) == 0:
        log("screenshot %s failed (exit %d): %s" % (name, rc, out[-300:]))
        return None
    return path


def busy_pixels(path, region):
    """The share of pixels in REGION (WxH+X+Y) that are not the empty screen's black: a menu drawn there shows up."""
    rc, out = sh("convert", path, "-crop", region, "+repage", "-colorspace", "Gray", "-threshold", "4%", "-format",
                 "%[fx:mean]", "info:", timeout=60)
    try:
        return float(out.strip())
    except ValueError:
        return -1.0


def dark_pixels(path, region):
    """The share of pixels in REGION that are darker than 30 % gray."""
    rc, out = sh("convert", path, "-crop", region, "+repage", "-colorspace", "Gray", "-negate", "-threshold", "70%",
                 "-format", "%[fx:mean]", "info:", timeout=60)
    try:
        return float(out.strip())
    except ValueError:
        return -1.0


def panel_geometry():
    """The host's window: xfce4-panel's top panel."""
    rc, out = sh("xdotool", "search", "--onlyvisible", "--class", os.environ.get("PANEL_CLASS", "xfce4-panel"), timeout=30)
    best = None
    for wid in out.split():
        rc, geo = sh("xdotool", "getwindowgeometry", "--shell", wid, timeout=30)
        values = dict(line.split("=", 1) for line in geo.splitlines() if "=" in line)
        try:
            x, y, w, h = (int(values[k]) for k in ("X", "Y", "WIDTH", "HEIGHT"))
        except (KeyError, ValueError):
            continue
        if w >= 200 and h <= 64 and (best is None or w > best[2]):
            best = (x, y, w, h)
    return best


def menu_shots(language, words):
    """The panel with the icon, then the menu as the panel draws it (a click on the icon), then as GTK draws it."""
    sh("pkill", "-f", "e2e-chrome", timeout=30)
    time.sleep(1)
    geo = panel_geometry() or (0, 0, 1280, 32)
    REPORT.setdefault("panelGeometry", {})[language] = geo
    x, y, w, h = geo
    panel = screenshot("panel-%s.png" % language, "%dx%d+%d+%d" % (min(w, 1280), h + 8, x, y))
    check("screenshot of the panel with the tray's icon (%s)" % language, panel is not None, panel)
    # The icon is a dark square with a white pi on the light panel: dark pixels where it sits, at the panel's left end.
    share = dark_pixels(panel, "%dx%d+0+0" % (h + 8, h)) if panel else -1
    check("...the icon is drawn there (%.0f %% dark pixels in the first %d px)" % (share * 100, h + 8), share > 0.1, share)
    drawn = None
    for button, cx in ((1, x + h // 2), (3, x + h // 2), (1, x + h + h // 2)):
        sh("xdotool", "mousemove", str(cx), str(y + h // 2), "click", str(button), timeout=30)
        time.sleep(1.5)
        path = screenshot("menu-%s.png" % language)
        share = busy_pixels(path, "420x520+%d+%d" % (x, y + h + 2)) if path else -1
        log("menu click: button %d at x=%d: %.3f of the area below the icon drawn" % (button, cx, share))
        if share > 0.05:
            drawn = path
            sh("xdotool", "key", "Escape", timeout=30)
            time.sleep(0.5)
            break
        sh("xdotool", "key", "Escape", timeout=30)
        time.sleep(0.5)
    REPORT.setdefault("panelMenuShot", {})[language] = drawn
    check("screenshot of the menu as the panel draws it, opened with a click on the icon (%s)" % language,
          drawn is not None, drawn or "no menu appeared below the icon")
    out = os.path.join(SHOTS, "menu-gtk-%s.png" % language)
    env = dict(os.environ, PI_AGENT_TRAY_LANG=language, PI_AGENT_TRAY_DATA=os.path.join(WORK, "shot-data"))
    done = subprocess.run([TRAY, "--screenshot-menu", out], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          timeout=120)
    check("screenshot of the menu as GTK draws it, --screenshot-menu (%s)" % language,
          done.returncode == 0 and os.path.exists(out), done.stdout.decode()[-400:])


# ------------------------------------------------------------------------------------------------------ D-Bus ---
BUS = Gio.bus_get_sync(Gio.BusType.SESSION, None)


def dcall(dest, path, iface, method, params=None, timeout=10000):
    reply = BUS.call_sync(dest, path, iface, method, params, None, Gio.DBusCallFlags.NONE, timeout, None)
    return reply.unpack() if reply is not None else None


def prop(dest, path, iface, name):
    return dcall(dest, path, "org.freedesktop.DBus.Properties", "Get", GLib.Variant("(ss)", (iface, name)))[0]


def pid_of(name):
    return dcall("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID",
                 GLib.Variant("(s)", (name,)))[0]


class Item:
    """The tray's StatusNotifierItem and its dbusmenu, found through the panel's StatusNotifierWatcher."""

    def __init__(self, pid):
        self.pid = pid
        self.name = self.path = self.menu = None
        self.found_by = None

    def find(self):
        try:
            entries = prop("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher",
                           "RegisteredStatusNotifierItems")
        except GLib.Error:
            entries = []
        for entry in entries:
            name, _, rest = entry.partition("/")
            path = "/" + rest if rest else "/StatusNotifierItem"
            try:
                if pid_of(name) != self.pid:
                    continue
                if prop(name, path, "org.kde.StatusNotifierItem", "Id") != tray.INDICATOR_ID:
                    continue
                self.name, self.path = name, path
                self.menu = prop(name, path, "org.kde.StatusNotifierItem", "Menu")
                self.found_by = "watcher"
                return True
            except GLib.Error:
                continue
        return False

    def props(self):
        return {k: prop(self.name, self.path, "org.kde.StatusNotifierItem", k)
                for k in ("Id", "Category", "Status", "Title", "IconName", "IconThemePath", "AttentionIconName", "Menu")}

    def layout(self):
        dcall(self.name, self.menu, "com.canonical.dbusmenu", "AboutToShow", GLib.Variant("(i)", (0,)))
        revision, root = dcall(self.name, self.menu, "com.canonical.dbusmenu", "GetLayout",
                               GLib.Variant("(iias)", (0, -1, [])))
        items = []

        def walk(node):
            id_, props, children = node
            items.append({"dbusId": id_, "label": props.get("label", ""), "type": props.get("type", "standard"),
                          "enabled": props.get("enabled", True), "visible": props.get("visible", True),
                          "toggle": props.get("toggle-type", ""), "checked": props.get("toggle-state", -1) == 1})
            for child in children:
                walk(child)
        walk(root)
        return items[1:]

    def click(self, dbus_id):
        dcall(self.name, self.menu, "com.canonical.dbusmenu", "Event",
              GLib.Variant("(isvu)", (dbus_id, "clicked", GLib.Variant("i", 0), int(time.time()) & 0xFFFFFFFF)))


class Tray:
    """A running copy of the tray (--test-answers) and its state.json."""

    def __init__(self, language="en"):
        self.data = os.path.join(WORK, "tray-data-" + language)
        os.makedirs(self.data, exist_ok=True)
        self.answers = os.path.join(WORK, "answers.json")
        write_private(self.answers, json.dumps({"confirm": True, "updateChoice": 1}))
        env = dict(os.environ, PI_AGENT_TRAY_LANG=language, PI_AGENT_TRAY_DATA=self.data,
                   PI_AGENT_TRAY_TEST_ANSWERS=self.answers, PI_AGENT_TRAY_TEST_DIALOGS=os.path.join(EVID, "dialogs.jsonl"))
        if UPDATE_JSON and os.path.getsize(UPDATE_JSON) > 0:
            env["PI_AGENT_UPDATE_URL"] = "file://" + UPDATE_JSON
        self.words = EN if language == "en" else ZH
        self.log = open(os.path.join(EVID, "tray-%s.log" % language), "a", encoding="utf-8")
        self.process = subprocess.Popen([TRAY, "--test-answers"], env=env, stdout=self.log, stderr=subprocess.STDOUT)
        self.item = Item(self.process.pid)

    def answer(self, **values):
        current = json.load(open(self.answers))
        current.update(values)
        write_private(self.answers, json.dumps(current))

    def state(self):
        with open(os.path.join(self.data, "state.json"), encoding="utf-8") as handle:
            return json.load(handle)

    def ready(self, seconds=60):
        ok = wait_for(lambda: self.item.find() and self.state()["state"]["read"], seconds)
        return bool(ok)

    def entry(self, tray_id):
        for entry in self.state()["menu"]:
            if entry.get("id") == tray_id:
                return entry
        return None

    def dbus_item(self, tray_id):
        entry = self.entry(tray_id)
        if entry is None:
            return None
        for item in self.item.layout():
            if item["label"] == entry["label"] and item["type"] != "separator":
                return item
        return None

    def click(self, tray_id, seconds=30):
        item = wait_for(lambda: (lambda i: i if i and i["enabled"] and i["visible"] else None)(self.dbus_item(tray_id)),
                        seconds)
        if not item:
            return None
        log("click %s (%r, dbusmenu id %d)" % (tray_id, item["label"], item["dbusId"]))
        self.item.click(item["dbusId"])
        return item

    def idle(self, seconds=300):
        """The change is done: not busy, and the state read after it is shown."""
        time.sleep(1)
        return wait_for(lambda: not self.state()["busy"] and not self.state()["checking"], seconds)

    def status(self):
        return self.state()["status"]

    def dbus_label(self, tray_id):
        item = self.dbus_item(tray_id)
        return item["label"] if item else None

    def quit_by_menu(self):
        self.click("quit")
        try:
            self.process.wait(20)
        except subprocess.TimeoutExpired:
            pass
        return self.process.poll()

    def stop(self):
        if self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(20)
            except subprocess.TimeoutExpired:
                self.process.kill()
        self.log.close()


def dialogs():
    try:
        with open(os.path.join(EVID, "dialogs.jsonl"), encoding="utf-8") as handle:
            return [json.loads(line) for line in handle if line.strip()]
    except OSError:
        return []


# ------------------------------------------------------------------------------------------------- icon probe ---
PROBE = r"""
import sys
import gi
module = None
for name in ("AyatanaAppIndicator3", "AppIndicator3"):
    try:
        gi.require_version(name, "0.1")
        module = __import__("gi.repository." + name, fromlist=[name])
        break
    except (ImportError, ValueError):
        pass
gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk
icon, folder = sys.argv[1], sys.argv[2]
category = module.IndicatorCategory.APPLICATION_STATUS
if folder:
    indicator = module.Indicator.new_with_path("pi-agent-icon-probe", icon, category, folder)
else:
    indicator = module.Indicator.new("pi-agent-icon-probe", icon, category)
indicator.set_status(module.IndicatorStatus.ACTIVE)
menu = Gtk.Menu()
item = Gtk.MenuItem(label="probe")
menu.append(item)
item.show()
indicator.set_menu(menu)
GLib.timeout_add_seconds(30, Gtk.main_quit)
Gtk.main()
"""


def icon_probe():
    """Which icon forms this panel draws (a record, not a check): the tray's SVG and a PNG of it, each by name in an
    IconThemePath folder and by absolute path, shown by a throwaway indicator one after the other."""
    folder = os.path.join(WORK, "icon-probe")
    os.makedirs(folder, exist_ok=True)
    # The applications-menu icon (SVG) and the tray's own icon (PNG), under names of their own.
    shutil.copy(os.path.join(PA, "share", "pi-agent", "pi-agent.svg"), os.path.join(folder, "probe-svg.svg"))
    shutil.copy(os.path.join(PA, "share", "pi-agent", "pi-agent-tray.png"), os.path.join(folder, "probe-png.png"))
    results = []
    for label, icon, path in (("tray-icon-by-name", "pi-agent-tray", os.path.join(PA, "share", "pi-agent")),
                              ("svg-by-name", "probe-svg", folder), ("png-by-name", "probe-png", folder),
                              ("svg-by-path", os.path.join(folder, "probe-svg.svg"), ""),
                              ("png-by-path", os.path.join(folder, "probe-png.png"), "")):
        process = subprocess.Popen(["/usr/bin/python3", "-I", "-c", PROBE, icon, path], stdout=subprocess.DEVNULL,
                                   stderr=subprocess.STDOUT)
        time.sleep(4)
        geo = panel_geometry() or (0, 0, 1280, 32)
        x, y, w, h = geo
        shot = screenshot("probe-%s.png" % label, "%dx%d+%d+%d" % (min(w, 1280), h + 8, x, y))
        share = dark_pixels(shot, "%dx%d+0+0" % (h + 8, h)) if shot else -1
        process.terminate()
        try:
            process.wait(10)
        except subprocess.TimeoutExpired:
            process.kill()
        results.append({"form": label, "darkShare": share, "drawn": share > 0.1})
        log("icon probe: %s drawn=%s (%.2f)" % (label, share > 0.1, share))
        time.sleep(1.5)
    REPORT["iconProbe"] = results
    save()


# ------------------------------------------------------------------------------------------------------- phases ---
def phase_selftest():
    log("== 1. --selftest against the install (Pi Web over 127.0.0.1, the network side by curl)")
    out = os.path.join(EVID, "selftest.json")
    hs = os.path.join(WORK, "handshake")
    os.makedirs(hs, exist_ok=True)
    pw_file = os.path.join(WORK, "selftest-password")
    password = "tray-selftest-%d" % os.getpid()
    write_private(pw_file, password + "\n")
    env = dict(os.environ, PI_AGENT_TRAY_LANG="en", PI_AGENT_TRAY_DATA=os.path.join(WORK, "selftest-data"),
               PI_AGENT_TRAY_TEST_PORT="30155", PI_AGENT_TRAY_TEST_PASSWORD_FILE=pw_file, PI_AGENT_TRAY_TEST_HTTP="1",
               PI_AGENT_TRAY_TEST_HANDSHAKE=hs)
    if UPDATE_JSON and os.path.getsize(UPDATE_JSON) > 0:
        env["PI_AGENT_UPDATE_URL"] = "file://" + UPDATE_JSON
    stop = threading.Event()

    def watcher():
        handled = set()
        while not stop.is_set():
            for name in ("remote-on", "remote-off"):
                ready = os.path.join(hs, name + ".ready")
                if name in handled or not os.path.exists(ready):
                    continue
                handled.add(name)
                port = json.load(open(ready)).get("port")
                ok, detail = network_side(port, password, name == "remote-on")
                with open(os.path.join(hs, name + ".done.tmp"), "w") as handle:
                    json.dump({"ok": ok, "detail": detail}, handle)
                os.replace(os.path.join(hs, name + ".done.tmp"), os.path.join(hs, name + ".done"))
                log("network side, %s: ok=%s %s" % (name, ok, detail))
            time.sleep(0.3)
    thread = threading.Thread(target=watcher, daemon=True)
    thread.start()
    with open(os.path.join(EVID, "selftest.log"), "w", encoding="utf-8") as handle:
        done = subprocess.run([TRAY, "--selftest", out], env=env, stdout=handle, stderr=subprocess.STDOUT, timeout=1500)
    stop.set()
    report = json.load(open(out)) if os.path.exists(out) else {"ok": False, "checks": []}
    failed = [c["check"] for c in report.get("checks", []) if not c["ok"]]
    REPORT["selftest"] = {"exit": done.returncode, "ok": report.get("ok"), "checks": len(report.get("checks", [])),
                          "failed": failed, "indicator": report.get("indicator"), "menuOpenMs": report.get("menuOpenMs")}
    check("--selftest: %d checks, every one passes (exit %d)" % (len(report.get("checks", [])), done.returncode),
          done.returncode == 0 and report.get("ok") is True and not failed, failed)
    text = open(out).read() + open(os.path.join(EVID, "selftest.log")).read()
    check("...the password is in no report or log", password not in text)
    check("...Pi Web still answers after the self-test quit the tray", answers(kit_port() or "30155"), kit_port())


def phase_menu():
    log("== 2. the indicator, read and clicked through com.canonical.dbusmenu")
    t = Tray("en")
    try:
        check("the tray's StatusNotifierItem is registered with the panel and its menu read", t.ready(90),
              t.item.found_by)
        if not t.item.menu:
            return t
        REPORT["item"] = t.item.props()
        check("...Id pi-agent-tray, category ApplicationStatus, status Active, our icon in the install's icon folder, "
              "no attention icon", REPORT["item"]["Id"] == "pi-agent-tray"
              and REPORT["item"]["Category"] == "ApplicationStatus" and REPORT["item"]["Status"] == "Active"
              and REPORT["item"]["IconName"] == "pi-agent-tray" and not REPORT["item"]["AttentionIconName"]
              and REPORT["item"]["IconThemePath"] == os.path.join(PA, "share", "pi-agent"), REPORT["item"])
        layout = t.item.layout()
        REPORT["layoutInitial"] = layout
        labels = [i["label"] for i in layout if i["type"] != "separator" and i["visible"]]
        port = kit_port()
        want = [EN("status.running", port), EN("menu.open"), EN("menu.restart"), EN("menu.showLog"),
                switch(EN, "remote.menu", False), EN("port.menu", port), switch(EN, "login.menu", False),
                EN("menu.version", t.state()["state"]["version"]),
                EN("update.checkMenu"), EN("menu.quit")]
        check("the menu over D-Bus, in order: %s" % " | ".join(want), labels == want, labels)
        checks = {i["label"]: i for i in layout}
        r_off, l_off = switch(EN, "remote.menu", False), switch(EN, "login.menu", False)
        check("...two switches, both off, saying so in words (\"...: Off\") and as checkmarks: access from other devices "
              "and the tray at login",
              checks.get(r_off, {}).get("toggle") == "checkmark" and not checks[r_off]["checked"]
              and checks.get(l_off, {}).get("toggle") == "checkmark" and not checks[l_off]["checked"],
              [checks.get(r_off), checks.get(l_off)])
        check("...the status line cannot be clicked", checks.get(labels[0], {}).get("enabled") is False)

        menu_shots("en", EN)

        before = len(browser_lines())
        t.click("open")
        opened = wait_for(lambda: len(browser_lines()) > before and browser_lines()[-1], 30)
        check("Open Pi Web: pi-agent open, the default browser gets http://127.0.0.1:%s" % port,
              bool(opened) and ("http://127.0.0.1:%s" % port) in opened, opened)
        time.sleep(8)
        screenshot("after-open-pi-web.png")

        new_port = "30156" if port != "30156" else "30157"
        t.answer(port=new_port)
        before = len(browser_lines())
        t.click("port")
        t.idle()
        wait_for(lambda: answers(new_port), 60)
        check("Port…: pi-agent port %s --restart; pi-agent url says so; Pi Web answers there and no longer on %s"
              % (new_port, port), kit_port() == new_port and answers(new_port) and not answers(port),
              [kit_port(), answers(new_port), answers(port)])
        check("...the menu shows the new port", wait_for(lambda: t.dbus_label("port") == EN("port.menu", new_port), 30),
              t.dbus_label("port"))
        check("...and the page opens at the new address",
              wait_for(lambda: any(("127.0.0.1:%s" % new_port) in l for l in browser_lines()[before:]), 30),
              browser_lines()[before:])
        port = new_port

        pid = main_pid()
        t.click("restart")
        saw_busy = wait_for(lambda: t.status() == EN("status.working") and t.dbus_item("port") is not None
                            and not t.dbus_item("port")["enabled"], 10, step=0.1)
        check("Restart Pi Web…: while it runs the status says Working… and the changing items are greyed out",
              bool(saw_busy), [t.status(), t.dbus_item("port")])
        t.idle()
        wait_for(lambda: answers(port), 90)
        check("...pi-agent restart: a new Pi Web process answers", main_pid() not in ("", "0", pid) and answers(port),
              [pid, main_pid()])

        # The first time on an install without a password: the tray asks for one (typed twice) before it turns access on.
        try:
            os.remove(os.path.join(PA, "remote-access-password"))
        except FileNotFoundError:
            pass
        password = "tray-dbus-pass-%d" % os.getpid()
        t.answer(password=password)
        count = len(dialogs())
        t.click("remote")
        t.idle()
        wait_for(lambda: answers(port) and tray.listening_everywhere(port), 90)
        rc, out = pa("remote", "status")
        check("Allow Access from Other Devices on: pi-agent remote password --stdin, remote on --restart; the "
              "setting is on and Pi Web listens on every interface",
              "ON in the settings" in out and tray.listening_everywhere(port), out[-600:])
        asked = [d for d in dialogs()[count:] if d["dialog"] == "password"]
        check("...the password was asked for (typed twice) because the install had none", bool(asked)
              and asked[0].get("answer", "").startswith("(%d characters" % len(password)), asked)
        ok, detail = network_side(port, password, True)
        check("...from the network side: / 307 to /login, /api/home 401, 200 with the password", ok, detail)
        wait_for(lambda: t.dbus_item("password") is not None, 30)
        layout = t.item.layout()
        REPORT["layoutRemoteOn"] = layout
        copies = [i for i in layout if i["label"].startswith("Copy http://")]
        want_copies = [EN("remote.copy", "http://%s:%s" % (a, port)) for a in tray.addresses()]
        check("...the menu: the switch on (\"Allow Access from Other Devices: On\", checked), a Copy line per network "
              "address, Change Password…",
              wait_for(lambda: [i for i in t.item.layout() if i["label"] == switch(EN, "remote.menu", True)][0]["checked"],
                       20)
              and [i["label"] for i in copies] == want_copies and bool(copies), [i["label"] for i in copies])
        menu_shots("en-remote-on", EN)
        if copies:
            url = copies[0]["label"][len("Copy "):]
            t.click("copy:" + url)
            got = wait_for(lambda: (lambda r: r[1].strip() if r[0] == 0 else None)(
                sh("xclip", "-o", "-selection", "clipboard", timeout=10)), 15)
            check("Copy http://ADDRESS:PORT puts the address on the clipboard", got == url, got)
        password2 = password + "-2"
        t.answer(password=password2)
        pid = main_pid()
        t.click("password")
        t.idle()
        wait_for(lambda: answers(port), 90)
        new_ok, new_detail = network_side(port, password2, True)
        old = [http_code("http://%s:%s/api/home" % (ip, port), password).split()[0] for ip in lan_ips()]
        # The old one: 401, or 429 once Pi Web throttles the failed logins of that address.
        check("Change Password…: remote password --stdin, restart; the new password is taken, the old one refused",
              new_ok and old and all(c in ("401", "429") for c in old) and main_pid() != pid, [new_detail, old])
        t.click("remote")
        t.idle()
        wait_for(lambda: answers(port) and not tray.listening_everywhere(port), 90)
        rc, out = pa("remote", "status")
        ok, detail = network_side(port, None, False)
        check("Allow Access off: pi-agent remote off --restart; the setting is off, Pi Web on 127.0.0.1 only, "
              "nothing answers from the network side", "access from other devices: off" in out and ok
              and answers(port), [out[-300:], detail])
        check("...the switch is off again and the Copy lines are gone",
              wait_for(lambda: not [i for i in t.item.layout() if i["label"] == switch(EN, "remote.menu", False)][0][
                  "checked"]
                       and not any(i["label"].startswith("Copy ") for i in t.item.layout()), 20))

        autostart = os.path.join(os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config")), "autostart",
                                 "pi-agent-tray.desktop")
        t.click("login")
        made = wait_for(lambda: os.path.exists(autostart), 20)
        text = open(autostart).read() if made else ""
        rc, validate = sh("desktop-file-validate", autostart) if made else (1, "")
        check("Start Tray at Login on: pi-agent tray login on writes the autostart entry (Exec pi-agent-tray --login, "
              "this install's), desktop-file-validate accepts it",
              made and ("Exec=%s --login" % TRAY) in text.splitlines() and ("X-Pi-Agent-Home=" + PA) in text.splitlines()
              and rc == 0 and not validate.strip(), [text, validate])
        check("...and the menu shows it: \"Start Tray at Login: On\", checked",
              wait_for(lambda: [i for i in t.item.layout() if i["label"] == switch(EN, "login.menu", True)][0]["checked"],
                       20))
        shutil.copy(autostart, os.path.join(EVID, "autostart-pi-agent-tray.desktop")) if made else None
        t.click("login")
        check("Start Tray at Login off: the entry is removed, the menu shows it unchecked",
              wait_for(lambda: not os.path.exists(autostart), 20)
              and wait_for(lambda: not [i for i in t.item.layout() if i["label"] == switch(EN, "login.menu", False)][0][
                  "checked"], 20))

        count = len(dialogs())
        t.click("update")
        t.idle(90)
        new = wait_for(lambda: dialogs()[count:], 30) or []
        REPORT["updateDialogs"] = new
        check("Check for Updates…: pi-agent update-check --json, then it says whether a newer release exists "
              "(nothing downloaded)", any(d["dialog"] in ("notice", "choose") and ("Pi Agent" in d["title"]) for d in new),
              new)

        t.click("log")
        copy = os.path.join(t.data, "pi-web.log")
        made = wait_for(lambda: os.path.exists(copy) and os.path.getsize(copy) > 100, 30)
        check("Show Pi Web Log: the journal of pi-web copied to the tray's folder (0600) and opened",
              made and oct(os.stat(copy).st_mode & 0o777) == "0o600", copy)
        if made:
            with open(copy, encoding="utf-8", errors="replace") as source, \
                    open(os.path.join(EVID, "show-log-copy.txt"), "w", encoding="utf-8") as dest:
                dest.write(tray.redacted("".join(source.readlines()[:60])))

        before = len(browser_lines())
        t.click("version")
        check("Pi Agent VERSION opens the kit's releases page",
              wait_for(lambda: any(tray.RELEASES_URL in l for l in browser_lines()[before:]), 30), browser_lines()[before:])

        t.answer(port="30141")
        t.click("port")
        t.idle()
        wait_for(lambda: answers("30141"), 90)
        check("Port… back to 30141", kit_port() == "30141" and answers("30141"), kit_port())
        port = "30141"

        log("== 4. a stop made in a terminal, seen by the tray's status read; Start from the menu")
        rc, out = pa("stop")
        began = time.monotonic()
        seen = wait_for(lambda: t.dbus_label("status") == EN("status.stopped"), 45)
        check("pi-agent stop in a terminal: within the 30 s status read the menu says Pi Web is stopped (%.0f s)"
              % (time.monotonic() - began), bool(seen), t.dbus_label("status"))
        check("...and offers Start Pi Web", wait_for(lambda: t.dbus_label("restart") == EN("menu.start"), 10),
              t.dbus_label("restart"))
        t.click("restart")
        t.idle()
        check("Start Pi Web: pi-agent start, Pi Web answers again", wait_for(lambda: answers(port), 90)
              and wait_for(lambda: t.dbus_label("status") == EN("status.running", port), 30), t.dbus_label("status"))

        second = subprocess.run([TRAY], env=dict(os.environ, PI_AGENT_TRAY_DATA=os.path.join(WORK, "second")),
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
        check("a second tray opens Pi Web and leaves (exit 0); the first keeps running",
              second.returncode == 0 and t.process.poll() is None and "already running" in second.stdout.decode(),
              second.stdout.decode()[-300:])

        code = t.quit_by_menu()
        check("Quit Pi Agent Tray: the tray ends (exit 0)", code == 0, code)
        rc, active = sh("systemctl", "--user", "is-active", "pi-web.service")
        check("...and Pi Web keeps running: systemd active, it answers on %s" % port,
              active.strip() == "active" and answers(port), active.strip())
    finally:
        t.stop()
    return t


def phase_chinese():
    log("== 3. Traditional Chinese")
    t = Tray("zh-Hant")
    try:
        check("the tray in Traditional Chinese (PI_AGENT_TRAY_LANG=zh-Hant) is registered", t.ready(90), t.item.found_by)
        if not t.item.menu:
            return
        port = kit_port()
        labels = [i["label"] for i in t.item.layout() if i["type"] != "separator" and i["visible"]]
        REPORT["layoutZh"] = labels
        want = [ZH("status.running", port), ZH("menu.open"), ZH("menu.restart"), ZH("menu.showLog"),
                switch(ZH, "remote.menu", False), ZH("port.menu", port), switch(ZH, "login.menu", False),
                ZH("menu.version", t.state()["state"]["version"]),
                ZH("update.checkMenu"), ZH("menu.quit")]
        check("the menu over D-Bus in Chinese: %s" % " | ".join(want), labels == want, labels)
        menu_shots("zh-Hant", ZH)
        code = t.quit_by_menu()
        check("結束 Pi Agent 托盤: the tray ends, Pi Web keeps answering", code == 0 and answers(port), code)
    finally:
        t.stop()


def main():
    REPORT["started"] = time.strftime("%Y-%m-%dT%H:%M:%S")
    rc, out = sh(TRAY, "--check")
    check("pi-agent-tray --check: GTK 3 and the AppIndicator library", rc == 0, out.strip())
    REPORT["check"] = out.strip()
    try:
        icon_probe()
    except Exception as error:
        log("icon probe failed: %r" % (error,))
    try:
        phase_selftest()
    except Exception as error:
        check("phase 1 ran to the end", False, repr(error))
    try:
        phase_menu()
    except Exception as error:
        check("phases 2 and 4 ran to the end", False, repr(error))
    try:
        phase_chinese()
    except Exception as error:
        check("phase 3 ran to the end", False, repr(error))
    failed = [c["check"] for c in CHECKS if not c["ok"]]
    REPORT["ok"] = not failed
    REPORT["failed"] = failed
    save()
    log("tray live: %d checks, %d failed" % (len(CHECKS), len(failed)))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
