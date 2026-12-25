#!/usr/bin/env python3
"""Render icon.png (512) + icon.tga (256) for each addon. Pure Pillow,
supersampled 4x.

Module icons are drawn from the vector designs in their icon.svg
files. The core icon is the border-collie mascot: assets/skye.webp
head-cropped, circular-masked, gold ring (no icon.svg -- the webp is
the source of truth, documented in Skyes_WoWAssistant/README.md).

All icons are circular-safe: the minimap addon compartment masks
icons into a circle, so the design lives inside a gold ring on a
full-bleed background. Binaries are gitignored; release zips carry
icon.tga.
"""
import math
from pathlib import Path
from PIL import Image, ImageDraw

S = 4
W = 512 * S
ROOT = Path(__file__).resolve().parent.parent


def c(hex_color, a=255):
    h = hex_color.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (a,)


def pt(x, y):
    return (x * S, y * S)


def range_facing_alert():
    """Bear paw in an amber warning triangle, red distance arrow below,
    cyan turn arc for facing, range rings behind."""
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img, "RGBA")
    for y in range(512):  # dark vertical gradient background
        t = y / 511
        top, bot = (38, 27, 18), (16, 12, 9)
        col = tuple(int(top[i] + (bot[i] - top[i]) * t)
                    for i in range(3)) + (255,)
        d.line([(0, y * S), (W, y * S)], fill=col, width=S)
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([8 * S, 8 * S, 504 * S, 504 * S],
              outline=c("#c9973f"), width=12 * S)
    for r, alpha in ((168, 70), (122, 95), (78, 120)):  # range rings
        d.ellipse([pt(256 - r, 222 - r), pt(256 + r, 222 + r)],
                  outline=c("#e2483d", alpha), width=7 * S)
    # Facing: cyan turn arc with arrowhead, top right
    d.arc([pt(256 - 196, 222 - 196), pt(256 + 196, 222 + 196)],
          start=-58, end=38, fill=c("#57c8e8"), width=17 * S)
    ang = math.radians(38)
    ax, ay = 256 + 196 * math.cos(ang), 222 + 196 * math.sin(ang)
    tx, ty = -math.sin(ang), math.cos(ang)
    nx, ny = math.cos(ang), math.sin(ang)
    tip = (ax + 34 * tx, ay + 34 * ty)
    left = (ax - 16 * tx + 24 * nx, ay - 16 * ty + 24 * ny)
    right = (ax - 16 * tx - 24 * nx, ay - 16 * ty - 24 * ny)
    d.polygon([pt(*tip), pt(*left), pt(*right)], fill=c("#57c8e8"))
    # Warning triangle + bear paw
    tri = [pt(256, 84), pt(402, 336), pt(110, 336)]
    d.polygon(tri, fill=c("#f2a81d"))
    d.line(tri + [tri[0]], fill=c("#5a3205"), width=16 * S, joint="curve")
    inner = [pt(256, 122), pt(374, 322), pt(138, 322)]
    d.line(inner + [inner[0]], fill=c("#ffd35c"), width=6 * S, joint="curve")
    paw = c("#4a2a0e")
    d.ellipse([pt(256 - 56, 262 - 42), pt(256 + 56, 262 + 42)], fill=paw)
    for cx, cy, rx, ry in ((196, 206, 21, 30), (237, 186, 22, 32),
                           (279, 186, 22, 32), (318, 208, 21, 30)):
        d.ellipse([pt(cx - rx, cy - ry), pt(cx + rx, cy + ry)], fill=paw)
    # Distance: red double-headed arrow under the triangle
    y = 404
    d.line([pt(128, y), pt(384, y)], fill=c("#e2483d"), width=20 * S)
    d.polygon([pt(96, y), pt(150, y - 34), pt(150, y + 34)], fill=c("#e2483d"))
    d.polygon([pt(416, y), pt(362, y - 34), pt(362, y + 34)], fill=c("#e2483d"))
    for x in (196, 256, 316):
        d.line([pt(x, y - 22), pt(x, y + 22)], fill=c("#ffb3ab"), width=8 * S)
    return img


def tank_aggro_display():
    """Shield split green (on me) / red (not on me) with a bear paw."""
    img = Image.new("RGBA", (W, W), c("#14100c"))
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([8 * S, 8 * S, 504 * S, 504 * S],
              outline=c("#c9973f"), width=12 * S)
    shield = [(256, 84), (392, 128), (392, 252),
              (256, 428), (120, 252), (120, 128)]
    shield = [(x * S, y * S) for x, y in shield]
    d.polygon(shield, fill=c("#2e7d32"))
    right = [(256, 84), (392, 128), (392, 252), (256, 428)]
    d.polygon([(x * S, y * S) for x, y in right], fill=c("#b71c1c"))
    d.line(shield + [shield[0]], fill=c("#f5c542"), width=10 * S, joint="curve")
    d.line([(256 * S, 84 * S), (256 * S, 428 * S)],
           fill=c("#f5c542"), width=6 * S)
    paw = c("#2b1a08")
    d.ellipse([196 * S, 248 * S, 316 * S, 338 * S], fill=paw)
    for cx, cy, rx, ry in [(176, 216, 26, 36), (226, 188, 28, 40),
                           (282, 188, 28, 40), (330, 216, 26, 36)]:
        d.ellipse([(cx - rx) * S, (cy - ry) * S,
                   (cx + rx) * S, (cy + ry) * S], fill=paw)
    return img


