#!/usr/bin/python3 -I
"""The Ubuntu tray in GNOME Shell as Ubuntu Desktop runs it (job "GNOME live on ubuntu-24.04" of
.github/workflows/ubuntu-tray.yml; docs/DESKTOP-CONTROLS.md "Ubuntu tray", docs/TESTING.md 0.2.28 part 3).

GNOME Shell 46 in the Ubuntu session (gnome-session --session=ubuntu under systemd --user, the ubuntu-appindicators
extension) on Xvfb, as a normal user without sudo, starting from Ubuntu Desktop's own packages, that is WITHOUT
gir1.2-ayatanaappindicator3-0.1 (the desktop images do not install it):

  1. install.sh from a terminal of the session: it must print the one-line apt command for the missing package;
  2. Pi Agent Tray started from Activities: the dialog with that command and Install Packages…, which runs
     `pi-agent tray deps` (pkexec + apt-get; in CI a polkit rule answers yes for this user and /usr/bin/apt-get only, in
     place of a person typing the password into GNOME's dialog), after which the tray starts by itself;
  3. the real panel icon and the menu GNOME Shell draws, clicked with the mouse (items found by OCR), the GTK dialogs
     answered with the keyboard, every effect checked outside the tray (systemctl, ss, curl, the clipboard, the autostart
     entry); the two switches read back in words ("...: On" / "...: Off": GNOME draws no check marks);
  4. log out and in: the tray comes back by itself (XDG autostart) and Pi Web keeps running; Quit leaves Pi Web running;
     the menu in Traditional Chinese.

Writes EVID/live.json (checks, screenshots with captions, notes) and EVID/shots/*.png; exits 1 when a check failed.
Environment: EVID, KIT (a checkout to install), NODE_BIN, UPDATE_URL_FILE (GitHub's answer for update-check, optional).
Started from the GNOME live test of the independent tester of PR 47 (wf r34), made a permanent job.
"""
import difflib
import json
import os
import re
import signal
import subprocess
import sys
import time

from PIL import Image, ImageChops, ImageOps

EV = os.environ["EVID"]
KIT = os.environ["KIT"]
NODE = os.environ["NODE_BIN"]
UPDATE_URL = os.environ.get("UPDATE_URL_FILE", "")
HOME = os.path.expanduser("~")
USER = os.environ.get("USER", "tester")
H = os.path.join(HOME, ".local/share/pi-agent")
PIA = os.path.join(H, "bin/pi-agent")
UID = os.getuid()
RUN = "/run/user/%d" % UID
DISP = ":99"
SHOTS = os.path.join(EV, "shots")
os.makedirs(SHOTS, exist_ok=True)
AUTOSTART = os.path.join(HOME, ".config/autostart/pi-agent-tray.desktop")
STATE = os.path.join(HOME, ".cache/pi-agent-tray/state.json")
PW_FILE = os.path.join(HOME, ".tray-live-pw")
PACKAGE = "gir1.2-ayatanaappindicator3-0.1"
VERSION = open(os.path.join(KIT, "VERSION")).read().strip()

checks, shots, notes = [], [], []
MODE = {"session": None, "icon": None}
procs = {}

BASE = {"HOME": HOME, "USER": USER, "LOGNAME": USER, "SHELL": "/bin/bash",
        "PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
        "XDG_RUNTIME_DIR": RUN, "DBUS_SESSION_BUS_ADDRESS": "unix:path=%s/bus" % RUN, "LANG": "en_US.UTF-8"}
SESS = dict(BASE, DISPLAY=DISP, XDG_SESSION_TYPE="x11", XDG_CURRENT_DESKTOP="ubuntu:GNOME", XDG_SESSION_DESKTOP="ubuntu",
            DESKTOP_SESSION="ubuntu", GNOME_SHELL_SESSION_MODE="ubuntu", XDG_MENU_PREFIX="gnome-",
            XDG_DATA_DIRS="/usr/share/ubuntu:/usr/local/share:/usr/share",
            XDG_CONFIG_DIRS="/etc/xdg/xdg-ubuntu:/etc/xdg")
if UPDATE_URL:
    SESS["PI_AGENT_UPDATE_URL"] = "file://" + UPDATE_URL


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def save():
    with open(os.path.join(EV, "live.json"), "w", encoding="utf-8") as f:
        json.dump({"checks": checks, "shots": shots, "notes": notes, "mode": MODE}, f, indent=1, ensure_ascii=False)


def check(name, ok, detail=""):
    checks.append({"check": name, "ok": bool(ok), "detail": str(detail)[:3000]})
    log("CHECK", "PASS" if ok else "FAIL", name, "|", str(detail)[:300].replace("\n", " / "))
    save()
    return ok


def note(text):
    notes.append(text)
    log("NOTE", text)
    save()


def sh(cmd, env=None, timeout=120, inp=None):
    try:
        p = subprocess.run(cmd, shell=isinstance(cmd, str), env=env or SESS, capture_output=True, text=True,
                           timeout=timeout, input=inp)
        return p.returncode, (p.stdout or "") + (p.stderr or "")
    except subprocess.TimeoutExpired as e:
        return 124, "timeout: %s" % e


def wait(fn, timeout, step=1.0):
    end = time.time() + timeout
    while time.time() < end:
        try:
            v = fn()
            if v:
                return v
        except Exception:
            pass
        time.sleep(step)
    return None


# ---------------------------------------------------------------- observations from outside the tray ---
def http_code(port):
    rc, out = sh(["curl", "-s", "-o", "/dev/null", "-m", "4", "-w", "%{http_code}", "http://127.0.0.1:%s/" % port], env=BASE)
    return out.strip()


def answers(port):
    c = http_code(port)
    return c not in ("", "000")


def main_pid():
    rc, out = sh(["systemctl", "--user", "show", "-p", "MainPID", "--value", "pi-web.service"], env=BASE)
    return out.strip()


def listening(port):
    rc, out = sh(["ss", "-Hltn"], env=BASE)
    locs = [l.split()[3] for l in out.splitlines() if len(l.split()) >= 4 and l.split()[3].endswith(":%s" % port)]
    return locs


def remote_file():
    try:
        return open(os.path.join(H, "remote-access")).readline().strip()
    except OSError:
        return ""


def tray_pids():
    rc, out = sh(["pgrep", "-u", str(UID), "-f", "bin/pi-agent-tray"], env=BASE)
    return [p for p in out.split() if p.isdigit()]


def tray_cmdlines():
    res = []
    for p in tray_pids():
        try:
            res.append(open("/proc/%s/cmdline" % p).read().replace("\0", " ").strip())
        except OSError:
            pass
    return res


def tray_state():
    try:
        return json.load(open(STATE))
    except Exception:
        return {}


def not_busy(timeout=240):
    return wait(lambda: (lambda s: s and not s.get("busy") and not s.get("checking"))(tray_state()), timeout)


def sni_items():
    rc, out = sh(["gdbus", "call", "--session", "--dest", "org.kde.StatusNotifierWatcher", "--object-path",
                  "/StatusNotifierWatcher", "--method", "org.freedesktop.DBus.Properties.Get",
                  "org.kde.StatusNotifierWatcher", "RegisteredStatusNotifierItems"], timeout=10)
    if rc != 0:
        return None
    return re.findall(r"'([^']+)'", out)


