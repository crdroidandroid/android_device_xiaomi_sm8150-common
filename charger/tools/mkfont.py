#!/usr/bin/env python3
"""Render a TTF into a minui bitmap font: 96 ASCII cells (32..127) wide, 2 rows
(regular, bold), fixed cell size, 8-bit grayscale (alpha) PNG."""
import sys
from PIL import Image, ImageDraw, ImageFont

def load(path, size, weight):
    f = ImageFont.truetype(path, size)
    try:
        f.set_variation_by_axes([weight])
    except Exception:
        pass
    return f

def main(ttf, size, w_reg, w_bold, out, basis=None):
    """basis: characters that set the cell width (default all; digits for
    proportional display fonts, wider glyphs are clipped)."""
    size, w_reg, w_bold = int(size), int(w_reg), int(w_bold)
    fonts = [load(ttf, size, w_reg), load(ttf, size, w_bold)]
    chars = [chr(c) for c in range(32, 128)]
    asc, desc = fonts[1].getmetrics()
    cw = max(int(f.getlength(c) + 0.999) for f in fonts for c in (basis or chars)) + 2
    ch = asc + desc + 2
    img = Image.new("L", (cw * 96, ch * 2), 0)
    d = ImageDraw.Draw(img)
    for row, f in enumerate(fonts):
        for i, c in enumerate(chars):
            x = i * cw + (cw - f.getlength(c)) / 2
            d.text((x, row * ch + 1), c, font=f, fill=255)
    img.save(out, optimize=True)
    print(out, cw, ch)

if __name__ == "__main__":
    main(*sys.argv[1:])
