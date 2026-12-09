"""Give every hotbar action its XI reference for the full run: refs.json {key: {ref, motif, accent?, why}}.

  map_refs.py OUT.json [--missing MISSING.txt]

Sources (xiref.py resolves them):
- spells and abilities: AltanaViewer effect captures, capture:altana_suite/effect/<Cat>/<nnn>_<Name>/ref
  (ref_sprite where onbody.py flagged the effect as lighting mostly the target)
- weapon skills: AltanaViewer weapon-skill captures (ws/<Type>/<nnn>_<Name>/ref, made by --ws-refs)
- pets: renders of XI's own models (avatars, jug-pet families, the wyvern, the automaton)
Actions without one (Trusts, general commands, unmatched names) are left out and listed: they get no icon from
words alone (the first full run's lesson: no XI picture, no Vana'diel in the icon).

For a capture the motif is written from the picture itself (its two main colours and whether its light is sharp
rays or soft glow): the reference carries XI's shape, the words only its colour, with no nouns the generator would
draw. The element accent line is dropped for captures (its stock shape fought XI's own)."""
import argparse
import colorsys
import csv
import json
import pathlib
import re

import numpy as np
from PIL import Image

from common import ACTIONS_CSV
from xiref import RENDERS

SUITE = RENDERS / "altana_suite"
MA_DIRS = {"Songs": ["Song"], "Ninjutsu": ["Ninjutsu"], "Summoning Magic": ["Summoning_Magic"],
           "Blue Magic": ["Blue_Magic"], "Geomancy": ["Geomancer"]}
MA_DEFAULT = ["White_Magic", "Black_Magic"]
JA_DIRS = {"COR": ["Corsair", "Ability"], "RUN": ["Rune_Fencer", "Ability"]}
JA_DEFAULT = ["Ability"]

# pet subject words (actions.csv "subject") -> render
PET_RENDER = [
    (r"shadow demon|bat-winged", "avatars/Diabolos_(Summon)"), (r"granite giant|stone giant", "avatars/Titan_(Summon)"),
    (r"horseman", "avatars/Odin_(Summon)"), (r"harp-bearing|songbird spirit", "avatars/Siren_(Summon)"),
    (r"finned serpent", "avatars/Leviathan_(Summon)"), (r"green-feathered|jade-feathered", "avatars/Garuda_(Summon)"),
    (r"silver wolf", "avatars/Fenrir_(Summon)"), (r"flame-wreathed|molten-skinned", "avatars/Ifrit_(Summon)"),
    (r"snow maiden|snow spirit|icy spirit", "avatars/Shiva_(Summon)"), (r"crowned cat", "avatars/Cait_Sith_(Summon)"),
    (r"ruby gem|gem on its brow", "avatars/Carbuncle_(Summon)"), (r"storm sage", "avatars/Ramuh_(Summon)"),
    (r"fortress guardian", "avatars/Alexander_(Summon)"), (r"void creature", "avatars/Atomos_(Summon)"),
    (r"wyvern", "dragons/Wyvern_(Pet)"), (r"automaton", "pilot_refs/Automaton"),
    (r"rabbit|hare", "pilot_refs/Rabbit"), (r"\bfly\b|gnat|mosquito", "pilot_refs/Fly"), (r"leech", "pilot_refs/Leech"),
    (r"fungal|mushroom", "pilot_refs/Funguar"), (r"pitcher plant|flytrap", "pilot_refs/Flytrap"),
    (r"antlion", "pilot_refs/Antlion"), (r"\bmite\b", "pilot_refs/Diremite"), (r"ladybird", "pilot_refs/Ladybug"),
    (r"horned beetle", "pilot_refs/Beetle"), (r"spider|arachnid", "pilot_refs/Spider"), (r"raptor", "pilot_refs/Raptor"),
    (r"panther cat", "pilot_refs/Coeurl"), (r"sabre-toothed tiger", "pilot_refs/Tiger"), (r"crested eft", "pilot_refs/Eft"),
    (r"curl-horned ram", "pilot_refs/Sheep"),
]