def dbusmenu_dump(tag):
    """The tray's menu as GNOME Shell reads it (com.canonical.dbusmenu GetLayout), for the check marks."""
    items = sni_items() or []
    out = []
    for it in items:
        bus, _, path = it.partition("@")
        if not path:
            path = "/StatusNotifierItem"
        rc, menu = sh(["gdbus", "call", "--session", "--dest", bus, "--object-path", path, "--method",
                       "org.freedesktop.DBus.Properties.Get", "org.kde.StatusNotifierItem", "Menu"], timeout=10)
        m = re.search(r"objectpath '([^']+)'", menu)
        if not m:
            out.append("%s: no Menu (%s)" % (it, menu.strip()))
            continue
        rc, layout = sh(["gdbus", "call", "--session", "--dest", bus, "--object-path", m.group(1), "--method",
                         "com.canonical.dbusmenu.GetLayout", "--", "0", "-1", "[]"], timeout=10)
        out.append("%s %s:\n%s" % (it, m.group(1), layout.strip()))
    text = "\n".join(out)
    with open(os.path.join(EV, "dbusmenu-%s.txt" % tag), "w") as f:
        f.write(text)
    return text


def toggles(layout):
    """label -> (toggle-type, toggle-state) from a GetLayout answer."""
    res = {}
    for m in re.finditer(r"\{([^{}]*'label': <'([^']*)'>[^{}]*)\}", layout):
        body, label = m.group(1), m.group(2)
        tt = re.search(r"'toggle-type': <'([^']*)'>", body)
        ts = re.search(r"'toggle-state': <(-?\d+)>", body)
        res[label.replace("_", "")] = (tt.group(1) if tt else None, int(ts.group(1)) if ts else 0)
    return res


def zoom(name, caption, box):
    img = grab().crop(box)
    img = img.resize((img.width * 2, img.height * 2), Image.LANCZOS)
    fname = "%02d-%s.png" % (len(shots) + 1, name)
    img.save(os.path.join(SHOTS, fname))
    shots.append({"file": fname, "caption": caption})
    save()


def switch_words(tag, prefix, want_on, lang="eng", words=("On", "Off")):
    """A switch says its state in words, since GNOME Shell draws no check mark: the label the tray exports over dbusmenu
    ("PREFIX: On" / "PREFIX: Off", still a checkmark item with that state) and the text GNOME Shell draws (OCR)."""
    lay = dbusmenu_dump(tag)
    want_label = "%s: %s" % (prefix, words[0] if want_on else words[1])
    t = toggles(lay).get(want_label)
    check("dbusmenu (%s): '%s', a checkmark item with state %d" % (tag, want_label, int(want_on)),
          t is not None and t[0] == "checkmark" and t[1] == int(want_on), [k for k in toggles(lay) if k.startswith(prefix)])
    img, lines = open_menu()
    if img is None:
        check("menu opened to read '%s'" % prefix, False, "no menu found by OCR")
        return
    item = match(lines, prefix)
    text = item["text"] if item else ""
    n = norm(text)
    ok = bool(item) and (n.endswith("on") and not n.endswith("ff") if want_on else n.endswith("ff"))
    if item:
        b = item["box"]
        z = img.crop((max(0, int(b[0]) - 40), int(b[1]) - 12, min(1280, int(b[2]) + 40), int(b[3]) + 12))
        fname = "%02d-switch-%s.png" % (len(shots) + 1, tag)
        z.resize((z.width * 3, z.height * 3), Image.LANCZOS).save(os.path.join(SHOTS, fname))
        shots.append({"file": fname, "caption": "Zoom: '%s' as GNOME Shell draws it (%s)" % (want_label, tag)})
    check("GNOME Shell shows '%s' in the menu (OCR: %r)" % (want_label, text), ok, text)
    key("Escape")
    time.sleep(1)


def watcher_up():
    return sni_items() is not None


# ---------------------------------------------------------------- the screen ---
def grab():
    path = os.path.join(EV, "work-grab.png")
    rc, out = sh(["import", "-display", DISP, "-window", "root", path], timeout=30)
    if rc != 0:
        raise RuntimeError("import: " + out)
    return Image.open(path).convert("RGB")


def shot(name, caption, crop=None):
    img = grab()
    if crop:
        img = img.crop(crop)
    fname = "%02d-%s.png" % (len(shots) + 1, name)
    img.save(os.path.join(SHOTS, fname))
    shots.append({"file": fname, "caption": caption})
    save()
    return fname


def xdo(*args, timeout=20):
    return sh(["xdotool"] + [str(a) for a in args], timeout=timeout)


def key(*keys):
    for k in keys:
        xdo("key", "--clearmodifiers", k)
        time.sleep(0.3)


def type_text(text):
    # through stdin: no password on a command line
    sh(["xdotool", "type", "--delay", "60", "--file", "-"], inp=text, timeout=60)


def norm(s):
    return re.sub(r"[^0-9a-z\u4e00-\u9fff]", "", s.lower())


def ocr_lines(img, box, lang="eng"):
    first = _ocr(img, box, lang, None)
    second = _ocr(img, box, lang, 215) + _ocr(img, box, lang, 240)
    for l in second:
        cy = (l["box"][1] + l["box"][3]) / 2
        if not any(o["box"][1] - 3 <= cy <= o["box"][3] + 3 for o in first):
            first.append(l)
    first.sort(key=lambda l: (l["box"][1], l["box"][0]))
    return first


def _ocr(img, box, lang, threshold):
    x0, y0, x1, y1 = box
    crop = img.crop(box).convert("L")
    if sum(crop.getdata()) / max(1, crop.size[0] * crop.size[1]) < 128:
        crop = ImageOps.invert(crop)
    crop = ImageOps.autocontrast(crop)
    if threshold:
        crop = crop.point(lambda v: 0 if v < threshold else 255)
    crop = crop.resize((crop.size[0] * 3, crop.size[1] * 3), Image.LANCZOS)
    tmp = os.path.join(EV, "work-ocr.png")
    crop.save(tmp)
    rc, out = sh(["tesseract", tmp, "-", "--psm", "11", "-l", lang, "tsv"], timeout=60)
    groups = {}
    for line in out.splitlines()[1:]:
        f = line.split("\t")
        if len(f) < 12 or f[0] != "5" or not f[11].strip():
            continue
        try:
            conf = float(f[10])
        except ValueError:
            continue
        if conf < 10:
            continue
        k = (f[2], f[3], f[4])
        L, T, W, Hh = (int(v) / 3.0 for v in f[6:10])
        groups.setdefault(k, []).append((L + x0, T + y0, L + W + x0, T + Hh + y0, f[11]))
    lines = []
    for ws in groups.values():
        ws.sort()
        lines.append({"text": " ".join(w[4] for w in ws), "box": (min(w[0] for w in ws), min(w[1] for w in ws),
                                                                   max(w[2] for w in ws), max(w[3] for w in ws))})
    lines.sort(key=lambda l: (l["box"][1], l["box"][0]))
    return lines


