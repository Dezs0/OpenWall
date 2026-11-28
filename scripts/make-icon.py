#!/usr/bin/env python3
"""Draws OpenWall's app icon (Resources/AppIcon.png, 1024x1024). Original artwork, MIT."""
import math
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 1024
out = sys.argv[1] if len(sys.argv) > 1 else "Resources/AppIcon.png"

# macOS icon grid: 824px rounded square centred on a 1024 canvas.
inset = 100
size = S - 2 * inset
radius = 185

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

# Background: diagonal gradient from deep indigo to teal.
bg = Image.new("RGB", (S, S))
px = bg.load()
c1, c2, c3 = (38, 22, 92), (96, 54, 196), (30, 190, 200)
for y in range(S):
    for x in range(S):
        t = (x * 0.45 + (S - y) * 0.55) / S
        px[x, y] = lerp(c1, c2, t / 0.6) if t < 0.6 else lerp(c2, c3, (t - 0.6) / 0.4)

# Soft glowing blobs, like the animated gradient wallpaper.
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
g = ImageDraw.Draw(glow)
for cx, cy, r, col in [
    (330, 360, 260, (255, 110, 150, 150)),
    (720, 690, 300, (60, 230, 220, 140)),
    (690, 300, 200, (255, 190, 90, 110)),
]:
    g.ellipse((cx - r, cy - r, cx + r, cy + r), fill=col)
glow = glow.filter(ImageFilter.GaussianBlur(110))
bg = Image.alpha_composite(bg.convert("RGBA"), glow)

# Waves across the lower half.
waves = Image.new("RGBA", (S, S), (0, 0, 0, 0))
w = ImageDraw.Draw(waves)
for i, (base, amp, alpha) in enumerate([(640, 46, 70), (700, 40, 95), (760, 34, 130)]):
    pts = []
    for x in range(0, S + 8, 8):
        y = base + amp * math.sin(x / S * math.pi * 2.2 + i * 1.3)
        pts.append((x, y))
    pts += [(S, S), (0, S)]
    w.polygon(pts, fill=(255, 255, 255, alpha))
bg = Image.alpha_composite(bg, waves)

# Clip to the rounded square.
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle((inset, inset, S - inset, S - inset), radius=radius, fill=255)
icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))
icon.paste(bg, (0, 0), mask)

# Subtle inner highlight on the top edge.
hl = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(hl).rounded_rectangle(
    (inset + 2, inset + 2, S - inset - 2, S - inset - 2), radius=radius, outline=(255, 255, 255, 60), width=4
)
icon = Image.alpha_composite(icon, hl)

# Drop shadow under the shape.
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle(
    (inset, inset + 18, S - inset, S - inset + 18), radius=radius, fill=(0, 0, 0, 110)
)
shadow = shadow.filter(ImageFilter.GaussianBlur(22))
final = Image.alpha_composite(shadow, icon)

# Play symbol in the centre.
d = ImageDraw.Draw(final)
cx, cy, r = 512, 470, 120
d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 255, 255, 235))
tri = [(cx - 38, cy - 62), (cx - 38, cy + 62), (cx + 66, cy)]
d.polygon(tri, fill=(70, 40, 160, 255))

final.save(out)
print("wrote", out)
