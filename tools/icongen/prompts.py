"""Prompts: MOTIF + STYLE + CATEGORY + ELEMENT (docs/icon-gen/style-guide.md, sections 10 and 11).

    python tools\\icongen\\prompts.py KEY [KEY ...]     print the prompts of some actions (e.g. ma:1 ws:32)

STYLE and the CATEGORY lines come from the guide's section 10; colour words, element cues and the forbidden
words and patterns from its icon_style block. A prompt that breaks a rule (a digit, a hex code, a roman
numeral, quotes, the action's name, the game's name) raises: nothing goes to the generator with one.
Standard library only.
"""
import csv
import re
import sys

from common import ACTIONS_CSV, ELEMENTS, STYLE_GUIDE, style

# section 10's category column -> the kind it is for
CATEGORY_KEYS = {"spell": "ma", "spell, non-elemental": "ma_none", "ja": "ja", "pet": "pet", "ws": "ws",
                 "cmd": "cmd", "mount": "mount", "trust": "trust", "trait": "trait"}
# spell skills whose spells do no damage: their element's shape stays small (style guide D7)
NON_DAMAGE = {"Healing Magic", "Enhancing Magic", "Enfeebling Magic", "Singing", "Songs", "Geomancy", "Summoning Magic"}
PET_SUBJECT = {"BST": "a beast companion", "SMN": "a summoned avatar", "PUP": "an automaton", "DRG": "a small wyvern"}


class PromptError(ValueError):
    pass


def _section10(text):
    m = re.search(r"STYLE \([^)]*\) =\s*\n\"(.*?)\"\s*\n```", text, re.S)
    if not m:
        raise SystemExit(f"No STYLE block in {STYLE_GUIDE} section 10")
    style_text = " ".join(m.group(1).split())
    cats = {}
    for row in re.finditer(r"^\| *([^|]+?) *\| *([^|]+?) *\|\s*$", text, re.M):
        k = CATEGORY_KEYS.get(row.group(1).strip().lower())
        if k:
            cats[k] = row.group(2).strip()
    version = re.search(r"STYLE \(([^)]*)\)", text).group(1)
    return style_text, cats, version


def load():
    text = STYLE_GUIDE.read_text("utf-8")
    g = style(STYLE_GUIDE)
    style_text, cats, version = _section10(text)
    p = g.get("prompt") or {}
    return {"version": str(g.get("version") or version), "style": style_text, "category": cats,
            "elements": g.get("elements") or {}, "categories": g.get("categories") or {},
            "ws_element": g.get("ws_skillchain_element") or {},
            "forbidden_words": p.get("forbidden_words") or [], "forbid_patterns": p.get("forbid_patterns") or [],
            "tiers": g.get("tiers") or {}, "ws_arc": g.get("ws_arc") or {}, "negative": ""}   # CFG 1.0: the negative prompt does nothing


def element(st, name):
    """The guide's entry for an element by name ('Fire'), or the non-elemental one."""
    els = st["elements"]
    if name in ELEMENTS:
        return els.get(ELEMENTS.index(name)) or els.get(str(ELEMENTS.index(name))) or {}
    return els.get("none") or {}


def check(prompt, r, st, own=""):
    """own: the action's own words in the prompt (motif, subject, note), where its name must not appear."""
    for w in st["forbidden_words"]:
        if re.search(r"(?<![A-Za-z])" + re.escape(w) + r"(?![A-Za-z])", prompt):
            raise PromptError(f"{r['key']}: forbidden word {w!r}")
    for pat in st["forbid_patterns"]:
        m = re.search(pat, prompt)
        if m:
            raise PromptError(f"{r['key']}: forbidden pattern {pat!r} ({m.group(0)!r})")
    for name in {r["name"], r["family"]}:
        if len(name) > 3 and re.search(r"\b" + re.escape(name) + r"\b", own, re.I):
            raise PromptError(f"{r['key']}: names the action ({name})")
    return prompt


def build(r, st, note=""):
    """One action's prompt and negative prompt (the negative is empty: CFG 1.0 ignores it)."""
    kind = r["kind"]
    if kind == "ma" and r["category"] == "Trust":
        kind = "trust"
    elif kind == "ma" and not r["element"]:
        kind = "ma_none"
    elif kind == "cmd" and r["category"] == "Mount":
        kind = "mount"
    el = element(st, r["element"]) if r["element"] else {}
    line = st["category"].get(kind) or st["category"].get(r["kind"], "")
    subject = r.get("subject") or ""
    arcs = st.get("ws_arc") or {}
    ai = ELEMENTS.index(r["accent"]) if r["accent"] in ELEMENTS else "none"
    ws_arc = arcs.get(ai) or arcs.get(str(ai)) or arcs.get("none") or "a bright streak"
    line = line.format(bg_words=el.get("bg_words", "dark"), ws_arc=ws_arc, weapon=(r["category"] or "weapon").lower(),
                       motion_pattern=r.get("motion") or "single slash arc",
                       pet_subject=subject or PET_SUBJECT.get(r["jobs"].split(" ")[0] if r["jobs"] else "", "a creature"),
                       mount_subject=subject or "a riding beast", trust_object=subject or "a companion's emblem")
    parts = []
    motif = r["motif"].rstrip(".")
    if motif:   # the motif first (icon-style-5): last, a generic subject was drawn before it
        parts.append(motif[0].upper() + motif[1:] + ".")
    parts += [st["style"], line]
    if r["accent"] and kind != "trust":
        a = element(st, r["accent"])
        cue = r.get("cue") or a.get("cue")
        if kind == "ws":   # the arc already carries the element's shape (CATEGORY line): the short ELEMENT line
            cue = ""
        if cue and kind == "ma" and r["category"] in NON_DAMAGE:   # D7: the element's shape kept small
            cue = "a small touch of " + cue
        parts.append(f"Accent: {a.get('accent_words', r['accent'].lower())} glow and rim light" + (f", {cue}." if cue else "."))
    else:
        c = st["categories"].get(kind if kind in st["categories"] else r["kind"], {})
        words = c.get("accent_words") or (el.get("accent_words") if kind != "trust" else None)
        if words:
            parts.append(f"Accent: {words} glow and rim light.")
    if note:
        parts.append(note.rstrip(".") + ".")
    return check(" ".join(p for p in parts if p), r, st, " ".join([r["motif"], subject, note])), st["negative"]


def main(argv):
    with ACTIONS_CSV.open(encoding="utf-8", newline="") as f:
        rows = {r["key"]: r for r in csv.DictReader(f)}
    st = load()
    for k in argv:
        r = rows.get(k)
        if not r:
            print(f"{k}: not in actions.csv")
            continue
        try:
            print(f"{k} ({r['name']}):\n  {build(r, st)[0]}\n")
        except PromptError as e:
            print(f"{k}: {e}\n")


if __name__ == "__main__":
    main(sys.argv[1:])
