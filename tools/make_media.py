#!/usr/bin/env python3
"""Dibuja las texturas de DealScout (carpeta Media/). Requiere Pillow.
Todo es blanco sobre transparente: el color lo pone Style.lua, así que cambiar la paleta no obliga a redibujar.
Uso: python3 tools/make_media.py   (desde la carpeta del addon)"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageChops

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Media")
os.makedirs(OUT, exist_ok=True)
SS = 16  # se dibuja a 16x y se reduce: bordes suaves


def save(mask, name):
    im = Image.new("RGBA", mask.size, (255, 255, 255, 0))
    im.putalpha(mask)
    im.save(os.path.join(OUT, name + ".tga"), compression="tga_rle")


def shape(size, draw):
    big = Image.new("L", (size[0] * SS, size[1] * SS), 0)
    draw(ImageDraw.Draw(big))
    return big.resize(size, Image.LANCZOS)


def rounded(size, r):
    return shape((size, size), lambda d: d.rounded_rectangle((0, 0, size * SS - 1, size * SS - 1), r * SS, fill=255))


# Rectángulos redondeados que se estiran por trozos (márgenes en Style.lua)
save(rounded(32, 6), "round")
save(rounded(16, 3), "round3")
save(shape((32, 16), lambda d: d.rounded_rectangle((0, 0, 32 * SS - 1, 16 * SS - 1), 8 * SS, fill=255)), "pill")
save(shape((16, 16), lambda d: d.ellipse((SS, SS, 15 * SS, 15 * SS), fill=255)), "dot")

# Sombra: rectángulo desenfocado
sh = Image.new("L", (64, 64), 0)
ImageDraw.Draw(sh).rounded_rectangle((16, 16, 47, 47), 6, fill=255)
save(sh.filter(ImageFilter.GaussianBlur(6)), "shadow")

# Iconos: hoja de 128x128 con 4x4 casillas de 32 (el orden, en S.ICONS de Style.lua)
W = 2.6  # grosor del trazo


class Pen:
    def __init__(self):
        self.im = Image.new("L", (32 * SS, 32 * SS), 0)
        self.d = ImageDraw.Draw(self.im)

    def line(self, *pts, w=W, fill=255):
        p = [(x * SS, y * SS) for x, y in pts]
        self.d.line(p, fill=fill, width=int(w * SS), joint="curve")
        for x, y in p:
            r = w * SS / 2
            self.d.ellipse((x - r, y - r, x + r, y + r), fill=fill)

    def poly(self, *pts, w=W):
        self.line(*pts, pts[0], w=w)

    def solid(self, *pts, fill=255):
        self.d.polygon([(x * SS, y * SS) for x, y in pts], fill=fill)

    def circle(self, x, y, r, w=W, solid=False, fill=255):
        b = [(x - r) * SS, (y - r) * SS, (x + r) * SS, (y + r) * SS]
        if solid:
            self.d.ellipse(b, fill=fill)
        else:
            self.d.ellipse(b, outline=fill, width=int(w * SS))

    def arc(self, x, y, r, a, b, w=W):
        self.d.arc([(x - r) * SS, (y - r) * SS, (x + r) * SS, (y + r) * SS], a, b, fill=255, width=int(w * SS))

    def box(self, x0, y0, x1, y1, r=2, w=W, solid=False):
        b = (x0 * SS, y0 * SS, x1 * SS, y1 * SS)
        if solid:
            self.d.rounded_rectangle(b, r * SS, fill=255)
        else:
            self.d.rounded_rectangle(b, r * SS, outline=255, width=int(w * SS))


def deals(p):  # etiqueta de precio
    p.poly((5, 5), (16, 5), (27, 16), (16, 27), (5, 16))
    p.circle(11, 11, 2.2, solid=True)


def watch(p):  # ojo
    p.arc(16, 24, 15, 212, 328)
    p.arc(16, 8, 15, 32, 148)
    p.circle(16, 16, 4, solid=True)


def invest(p):  # tarta con una porción fuera
    p.arc(15, 17, 11, 0, 270)
    p.line((15, 17), (15, 7.2))
    p.line((15, 17), (24.8, 17))
    p.d.pieslice([9 * SS, 3 * SS, 29 * SS, 23 * SS], 270, 360, fill=255)


def bags(p):  # bolsa
    p.box(5, 11, 27, 27, 4)
    p.arc(16, 11, 5.5, 180, 360)
    p.line((11, 17), (21, 17))


def auctions(p):  # mazo
    p.line((10, 22), (19, 13), w=3)
    p.line((5, 27), (10, 22), w=4)
    p.solid((13, 9), (19, 3), (29, 13), (23, 19))
    p.line((16, 28), (27, 28))


def craft(p):  # yunque
    p.solid((3, 9), (28, 9), (28, 13), (20, 16), (20, 20), (24, 24), (24, 27), (8, 27), (8, 24), (12, 20), (12, 16), (6, 14))


def ledger(p):  # línea que sube
    p.line((4, 5), (4, 27), (28, 27))
    p.line((9, 21), (14, 15), (19, 18), (27, 8))
    p.line((21, 8), (27, 8), (27, 14))


def wealth(p):  # monedas apiladas
    for y in (23, 17, 11):
        p.box(5, y, 21, y + 4.5, 2.2, solid=True)
    p.circle(23, 9, 5)


def history(p):  # reloj
    p.circle(16, 16, 12)
    p.line((16, 9), (16, 16), (21, 19))


def settings(p):  # deslizadores
    for y, x in ((7, 20), (16, 11), (25, 22)):
        p.line((4, y), (28, y), w=2.2)
        p.circle(x, y, 3.8, solid=True)


def close(p):
    p.line((9, 9), (23, 23), w=2.8)
    p.line((23, 9), (9, 23), w=2.8)


def search(p):
    p.circle(14, 14, 9)
    p.line((21, 21), (28, 28), w=3)


def up(p):
    p.solid((16, 9), (26, 22), (6, 22))


def down(p):
    p.solid((16, 23), (26, 10), (6, 10))


def check(p):
    p.line((6, 17), (13, 24), (26, 9), w=3.4)


def menu(p):  # plegar el menú
    p.box(4, 6, 28, 26, 3)
    p.line((12, 7), (12, 25))


ICONS = [deals, watch, invest, bags, auctions, craft, ledger, wealth, history, settings, close, search, up, down, check, menu]
sheet = Image.new("L", (128, 128), 0)
for i, fn in enumerate(ICONS):
    pen = Pen()
    fn(pen)
    sheet.paste(pen.im.resize((32, 32), Image.LANCZOS), ((i % 4) * 32, (i // 4) * 32))
save(sheet, "icons")

# Logotipo: catalejo sobre una etiqueta (64x64)
pen = Pen()
pen.circle(13.5, 13.5, 9.5, w=3)
pen.line((20.8, 20.8), (28, 28), w=4.4)
pen.line((9.5, 14), (12.5, 17), (18, 10.5), w=2.6)
save(pen.im.resize((64, 64), Image.LANCZOS), "logo")
print("Media listo:", sorted(os.listdir(OUT)))
