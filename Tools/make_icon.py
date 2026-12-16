#!/usr/bin/env python3
"""
Draws the Photo Dedupe app icon and writes:

    Resources/AppIcon.png        1024x1024 master (transparent corners, macOS-style squircle + shadow)
    Resources/AppIcon.iconset/   all sizes macOS expects (usable with `iconutil -c icns` on a Mac)
    Resources/AppIcon.icns       ready-to-use icon file (assembled here, no iconutil needed)

    python3 Tools/make_icon.py        # needs: pip install pillow numpy

Concept: two stacked photographs (= the duplicate pair) and a green check badge
(= "keep one, remove the rest"), on a blue-to-violet gradient.
Edit the colours / geometry below and re-run to restyle it.
"""
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Resources")

S = 3                      # supersampling factor (final image is downsampled with LANCZOS)
CANVAS = 1024 * S
BODY = 824 * S             # Apple's icon grid: 824 px body inside the 1024 px canvas
MARGIN = (CANVAS - BODY) // 2


def px(v):
    """Design units (1024 grid) -> supersampled pixels."""
    return int(round(v * S))


# ---------------------------------------------------------------- helpers
def gradient(w, h, c1, c2, vertical=False):
    """Diagonal (or vertical) linear gradient as an RGBA image."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    t = (y / max(h - 1, 1)) if vertical else ((x / max(w - 1, 1)) * 0.45 + (y / max(h - 1, 1)) * 0.55)
    c1, c2 = np.array(c1, np.float32), np.array(c2, np.float32)
    rgb = c1[None, None, :] * (1 - t[..., None]) + c2[None, None, :] * t[..., None]
    out = np.dstack([rgb, np.full((h, w, 1), 255, np.float32)])
    return Image.fromarray(out.clip(0, 255).astype(np.uint8), "RGBA")


def squircle_mask(size, n=4.6):
    """Superellipse |x|^n + |y|^n <= 1, the shape of macOS app icons."""
    c = (np.arange(size, dtype=np.float32) + 0.5) / size * 2 - 1
    xx, yy = np.meshgrid(c, c)
    inside = (np.abs(xx) ** n + np.abs(yy) ** n) <= 1.0
    return Image.fromarray((inside * 255).astype(np.uint8), "L")


def rounded_mask(w, h, r):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, w - 1, h - 1], radius=r, fill=255)
    return m


def with_alpha(img, factor):
    img = img.copy()
    a = img.getchannel("A").point(lambda v: int(v * factor))
    img.putalpha(a)
    return img


def shadowed_paste(canvas, layer, center, blur, offset_y, opacity):
    """Pastes `layer` (RGBA) centred at `center` on `canvas` with a soft drop shadow."""
    x = int(center[0] - layer.width / 2)
    y = int(center[1] - layer.height / 2)
    shadow = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    shadow.putalpha(layer.getchannel("A").point(lambda v: int(v * opacity)))
    pad = blur * 3
    big = Image.new("RGBA", (layer.width + 2 * pad, layer.height + 2 * pad), (0, 0, 0, 0))
    big.paste(shadow, (pad, pad))
    big = big.filter(ImageFilter.GaussianBlur(blur))
    # shadow colour: deep navy rather than pure black looks better on the blue body
    navy = Image.new("RGBA", big.size, (10, 20, 70, 0))
    navy.putalpha(big.getchannel("A"))
    canvas.alpha_composite(navy, (x - pad, y + offset_y - pad))
    canvas.alpha_composite(layer, (x, y))


# ---------------------------------------------------------------- the photo card
def photo_card(w, h, ghost=False):
    """A white photo print with a little landscape in it."""
    card = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    radius = px(44)
    body = Image.new("RGBA", (w, h), (255, 255, 255, 255))
    card.paste(body, (0, 0), rounded_mask(w, h, radius))

    border = px(22)
    iw, ih = w - 2 * border, h - 2 * border - px(34)      # thicker bottom edge, like a print
    inner_r = px(26)
    sky = gradient(iw, ih, (120, 186, 255), (214, 238, 255), vertical=True)
    scene = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    scene.paste(sky, (0, 0))
    d = ImageDraw.Draw(scene)
    # sun (omitted on the washed-out copy behind, where it just looks like a smudge)
    if not ghost:
        sr = int(ih * 0.13)
        sx, sy = int(iw * 0.72), int(ih * 0.28)
        d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=(255, 201, 60, 255))
    # mountains: far, then near
    d.polygon([(0, ih), (0, int(ih * .66)), (int(iw * .26), int(ih * .40)),
               (int(iw * .52), int(ih * .70)), (int(iw * .70), int(ih * .52)),
               (iw, int(ih * .74)), (iw, ih)], fill=(122, 160, 245, 255))
    d.polygon([(0, ih), (0, int(ih * .84)), (int(iw * .22), int(ih * .62)),
               (int(iw * .46), int(ih * .86)), (int(iw * .62), int(ih * .74)),
               (int(iw * .86), int(ih * .92)), (iw, int(ih * .80)), (iw, ih)], fill=(52, 92, 214, 255))
    if ghost:      # the "copy" behind: same picture, washed out
        scene = with_alpha(scene, 0.55)
    card.alpha_composite(Image.composite(scene, Image.new("RGBA", scene.size, (0, 0, 0, 0)),
                                         rounded_mask(iw, ih, inner_r)), (border, border))
    if ghost:
        card = with_alpha(card, 0.78)
    return card


def rotated(img, angle):
    return img.rotate(angle, resample=Image.BICUBIC, expand=True)


# ---------------------------------------------------------------- check badge
def check_badge(radius):
    size = radius * 2 + px(40)
    badge = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    c = size // 2
    d = ImageDraw.Draw(badge)
    ring = px(15)
    d.ellipse([c - radius, c - radius, c + radius, c + radius], fill=(255, 255, 255, 255))
    inner = radius - ring
    green = gradient(inner * 2, inner * 2, (74, 222, 128), (22, 163, 74), vertical=True)
    badge.paste(green, (c - inner, c - inner), _circle_mask(inner * 2))
    d = ImageDraw.Draw(badge)
    pts = [(c - px(40), c + px(2)), (c - px(12), c + px(30)), (c + px(42), c - px(28))]
    w = px(30)
    d.line(pts, fill=(255, 255, 255, 255), width=w, joint="curve")
    for (x, y) in (pts[0], pts[-1]):          # round caps
        d.ellipse([x - w // 2, y - w // 2, x + w // 2, y + w // 2], fill=(255, 255, 255, 255))
    return badge


def _circle_mask(size):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).ellipse([0, 0, size - 1, size - 1], fill=255)
    return m


# ---------------------------------------------------------------- compose
def draw_master():
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    mask = squircle_mask(BODY)

    # body drop shadow (Apple style: soft, offset downward)
    shadow = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    sh = Image.new("RGBA", (BODY, BODY), (0, 0, 40, 255))
    sh.putalpha(mask.point(lambda v: int(v * 0.38)))
    shadow.paste(sh, (MARGIN, MARGIN + px(12)))
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(px(16))))

    # body: gradient + soft top highlight
    body = gradient(BODY, BODY, (46, 124, 255), (112, 62, 240))
    hl = Image.new("RGBA", (BODY, BODY), (255, 255, 255, 0))
    t = np.linspace(0, 1, BODY, dtype=np.float32)[:, None]
    alpha = (np.clip(1 - t / 0.55, 0, 1) ** 1.6 * 0.26 * 255).astype(np.uint8)
    hl.putalpha(Image.fromarray(np.repeat(alpha, BODY, axis=1), "L"))
    body.alpha_composite(hl)

    # artwork is composed in body coordinates, then clipped by the squircle
    art = Image.new("RGBA", (BODY, BODY), (0, 0, 0, 0))
    cx = BODY // 2
    back = rotated(photo_card(px(400), px(320), ghost=True), 10)
    front = rotated(photo_card(px(440), px(352)), -6)
    shadowed_paste(art, back, (cx - px(62), cx - px(62)), blur=px(14), offset_y=px(10), opacity=0.30)
    shadowed_paste(art, front, (cx + px(34), cx + px(30)), blur=px(18), offset_y=px(14), opacity=0.38)
    badge = check_badge(px(98))
    shadowed_paste(art, badge, (cx + px(206), cx + px(196)), blur=px(12), offset_y=px(8), opacity=0.40)

    body.alpha_composite(art)
    body.putalpha(mask)
    canvas.alpha_composite(body, (MARGIN, MARGIN))
    return canvas.resize((1024, 1024), Image.LANCZOS)


# ---------------------------------------------------------------- export
ICONSET = [  # (file name, pixel size)
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
# .icns entry types that hold PNG data -> pixel size
ICNS_TYPES = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256),
              ("ic09", 512), ("ic10", 1024), ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)]


def png_bytes(img, size):
    import io
    buf = io.BytesIO()
    img.resize((size, size), Image.LANCZOS).save(buf, "PNG", optimize=True)
    return buf.getvalue()


def write_icns(master, path):
    """Assembles an .icns container by hand: 'icns' + total length, then (type, length, PNG) entries."""
    chunks = []
    for code, size in ICNS_TYPES:
        data = png_bytes(master, size)
        chunks.append(code.encode("ascii") + struct.pack(">I", len(data) + 8) + data)
    body = b"".join(chunks)
    with open(path, "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(body) + 8) + body)


def main():
    os.makedirs(OUT, exist_ok=True)
    master = draw_master()
    master.save(os.path.join(OUT, "AppIcon.png"), optimize=True)

    iconset = os.path.join(OUT, "AppIcon.iconset")
    os.makedirs(iconset, exist_ok=True)
    for name, size in ICONSET:
        master.resize((size, size), Image.LANCZOS).save(os.path.join(iconset, name), optimize=True)

    write_icns(master, os.path.join(OUT, "AppIcon.icns"))
    print("Wrote AppIcon.png, AppIcon.iconset/ and AppIcon.icns to", os.path.abspath(OUT))


if __name__ == "__main__":
    sys.exit(main())
