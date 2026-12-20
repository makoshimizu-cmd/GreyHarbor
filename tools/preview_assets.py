# -*- coding: utf-8 -*-
import os
from PIL import Image, ImageDraw

ROOT = r"D:\GreyHarbor\assets\art"
OUT = r"D:\GreyHarbor\tools\preview"
os.makedirs(OUT, exist_ok=True)


def sheet(folder, out, cols=8, cell=200, bg=(40, 44, 46)):
    path = os.path.join(ROOT, folder)
    files = sorted(f for f in os.listdir(path) if f.endswith(".png"))
    rows = (len(files) + cols - 1) // cols
    im = Image.new("RGB", (cols * cell, rows * (cell + 18) + 24), bg)
    d = ImageDraw.Draw(im)
    d.text((6, 6), "%s (%d)" % (folder, len(files)), fill=(255, 220, 120))
    for i, f in enumerate(files):
        s = Image.open(os.path.join(path, f)).convert("RGBA")
        s.thumbnail((cell - 10, cell - 10), Image.LANCZOS)
        x = (i % cols) * cell
        y = (i // cols) * (cell + 18) + 24
        im.paste(s, (x + (cell - s.width) // 2, y + (cell - s.height) // 2), s)
        d.text((x + 3, y + cell + 3), f, fill=(210, 210, 210))
    im.save(os.path.join(OUT, out))
    print(out, im.size)


sheet("props", "dp_props.png", cols=7, cell=230)
sheet("char", "dp_chars.png", cols=7, cell=250)
sheet("icons", "dp_icons.png", cols=10, cell=150)
sheet("fx", "dp_fx.png", cols=7, cell=180)
