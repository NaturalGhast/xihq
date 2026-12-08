"""Colour checks for the accessibility review (docs/icon-gen/plan.md 7c).

    python tools\\icongen\\a11y.py palette [--out FILE.md]    the element accents under colour blindness
    <venv>\\python.exe tools\\icongen\\a11y.py grids DIR        simulated and greyscale copies of review grids

palette: simulates the eight element accents for protanopia, deuteranopia and tritanopia (Machado, Oliveira and
Fernandes 2009, severity 1.0, in linear RGB) and in greyscale, and lists the pairs that collapse (CIEDE2000
below the threshold): those pairs must be told apart by their shape cue. Standard library only.
grids: needs Pillow and numpy (the venv).
"""
import argparse
import itertools
import math
import pathlib
import sys

from common import ELEMENTS, HOME, style

# the glyph colours in addon/xihq/modules/ui/widgets.lua (W.ELEMENT), used until the style guide gives its own
DEFAULT_ACCENTS = {"Fire": "#F26140", "Ice": "#73C7FA", "Wind": "#73E080", "Earth": "#D1A859",
                   "Thunder": "#C780FA", "Water": "#4D8CFA", "Light": "#FAF2BF", "Dark": "#8C59B3"}
MACHADO = {
    "protanopia": ((0.152286, 1.052583, -0.204868), (0.114503, 0.786281, 0.099216), (-0.003882, -0.048116, 1.051998)),
    "deuteranopia": ((0.367322, 0.860646, -0.227968), (0.280085, 0.672501, 0.047413), (-0.011820, 0.042940, 0.968881)),
    "tritanopia": ((1.255528, -0.076749, -0.178779), (-0.078411, 0.930809, 0.147602), (0.004733, 0.691367, 0.303900)),
}
COLLAPSE = 10.0   # CIEDE2000 below this: told apart by shape, not colour


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def unlin(c):
    c = min(1.0, max(0.0, c))
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def simulate(rgb, kind):
    if kind == "greyscale":
        y = 0.2126 * lin(rgb[0]) + 0.7152 * lin(rgb[1]) + 0.0722 * lin(rgb[2])
        g = unlin(y)
        return (g, g, g)
    m = MACHADO[kind]
    l = [lin(c) for c in rgb]
    return tuple(unlin(sum(m[r][k] * l[k] for k in range(3))) for r in range(3))


def lab(rgb):
    r, g, b = (lin(c) for c in rgb)
    x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
    y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
    f = lambda t: t ** (1 / 3) if t > 216 / 24389 else (24389 / 27 * t + 16) / 116
    fx, fy, fz = f(x), f(y), f(z)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


def de2000(c1, c2):
    L1, a1, b1 = lab(c1)
    L2, a2, b2 = lab(c2)
    C1, C2 = math.hypot(a1, b1), math.hypot(a2, b2)
    Cb = (C1 + C2) / 2
    G = 0.5 * (1 - math.sqrt(Cb ** 7 / (Cb ** 7 + 25 ** 7)))
    a1p, a2p = (1 + G) * a1, (1 + G) * a2
    C1p, C2p = math.hypot(a1p, b1), math.hypot(a2p, b2)
    h1p = math.degrees(math.atan2(b1, a1p)) % 360
    h2p = math.degrees(math.atan2(b2, a2p)) % 360
    dLp, dCp = L2 - L1, C2p - C1p
    dh = h2p - h1p
    if C1p * C2p == 0:
        dh = 0
    elif dh > 180:
        dh -= 360
    elif dh < -180:
        dh += 360
    dHp = 2 * math.sqrt(C1p * C2p) * math.sin(math.radians(dh / 2))
    Lbp, Cbp = (L1 + L2) / 2, (C1p + C2p) / 2
    if C1p * C2p == 0:
        hbp = h1p + h2p
    elif abs(h1p - h2p) > 180:
        hbp = (h1p + h2p + 360) / 2 if h1p + h2p < 360 else (h1p + h2p - 360) / 2
    else:
        hbp = (h1p + h2p) / 2
    T = (1 - 0.17 * math.cos(math.radians(hbp - 30)) + 0.24 * math.cos(math.radians(2 * hbp))
         + 0.32 * math.cos(math.radians(3 * hbp + 6)) - 0.20 * math.cos(math.radians(4 * hbp - 63)))
    dth = 30 * math.exp(-(((hbp - 275) / 25) ** 2))
    Rc = 2 * math.sqrt(Cbp ** 7 / (Cbp ** 7 + 25 ** 7))
    Sl = 1 + 0.015 * (Lbp - 50) ** 2 / math.sqrt(20 + (Lbp - 50) ** 2)
    Sc, Sh = 1 + 0.045 * Cbp, 1 + 0.015 * Cbp * T
    Rt = -math.sin(math.radians(2 * dth)) * Rc
    return math.sqrt((dLp / Sl) ** 2 + (dCp / Sc) ** 2 + (dHp / Sh) ** 2 + Rt * (dCp / Sc) * (dHp / Sh))


