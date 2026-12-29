#!/usr/bin/env python3
"""How the GNOME live job (tests/ubuntu-tray-gnome-live.py) finds the tray icon in the top bar and opens its menu
(native 0.2.29), without GNOME: synthetic changed pixels and stand-ins for the mouse, the screen and the OCR.

On PR 48 the job failed three runs in a row (run 52212583827): the bounding box of every pixel of the top bar that had
changed since the tray started spanned from the notification dot next to the clock to the icon, (720, 11, 1229, 21),
the click in its middle (x 974) hit the empty bar, 'no menu found', and 25 checks failed one after another. These tests
hold the fix: icon-sized areas, the rightmost first, and a menu that is looked for at another place when it did not
open. Offline; Pillow is used when it is installed (the GNOME job has python3-pil) and stood in for when it is not.

  python3 -B tests/test_ubuntu_tray_gnome_icon.py
"""
import atexit
import importlib.machinery
import importlib.util
import os
import shutil
import sys
import tempfile
import types
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCE = os.path.join(HERE, "ubuntu-tray-gnome-live.py")

try:
    from PIL import Image  # noqa: F401
    HAVE_PIL = True
except ImportError:
    HAVE_PIL = False


def load_live():
    scratch = tempfile.mkdtemp(prefix="gnome-icon-test.")
    atexit.register(shutil.rmtree, scratch, True)
    kit = os.path.join(scratch, "kit")
    os.makedirs(kit)
    with open(os.path.join(kit, "VERSION"), "w") as f:
        f.write("0.0.0-test\n")
    os.environ.update({"EVID": os.path.join(scratch, "evid"), "KIT": kit, "NODE_BIN": "/bin/false"})
    if not HAVE_PIL:
        pil = types.ModuleType("PIL")
        for name in ("Image", "ImageChops", "ImageOps"):
            setattr(pil, name, types.ModuleType("PIL." + name))
            sys.modules["PIL." + name] = getattr(pil, name)
        sys.modules["PIL"] = pil
    loader = importlib.machinery.SourceFileLoader("gnome_live", SOURCE)
    spec = importlib.util.spec_from_loader("gnome_live", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module, scratch


live, SCRATCH = load_live()


def rect(x0, y0, x1, y1):
    """The pixels of the box (x0, y0, x1, y1), x1 and y1 excluded."""
    return [(x, y) for x in range(x0, x1) for y in range(y0, y1)]


class IconBoxes(unittest.TestCase):
    def test_the_failure_of_pr_48_dot_and_icon_give_the_icon(self):
        # Coordinates of the top bar crop (x 720 = 0): the dot next to the clock at 720..726, the icon at 1219..1228.
        changed = rect(0, 11, 7, 18) + rect(1219 - 720, 12, 1229 - 720, 21)
        boxes = live.icon_boxes(changed, 720)
        self.assertEqual(boxes[0], (1219, 12, 1229, 21))
        self.assertEqual(boxes[1], (720, 11, 727, 18))
        # the one bounding box of before: its middle is far from the icon
        self.assertGreater(abs((720 + 1229) // 2 - 1224), 200)

    def test_one_wide_area_is_cut_to_the_icon_at_its_right_end(self):
        changed = rect(0, 11, 1229 - 720, 21)  # 509 x 10: no icon
        (box,) = live.icon_boxes(changed, 720)
        self.assertEqual(box, (1218, 11, 1229, 21))
        cx = (box[0] + box[2]) // 2
        self.assertTrue(1219 <= cx < 1229, cx)

    def test_an_area_up_to_three_times_its_height_is_kept_whole(self):
        changed = rect(100, 10, 130, 20)  # 30 x 10
        self.assertEqual(live.icon_boxes(changed), [(100, 10, 130, 20)])
        changed = rect(100, 10, 131, 20)  # 31 x 10: cut
        self.assertEqual(live.icon_boxes(changed), [(120, 10, 131, 20)])

    def test_columns_closer_than_the_gap_are_one_area(self):
        changed = rect(10, 10, 14, 20) + rect(17, 10, 21, 20)  # 3 empty columns between: one area
        self.assertEqual(live.icon_boxes(changed), [(10, 10, 21, 20)])
        changed = rect(10, 10, 14, 20) + rect(18, 10, 22, 20)  # 4 empty columns: two areas
        self.assertEqual(live.icon_boxes(changed), [(18, 10, 22, 20), (10, 10, 14, 20)])

    def test_stray_pixels_and_nothing(self):
        self.assertEqual(live.icon_boxes([]), [])
        self.assertEqual(live.icon_boxes([(5, 5), (300, 7), (301, 7)]), [])
        self.assertEqual(live.icon_boxes([(5, 5), (40, 10)] + rect(200, 10, 210, 20)), [(200, 10, 210, 20)])

    def test_the_rightmost_area_comes_first(self):
        changed = rect(400, 10, 410, 20) + rect(100, 12, 108, 20) + rect(250, 11, 260, 21)
        boxes = live.icon_boxes(changed)
        self.assertEqual([b[0] for b in boxes], [400, 250, 100])

    @unittest.skipUnless(HAVE_PIL, "Pillow is not installed here (the GNOME job has python3-pil)")
    def test_changed_pixels_of_two_screens(self):
        from PIL import Image, ImageDraw
        base = Image.new("RGB", (1280, 800), (0, 0, 0))
        now = base.copy()
        draw = ImageDraw.Draw(now)
        draw.rectangle((722, 12, 726, 16), fill=(255, 255, 255))     # the notification dot
        draw.rectangle((1219, 12, 1228, 20), fill=(230, 230, 230))   # the icon
        draw.rectangle((600, 12, 700, 20), fill=(255, 255, 255))     # the clock: left of the area, not looked at
        boxes = live.icon_boxes(live.changed_pixels(base, now), live.ICON_AREA[0])
        self.assertEqual(boxes[0], (1219, 12, 1229, 21))
        self.assertEqual(len(boxes), 2)


class OpenMenu(unittest.TestCase):
    """open_menu clicks where the icon was found, twice; then at an area it has not clicked, found again."""

    def setUp(self):
        self.saved = {n: getattr(live, n) for n in ("xdo", "key", "grab", "ocr_lines", "changed_pixels", "note", "save")}
        self.saved_sleep = live.time.sleep
        self.clicks, self.mouse = [], None
        self.icon = (1219, 12, 1229, 21)

        def xdo(*args, timeout=20):
            if args[0] == "mousemove":
                self.mouse = (args[1], args[2])
            elif args[0] == "click":
                self.clicks.append(self.mouse)
            return 0, ""

        def ocr_lines(img, box, lang="eng"):
            x, y = self.clicks[-1]
            if self.icon[0] <= x < self.icon[2] and self.icon[1] <= y < self.icon[3]:
                return [{"text": "Quit Pi Agent Tray", "box": (900, 300, 1100, 320)}]
            return [{"text": "Wi-Fi Settings", "box": (900, 300, 1100, 320)}]

        live.xdo, live.key, live.grab, live.ocr_lines = xdo, lambda *k: None, lambda: object(), ocr_lines
        live.note, live.save = lambda text: None, lambda: None
        live.time.sleep = lambda s: None
        # what the bar shows now against the bar before the tray: a change in the system menu (right) and the icon
        live.changed_pixels = lambda base, img, box=None: rect(1240 - 720, 10, 1250 - 720, 20) + rect(1219 - 720, 12, 1229 - 720, 21)
        live.ICON_BASE["img"] = object()

    def tearDown(self):
        for n, v in self.saved.items():
            setattr(live, n, v)
        live.time.sleep = self.saved_sleep
        live.ICON_BASE.clear()
        live.MODE["icon"] = None
        live.MODE.pop("icon_candidates", None)

    def test_the_menu_of_the_icon_found_opens_at_once(self):
        live.MODE["icon"] = self.icon
        img, lines = live.open_menu()
        self.assertIsNotNone(img)
        self.assertEqual(self.clicks, [(1224, 16)])

    def test_a_wrong_area_first_then_the_icon_found_again(self):
        live.MODE["icon"] = (1240, 10, 1250, 20)          # the system menu's change, the rightmost
        live.MODE["icon_candidates"] = [(1240, 10, 1250, 20)]
        img, lines = live.open_menu()
        self.assertIsNotNone(img, self.clicks)
        self.assertEqual(self.clicks[:2], [(1245, 15), (1245, 15)])
        self.assertEqual(self.clicks[2], (1224, 16))
        self.assertEqual(live.MODE["icon"], self.icon)

    def test_no_place_left_gives_up_without_clicking_the_same_place_for_ever(self):
        live.changed_pixels = lambda base, img, box=None: rect(1240 - 720, 10, 1250 - 720, 20)
        live.MODE["icon"] = (1240, 10, 1250, 20)
        live.MODE["icon_candidates"] = [(1240, 10, 1250, 20)]
        img, lines = live.open_menu()
        self.assertIsNone(img)
        self.assertEqual(lines, [])
        self.assertLessEqual(len(self.clicks), 3)


if __name__ == "__main__":
    unittest.main(verbosity=2)
