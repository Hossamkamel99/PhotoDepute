#!/usr/bin/env python3
"""
Generates SampleImages/ with synthetic, photo-like test pictures so the app's
single-folder and two-folder modes can be exercised immediately.

    python3 Tools/make_samples.py            # needs: pip install pillow numpy

Layout produced (expected result in the app is noted next to each file):

SampleImages/single/             -> scan with "Scan Single Folder"
    beach.jpg                      reference
    beach copy.jpg                 EXACT duplicate of beach.jpg (different name)
    vacation/IMG_0001.png          VISUALLY IDENTICAL (same pixels, PNG instead of JPEG)
    vacation/beach_small.jpg       VISUALLY IDENTICAL (half resolution, more compression)
    mountain.jpg / mountain_edit.jpg   SIMILAR (shifted + brightened edit, not identical)
    city.tiff / city_small.bmp     VISUALLY IDENTICAL (TIFF vs. small BMP)
    forest.webp / forest_export.jpg    VISUALLY IDENTICAL (WebP vs. heavily compressed JPEG)
    lake.jpg, desert.png           unique, must NOT be grouped
    corrupt.jpg                    unreadable, must be reported, not crash

SampleImages/folderA + folderB   -> scan with "Compare Two Folders"
    A/sunrise.jpg  <-> B/morning_view.jpg   (resized copy, different name)
    A/harbor.png   <-> B/harbor_backup.png  (exact copy)
    A/market.jpg   <-> B/market.tiff        (different format)
    A/only_in_a.jpg, B/only_in_b.jpg        unique, must NOT be listed
"""
import os
import random
import shutil
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "SampleImages")


def value_noise(rng, w, h, cells):
    """Smooth random field in [0,1] made by upscaling a small random grid."""
    small = rng.random((cells, cells)).astype(np.float32)
    img = Image.fromarray((small * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    return np.asarray(img, dtype=np.float32) / 255.0


def scene(seed, w=1280, h=960):
    """A deterministic, photo-like synthetic image: sky gradient + terrain
    noise + random shapes + film grain."""
    rng = np.random.default_rng(seed)
    py = random.Random(seed)
    y = np.linspace(0, 1, h, dtype=np.float32)[:, None]
    top = rng.random(3) * 0.6 + 0.2
    bottom = rng.random(3) * 0.6 + 0.2
    base = (top[None, None, :] * (1 - y[..., None]) + bottom[None, None, :] * y[..., None])
    base = np.broadcast_to(base, (h, w, 3)).copy()
    for cells, amp in ((3, 0.35), (7, 0.2), (19, 0.1), (53, 0.05)):
        for c in range(3):
            base[..., c] += (value_noise(rng, w, h, cells) - 0.5) * amp
    img = Image.fromarray((np.clip(base, 0, 1) * 255).astype(np.uint8))
    draw = ImageDraw.Draw(img)
    for _ in range(14):
        x0, y0 = py.randint(0, w - 200), py.randint(0, h - 200)
        x1, y1 = x0 + py.randint(80, 420), y0 + py.randint(80, 420)
        col = tuple(py.randint(20, 235) for _ in range(3))
        (draw.ellipse if py.random() < 0.5 else draw.rectangle)([x0, y0, x1, y1], fill=col)
    img = img.filter(ImageFilter.GaussianBlur(1.2))
    grain = rng.normal(0, 4, (h, w, 1)).astype(np.float32)
    arr = np.clip(np.asarray(img, dtype=np.float32) + grain, 0, 255).astype(np.uint8)
    return Image.fromarray(arr)


def similar_edit(img):
    """A plausible 'burst-neighbour / lightly edited' version: ~1% shift + exposure change."""
    w, h = img.size
    shifted = img.transform((w, h), Image.AFFINE, (1, 0, w * 0.01, 0, 1, h * 0.01), resample=Image.BICUBIC)
    return ImageEnhance.Brightness(shifted).enhance(1.10)


def save(img, path, **kw):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, **kw)


def main():
    if os.path.exists(ROOT):
        shutil.rmtree(ROOT)
    s = os.path.join(ROOT, "single")
    a = os.path.join(ROOT, "folderA")
    b = os.path.join(ROOT, "folderB")

    beach = scene(1)
    save(beach, f"{s}/beach.jpg", quality=92)
    shutil.copyfile(f"{s}/beach.jpg", f"{s}/beach copy.jpg")
    # PNG made from the *decoded JPEG*, so pixels are the same as beach.jpg
    save(Image.open(f"{s}/beach.jpg").convert("RGB"), f"{s}/vacation/IMG_0001.png")
    save(beach.resize((640, 480), Image.LANCZOS), f"{s}/vacation/beach_small.jpg", quality=70)

    mountain = scene(2)
    save(mountain, f"{s}/mountain.jpg", quality=90)
    save(similar_edit(mountain), f"{s}/mountain_edit.jpg", quality=90)

    city = scene(3)
    save(city, f"{s}/city.tiff", compression="tiff_adobe_deflate")
    save(city.resize((640, 480), Image.LANCZOS), f"{s}/city_small.bmp")

    forest = scene(4)
    save(forest, f"{s}/forest.webp", quality=90)
    save(forest, f"{s}/forest_export.jpg", quality=35)

    save(scene(5), f"{s}/lake.jpg", quality=90)
    save(scene(6), f"{s}/desert.png")
    with open(f"{s}/corrupt.jpg", "wb") as f:
        f.write(b"\xff\xd8\xff\xe0" + os.urandom(2048))

    sunrise = scene(11)
    save(sunrise, f"{a}/sunrise.jpg", quality=92)
    save(sunrise.resize((800, 600), Image.LANCZOS), f"{b}/morning_view.jpg", quality=80)
    harbor = scene(12)
    save(harbor, f"{a}/harbor.png")
    shutil.copyfile(f"{a}/harbor.png", f"{b}/harbor_backup.png")
    market = scene(13)
    save(market, f"{a}/market.jpg", quality=92)
    save(Image.open(f"{a}/market.jpg").convert("RGB"), f"{b}/market.tiff", compression="tiff_adobe_deflate")
    save(scene(14), f"{a}/only_in_a.jpg", quality=90)
    save(scene(15), f"{b}/only_in_b.jpg", quality=90)

    total = sum(os.path.getsize(os.path.join(dp, f)) for dp, _, fs in os.walk(ROOT) for f in fs)
    print(f"Wrote sample images to {os.path.abspath(ROOT)} ({total/1e6:.1f} MB)")


if __name__ == "__main__":
    sys.exit(main())
