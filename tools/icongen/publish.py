"""Puts the accepted icons into the add-on: addon\\xihq\\icons\\<kind>\\<id>.jpg, index.lua and manifest.json
(docs/icon-gen/plan.md 1, How shipped defaults fit). Run only after the review, the qa-lead check (plan 7d)
and with no BLOCKING accessibility finding open. Refuses to publish while any pick lacks an anatomy "ok"
(anatomy.py: no hallucinated or missing limbs or features, ever).

    python tools\\icongen\\publish.py [--dry-run]

index.lua maps every icon key to its file (actions with the same picture share one file). manifest.json holds
each file's sha256 with its prompt, model, seed, style version and highest XIV similarity: the packaging
scripts ship a JPG only when its hash is listed. Standard library only.
"""
import argparse
import csv
import datetime as dt
import hashlib
import json
import shutil
import sqlite3
import sys

from common import ACTIONS_CSV, HOME, REPO

FINAL = HOME / "final"
ICONS = REPO / "addon" / "xihq" / "icons"
MODEL = "Qwen-Image fp8 + Qwen-Image-Lightning 8-step V2.0 (Apache 2.0)"


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args(argv)

    with ACTIONS_CSV.open(encoding="utf-8", newline="") as f:
        rows = {r["key"]: r for r in csv.DictReader(f)}
    con = sqlite3.connect(HOME / "state.sqlite")
    import anatomy
    unchecked = anatomy.pending(con, anatomy.load())
    if unchecked:
        print(f"{len(unchecked)} picks have no anatomy 'ok' (e.g. {', '.join(k for k, _, _ in unchecked[:8])}):"
              " run anatomy.py sheet, check them, then publish. Nothing published.")
        if not args.dry_run:
            return 1
    picks = con.execute("""SELECT a.key, c.seed, c.prompt, c.style, c.scores FROM action a JOIN cand c ON c.key = a.key
                           AND c.round = a.round AND c.idx = a.picked WHERE a.picked IS NOT NULL""").fetchall()
    by_hash, index, manifest, missing = {}, {}, {}, []
    for key, seed_, prompt, style_v, scores in picks:
        kind, id_ = key.split(":", 1)
        src = FINAL / kind / f"{int(id_):04d}.jpg"
        if not src.exists():
            missing.append(key)
            continue
        data = src.read_bytes()
        h = hashlib.sha256(data).hexdigest()
        rel = by_hash.get(h) or f"{kind}/{int(id_):04d}.jpg"
        by_hash[h] = rel
        index[key] = rel
        if rel not in manifest:
            s = json.loads(scores or "{}")
            manifest[rel] = {"sha256": h, "bytes": len(data), "keys": [], "model": MODEL, "seed": seed_,
                             "style": style_v, "prompt": prompt, "xiv_max": s.get("xiv_max")}
            if not args.dry_run:
                (ICONS / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, ICONS / rel)
        manifest[rel]["keys"].append(key)
    hot = [k for k, r in rows.items() if r["hotbar"] == "1"]
    without = [k for k in hot if k not in index]
    print(f"{len(index)} keys, {len(manifest)} files, {sum(m['bytes'] for m in manifest.values()) / 1e6:.1f} MB")
    if missing:
        print(f"picked but not finished: {len(missing)} (run.py --only finish)")
    if without:
        print(f"hotbar actions with no icon: {len(without)}, e.g. {', '.join(without[:8])}")
    if args.dry_run:
        return 0
    lines = ["--[[", "* XIHQ - the default action icons: [icon key] = file under this folder. Made by",
             "* tools/icongen/publish.py; manifest.json says how each was made.", "--]]", "", "return {"]
    lines += [f"    ['{k}'] = '{v}'," for k, v in sorted(index.items())]
    lines.append("};")
    (ICONS / "index.lua").write_text("\n".join(lines) + "\n", "utf-8", newline="\n")
    (ICONS / "manifest.json").write_text(json.dumps({"written": dt.date.today().isoformat(), "files": manifest},
                                                    indent=1, sort_keys=True), "utf-8", newline="\n")
    print(f"-> {ICONS}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
