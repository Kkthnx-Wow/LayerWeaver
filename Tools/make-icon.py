# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Turns the round paintings in Art/source into the in-game textures in Media/
# and the project page icons in Art/.
#
#   python Tools/make-icon.py
#
# Needs Pillow.
import os

from PIL import Image, ImageDraw

# Painting, radius of its disc in 1024 px, textures to write with their size.
# The radius stays a little inside the edge, so no white rim is left.
PAINTINGS = (
    ("logo", 456, (("logo128", 128), ("logo64", 64))),
    ("horde", 507, (("iconhorde64", 64),)),
    ("alliance", 507, (("iconalliance64", 64),)),
    ("gear", 507, (("icongear64", 64),)),
    ("leave", 507, (("iconleave64", 64),)),
)


def disc(name, radius):
    """The painting cut to its disc, on transparent ground."""
    im = Image.open(os.path.join("Art", "source", name + ".png")).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
    mask = Image.new("L", (4096, 4096), 0)
    ImageDraw.Draw(mask).ellipse([2048 - radius * 4, 2048 - radius * 4, 2048 + radius * 4, 2048 + radius * 4], fill=255)
    im.putalpha(mask.resize((1024, 1024), Image.LANCZOS))
    return im.crop((512 - radius, 512 - radius, 512 + radius, 512 + radius))


def tga(im, name, size):
    im.resize((size, size), Image.LANCZOS).save(os.path.join("Media", name + ".tga"))
    print("wrote", name)


def main():
    for name, radius, textures in PAINTINGS:
        im = disc(name, radius)
        for texture, size in textures:
            tga(im, texture, size)
    page = disc("logo", 456)
    for size in (1024, 512, 400):
        page.resize((size, size), Image.LANCZOS).save(os.path.join("Art", "LayerWeaver-icon-%d.png" % size), optimize=True)


if __name__ == "__main__":
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    main()
