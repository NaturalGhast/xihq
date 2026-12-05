"""Runs the Lua tests under LuaJIT (the runtime Ashita uses) without the game.

    .venv\\Scripts\\python.exe tests\\run.py
"""
import pathlib
import sys

import lupa.luajit21 as luajit

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADDON = ROOT / "addon" / "xifui"
SPECS = sorted((ROOT / "tests").glob("*_spec.lua"))


def run(spec: pathlib.Path) -> int:
    lua = luajit.LuaRuntime(unpack_returned_tuples=True, encoding=None)
    path = f"{ADDON.as_posix()}/?.lua;{ADDON.as_posix()}/?/init.lua"
    lua.execute(f"package.path = [[{path}]] .. ';' .. package.path")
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


if __name__ == "__main__":
    failed = compile_all() + sum(run(s) for s in SPECS)
    sys.exit(1 if failed else 0)
