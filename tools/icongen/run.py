"""The night's job: generate candidates through ComfyUI, then score, pick, finish and make the review sheet.

    <venv>\\python.exe tools\\icongen\\run.py --pilot
    <venv>\\python.exe tools\\icongen\\run.py --era-first --stop-at 06:30
    <venv>\\python.exe tools\\icongen\\run.py --rest
    <venv>\\python.exe tools\\icongen\\run.py --reroll                 the review's re-roll rows, next round
    <venv>\\python.exe tools\\icongen\\run.py --only score,pick,finish,sheet
    python tools\\icongen\\run.py --dry-run [--limit N]               prompts and seeds only; no ComfyUI

Resumable: every finished action is committed to state.sqlite before the next starts; run it again to continue.
Holds the PC awake while it runs (SetThreadExecutionState), changes no power setting. Logs to logs\\run-*.log.
See docs/icon-gen/plan.md, section 6. Generation needs the ComfyUI install in J:\\AITools and its models.
"""
import argparse
import csv
import datetime as dt
import json
import os
import logging
import pathlib
import sqlite3
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

from common import ACTIONS_CSV, HOME, seed
import prompts
import xiref

HERE = pathlib.Path(__file__).resolve().parent
COMFY = pathlib.Path(r"J:\AITools\ComfyUI\ComfyUI_windows_portable")
RAW, LOGS = HOME / "raw", HOME / "logs"
STATE = HOME / "state.sqlite"
BATCH = 4
TIMEOUT = 180

PILOT = {   # 48 actions across kinds and elements (docs/icon-gen/plan.md 8, Pilot), picked from actions.csv
    "ma": 14, "ja": 8, "pet": 4, "ws": 14, "cmd": 4, "trait": 4,
}

log = logging.getLogger("icongen")


# ---------------------------------------------------------------- state

def db():
    con = sqlite3.connect(STATE, timeout=60)   # the scorer and the generator may run at once
    con.execute("""CREATE TABLE IF NOT EXISTS cand (key TEXT, round INT, idx INT, seed INT, path TEXT, prompt TEXT,
                   style TEXT, scores TEXT, ok INT, ts TEXT, PRIMARY KEY (key, round, idx))""")
    con.execute("""CREATE TABLE IF NOT EXISTS action (key TEXT PRIMARY KEY, round INT, status TEXT, picked INT,
                   note TEXT, ts TEXT)""")
    return con


def done(con, key, round_):
    r = con.execute("SELECT COUNT(*) FROM cand WHERE key=? AND round=?", (key, round_)).fetchone()
    return r[0] >= BATCH


# ---------------------------------------------------------------- keep awake

def keep_awake(on: bool):
    try:
        import ctypes
        ES_CONTINUOUS, ES_SYSTEM_REQUIRED = 0x80000000, 0x00000001
        ctypes.windll.kernel32.SetThreadExecutionState(ES_CONTINUOUS | (ES_SYSTEM_REQUIRED if on else 0))
    except (AttributeError, OSError):
        log.warning("keep-awake not available here")


# ---------------------------------------------------------------- ComfyUI

