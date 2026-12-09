"""The anatomy gate: no icon with a hallucinated or missing limb or feature is ever picked, approved or published.

Every picked candidate needs an anatomy verdict before publish.py will ship it. The check compares the picture with
the action's XI reference: count heads, arms, hands, legs, tails, wings, horns, eyes, weapons and other features
the reference shows, and look for figures, faces or body parts that it doesn't have. Any extra, missing, merged
or deformed one is "bad". A doubtful one is also "bad": there is no "probably fine".

    python tools\\icongen\\anatomy.py sheet [--all]        check sheets (reference + numbered candidates) -> review\\anatomy\\
    python tools\\icongen\\anatomy.py set KEY IDX ok|bad [NOTE] [--round N]
    python tools\\icongen\\anatomy.py pending              picks with no "ok" yet

Verdicts: review\\anatomy.json {"<key>": {"round": n, "c": {"<idx>": "ok" | "bad: <what is wrong>"}}}.
pick_all never picks a "bad" candidate, review verdicts can't pick one, publish.py refuses any pick without "ok".
"""
import argparse
import json
import sqlite3
import sys

from common import HOME

FILE = HOME / "review" / "anatomy.json"
SHEETS = HOME / "review" / "anatomy"


def load():
    return json.loads(FILE.read_text("utf-8")) if FILE.exists() else {}


def verdict(av, key, rnd, idx):
    """'ok', 'bad' or None (not checked) for one candidate."""
    v = av.get(key)
    if not v or int(v.get("round", 0)) != int(rnd):
        return None
    s = str(v.get("c", {}).get(str(idx), "")).strip().lower()
    return "ok" if s == "ok" else "bad" if s.startswith("bad") else None


def bad(av, key, rnd, idx):
    return verdict(av, key, rnd, idx) == "bad"


def cmd_set(args):
    av = load()
    con = sqlite3.connect(HOME / "state.sqlite")
    rnd = args.round
    if rnd is None:
        row = con.execute("SELECT round FROM action WHERE key=?", (args.key,)).fetchone()
        rnd = row[0] if row else 0
    v = av.setdefault(args.key, {"round": rnd, "c": {}})
    if int(v.get("round", 0)) != rnd:
        v.update(round=rnd, c={})
    if args.verdict == "ok":
        v["c"][str(args.idx)] = "ok"
    else:
        v["c"][str(args.idx)] = "bad: " + (" ".join(args.note) or "anatomy")
    FILE.parent.mkdir(parents=True, exist_ok=True)
    FILE.write_text(json.dumps(av, indent=1, sort_keys=True), "utf-8")
    if args.verdict == "bad" and con.execute("SELECT 1 FROM action WHERE key=? AND round=? AND picked=?",
                                             (args.key, rnd, args.idx)).fetchone():
        con.execute("UPDATE action SET picked=NULL, status='anatomy-bad' WHERE key=?", (args.key,))
        con.commit()
        print("  the pick is cleared: run.py --only pick picks the next candidate")
    elif args.verdict == "ok":
        con.execute("UPDATE action SET status=replace(status, '/anatomy', '') WHERE key=? AND round=? AND picked=?",
                    (args.key, rnd, args.idx))
        con.commit()
    print(args.key, rnd, args.idx, v["c"][str(args.idx)])
    return 0


def pending(con, av):
    return [(k, r, p) for k, r, p in con.execute("SELECT key, round, picked FROM action WHERE picked IS NOT NULL")
            if verdict(av, k, r, p) != "ok"]


def cmd_pending(args):
    con = sqlite3.connect(HOME / "state.sqlite")
    rows = pending(con, load())
    for k, r, p in rows:
        print(k, "round", r, "pick", p)
    print(f"{len(rows)} picks without an anatomy 'ok'")
    return 0


def cmd_sheet(args):
    """One sheet per action: its reference at the left, then every candidate numbered, 256 px each."""
    from PIL import Image, ImageDraw
    import csv
    con = sqlite3.connect(HOME / "state.sqlite")
    av = load()
    refs = {}
    rf = HOME / "refs.json"
    if rf.exists():
        refs = json.loads(rf.read_text("utf-8"))
    names = {}
    if (HOME / "actions.csv").exists():
        with (HOME / "actions.csv").open(encoding="utf-8", newline="") as f:
            names = {r["key"]: r["name"] for r in csv.DictReader(f)}
    keys = [k for k, _, _ in pending(con, av)] if not args.all else \
        [k for (k,) in con.execute("SELECT key FROM action WHERE picked IS NOT NULL")]
    SHEETS.mkdir(parents=True, exist_ok=True)
    S = 256
    for key in keys:
        rnd, picked = con.execute("SELECT round, picked FROM action WHERE key=?", (key,)).fetchone()
        cands = con.execute("SELECT idx, path FROM cand WHERE key=? AND round=? ORDER BY idx", (key, rnd)).fetchall()
        im = Image.new("RGB", (S * (len(cands) + 1), S + 22), (20, 20, 24))
        dr = ImageDraw.Draw(im)
        ref = (refs.get(key) or {}).get("ref", "")
        if ref:
            try:
                import xiref
                p, _ = xiref.ref_image(ref)
                im.paste(Image.open(p).convert("RGB").resize((S - 4, S - 4)), (2, 22))
            except Exception as e:                       # noqa: BLE001 - a missing reference still gets a sheet
                dr.text((6, 40), f"no ref: {e}"[:40], fill=(255, 120, 120))
        dr.text((4, 4), f"{names.get(key, key)}  ref", fill=(230, 200, 120))
        for i, (idx, path) in enumerate(cands, 1):
            im.paste(Image.open(path).convert("RGB").resize((S - 4, S - 4)), (i * S + 2, 22))
            v = verdict(av, key, rnd, idx) or "unchecked"
            dr.text((i * S + 4, 4), f"#{idx}{' PICK' if idx == picked else ''}  {v}",
                    fill=(255, 210, 90) if idx == picked else (200, 200, 200))
        im.save(SHEETS / f"{key.replace(':', '_')}.png")
    print(f"{len(keys)} anatomy sheets -> {SHEETS}")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("sheet")
    s.add_argument("--all", action="store_true")
    s = sub.add_parser("set")
    s.add_argument("key")
    s.add_argument("idx", type=int)
    s.add_argument("verdict", choices=["ok", "bad"])
    s.add_argument("note", nargs="*")
    s.add_argument("--round", type=int)
    sub.add_parser("pending")
    args = ap.parse_args(argv)
    return {"sheet": cmd_sheet, "set": cmd_set, "pending": cmd_pending}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
