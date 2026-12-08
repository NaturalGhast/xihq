"""XI references for the icon prompts: the client's own item icons, read from the installed DATs (read-only).

    <venv>\\python.exe tools\\icongen\\xiref.py items                  extract every item icon to HOME\\xiref\\items\\<id>.png
    <venv>\\python.exe tools\\icongen\\xiref.py sheet WORD [WORD ...]  a sheet of the items whose name has a word

The icons are Square Enix's art: they stay under HOME (J:), as references for the motifs and for the reference
image a prompt may start from (img2img). Nothing here goes into the repo or the add-on.
Item DATs: FTABLE ids 0x49-0x4D (ROM/118/106-110), 0x1400-byte entries, each byte rotated right by 5 bits; the
icon is a 32x32 8-bit bitmap (BITMAPINFOHEADER at 0x295, then a 256-colour BGRA palette, rows bottom-up).
"""
import argparse
import os
import pathlib
import re
import struct
import sys

from common import HOME

XI = pathlib.Path(r"D:\XIForeverOffline\Game\SquareEnix\FINAL FANTASY XI")
SQL = pathlib.Path(r"D:\XIForeverOffline\server\sql\item_basic.sql")
OUT = HOME / "xiref" / "items"
ITEM_TABLES = (0x49, 0x4A, 0x4B, 0x4C, 0x4D)
ENTRY = 0x1400
HDR_AT = 0x295
HDR = struct.pack("<IiiHH", 40, 32, 32, 1, 8)
ROR5 = bytes(((x >> 5) | (x << 3)) & 0xFF for x in range(256))


def dat_path(fid):
    ft = (XI / "FTABLE.DAT").read_bytes()
    f = ft[fid * 2] | ft[fid * 2 + 1] << 8
    return XI / "ROM" / str(f >> 7) / f"{f & 0x7F}.DAT"


def names():
    out = {}
    for m in re.finditer(r"^INSERT INTO `item_basic` VALUES \((\d+),\d+,'((?:[^'\\]|\\.)*)'", SQL.read_text("utf-8"), re.M):
        out[int(m.group(1))] = m.group(2).replace("\\'", "'")
    return out


def icons():
    """(item id, 32x32 RGBA bytes) for every item entry with an icon."""
    for fid in ITEM_TABLES:
        raw = dat_path(fid).read_bytes()
        for off in range(0, len(raw) - ENTRY + 1, ENTRY):
            e = raw[off:off + ENTRY].translate(ROR5)
            if e[HDR_AT:HDR_AT + 16] != HDR:
                continue
            iid = struct.unpack_from("<H", e, 0)[0]
            pal = e[HDR_AT + 40:HDR_AT + 40 + 1024]
            px = e[HDR_AT + 40 + 1024:HDR_AT + 40 + 1024 + 1024]
            if len(px) < 1024:
                continue
            rgba = bytearray(32 * 32 * 4)
            for y in range(32):
                for x in range(32):
                    i = px[(31 - y) * 32 + x] * 4
                    b, g, r, a = pal[i:i + 4]
                    o = (y * 32 + x) * 4
                    rgba[o:o + 4] = bytes((r, g, b, 255 if a else 0))
            yield iid, bytes(rgba)


HDR40 = bytes((40, 0, 0, 0))   # a BITMAPINFOHEADER starts with its size, 40
STATUS_DAT = XI / "ROM" / "119" / "57.DAT"   # sts_iconNN_32 blocks: 32x32 32-bit BGRA, rows bottom-up


def cmd_status(args):
    """Every block saved as <n>_<tag>.png (the tag is the block's own name: st00, kfi, sai, ...)."""
    from PIL import Image
    b = STATUS_DAT.read_bytes()
    out = HOME / "xiref" / "status"
    out.mkdir(parents=True, exist_ok=True)
    for f in out.glob("*.png"):
        f.unlink()
    n, i = 0, b.find(b"sts_icon")
    while i != -1:
        tag = b[i + 8:i + 16].decode("ascii", "replace").strip().replace("+", "p").replace("/", "_")
        h = b.find(HDR40, i)
        w, hh, pl, bc = struct.unpack_from("<iiHH", b, h + 4)
        if (w, hh) == (32, 32) and bc in (8, 32) and h - i < 0x200:
            if bc == 32:
                img = Image.frombytes("RGBA", (32, 32), b[h + 40:h + 40 + 4096], "raw", "BGRA")
            else:
                pal = b[h + 40:h + 40 + 1024]
                px = b[h + 40 + 1024:h + 40 + 2048]
                img = Image.frombytes("RGBA", (32, 32), bytes(c for k in px for c in (pal[k*4+2], pal[k*4+1], pal[k*4], 255 if pal[k*4+3] else 0)))
            img.transpose(Image.FLIP_TOP_BOTTOM).save(out / f"{n:03d}_{tag}.png")
            n += 1
        i = b.find(b"sts_icon", i + 8)
    print(f"{n} status icons -> {out}")


