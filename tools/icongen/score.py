"""Scores every candidate and picks one per action (docs/icon-gen/plan.md 6, Picking; limits from the style guide's
icon_style.thresholds, section 6).

Each candidate is finished to 128 px first (finish.py: what would ship) and measured there.

Hard checks (never picked): an anatomy verdict of "bad" (anatomy.py: an extra, missing or deformed limb or
feature, never shipped whatever else it scores), readable at 40 px (contrast, coverage, clutter, dominance), contrast under XI:HQ's dims, the text
detector, and the XIV check (pHash distance <= 10, or SigLIP cosine >= 0.95 to any icon in xivref).
Ranked, not gated (the guide sets those gates from the pilot): element cue rank on the greyscale 40 px image and
calm corners; a pick failing one is marked "check".
Score: 0.45 alignment (SigLIP, motif vs. picture, as a percentile over all candidates) + 0.30 style (cosine to the
anchors' centroid; until there are anchors its weight goes to alignment) + 0.25 readability.
Needs the venv: torch, transformers (SigLIP so400m), Pillow, numpy, imagehash.
"""
import json
import pathlib

from common import ELEMENTS, HOME, style

XIVREF = HOME / "xivref"
ANCHORS = HOME / "anchors"
WEIGHTS = {"align": 0.45, "style": 0.30, "read": 0.25}
DEFAULT_READ = {"contrast_min": 3.0, "coverage_min": 0.25, "coverage_max": 0.65, "blobs_max": 5, "dim_min": 1.4,
                "dominance_min": 0.50}


def read_rules():
    """Hard limits from the style guide's icon_style.thresholds (section 6)."""
    r = dict(DEFAULT_READ)
    try:
        t = style().get("thresholds") or {}
    except (OSError, SystemExit):
        return r
    if (t.get("contrast") or {}).get("hard"):
        r["contrast_min"] = float(t["contrast"]["hard"])
    cov = (t.get("coverage") or {}).get("hard")
    if cov:
        r["coverage_min"], r["coverage_max"] = float(cov[0]), float(cov[1])
    if (t.get("components") or {}).get("hard_max"):
        r["blobs_max"] = int(t["components"]["hard_max"])
    cal = HOME / "calibration.json"   # gates set from the pilot's reviewed picks (the guide's "set from the pilot")
    if cal.exists():
        r.update({k: v for k, v in json.loads(cal.read_text("utf-8")).items() if k in r})
    return r


# ---------------------------------------------------------------- readability (Pillow + numpy)

def _lum(rgb):
    import numpy as np
    c = rgb / 255.0
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    return 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]


SUBJECT_T = 0.30   # colour distance (0-1) from the outer ring's median that counts as subject (pilot-set)


def subject_mask(a40):
    """The subject at 40 px: what differs from the background, taken as the median colour of the outer 3 px ring
    (the style guide's least_outer_ring rule). Includes the subject's glow, which reads as part of it at 40 px."""
    import numpy as np
    ring = np.concatenate([a40[:3].reshape(-1, 3), a40[-3:].reshape(-1, 3), a40[:, :3].reshape(-1, 3),
                           a40[:, -3:].reshape(-1, 3)])
    d = np.sqrt(((a40 - np.median(ring, axis=0)) ** 2).sum(-1)) / 255.0
    return d > SUBJECT_T


def frame_sides(path, depth=10, ref=16, step=0.05, share=0.7):
    """How many sides carry a drawn frame: a line within 10 px of the edge, brighter than the art 16 px in, along
    at least 70 % of the side (at 128 px). A frame or a rounded tile lights 3-4 sides; clean art 0-1."""
    import numpy as np
    from PIL import Image
    L = _lum(np.asarray(Image.open(path).convert("RGB"), dtype=np.float64))
    n = L.shape[0]
    count = 0
    for S in (L, L[::-1], L.T, L.T[::-1]):
        inner = S[ref, 8:n - 8]
        if max(float(((S[d, 8:n - 8] - inner) > step).mean()) for d in range(1, depth)) >= share:
            count += 1
    return count


