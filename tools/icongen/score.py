"""Scores every candidate and picks one per action (docs/icon-gen/plan.md 6, Picking; thresholds from the
style guide's icon_style.readability block).

Hard checks (never picked): too close to an XIV reference icon (pHash, SigLIP), unreadable at 40 px, text.
Score: 0.45 alignment (SigLIP text-image, motif vs. picture) + 0.30 style (cosine to the approved anchors'
centroid) + 0.25 readability. Needs the venv: torch, transformers (SigLIP so400m), Pillow, numpy, imagehash.

SKELETON: readability (contrast, coverage, components at 40 px) is written; the guide's other checks
(overlays, cue rank, corners, centroid, core, family order), SigLIP and the XIV similarity check are stubs until
the downloads are approved (plan section 10). Nothing here runs a model yet.
"""
import json
import pathlib

from common import HOME, style

XIVREF = HOME / "xivref"
ANCHORS = HOME / "anchors"
WEIGHTS = {"align": 0.45, "style": 0.30, "read": 0.25}
DEFAULT_READ = {"contrast_min": 3.0, "coverage_min": 0.25, "coverage_max": 0.65, "blobs_max": 5}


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
    return r


# ---------------------------------------------------------------- readability (Pillow + numpy)

def _lum(rgb):
    import numpy as np
    c = rgb / 255.0
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    return 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]


def readability(path: pathlib.Path, rules=None):
    """At 40 px: contrast ratio subject vs. background (Otsu split on luminance), subject coverage, blob count."""
    import numpy as np
    from PIL import Image
    rules = rules or read_rules()
    im = Image.open(path).convert("RGB").resize((40, 40), Image.LANCZOS)
    L = _lum(np.asarray(im, dtype=np.float64))
    hist, edges = np.histogram(L, bins=64, range=(0, 1))
    best, t = -1, 0.5
    total = L.size
    for i in range(1, 64):
        w0, w1 = hist[:i].sum() / total, hist[i:].sum() / total
        if w0 == 0 or w1 == 0:
            continue
        m0 = (hist[:i] * edges[:i]).sum() / max(1, hist[:i].sum())
        m1 = (hist[i:] * edges[i:-1]).sum() / max(1, hist[i:].sum())
        v = w0 * w1 * (m0 - m1) ** 2
        if v > best:
            best, t = v, edges[i]
    hi, lo = L[L >= t], L[L < t]
    lh, ll = (hi.mean() if hi.size else 1.0), (lo.mean() if lo.size else 0.0)
    contrast = (lh + 0.05) / (ll + 0.05)
    # the subject is the part unlike the border
    border = np.concatenate([L[0], L[-1], L[:, 0], L[:, -1]]).mean()
    subject = (L >= t) if border < t else (L < t)
    coverage = float(subject.mean())
    blobs = _blobs(subject)
    ok = contrast >= rules["contrast_min"] and rules["coverage_min"] <= coverage <= rules["coverage_max"] \
        and blobs <= rules["blobs_max"]
    norm = min(1.0, contrast / 7.0) * 0.6 + (1 - abs(coverage - 0.45) / 0.45) * 0.4
    return {"contrast": round(float(contrast), 2), "coverage": round(coverage, 3), "blobs": blobs,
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


# ---------------------------------------------------------------- SigLIP and the XIV check (stubs)

def siglip_scores(paths, texts):
    """TODO after the download: google/siglip-so400m-patch14-384 on the GPU; per picture its alignment with its
    motif, 'text, letters' vs 'no text', and its embedding (for style and the XIV check)."""
    raise NotImplementedError("SigLIP isn't installed yet (plan section 10)")


def xiv_similarity(path):
    """TODO with option R2: pHash Hamming distance and SigLIP cosine to the nearest icon in xivref\\.
    Reject: pHash <= 10, or cosine >= icon_style.similarity.reject (0.95); flag above the pilot's 99th percentile."""
    raise NotImplementedError("the XIV reference set isn't extracted yet (plan section 5, decision D1)")


def score_all(con):
    rules = read_rules()
    rows = con.execute("SELECT key, round, idx, path FROM cand WHERE scores IS NULL").fetchall()
    for key, rnd, idx, path in rows:
        s = readability(pathlib.Path(path), rules)
        con.execute("UPDATE cand SET scores=? WHERE key=? AND round=? AND idx=?", (json.dumps(s), key, rnd, idx))
    con.commit()
    print(f"scored {len(rows)} candidates (readability only until SigLIP is installed)")


def pick_all(con):
    acts = con.execute("SELECT key, round FROM action WHERE picked IS NULL").fetchall()
    for key, rnd in acts:
        best, best_i = None, None
        for idx, sc in con.execute("SELECT idx, scores FROM cand WHERE key=? AND round=?", (key, rnd)):
            s = json.loads(sc or "{}")
            if not s.get("read_ok", False) or s.get("xiv_reject") or s.get("text"):
                continue
            total = WEIGHTS["align"] * s.get("align", 0) + WEIGHTS["style"] * s.get("style", 0) + WEIGHTS["read"] * s["read"]
            if best is None or total > best:
                best, best_i = total, idx
        status = "picked" if best_i is not None else "reroll"
        con.execute("UPDATE action SET picked=?, status=? WHERE key=?", (best_i, status, key))
    con.commit()
    print(f"picked for {len(acts)} actions")