def match(lines, target, exclude=()):
    t = norm(target)
    best, score = None, 0.0
    for l in lines:
        n = norm(l["text"])
        if not n or any(norm(e) in n for e in exclude):
            continue
        if t in n:
            s = 1.0
        else:
            s = difflib.SequenceMatcher(None, t, n[:len(t) + 2]).ratio()
        if s > score:
            best, score = l, s
    return best if score >= 0.78 else None


# ---------------------------------------------------------------- the session ---
def start_x():
    if os.path.exists("/tmp/.X11-unix/X99"):
        return
    procs["x"] = subprocess.Popen(["Xvfb", DISP, "-screen", "0", "1280x800x24", "+extension", "GLX", "+extension",
                                   "RANDR", "-nolisten", "tcp"], stdout=open(os.path.join(EV, "xvfb.log"), "a"),
                                  stderr=subprocess.STDOUT, start_new_session=True)
    wait(lambda: os.path.exists("/tmp/.X11-unix/X99"), 20, 0.2)
    time.sleep(1)


def start_session(tag):
    start_x()
    lf = open(os.path.join(EV, "session-%s.log" % tag), "w")
    # The runner's own XDG_CONFIG_HOME is removed from /etc/environment by the workflow; a real desktop has none.
    for mode, argv in (("gnome-session --session=ubuntu (systemd --user)", ["gnome-session", "--session=ubuntu"]),
                       ("gnome-session --builtin --session=ubuntu", ["gnome-session", "--builtin", "--session=ubuntu"])):
        if MODE["session"] not in (None, mode):
            continue
        if MODE["session"] is None:
            MODE["trying"] = mode
        sh(["systemctl", "--user", "import-environment", "DISPLAY", "XDG_SESSION_TYPE", "XDG_CURRENT_DESKTOP",
            "XDG_SESSION_DESKTOP", "DESKTOP_SESSION", "GNOME_SHELL_SESSION_MODE", "XDG_DATA_DIRS", "XDG_CONFIG_DIRS",
            "XDG_MENU_PREFIX"] + (["PI_AGENT_UPDATE_URL"] if UPDATE_URL else []))
        lf.write("=== %s\n" % mode)
        lf.flush()
        procs["gs"] = subprocess.Popen(argv, env=SESS, stdout=lf, stderr=subprocess.STDOUT, start_new_session=True)
        ok = wait(lambda: watcher_up() and sh(["pgrep", "-u", str(UID), "-x", "gnome-shell"], env=BASE)[0] == 0, 100, 2)
        if ok:
            MODE["session"] = mode
            break
        if MODE["session"] is None:
            note("%s did not bring up GNOME Shell with a StatusNotifierWatcher in 100 s" % mode)
            MODE["session"] = mode
            stop_session(tag, quiet=True)
            MODE["session"] = None
            start_x()
        else:
            check("session %s came up" % tag, False, "%s did not come up again" % mode)
            break
    if MODE["session"] is None:
        note("falling back to gnome-shell --x11 --mode=ubuntu + dex (XDG autostart run by dex)")
        MODE["session"] = "gnome-shell --x11 --mode=ubuntu + dex"
    if MODE["session"] == "gnome-shell --x11 --mode=ubuntu + dex":
        procs["gs"] = subprocess.Popen(["gnome-shell", "--x11", "--mode=ubuntu"], env=SESS, stdout=lf,
                                       stderr=subprocess.STDOUT, start_new_session=True)
        ok = wait(watcher_up, 90, 2)
        if ok:
            rc, out = sh(["dex", "-a", "-e", "GNOME", "-v"], timeout=30)
            with open(os.path.join(EV, "dex-%s.log" % tag), "w") as f:
                f.write(out)
    up = watcher_up()
    check("session %s: GNOME Shell up with a StatusNotifierWatcher (%s)" % (tag, MODE["session"]), up,
          sh(["pgrep", "-a", "-u", str(UID), "gnome"], env=BASE)[1][:800])
    time.sleep(8)
    key("Escape")  # leave the overview GNOME opens at login
    time.sleep(2)
    return up


def stop_session(tag, quiet=False):
    if MODE["session"] and MODE["session"].startswith("gnome-session"):
        sh(["gnome-session-quit", "--logout", "--no-prompt"], timeout=20)
    if MODE["session"] and "systemd" in MODE["session"]:
        time.sleep(5)
        sh(["systemctl", "--user", "stop", "gnome-session-x11@ubuntu.target", "gnome-session.target",
            "org.gnome.Shell@x11.service"], env=BASE, timeout=60)
        sh(["systemctl", "--user", "reset-failed"], env=BASE)
    gs = procs.get("gs")
    if gs:
        try:
            gs.wait(30)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(gs.pid, signal.SIGTERM)
                gs.wait(15)
            except Exception:
                pass
    # the display goes away with the session, as at a real log out: every client of it ends
    x = procs.get("x")
    if x:
        try:
            os.killpg(x.pid, signal.SIGTERM)
            x.wait(15)
        except Exception:
            pass
    sh(["pkill", "-u", str(UID), "-x", "gnome-shell"], env=BASE)
    wait(lambda: not os.path.exists("/tmp/.X11-unix/X99"), 15, 0.5)
    time.sleep(3)


# ---------------------------------------------------------------- the tray in the panel ---
PANEL_H = 34


# The top bar right of the clock, where GNOME Shell adds the indicator (x from 720 to the screen's edge, 1280).
ICON_AREA = (720, 0, 1280, PANEL_H)
ICON_BASE = {}


def icon_boxes(changed, x_off=0, gap=3, ratio=3.0):
    """The areas of the top bar that changed, as icon-sized boxes, the rightmost first.

    CHANGED holds the (x, y) of the changed pixels, X_OFF is added to every x. Changed columns closer than GAP empty
    columns form one area. GNOME adds the indicator next to the system menu, so the new icon is the rightmost area; the
    other changes (the clock's minute, the notification dot next to it after Install Packages...) lie further left. An
    area wider than RATIO times its height is no icon: it is cut to the icon-sized part at its right end. One bounding
    box of every changed pixel, as before 0.2.29, spanned from the dot to the icon (720, 11, 1229, 21) and the click in
    its middle (x 974) missed the icon, three runs in a row on PR 48 (then 'no menu found' and 25 failed checks)."""
    cols = {}
    for x, y in changed:
        lo, hi = cols.get(x, (y, y))
        cols[x] = (min(lo, y), max(hi, y))
    areas, cur = [], []
    for x in sorted(cols):
        if cur and x - cur[-1] > gap + 1:
            areas.append(cur)
            cur = []
        cur.append(x)
    if cur:
        areas.append(cur)
    boxes = []
    for xs in areas:
        x0, x1 = xs[0], xs[-1] + 1
        y0, y1 = min(cols[x][0] for x in xs), max(cols[x][1] for x in xs) + 1
        w, h = x1 - x0, y1 - y0
        if w < 3 and h < 3:
            continue  # a stray pixel or two
        if w > ratio * h:
            x0 = x1 - (h + 1)
        boxes.append((x0 + x_off, y0, x1 + x_off, y1))
    boxes.sort(key=lambda b: -b[2])
    return boxes