def readability(path: pathlib.Path, rules=None):
    """At 40 px: WCAG contrast between the subject and the rest, subject coverage, blob count; and frames."""
    import numpy as np
    from PIL import Image
    rules = rules or read_rules()
    im = Image.open(path).convert("RGB").resize((40, 40), Image.LANCZOS)
    a = np.asarray(im, dtype=np.float64)
    L = _lum(a)
    subject = subject_mask(a)
    contrast = _ratio(L, subject) if subject.any() and (~subject).any() else 1.0
    coverage = float(subject.mean())
    blobs = _blobs(subject)
    frames = frame_sides(path)
    ok = contrast >= rules["contrast_min"] and rules["coverage_min"] <= coverage <= rules["coverage_max"]         and blobs <= rules["blobs_max"] and frames < 3
    norm = min(1.0, contrast / 7.0) * 0.6 + max(0.0, 1 - abs(coverage - 0.30) / 0.30) * 0.4
    return {"contrast": round(float(contrast), 2), "coverage": round(coverage, 3), "blobs": blobs, "frames": frames,
            "read_ok": bool(ok), "read": round(float(max(0.0, norm)), 3)}


def _blobs(mask):
    h, w = mask.shape
    seen = [[False] * w for _ in range(h)]
    n = 0
    for y in range(h):
        for x in range(w):
            if mask[y, x] and not seen[y][x]:
                size, stack = 0, [(y, x)]
                seen[y][x] = True
                while stack:
                    cy, cx = stack.pop()
                    size += 1
                    for ny, nx in ((cy + 1, cx), (cy - 1, cx), (cy, cx + 1), (cy, cx - 1)):
                        if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny][nx]:
                            seen[ny][nx] = True
                            stack.append((ny, nx))
                if size >= 4:   # specks don't count
                    n += 1
    return n


# ---------------------------------------------------------------- the guide's other pixel checks

DIMS = {"recast": ((0, 0, 0), 0.60), "cant_use": ((20, 20, 20), 0.66), "short": ((31, 0, 0), 0.55),
        "inactive": ((0, 0, 0), 0.50)}
DIM_MIN = 1.4


def _otsu_mask(L):
    import numpy as np
    hist, edges = np.histogram(L, bins=64, range=(0, 1))
    best, t, total = -1, 0.5, L.size
    for i in range(1, 64):
        w0, w1 = hist[:i].sum() / total, hist[i:].sum() / total
        if w0 == 0 or w1 == 0:
            continue
        m0 = (hist[:i] * edges[:i]).sum() / max(1, hist[:i].sum())
        m1 = (hist[i:] * edges[i:-1]).sum() / max(1, hist[i:].sum())
        v = w0 * w1 * (m0 - m1) ** 2
        if v > best:
            best, t = v, edges[i]
    border = np.concatenate([L[0], L[-1], L[:, 0], L[:, -1]]).mean()
    return (L >= t) if border < t else (L < t)


def _ratio(L, mask):
    a = L[mask].mean() if mask.any() else 0.0
    b = L[~mask].mean() if (~mask).any() else 0.0
    hi, lo = max(a, b), min(a, b)
    return float((hi + 0.05) / (lo + 0.05))


