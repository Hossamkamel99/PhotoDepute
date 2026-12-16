#!/usr/bin/env python3
"""Stress test: how each kind of edit/re-encode is classified (mirror of the Swift thresholds)."""
import io, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from PIL import Image, ImageDraw, ImageEnhance
import validate_algorithm as V
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_samples import scene

def analyze_img(img, name):
    p = f"/tmp/_stress_{name}.png"
    img.save(p)
    return V.analyze(p)

def maxcell(a, b):
    return int(np.abs(a["sig"].astype(int) - b["sig"].astype(int)).max())

base = scene(1)
w, h = base.size
def jpg(img, q):
    b = io.BytesIO(); img.save(b, "JPEG", quality=q); b.seek(0); return Image.open(b).convert("RGB")
def add_obj(frac):
    im = base.copy(); d = ImageDraw.Draw(im)
    s = int(w*frac); x, y = int(w*0.55), int(h*0.5)
    d.ellipse([x, y, x+s, y+int(s*0.8)], fill=(250, 30, 30)); return im
def shift(frac):
    return base.transform((w,h), Image.AFFINE, (1,0,w*frac,0,1,h*frac), resample=Image.BICUBIC)
def crop(frac):
    m = int(w*frac); return base.crop((m, m, w-m, h-m))
def wm():
    im = base.copy(); d = ImageDraw.Draw(im); d.rectangle([w-300, h-90, w-20, h-20], fill=(255,255,255)); d.text((w-280,h-70), "© studio", fill=(0,0,0)); return im
variants = [
 ("jpeg q10", jpg(base,10)), ("jpeg q30", jpg(base,30)), ("resize 25%", base.resize((w//4,h//4), Image.LANCZOS)),
 ("resize 8%", base.resize((w//12,h//12), Image.BILINEAR)),
 ("brightness +5%", ImageEnhance.Brightness(base).enhance(1.05)), ("brightness +12%", ImageEnhance.Brightness(base).enhance(1.12)),
 ("contrast +15%", ImageEnhance.Contrast(base).enhance(1.15)),
 ("grayscale", base.convert("L").convert("RGB")),
 ("object 3% width", add_obj(0.03)), ("object 6% width", add_obj(0.06)), ("object 12% width", add_obj(0.12)),
 ("watermark corner", wm()),
 ("shift 1%", shift(0.01)), ("shift 2%", shift(0.02)), ("shift 4%", shift(0.04)),
 ("crop 2%", crop(0.02)), ("crop 5%", crop(0.05)), ("rotate 90", base.rotate(90, expand=True)),
 ("mirror", base.transpose(Image.FLIP_LEFT_RIGHT)),
 ("DIFFERENT photo", scene(2)),
]
ref = analyze_img(base, "ref")
print(f"{'variant':<20}{'p':>3}{'d':>4}{'avg':>6}{'pixMAD':>8}{'maxCell':>8}{'aspectΔ':>9}{'chroma':>8}   class@85%")
for name, im in variants:
    r = analyze_img(im, name.replace(' ','_').replace('%',''))
    p, d, avg, mad, ar, cell, chroma = V.measure(ref, r)
    kind = V.classify(ref, r, 9.6)[0]
    print(f"{name:<20}{p:>3}{d:>4}{avg:>6.1f}{mad:>8.1f}{cell:>8}{ar:>9.3f}{chroma:>8.1f}   {kind}")
