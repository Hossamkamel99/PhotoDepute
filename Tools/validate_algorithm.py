#!/usr/bin/env python3
"""
Reference implementation of the duplicate-detection pipeline used by the Swift
code in Sources/DedupeCore, written in Python so the algorithm and its
thresholds can be checked on any machine.

IMPORTANT: this validates the *algorithm and constants*, not the Swift code.
(Pixel values differ slightly between ImageIO/CoreGraphics and Pillow resampling,
which is why the thresholds leave headroom.)

    python3 Tools/validate_algorithm.py [folder ...]
"""
import hashlib
import math
import os
import sys
from collections import defaultdict

import numpy as np
from PIL import Image, ImageOps

# ---- constants: keep in sync with Sources/DedupeCore/Configuration.swift ----
IDENTICAL_MAX_AVG = 5.0
IDENTICAL_MAX_SINGLE = 8
IDENTICAL_MAX_PIXEL_DIFF = 8.0   # mean abs diff on the 16x16 gray signature (0-255)
IDENTICAL_MAX_CELL_DIFF = 16     # largest single-cell diff on that signature (catches local edits)
IDENTICAL_MAX_CHROMA_DIFF = 10.0 # mean colour-cast diff on the 4x4 chroma grid (catches B&W vs colour)
ASPECT_TOLERANCE = 0.01
SIMILAR_SLACK = 4
DEFAULT_MIN_SIMILARITY = 85.0    # percent
EXTS = {".jpg", ".jpeg", ".png", ".heic", ".heif", ".tif", ".tiff", ".bmp", ".webp"}


