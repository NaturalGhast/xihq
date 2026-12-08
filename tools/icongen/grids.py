"""Review grids for the art-director and accessibility passes (docs/icon-gen/plan.md 7b, 7c).

    python tools\\icongen\\grids.py cands [--keys k1,k2] [--per 12]     every candidate, pick outlined (pilot)
    python tools\\icongen\\grids.py picks [--per 48] [--since ISO]       the picks per category: 128 px, then
                                                                          a 40 px hotbar strip in colour and
                                                                          in greyscale

Writes PNGs and a batch-NN.json (keys, names, motifs, scores, flags) to J:\\AITools\\icon-gen\\review\\grids\\.
Outside the repo; nothing here ships. Needs Pillow.
"""
import argparse
import csv
import json
import pathlib
import sys

from common import ACTIONS_CSV, HOME

OUT = HOME / "review" / "grids"
STRIP_BG = (24, 26, 32)


def _rows():
    with ACTIONS_CSV.open(encoding="utf-8", newline="") as f:
        return {r["key"]: r for r in csv.DictReader(f)}


def _db():
    import sqlite3
    return sqlite3.connect(HOME / "state.sqlite")


def _finished(path):
    p = pathlib.Path(path)
    f = p.with_suffix(".f128.jpg")
    if not f.exists():
        import finish
        finish.finish(p, f)
    return f