class Comfy:
    def __init__(self, port):
        self.base = f"http://127.0.0.1:{port}"
        self.port = port
        self.proc = None
        self.client = str(uuid.uuid4())

    def up(self):
        try:
            urllib.request.urlopen(self.base + "/system_stats", timeout=3).read()
            return True
        except (urllib.error.URLError, OSError):
            return False

    def start(self):
        if self.up():
            return
        py = COMFY / "python_embeded" / "python.exe"
        cmd = [str(py), "-s", str(COMFY / "ComfyUI" / "main.py"), "--windows-standalone-build", "--port", str(self.port),
               "--disable-auto-launch", "--output-directory", str(HOME / "comfy-out"),
               "--temp-directory", str(HOME / "comfy-temp")]
        # Qwen-Image's copy-on-write weight maps run Windows out of commit (not RAM) when other apps hold a lot of
        # it: load from the file instead, unpinned. Override with ICONGEN_COMFY_ARGS.
        cmd += os.environ.get("ICONGEN_COMFY_ARGS", "--fast-disk --disable-pinned-memory").split()
        log.info("starting ComfyUI on %s", self.port)
        out = open(LOGS / "comfyui.log", "ab")
        self.proc = subprocess.Popen(cmd, cwd=str(COMFY), stdout=out, stderr=subprocess.STDOUT)
        for _ in range(240):
            if self.up():
                return
            time.sleep(1)
        raise RuntimeError("ComfyUI didn't come up in 4 minutes")

    def restart(self):
        if self.proc:
            self.proc.terminate()
            self.proc.wait(30)
            self.proc = None
        self.start()

    def upload(self, path) -> str:
        """Puts a reference picture in ComfyUI's input folder (POST /upload/image); returns its name there."""
        path = pathlib.Path(path)
        boundary = uuid.uuid4().hex
        crlf = "\r\n"
        head = "".join(f"--{boundary}{crlf}Content-Disposition: form-data; name=\"{k}\"{crlf}{crlf}{v}{crlf}"
                       for k, v in (("overwrite", "true"), ("subfolder", "icongen")))
        head += (f"--{boundary}{crlf}Content-Disposition: form-data; name=\"image\"; filename=\"{path.name}\"{crlf}"
                 f"Content-Type: image/png{crlf}{crlf}")
        body = head.encode() + path.read_bytes() + f"{crlf}--{boundary}--{crlf}".encode()
        req = urllib.request.Request(self.base + "/upload/image", body,
                                     {"Content-Type": f"multipart/form-data; boundary={boundary}"})
        r = json.loads(urllib.request.urlopen(req, timeout=60).read())
        return (r.get("subfolder", "") + "/" + r["name"]).lstrip("/")

    def run(self, workflow, timeout=TIMEOUT) -> list:
        body = json.dumps({"prompt": workflow, "client_id": self.client}).encode()
        req = urllib.request.Request(self.base + "/prompt", body, {"Content-Type": "application/json"})
        pid = json.loads(urllib.request.urlopen(req, timeout=30).read())["prompt_id"]
        t0 = time.time()
        while time.time() - t0 < timeout:
            h = json.loads(urllib.request.urlopen(f"{self.base}/history/{pid}", timeout=30).read())
            if pid in h:
                st = h[pid].get("status", {})
                if st.get("status_str") == "error":
                    raise RuntimeError(f"ComfyUI error: {st.get('messages')}")
                images = []
                for node in h[pid]["outputs"].values():
                    for im in node.get("images", []):
                        q = urllib.parse.urlencode({"filename": im["filename"], "subfolder": im["subfolder"],
                                                    "type": im["type"]})
                        images.append(urllib.request.urlopen(f"{self.base}/view?{q}", timeout=60).read())
                return images
            time.sleep(0.5)
        raise TimeoutError(f"no result in {timeout} s")


def workflow(prompt, negative, seed_, prefix, init=None, denoise=1.0):
    """init: a reference picture's name in ComfyUI's input folder (Comfy.upload). With it, the batch starts from
    that picture (img2img) and denoise says how far from it the picture may go."""
    wf = json.loads((HERE / "workflow_qwen.json").read_text("utf-8"))
    wf["6"]["inputs"]["text"] = prompt
    wf["7"]["inputs"]["text"] = negative
    wf["9"]["inputs"]["seed"] = seed_
    wf["8"]["inputs"]["batch_size"] = BATCH
    wf["11"]["inputs"]["filename_prefix"] = prefix
    if init:
        wf["20"] = {"class_type": "LoadImage", "inputs": {"image": init}}
        wf["21"] = {"class_type": "ImageScale", "inputs": {"image": ["20", 0], "upscale_method": "lanczos",
                                                          "width": 768, "height": 768, "crop": "center"}}
        wf["22"] = {"class_type": "VAEEncode", "inputs": {"pixels": ["21", 0], "vae": ["5", 0]}}
        wf["23"] = {"class_type": "RepeatLatentBatch", "inputs": {"samples": ["22", 0], "amount": BATCH}}
        wf["9"]["inputs"]["latent_image"] = ["23", 0]
        wf["9"]["inputs"]["denoise"] = denoise
        del wf["8"]
    return wf


# ---------------------------------------------------------------- the work list