def accents():
    try:
        st = style()
    except (OSError, SystemExit):
        return dict(DEFAULT_ACCENTS), "widgets.lua glyph colours (no style guide yet)"
    el = (st.get("palette") or {}).get("elements") or st.get("elements") or {}
    out = {}
    for i, name in enumerate(ELEMENTS):
        v = el.get(i) or el.get(str(i)) or el.get(name) or el.get(name.lower())
        if isinstance(v, dict):
            v = v.get("accent") or v.get("hex")
        if isinstance(v, str) and v.startswith("#"):
            out[name] = v
    if len(out) < 8:
        return dict(DEFAULT_ACCENTS), "widgets.lua glyph colours (style guide's palette not found)"
    return out, "the style guide's palette"


def cmd_palette(args):
    acc, src = accents()
    lines = [f"# Element accents under colour blindness", "", f"Colours: {src}. Collapse: CIEDE2000 < {COLLAPSE}.", ""]
    for kind in ("normal", "protanopia", "deuteranopia", "tritanopia", "greyscale"):
        sim = {n: (hex_rgb(h) if kind == "normal" else simulate(hex_rgb(h), kind)) for n, h in acc.items()}
        pairs = sorted(((de2000(sim[a], sim[b]), a, b) for a, b in itertools.combinations(ELEMENTS, 2)))
        low = [(d, a, b) for d, a, b in pairs if d < COLLAPSE]
        shown = " ".join(f"{n} #{''.join(f'{round(c * 255):02X}' for c in sim[n])}" for n in ELEMENTS)
        lines += [f"## {kind}", "", shown, "",
                  "Collapsing pairs: " + (", ".join(f"{a}/{b} ({d:.1f})" for d, a, b in low) or "none"),
                  "Closest: " + ", ".join(f"{a}/{b} ({d:.1f})" for d, a, b in pairs[:4]), ""]
    text = "\n".join(lines)
    if args.out:
        pathlib.Path(args.out).write_text(text, "utf-8")
        print(f"wrote {args.out}")
    else:
        print(text)


def cmd_grids(args):
    import numpy as np
    from PIL import Image
    src = pathlib.Path(args.dir)
    out = src / "simulated"
    out.mkdir(exist_ok=True)
    pats = args.glob or "*.png"
    for p in sorted(src.glob(pats)):
        a = np.asarray(Image.open(p).convert("RGB"), dtype=np.float64) / 255
        lin_ = np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)
        for kind in ("protanopia", "deuteranopia", "tritanopia", "greyscale"):
            if kind == "greyscale":
                y = lin_ @ np.array([0.2126, 0.7152, 0.0722])
                s_ = np.repeat(y[..., None], 3, axis=2)
            else:
                s_ = lin_ @ np.array(MACHADO[kind]).T
            s_ = np.clip(s_, 0, 1)
            g = np.where(s_ <= 0.0031308, 12.92 * s_, 1.055 * s_ ** (1 / 2.4) - 0.055)
            Image.fromarray((g * 255 + 0.5).astype("uint8")).save(out / f"{p.stem}-{kind}.png")
    print(f"simulated grids -> {out}")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("palette")
    p.add_argument("--out")
    g = sub.add_parser("grids")
    g.add_argument("dir", nargs="?", default=str(HOME / "review" / "grids"))
    g.add_argument("--glob", help="which sheets, e.g. era-*.png")
    args = ap.parse_args(argv)
    {"palette": cmd_palette, "grids": cmd_grids}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
