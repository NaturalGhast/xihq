"""The morning's contact sheet: every action's candidates at 128 and 40 px, the pick outlined, scores, flags and
the art director's verdicts; your clicks saved at once (docs/icon-gen/plan.md 6, The contact sheet).

    python tools\\icongen\\review.py [--port 8765]       serve it on 127.0.0.1 (nothing leaves the PC)
    python tools\\icongen\\review.py --build             only rebuild review\\index.html

Decisions go to review\\decisions.json: {"<key>": {"action": "pick"|"reroll"|"accept", "idx": n, "note": "..."}}.
run.py --reroll regenerates the re-roll rows. Standard library only.
"""
import argparse
import csv
import html
import http.server
import json
import pathlib
import sqlite3
import sys
import urllib.parse

from common import ACTIONS_CSV, HOME

REVIEW = HOME / "review"
DECISIONS = REVIEW / "decisions.json"
VERDICTS = REVIEW / "ad-verdicts.json"

PAGE = """<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>XI:HQ icons</title><style>
body{{background:#14161c;color:#d8dce6;font:14px Segoe UI,sans-serif;margin:0}}
header{{position:sticky;top:0;background:#1d2029;padding:8px 14px;display:flex;gap:12px;align-items:center;z-index:2}}
.row{{display:grid;grid-template-columns:240px 1fr 220px;gap:12px;padding:8px 14px;border-bottom:1px solid #262a35}}
.c{{display:inline-flex;flex-direction:column;align-items:center;margin-right:8px;cursor:pointer}}
.c img.big{{width:128px;height:128px;border:2px solid transparent}} .c.picked img.big{{border-color:#e8c060}}
.c .small{{background:#0d0f14;padding:4px;margin-top:4px}} .c .small img{{width:40px;height:40px}}
.s{{font-size:11px;color:#8a90a0}} .flag{{color:#ff9a6a}} .ad{{color:#9ad0ff}} .note{{width:200px}}
.hide{{display:none}} body.small40 .c img.big{{display:none}}
</style></head><body><header><b>XI:HQ default icons</b>
<select id="kind"><option value="">all kinds</option>{kinds}</select>
<select id="flag"><option value="">all</option><option>check</option><option>xiv</option><option>reroll</option><option>ad</option></select>
<label><input type="checkbox" id="only40"> 40 px only</label><span id="n"></span></header>
{rows}
<script>
function post(key, body){{fetch('/decision',{{method:'POST',body:JSON.stringify(Object.assign({{key}},body))}});}}
document.querySelectorAll('.c').forEach(c=>c.onclick=()=>{{const r=c.closest('.row');
  r.querySelectorAll('.c').forEach(x=>x.classList.remove('picked'));c.classList.add('picked');
  post(r.dataset.key,{{action:'pick',idx:+c.dataset.idx}});}});
document.querySelectorAll('button.reroll').forEach(b=>b.onclick=()=>{{const r=b.closest('.row');
  post(r.dataset.key,{{action:'reroll',note:r.querySelector('.note').value}});b.textContent='Re-roll queued';}});
document.querySelectorAll('button.accept').forEach(b=>b.onclick=()=>{{const r=b.closest('.row');
  post(r.dataset.key,{{action:'accept'}});b.textContent='Accepted';}});
function filt(){{const k=kind.value,f=flag.value;let n=0;document.querySelectorAll('.row').forEach(r=>{{
  const show=(!k||r.dataset.kind==k)&&(!f||r.dataset.flags.includes(f));r.classList.toggle('hide',!show);n+=show;}});
  document.getElementById('n').textContent=n+' shown';}}
kind.onchange=flag.onchange=filt;only40.onchange=()=>document.body.classList.toggle('small40',only40.checked);filt();
</script></body></html>"""