def cmd_items(args):
    from PIL import Image
    OUT.mkdir(parents=True, exist_ok=True)
    n = 0
    for iid, rgba in icons():
        Image.frombytes("RGBA", (32, 32), rgba).save(OUT / f"{iid}.png")
        n += 1
    print(f"{n} item icons -> {OUT}")


RENDERS = pathlib.Path(r"J:\AITools\xiviewer\renders")
# e2e test 2026-12-08: 0.6 kept the reference too closely, 0.75 drifted from XI's models; model renders hold best at
# 0.65, AltanaViewer captures (effects, weapon skills) read best as icons at 0.7
DENOISE = {"render": 0.65, "capture": 0.7, "item": 0.75, "layout": 0.88}
# ICONGEN_DENOISE="render=0.6,item=0.7" overrides it per kind, for A/B tests
for _kv in filter(None, os.environ.get("ICONGEN_DENOISE", "").split(",")):
    _k, _v = _kv.split("=")
    DENOISE[_k.strip()] = float(_v)


def ref_image(ref, bg=(28, 24, 22)):
    """A reference ("render:avatars/Carbuncle_(Summon)", "capture:altana_suite/effect/Black_Magic/000_Fire/ref",
    "item:5493", "layout:fire") as a 768 px start picture
    under HOME\\xiref\\init; returns (path, denoise), or (None, 1.0) when there is none."""
    from PIL import Image, ImageFilter
    if not ref or ":" not in ref:
        return None, 1.0
    kind, val = ref.split(":", 1)
    init = HOME / "xiref" / "init"
    init.mkdir(parents=True, exist_ok=True)
    out = init / (re.sub(r"[^A-Za-z0-9_-]", "_", ref) + ".png")
    if not out.exists():
        if kind in ("render", "capture"):     # Blender renders of XI models / AltanaViewer captures
            src = RENDERS / (val if val.endswith(".png") else val + ".png")
            if not src.exists():
                return None, 1.0
            Image.open(src).convert("RGB").resize((768, 768), Image.LANCZOS).save(out)
        elif kind == "item":
            src = OUT / f"{int(val)}.png"
            if not src.exists():
                return None, 1.0
            base = Image.new("RGBA", (32, 32), tuple(bg) + (255,))
            base.alpha_composite(Image.open(src).convert("RGBA"))
            base.convert("RGB").resize((768, 768), Image.BICUBIC).filter(ImageFilter.GaussianBlur(6)).save(out)
        elif kind == "layout":
            src = HOME / "xiref" / "layouts" / f"{val}.png"
            if not src.exists():
                return None, 1.0
            out = src
        else:
            return None, 1.0
    return out, DENOISE.get(kind, 1.0)


