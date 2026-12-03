import json, os, sys
from PIL import Image, ImageDraw, ImageFont
FONT = '/workspace/pagewing/Pagewing/Resources/Fonts/Lexend-Bold.ttf'

def wordmark(color, accent, h=180):
    f = ImageFont.truetype(FONT, int(h * 0.78))
    tmp = ImageDraw.Draw(Image.new('RGBA', (10, 10)))
    a = 'Page'; b = 'wing'
    wa = tmp.textlength(a, font=f); wb = tmp.textlength(b, font=f)
    W = int(wa + wb + h * 0.1)
    img = Image.new('RGBA', (W, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.text((0, h * 0.5), a, font=f, fill=color, anchor='lm')
    d.text((wa, h * 0.5), b, font=f, fill=accent, anchor='lm')
    return img

out = sys.argv[1]
light = wordmark('#166A84', '#E39A1E')
dark = wordmark('#ECE6D6', '#E8B44A')
light.save(os.path.join(out, 'wordmark-light.png'))
dark.save(os.path.join(out, 'wordmark-dark.png'))