def pixel_checks(path: pathlib.Path, kind="", tiered=False, zones=None):
    """Contrast under the dims (same mask), dominance, calm corners (95th-percentile Y per zone at 128)."""
    import numpy as np
    from PIL import Image
    im = Image.open(path).convert("RGB")
    a128 = np.asarray(im, dtype=np.float64)
    a40 = np.asarray(im.resize((40, 40), Image.LANCZOS), dtype=np.float64)
    L = _lum(a40)
    mask = subject_mask(a40)
    out = {}
    worst = 99.0
    for name, (rgb, alpha) in DIMS.items():
        if name == "inactive" and kind == "trait":
            continue   # traits are drawn undimmed (style guide D8)
        blended = a40 * (1 - alpha) + np.array(rgb, dtype=np.float64) * alpha
        r = _ratio(_lum(blended), mask)
        out[f"dim_{name}"] = round(r, 2)
        worst = min(worst, r)
    out["dims_ok"] = bool(worst >= DIM_MIN)
    lab = _components(mask)
    if lab:
        out["dominance"] = round(max(lab) / max(1, sum(lab)), 3)
    L128 = _lum(a128)
    bad = []
    for zname, z in (zones or {}).items():
        calm = z.get("calm") or []
        applies = "all" in calm or kind in calm or (tiered and "tiered" in calm) or \
            (kind == "ma" and "ma" in calm) or (kind == "ma" and tiered and "tiered" in calm)
        if not applies:
            continue
        w, h = z.get("size", [32, 32])
        ys = slice(0, h) if zname.startswith("top") else slice(128 - h, 128)
        xs = slice(0, w) if zname.endswith("left") else slice(128 - w, 128)
        p95 = float(np.percentile(L128[ys, xs], 95))
        out[f"corner_{zname}"] = round(p95, 3)
        if p95 > float(z.get("max_y", 0.1)):
            bad.append(zname)
    out["corners_ok"] = not bad
    if bad:
        out["corners_bad"] = bad
    return out


def _components(mask):
    h, w = mask.shape
    seen = [[False] * w for _ in range(h)]
    sizes = []
    for y in range(h):
        for x in range(w):
            if mask[y, x] and not seen[y][x]:
                size, stack = 0, [(y, x)]
                seen[y][x] = True
                while stack:
                    cy, cx = stack.pop()
                    size += 1
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            ny, nx = cy + dy, cx + dx
                            if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny][nx]:
                                seen[ny][nx] = True
                                stack.append((ny, nx))
                if size >= 3:
                    sizes.append(size)
    return sizes


# ---------------------------------------------------------------- SigLIP

MODEL_ID = "google/siglip-so400m-patch14-384"
TEXT_PROMPTS = ("an icon with text, letters and writing on it", "an icon with no text")
XIV_PHASH_REJECT = 10
XIV_COS_REJECT = 0.95
XIV_COS_FLAG = 0.92
LOOKALIKE = 0.92
_siglip = None


class Siglip:
    def __init__(self):
        import os
        os.environ.setdefault("HF_HOME", str(HOME / "cache" / "hf"))
        import torch
        from transformers import AutoModel, AutoProcessor
        self.torch = torch
        self.dev = "cuda" if torch.cuda.is_available() else "cpu"
        dtype = torch.float16 if self.dev == "cuda" else torch.float32
        self.model = AutoModel.from_pretrained(MODEL_ID, torch_dtype=dtype).to(self.dev).eval()
        self.proc = AutoProcessor.from_pretrained(MODEL_ID)
        self.dtype = dtype

    def images(self, pil_images, bs=32):
        import numpy as np
        outs = []
        with self.torch.no_grad():
            for i in range(0, len(pil_images), bs):
                x = self.proc(images=pil_images[i:i + bs], return_tensors="pt")["pixel_values"].to(self.dev, self.dtype)
                e = self.model.get_image_features(pixel_values=x)
                e = getattr(e, "pooler_output", e)
                outs.append(self.torch.nn.functional.normalize(e.float(), dim=-1).cpu().numpy())
        return np.concatenate(outs) if outs else np.zeros((0, 1152), dtype="float32")

    def texts(self, texts, bs=64):
        import numpy as np
        outs = []
        with self.torch.no_grad():
            for i in range(0, len(texts), bs):
                t = self.proc(text=list(texts[i:i + bs]), padding="max_length", truncation=True, max_length=64,
                              return_tensors="pt")
                e = self.model.get_text_features(input_ids=t["input_ids"].to(self.dev))
                e = getattr(e, "pooler_output", e)
                outs.append(self.torch.nn.functional.normalize(e.float(), dim=-1).cpu().numpy())
        return np.concatenate(outs)

    def scale_bias(self):
        return float(self.model.logit_scale.exp().item()), float(self.model.logit_bias.item())