def work(rows, args, con):
    """Which actions, in order: in era first (or the rest), hotbar before traits, by kind."""
    order = {"ma": 0, "ja": 1, "pet": 2, "ws": 3, "cmd": 4, "trait": 5}
    if args.reroll:
        dec = HOME / "review" / "decisions.json"
        ad = HOME / "review" / "ad-verdicts.json"
        keys = {}
        for p in (ad, dec):   # yours last: they win
            if p.exists():
                for k, v in json.loads(p.read_text("utf-8")).items():
                    if v.get("verdict", v.get("action")) in ("REROLL", "reroll"):
                        keys[k] = (v.get("note", ""), int(v.get("round", 0)))
                    elif k in keys:
                        del keys[k]
        for k, rnd in con.execute("SELECT key, round FROM action WHERE status='reroll'"):
            if rnd < 1 and k not in keys:   # nothing passed the hard checks: one more round, automatically
                keys[k] = ("", rnd)
        out = []
        for r in rows:
            if r["key"] in keys:
                note, given = keys[r["key"]]
                last = con.execute("SELECT MAX(round) FROM cand WHERE key=?", (r["key"],)).fetchone()[0] or 0
                if last > given:   # the verdict was on an older round: already rerolled
                    continue
                out.append((r, last + 1, note))
        return out
    sel = [r for r in rows if r["motif"]]
    listed = pathlib.Path(args.keys) if args.keys else HOME / "pilot.txt"   # an explicit set wins
    if args.keys or (args.pilot and listed.exists()):
        want = [k.strip() for k in listed.read_text("utf-8").split() if k.strip()]
        byk = {r["key"]: r for r in sel}
        return [(byk[k], 0, "") for k in want if k in byk]
    if args.pilot:
        picked, per = [], dict(PILOT)
        seen_el = set()
        for r in sorted(sel, key=lambda r: (order.get(r["kind"], 9), r["category"], int(r["tier"] or 1))):
            k = r["kind"]
            if per.get(k, 0) <= 0:
                continue
            spread = (k, r["category"], r["accent"])
            if spread in seen_el and k in ("ma", "ws"):
                continue
            seen_el.add(spread)
            picked.append(r)
            per[k] -= 1
        sel = picked
    elif args.era_first:
        sel = [r for r in sel if r["era"] == "1"]
    elif args.rest:
        sel = [r for r in sel if r["era"] != "1"]
    sel.sort(key=lambda r: (r["hotbar"] != "1", order.get(r["kind"], 9), r["category"], int(r["id"])))
    return [(r, 0, "") for r in sel]


# ---------------------------------------------------------------- main

def as_motif(r, note):
    """A review note that is a whole picture (6 words or more) replaces the motif: appended, the old motif's
    words (a wielder's verb, a setting) still get drawn. A short note is appended."""
    if len(note.split()) >= 6:
        return dict(r, motif=note), ""
    return r, note


def seed_for(r, st, round_):
    """Family members share one seed so their pictures match (style guide 8, tiers.seed: family)."""
    fam = (st.get("tiers") or {}).get("seed") == "family"
    return seed(f"{r['kind']}|{r['category']}|{r['family']}" if fam else r["key"], st["version"], round_)


def stop_time(s):
    if not s:
        return None
    h, m = map(int, s.split(":"))
    now = dt.datetime.now()
    t = now.replace(hour=h, minute=m, second=0, microsecond=0)
    return t if t > now else t + dt.timedelta(days=1)


