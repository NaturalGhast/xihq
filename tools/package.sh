#!/bin/sh
# Makes a release zip of XIHQ, on Linux (tools/package.ps1 on Windows does the same): the add-on as
# committed (git archive of addon/xihq, so nothing uncommitted or local goes in), with the XIV importer
# program built from tools/xivimport and put in its tools folder, so Import from XIV works out of the box.
# Unzip its xihq folder into Ashita/addons.
#
#   tools/package.sh                 (dist/xihq-<version>.zip; version: addon.version in xihq.lua)
#   tools/package.sh 2.1.0 /some/dir
#
# The importer is a Windows program (it runs under Wine with the game): on Linux it is cross-built for
# x86_64-pc-windows-gnu (rustup target add x86_64-pc-windows-gnu, and MinGW: mingw-w64 / mingw64-gcc).
# The scene DLL (bin/xihq_scene.dll: the target ring drawn in the game's scene) is built with MSVC: in Git Bash
# on Windows by tools/scene/build.bat; on Linux, build it on Windows and give its path in XIHQ_SCENE_DLL.
# The zip never holds anything from XIV, nor screenshots: every file is checked against what XIHQ is made
# of (Lua, scripts, text, and the one program), and the packaging fails on anything else. It only makes the
# zip; publishing it is up to you.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
version="${1:-}"
out="${2:-$repo/dist}"
if [ -z "$version" ]; then
    # the committed addon.version (what /addon list shows), so the zip's name matches the add-on inside it
    version="$(git -C "$repo" show HEAD:addon/xihq/xihq.lua 2>/dev/null | sed -n "s/^addon\.version *= *'\([^']*\)'.*/\1/p" | head -n 1)"
    [ -n "$version" ] || version="$(date +%Y%m%d)"
fi
version="$(printf '%s' "$version" | tr -c 'A-Za-z0-9._\n-' '-')"

# 1. the importer program, built in release mode (for Windows)
command -v cargo >/dev/null 2>&1 || { echo "Packaging builds the XIV importer, which needs Rust (https://rustup.rs)." >&2; exit 1; }
cd "$repo/tools/xivimport"
# Rust keeps source paths in the program (panic messages). Map this PC's to neutral names so none of the
# builder's folders or user name goes out in it. The last matching mapping wins, so the most specific is last.
winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi; }
home_p="$(winpath "$HOME")"; cargo_p="$(winpath "${CARGO_HOME:-$HOME/.cargo}")"; repo_p="$(winpath "$repo")"
CARGO_ENCODED_RUSTFLAGS="$(printf '%s\037%s\037%s' "--remap-path-prefix=$home_p=/home" "--remap-path-prefix=$cargo_p=/cargo" "--remap-path-prefix=$repo_p=/xihq")"
export CARGO_ENCODED_RUSTFLAGS
case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
        cargo build --release
        exe="$repo/tools/xivimport/target/release/xihq-xivimport.exe" ;;
    *)
        cargo build --release --target x86_64-pc-windows-gnu
        exe="$repo/tools/xivimport/target/x86_64-pc-windows-gnu/release/xihq-xivimport.exe" ;;
esac
[ -f "$exe" ] || { echo "The importer wasn't built ($exe)." >&2; exit 1; }
lower() { LC_ALL=C tr 'A-Z' 'a-z'; }   # (grep -i -F aborts on some builds, Git Bash's among them)
for p in "$home_p" "$cargo_p" "$repo_p"; do
    if lower < "$exe" | LC_ALL=C grep -a -q -F -- "$(printf '%s' "$p" | lower)"; then
        echo "The importer holds a path from this PC ($p); nothing was made." >&2; exit 1
    fi
done

# 1b. the scene DLL (32-bit, MSVC); never in git: only the zip carries it
if [ -n "$(git -C "$repo" ls-files -- addon/xihq/bin)" ]; then
    echo "addon/xihq/bin is in git: the scene DLL is built, never committed." >&2; exit 1
fi
if [ -n "${XIHQ_SCENE_DLL:-}" ]; then
    dll="$XIHQ_SCENE_DLL"
else
    case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*)
            cmd.exe //c "$(winpath "$repo/tools/scene/build.bat")" || { echo "The scene DLL did not build (tools/scene/build.bat)." >&2; exit 1; }
            dll="$repo/tools/scene/build/xihq_scene.dll" ;;
        *)
            echo "The scene DLL is built with MSVC: build it on Windows (tools/scene/build.bat) and give its path in XIHQ_SCENE_DLL." >&2; exit 1 ;;
    esac