def siglip():
    global _siglip
    if _siglip is None:
        _siglip = Siglip()
    return _siglip


def _grey40(im):
    from PIL import Image
    return im.convert("L").resize((40, 40), Image.LANCZOS).resize((384, 384), Image.BICUBIC).convert("RGB")


def xiv_reference():
    """The XIV reference set's SigLIP embeddings and pHashes, computed once and cached (outside the repo)."""
    import imagehash
    import numpy as np
    from PIL import Image
    cache = HOME / "cache" / "xivref.npz"
    files = sorted(XIVREF.glob("**/*.png"))
    if cache.exists():
        z = np.load(cache, allow_pickle=False)
        if int(z["n"]) == len(files):
            return z["emb"], z["ph"]
    m = siglip()
    embs, phs = [], []
    for i in range(0, len(files), 64):
        ims = [Image.open(f).convert("RGB") for f in files[i:i + 64]]
        embs.append(m.images(ims))
        phs += [int(str(imagehash.phash(im.resize((128, 128)))), 16) for im in ims]
    emb = np.concatenate(embs) if embs else np.zeros((0, 1152), dtype="float32")
    ph = np.array(phs, dtype=np.uint64)
    cache.parent.mkdir(parents=True, exist_ok=True)
    np.savez(cache, emb=emb, ph=ph, n=len(files))
    return emb, ph


def _hamming(a, arr):
    import numpy as np
    x = np.bitwise_xor(arr, np.uint64(a))
    return np.array([bin(int(v)).count("1") for v in x])


def xiv_similarity(path, emb=None, ref=None):
    """pHash Hamming distance and SigLIP cosine to the nearest icon in xivref."""
    import imagehash
    from PIL import Image
    ref_emb, ref_ph = ref if ref is not None else xiv_reference()
    if len(ref_ph) == 0:
        return {"xiv_phash": None, "xiv_cos": None}
    im = Image.open(path).convert("RGB")
    h = int(str(imagehash.phash(im.resize((128, 128)))), 16)
    d = int(_hamming(h, ref_ph).min())
    if emb is None:
        emb = siglip().images([im])[0]
    cos = ref_emb @ emb
    j = int(cos.argmax())
    return {"xiv_phash": d, "xiv_cos": round(float(cos[j]), 4), "xiv_nearest": j}


def siglip_scores(paths, texts):
    """Per picture: its embedding, alignment with its motif (cosine), and the text detector (softmax of the two
    text prompts' logits)."""
    import numpy as np
    from PIL import Image
    m = siglip()
    ims = [Image.open(p).convert("RGB") for p in paths]
    emb = m.images(ims)
    temb = m.texts(texts)
    det = m.texts(TEXT_PROMPTS)
    scale, _ = m.scale_bias()
    align = (emb * temb).sum(1)
    lt = scale * (emb @ det.T)
    p_text = np.exp(lt[:, 0]) / np.exp(lt).sum(1)
    return emb, align, p_text


def cue_rank(paths, elements, collapse):
    """The element's rank among the eight cue phrases on the greyscale 40 px image, and whether it outranks every
    element it collapses with in colour (style guide 4)."""
    from PIL import Image
    g = style()
    els = g.get("elements") or {}
    phrases = [str((els.get(i) or els.get(str(i)) or {}).get("cue", ELEMENTS[i])) for i in range(8)]
    m = siglip()
    temb = m.texts(phrases)
    emb = m.images([_grey40(Image.open(p)) for p in paths])
    sims = emb @ temb.T
    out = []
    for row, el in zip(sims, elements):
        if el not in ELEMENTS:
            out.append(None)
            continue
        i = ELEMENTS.index(el)
        order = list((-row).argsort())
        rank = order.index(i) + 1
        partners = {b if a == i else a for a, b in collapse if i in (a, b)}
        above = all(row[i] > row[p] for p in partners)
        out.append({"cue_rank": rank, "cue_ok": bool(rank <= 2 and above)})
    return out