HUES = [(15, "crimson"), (35, "orange"), (52, "golden"), (70, "yellow"), (160, "green"), (190, "teal"), (215, "sky-blue"),
        (250, "blue"), (285, "violet"), (330, "magenta"), (360, "crimson")]


def norm(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


def index(kind):
    out = {}
    for meta in sorted((SUITE / kind).glob("*/*/meta.json")):
        m = json.loads(meta.read_text("utf-8"))
        if m.get("empty"):
            continue
        d = meta.parent
        ref = m.get("ref") or "ref"
        if not (d / f"{ref}.png").exists():
            continue
        out.setdefault(norm(m.get("name", "")), []).append((d.parent.name, f"capture:altana_suite/{kind}/{d.parent.name}/{d.name}/{ref}"))
    return out


def colour_words(path):
    """The picture's two main colours and its light's character, as motif words."""
    a = np.asarray(Image.open(path).convert("RGB").resize((128, 128)), np.float32) / 255
    v = a.max(axis=2)
    lit = v > 0.25
    if lit.sum() < 50:
        return "a soft glow of pale light"
    names = []
    hsv = np.array([colorsys.rgb_to_hsv(*p) for p in a[lit]])
    pale = hsv[:, 1] < 0.22
    if pale.mean() > 0.5:
        names.append("white")
    sat = hsv[~pale]
    if len(sat):
        hist = {}
        for h, s, val in sat:
            deg = h * 360
            n = next(nm for lim, nm in HUES if deg <= lim)
            hist[n] = hist.get(n, 0) + s * val
        ranked = sorted(hist.items(), key=lambda x: -x[1])
        for n, w in ranked:   # up to three colours; a third only when it is a real part of the picture
            if n not in names and (len(names) < 2 or (len(names) == 2 and w >= 0.3 * ranked[0][1])):
                names.append(n)
    if len(names) == 1:
        names.append("white" if names[0] != "white" else "silver")
    g = np.asarray(Image.open(path).convert("L").resize((128, 128)), np.float32) / 255
    edges = (np.abs(np.diff(g, axis=0))[:, :-1] + np.abs(np.diff(g, axis=1))[:-1, :]).mean() / max(g.mean(), 1e-3)
    feel = "sharp streaks and bright glints" if edges > 0.3 else "soft glowing light and drifting sparks"
    cols = ", ".join(names[:-1]) + " and " + names[-1]
    return f"{cols} magical light with {feel}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--missing")
    a = ap.parse_args()
    eff, ws = index("effect"), index("ws")
    rows = [r for r in csv.DictReader(ACTIONS_CSV.open(encoding="utf-8")) if r["hotbar"] == "1"]
    refs, missing = {}, []
    for r in rows:
        k, kind, n = r["key"], r["kind"], norm(r["name"])
        ref = None
        if kind in ("ma", "ja") and r["category"] != "Trust":
            dirs = (MA_DIRS.get(r["category"], MA_DEFAULT) if kind == "ma" else JA_DIRS.get(r["category"], JA_DEFAULT))
            hits = eff.get(n, [])
            ref = next((x for d in dirs for c, x in hits if c == d), None) or (hits[0][1] if hits else None)
        elif kind == "ws":
            hits = ws.get(n, [])
            ref = hits[0][1] if hits else None
        elif kind == "pet":
            sub = r["subject"].lower()
            ref = next((f"render:{p}" for pat, p in PET_RENDER if re.search(pat, sub)), None)
        if not ref:
            missing.append(f"{k}\t{r['name']}\t{r['category']}")
            continue
        e = {"ref": ref, "why": "full run: XI capture/render"}
        if ref.startswith("capture:altana_suite/effect/"):
            e["motif"] = colour_words(RENDERS / (ref.split(":", 1)[1] + ".png"))
            e["accent"] = ""
        refs[k] = e
    pathlib.Path(a.out).write_text(json.dumps(refs, indent=1), "utf-8")
    if a.missing:
        pathlib.Path(a.missing).write_text("\n".join(missing) + "\n", "utf-8")
    print(len(refs), "with an XI reference,", len(missing), "without")


if __name__ == "__main__":
    main()
