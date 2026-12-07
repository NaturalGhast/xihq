#!/bin/sh
# Makes a release zip of xifui, on Linux (tools/package.ps1 on Windows does the same): the add-on as
# committed (git archive of addon/xifui, so nothing uncommitted or local goes in), with the XIV importer
# program built from tools/xivimport and put in its tools folder, so Import from XIV works out of the box.
# Unzip its xifui folder into Ashita/addons.
#
#   tools/package.sh                 (dist/xifui-<version>.zip; version from git describe)
#   tools/package.sh 2.1.0 /some/dir
#
# The importer is a Windows program (it runs under Wine with the game): on Linux it is cross-built for
# x86_64-pc-windows-gnu (rustup target add x86_64-pc-windows-gnu, and MinGW: mingw-w64 / mingw64-gcc).
# The zip never holds anything from XIV, nor screenshots: every file is checked against what xifui is made
# of (Lua, scripts, text, and the one program), and the packaging fails on anything else. It only makes the
# zip; publishing it is up to you.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
version="${1:-}"
out="${2:-$repo/dist}"
if [ -z "$version" ]; then
    version="$(git -C "$repo" describe --tags --always --dirty=-local 2>/dev/null || date +%Y%m%d)"
fi
version="$(printf '%s' "$version" | tr -c 'A-Za-z0-9._\n-' '-')"

# 1. the importer program, built in release mode (for Windows)
command -v cargo >/dev/null 2>&1 || { echo "Packaging builds the XIV importer, which needs Rust (https://rustup.rs)." >&2; exit 1; }
cd "$repo/tools/xivimport"
case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
        cargo build --release
        exe="$repo/tools/xivimport/target/release/xifui-xivimport.exe" ;;
    *)
        cargo build --release --target x86_64-pc-windows-gnu
        exe="$repo/tools/xivimport/target/x86_64-pc-windows-gnu/release/xifui-xivimport.exe" ;;
esac
[ -f "$exe" ] || { echo "The importer wasn't built ($exe)." >&2; exit 1; }

# 2. the add-on as committed, with the importer in xifui/tools
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
git -C "$repo" archive --format=tar --prefix=xifui/ HEAD:addon/xifui | tar -x -C "$stage"
mkdir -p "$stage/xifui/tools"
cp "$exe" "$stage/xifui/tools/xifui-xivimport.exe"

# 3. nothing but xifui's own files: fail on anything else (XIV's art, fonts or data, screenshots, ...)
bad="$(cd "$stage" && find xifui -type f | while IFS= read -r f; do
    case "$f" in
        xifui/tools/xifui-xivimport.exe) continue ;;
    esac
    case "$f" in
        *.lua|*.ps1|*.sh|*.md|*.txt) ;;
        *) echo "$f (not one of xifui's own kinds of file)"; continue ;;
    esac
    case "$f" in
        */xiv/*|*[Ss]creenshot*|*[Ss]creen_shot*|*[Cc]apture*) echo "$f (looks like an import or a screenshot)"; continue ;;
    esac
    case "$f" in
        *.lua) if head -n 1 "$f" | grep -q 'Written by xifui-xivimport'; then echo "$f (written by the importer from XIV)"; fi ;;
    esac
done)"
[ -f "$stage/xifui/xifui.lua" ] || bad="${bad}
xifui/xifui.lua is missing"
if [ -n "$bad" ]; then
    echo "The zip would hold files that aren't xifui's own; nothing was made:" >&2
    printf '%s\n' "$bad" >&2
    exit 1
fi

# 4. the zip
mkdir -p "$out"
out="$(cd "$out" && pwd)"
zip="$out/xifui-$version.zip"
rm -f "$zip"
if command -v zip >/dev/null 2>&1; then
    (cd "$stage" && zip -qr -X "$zip" xifui)
else
    (cd "$stage" && python3 -m zipfile -c "$zip" xifui)
fi
if command -v sha256sum >/dev/null 2>&1; then
    (cd "$out" && sha256sum "xifui-$version.zip" > "xifui-$version.zip.sha256")
fi
echo "Made $zip (checked: no XIV files, no screenshots)."