def changed_pixels(base, img, box=ICON_AREA):
    d = ImageChops.difference(base.crop(box), img.crop(box)).convert("L").point(lambda v: 255 if v > 40 else 0)
    w = d.size[0]
    return [(i % w, i // w) for i, v in enumerate(d.getdata()) if v]


def locate_icon(base, timeout=40):
    """The new icon in the top bar: the rightmost icon-sized area right of the clock that changed since BASE."""
    def find():
        img = grab()
        boxes = icon_boxes(changed_pixels(base, img), ICON_AREA[0])
        return boxes or None
    boxes = wait(find, timeout, 2)
    ICON_BASE["img"] = base
    if not boxes:
        return None
    MODE["icon"] = boxes[0]
    MODE["icon_candidates"] = boxes[:6]
    if len(boxes) > 1:
        note("top bar: %d changed areas %s; the icon is taken as the rightmost, %s" % (len(boxes), boxes[:6], boxes[0]))
    save()
    return boxes[0]


def refind_icon(tried):
    """After the menu did not open: the icon looked for again (the bar as it is now against the bar before the tray
    started), skipping the places already clicked; else the next area found by locate_icon."""
    def far(b):
        c = ((b[0] + b[2]) // 2, (b[1] + b[3]) // 2)
        return all(abs(c[0] - t[0]) > 4 for t in tried)
    fresh = []
    if ICON_BASE.get("img") is not None:
        fresh = icon_boxes(changed_pixels(ICON_BASE["img"], grab()), ICON_AREA[0])
    for b in fresh + list(MODE.get("icon_candidates") or []):
        if far(b):
            MODE["icon"] = tuple(b)
            note("the menu did not open at %s; the icon looked for again: %s" % (tried, MODE["icon"]))
            save()
            return MODE["icon"]
    return None


def icon_center():
    bb = MODE["icon"]
    return ((bb[0] + bb[2]) // 2, (bb[1] + bb[3]) // 2)


def open_menu(lang="eng", expect=("quit pi agent tray",)):
    tried = []
    for attempt in range(5):
        # Twice where the icon was found (a menu can be slow to draw), then at a place not clicked yet.
        if attempt >= 2 and not refind_icon(tried) and attempt > 2:
            break  # no other place left to try
        x, y = icon_center()
        tried.append((x, y))
        xdo("mousemove", x, y)
        time.sleep(0.4)
        xdo("click", 1)
        time.sleep(3.0)
        img = grab()
        box = (max(0, x - 560), PANEL_H - 4, 1280, 800)
        lines = ocr_lines(img, box, lang)
        if any(match(lines, e) for e in expect):
            return img, lines
        key("Escape")
        time.sleep(1.5)
    return None, []


def click_item(target, shot_name=None, caption=None, lang="eng", expect=("quit pi agent tray",), exclude=()):
    img, lines = open_menu(lang, expect)
    if img is None:
        shot("menu-not-open-%s" % norm(target)[:16], "FAIL: the menu did not open (looking for '%s')" % target)
        check("menu opened to choose '%s'" % target, False, "no menu found by OCR")
        return False
    if shot_name:
        fname = "%02d-%s.png" % (len(shots) + 1, shot_name)
        img.save(os.path.join(SHOTS, fname))
        shots.append({"file": fname, "caption": caption or ("Menu open, choosing '%s'" % target)})
        save()
    item = match(lines, target, exclude)
    if item is None:
        check("menu item '%s' found on the screen" % target, False, " / ".join(l["text"] for l in lines))
        key("Escape")
        return False
    b = item["box"]
    xdo("mousemove", int((b[0] + b[2]) / 2), int((b[1] + b[3]) / 2))
    time.sleep(0.5)
    xdo("click", 1)
    log("clicked", repr(item["text"]))
    time.sleep(1.5)
    return True


def menu_texts(lang="eng", expect=("quit pi agent tray",)):
    img, lines = open_menu(lang, expect)
    key("Escape")
    time.sleep(1)
    return img, [l["text"] for l in lines]


def dialog(timeout=30):
    def find():
        rc, out = xdo("search", "--onlyvisible", "--name", "^Pi Agent$")
        ids = [i for i in out.split() if i.isdigit()]
        return ids[-1] if ids else None
    w = wait(find, timeout, 1)
    if w:
        xdo("windowactivate", "--sync", w, timeout=10)
        time.sleep(1.2)
    return w


def dialog_gone(timeout=20):
    return wait(lambda: not [i for i in xdo("search", "--onlyvisible", "--name", "^Pi Agent$")[1].split() if i.isdigit()],
                timeout, 1)


def window_of(cls, timeout=40):
    def find():
        rc, out = xdo("search", "--onlyvisible", "--class", cls)
        ids = [i for i in out.split() if i.isdigit()]
        return ids[-1] if ids else None
    return wait(find, timeout, 1)


def chrome_cmdlines():
    rc, out = sh(["pgrep", "-a", "-u", str(UID), "-f", "/opt/google/chrome/chrome"], env=BASE)
    return [l for l in out.splitlines() if "--type=" not in l][:3]


def visible_windows():
    rc, out = xdo("search", "--onlyvisible", "--name", ".")
    names = []
    for i in out.split():
        if i.isdigit():
            n = xdo("getwindowname", i)[1].strip()
            if n:
                names.append(n)
    return names


def user_procs():
    rc, out = sh(["ps", "-u", str(UID), "-o", "pid=,args="], env=BASE)
    return set(l.strip() for l in out.splitlines())


def close_chrome():
    sh(["pkill", "-u", str(UID), "-f", "/opt/google/chrome/chrome"], env=BASE)
    wait(lambda: sh(["pgrep", "-u", str(UID), "-f", "/opt/google/chrome/chrome"], env=BASE)[0] != 0, 20)
    time.sleep(2)


def launch_from_activities(name):
    key("super")
    time.sleep(2.5)
    type_text(name)
    time.sleep(3)
    f = shot("activities-%s" % norm(name)[:20], "Activities search for '%s' (the applications-menu entry)" % name)
    key("Return")
    return f


# ---------------------------------------------------------------- the test ---
def prepare():
    ext = "/usr/share/gnome-shell/extensions/ubuntu-appindicators@ubuntu.com"
    rc, out = sh("grep -n -i -E 'checkmark|toggle-state|Ornament' %s/*.js | head -40; grep -E '\"version\"|shell-version' -A2 %s/metadata.json" % (ext, ext), env=BASE)
    with open(os.path.join(EV, "appindicator-extension-toggle-code.txt"), "w") as f:
        f.write(out)
    exts = [d for d in os.listdir("/usr/share/gnome-shell/extensions") if "appindicator" in d]
    note("system GNOME Shell extensions with appindicator: %s" % exts)
    for schema, k, v in [("org.gnome.desktop.session", "idle-delay", "uint32 0"),
                         ("org.gnome.desktop.screensaver", "lock-enabled", "false"),
                         ("org.gnome.desktop.interface", "toolkit-accessibility", "false"),
                         ("org.gnome.shell", "welcome-dialog-last-shown-version", "'99'"),
                         ("org.gnome.shell", "disable-user-extensions", "false"),
                         ("org.gnome.shell", "enabled-extensions", repr(exts))]:
        rc, out = sh(["gsettings", "set", schema, k, v], env=BASE)
        if rc:
            note("gsettings %s %s: %s" % (schema, k, out.strip()))
    sh(["xdg-settings", "set", "default-web-browser", "google-chrome.desktop"], env=SESS)
    for mt in ("text/plain", "text/x-log"):
        sh(["xdg-mime", "default", "org.gnome.TextEditor.desktop", mt], env=SESS)
    os.makedirs(os.path.join(HOME, ".config/google-chrome"), exist_ok=True)
    open(os.path.join(HOME, ".config/google-chrome/First Run"), "w").close()


def dpkg_installed(name):
    rc, out = sh(["dpkg-query", "-W", "-f", "${Status}", name], env=BASE)
    return rc == 0 and out.strip().endswith(" installed")


def dialog_lines(w):
    """The text lines of dialog window W, by OCR of its area (with their boxes on the screen)."""
    img = grab()
    g = xdo("getwindowgeometry", w)[1]
    m = re.search(r"Position: (\d+),(\d+).*?Geometry: (\d+)x(\d+)", g, re.S)
    if not m:
        return []
    x, y, w_, h_ = map(int, m.groups())
    return ocr_lines(img, (max(0, x - 10), max(0, y - 40), min(1280, x + w_ + 10), min(800, y + h_ + 10)))


def dialog_text(w):
    return " / ".join(l["text"] for l in dialog_lines(w))


def first_start_with_packages(base):
    """Pi Agent Tray from Activities on a desktop without the indicator library: the dialog with the exact command,
    Install Packages… (pi-agent tray deps through pkexec), then the tray itself."""
    launch_from_activities("Pi Agent Tray")
    if not wait(tray_pids, 20):
        note("Activities search did not start the tray; starting it with gtk-launch pi-agent-tray (the same launcher)")
        sh(["gtk-launch", "pi-agent-tray"], timeout=20)
    d = dialog(40)
    if not check("Pi Agent Tray without %s: a dialog instead of a silent exit" % PACKAGE, d):
        shot("no-deps-dialog", "FAIL: no dialog")
        return False
    time.sleep(1.5)
    shot("deps-dialog", "First start on stock Ubuntu Desktop packages: the tray names the missing package, the exact "
         "apt command, and offers Install Packages…")
    text = dialog_text(d)
    note("deps dialog (OCR): %s" % text)
    t = norm(text)
    # OCR reads "gir1.2" as "girl.2" at times: the command and the package's distinctive part.
    check("...the dialog shows the command 'sudo apt install %s' (OCR)" % PACKAGE,
          "sudoaptinstall" in t and "ayatanaappindicator3" in t, text)
    check("...and an Install Packages… button", "installpackages" in t, text)
    # Install Packages… is the default button and has the focus.
    xdo("windowactivate", "--sync", d, timeout=10)
    time.sleep(0.8)
    key("Return")
    time.sleep(3)
    # When the key did not reach the button, the button itself, found on the screen.
    left = [i for i in xdo("search", "--onlyvisible", "--name", "^Pi Agent$")[1].split() if i.isdigit()]
    if left and not dpkg_installed(PACKAGE):
        button = match(dialog_lines(left[-1]), "Install Packages")
        if button:
            note("Return did not choose Install Packages…; clicking the button")
            b = button["box"]
            xdo("mousemove", int((b[0] + b[2]) / 2), int((b[1] + b[3]) / 2))
            time.sleep(0.4)
            xdo("click", 1)
            time.sleep(2)
    if [i for i in xdo("search", "--onlyvisible", "--name", "^Pi Agent$")[1].split() if i.isdigit()]:
        shot("deps-installing", "Install Packages… chosen: the tray waits for pkexec and apt-get (in CI a polkit rule "
             "answers for the user; on a desktop Ubuntu asks for the password in a window)")
    ok = wait(lambda: dpkg_installed(PACKAGE), 400, 2)
    check("Install Packages…: pi-agent tray deps installed %s through pkexec (dpkg says installed)" % PACKAGE, ok,
          sh(["dpkg-query", "-W", "-f", "${Status} ${Version}", PACKAGE], env=BASE)[1])
    rc, out = sh([os.path.join(H, "bin/pi-agent-tray"), "--check"])
    check("...pi-agent-tray --check passes now", rc == 0, out)
    reg = wait(lambda: sni_items(), 120, 2)
    check("...and the tray started by itself and registered its StatusNotifier item", reg, sni_items())
    check("...one copy", wait(lambda: len(tray_pids()) == 1, 30), tray_cmdlines())
    return bool(reg)


def main():
    prepare()
    note("systemd --user manager environment: %s" % sh(["systemctl", "--user", "show-environment"], env=BASE)[1].replace("\n", " ; ")[:800])
    note("user: " + sh("id", env=BASE)[1].strip())
    check("stock Ubuntu Desktop packages: %s is not installed before the test" % PACKAGE, not dpkg_installed(PACKAGE),
          sh(["dpkg-query", "-W", "-f", "${Status}", PACKAGE], env=BASE)[1])
    rc, out = sh(["sudo", "-n", "true"], env=BASE)
    check("the user has no sudo", rc != 0, out.strip()[:200])

    # 1. log in, install the kit from a terminal of the desktop session
    start_session("1")
    shot("desktop-before-install", "A fresh GNOME (Ubuntu session) desktop of the user, before install.sh")
    env = dict(SESS)
    env.pop("PI_AGENT_DESKTOP", None)
    began = time.time()
    try:
        p = subprocess.run(["./install.sh"], cwd=KIT, env=env, capture_output=True, text=True, timeout=3600)
        out, rc = (p.stdout or "") + (p.stderr or ""), p.returncode
    except subprocess.TimeoutExpired as e:
        out, rc = str(e), 124
    with open(os.path.join(EV, "installer.log"), "w") as f:
        f.write(re.sub(r"[A-Za-z0-9_-]{32,}", "<redacted>", out))
    check("install.sh as a normal user in the desktop session (PI_AGENT_DESKTOP unset = auto) exits 0 (%d s)"
          % (time.time() - began), rc == 0, out[-1500:])
    if rc != 0:
        return
    hint = [l for l in out.splitlines() if "apt install" in l or "tray deps" in l]
    note("installer lines about the tray's packages: %s" % hint)
    check("install.sh prints the exact one-line command: sudo apt install %s" % PACKAGE,
          any(l.rstrip().endswith("sudo apt install %s" % PACKAGE) or ("sudo apt install %s " % PACKAGE) in l
              for l in out.splitlines()), hint)
    check("...and names pi-agent tray deps (the password in a window)", any("pi-agent tray deps" in l for l in hint), hint)
    check("...and says it again at its end (after 'done:')", "apt install" in out[out.rfind("done:"):], out[-800:])
    apps = os.path.join(HOME, ".local/share/applications")
    check("install wrote the applications-menu entries pi-agent.desktop and pi-agent-tray.desktop",
          all(os.path.isfile(os.path.join(apps, n)) for n in ("pi-agent.desktop", "pi-agent-tray.desktop")),
          sh(["ls", "-la", apps], env=BASE)[1])
    check("install did not turn on the tray's start at login", not os.path.exists(AUTOSTART), AUTOSTART)
    rc, out = sh([os.path.join(H, "bin/pi-agent-tray"), "--check"])
    check("pi-agent-tray --check fails before the package (exit 2) and names the command", rc == 2
          and ("sudo apt install %s" % PACKAGE) in out, out)
    rc, out = sh([os.path.join(H, "bin/pi-agent-tray"), "--missing-packages"])
    check("pi-agent-tray --missing-packages: %s" % PACKAGE, rc == 0 and out.strip() == PACKAGE, out)
    rc, out = sh([PIA, "tray", "deps", "--print"], env=BASE)
    check("pi-agent tray deps --print: the same one line", rc == 0 and out.strip() == "sudo apt install " + PACKAGE, out)
    check("Pi Web answers on 30141 after install", wait(lambda: answers(30141), 120, 2), http_code(30141))

    # the mock model (no real provider), as the kit's CI does
    procs["mock"] = subprocess.Popen([NODE, os.path.join(KIT, ".github/e2e-newchat/mock-openai.mjs"), "18080",
                                      "127.0.0.1", os.path.join(EV, "mock-requests.log")], env=BASE,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    wait(lambda: sh(["curl", "-fsS", "-o", "/dev/null", "http://127.0.0.1:18080/v1/models"], env=BASE)[0] == 0, 20)
    rc, out = sh([NODE, os.path.join(KIT, ".github/e2e-newchat/seed-mock.mjs"), os.path.join(H, "data")], env=BASE)
    note("seed-mock: rc=%d %s" % (rc, out.strip()[:300]))
    sh([PIA, "restart"], env=BASE, timeout=240)
    check("Pi Web answers after pointing Pi at the mock model", wait(lambda: answers(30141), 180, 2), http_code(30141))
    time.sleep(3)

    # 2. the first start: the missing package, installed from the tray's own dialog
    base = grab()
    if not first_start_with_packages(base):
        return
    key("Escape")
    time.sleep(1)
    bb = locate_icon(base)
    check("the tray icon appears in the GNOME top bar", bb is not None, bb)
    if not bb:
        shot("no-icon", "FAIL: no new icon in the top bar")
        return
    time.sleep(4)
    shot("panel-icon", "The π icon in the GNOME top bar (Ubuntu session, ubuntu-appindicators)")
    shot("panel-icon-zoom", "The top bar, right side (crop)", crop=(700, 0, 1280, 60))
    not_busy(60)

    # 3. the menu, every item
    switch_words("remote-off-initial", "Allow Access from Other Devices", False)
    switch_words("login-off-initial", "Start Tray at Login", False)
    img, texts = menu_texts()
    if img is not None:
        fname = "%02d-menu-en.png" % (len(shots) + 1)
        img.save(os.path.join(SHOTS, fname))
        shots.append({"file": fname, "caption": "The menu GNOME Shell draws for the tray (English): the switches say Off"})
    want = ["Pi Web is running on port 30141", "Open Pi Web", "Restart Pi Web", "Show Pi Web Log",
            "Allow Access from Other Devices: Off", "Port: 30141", "Start Tray at Login: Off", "Pi Agent " + VERSION,
            "Check for Updates", "Quit Pi Agent Tray"]
    lines = [{"text": t} for t in texts]
    missing = [w for w in want if not match(lines, w)]
    if missing:
        labels = list(toggles(dbusmenu_dump("initial")).keys())
        note("OCR missed %s; the labels the tray exports over dbusmenu: %s" % (missing, labels))
        missing = [w for w in missing if not match([{"text": l} for l in labels], w)]
    check("the menu shows every item of the Mac app's (status, Open, Restart, Log, Allow Access: Off, Port, Start Tray at "
          "Login: Off, version, Check for Updates, Quit)", not missing, "missing %s; OCR: %s" % (missing, texts))

    # Open Pi Web
    if click_item("Open Pi Web", "menu-open", "Menu: choosing Open Pi Web"):
        w = window_of("google-chrome", 40)
        title = wait(lambda: (lambda t: t if "Pi" in t else None)(xdo("getwindowname", w)[1].strip()), 45, 1.5) if w else ""
        title = title or (xdo("getwindowname", w)[1].strip() if w else "")
        note("Open Pi Web: chrome command lines: %s" % chrome_cmdlines())
        time.sleep(3)
        shot("open-pi-web", "Open Pi Web: the default browser (Chrome) opened Pi Web: %s" % title)
        check("Open Pi Web opened Pi Web in the default browser", bool(w) and "Pi" in title, title)
        close_chrome()

    # Restart Pi Web…
    pid0 = main_pid()
    if click_item("Restart Pi Web", "menu-restart", "Menu: choosing Restart Pi Web…"):
        d = dialog()
        if check("Restart asks first (dialog)", d):
            shot("restart-dialog", "Restart Pi Web? — the confirmation")
            key("Return")
            ok = wait(lambda: main_pid() not in ("", "0", pid0) and answers(30141), 120, 2)
            check("Restart Pi Web: the service restarted (MainPID %s -> %s) and answers" % (pid0, main_pid()), ok)
            not_busy()

    # Show Pi Web Log
    before_w, before_p = set(visible_windows()), user_procs()
    if click_item("Show Pi Web Log", "menu-log", "Menu: choosing Show Pi Web Log"):
        new_w = wait(lambda: [n for n in visible_windows() if n not in before_w and n != "Pi Agent"], 40, 2) or []
        w = new_w[0] if new_w else ""
        note("Show Pi Web Log: new windows %s" % (new_w,))
        time.sleep(4)
        shot("show-log", "Show Pi Web Log: the log opened in the text editor: %s" % w)
        check("Show Pi Web Log opened the log in the default text editor", bool(w), w)
        sh(["pkill", "-u", str(UID), "-f", "gnome-text-editor"], env=BASE)
        time.sleep(2)

    # Allow Access from Other Devices: on (a password first)
    pw1 = "live-" + os.urandom(6).hex()
    pw2 = "live-" + os.urandom(6).hex()
    with open(PW_FILE, "w") as f:
        os.chmod(PW_FILE, 0o600)
        f.write(pw2 + "\n")
    if click_item("Allow Access from Other Devices", "menu-remote-on", "Menu: choosing Allow Access from Other Devices: Off"):
        d = dialog()
        if check("Allow Access asks for a password (dialog)", d):
            shot("remote-password-dialog", "Allow access from other devices? — the password typed twice (hidden)")
            type_text(pw1)
            key("Tab")
            type_text(pw1)
            time.sleep(0.5)
            shot("remote-password-typed", "The password typed in both fields (shown as dots)")
            key("Return")
            ok = wait(lambda: remote_file() == "on" and any(not l.startswith("127.") and not l.startswith("[::1]")
                                                             for l in listening(30141)), 180, 2)
            check("remote on: setting on and Pi Web listening for other devices", ok,
                  "%s %s" % (remote_file(), listening(30141)))
            not_busy()
            check("remote on: pi-agent remote status", True, sh([PIA, "remote", "status"], env=BASE)[1])
    time.sleep(3)
    switch_words("remote-on", "Allow Access from Other Devices", True)
    img, texts = menu_texts()
    if img is not None:
        fname = "%02d-menu-remote-on.png" % (len(shots) + 1)
        img.save(os.path.join(SHOTS, fname))
        shots.append({"file": fname, "caption": "The menu with access from other devices on: 'Allow Access from Other "
                      "Devices: On', Copy address, Change Password"})
    lines = [{"text": t} for t in texts]
    check("menu with remote on shows a Copy http://… item and Change Password…",
          bool(match(lines, "Copy http")) and bool(match(lines, "Change Password")), texts)

    # Copy http://…
    if click_item("Copy http", None):
        time.sleep(1)
        clip = sh(["xclip", "-o", "-selection", "clipboard"])[1].strip()
        check("Copy http://…: the clipboard holds this computer's address with port 30141",
              re.fullmatch(r"http://\d+\.\d+\.\d+\.\d+:30141", clip) is not None, clip)

    # Change Password…
    pwf = os.path.join(H, "remote-access-password")
    m0 = os.stat(pwf).st_mtime_ns if os.path.exists(pwf) else 0
    pid0 = main_pid()
    if click_item("Change Password", "menu-password", "Menu: choosing Change Password…"):
        d = dialog()
        if check("Change Password asks for the new password (dialog)", d):
            shot("password-dialog", "Change the password? — new password typed twice")
            type_text(pw2)
            key("Tab")
            type_text(pw2)
            key("Return")
            ok = wait(lambda: os.stat(pwf).st_mtime_ns != m0 and main_pid() not in ("", "0", pid0) and answers(30141),
                      180, 2)
            check("Change Password: the password file changed and Pi Web restarted", ok)
            not_busy()
            code = http_code(30141)
            check("with remote on, Pi Web asks for sign-in (HTTP %s on /)" % code, code in ("401", "302", "307", "303"),
                  code)

    # Allow Access: off
    if click_item("Allow Access from Other Devices", "menu-remote-off", "Menu: choosing Allow Access from Other Devices: "
                  "On to turn it off"):
        d = dialog()
        if check("Turning access off asks first (dialog)", d):
            shot("remote-off-dialog", "Turn off access from other devices? — the confirmation")
            key("Return")
            ok = wait(lambda: remote_file() != "on" and listening(30141) and all(
                l.startswith("127.") or l.startswith("[::1]") for l in listening(30141)), 180, 2)
            check("remote off: setting off and Pi Web listening on this computer only", ok,
                  "%s %s" % (remote_file(), listening(30141)))
            not_busy()
    switch_words("remote-off", "Allow Access from Other Devices", False)

    # Port…
    def change_port(new, old):
        if click_item("Port: %s" % old, "menu-port-%s" % old, "Menu: choosing Port: %s…" % old):
            d = dialog()
            if check("Port asks for the new port (dialog, %s -> %s)" % (old, new), d):
                key("ctrl+a")
                type_text(str(new))
                time.sleep(0.5)
                shot("port-dialog-%s" % new, "Change the port? — %s typed" % new)
                key("Return")
                ok = wait(lambda: answers(new) and not answers(old)
                          and sh([PIA, "url"], env=BASE)[1].strip().endswith(":%s" % new), 180, 2)
                check("port %s -> %s: Pi Web answers on %s only; pi-agent url says %s" % (old, new, new, new), ok,
                      sh([PIA, "url"], env=BASE)[1])
                not_busy()
                time.sleep(3)
    change_port(30155, 30141)
    img, texts = menu_texts()
    if img is not None:
        fname = "%02d-menu-port-30155.png" % (len(shots) + 1)
        img.save(os.path.join(SHOTS, fname))
        shots.append({"file": fname, "caption": "The menu after the port change (Port: 30155…)"})
    check("menu shows the new port", bool(match([{"text": t} for t in texts], "Port: 30155")), texts)

    # Start Tray at Login: on
    if click_item("Start Tray at Login", "menu-login-on", "Menu: choosing Start Tray at Login: Off (turn it on)"):
        ok = wait(lambda: os.path.isfile(AUTOSTART) and "X-Pi-Agent-Home=%s" % H in open(AUTOSTART).read(), 20)
        check("Start Tray at Login on: the XDG autostart entry is written", ok,
              open(AUTOSTART).read() if os.path.isfile(AUTOSTART) else "missing")
        time.sleep(3)
        check("Start Tray at Login shows as on in the tray's state", tray_state().get("loginEnabled") is True,
              tray_state().get("loginEnabled"))
        switch_words("login-on", "Start Tray at Login", True)
        img, texts = menu_texts()
        if img is not None:
            fname = "%02d-menu-login-on.png" % (len(shots) + 1)
            img.save(os.path.join(SHOTS, fname))
            shots.append({"file": fname, "caption": "The menu with 'Start Tray at Login: On'"})

    # Pi Agent VERSION (the release page)
    if click_item("Pi Agent " + VERSION, "menu-version", "Menu: choosing Pi Agent %s (the release page)" % VERSION,
                  exclude=("tray", "pi web")):
        w = window_of("google-chrome", 40)
        title = wait(lambda: (lambda t: t if "Release" in t else None)(xdo("getwindowname", w)[1].strip()), 45, 1.5) if w else ""
        title = title or (xdo("getwindowname", w)[1].strip() if w else "")
        time.sleep(3)
        shot("version-releases", "Pi Agent %s: the releases page opened in the browser: %s" % (VERSION, title))
        check("the version item opened the release page", bool(w) and ("Release" in title or "GitHub" in title), title)
        close_chrome()

    # Check for Updates…
    if click_item("Check for Updates", "menu-update", "Menu: choosing Check for Updates…"):
        d = dialog(60)
        if check("Check for Updates answers with a dialog", d):
            text = dialog_text(d)
            shot("update-dialog", "Check for Updates — the answer")
            note("update dialog text (OCR): %s" % text)
            check("the update answer is a real answer (up to date, or a newer release), not a failure",
                  "could not" not in text.lower() and text != "", text)
            key("Escape")
            dialog_gone()
        not_busy()

    # 4. log out and in: the tray comes back by itself (autostart), Pi Web keeps running
    stop_session("1")
    check("log out: the tray ended with the session", not tray_pids(), tray_cmdlines())
    check("log out: Pi Web (systemd --user, linger) still answers on 30155", answers(30155), http_code(30155))
    start_session("2")
    ok = wait(lambda: any("--login" in c for c in tray_cmdlines()), 60, 2)
    check("log in again: the tray started by itself with --login (XDG autostart)", ok, tray_cmdlines())
    check("log in again: one copy only", len(tray_pids()) == 1, tray_cmdlines())
    check("log in again: StatusNotifier item registered", wait(lambda: sni_items(), 30), sni_items())
    time.sleep(6)
    shot("login-autostart-panel", "After logging in again: the tray is back in the top bar by itself")
    img, texts = menu_texts()
    if img is not None:
        fname = "%02d-menu-after-login.png" % (len(shots) + 1)
        img.save(os.path.join(SHOTS, fname))
        shots.append({"file": fname, "caption": "The menu of the tray started at login ('Start Tray at Login: On')"})
    check("the autostarted tray's menu opens from the same icon position", img is not None, texts)

    # Start Tray at Login: off, log out and in: no tray
    if click_item("Start Tray at Login", "menu-login-off", "Menu: choosing Start Tray at Login: On (turn it off)"):
        ok = wait(lambda: not os.path.isfile(AUTOSTART) or "Hidden=true" in open(AUTOSTART).read(), 20)
        check("Start Tray at Login off: the autostart entry is gone", ok,
              open(AUTOSTART).read() if os.path.isfile(AUTOSTART) else "removed")
        time.sleep(2)
        switch_words("login-off", "Start Tray at Login", False)
    stop_session("2")
    start_session("3")
    time.sleep(25)
    check("log in with Start Tray at Login off: no tray", not tray_pids(), tray_cmdlines())
    shot("login-no-tray", "Logged in with Start Tray at Login off: no tray icon")

    # start it again from the applications menu, port back to 30141
    base = grab()
    launch_from_activities("Pi Agent Tray")
    if not wait(tray_pids, 20):
        sh(["gtk-launch", "pi-agent-tray"], timeout=20)
    key("Escape")
    time.sleep(1)
    check("tray started again from the applications menu (no packages dialog now)", wait(tray_pids, 30)
          and wait(lambda: sni_items(), 30), tray_cmdlines())
    locate_icon(base)
    time.sleep(4)
    not_busy(60)
    change_port(30141, 30155)

    # Pi Web stopped in a terminal: the menu says so and offers Start Pi Web
    rc, out = sh([PIA, "stop"], env=BASE, timeout=120)
    check("pi-agent stop in a terminal stops Pi Web", wait(lambda: not answers(30141), 60, 2), out[-400:])
    time.sleep(35)  # the tray reads the state every 30 s and each time the menu opens
    img, texts = menu_texts()
    if img is not None:
        fname = "%02d-menu-stopped.png" % (len(shots) + 1)
        img.save(os.path.join(SHOTS, fname))
        shots.append({"file": fname, "caption": "After pi-agent stop in a terminal: Pi Web is stopped, Start Pi Web"})
    lines = [{"text": t} for t in texts]
    check("menu follows the stop: 'Pi Web is stopped' and 'Start Pi Web'", bool(match(lines, "Start Pi Web")), texts)
    if click_item("Start Pi Web", None, exclude=("restart",)):
        ok = wait(lambda: answers(30141), 180, 2)
        check("Start Pi Web from the tray: Pi Web answers again on 30141", ok, http_code(30141))
        not_busy()
        time.sleep(3)

    # Quit: the tray ends, Pi Web keeps answering
    if click_item("Quit Pi Agent Tray", "menu-quit", "Menu: choosing Quit Pi Agent Tray"):
        ok = wait(lambda: not tray_pids(), 20)
        check("Quit: the tray process ended", ok, tray_cmdlines())
        check("Quit: the StatusNotifier item is gone", wait(lambda: sni_items() == [], 15), sni_items())
        time.sleep(3)
        shot("after-quit-panel", "After Quit: the icon is gone from the top bar")
        check("Quit: Pi Web still answers on 30141 and the service is active",
              answers(30141) and sh(["systemctl", "--user", "is-active", "pi-web.service"], env=BASE)[1].strip() == "active",
              "%s %s" % (http_code(30141), sh(["systemctl", "--user", "is-active", "pi-web.service"], env=BASE)[1]))

    # 5. Traditional Chinese
    base = grab()
    zenv = dict(SESS, LANG="zh_TW.UTF-8", LANGUAGE="zh_TW:zh")
    procs["zh"] = subprocess.Popen([os.path.join(H, "bin/pi-agent-tray")], env=zenv, stdout=subprocess.DEVNULL,
                                   stderr=open(os.path.join(EV, "tray-zh.log"), "w"), start_new_session=True)
    wait(tray_pids, 20)
    if locate_icon(base):
        time.sleep(5)
        labels = list(toggles(dbusmenu_dump("zh-Hant")).keys())
        check("the zh-Hant menu over dbusmenu: 允許其他裝置存取：關 and 登入時啟動托盤：關",
              "允許其他裝置存取：關" in labels and "登入時啟動托盤：關" in labels, labels)
        img, lines = open_menu("chi_tra", expect=("結束", "打開"))
        if img is not None:
            fname = "%02d-menu-zh-Hant.png" % (len(shots) + 1)
            img.save(os.path.join(SHOTS, fname))
            shots.append({"file": fname, "caption": "The menu in Traditional Chinese (LANG=zh_TW.UTF-8): 允許其他裝置存取：關, "
                          "登入時啟動托盤：關"})
            check("the zh-Hant menu shows Chinese items (OCR)", any("結束" in l["text"] or "打開" in l["text"]
                                                                  for l in lines), [l["text"] for l in lines])
            q = next((l for l in lines if "結束" in l["text"]), None)
            if q:
                b = q["box"]
                xdo("mousemove", int((b[0] + b[2]) / 2), int((b[1] + b[3]) / 2))
                time.sleep(0.5)
                xdo("click", 1)
            else:
                key("Escape")
        else:
            check("the zh-Hant menu opened", False, "no menu by OCR")
    if not wait(lambda: not tray_pids(), 15):
        note("zh tray: Quit by OCR did not end it; SIGTERM")
        for p in tray_pids():
            os.kill(int(p), signal.SIGTERM)
        wait(lambda: not tray_pids(), 10)
    check("zh tray ended, Pi Web still answers", not tray_pids() and answers(30141), http_code(30141))

    stop_session("3")
    check("no tray left at the end", not tray_pids(), tray_cmdlines())


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        import traceback
        check("driver finished without an exception", False, traceback.format_exc())
        try:
            shot("exception", "Screen at the exception")
        except Exception:
            pass
    finally:
        try:
            os.unlink(PW_FILE)
        except OSError:
            pass
        rc, out = sh(["journalctl", "--user", "--no-pager", "-o", "short-iso", "-n", "4000"], env=BASE, timeout=60)
        with open(os.path.join(EV, "user-journal.log"), "w") as f:
            f.write(re.sub(r"[A-Za-z0-9_-]{32,}", "<redacted>", out))
        # The mock model stays: the workflow's new-chat step uses it after this driver (the job's last step stops it).
        for k in ("gs", "x", "zh"):
            p = procs.get(k)
            if p and p.poll() is None:
                try:
                    os.killpg(p.pid, signal.SIGTERM)
                except Exception:
                    pass
        save()
    failed = [c for c in checks if not c["ok"]]
    log("RESULT %d checks, %d failed" % (len(checks), len(failed)))
    sys.exit(1 if failed else 0)