def build_sheet(con, rows=None):
    if rows is None:
        with ACTIONS_CSV.open(encoding="utf-8", newline="") as f:
            rows = list(csv.DictReader(f))
    verdicts = json.loads(VERDICTS.read_text("utf-8")) if VERDICTS.exists() else {}
    decisions = json.loads(DECISIONS.read_text("utf-8")) if DECISIONS.exists() else {}
    out = []
    for r in rows:
        act = con.execute("SELECT round, picked, status FROM action WHERE key=?", (r["key"],)).fetchone()
        if not act:
            continue
        rnd, picked, status = act
        d = decisions.get(r["key"], {})
        if d.get("action") == "pick":
            picked = d.get("idx")
        cands, flags = [], set()
        for idx, path, sc in con.execute("SELECT idx, path, scores FROM cand WHERE key=? AND round=? ORDER BY idx",
                                         (r["key"], rnd)):
            s = json.loads(sc or "{}")
            rel = pathlib.Path(path).relative_to(HOME).as_posix()
            if s.get("xiv_flag") or s.get("xiv_reject"):
                flags.add("xiv")
            info = " ".join(f"{k} {v}" for k, v in s.items() if k in ("align", "style", "read", "contrast", "coverage"))
            cands.append(f'<div class="c{" picked" if idx == picked else ""}" data-idx="{idx}">'
                         f'<img class="big" src="/f/{rel}" loading="lazy"><div class="small"><img src="/f/{rel}" loading="lazy"></div>'
                         f'<span class="s">{html.escape(info)}</span></div>')
        if status == "reroll":
            flags.add("reroll")
        v = verdicts.get(r["key"])
        if v:
            flags.add("ad")
        ad = f'<div class="ad">{html.escape(v.get("verdict", ""))}: {html.escape(v.get("note", ""))}</div>' if v else ""
        out.append(f'<div class="row" data-key="{r["key"]}" data-kind="{r["kind"]}" data-flags="{" ".join(sorted(flags))}">'
                   f'<div><b>{html.escape(r["name"])}</b><div class="s">{r["key"]} · {html.escape(r["category"])} · '
                   f'{r["element"] or "—"}</div><div class="s">{html.escape(r["motif"])}</div>'
                   f'<div class="flag">{" ".join(sorted(flags))}</div>{ad}</div>'
                   f'<div>{"".join(cands)}</div><div><input class="note" placeholder="note for a re-roll">'
                   f'<button class="reroll">Re-roll</button> <button class="accept">Accept</button></div></div>')
    kinds = "".join(f"<option>{k}</option>" for k in ("ma", "ja", "pet", "ws", "cmd", "trait"))
    REVIEW.mkdir(parents=True, exist_ok=True)
    (REVIEW / "index.html").write_text(PAGE.format(kinds=kinds, rows="\n".join(out)), "utf-8")
    print(f"sheet: {len(out)} actions -> {REVIEW / 'index.html'}")


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        p = urllib.parse.unquote(self.path.split("?")[0])
        if p in ("/", "/index.html"):
            f = REVIEW / "index.html"
        elif p.startswith("/f/"):
            f = (HOME / p[3:]).resolve()
            if HOME.resolve() not in f.parents:
                return self.send_error(403)
        else:
            return self.send_error(404)
        if not f.exists():
            return self.send_error(404)
        data = f.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8" if f.suffix == ".html" else "image/png"
                         if f.suffix == ".png" else "image/jpeg")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        if self.path != "/decision":
            return self.send_error(404)
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        key = body.pop("key", None)
        if not key:
            return self.send_error(400)
        dec = json.loads(DECISIONS.read_text("utf-8")) if DECISIONS.exists() else {}
        dec[key] = body
        DECISIONS.write_text(json.dumps(dec, indent=1), "utf-8")
        self.send_response(204)
        self.end_headers()


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--build", action="store_true")
    args = ap.parse_args(argv)
    build_sheet(sqlite3.connect(HOME / "state.sqlite"))
    if args.build:
        return 0
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print(f"http://127.0.0.1:{args.port}  (Ctrl+C to stop)")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
