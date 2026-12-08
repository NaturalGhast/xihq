"""The finish every icon gets, identical on all of them (docs/icon-gen/style-guide.md section 2; numbers from its
icon_style canvas and finish blocks): trim, 128 px, sharpen, vignette, gloss, inner shadow, inner highlight,
keyline, JPG.

    <venv>\\python.exe tools\\icongen\\finish.py IN.png OUT.jpg      one picture, for checking the look
Called by run.py for every picked candidate. Needs Pillow (the venv).
"""
import math
import pathlib
import sys

from common import HOME, style

FINAL = HOME / "final"


def settings():
    g = style()
    return g.get("canvas") or {}, g.get("finish") or {}


def _rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def _smooth(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


last_detile = {}


def detile(im, cfg=None):
    """Style guide 2, step 1b: crop off a painted tile. Per side, in the band 2-16 % inset, the row with the
    strongest mean gradient is a line when that gradient is >= 3x the band's median. Three or more sides with lines
    at insets within 2 % of each other: crop a centred square just inside the innermost plus 1 %, unless the
    subject's bounding box would then exceed 90 % of the canvas (left framed for the scorer to reject)."""
    import numpy as np
    global last_detile
    cfg = cfg or {}
    lo, hi = cfg.get("band") or [0.02, 0.16]
    ratio, need = float(cfg.get("edge_ratio", 3.0)), int(cfg.get("min_sides", 3))
    tol, pad, bbox_max = float(cfg.get("inset_tol", 0.02)), float(cfg.get("pad", 0.01)), float(cfg.get("max_subject_bbox", 0.90))
    g = np.asarray(im.convert("L"), dtype=np.float64) / 255.0
    n = g.shape[0]
    a, b = max(1, int(lo * n)), int(hi * n)
    m0, m1 = int(0.15 * n), int(0.85 * n)   # along the side, leave the corners out
    lines = []
    for S in (g, g[::-1], g.T, g.T[::-1]):
        grad = np.abs(np.diff(S[a - 1:b + 1, m0:m1], axis=0)).mean(axis=1)   # grad[i]: between rows a-1+i and a+i
        i = int(grad.argmax())
        if grad[i] >= ratio * max(1e-6, float(np.median(grad))):
            lines.append((a + i) / n)
    last_detile = {"sides": len(lines), "cropped": False, "framed": False}
    if len(lines) < need:
        return im
    lines.sort()
    best = None
    for j in range(len(lines) - need + 1):   # the tightest group of `need` insets
        grp = lines[j:j + need]
        if grp[-1] - grp[0] <= 2 * tol and (best is None or grp[-1] - grp[0] < best[-1] - best[0]):
            best = grp
    if best is None:
        return im
    inset = max(best) + pad
    k = int(round(inset * n))
    if k <= 0 or 2 * k >= n - 8:
        return im
    out = im.crop((k, k, n - k, n - k))
    # the subject's bounding box after the crop (what differs from the outer ring's median colour)
    sm = np.asarray(out.resize((40, 40)).convert("RGB"), dtype=np.float64)
    ring = np.concatenate([sm[:3].reshape(-1, 3), sm[-3:].reshape(-1, 3), sm[:, :3].reshape(-1, 3), sm[:, -3:].reshape(-1, 3)])
    mask = np.sqrt(((sm - np.median(ring, axis=0)) ** 2).sum(-1)) / 255.0 > 0.45   # the solid subject, not its glow
    if mask.any():
        ys, xs = np.nonzero(mask)
        if max(ys.max() - ys.min() + 1, xs.max() - xs.min() + 1) / 40.0 > bbox_max:
            last_detile.update(framed=True)
            return im
    last_detile.update(cropped=True, inset=round(inset, 3))
    return out


def finish(src: pathlib.Path, dst: pathlib.Path, s=None):
    from PIL import Image, ImageChops, ImageDraw, ImageFilter
    canvas, f = s or settings()
    n = int(canvas.get("size", 128))
    im = Image.open(src).convert("RGB")
    w, h = im.size
    side = min(w, h)
    trim = int(side * float(canvas.get("trim_pct", 0)) / 100)
    x0, y0 = (w - side) // 2 + trim, (h - side) // 2 + trim
    im = im.crop((x0, y0, x0 + side - 2 * trim, y0 + side - 2 * trim))
    im = detile(im, f.get("detile"))
    im = im.resize((n, n), Image.LANCZOS)
    sh = f.get("sharpen") or {}
    im = im.filter(ImageFilter.UnsharpMask(radius=float(sh.get("radius", 0.6)), percent=int(sh.get("percent", 40)),
                                           threshold=int(sh.get("threshold", 2))))

    # vignette: full brightness inside `inner` (of the half-diagonal), down to corner_gain at the corners
    v = f.get("vignette") or {}
    inner, gain = float(v.get("inner", 0.55)), float(v.get("corner_gain", 0.72))
    mask = Image.new("L", (n, n))
    mp = mask.load()
    c, rmax = (n - 1) / 2, math.hypot((n - 1) / 2, (n - 1) / 2)
    for y in range(n):
        for x in range(n):
            t = (math.hypot(x - c, y - c) / rmax - inner) / max(1e-6, 1 - inner)
            mp[x, y] = int(255 * (1 - (1 - gain) * _smooth(t)))
    im = ImageChops.multiply(im, Image.merge("RGB", (mask, mask, mask)))

    over = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(over)
    gl = f.get("gloss") or {}
    r0, r1 = (gl.get("rows") or [1, 51])
    a0, a1 = float(gl.get("start_alpha", 0.10)), float(gl.get("end_alpha", 0.0))
    for y in range(r0, r1 + 1):
        t = _smooth((y - r0) / max(1, r1 - r0))
        d.line([(0, y), (n, y)], fill=(255, 255, 255, int(255 * (a0 + (a1 - a0) * t))))
    ins = f.get("inner_shadow") or {}
    b = ins.get("bottom") or {}
    if b:
        b0, b1 = b["rows"]
        for y in range(b0, b1 + 1):
            d.line([(0, y), (n, y)], fill=(0, 0, 0, int(255 * b["max_alpha"] * (y - b0 + 1) / (b1 - b0 + 1))))
    rr = ins.get("right") or {}
    if rr:
        c0, c1 = rr["cols"]
        for x in range(c0, c1 + 1):
            d.line([(x, 0), (x, n)], fill=(0, 0, 0, int(255 * rr["max_alpha"] * (x - c0 + 1) / (c1 - c0 + 1))))
    im = Image.alpha_composite(im.convert("RGBA"), over)

    over = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(over)
    kl = f.get("keyline") or {}
    k = int(kl.get("width", 1))
    hl = f.get("inner_highlight") or {}
    hc = _rgb(hl.get("colour", "#FFFFFF")) + (int(255 * float(hl.get("alpha", 0.18))),)
    for i in range(int(hl.get("width", 1))):
        if "top" in (hl.get("sides") or ["top", "left"]):
            d.line([(k, k + i), (n - 1 - k, k + i)], fill=hc)
        if "left" in (hl.get("sides") or ["top", "left"]):
            d.line([(k + i, k), (k + i, n - 1 - k)], fill=hc)
    im = Image.alpha_composite(im, over)
    over = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(over)
    kc = _rgb(kl.get("colour", "#0B0D12")) + (int(255 * float(kl.get("alpha", 0.85))),)
    for i in range(k):
        d.rectangle([i, i, n - 1 - i, n - 1 - i], outline=kc)
    out = Image.alpha_composite(im, over).convert("RGB")

    j = f.get("jpg") or {}
    dst.parent.mkdir(parents=True, exist_ok=True)
    out.save(dst, "JPEG", quality=int(j.get("quality", 90)), subsampling=int(j.get("subsampling", 0)),
             optimize=bool(j.get("optimize", True)), progressive=bool(j.get("progressive", False)))
    return dst


def finish_all(con):
    s = settings()
    rows = con.execute("""SELECT a.key, c.path FROM action a JOIN cand c ON c.key = a.key AND c.round = a.round
                          AND c.idx = a.picked WHERE a.picked IS NOT NULL""").fetchall()
    for key, path in rows:
        kind, id_ = key.split(":", 1)
        finish(pathlib.Path(path), FINAL / kind / f"{int(id_):04d}.jpg", s)
    print(f"finished {len(rows)} icons -> {FINAL}")


if __name__ == "__main__":
    finish(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]))
