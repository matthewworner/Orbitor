#!/usr/bin/env python3
"""Tile preview frames into one labelled contact sheet: contact_sheet.py <framesDir> [cols=3] [thumbWidth=640]"""
import sys, pathlib
from PIL import Image, ImageDraw

d = pathlib.Path(sys.argv[1])
cols = int(sys.argv[2]) if len(sys.argv) > 2 else 3
tw = int(sys.argv[3]) if len(sys.argv) > 3 else 640
frames = sorted(p for p in d.glob("frame_*.png"))
if not frames:
    sys.exit(f"no frames in {d}")
first = Image.open(frames[0])
th = round(first.height * tw / first.width)
rows = -(-len(frames) // cols)
sheet = Image.new("RGB", (cols * tw, rows * th), (40, 40, 40))
draw = ImageDraw.Draw(sheet)
for i, p in enumerate(frames):
    x, y = (i % cols) * tw, (i // cols) * th
    sheet.paste(Image.open(p).convert("RGB").resize((tw, th), Image.LANCZOS), (x, y))
    draw.text((x + 6, y + 4), p.stem.split("_")[-1], fill=(255, 0, 255))
out = d / "contact_sheet.jpg"
sheet.save(out, quality=85)
print(out)
