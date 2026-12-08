"""Paints XIHQ's windows into a picture without the game, to check a look while restyling.

    .venv\\Scripts\\python.exe tools\\preview\\preview.py OUT.png character inventory [--size 1920x1080]
        [--ashita D:\\XIForeverOffline\\Ashita] [--segoe] [--mouse X,Y]

Uses the FFXIV look imported into Ashita's config folder (tools\\import-xiv.ps1), if any. The picture is
only for looking at: never commit it or put it in a build (it holds FFXIV's art).
"""
import argparse
import math
import pathlib

import lupa.luajit21 as luajit
from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
ADDON = ROOT / "addon" / "xihq"
HERE = pathlib.Path(__file__).resolve().parent

_fonts = {}


def font(size):
    size = max(6, int(round(size)))
    if size not in _fonts:
        _fonts[size] = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", size)
    return _fonts[size]


def col(u):
    u = int(u) & 0xFFFFFFFF
    return (u & 255, (u >> 8) & 255, (u >> 16) & 255, (u >> 24) & 255)


def pt(t):
    return float(t[1]), float(t[2])


class Painter:
    def __init__(self, w, h, textures):
        self.img = Image.new("RGBA", (w, h), (52, 60, 58, 255))
        self.textures = textures
        self.cache = {}
        self.unknown = set()
        self.clips = []

    def tex(self, ptr):
        path = self.textures.get(int(ptr))
        if path is None:
            return None
        if path not in self.cache:
            white = path.endswith("|white")   # gfx.white: the picture white, its alpha kept
            im = Image.open(path[:-6] if white else path).convert("RGBA")
            if white:
                im = Image.merge("RGBA", (*[Image.new("L", im.size, 255)] * 3, im.getchannel("A")))
            self.cache[path] = im
        return self.cache[path]

    def layer(self, x0, y0, x1, y1, fn):
        """Draws fn onto a small layer over a box and blends it in."""
        x0, y0, x1, y1 = (int(math.floor(min(x0, x1))) - 2, int(math.floor(min(y0, y1))) - 2,
                          int(math.ceil(max(x0, x1))) + 2, int(math.ceil(max(y0, y1))) + 2)
        x0, y0 = max(0, x0), max(0, y0)
        x1, y1 = min(self.img.width, x1), min(self.img.height, y1)
        if x1 <= x0 or y1 <= y0:
            return
        lay = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
        fn(ImageDraw.Draw(lay), lay, x0, y0)
        self.img.alpha_composite(self.clipped(lay, x0, y0), (x0, y0))

    def clipped(self, lay, ox, oy):
        """The layer (its top left at ox, oy) cut to the clip rect in force, as the draw list's scissor does."""
        if not self.clips:
            return lay
        cx0, cy0, cx1, cy1 = self.clips[-1]
        mask = Image.new("L", lay.size, 0)
        box = (int(cx0) - ox, int(cy0) - oy, int(math.ceil(cx1)) - ox - 1, int(math.ceil(cy1)) - oy - 1)
        if box[2] >= box[0] and box[3] >= box[1]:
            ImageDraw.Draw(mask).rectangle(box, fill=255)
        lay.putalpha(ImageChops.multiply(lay.getchannel("A"), mask))
        return lay

    def op(self, o):
        name = o[1].decode() if isinstance(o[1], bytes) else o[1]
        size = o[2]
        a = [o[i] for i in range(3, len(o) + 1)]
        fn = getattr(self, "op_" + name, None)
        if fn is None:
            self.unknown.add(name)
            return
        fn(size, *a)

    def op_AddRectFilled(self, _, p0, p1, c, r=0, *rest):
        (x0, y0), (x1, y1) = pt(p0), pt(p1)
        self.layer(x0, y0, x1, y1, lambda d, l, ox, oy: d.rounded_rectangle(
            (x0 - ox, y0 - oy, x1 - ox - 1, y1 - oy - 1), radius=max(0, min(r or 0, (x1 - x0) / 2, (y1 - y0) / 2)), fill=col(c)))

    def op_AddRect(self, _, p0, p1, c, r=0, flags=0, th=1, *rest):
        (x0, y0), (x1, y1) = pt(p0), pt(p1)
        self.layer(x0, y0, x1, y1, lambda d, l, ox, oy: d.rounded_rectangle(
            (x0 - ox, y0 - oy, x1 - ox - 1, y1 - oy - 1), radius=max(0, min(r or 0, (x1 - x0) / 2, (y1 - y0) / 2)),
            outline=col(c), width=max(1, int(round(th or 1)))))

    def op_AddLine(self, _, p0, p1, c, th=1, *rest):
        (x0, y0), (x1, y1) = pt(p0), pt(p1)
        self.layer(x0, y0, x1, y1, lambda d, l, ox, oy: d.line(
            (x0 - ox, y0 - oy, x1 - ox, y1 - oy), fill=col(c), width=max(1, int(round(th or 1)))))

    def _curve(self, ps, c, th):
        xs, ys = [p[0] for p in ps], [p[1] for p in ps]
        self.layer(min(xs), min(ys), max(xs), max(ys), lambda d, l, ox, oy: d.line(
            [(x - ox, y - oy) for x, y in ps], fill=col(c), width=max(1, int(round(th or 1))), joint="curve"))

    def op_AddBezierCubic(self, _, p1, p2, p3, p4, c, th=1, *rest):
        a, b, e, f = pt(p1), pt(p2), pt(p3), pt(p4)
        ps = []
        for i in range(17):
            t = i / 16
            u = 1 - t
            ps.append(tuple(u**3 * a[k] + 3 * u * u * t * b[k] + 3 * u * t * t * e[k] + t**3 * f[k] for k in (0, 1)))
        self._curve(ps, c, th)

    def op_AddBezierQuadratic(self, _, p1, p2, p3, c, th=1, *rest):
        a, b, e = pt(p1), pt(p2), pt(p3)
        ps = []
        for i in range(17):
            t = i / 16
            u = 1 - t
            ps.append(tuple(u * u * a[k] + 2 * u * t * b[k] + t * t * e[k] for k in (0, 1)))
        self._curve(ps, c, th)

    def op_AddCircleFilled(self, _, c0, r, c, *rest):
        cx, cy = pt(c0)
        self.layer(cx - r, cy - r, cx + r, cy + r, lambda d, l, ox, oy: d.ellipse(
            (cx - r - ox, cy - r - oy, cx + r - ox, cy + r - oy), fill=col(c)))

    def op_AddCircle(self, _, c0, r, c, seg=0, th=1, *rest):
        cx, cy = pt(c0)
        self.layer(cx - r, cy - r, cx + r, cy + r, lambda d, l, ox, oy: d.ellipse(
            (cx - r - ox, cy - r - oy, cx + r - ox, cy + r - oy), outline=col(c), width=max(1, int(round(th or 1)))))

    def op_AddTriangleFilled(self, _, p1, p2, p3, c, *rest):
        ps = [pt(p1), pt(p2), pt(p3)]
        xs, ys = [p[0] for p in ps], [p[1] for p in ps]
        self.layer(min(xs), min(ys), max(xs), max(ys), lambda d, l, ox, oy: d.polygon(
            [(x - ox, y - oy) for x, y in ps], fill=col(c)))

    def op_AddQuadFilled(self, _, p1, p2, p3, p4, c, *rest):
        ps = [pt(p1), pt(p2), pt(p3), pt(p4)]
        xs, ys = [p[0] for p in ps], [p[1] for p in ps]
        self.layer(min(xs), min(ys), max(xs), max(ys), lambda d, l, ox, oy: d.polygon(
            [(x - ox, y - oy) for x, y in ps], fill=col(c)))

    def op_AddRectFilledMultiColor(self, _, p0, p1, ca, cb, cc, cd, *rest):
        (x0, y0), (x1, y1) = pt(p0), pt(p1)
        w, h = max(1, int(round(x1 - x0))), max(1, int(round(y1 - y0)))
        corners = [col(ca), col(cb), col(cc), col(cd)]   # top-left, top-right, bottom-right, bottom-left
        small = Image.new("RGBA", (2, 2))
        small.putdata([corners[0], corners[1], corners[3], corners[2]])
        grad = small.resize((w, h), Image.BILINEAR)
        lay = Image.new("RGBA", self.img.size, (0, 0, 0, 0))
        lay.paste(grad, (int(round(x0)), int(round(y0))))
        self.img.alpha_composite(self.clipped(lay, 0, 0))

    def image(self, ptr, box, uv0, uv1, c, rounding=0):
        t = self.tex(ptr)
        if t is None:
            return
        (x0, y0), (x1, y1) = box
        u0, v0 = uv0
        u1, v1 = uv1
        sx0, sy0, sx1, sy1 = u0 * t.width, v0 * t.height, u1 * t.width, v1 * t.height
        w, h = int(round(x1 - x0)), int(round(y1 - y0))
        if w <= 0 or h <= 0 or sx1 == sx0 or sy1 == sy0:
            return
        crop = t.transform((w, h), Image.EXTENT, (sx0, sy0, sx1, sy1), Image.BILINEAR)
        if col(c) != (255, 255, 255, 255):
            crop = ImageChops.multiply(crop, Image.new("RGBA", crop.size, col(c)))
        if rounding and rounding > 0:   # AddImageRounded: the picture cut to a rounded rect
            mask = Image.new("L", crop.size, 0)
            ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radius=min(rounding, w / 2, h / 2), fill=255)
            crop.putalpha(ImageChops.multiply(crop.getchannel("A"), mask))
        lay = Image.new("RGBA", self.img.size, (0, 0, 0, 0))
        lay.paste(crop, (int(round(x0)), int(round(y0))))
        self.img.alpha_composite(self.clipped(lay, 0, 0))

    def op_AddImage(self, _, ptr, p0, p1, uv0=None, uv1=None, c=0xFFFFFFFF, *rest):
        uv0 = pt(uv0) if uv0 else (0, 0)
        uv1 = pt(uv1) if uv1 else (1, 1)
        self.image(ptr, (pt(p0), pt(p1)), uv0, uv1, c)

    def op_AddImageRounded(self, size, ptr, p0, p1, uv0, uv1, c, rounding=0, *rest):
        self.image(ptr, (pt(p0), pt(p1)), pt(uv0), pt(uv1), c, rounding or 0)

    def op_AddImageQuad(self, _, ptr, p1, p2, p3, p4, uv1=None, uv2=None, uv3=None, uv4=None, c=0xFFFFFFFF, *rest):
        ps = [pt(p1), pt(p2), pt(p3), pt(p4)]
        xs, ys = [p[0] for p in ps], [p[1] for p in ps]
        uvs = [pt(u) for u in (uv1, uv2, uv3, uv4) if u is not None] or [(0, 0), (1, 0), (1, 1), (0, 1)]
        us, vs = [u[0] for u in uvs], [u[1] for u in uvs]
        self.image(ptr, ((min(xs), min(ys)), (max(xs), max(ys))), (min(us), min(vs)), (max(us), max(vs)), c)

    def op_AddText(self, size, p, c, text, *rest):
        x, y = pt(p)
        text = text.decode("utf-8", "replace") if isinstance(text, bytes) else str(text)
        f = font(size)
        self.layer(x, y, x + f.getlength(text) + 4, y + size * 1.4 + 4,
                   lambda d, l, ox, oy: d.text((x - ox, y - oy), text, font=f, fill=col(c)))

    def op_PushClipRect(self, _, p0, p1, intersect=False, *rest):
        (x0, y0), (x1, y1) = pt(p0), pt(p1)
        if intersect and self.clips:
            a = self.clips[-1]
            x0, y0, x1, y1 = max(x0, a[0]), max(y0, a[1]), min(x1, a[2]), min(y1, a[3])
        self.clips.append((x0, y0, x1, y1))

    def op_PopClipRect(self, *a):
        if self.clips:
            self.clips.pop()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("windows", nargs="+")
    ap.add_argument("--size", default="1920x1080")
    ap.add_argument("--ashita", default="D:\\XIForeverOffline\\Ashita\\")
    ap.add_argument("--segoe", action="store_true", help="leave FFXIV's typefaces off")
    ap.add_argument("--mouse", default="")
    ap.add_argument("--lua", default="", help="Lua to run before drawing (e.g. pick a page)")
    args = ap.parse_args()
    sw, sh = (int(v) for v in args.size.split("x"))

    lua = luajit.LuaRuntime(unpack_returned_tuples=True, encoding=None)
    path = f"{ADDON.as_posix()}/?.lua;{ADDON.as_posix()}/?/init.lua"
    lua.execute(f"package.path = [[{path}]] .. ';' .. package.path")
    P = lua.execute((HERE / "preview.lua").read_bytes())

    def measure(text, size):
        text = text.decode("utf-8", "replace") if isinstance(text, bytes) else str(text)
        return font(size).getlength(text)

    ashita = args.ashita if args.ashita.endswith("\\") else args.ashita + "\\"
    P.setup(ashita.encode(), measure)
    if args.mouse:
        mx, my = (float(v) for v in args.mouse.split(","))
        P.mouse.x, P.mouse.y = mx, my
    if args.lua:
        lua.execute(args.lua.encode())
    ids = lua.table_from([w.encode() for w in args.windows])
    ops = P.frame(ids, sw, sh, not args.segoe)
    textures = {i: p.decode() for i, p in P.textures.items()}
    painter = Painter(sw, sh, textures)
    for i in range(1, len(ops) + 1):
        painter.op(ops[i])
    painter.img.convert("RGB").save(args.out)
    if painter.unknown:
        print("not painted:", ", ".join(sorted(painter.unknown)))
    print(args.out)


if __name__ == "__main__":
    main()