def box_resize(gray, dw, dh):
    """Area-average resampling with integer cell borders (same as the Swift boxResize)."""
    sh, sw = gray.shape
    out = np.zeros((dh, dw), dtype=np.float64)
    for dy in range(dh):
        y0 = dy * sh // dh
        y1 = max(y0 + 1, (dy + 1) * sh // dh)
        for dx in range(dw):
            x0 = dx * sw // dw
            x1 = max(x0 + 1, (dx + 1) * sw // dw)
            out[dy, dx] = gray[y0:y1, x0:x1].mean()
    return out


COS = np.array([[math.cos((2 * x + 1) * u * math.pi / 64.0) for x in range(32)] for u in range(8)])


def phash(g32):
    row = g32 @ COS.T            # [y][u]  sum over x
    coeff = COS @ row            # [v][u]  sum over y
    flat = coeff.reshape(-1)
    median = sorted(flat[1:])[31]
    h = 0
    for i in range(64):
        if flat[i] > median:
            h |= 1 << i
    return h


def dhash(g9x8):
    h, bit = 0, 0
    for r in range(8):
        for c in range(8):
            if g9x8[r, c] < g9x8[r, c + 1]:
                h |= 1 << bit
            bit += 1
    return h


def analyze(path):
    img = Image.open(path)
    img = ImageOps.exif_transpose(img)
    w, h = img.size
    img = img.convert("RGBA")
    bg = Image.new("RGBA", img.size, (255, 255, 255, 255))      # transparency over white
    img = Image.alpha_composite(bg, img).convert("RGB")
    thumb = img.copy()
    thumb.thumbnail((128, 128), Image.LANCZOS)                   # ImageIO thumbnail (max 128px)
    rgb = np.asarray(thumb.resize((64, 64), Image.LANCZOS), dtype=np.float64)   # 64x64 sRGB render
    g64 = rgb[..., 0] * 0.299 + rgb[..., 1] * 0.587 + rgb[..., 2] * 0.114       # luma
    sig = np.clip(np.rint(box_resize(g64, 16, 16)), 0, 255).astype(np.uint8).reshape(-1)
    # 4x4 grid of chroma (R-G, B-G), stored as signed bytes
    chroma = []
    for ch in ((0, 1), (2, 1)):
        diff = rgb[..., ch[0]] - rgb[..., ch[1]]
        chroma.append(np.clip(np.rint(box_resize(diff, 4, 4)), -127, 127).astype(np.int8).reshape(-1))
    chroma = np.concatenate(chroma)
    return dict(path=path, w=w, h=h, size=os.path.getsize(path),
                p=phash(box_resize(g64, 32, 32)), d=dhash(box_resize(g64, 9, 8)), sig=sig, chroma=chroma)


def ham(a, b):
    return bin(a ^ b).count("1")


def measure(a, b):
    p, d = ham(a["p"], b["p"]), ham(a["d"], b["d"])
    diff = np.abs(a["sig"].astype(int) - b["sig"].astype(int))
    mad, cell = float(diff.mean()), int(diff.max())
    chroma = float(np.abs(a["chroma"].astype(int) - b["chroma"].astype(int)).mean())
    ar = abs((a["w"] / a["h"]) / (b["w"] / b["h"]) - 1)
    return p, d, (p + d) / 2, mad, ar, cell, chroma


def classify(a, b, similar_avg):
    p, d, avg, mad, ar, cell, chroma = measure(a, b)
    if avg <= IDENTICAL_MAX_AVG and p <= IDENTICAL_MAX_SINGLE and d <= IDENTICAL_MAX_SINGLE \
            and mad <= IDENTICAL_MAX_PIXEL_DIFF and cell <= IDENTICAL_MAX_CELL_DIFF \
            and chroma <= IDENTICAL_MAX_CHROMA_DIFF and ar <= ASPECT_TOLERANCE:
        kind = "visually identical"
    elif avg <= similar_avg and p <= math.ceil(similar_avg) + SIMILAR_SLACK \
            and d <= math.ceil(similar_avg) + SIMILAR_SLACK:
        kind = "similar"
    else:
        kind = None
    return kind, min(99.9, 100 * (1 - avg / 64)), (p, d, mad, ar)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def scan(folders, min_similarity=DEFAULT_MIN_SIMILARITY):
    files = []
    for role, folder in folders:
        for dp, _, fs in os.walk(folder):
            for f in sorted(fs):
                if os.path.splitext(f)[1].lower() in EXTS:
                    files.append((role, os.path.join(dp, f)))
    sizes = defaultdict(int)
    for _, p in files:
        sizes[os.path.getsize(p)] += 1
    recs, issues = [], []
    for role, p in files:
        try:
            r = analyze(p)
            r["role"] = role
            r["sha"] = sha256(p) if sizes[r["size"]] > 1 else None
            recs.append(r)
        except Exception as e:  # noqa
            issues.append((p, type(e).__name__))
    similar_avg = max(IDENTICAL_MAX_AVG, (100 - min_similarity) / 100 * 64)

    # collapse byte-identical files, then greedy seed-based clustering (best-first)
    nodes_by_sha, nodes = {}, []
    for r in recs:
        if r["sha"]:
            nodes_by_sha.setdefault(r["sha"], []).append(r)
        else:
            nodes.append([r])
    nodes += list(nodes_by_sha.values())
    key = lambda r: (-(r["w"] * r["h"]), -r["size"], r["path"])
    nodes = [sorted(n, key=key) for n in nodes]
    nodes.sort(key=lambda n: key(n[0]))
    assigned = [False] * len(nodes)
    groups = []
    for i, n in enumerate(nodes):
        if assigned[i]:
            continue
        assigned[i] = True
        seed = n[0]
        cluster = [(m, "exact duplicate" if m is not seed else "reference", 100.0) for m in n]
        cluster = [(m, ("exact duplicate" if k == "exact duplicate" else k), s) for m, k, s in cluster]
        for j in range(len(nodes)):
            if assigned[j]:
                continue
            kind, sim, _ = classify(seed, nodes[j][0], similar_avg)
            if kind:
                assigned[j] = True
                for m in nodes[j]:
                    cluster.append((m, kind, sim))
        if len(cluster) >= 2:
            if len(set(m["role"] for m, _, _ in cluster)) < len(set(r for r, _ in folders)) and len(folders) == 2:
                continue
            groups.append(cluster)
    return recs, groups, issues


def show(title, folders, **kw):
    print(f"\n=== {title} ===")
    recs, groups, issues = scan(folders, **kw)
    print(f"{len(recs)} images analysed, {len(groups)} group(s), {len(issues)} unreadable")
    for gi, g in enumerate(groups, 1):
        print(f" group {gi}:")
        for m, kind, sim in g:
            rel = os.path.relpath(m["path"], os.path.join(os.path.dirname(__file__), "..", "SampleImages"))
            print(f"   {rel:<36} {m['w']}x{m['h']:<5} {m['size']//1024:>5} KB  {kind:<18} {sim:5.1f}%")
    for p, e in issues:
        print(f" unreadable: {os.path.basename(p)} ({e})")
    return recs, groups, issues


def main():
    base = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "SampleImages")
    recs, groups, issues = show("single folder", [("single", os.path.join(base, "single"))])
    # Cross-pair distance table for the unique photos (must never group)
    names = {os.path.basename(r["path"]): r for r in recs}
    print("\nDistances between DIFFERENT photographs (should be far apart):")
    pairs = [("beach.jpg", "mountain.jpg"), ("beach.jpg", "lake.jpg"), ("lake.jpg", "desert.png"),
             ("city.tiff", "forest.webp")]
    for x, y in pairs:
        p, d, mad, ar = classify(names[x], names[y], 9.6)[2]
        print(f"   {x:<14} vs {y:<14} pHash={p:2d} dHash={d:2d} avg={(p+d)/2:4.1f} pixelDiff={mad:5.1f}")
    print("\nDistances for SAME photograph (variants vs. original):")
    for x, y in [("beach.jpg", "IMG_0001.png"), ("beach.jpg", "beach_small.jpg"), ("city.tiff", "city_small.bmp"),
                 ("forest.webp", "forest_export.jpg"), ("mountain.jpg", "mountain_edit.jpg")]:
        p, d, mad, ar = classify(names[x], names[y], 9.6)[2]
        print(f"   {x:<14} vs {y:<18} pHash={p:2d} dHash={d:2d} avg={(p+d)/2:4.1f} pixelDiff={mad:5.1f}")
    show("two folders (A vs B)", [("A", os.path.join(base, "folderA")), ("B", os.path.join(base, "folderB"))])

    print("\nSensitivity: groups found in single folder at different minimum similarity")
    for pct in (98, 95, 90, 85, 80):
        _, g, _ = scan([("single", os.path.join(base, "single"))], min_similarity=pct)
        print(f"   >= {pct}% -> {len(g)} group(s), sizes {[len(x) for x in g]}")


if __name__ == "__main__":
    main()
