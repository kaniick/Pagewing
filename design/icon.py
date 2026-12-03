"""Original Pagewing artwork: open book with amber wings on a deep teal tile."""
import math
from PIL import Image, ImageDraw, ImageFilter, ImageFont

S = 4096  # supersampled, downsampled at the end

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))
def hexc(h): h = h.lstrip('#'); return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))

def background(size, top, bottom):
    img = Image.new('RGB', (size, size))
    px = img.load()
    a, b = hexc(top), hexc(bottom)
    for y in range(size):
        for x in range(0, size):
            t = min(1, max(0, (x * 0.35 + y * 0.9) / (size * 1.25)))
            px[x, y] = lerp(a, b, t)
    return img

def feather(draw, base, angle, length, width, color, ribs=None):
    # A rounded teardrop feather from base point along angle (degrees).
    ang = math.radians(angle)
    dx, dy = math.cos(ang), math.sin(ang)
    nx, ny = -dy, dx
    pts = []
    steps = 60
    for i in range(steps + 1):
        t = i / steps
        w = width * math.sin(math.pi * min(1, t * 1.05)) ** 0.8 * (1 - 0.35 * t)
        pts.append((base[0] + dx * length * t + nx * w, base[1] + dy * length * t + ny * w))
    for i in range(steps, -1, -1):
        t = i / steps
        w = width * math.sin(math.pi * min(1, t * 1.05)) ** 0.8 * (1 - 0.35 * t)
        pts.append((base[0] + dx * length * t - nx * w * 0.55, base[1] + dy * length * t - ny * w * 0.55))
    draw.polygon(pts, fill=color)
    if ribs:
        draw.line([base, (base[0] + dx * length * 0.92, base[1] + dy * length * 0.92)], fill=ribs, width=int(width * 0.12))

def art(size_px, with_bg=True):
    img = background(S, '#1E8CAA', '#0C4559') if with_bg else Image.new('RGBA', (S, S), (0, 0, 0, 0))
    img = img.convert('RGBA')
    # soft glow behind the book
    glow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([S * 0.18, S * 0.2, S * 0.82, S * 0.84], fill=(255, 236, 190, 70))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.06))
    img.alpha_composite(glow)

    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, spine_y = S * 0.5, S * 0.47
    amber, amber_d, cream = hexc('#F5B83D'), hexc('#E08E1B'), hexc('#FFE7A8')
    # wings: three feathers each side, fanning up and out from behind the spine
    for side in (-1, 1):
        for k, (ang, ln, wd, col) in enumerate([(-28, 0.36, 0.085, amber_d), (-52, 0.38, 0.09, amber), (-76, 0.33, 0.08, cream)]):
            a = ang if side == 1 else 180 - ang
            feather(d, (cx + side * S * 0.05, spine_y + S * 0.02), a, S * ln, S * wd, col + (255,))
    # book shadow
    sh = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    sd.ellipse([S * 0.2, S * 0.76, S * 0.8, S * 0.83], fill=(0, 20, 30, 90))
    sh = sh.filter(ImageFilter.GaussianBlur(S * 0.02))
    img.alpha_composite(sh)
    img.alpha_composite(layer)

    book = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    b = ImageDraw.Draw(book)
    white, page_edge = (255, 255, 255, 255), hexc('#D7ECF2') + (255,)
    def page(side):
        pts = []
        # curved top edge from spine outward, straight-ish outer edge, curved bottom to spine
        for i in range(41):
            t = i / 40
            x = cx + side * S * 0.30 * t
            y = spine_y + S * 0.035 - S * 0.06 * math.sin(math.pi * t * 0.9) + S * 0.02 * t
            pts.append((x, y))
        for i in range(40, -1, -1):
            t = i / 40
            x = cx + side * S * 0.30 * t
            y = spine_y + S * 0.29 - S * 0.045 * math.sin(math.pi * t * 0.9) + S * 0.02 * t
            pts.append((x, y))
        return pts
    for side in (-1, 1):
        # page block thickness
        thick = [(x, y + S * 0.022) for x, y in page(side)]
        b.polygon(thick, fill=page_edge)
        b.polygon(page(side), fill=white)
        # text lines
        for j in range(4):
            y0 = spine_y + S * (0.085 + j * 0.045)
            x0, x1 = cx + side * S * 0.06, cx + side * S * (0.24 - (0.06 if j == 3 else 0))
            lo, hi = sorted((x0, x1))
            b.rounded_rectangle([lo, y0 - S * 0.008 + (S * 0.012 if side else 0) * 0, hi, y0 + S * 0.008], radius=S * 0.008,
                                fill=hexc('#BFDCE6') + (255,))
    b.line([(cx, spine_y + S * 0.03), (cx, spine_y + S * 0.315)], fill=hexc('#9CC8D6') + (255,), width=int(S * 0.008))
    img.alpha_composite(book)
    # small star sparkle
    st = ImageDraw.Draw(img)
    def star(x, y, r, col):
        pts = []
        for i in range(10):
            a = -math.pi / 2 + i * math.pi / 5
            rr = r if i % 2 == 0 else r * 0.45
            pts.append((x + rr * math.cos(a), y + rr * math.sin(a)))
        st.polygon(pts, fill=col)
    star(S * 0.5, S * 0.2, S * 0.05, hexc('#FFD66B') + (255,))
    star(S * 0.76, S * 0.27, S * 0.022, (255, 255, 255, 230))
    star(S * 0.25, S * 0.3, S * 0.018, (255, 255, 255, 200))
    return img.resize((size_px, size_px), Image.LANCZOS)

if __name__ == '__main__':
    import os, sys
    out = sys.argv[1]
    icon = art(1024).convert('RGB')  # app icon must be opaque
    icon.save(os.path.join(out, 'icon-1024.png'))
    art(1024).save(os.path.join(out, 'logomark-1024.png'))
