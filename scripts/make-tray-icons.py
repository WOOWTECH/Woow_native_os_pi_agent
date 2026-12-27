#!/usr/bin/env python3
"""The Ubuntu tray's two panel icons, linux/tray/pi-agent-tray.png and pi-agent-tray-update.png (48x48 RGBA): a white pi on
the dark square of the applications-menu icon, the second with the red dot of the daily update check. Drawn here on a
22-unit grid with no library (PNG rather than SVG: xfce4-panel 4.16 drew no SVG from an IconThemePath folder).

  python3 scripts/make-tray-icons.py linux/tray
"""
import math, struct, sys, zlib

def seg_dist(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy or 1)))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))

def in_rrect(px, py, x0, y0, x1, y1, r):
    cx, cy = min(max(px, x0 + r), x1 - r), min(max(py, y0 + r), y1 - r)
    return math.hypot(px - cx, py - cy) <= r and x0 <= px <= x1 and y0 <= py <= y1

def color_at(x, y, badge):
    # x, y in the 22-unit grid; returns RGBA (0-255) of the topmost shape
    if badge:
        d = math.hypot(x - 17.5, y - 4.5)
        if d <= 3: return (0xe5, 0x39, 0x35, 255)
        if d <= 4: return (255, 255, 255, 255)
    stroke = False
    if seg_dist(x, y, 5.5, 7.2, 16.5, 7.2) <= 1: stroke = True
    if seg_dist(x, y, 8.7, 7.5, 8.7, 15.8) <= 1: stroke = True
    if seg_dist(x, y, 13.6, 7.5, 13.6, 14.5) <= 1: stroke = True
    # quarter arc from (13.6,14.5) to (15.2,16.1), centre (15.2,14.5), radius 1.6
    d = math.hypot(x - 15.2, y - 14.5)
    if x <= 15.2 and y >= 14.5 and abs(d - 1.6) <= 1: stroke = True
    if math.hypot(x - 15.2, y - 16.1) <= 1: stroke = True
    if stroke and in_rrect(x, y, 1, 1, 21, 21, 4.5): return (255, 255, 255, 255)
    if in_rrect(x, y, 1, 1, 21, 21, 4.5): return (0x1f, 0x2a, 0x44, 255)
    return (0, 0, 0, 0)

def render(size, badge, ss=4):
    rows = []
    for j in range(size):
        row = bytearray([0])
        for i in range(size):
            acc = [0, 0, 0, 0]
            for sj in range(ss):
                for si in range(ss):
                    x = (i + (si + 0.5) / ss) * 22 / size
                    y = (j + (sj + 0.5) / ss) * 22 / size
                    r, g, b, a = color_at(x, y, badge)
                    acc[0] += r * a; acc[1] += g * a; acc[2] += b * a; acc[3] += a
            n = ss * ss
            a = acc[3] / n
            if acc[3]:
                row += bytes([round(acc[0] / acc[3]), round(acc[1] / acc[3]), round(acc[2] / acc[3]), round(a)])
            else:
                row += bytes([0, 0, 0, 0])
        rows.append(bytes(row))
    raw = b"".join(rows)
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))

out = sys.argv[1]
open(out + "/pi-agent-tray.png", "wb").write(render(48, False))
open(out + "/pi-agent-tray-update.png", "wb").write(render(48, True))