def cmd_layouts(args):
    """HOME\\xiref\\layouts\\<element>.png: a composition start for actions with no XI picture to begin from.
    A dark radial gradient in the element's background colour and a soft shape in its accent colour that hints
    at its cue (style guide section 4). Our own drawing, not game art."""
    import math
    import random
    from PIL import Image, ImageDraw, ImageFilter
    from common import STYLE_GUIDE, style
    els = style(STYLE_GUIDE).get("elements") or {}
    out = HOME / "xiref" / "layouts"
    out.mkdir(parents=True, exist_ok=True)

    def hexrgb(h):
        h = h.lstrip("#")
        return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))

    N = 768
    for key, e in els.items():
        name = e.get("name") or str(key)
        bg, corner, acc = hexrgb(e["bg"]), hexrgb(e["corner"]), hexrgb(e["accent"])
        im = Image.new("RGB", (N, N))
        px = im.load()
        for y in range(N):
            for x in range(N):
                t = min(1.0, math.hypot(x - N / 2, y - N / 2) / (N * 0.62))
                px[x, y] = tuple(int(bg[i] * (1 - t) + corner[i] * t) for i in range(3))
        sh = Image.new("RGBA", (N, N), (0, 0, 0, 0))
        d = ImageDraw.Draw(sh)
        rnd = random.Random(7)
        c = N / 2
        if name == "fire":
            for k in range(4):
                x = c + (k - 1.5) * 70
                d.polygon([(x - 60, c + 200), (x + rnd.randint(-30, 30), c - 160 - rnd.randint(0, 80)), (x + 60, c + 200)], fill=acc + (230,))
        elif name == "ice":
            for k in range(4):
                a = math.radians(-60 + k * 40)
                tip = (c + math.sin(a) * 260, c - math.cos(a) * 260)
                d.polygon([(c - 40, c + 120), tip, (c + 40, c + 120)], fill=acc + (230,))
        elif name == "wind":
            for k in range(3):
                r = 120 + k * 70
                d.arc([c - r, c - r, c + r, c + r], 200 + k * 30, 470 + k * 30, fill=acc + (230,), width=34)
        elif name == "earth":
            for k in range(5):
                x, y = c + rnd.randint(-170, 170), c + rnd.randint(-120, 160)
                s = rnd.randint(70, 120)
                d.polygon([(x - s, y), (x - s * 0.6, y - s), (x + s * 0.7, y - s * 0.8), (x + s, y + s * 0.4), (x, y + s * 0.8)], fill=acc + (230,))
        elif name == "thunder":
            pts = [(c - 40, c - 300), (c + 50, c - 90), (c - 30, c - 60), (c + 80, c + 300), (c - 70, c + 20), (c + 10, c - 20), (c - 90, c - 300)]
            d.polygon(pts, fill=acc + (240,))
        elif name == "water":
            d.ellipse([c - 160, c - 60, c + 160, c + 260], fill=acc + (230,))
            d.polygon([(c - 120, c + 20), (c, c - 300), (c + 120, c + 20)], fill=acc + (230,))
        elif name == "light":
            for k in range(8):
                a = math.radians(k * 45)
                d.line([(c, c), (c + math.cos(a) * 300, c + math.sin(a) * 300)], fill=acc + (220,), width=26 if k % 2 == 0 else 12)
            d.ellipse([c - 70, c - 70, c + 70, c + 70], fill=acc + (255,))
        elif name == "dark":
            for k in range(6):
                x, y = c + rnd.randint(-160, 160), c + rnd.randint(-160, 160)
                r = rnd.randint(90, 150)
                d.ellipse([x - r, y - r, x + r, y + r], fill=acc + (150,))
        else:   # non-elemental: a pale soft shape
            d.ellipse([c - 170, c - 220, c + 170, c + 220], fill=acc + (200,))
        sh = sh.filter(ImageFilter.GaussianBlur(28))
        im.paste(sh, (0, 0), sh)
        im.save(out / f"{name}.png")
    print(f"{len(els)} layouts -> {out}")


def cmd_index(args):
    """HOME\\xiref\\items.tsv: id and name of every extracted item icon, for choosing references."""
    nm = names()
    have = {int(p.stem) for p in OUT.glob("*.png")}
    rows = [(i, n) for i, n in sorted(nm.items()) if i in have]
    with (HOME / "xiref" / "items.tsv").open("w", encoding="utf-8") as f:
        f.write("id\tname\n")
        f.writelines(f"{i}\t{n}\n" for i, n in rows)
    print(f"{len(rows)} named item icons -> {HOME / 'xiref' / 'items.tsv'}")


def cmd_sheet(args):
    from PIL import Image, ImageDraw
    nm = names()
    words = [w.lower() for w in args.words]
    hits = [(i, n) for i, n in sorted(nm.items()) if any(w in n.lower() for w in words) and (OUT / f"{i}.png").exists()]
    hits = hits[:args.max]
    cols, cell = 10, 112
    im = Image.new("RGB", (cols * cell, max(1, (len(hits) + cols - 1) // cols) * (cell + 14)), (30, 30, 34))
    d = ImageDraw.Draw(im)
    for k, (i, n) in enumerate(hits):
        ic = Image.open(OUT / f"{i}.png").convert("RGBA").resize((96, 96), Image.NEAREST)
        x, y = (k % cols) * cell + 8, (k // cols) * (cell + 14) + 4
        im.paste(ic, (x, y), ic)
        d.text((x, y + 98), n[:18], fill=(220, 220, 220))
    out = HOME / "xiref" / f"sheet-{'-'.join(words)[:40]}.png"
    im.save(out)
    print(f"{len(hits)} items -> {out}")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("items")
    sub.add_parser("status")
    sub.add_parser("index")
    sub.add_parser("layouts")
    s = sub.add_parser("sheet")
    s.add_argument("words", nargs="+")
    s.add_argument("--max", type=int, default=60)
    a = ap.parse_args(argv)
    {"items": cmd_items, "status": cmd_status, "index": cmd_index, "layouts": cmd_layouts, "sheet": cmd_sheet}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
