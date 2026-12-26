# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Turns the round paintings in Art/source into the in-game textures in Media/
# and the project page icons in Art/.
#
#   python Tools/make-icon.py
#
# Needs Pillow and NumPy.
import os

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

# Painting, center and radius of the disc to cut from its 1024 px, textures to
# write with their size. The full radius stays a little inside the edge, so no
# white rim is left. Icons shown at about 30 px are cut closer and lit up, and
# all but logo128 fade out toward the rim. That one sits in the window's portrait
# ring, where a faded rim would show the game world.
PAINTINGS = (
    ("logo", (512, 512), 456, (("logo128", 128), ("logo64", 64))),
    ("horde", (530, 460), 395, (("iconhorde64", 64),)),
    ("alliance", (530, 455), 395, (("iconalliance64", 64),)),
    ("gear", (545, 512), 450, (("icongear64", 64),)),
    ("leave", (520, 512), 450, (("iconleave64", 64),)),
)


# The outline of the orc. The orange glow behind him swallows him at 30 px.
ORC = (
    (715, 248), (765, 275), (770, 370), (735, 390), (725, 410), (800, 480), (830, 430), (820, 370), (850, 330), (905, 340),
    (915, 380), (895, 430), (890, 470), (855, 505), (790, 525), (720, 480), (650, 540), (720, 590), (740, 650), (770, 680),
    (790, 745), (860, 725), (890, 745), (830, 800), (750, 860), (720, 820), (700, 780), (640, 710), (640, 660), (560, 650),
    (500, 700), (430, 755), (360, 735), (290, 700), (225, 690), (225, 620), (265, 580), (320, 600), (400, 620), (450, 570),
    (350, 595), (470, 530), (500, 480), (500, 400), (440, 400), (450, 440), (400, 470), (405, 520), (370, 540), (310, 500),
    (330, 440), (340, 370), (390, 320), (465, 300), (490, 255), (540, 250), (550, 225), (565, 255), (600, 250), (640, 270),
    (665, 250), (690, 265),
)


def dim_ground(im):
    """Darkens what is neither the orc nor the portal on the left."""
    keep = Image.new("L", im.size, 0)
    draw = ImageDraw.Draw(keep)
    draw.polygon(ORC, fill=255)
    draw.ellipse((90, 90, 400, 930), fill=255)
    keep = keep.filter(ImageFilter.GaussianBlur(9))
    dark = ImageEnhance.Brightness(ImageEnhance.Color(im).enhance(0.8)).enhance(0.22)
    return Image.composite(im, dark, keep)


def disc(name, center, radius):
    """A round piece of the painting, on transparent ground."""
    im = Image.open(os.path.join("Art", "source", name + ".png")).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
    if name == "horde":
        im = dim_ground(im)
    mask = Image.new("L", (4096, 4096), 0)
    ImageDraw.Draw(mask).ellipse([2048 - radius * 4, 2048 - radius * 4, 2048 + radius * 4, 2048 + radius * 4], fill=255)
    cx, cy = center
    im = im.crop((cx - 512, cy - 512, cx + 512, cy + 512))
    im.putalpha(mask.resize((1024, 1024), Image.LANCZOS))
    return im.crop((512 - radius, 512 - radius, 512 + radius, 512 + radius))


def light(im):
    """Lifts the dark tones and the edges, which small sizes swallow."""
    alpha = im.getchannel("A")
    rgb = im.convert("RGB").point([round(255 * (v / 255) ** 0.72) for v in range(256)] * 3)
    rgb = ImageEnhance.Color(rgb).enhance(1.15).resize((256, 256), Image.LANCZOS)
    rgb = rgb.filter(ImageFilter.UnsharpMask(radius=5, percent=45, threshold=0)).convert("RGBA")
    rgb.putalpha(alpha.resize((256, 256), Image.LANCZOS))
    return rgb


def fade(im):
    """Lets the rim run out into whatever is behind. Glowing parts reach further
    out than the dark ground."""
    size = im.width
    axis = (np.arange(size) + 0.5) / size * 2 - 1
    far = np.hypot(axis[:, None], axis[None, :])
    glow = np.asarray(im.convert("RGB").filter(ImageFilter.GaussianBlur(size / 90))).max(axis=2) / 255.0
    start = 0.48 + 0.34 * np.clip((glow - 0.25) / 0.5, 0, 1)
    t = np.clip((0.99 - far) / (0.99 - start), 0, 1)
    alpha = np.asarray(im.getchannel("A")) * (t * t * (3 - 2 * t))
    im = im.copy()
    im.putalpha(Image.fromarray(alpha.astype(np.uint8)))
    return im


def tga(im, name, size):
    im.resize((size, size), Image.LANCZOS).save(os.path.join("Media", name + ".tga"))
    print("wrote", name)


def main():
    for name, center, radius, textures in PAINTINGS:
        im = disc(name, center, radius)
        if name != "logo":
            im = light(im)
        for texture, size in textures:
            tga(im if texture == "logo128" else fade(im), texture, size)
    page = disc("logo", (512, 512), 456)
    for size in (1024, 512, 400):
        page.resize((size, size), Image.LANCZOS).save(os.path.join("Art", "LayerWeaver-icon-%d.png" % size), optimize=True)


if __name__ == "__main__":
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    main()
