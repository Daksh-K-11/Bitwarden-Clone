"""Renders the Citadel mark (battlemented shield with a keyhole) to PNG.

Single source of truth for the geometry, mirrored in
frontend/lib/app/ui/logo.dart. Run from the repo root:

    venv/Scripts/python tools/make_logo.py [preview.png]
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

BRAND = (49, 80, 212)        # cobalt  #3150D4
BRAND_TOP = (58, 91, 222)    # +~6% lightness: light falling from above
BRAND_BOTTOM = (44, 72, 198)
MARK_TOP = (255, 255, 255)
MARK_BOTTOM = (234, 238, 252)  # barely-there cool fade
SHADOW = (12, 22, 78)
WHITE = (255, 255, 255)


def cubic(p0, p1, p2, p3, n=48):
    out = []
    for i in range(1, n + 1):
        t = i / n
        u = 1 - t
        out.append((
            u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0],
            u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1],
        ))
    return out


def shield_points():
    """Unit-square outline (0..1), clockwise from the top-left merlon."""
    top, notch = 0.15, 0.245
    l, r = 0.20, 0.80
    pts = [
        (l, top), (0.335, top), (0.335, notch), (0.43, notch), (0.43, top),
        (0.57, top), (0.57, notch), (0.665, notch), (0.665, top), (r, top),
        (r, 0.52),
    ]
    pts += cubic((r, 0.52), (r, 0.72), (0.645, 0.825), (0.5, 0.885))
    pts += cubic((0.5, 0.885), (0.355, 0.825), (l, 0.72), (l, 0.52))
    return pts


KEY_C, KEY_R = (0.5, 0.475), 0.075
KEY_STEM = [(0.474, 0.50), (0.526, 0.50), (0.546, 0.685), (0.454, 0.685)]


def mark_mask(size, scale=1.0, offset=(0.0, 0.0)):
    """L-mode mask of the mark drawn in a size x size canvas (supersampled)."""
    ss = 4
    S = size * ss
    m = Image.new('L', (S, S), 0)
    d = ImageDraw.Draw(m)

    def tx(p):
        x = (p[0] - 0.5) * scale + 0.5 + offset[0]
        y = (p[1] - 0.5) * scale + 0.5 + offset[1]
        return (x * S, y * S)

    d.polygon([tx(p) for p in shield_points()], fill=255)
    cx, cy = tx(KEY_C)
    r = KEY_R * scale * S
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=0)
    d.polygon([tx(p) for p in KEY_STEM], fill=0)
    return m.resize((size, size), Image.LANCZOS)


def rounded_bg(size, color, radius_frac=0.0):
    ss = 4
    S = size * ss
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if radius_frac:
        d.rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * radius_frac), fill=color + (255,))
    else:
        d.rectangle([0, 0, S, S], fill=color + (255,))
    return img.resize((size, size), Image.LANCZOS)


def vgradient(size, top, bottom):
    g = Image.new('RGBA', (1, 256))
    for y in range(256):
        t = y / 255
        g.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,))
    return g.resize((size, size), Image.BILINEAR)


def gradient_tile(size, radius_frac):
    tile = rounded_bg(size, (0, 0, 0), radius_frac)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(vgradient(size, BRAND_TOP, BRAND_BOTTOM), (0, 0), tile.split()[3])
    return out


def lifted_mark(size, mask, top=MARK_TOP, bottom=MARK_BOTTOM, shadow_alpha=0.22):
    """Mark with a faint vertical fade and an extremely soft drop shadow."""
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    sh = mask.filter(ImageFilter.GaussianBlur(max(1, size * 0.022)))
    sh = sh.point(lambda v: int(v * shadow_alpha))
    shadow = Image.new('RGBA', (size, size), SHADOW + (255,))
    out.paste(shadow, (0, max(1, round(size * 0.014))), sh)
    out.alpha_composite(_masked(vgradient(size, top, bottom), mask))
    return out


def _masked(img, mask):
    out = Image.new('RGBA', img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def solid(size, color, mask):
    layer = Image.new('RGBA', (size, size), color + (255,))
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(layer, (0, 0), mask)
    return out


def write_android(res):
    # Adaptive icon layers: 108dp canvas, mark kept inside the 66dp safe zone.
    for d, px in {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}.items():
        mask = mark_mask(px, scale=0.56, offset=(0, 0.012))
        os.makedirs(f'{res}/mipmap-{d}', exist_ok=True)
        lifted_mark(px, mask).save(f'{res}/mipmap-{d}/ic_launcher_foreground.png')
        solid(px, WHITE, mask).save(f'{res}/mipmap-{d}/ic_launcher_monochrome.png')
        os.makedirs(f'{res}/drawable-{d}', exist_ok=True)
        vgradient(px, BRAND_TOP, BRAND_BOTTOM).convert('RGB').save(f'{res}/drawable-{d}/ic_launcher_background.png')
    # Legacy square icons (pre-Android 8): rounded tile + mark.
    for d, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        bg = gradient_tile(px, 0.22)
        bg.alpha_composite(lifted_mark(px, mark_mask(px, scale=0.78, offset=(0, 0.015))))
        bg.save(f'{res}/mipmap-{d}/ic_launcher.png')
    # Splash mark (Android 12+ animated-icon slot uses the foreground; this is
    # the pre-12 launch_background bitmap).
    for d, px in {'mdpi': 96, 'hdpi': 144, 'xhdpi': 192, 'xxhdpi': 288, 'xxxhdpi': 384}.items():
        os.makedirs(f'{res}/drawable-{d}', exist_ok=True)
        solid(px, BRAND, mark_mask(px, scale=0.9)).save(f'{res}/drawable-{d}/splash_mark.png')


if __name__ == '__main__':
    if len(sys.argv) > 1:
        sheet = Image.new('RGBA', (900, 320), (246, 246, 243, 255))
        icon = gradient_tile(256, 0.22)
        icon.alpha_composite(lifted_mark(256, mark_mask(256, scale=0.78, offset=(0, 0.015))))
        sheet.alpha_composite(icon, (32, 32))
        dark = rounded_bg(256, (20, 21, 25), 0.22)
        dark.alpha_composite(solid(256, (138, 162, 255), mark_mask(256, scale=0.6)))
        sheet.alpha_composite(dark, (320, 32))
        small = gradient_tile(64, 0.22)
        small.alpha_composite(lifted_mark(64, mark_mask(64, scale=0.78, offset=(0, 0.015))))
        sheet.alpha_composite(small, (620, 32))
        sheet.alpha_composite(solid(160, (21, 23, 28), mark_mask(160)), (700, 120))
        sheet.save(sys.argv[1])
    else:
        write_android('frontend/android/app/src/main/res')
        print('android icons written')
