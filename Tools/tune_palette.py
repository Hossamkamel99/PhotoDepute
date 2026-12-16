#!/usr/bin/env python3
"""
Checks (and with --apply, fixes) the text contrast of both themes in Sources/PhotoDedupe/Theme.swift.

For every foreground colour it keeps hue + saturation and only moves lightness until the WCAG
contrast ratio against *every* surface it can appear on is met:
    secondary text >= 4.5   tertiary text >= 4.0   semantic colours (keep/delete/...) >= 4.5
    text on filled buttons >= 4.5

    python3 Tools/tune_palette.py           # report
    python3 Tools/tune_palette.py --apply   # rewrite the hex values in Theme.swift
"""
import colorsys, os, re, sys

PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sources/PhotoDedupe/Theme.swift")
src = open(PATH).read()


def block(name):
    b = src[src.index(f"static let {name} = Palette("):]
    return b[:b.index("\n    )")]


def parse(name):
    d = {}
    for key, rest in re.findall(r"^\s{8}(\w+): (.*?),?$", block(name), re.M):
        hexes = [int(h, 16) for h in re.findall(r"0x([0-9A-Fa-f]{6})", rest)]
        if hexes:
            d[key] = hexes
    return d


def lin(c):
    c /= 255
    return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4


def lum(h):
    return 0.2126 * lin((h >> 16) & 255) + 0.7152 * lin((h >> 8) & 255) + 0.0722 * lin(h & 255)


def cr(a, b):
    la, lb = lum(a), lum(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def adjust(hexv, direction, bgs, target):
    """Move lightness (direction +1 lighter / -1 darker) until contrast with all bgs >= target."""
    r, g, b = ((hexv >> 16) & 255) / 255, ((hexv >> 8) & 255) / 255, (hexv & 255) / 255
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    cand = hexv
    for step in range(0, 260):
        nl = min(1, max(0, l + direction * 0.0035 * step))
        rr, gg, bb = colorsys.hls_to_rgb(h, nl, s)
        cand = (round(rr * 255) << 16) | (round(gg * 255) << 8) | round(bb * 255)
        if min(cr(cand, bg) for bg in bgs) >= target:
            return cand
    return cand


def tune(name):
    P = parse(name)
    dark = name == "dark"
    fg_dir = +1 if dark else -1          # text moves away from the surfaces
    fill_dir = -1                         # filled buttons get darker so light label text reads
    # Secondary / tertiary text appears on the canvas, panels, cards, wells and the sidebar
    # (not on raised level-3 controls, which only carry accent / keep / delete labels).
    text_bgs = [c for k in ("canvas", "level1", "level2", "inset", "sidebar") for c in P[k]]
    cards12 = P["level1"] + P["level2"]
    cards123 = cards12 + P["level3"]
    out = {}
    out["textSecondary"] = [adjust(P["textSecondary"][0], fg_dir, text_bgs, 4.5)]
    out["textTertiary"] = [adjust(P["textTertiary"][0], fg_dir, text_bgs, 4.0)]
    for key in ("accent", "keep", "delete"):
        out[key] = [adjust(P[key][0], fg_dir, cards123, 4.5)]
    for key in ("warn", "info", "violet"):
        out[key] = [adjust(P[key][0], fg_dir, cards12, 4.5)]
    for key in ("accentTone", "keepTone", "deleteTone"):
        out[key] = [adjust(c, fill_dir, [P["onColor"][0]], 4.5) for c in P[key]]
    return P, out


def report(name, P, out):
    merged = {**P, **out}
    print(f"\n=== {name.upper()} ===")
    text_bgs = [c for k in ("canvas", "level1", "level2", "inset", "sidebar") for c in merged[k]]
    cards12 = merged["level1"] + merged["level2"]
    cards123 = cards12 + merged["level3"]
    checks = [
        ("textPrimary (all surfaces)", min(cr(merged["textPrimary"][0], bg) for bg in text_bgs + merged["level3"]), 4.5),
        ("textSecondary", min(cr(merged["textSecondary"][0], bg) for bg in text_bgs), 4.5),
        ("textTertiary", min(cr(merged["textTertiary"][0], bg) for bg in text_bgs), 4.0),
    ]
    for k in ("accent", "keep", "delete"):
        checks.append((k + " text (cards + raised buttons)", min(cr(merged[k][0], bg) for bg in cards123), 4.5))
    for k in ("warn", "info", "violet"):
        checks.append((k + " text (cards)", min(cr(merged[k][0], bg) for bg in cards12), 4.5))
    for k in ("accentTone", "keepTone", "deleteTone"):
        checks.append((f"button label on {k}", min(cr(merged["onColor"][0], c) for c in merged[k]), 4.5))
    low = 0
    for label, ratio, need in checks:
        flag = "ok " if ratio >= need - 0.005 else "LOW"
        low += flag == "LOW"
        print(f"  {flag} {ratio:5.2f} (need {need})  {label}")
    print(f"  -> {low} pair(s) below target")
    for k, v in out.items():
        if P[k] != v:
            print(f"     {k:14s} {' '.join('#%06X' % c for c in P[k])}  ->  {' '.join('#%06X' % c for c in v)}")


def apply(name, P, out):
    global src
    b = block(name)
    nb = b
    for key, new in out.items():
        pat = re.compile(r"(^\s{8}%s: )(.*?)(,?)$" % key, re.M)
        m = pat.search(nb)
        old = P[key]
        line = m.group(2)
        for o, n in zip(old, new):
            line = line.replace("0x%06X" % o, "0x%06X" % n, 1)
        nb = nb[:m.start(2)] + line + nb[m.end(2):]
    src = src.replace(b, nb)


if __name__ == "__main__":
    results = {n: tune(n) for n in ("dark", "light")}
    for n, (P, out) in results.items():
        report(n, P, out)
    if "--apply" in sys.argv:
        for n, (P, out) in results.items():
            apply(n, P, out)
        open(PATH, "w").write(src)
        print("\nApplied to Theme.swift")
