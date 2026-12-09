# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Draws the LayerWeaver logo as clean geometry at any size, for the project
# page and other places where the 64 px in-game Media/logo64.tga would blur.
# Shapes and colors are measured from that texture, in its 64 unit grid.
#
#   python Tools/make-icon.py [outdir] [size ...]
#
# Writes LayerWeaver-icon-<size>.png into outdir (default Art), 1024, 512 and
# 400 px unless sizes are given. Needs Pillow and NumPy.
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

SS = 4  # supersampling factor before the final downscale


def hex_rgb(h):
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def vertical(size, top, bottom, x0, y0, x1, y1, u):
    """An RGBA layer with a top to bottom gradient inside one rectangle."""
    arr = np.zeros((size, size, 4), dtype=np.float64)
    ya, yb = int(round(y0 * u)), int(round(y1 * u))
    xa, xb = int(round(x0 * u)), int(round(x1 * u))
    t = np.linspace(0.0, 1.0, max(yb - ya, 1))[:, None]
    top, bottom = np.array(hex_rgb(top), float), np.array(hex_rgb(bottom), float)
    arr[ya:yb, xa:xb, :3] = top + (bottom - top) * t[:, :, None] * np.ones((1, xb - xa, 1))
    arr[ya:yb, xa:xb, 3] = 255
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def rounded_mask(size, x0, y0, x1, y1, r, u):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle([x0 * u, y0 * u, x1 * u - 1, y1 * u - 1], radius=r * u, fill=255)
    return m


def masked(layer, mask):
    out = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    out.paste(layer, (0, 0), mask)
    return out


def tile(size, u):
    """The framed dark square behind the diamonds."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    outer = rounded_mask(size, 0, 0, 64, 64, 2.6, u)
    img = Image.alpha_composite(img, masked(Image.new("RGBA", (size, size), hex_rgb("393329") + (255,)), outer))
    # The inner bevel ring, lighter at the top.
    ring = rounded_mask(size, 1, 1, 63, 63, 1.8, u)
    img = Image.alpha_composite(img, masked(vertical(size, "2a261f", "211d18", 1, 1, 63, 63, u), ring))
    # The face: warm near-black, darker toward the bottom and the sides.
    face = rounded_mask(size, 2, 2, 62, 62, 1.0, u)
    grad = vertical(size, "1b1611", "0b0a08", 2, 2, 62, 62, u)
    arr = np.asarray(grad).astype(np.float64)
    xs = (np.arange(size) / u - 32.0) / 30.0
    arr[:, :, :3] *= (1.0 - 0.10 * xs**2)[None, :, None]
    img = Image.alpha_composite(img, masked(Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA"), face))
    d = ImageDraw.Draw(img)
    # The blue-lit top edge and the shadow line along the bottom.
    d.rectangle([3.5 * u, 0, 60.5 * u - 1, 1 * u - 1], fill=hex_rgb("464e4e") + (165,))
    d.rectangle([3.5 * u, 1 * u, 60.5 * u - 1, 2 * u - 1], fill=hex_rgb("3a5360") + (255,))
    d.rectangle([3 * u, 61 * u, 61 * u - 1, 62 * u - 1], fill=hex_rgb("060606") + (255,))
    d.rectangle([3 * u, 62 * u, 61 * u - 1, 63 * u - 1], fill=hex_rgb("201d18") + (255,))
    return img


def diamond(img, u, top_y, cols):
    """One isometric diamond: 42 units wide, 21 tall, centered on x = 32."""
    cx, hw, hh = 32.0, 21.0, 10.5
    eq = top_y + hh
    T, L, R, B = (cx, top_y), (cx - hw, eq), (cx + hw, eq), (cx, eq + hh)

    def pts(*p):
        return [(x * u, y * u) for x, y in p]

    d = ImageDraw.Draw(img)
    # A dark outline one unit wide sits outside the shape.
    d.polygon(pts((cx, top_y - 1.15), (cx - hw - 2.2, eq), (cx, eq + hh + 1.15), (cx + hw + 2.2, eq)), fill=hex_rgb("0c0602") + (240,))
    d.polygon(pts(T, L, R), fill=hex_rgb(cols["upper"]) + (255,))
    d.polygon(pts(L, R, B), fill=hex_rgb(cols["lower"]) + (255,))
    # The band under the equator, a shade darker than the lower face.
    d.polygon(pts(L, R, (cx + hw - 2, eq + 1), (cx - hw + 2, eq + 1)), fill=hex_rgb(cols["under"]) + (255,))
    # The equator: a bright band on the upper face. The step line under it is
    # drawn with the rims below.
    d.polygon(pts((cx - hw + 2, eq - 1), (cx + hw - 2, eq - 1), R, L), fill=hex_rgb(cols["band"]) + (255,))
    # Rim light on the upper edges and a softer one on the lower edges.
    # Clipped to the shape, so the line ends cannot poke past the tips.
    w = max(1, int(round(1.4 * u)))
    rims = Image.new("RGBA", img.size, (0, 0, 0, 0))
    rd = ImageDraw.Draw(rims)
    rd.line(pts(L, R), fill=hex_rgb(cols["step"]) + (255,), width=max(1, int(round(0.9 * u))))
    rd.line(pts(L, T, R), fill=hex_rgb(cols["rim"]) + (255,), width=w, joint="curve")
    rd.line(pts(L, B, R), fill=hex_rgb(cols["rim_low"]) + (255,), width=w, joint="curve")
    shape = Image.new("L", img.size, 0)
    ImageDraw.Draw(shape).polygon(pts(T, R, B, L), fill=255)
    img.alpha_composite(masked(rims, shape))
    return T, L, R, B


TOP = {"upper": "bee9ff", "rim": "c6f4ff", "band": "c7f0ff", "step": "8bc2de", "under": "2d79a2", "lower": "3680a8", "rim_low": "3a86b0"}
BOTTOM = {"upper": "4a9cc4", "rim": "4fa6d0", "band": "4b9ec6", "step": "214c64", "under": "183b4e", "lower": "1a3e52", "rim_low": "214f68"}


def render(size):
    big = size * SS
    u = big / 64.0
    img = tile(big, u)
    _, bl, br = diamond(img, u, 29.5, BOTTOM)[:3]
    btop = (32.0, 29.5)
    t_top, t_l, t_r, t_b = diamond(img, u, 14.4, TOP)
    # The lower layer shows faintly through the top one's lower face.
    ghost = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(ghost).line([(x * u, y * u) for x, y in (bl, btop, br)], fill=hex_rgb(BOTTOM["rim"]) + (70,), width=max(1, int(round(0.9 * u))))
    clip = Image.new("L", img.size, 0)
    ImageDraw.Draw(clip).polygon([(x * u, y * u) for x, y in ((t_l[0] + 1.5, t_l[1] + 1), (t_r[0] - 1.5, t_r[1] + 1), (t_b[0], t_b[1] - 0.8))], fill=255)
    img = Image.alpha_composite(img, masked(ghost, clip))
    return img.resize((size, size), Image.LANCZOS)


def main():
    outdir = sys.argv[1] if len(sys.argv) > 1 else "Art"
    sizes = [int(s) for s in sys.argv[2:]] or [1024, 512, 400]
    os.makedirs(outdir, exist_ok=True)
    for size in sizes:
        path = os.path.join(outdir, "LayerWeaver-icon-%d.png" % size)
        render(size).save(path, optimize=True)
        print("wrote", path)


if __name__ == "__main__":
    main()
