"""Runs the Lua tests under LuaJIT (the runtime Ashita uses) without the game.

    .venv\\Scripts\\python.exe tests\\run.py
"""
import pathlib
import re
import sys

import lupa.luajit21 as luajit

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADDON = ROOT / "addon" / "xihq"
SPECS = sorted((ROOT / "tests").glob("*_spec.lua"))


def run(spec: pathlib.Path) -> int:
    lua = luajit.LuaRuntime(unpack_returned_tuples=True, encoding=None)
    path = f"{ADDON.as_posix()}/?.lua;{ADDON.as_posix()}/?/init.lua"
    lua.execute(f"package.path = [[{path}]] .. ';' .. package.path")
    # every spec plays on the player's own world (XI: Forever Offline's rules) unless it says otherwise
    lua.execute("require('lib.xifoworld').commandLine = function () return 'pol.exe --server 127.0.0.1' end")
    lua.execute("require('lib.xifoworld').foreverInstall = function () return true end")
    results = lua.execute(spec.read_bytes())
    fails = list(results[b"fail"].values())
    print(f"{spec.name}: {results[b'pass']} passed, {len(fails)} failed")
    for f in fails:
        print("  FAIL", f.decode("utf-8", "replace"))
    return len(fails)


def compile_all() -> int:
    """Every add-on file must at least compile under LuaJIT."""
    lua = luajit.LuaRuntime(encoding=None)
    bad = 0
    for f in sorted(ADDON.rglob("*.lua")):
        ok, err = lua.eval("function(src, name) local f, e = loadstring(src, name) return f ~= nil, e end")(
            f.read_bytes(), str(f.relative_to(ADDON)).encode())
        if not ok:
            bad += 1
            print("  COMPILE", err.decode("utf-8", "replace"))
    print(f"compile: {len(list(ADDON.rglob('*.lua')))} files, {bad} failed")
    return bad


def exact_case(path: pathlib.Path) -> bool:
    """Whether path exists spelt exactly so (Windows finds it in any case; Linux tools copying it don't)."""
    try:
        rel = path.relative_to(ROOT)
    except ValueError:
        return path.exists()
    here = ROOT
    for part in rel.parts:
        if not here.is_dir() or part not in {p.name for p in here.iterdir()}:
            return False
        here = here / part
    return True


def require_case() -> int:
    """Every require() of an add-on module names its file in the file's own case."""
    bad = 0
    for f in sorted(ADDON.rglob("*.lua")):
        text = f.read_text("utf-8", "replace")
        for name in sorted(set(re.findall(r"""require\(\s*['"]([\w.]+)['"]\s*\)""", text))):
            base = ADDON.joinpath(*name.split("."))
            for cand in (base.with_suffix(".lua"), base / "init.lua"):
                if cand.exists():   # (any case on Windows)
                    if not exact_case(cand):
                        bad += 1
                        print(f"  CASE {f.relative_to(ADDON)}: require('{name}') differs in case from the file")
                    break
    print(f"require case: {bad} wrong")
    return bad


def licenses() -> int:
    """addon/xihq/THIRD-PARTY-LICENSES.txt names every crate in tools/xivimport/Cargo.lock at its locked version,
    each one in the program with its licence section (tools/gen_licenses.py makes it)."""
    repo = ADDON.parent.parent
    lock = set()
    for block in (repo / "tools" / "xivimport" / "Cargo.lock").read_text("utf-8").split("[[package]]")[1:]:
        n = re.search(r'^name = "([^"]+)"', block, re.M)
        v = re.search(r'^version = "([^"]+)"', block, re.M)
        if n and v and n.group(1) != "xihq-xivimport":
            lock.add((n.group(1), v.group(1)))
    path = ADDON / "THIRD-PARTY-LICENSES.txt"
    text = path.read_text("utf-8") if path.exists() else ""
    head, _, rest = text.partition("\nOnly used to build it")
    inside = {(n, v) for n, v in re.findall(r"^  (\S+) (\S+) \(.*\)$", head, re.M)}
    build = {(n, v) for n, v in re.findall(r"^  (\S+) (\S+)$", rest.split("\n\n", 1)[0], re.M)}
    bad = []
    for n, v in sorted(lock - inside - build):
        bad.append(f"{n} {v} is in Cargo.lock but not in the file")
    for n, v in sorted((inside | build) - lock):
        bad.append(f"{n} {v} is in the file but not in Cargo.lock")
    parts = re.split(r"^-{100}$", rest, flags=re.M)   # [.., heading, text, heading, text, ..]
    sections = {}
    for heading, body in zip(parts[1::2], parts[2::2]):
        m = re.match(r"\n(\S+) (\S+) \(", heading)
        if m:
            sections[(m.group(1), m.group(2))] = body
    for n, v in sorted(inside):
        if "\n== " not in sections.get((n, v), ""):
            bad.append(f"{n} {v} has no licence section")
    for b in bad:
        print(f"  LICENCES {b}: run tools/gen_licenses.py")
    print(f"third-party licences: {len(inside)} crates, {len(bad)} wrong")
    return len(bad)


if __name__ == "__main__":
    failed = compile_all() + require_case() + licenses() + sum(run(s) for s in SPECS)
    sys.exit(1 if failed else 0)
