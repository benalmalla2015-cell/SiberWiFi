# -*- coding: utf-8 -*-
"""
Saiber WiFi - App Icon Generator
Deep-navy field (#232869 sampled) + white tapered WiFi mark (#EAECF7 sampled).
Outputs: master 1024, rounded preview, Play Store 512, mipmap set,
adaptive-icon foreground/background.
"""
import math, os
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 4
OUT = r"C:\Users\HP\Desktop\saiberwifi\testapp\cyber_client_app\assets\icon"
os.makedirs(OUT, exist_ok=True)

NAVY_INNER = (42, 47, 120)
NAVY_OUTER = (28, 32, 86)
WHITE      = (234, 236, 247)
SHADOW     = (14, 17, 50)

# ---- authored mark geometry on a 1024 grid ---------------------------------
APEX   = (512.0, 770.0)
RADII  = (195.0, 365.0, 535.0)
W_MID  = 102.0     # stroke at arc centre
W_TIP  = 66.0      # stroke at rounded tips (fluid taper)
SPAN   = 47.0      # half-angle from vertical
DOT_R  = 56.0
# mark bounding box (authored units)
_MARK_TOP    = APEX[1] - (RADII[-1] + W_MID / 2)          # 184
_MARK_BOTTOM = APEX[1] + DOT_R                             # 826
_MARK_CX, _MARK_CY = APEX[0], (_MARK_TOP + _MARK_BOTTOM) / 2  # (512, 505)
_MARK_HALF_DIAG = math.hypot((RADII[-1] + W_TIP / 2) * math.sin(math.radians(SPAN)),
                             _MARK_CY - _MARK_TOP)          # ~432

def lerp(a, b, t):
    return a + (b - a) * t

def _dir(a):
    ar = math.radians(a)
    return (math.cos(ar), math.sin(ar))

def sector_polygon(apex, r, w_mid, w_tip, a0, a1, n=140):
    mid, half = (a0 + a1) / 2.0, (a1 - a0) / 2.0
    def w(a):
        return w_tip + (w_mid - w_tip) * math.cos((a - mid) / half * math.pi / 2)
    def pt(rr, a):
        dx, dy = _dir(a)
        return (apex[0] + rr * dx, apex[1] + rr * dy)
    pts = [pt(r + w(a0 + (a1 - a0) * i / n) / 2, a0 + (a1 - a0) * i / n)
           for i in range(n + 1)]                                   # outer edge
    ce, cs = pt(r, a1), pt(r, a0)
    for i in range(1, 25):                                          # end cap
        dx, dy = _dir(a1 + 180 * i / 24)
        pts.append((ce[0] + w_tip / 2 * dx, ce[1] + w_tip / 2 * dy))
    pts += [pt(r - w(a0 + (a1 - a0) * i / n) / 2, a0 + (a1 - a0) * i / n)
            for i in range(n, -1, -1)]                              # inner edge
    for i in range(1, 25):                                          # start cap
        dx, dy = _dir(a0 + 180 + 180 * i / 24)
        pts.append((cs[0] + w_tip / 2 * dx, cs[1] + w_tip / 2 * dy))
    return pts

def mark_layer(size, scale=1.0, cy_frac=0.5):
    """Transparent layer with the mark, authored grid scaled by `scale`,
    mark optical centre placed at (size/2, cy_frac*size)."""
    lay = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    k = size / 1024.0 * scale
    tx = size / 2 - _MARK_CX * k
    ty = cy_frac * size - _MARK_CY * k
    apex = (APEX[0] * k + tx, APEX[1] * k + ty)
    for r in RADII:
        d.polygon(sector_polygon(apex, r * k, W_MID * k, W_TIP * k,
                                 270 - SPAN, 270 + SPAN),
                  fill=WHITE + (255,))
    dr = DOT_R * k
    d.ellipse([apex[0] - dr, apex[1] - dr, apex[0] + dr, apex[1] + dr],
              fill=WHITE + (255,))
    return lay

def make_background(size):
    grad = Image.radial_gradient('L').resize((size, size), Image.BICUBIC)
    return Image.composite(Image.new('RGB', (size, size), NAVY_OUTER),
                           Image.new('RGB', (size, size), NAVY_INNER), grad)

def silhouette(mark, color=SHADOW):
    sil = Image.new('RGBA', mark.size, color + (0,))
    sil.putalpha(mark.split()[3])
    return sil

def build_master(size=1024):
    ss = size * S
    bg = make_background(ss).convert('RGBA')
    mark = mark_layer(ss, scale=0.80)
    # soft drop shadow
    sh = silhouette(mark)
    sh.putalpha(sh.split()[3].point(lambda a: int(a * 0.30)))
    sh = ImageChops.offset(sh, 0, int(ss * 0.014))
    sh = sh.filter(ImageFilter.GaussianBlur(ss * 0.008))
    bg.alpha_composite(sh)
    bg.alpha_composite(mark)
    return bg.resize((size, size), Image.LANCZOS)

def rounded(img, frac=0.225):
    size = img.size[0]
    m = Image.new('L', (size * S, size * S), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        [0, 0, size * S - 1, size * S - 1], int(size * S * frac), fill=255)
    m = m.resize((size, size), Image.LANCZOS)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(img, (0, 0), m)
    return out

# ---- outputs ------------------------------------------------------------------
master = build_master(1024)
master.save(os.path.join(OUT, 'icon_master_1024.png'))
rounded(master, 0.225).save(os.path.join(OUT, 'icon_rounded_1024.png'))
master.resize((512, 512), Image.LANCZOS).save(
    os.path.join(OUT, 'ic_launcher-playstore.png'))

for name, px in [('mipmap-xxxhdpi', 192), ('mipmap-xxhdpi', 144),
                 ('mipmap-xhdpi', 96), ('mipmap-hdpi', 72),
                 ('mipmap-mdpi', 48)]:
    d = os.path.join(OUT, name)
    os.makedirs(d, exist_ok=True)
    master.resize((px, px), Image.LANCZOS).save(
        os.path.join(d, 'ic_launcher.png'))
    rounded(master.resize((px, px), Image.LANCZOS)).save(
        os.path.join(d, 'ic_launcher_round.png'))

# adaptive icon: foreground mark kept inside the 66% safe circle
fg_scale = 0.32 * 1024 / _MARK_HALF_DIAG          # <= safe radius 33%
mark_layer(432, scale=min(fg_scale, 0.78), cy_frac=0.52).save(
    os.path.join(OUT, 'ic_launcher_foreground.png'))
make_background(432).save(os.path.join(OUT, 'ic_launcher_background.png'))

print('done ->', OUT)
