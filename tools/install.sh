#!/bin/sh
# Copies the add-on into Ashita's addons folder, for Linux (and Steam Deck) players running FFXI and
# Ashita under Wine or Proton. The Windows route is tools/install.ps1. Then in game: /addon load xifui
#
#   tools/install.sh /path/to/Ashita
#   ASHITA_DIR=/path/to/Ashita tools/install.sh
#
# The Ashita folder is the Linux path to it, for example inside a Wine prefix
# (~/.wine/drive_c/.../Ashita) or a Proton one (~/.steam/steam/steamapps/compatdata/<id>/pfx/drive_c/...).
# xifui's settings (Ashita/config/addons/xifui) are left alone; only Ashita/addons/xifui is replaced.
set -eu

ashita="${1:-${ASHITA_DIR:-}}"
if [ -z "$ashita" ] || [ ! -d "$ashita/addons" ]; then
    echo "Ashita folder not found. Pass it: tools/install.sh /path/to/Ashita (the folder with addons/ in it)" >&2
    exit 1
fi

here="$(cd "$(dirname "$0")" && pwd)"
src="$here/../addon/xifui"
dst="$ashita/addons/xifui"
if [ ! -f "$src/xifui.lua" ]; then
    echo "The add-on isn't at $src; run this from a checkout of xifui." >&2
    exit 1
fi

# Replace, not merge, so files xifui no longer has don't linger (what robocopy /MIR does on Windows).
if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete "$src/" "$dst/"
else
    case "$dst" in
        */addons/xifui) rm -rf "$dst" ;;
        *) echo "Refusing to replace $dst" >&2; exit 1 ;;
    esac
    mkdir -p "$dst"
    cp -R "$src/." "$dst/"
fi

# The FFXIV importer program, when one has been built for Windows (it runs under Wine with the game).
for exe in \
    "$here/xivimport/target/x86_64-pc-windows-gnu/release/xifui-xivimport.exe" \
    "$here/xivimport/target/i686-pc-windows-gnu/release/xifui-xivimport.exe" \
    "$here/xivimport/target/release/xifui-xivimport.exe"; do
    if [ -f "$exe" ]; then
        mkdir -p "$dst/tools"
        cp "$exe" "$dst/tools/xifui-xivimport.exe"
        found=1
        break
    fi
done
if [ -z "${found:-}" ]; then
    echo "Note: the FFXIV importer isn't built, so Import from FFXIV in xifui's settings can't run yet." >&2
    echo "      xifui works without it (its own drawn look)." >&2
fi

echo "Installed to $dst. In game: /addon load xifui"
