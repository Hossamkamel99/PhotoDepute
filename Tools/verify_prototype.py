#!/usr/bin/env python3
"""
Prototype of the pair verifier planned for Photo Dedupe 1.2 (the Swift version mirrors this).

Given two photos it answers: "is B the same picture as A, possibly cropped, re-framed,
re-exposed or colour-graded?"  It slides a window of B's aspect ratio over A (several zoom
levels), normalises brightness/contrast of every window, and returns the smallest RMS
difference.   0 = identical picture,  ~1.4 = unrelated.   Tried in both directions
(B inside A, A inside B).
"""
import numpy as np
from PIL import Image
from scipy.ndimage import map_coordinates

LONG_SIDE = 96          # patches are decoded at this size (kept in memory per photo)
GRID_W = 32             # comparison grid columns (rows follow the aspect ratio)
SCALES = (1.0, 0.9, 0.8, 0.7, 0.6, 0.5)


def patch(path_or_img, long_side=LONG_SIDE):
    im = Image.open(path_or_img) if not isinstance(path_or_img, Image.Image) else path_or_img
    im = im.convert("L")
    w, h = im.size
    s = long_side / max(w, h)
    return np.asarray(im.resize((max(8, round(w * s)), max(8, round(h * s))), Image.LANCZOS), dtype=np.float32)


def _sample(img, x0, y0, ww, hh, gw, gh):
    xs = x0 + (np.arange(gw) + 0.5) * ww / gw - 0.5
    ys = y0 + (np.arange(gh) + 0.5) * hh / gh - 0.5
    X, Y = np.meshgrid(xs, ys)
    return map_coordinates(img, [Y, X], order=1, mode="nearest")


def _znorm(v, valid=None):
    if valid is not None:
        m = v[valid]; mu, sd = m.mean(), m.std()
    else:
        mu, sd = v.mean(), v.std()
    return (v - mu) / (sd + 1e-3)


def directional(container, crop, cmask=None, kmask=None):
    """Best RMS when `crop` is searched inside `container`. Returns (rms, scale)."""
    ch, cw = container.shape
    kh, kw = crop.shape
    aspect = kw / kh
    # largest window with crop's aspect that fits in the container
    if aspect >= cw / ch:
        fw, fh = cw, cw / aspect
    else:
        fh, fw = ch, ch * aspect
    gw = GRID_W
    gh = int(min(48, max(8, round(GRID_W / aspect))))
    k = _sample(crop, 0, 0, kw, kh, gw, gh)
    kvalid = None if kmask is None else _sample(kmask.astype(np.float32), 0, 0, kw, kh, gw, gh) > 0.5
    best = (9.0, 1.0)
    for s in SCALES:
        ww, hh = fw * s, fh * s
        sx, sy = cw - ww, ch - hh
        nx = 1 if sx < 1 else min(13, int(sx) + 1)
        ny = 1 if sy < 1 else min(13, int(sy) + 1)
        for ix in range(nx):
            x0 = 0.0 if nx == 1 else sx * ix / (nx - 1)
            for iy in range(ny):
                y0 = 0.0 if ny == 1 else sy * iy / (ny - 1)
                win = _sample(container, x0, y0, ww, hh, gw, gh)
                valid = np.ones_like(win, bool)
                if cmask is not None:
                    valid &= _sample(cmask.astype(np.float32), x0, y0, ww, hh, gw, gh) > 0.5
                if kvalid is not None:
                    valid &= kvalid
                if valid.sum() < 100: continue
                a, b = _znorm(win, valid), _znorm(k, valid)
                rms = float(np.sqrt(np.mean((a[valid] - b[valid]) ** 2)))
                if rms < best[0]: best = (rms, s)
    return best


def residual(a, b, amask=None, bmask=None):
    r1 = directional(a, b, amask, bmask)     # b is (a crop of) a
    r2 = directional(b, a, bmask, amask)     # a is (a crop of) b
    return min(r1[0], r2[0])
