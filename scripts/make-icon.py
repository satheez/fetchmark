# Draws the Fetchmark logo (a bookmark with a play button, on burgundy) and saves it everywhere it is used:
# assets, the Mac app and the Windows app. Needs Pillow.
#   python3 scripts/make-icon.py
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

BURGUNDY, PAPER = (107, 29, 46, 255), (251, 251, 252, 255)
ROOT = Path(__file__).resolve().parent.parent
K = 4                   # drawn four times larger, then made smaller for smooth edges
SIZE, MARGIN = 1024 * K, 100 * K
UNIT = (SIZE - 2 * MARGIN) / 26   # the logo is drawn on a 26 by 26 grid


def at(*points):
    return [(MARGIN + x * UNIT, MARGIN + y * UNIT) for x, y in points]


box, radius = [MARGIN, MARGIN, SIZE - MARGIN, SIZE - MARGIN], 6 * UNIT

shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle([box[0], box[1] + 12 * K, box[2], box[3] + 12 * K], radius=radius, fill=(29, 32, 35, 80))
icon = shadow.filter(ImageFilter.GaussianBlur(16 * K))

draw = ImageDraw.Draw(icon)
draw.rounded_rectangle(box, radius=radius, fill=BURGUNDY)
draw.polygon(at((8.5, 6), (17.5, 6), (17.5, 20.2), (13, 16.9), (8.5, 20.2)), fill=PAPER)
draw.polygon(at((11.6, 9), (11.6, 13.8), (15.4, 11.4)), fill=BURGUNDY)

icon = icon.resize((1024, 1024), Image.LANCZOS)
for path in ("assets/AppIcon.png", "mac/Resources/AppIcon.png"):
    icon.save(ROOT / path, optimize=True)

# Windows icons fill their square, so the margin and the shadow come off.
inner = icon.crop((100, 100, 924, 924))
mask = Image.new("L", (824 * K, 824 * K), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, 824 * K - 1, 824 * K - 1], radius=radius, fill=255)
inner.putalpha(mask.resize(inner.size, Image.LANCZOS))
windows = ROOT / "windows/Fetchmark/Assets"
inner.resize((256, 256), Image.LANCZOS).save(windows / "AppIcon.png", optimize=True)
inner.save(windows / "AppIcon.ico", sizes=[(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 128, 256)])
