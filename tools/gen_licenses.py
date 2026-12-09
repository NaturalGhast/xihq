"""Writes addon/xihq/THIRD-PARTY-LICENSES.txt: the licence files (texts and copyright notices) of every crate
linked into tools\\xihq-xivimport.exe, the XIV importer the release zip ships.

The crates are tools/xivimport/Cargo.lock's runtime set: what the importer depends on as a normal dependency,
for the Windows targets the packaging builds (MSVC in tools/package.ps1, GNU in tools/package.sh). Build
dependencies and proc-macro crates run only while building, so they're listed but not copied. Each crate's
LICENSE*, LICENCE*, COPYING*, COPYRIGHT*, NOTICE* and UNLICENSE* files are read from cargo's own copy of its
source (`cargo metadata` gives where); a text already given in full is referred back to, not repeated.

    .venv\\Scripts\\python.exe tools\\gen_licenses.py           (rewrites the file)
    .venv\\Scripts\\python.exe tools\\gen_licenses.py --check   (fails when the file is out of date)

Run it after any change to tools/xivimport/Cargo.lock. tests/run.py fails while the file's crate list and
Cargo.lock disagree.
"""

import json
import pathlib
import re
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
TOOL = REPO / "tools" / "xivimport"
OUT = REPO / "addon" / "xihq" / "THIRD-PARTY-LICENSES.txt"
EXTRA = REPO / "tools" / "licenses"   # <crate>/<file>: licence files a published crate left out
TARGETS =["x86_64-pc-windows-msvc", "x86_64-pc-windows-gnu"]
FILES = re.compile(r"^(LICEN[CS]E|COPYING|COPYRIGHT|NOTICE|UNLICENSE)([-._].*)?$", re.I)
RULE = "-" * 100


def metadata(target: str) -> dict:
    out = subprocess.run(["cargo", "metadata", "--locked", "--format-version", "1", "--filter-platform", target],
                         cwd=TOOL, capture_output=True, text=True, encoding="utf-8")
    if out.returncode != 0:
        sys.exit(f"cargo metadata failed for {target}:\n{out.stderr}")
    return json.loads(out.stdout)


def runtime(meta: dict) -> set:
    """Package ids linked into the program: normal dependencies, never through a proc-macro crate."""
    pk = {p["id"]: p for p in meta["packages"]}
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    root = meta["resolve"]["root"]
    seen, todo = set(), [root]
    while todo:
        i = todo.pop()
        if i in seen:
            continue
        seen.add(i)
        for d in nodes[i]["deps"]:
            if not any(k["kind"] is None for k in d["dep_kinds"]):
                continue
            if any("proc-macro" in t["kind"] for t in pk[d["pkg"]]["targets"]):
                continue
            todo.append(d["pkg"])
    seen.discard(root)
    return seen


def reuse_copyright(d: pathlib.Path) -> list:
    """A REUSE crate's copyright lines (its LICENSES/ folder says it is one), from its source files' headers."""
    if not (d / "LICENSES").is_dir():
        return []
    out = set()
    for f in [d / "REUSE.toml", *(d / "src").rglob("*.rs")]:
        if f.is_file():
            for m in re.finditer(r'SPDX-FileCopyrightText\s*[:=]\s*"?([^"\n]+?)"?\s*$', f.read_text("utf-8", "replace"), re.M):
                out.add("Copyright " + m.group(1).strip() if not m.group(1).lower().startswith(("copyright", "©", "(c)")) else m.group(1).strip())
    return sorted(out)


def text_of(path: pathlib.Path) -> str:
    t = path.read_text("utf-8", "replace").replace("\r\n", "\n").replace("\r", "\n")
    return "\n".join(line.rstrip() for line in t.split("\n")).strip("\n")


