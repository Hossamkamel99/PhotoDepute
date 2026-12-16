#!/usr/bin/env python3
"""
Field test: replays the grouping rules of Photo Dedupe 1.2 on the 18 photos from the 1.1 test report
(thumbnails cropped from the report's screenshots, in Tools/fieldtest_thumbs/).

It mirrors Swift's CandidateFinder + LinkBuilder + DuplicateGrouper:
  candidates  = close hashes | file names | (capture time, not available here)
  verification = pixel residual (verify_prototype.py)
  link rules   = see LinkBuilder.swift
  groups       = connected components

    python3 Tools/simulate_fieldtest.py
"""
import itertools, math, os, sys
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import verify_prototype as VP, validate_algorithm as V, name_prototype as NP

THUMBS = os.path.join(HERE, "fieldtest_thumbs")
FILES = {"9677": "IMG_9677.JPEG", "UUID": "34F81F11-5EDA-4C65-BD1A-09319485FF40.jpg", "9703": "IMG_9703.JPG", "nwdn": "nwdn_file_temp_1617002725054.jpg",
         "E9518": "IMG_E9518.HEIC", "E9517": "IMG_E9517.HEIC", "E9516": "IMG_E9516.HEIC", "9518": "IMG_9518.HEIC", "9517": "IMG_9517.HEIC", "9516": "IMG_9516.HEIC",
         "5713": "IMG_5713.HEIC", "5714": "IMG_5714.HEIC", "E5713": "IMG_E5713.HEIC", "E5714": "IMG_E5714.HEIC",
         "E9514": "IMG_E9514.HEIC", "DSC03189": "DSC03189.JPG", "9479": "IMG_9479.HEIC", "E7922": "IMG_E7922.HEIC"}
LONELY = ("E9514", "DSC03189", "9479", "E7922")          # photos with no relative in the test
names = list(FILES)
folder = {n: ("icloud" if n in ("9677", "UUID", "9703", "nwdn") else "aaa") for n in names}

SAME_SHOT_MAX = 0.35
def neighbor_max(slider): return 0.45 + (98 - slider) / 23 * 0.19

patches, masks, rec = {}, {}, {}
for n in names:
    path = os.path.join(THUMBS, f"{n}.png")
    im = Image.open(path).convert("RGB"); p = VP.patch(im); patches[n] = p
    m = np.ones(p.shape, bool)
    badge = os.path.join(THUMBS, f"{n}_badge.npy")          # the green "Suggested" label drawn over the screenshot
    if os.path.exists(badge):
        bx0, by0, bx1, by1 = np.load(badge); sx, sy = p.shape[1] / im.width, p.shape[0] / im.height
        m[max(0, int(by0 * sy) - 1):int(by1 * sy) + 2, max(0, int(bx0 * sx) - 1):int(bx1 * sx) + 2] = False
    masks[n] = m
    rec[n] = V.analyze(path)


def run(slider, include_similar=True):
    T = max(5.0, (100 - slider) / 100 * 64)                  # neighbour distance (bits)
    cand = max(T, 8.0)                                       # edit-candidate distance (bits)
    parent = {n: n for n in names}
    def find(x):
        while parent[x] != x: parent[x] = parent[parent[x]]; x = parent[x]
        return x
    edges = []
    for a, b in itertools.combinations(names, 2):
        p_, d_, avg, *_ = V.measure(rec[a], rec[b])
        edit_cand = avg <= cand and p_ <= math.ceil(cand) + 4 and d_ <= math.ceil(cand) + 4
        neigh_cand = include_similar and avg <= T and p_ <= math.ceil(T) + 4 and d_ <= math.ceil(T) + 4
        nl = NP.link(FILES[a], FILES[b], same_folder=(folder[a] == folder[b]))
        if not (edit_cand or neigh_cand or nl): continue
        res = VP.residual(patches[a], patches[b], masks[a], masks[b])
        same, neighbor = res <= SAME_SHOT_MAX, res <= neighbor_max(slider)
        kind, name_only = None, False
        if nl:
            if nl[0] == "strong":
                kind = "edited"; name_only = not neighbor
            elif same: kind = "edited"
            elif neighbor and include_similar: kind = "similar"
        if kind is None:
            if same and (edit_cand or neigh_cand): kind = "edited"
            elif neighbor and include_similar and neigh_cand: kind = "similar"
        if kind:
            edges.append((a, b, kind + (" (NAME ONLY)" if name_only else ""), res, nl[1] if nl else None))
            parent[find(a)] = find(b)
    comps = {}
    for n in names: comps.setdefault(find(n), []).append(n)
    return [sorted(c) for c in comps.values() if len(c) > 1], edges


if __name__ == "__main__":
    print("Photo Dedupe 1.2 rules replayed on the 18 photos of the 1.1 field-test report\n")
    for slider in (98, 90, 85, 75):
        groups, edges = run(slider)
        print(f"=== slider {slider}%  ->  {len(groups)} group(s)")
        for g in sorted(groups): print("    ", g)
        bad = [g for g in groups if any(l in g for l in LONELY)]
        print("     photos with no relative that got grouped anyway:", "NONE" if not bad else bad)
    print("\nLinks at slider 90%:")
    for a, b, k, r, nr in sorted(run(90)[1]):
        print(f"   {a:>6} ~ {b:<6} {k:<22} residual {r:.2f}   name: {nr or '-'}")
    print("\nWith 'group look-alike neighbouring shots' switched OFF (slider irrelevant):")
    for g in sorted(run(90, include_similar=False)[0]): print("    ", g)