fi
[ -f "$dll" ] || { echo "The scene DLL wasn't found ($dll)." >&2; exit 1; }
# a 32-bit Windows DLL: 'MZ', and the PE header's machine 0x014C
pe="$(od -An -tu4 -j 60 -N 4 "$dll" | tr -d ' ')"
machine="$(od -An -tx1 -j $((pe + 4)) -N 2 "$dll" | tr -d ' ')"
if [ "$(head -c 2 "$dll")" != "MZ" ] || [ "$machine" != "4c01" ]; then
    echo "$dll is not a 32-bit Windows DLL." >&2; exit 1
fi

# 2. the add-on as committed, with the importer in xihq/tools
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
# (the test driver, modules/testdrive, is debug only: never in a release)
git -C "$repo" archive --format=tar --prefix=xihq/ HEAD:addon/xihq -- . ':(exclude)modules/testdrive' | tar -x -C "$stage"
# the Help Guide's pages: the docs as committed, beside their list (addon/xihq/help/pages.txt)
while IFS= read -r page || [ -n "$page" ]; do
    page="$(printf '%s' "$page" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    case "$page" in ''|'#'*) continue ;; esac
    case "$page" in README.md) from=README.md ;; *) from="docs/$page" ;; esac
    git -C "$repo" show "HEAD:$from" > "$stage/xihq/help/$page" || { echo "The Help Guide's page $from isn't committed." >&2; exit 1; }
    # GitHub-only parts (the Ko-fi badge and Support section) stay out of the zip
    sed -i '/<!-- web-only -->/,/<!-- \/web-only -->/d' "$stage/xihq/help/$page"
done < "$stage/xihq/help/pages.txt"
mkdir -p "$stage/xihq/tools" "$stage/xihq/bin"
cp "$exe" "$stage/xihq/tools/xihq-xivimport.exe"
cp "$dll" "$stage/xihq/bin/xihq_scene.dll"

# 3. nothing but XIHQ's own files: fail on anything else (XIV's art, fonts or data, screenshots, ...)
bad="$(cd "$stage" && find xihq -type f | while IFS= read -r f; do
    case "$f" in
        xihq/tools/xihq-xivimport.exe|xihq/bin/xihq_scene.dll) continue ;;
    esac
    case "$f" in
        *.lua|*.ps1|*.sh|*.md|*.txt) ;;
        *) echo "$f (not one of XIHQ's own kinds of file)"; continue ;;
    esac
    case "$f" in
        */xiv/*|*[Ss]creenshot*|*[Ss]creen_shot*|*[Cc]apture*) echo "$f (looks like an import or a screenshot)"; continue ;;
        */testdrive/*) echo "$f (the test driver is debug only)"; continue ;;
    esac
    case "$f" in
        *.lua) if head -n 1 "$f" | grep -Eq 'Written by (xihq|xifui)-xivimport'; then echo "$f (written by the importer from XIV)"; fi ;;
    esac
done)"
[ -f "$stage/xihq/xihq.lua" ] || bad="${bad}
xihq/xihq.lua is missing"
# the importer's crates' licences (tools/gen_licenses.py; tests/run.py checks it against Cargo.lock)
[ -f "$stage/xihq/THIRD-PARTY-LICENSES.txt" ] || bad="${bad}
xihq/THIRD-PARTY-LICENSES.txt is missing (the importer's licences)"
[ -f "$stage/xihq/bin/xihq_scene.dll" ] || bad="${bad}
xihq/bin/xihq_scene.dll is missing"
for f in $(grep -rlI 'ko-fi\.com' "$stage/xihq" 2>/dev/null); do bad="${bad}
${f#$stage/} (a GitHub-only part: Ko-fi)"; done
while IFS= read -r page || [ -n "$page" ]; do
    page="$(printf '%s' "$page" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    case "$page" in ''|'#'*) continue ;; esac
    [ -f "$stage/xihq/help/$page" ] || bad="${bad}
xihq/help/$page is missing (a Help Guide page)"
done < "$stage/xihq/help/pages.txt"
if [ -n "$bad" ]; then
    echo "The zip would hold files that aren't XIHQ's own; nothing was made:" >&2
    printf '%s\n' "$bad" >&2
    exit 1
fi

# 4. the zip
mkdir -p "$out"
out="$(cd "$out" && pwd)"
zip="$out/xihq-$version.zip"
rm -f "$zip"
if command -v zip >/dev/null 2>&1; then
    (cd "$stage" && zip -qr -X "$zip" xihq)
else
    (cd "$stage" && python3 -m zipfile -c "$zip" xihq)
fi
if command -v sha256sum >/dev/null 2>&1; then
    (cd "$out" && sha256sum "xihq-$version.zip" > "xihq-$version.zip.sha256")
fi
echo "Made $zip (checked: no XIV files, no screenshots)."