def wo_w_assistant():
    """Border-collie mascot head crop from assets/skye.webp, circular
    mask + gold ring so it reads at minimap-button size."""
    src = Image.open(ROOT / "assets" / "skye.webp").convert("RGBA")
    # Head crop (source is 1600x1600, head centred upper-middle).
    crop = src.crop((470, 80, 1330, 940)).resize((W, W), Image.LANCZOS)
    img = Image.new("RGBA", (W, W), (20, 16, 12, 255))
    mask = Image.new("L", (W, W), 0)
    md = ImageDraw.Draw(mask)
    md.ellipse([8 * S, 8 * S, 504 * S, 504 * S], fill=255)
    img.paste(crop, (0, 0), mask)
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([8 * S, 8 * S, 504 * S, 504 * S],
              outline=c("#c9973f"), width=12 * S)
    return img



def death_log():
    """Skull on a ledger book with ruled lines and a red avoid stamp,
    gold ring -- mirrors Skyes_DeathLog/icon.svg."""
    img = Image.new("RGBA", (W, W), c("#14100c"))
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([8 * S, 8 * S, 504 * S, 504 * S],
              outline=c("#c9973f"), width=12 * S)
    # Ledger book
    d.rounded_rectangle([118 * S, 96 * S, 394 * S, 426 * S],
                        radius=18 * S, fill=c("#3a2a16"),
                        outline=c("#f5c542"), width=9 * S)
    d.rectangle([146 * S, 96 * S, 160 * S, 426 * S], fill=c("#c9973f"))
    for y, x2 in ((330, 356), (368, 356), (406, 308)):  # ruled lines
        d.line([pt(196, y), pt(x2, y)], fill=c("#8a6a34"), width=7 * S)
    # Skull
    bone = c("#e8ddc4")
    d.ellipse([pt(276 - 82, 212 - 76), pt(276 + 82, 212 + 76)], fill=bone)
    d.rounded_rectangle([238 * S, 262 * S, 314 * S, 308 * S],
                        radius=12 * S, fill=bone)
    dark = c("#241a0e")
    d.ellipse([pt(244 - 19, 216 - 24), pt(244 + 19, 216 + 24)], fill=dark)
    d.ellipse([pt(308 - 19, 216 - 24), pt(308 + 19, 216 + 24)], fill=dark)
    d.polygon([pt(276, 238), pt(262, 266), pt(290, 266)], fill=dark)
    for x in (256, 276, 296):  # teeth
        d.line([pt(x, 282), pt(x, 302)], fill=dark, width=6 * S)
    # Red avoid stamp
    d.ellipse([pt(356 - 34, 150 - 34), pt(356 + 34, 150 + 34)],
              outline=c("#e2483d"), width=10 * S)
    d.line([pt(334, 128), pt(378, 172)], fill=c("#e2483d"), width=10 * S)
    return img


def city_plates():
    """City skyline under a crossed-out nameplate bar, gold ring --
    mirrors Skyes_CityPlates/icon.svg."""
    img = Image.new("RGBA", (W, W), c("#14100c"))
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([8 * S, 8 * S, 504 * S, 504 * S],
              outline=c("#c9973f"), width=12 * S)
    for x, y, w, h in ((96, 250, 72, 176), (178, 190, 84, 236),
                       (272, 230, 68, 196), (350, 276, 66, 150)):
        d.rectangle([pt(x, y), pt(x + w, y + h)], fill=c("#3a2a16"),
                    outline=c("#f5c542"), width=8 * S)
    d.polygon([pt(220, 120), pt(178, 190), pt(262, 190)],
              fill=c("#8a6a34"))
    for x, y in ((116, 286), (204, 232), (232, 286), (296, 272),
                 (374, 312)):
        d.rectangle([pt(x, y), pt(x + 16, y + 22)], fill=c("#f5c542"))
    d.rounded_rectangle([pt(126, 96), pt(386, 140)], radius=10 * S,
                        fill=c("#20242c"), outline=c("#e8ddc4"),
                        width=7 * S)
    d.rounded_rectangle([pt(142, 110), pt(292, 126)], radius=6 * S,
                        fill=c("#3fae5a"))
    d.line([pt(116, 82), pt(396, 154)], fill=c("#e2483d"),
           width=16 * S)
    return img


ADDONS = {
    "Skyes_WoWAssistant": wo_w_assistant,
    "Skyes_RangeFacingAlert": range_facing_alert,
    "Skyes_TankAggroDisplay": tank_aggro_display,
    "Skyes_DeathLog": death_log,
    "Skyes_CityPlates": city_plates,
}


def main():
    for addon, render in ADDONS.items():
        img = render().resize((512, 512), Image.LANCZOS)
        img.save(ROOT / addon / "icon.png")
        img.resize((256, 256), Image.LANCZOS).save(
            ROOT / addon / "icon.tga", compression=None)
        print(f"wrote {addon}/icon.png and {addon}/icon.tga")


if __name__ == "__main__":
    main()