def build() -> str:
    pkgs, linked = {}, set()
    for target in TARGETS:
        meta = metadata(target)
        for p in meta["packages"]:
            pkgs[p["id"]] = p
        linked |= runtime(meta)
    lock = cargo_lock()
    rows = sorted({(pkgs[i]["name"], pkgs[i]["version"], i) for i in linked})
    names = {(n, v) for n, v, _ in rows}
    other = sorted(lock - names)

    head = [
        "Third-party licences: tools\\xihq-xivimport.exe",
        "",
        "XI:HQ's XIV importer (tools\\xihq-xivimport.exe, built from tools/xivimport in XI:HQ's source) contains",
        "the Rust crates below. Each crate's licence files follow, as its source gives them, with their",
        "copyright notices. Where a crate offers a choice of licences (\"MIT OR Apache-2.0\"), every file it",
        "ships is here. XI:HQ itself is under the GNU General Public License, version 3 or later (LICENSE).",
        "",
        "Made by tools/gen_licenses.py from tools/xivimport/Cargo.lock; regenerate it rather than edit it.",
        "",
        "Crates in the program (name version (licence)):",
    ]
    head += [f"  {n} {v} ({pkgs[i].get('license') or 'see its files'})" for n, v, i in rows]
    head += ["", "Only used to build it, or only for other platforms (nothing of theirs is in the program):"]
    head += [f"  {n} {v}" for n, v in other]

    body, given = [], {}
    for n, v, i in rows:
        p = pkgs[i]
        d = pathlib.Path(p["manifest_path"]).parent
        found = [(f.name, f) for f in d.iterdir() if f.is_file() and FILES.match(f.name)]
        if (d / "LICENSES").is_dir():   # REUSE: the texts in LICENSES/, the copyright in each file's header
            found += [(f"LICENSES/{f.name}", f) for f in (d / "LICENSES").iterdir() if f.is_file()]
        note = None
        if not found and (EXTRA / n).is_dir():
            found = [(f.name, f) for f in (EXTRA / n).iterdir() if f.is_file()]
            note = "(The published crate holds no licence file; this is its repository's, kept in tools/licenses.)"
        found.sort(key=lambda x: x[0].lower())
        body += ["", RULE, f"{n} {v} ({p.get('license') or 'see its files'})"]
        if p.get("repository"):
            body.append(p["repository"])
        body.append(RULE)
        if not found:
            sys.exit(f"{n} {v} has no licence file in its source ({p.get('license')}): put its repository's in "
                     f"tools/licenses/{n}/.")
        if note:
            body += ["", note]
        holders = reuse_copyright(d)
        if holders:
            body += ["", "== Copyright (SPDX-FileCopyrightText in its source files) =="] + holders
        for name, f in found:
            t = text_of(f)
            body += ["", f"== {name} =="]
            if t in given:
                body.append(f"(The same text as {given[t]} above.)")
            else:
                given[t] = f"{n} {v}'s {f.name}"
                body.append(t)
    return "\n".join(head + body) + "\n"


def cargo_lock() -> set:
    """(name, version) of every package Cargo.lock holds, the importer itself left out."""
    text = (TOOL / "Cargo.lock").read_text("utf-8")
    out = set()
    for block in text.split("[[package]]")[1:]:
        n = re.search(r'^name = "([^"]+)"', block, re.M)
        v = re.search(r'^version = "([^"]+)"', block, re.M)
        if n and v and n.group(1) != "xihq-xivimport":
            out.add((n.group(1), v.group(1)))
    return out


def main() -> int:
    new = build()
    for bad in (str(pathlib.Path.home()), str(REPO), "\\.cargo\\", "/.cargo/", "registry\\src", "registry/src",
                "git\\checkouts", "git/checkouts", ":\\Users\\", "/home/"):
        if bad.lower() in new.lower():
            sys.exit(f"The file would hold a local path ({bad}): nothing written.")
    if "--check" in sys.argv:
        old = OUT.read_text("utf-8") if OUT.exists() else ""
        if old != new:
            print(f"{OUT.relative_to(REPO)} is out of date: run tools/gen_licenses.py")
            return 1
        print(f"{OUT.relative_to(REPO)} is up to date")
        return 0
    OUT.write_bytes(new.encode("utf-8"))
    print(f"wrote {OUT.relative_to(REPO)}: {len(new.encode('utf-8'))} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