# ---------------------------------------------------------------- scoring and picking

def _finished(path):
    """The candidate as it would ship: finish.py to 128 px, kept beside the raw picture."""
    import finish
    src = pathlib.Path(path)
    dst = src.with_suffix(".f128.jpg")
    if not dst.exists():
        finish.finish(src, dst)
    return dst


def _rows_by_key():
    import csv
    from common import ACTIONS_CSV
    with ACTIONS_CSV.open(encoding="utf-8", newline="") as f:
        return {r["key"]: r for r in csv.DictReader(f)}


def score_all(con, batch=64):
    import numpy as np
    rules = read_rules()
    g = style()
    zones = ((g.get("thresholds") or {}).get("corners") or {}).get("zones") or {}
    collapse = [tuple(p) for p in (g.get("collapse_pairs") or [])]
    acts = _rows_by_key()
    todo = con.execute("SELECT key, round, idx, path, prompt FROM cand WHERE scores IS NULL").fetchall()
    ref = xiv_reference()
    EMB.mkdir(parents=True, exist_ok=True)
    for i in range(0, len(todo), batch):
        part = todo[i:i + batch]
        fin = [_finished(p) for _, _, _, p, _ in part]
        motifs = []
        for key, _, _, _, prompt in part:
            r = acts.get(key, {})
            motifs.append(" ".join(x for x in (r.get("motif", ""), r.get("subject", "")) if x) or prompt[-300:])
        emb, align, p_text = siglip_scores([p for _, _, _, p, _ in part], motifs)
        femb = siglip().images([__import__("PIL.Image", fromlist=["Image"]).open(f).convert("RGB") for f in fin])
        cues = cue_rank(fin, [acts.get(k, {}).get("accent", "") for k, *_ in part], collapse)
        for j, (key, rnd, idx, path, _) in enumerate(part):
            r = acts.get(key, {})
            s = readability(fin[j], rules)
            s.update(pixel_checks(fin[j], r.get("kind", ""), int(r.get("tiers") or 1) > 1, zones))
            s.update(xiv_similarity(fin[j], femb[j], ref))
            s["align_cos"] = round(float(align[j]), 4)
            s["p_text"] = round(float(p_text[j]), 3)
            s["text"] = bool(p_text[j] > 0.60)
            s["xiv_reject"] = bool(s.get("xiv_phash") is not None and
                                   (s["xiv_phash"] <= XIV_PHASH_REJECT or s["xiv_cos"] >= XIV_COS_REJECT))
            s["xiv_flag"] = bool(s.get("xiv_cos") is not None and s["xiv_cos"] >= XIV_COS_FLAG)
            if cues[j]:
                s.update(cues[j])
            np.save(EMB / f"{key.replace(':', '_')}_r{rnd}_c{idx}.npy", femb[j])
            con.execute("UPDATE cand SET scores=? WHERE key=? AND round=? AND idx=?", (json.dumps(s), key, rnd, idx))
        con.commit()
        print(f"scored {min(i + batch, len(todo))}/{len(todo)}", flush=True)


EMB = HOME / "cache" / "emb"


def _anchor_centroid():
    import numpy as np
    from PIL import Image
    files = sorted(list(ANCHORS.glob("*.jpg")) + list(ANCHORS.glob("*.png")))
    if not files:
        return None
    emb = siglip().images([Image.open(f).convert("RGB") for f in files])
    c = emb.mean(0)
    return c / np.linalg.norm(c)


def _read_ok(s, rules):
    """Readability against the current gates (they may have moved since the candidate was scored)."""
    return s.get("contrast", 0) >= rules["contrast_min"] and         rules["coverage_min"] <= s.get("coverage", 0) <= rules["coverage_max"] and         s.get("blobs", 99) <= rules["blobs_max"] and s.get("frames", 0) < 3