def generate(args, rows):
    con = db()
    todo = work(rows, args, con)
    if args.limit:
        todo = todo[:args.limit]
    st = prompts.load()
    if args.dry_run:
        for r, rnd, note in todo:
            p, neg = prompts.build(*as_motif(r, note)[:1], st, as_motif(r, note)[1])
            print(f"{r['key']:12} seed {seed_for(r, st, rnd):10}  {p}")
        print(f"{len(todo)} actions")
        return
    comfy = Comfy(args.port)
    comfy.start()
    log.info("warming up (the first run loads the models: 4-7 min)")
    comfy.run(workflow("a plain dark square", "", 1, "icongen/warmup"), timeout=1200)
    stop = stop_time(args.stop_at)
    t0, n = time.time(), 0
    uploaded = {}
    for r, rnd, note in todo:
        if stop and dt.datetime.now() >= stop:
            log.info("stop time reached")
            break
        if done(con, r["key"], rnd):
            continue
        p, neg = prompts.build(*as_motif(r, note)[:1], st, as_motif(r, note)[1])
        s = seed_for(r, st, rnd)
        init, denoise = xiref.ref_image(r.get("ref", ""))
        if init:
            if init not in uploaded:
                uploaded[init] = comfy.upload(init)
            init = uploaded[init]
        out = RAW / r["kind"] / str(r["id"])
        out.mkdir(parents=True, exist_ok=True)
        for attempt in range(3):
            try:
                images = comfy.run(workflow(p, neg, s, f"icongen/{r['kind']}_{r['id']}_r{rnd}", init, denoise))
                break
            except (OSError, RuntimeError, TimeoutError) as e:
                log.warning("%s: %s (attempt %d)", r["key"], e, attempt + 1)
                if attempt == 1:
                    comfy.restart()
        else:
            log.error("%s: skipped", r["key"])
            continue
        now = dt.datetime.now().isoformat(timespec="seconds")
        with con:
            for i, data in enumerate(images[:BATCH]):
                path = out / f"r{rnd}_c{i}.png"
                path.write_bytes(data)
                con.execute("INSERT OR REPLACE INTO cand VALUES (?,?,?,?,?,?,?,?,?,?)",
                            (r["key"], rnd, i, s, str(path), p, st["version"], None, None, now))
            con.execute("INSERT OR REPLACE INTO action VALUES (?,?,?,?,?,?)", (r["key"], rnd, "generated", None, note, now))
        n += 1
        log.info("%s %s (round %d) done", r["key"], r["name"], rnd)
        if n % 25 == 0:
            rate = (time.time() - t0) / n
            log.info("%d/%d, %.1f s per action, about %.1f h left", n, len(todo), rate, rate * (len(todo) - n) / 3600)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--pilot", action="store_true")
    g.add_argument("--era-first", action="store_true")
    g.add_argument("--rest", action="store_true")
    g.add_argument("--reroll", action="store_true")
    ap.add_argument("--only", help="comma list of steps: generate,score,pick,finish,sheet")
    ap.add_argument("--stop-at", help="HH:MM: stop generating then, leaving time to score and build the sheet")
    ap.add_argument("--port", type=int, default=8190)
    ap.add_argument("--keys", help="a file of action keys (one per line): only these, in this order")
    ap.add_argument("--refs", help="JSON {key: {ref, motif}}: each action's XI reference and motif (xiref.py)")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--dry-run", action="store_true", help="print prompts and seeds; touch nothing")
    args = ap.parse_args(argv)

    with ACTIONS_CSV.open(encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))
    refs = HOME / "xiref" / "refs.json"
    refs = pathlib.Path(args.refs) if args.refs else refs
    if refs.exists():   # each action's XI reference picture and its motif written from it
        rj = json.loads(refs.read_text("utf-8"))
        for r in rows:
            e = rj.get(r["key"])
            if e:
                r["ref"] = e.get("ref", "")
                if e.get("motif"):
                    r["motif"] = e["motif"]
                if "accent" in e:   # "" drops the element accent line (a capture already carries XI's own look)
                    r["accent"] = e["accent"]
    steps = (args.only or "generate,score,pick,finish,sheet").split(",")
    if args.dry_run:
        generate(args, rows)
        return 0

    LOGS.mkdir(parents=True, exist_ok=True)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s", handlers=[
        logging.FileHandler(LOGS / f"run-{dt.datetime.now():%Y%m%d-%H%M}.log", encoding="utf-8"),
        logging.StreamHandler(sys.stdout)])
    keep_awake(True)
    try:
        if "generate" in steps:
            generate(args, rows)
        if set(steps) & {"score", "pick", "finish"}:
            import score   # needs the venv (torch, SigLIP, Pillow)
            con = db()
            if "score" in steps:
                score.score_all(con)
            if "pick" in steps:
                score.pick_all(con)
            if "finish" in steps:
                import finish
                finish.finish_all(con)
        if "sheet" in steps:
            import review
            review.build_sheet(db(), rows)
    finally:
        keep_awake(False)
    return 0


if __name__ == "__main__":
    sys.exit(main())