def _font(size=12):
    from PIL import ImageFont
    for name in ("arial.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            pass
    return ImageFont.load_default()


def _flags(s):
    out = []
    if not s.get("read_ok", True):
        out.append("unreadable")
    if not s.get("dims_ok", True):
        out.append("dims")
    if s.get("text"):
        out.append("text")
    if s.get("xiv_reject"):
        out.append("XIV-REJECT")
    elif s.get("xiv_flag"):
        out.append("xiv-close")
    if s.get("cue_ok") is False:
        out.append(f"cue#{s.get('cue_rank')}")
    if s.get("corners_ok") is False:
        out.append("corners")
    return out


def cands(keys=None, per=12):
    from PIL import Image, ImageDraw
    rows, con = _rows(), _db()
    acts = con.execute("SELECT key, round, picked, status FROM action ORDER BY key").fetchall()
    if keys:
        acts = [a for a in acts if a[0] in keys]
    OUT.mkdir(parents=True, exist_ok=True)
    font, small = _font(13), _font(11)
    written = []
    for b in range(0, len(acts), per):
        part = acts[b:b + per]
        W, H = 230 + 4 * 140 + 60, len(part) * 150 + 10
        sheet = Image.new("RGB", (W, H), (40, 42, 48))
        d = ImageDraw.Draw(sheet)
        meta = []
        for i, (key, rnd, picked, status) in enumerate(part):
            r = rows.get(key, {})
            y = 10 + i * 150
            d.text((8, y), f"{key}", fill=(255, 220, 140), font=font)
            d.text((8, y + 18), r.get("name", "")[:30], fill=(235, 235, 235), font=font)
            d.text((8, y + 36), f"{r.get('category', '')[:22]} {r.get('element', '')}", fill=(170, 170, 180), font=small)
            words, line, ly = (r.get("motif") or "").split(), "", y + 54
            for w in words:
                if len(line) + len(w) > 34:
                    d.text((8, ly), line, fill=(150, 150, 160), font=small)
                    line, ly = "", ly + 14
                line += w + " "
            if line:
                d.text((8, ly), line, fill=(150, 150, 160), font=small)
            entry = {"key": key, "name": r.get("name"), "motif": r.get("motif"), "round": rnd, "picked": picked,
                     "status": status, "cands": []}
            for idx, path, sc in con.execute("SELECT idx, path, scores FROM cand WHERE key=? AND round=? ORDER BY idx",
                                             (key, rnd)):
                s = json.loads(sc or "{}")
                im = Image.open(_finished(path)).convert("RGB")
                x = 230 + idx * 140
                sheet.paste(im, (x, y))
                g40 = im.convert("L").resize((40, 40), Image.LANCZOS).convert("RGB")
                if idx == picked:
                    d.rectangle((x - 3, y - 3, x + 130, y + 130), outline=(255, 210, 60), width=3)
                d.text((x, y + 131), f"c{idx} " + " ".join(_flags(s))[:24], fill=(220, 120, 120) if _flags(s)
                       else (160, 200, 160), font=small)
                entry["cands"].append({"idx": idx, "flags": _flags(s), "align": s.get("align_cos"),
                                       "contrast": s.get("contrast"), "xiv_cos": s.get("xiv_cos")})
                if idx == picked:
                    sheet.paste(im.resize((40, 40), Image.LANCZOS), (230 + 4 * 140 + 8, y))
                    sheet.paste(g40, (230 + 4 * 140 + 8, y + 46))
            meta.append(entry)
        n = len(written) + 1
        png = OUT / f"cands-{n:02d}.png"
        sheet.save(png)
        (OUT / f"cands-{n:02d}.json").write_text(json.dumps(meta, indent=1), "utf-8")
        written.append(png)
    print(f"{len(written)} candidate sheets -> {OUT}")
    return written


def picks(per=48, since=None, prefix="batch"):
    from PIL import Image, ImageDraw
    rows, con = _rows(), _db()
    q = """SELECT a.key, c.path, c.scores, a.status FROM action a JOIN cand c ON c.key=a.key AND c.round=a.round
           AND c.idx=a.picked WHERE a.picked IS NOT NULL""" + (" AND a.ts >= ?" if since else "")
    got = con.execute(q, (since,) if since else ()).fetchall()
    order = {"ma": 0, "ja": 1, "pet": 2, "ws": 3, "cmd": 4, "trait": 5}
    got.sort(key=lambda g: (order.get(g[0].split(":")[0], 9), rows.get(g[0], {}).get("category", ""),
                            rows.get(g[0], {}).get("jobs", ""), int(g[0].split(":")[1])))
    groups = []
    for g in got:   # by kind and category, split at `per`
        r = rows.get(g[0], {})
        k = (g[0].split(":")[0], r.get("category", ""))
        if not groups or groups[-1][0] != k or len(groups[-1][1]) >= per:
            groups.append((k, []))
        groups[-1][1].append(g)
    OUT.mkdir(parents=True, exist_ok=True)
    font = _font(11)
    written = []
    for n, (k, part) in enumerate(groups, 1):
        cols = 8
        nrow = (len(part) + cols - 1) // cols
        W = cols * 140 + 20
        strip_h = 2 * (((len(part) + 23) // 24) * 46) + 30
        H = nrow * 160 + strip_h + 40
        sheet = Image.new("RGB", (W, H), (40, 42, 48))
        d = ImageDraw.Draw(sheet)
        d.text((10, 8), f"{k[0]} / {k[1]}  ({len(part)})", fill=(255, 220, 140), font=_font(14))
        meta = []
        for i, (key, path, sc, status) in enumerate(part):
            s = json.loads(sc or "{}")
            r = rows.get(key, {})
            im = Image.open(_finished(path)).convert("RGB")
            x, y = 10 + (i % cols) * 140, 32 + (i // cols) * 160
            sheet.paste(im, (x, y))
            d.text((x, y + 130), f"{i + 1}. {r.get('name', '')[:18]}", fill=(230, 230, 230), font=font)
            fl = _flags(s) + (["check"] if "check" in (status or "") else [])
            if fl:
                d.text((x, y + 144), " ".join(fl)[:24], fill=(230, 130, 130), font=font)
            meta.append({"n": i + 1, "key": key, "name": r.get("name"), "element": r.get("element"),
                         "jobs": r.get("jobs"), "tier": r.get("tier"), "motif": r.get("motif"), "flags": fl,
                         "contrast": s.get("contrast"), "cue_rank": s.get("cue_rank"), "xiv_cos": s.get("xiv_cos")})
            y0 = 32 + nrow * 160 + 10
            sx, sy = 10 + (i % 24) * 46, y0 + (i // 24) * 46
            small = im.resize((40, 40), Image.LANCZOS)
            d.rectangle((sx - 3, sy - 3, sx + 43, sy + 43), fill=STRIP_BG)
            sheet.paste(small, (sx, sy))
            gy = y0 + ((len(part) + 23) // 24) * 46 + 10 + (i // 24) * 46
            d.rectangle((sx - 3, gy - 3, sx + 43, gy + 43), fill=STRIP_BG)
            sheet.paste(small.convert("L").convert("RGB"), (sx, gy))
        png = OUT / f"{prefix}-{n:02d}.png"
        sheet.save(png)
        (OUT / f"{prefix}-{n:02d}.json").write_text(json.dumps({"group": list(k), "icons": meta}, indent=1), "utf-8")
        written.append(png)
    print(f"{len(written)} pick sheets -> {OUT}")
    return written


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("cands")
    c.add_argument("--keys")
    c.add_argument("--per", type=int, default=12)
    p = sub.add_parser("picks")
    p.add_argument("--per", type=int, default=48)
    p.add_argument("--since")
    p.add_argument("--prefix", default="batch")
    a = ap.parse_args(argv)
    if a.cmd == "cands":
        cands(set(a.keys.split(",")) if a.keys else None, a.per)
    else:
        picks(a.per, a.since, a.prefix)


if __name__ == "__main__":
    sys.exit(main())
