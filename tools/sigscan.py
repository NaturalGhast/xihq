"""Checks XI:HQ's byte signatures against a copy of FFXiMain.dll as it is in memory.

XI:HQ finds every place in the game's code by its bytes (ashita.memory.find), never at a fixed offset, so a new game
build only turns a feature off when one of those signatures stops matching. This lists every signature in the add-on
and the scene DLL with how often it matches in each image given: 1 is what XI:HQ wants.

    /xihq dumpgame                     (in game: writes Ashita\\logs\\FFXiMain.mem)
    .venv\\Scripts\\python.exe tools\\sigscan.py <FFXiMain.mem> [<another image> ...]

Exits 1 if a signature matches in none of the images it should (see EXPECT).

    .venv\\Scripts\\python.exe tools\\sigscan.py --record <FFXiMain.mem> [...]

With every signature as expected, also writes tests/fixtures/signatures.txt: the signatures checked, against which
image. tests/run.py fails on a signature in the add-on that isn't there, so a new one is checked against the game
before it ships (retail and XI Forever run the same FFXiMain.dll).
"""
import hashlib
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADDON = ROOT / "addon" / "xihq"
SCENE = ROOT / "tools" / "scene" / "xihq_scene.cpp"
RECORD = ROOT / "tests" / "fixtures" / "signatures.txt"

# A Lua string of hex bytes ('8B0D????????'), or ('90'):rep(14); joined with ".." across lines.
PIECE = r"(?:'[0-9A-F?]+'|\('[0-9A-F]{2}'\):rep\(\d+\))"
SIG = re.compile(PIECE + r"(?:\s*\.\.\s*" + PIECE + r")*")

# Signatures that are not meant to match exactly once: name part -> allowed counts.
EXPECT = {
    "SIG_OPEN": {2},             # numentry: the callback's address is appended before the search
    "confirm.lua:SIG": {2},      # the first is the one (find with a count)
    "gameconfig.lua:40": {2},    # get: the first is the one
}


# Signatures whose first byte at an offset is a call (E8) once XI:HQ has hooked it there; a dump taken while XI:HQ
# runs has that form instead, and the add-on searches for it too (nativehide SIG_DRAW_HOOKED).
HOOKED = {"nativehide.lua:SIG_DRAW": 0x1E}


def join(text: str) -> str:
    out = []
    for p in re.findall(PIECE, text):
        m = re.match(r"\('([0-9A-F]{2})'\):rep\((\d+)\)", p)
        out.append(m.group(1) * int(m.group(2)) if m else p.strip("'"))
    return "".join(out)


def signatures():
    """(name, hex pattern) for each signature in the add-on's Lua and the scene DLL."""
    for f in sorted(ADDON.rglob("*.lua")):
        lines = f.read_text(encoding="utf-8", errors="replace").splitlines()
        code = "\n".join(l if not l.lstrip().startswith(("--", "*")) else "" for l in lines)
        for m in SIG.finditer(code):
            sig = join(m.group(0))
            if len(sig) < 16 or len(sig) % 2 or not re.fullmatch(r"(?:[0-9A-F]{2}|\?\?)+", sig):
                continue
            if "??" not in sig and len(sig) <= 16:
                continue  # emitted code bytes (jump probe's stub), not a search
            line = code.count("\n", 0, m.start()) + 1
            start = code.rfind("\n", 0, m.start()) + 1
            label = re.search(r"([A-Za-z_][A-Za-z_0-9.]*)\s*=\s*(?:\{[^=]*=\s*)?$", code[start:m.start()])
            name = f"{f.relative_to(ADDON).as_posix()}:{label.group(1).split('.')[-1] if label else line}"
            yield name, sig
    src = SCENE.read_text(encoding="utf-8")
    m = re.search(r"kSig\[\d+\]\s*=\s*\{([^}]*)\}", src)
    pro = int(re.search(r"kPro\s*=\s*(\d+)", src).group(1))
    if m:
        b = "".join(f"{int(x, 16):02X}" for x in re.findall(r"0x([0-9A-Fa-f]{2})", m.group(1)))
        yield "scene draw_scene (kept part)", b[2 * pro:]


def matcher(sig: str):
    return re.compile(b"".join(b"." if sig[i:i + 2] == "??" else re.escape(bytes([int(sig[i:i + 2], 16)]))
                               for i in range(0, len(sig), 2)), re.S)


def count(rx, data: bytes):
    hits, p = [], 0
    while (m := rx.search(data, p)):
        hits.append(m.start())
        p = m.start() + 1
    return hits


def allowed(name: str):
    for k, v in EXPECT.items():
        if k in name:
            return v
    return {1}


def main(paths):
    record = "--record" in paths
    paths = [p for p in paths if p != "--record"]
    if not paths:
        print(__doc__)
        return 2
    images = [(pathlib.Path(p).name, pathlib.Path(p).read_bytes()) for p in paths]
    bad = 0
    for name, sig in signatures():
        rx = matcher(sig)
        cells, ok = [], True
        hooked = next((o for k, o in HOOKED.items() if name.endswith(k)), None)
        for _, data in images:
            hits = count(rx, data)
            if not hits and hooked is not None:
                hits = count(matcher(sig[:2 * hooked] + "E8" + sig[2 * hooked + 2:]), data)
            cells.append(f"{len(hits)} {' '.join(f'+{h:06X}' for h in hits[:2])}".strip())
            ok = ok and len(hits) in allowed(name)
        bad += not ok
        print(f"{'  ' if ok else '!!'} {name:<42} " + " | ".join(f"{c:<20}" for c in cells))
    print(f"{bad} signature(s) not as expected" if bad else "all signatures as expected")
    if record and not bad:
        head = [f"# checked by tools/sigscan.py against: {n} md5 {hashlib.md5(d).hexdigest()}" for n, d in images]
        body = sorted({f"{name} {sig}" for name, sig in signatures()})
        RECORD.write_text("\n".join(head + body) + "\n", encoding="utf-8", newline="\n")
        print(f"recorded {len(body)} in {RECORD.relative_to(ROOT)}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