def pick_all(con, repick=False):
    """Per action: the best candidate passing the hard checks; those that also pass the ranked checks (cue,
    corners) come first. None pass -> reroll."""
    import numpy as np
    allc = sorted(json.loads(sc).get("align_cos", 0) for (sc,) in
                  con.execute("SELECT scores FROM cand WHERE scores IS NOT NULL"))
    centroid = _anchor_centroid()
    rules = read_rules()

    def pct(v):
        if not allc:
            return 0.0
        import bisect
        return bisect.bisect_left(allc, v) / len(allc)

    import anatomy
    anat = anatomy.load()
    where = "" if repick else "WHERE picked IS NULL"
    acts = con.execute(f"SELECT key, round FROM action {where}").fetchall()
    n_pick = n_re = 0
    for key, rnd in acts:
        cands = []
        for idx, sc in con.execute("SELECT idx, scores FROM cand WHERE key=? AND round=?", (key, rnd)):
            s = json.loads(sc or "{}")
            dims = [v for k2, v in s.items() if k2.startswith("dim_")]
            if anatomy.bad(anat, key, rnd, idx):
                continue
            if not s or not _read_ok(s, rules) or (dims and min(dims) < rules["dim_min"]) or s.get("xiv_reject")                     or s.get("text") or s.get("dominance", 1.0) < rules["dominance_min"]:
                continue
            sty = 0.0
            if centroid is not None:
                e = EMB / f"{key.replace(':', '_')}_r{rnd}_c{idx}.npy"
                if e.exists():
                    sty = float(np.load(e) @ centroid)
            w_al, w_st = (WEIGHTS["align"], WEIGHTS["style"]) if centroid is not None else (0.64, 0.0)
            total = w_al * pct(s.get("align_cos", 0)) + w_st * sty + (1 - w_al - w_st) * s.get("read", 0)
            soft = int(s.get("cue_ok", True)) + int(s.get("corners_ok", True))
            cands.append((soft, total, idx))
        if cands:
            cands.sort(reverse=True)
            best = cands[0]
            close = len(cands) > 1 and cands[1][0] == best[0] and best[1] - cands[1][1] < 0.02
            status = "picked" + ("/check" if close or best[0] < 2 else "") +                 ("" if anatomy.verdict(anat, key, rnd, best[2]) == "ok" else "/anatomy")
            con.execute("UPDATE action SET picked=?, status=? WHERE key=?", (best[2], status, key))
            n_pick += 1
        else:
            con.execute("UPDATE action SET picked=NULL, status='reroll' WHERE key=?", (key,))
            n_re += 1
    con.commit()
    print(f"picked {n_pick}, reroll {n_re}")
    apply_reviews(con)


def apply_reviews(con):
    """The reviewed choices beat the scorer: the art director's verdicts, then the user's clicks (decisions.json).
    A verdict applies to the round it was given on (its "round", or 0)."""
    import anatomy
    anat = anatomy.load()
    n = 0
    for f in (HOME / "review" / "ad-verdicts.json", HOME / "review" / "decisions.json"):
        if not f.exists():
            continue
        for key, v in json.loads(f.read_text("utf-8")).items():
            row = con.execute("SELECT round FROM action WHERE key=?", (key,)).fetchone()
            if not row or row[0] != int(v.get("round", 0)):
                continue
            verdict = str(v.get("verdict", v.get("action", ""))).upper()
            if v.get("pick") is not None and anatomy.bad(anat, key, row[0], int(v["pick"])):
                print(f"{key}: review picked #{v['pick']}, which failed the anatomy check: not taken")
                continue
            if v.get("pick") is not None and verdict in ("ACCEPT", "FIX", "PICK", ""):
                con.execute("UPDATE action SET picked=?, status='picked/reviewed' WHERE key=?", (int(v["pick"]), key))
                n += 1
            elif verdict == "REROLL":
                con.execute("UPDATE action SET picked=NULL, status='reroll' WHERE key=?", (key,))
    con.commit()
    if n:
        print(f"{n} picks from reviews")
