#!/bin/sh
# Copies the add-on into Ashita's addons folder, for Linux (and Steam Deck) players running FFXI and
# Ashita under Wine or Proton. The Windows route is tools/install.ps1. Then in game: /addon load xihq
#
#   tools/install.sh /path/to/Ashita
#   ASHITA_DIR=/path/to/Ashita tools/install.sh
#
# The Ashita folder is the Linux path to it, for example inside a Wine prefix
# (~/.wine/drive_c/.../Ashita) or a Proton one (~/.steam/steam/steamapps/compatdata/<id>/pfx/drive_c/...).
# XIHQ's settings (Ashita/config/addons/xihq) are left alone; only Ashita/addons/xihq is replaced.
set -eu

ashita="${1:-${ASHITA_DIR:-}}"
if [ -z "$ashita" ] || [ ! -d "$ashita/addons" ]; then
    echo "Ashita folder not found. Pass it: tools/install.sh /path/to/Ashita (the folder with addons/ in it)" >&2
    exit 1
fi

here="$(cd "$(dirname "$0")" && pwd)"
src="$here/../addon/xihq"
dst="$ashita/addons/xihq"
if [ ! -f "$src/xihq.lua" ]; then
    echo "The add-on isn't at $src; run this from a checkout of XIHQ." >&2
    exit 1
fi

# Replace, not merge, so files XIHQ no longer has don't linger (what robocopy /MIR does on Windows).
if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete "$src/" "$dst/"
else
    case "$dst" in
        */addons/xihq) rm -rf "$dst" ;;
        *) echo "Refusing to replace $dst" >&2; exit 1 ;;
    esac
    mkdir -p "$dst"
    cp -R "$src/." "$dst/"
fi

# The Help Guide's pages: the docs, copied beside their list (addon/xihq/help/pages.txt)
while IFS= read -r page || [ -n "$page" ]; do
    page="$(printf '%s' "$page" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    case "$page" in ''|'#'*) continue ;; esac
    case "$page" in README.md) from="$here/../README.md" ;; *) from="$here/../docs/$page" ;; esac
    cp "$from" "$dst/help/$page"
done < "$src/help/pages.txt"

# Before 0.9.0 XIHQ was called xifui. Its settings (each character's, the imported XIV look, your themes)
# are copied, never moved, to the new name when only the old folder is there; XIHQ does the same itself
# on load. The copy takes the new name only once it is whole. Then the old add-on folder goes, so the two
# can't both be loaded.
old_cfg="$ashita/config/addons/xifui"
new_cfg="$ashita/config/addons/xihq"
if [ -d "$old_cfg" ] && [ ! -e "$new_cfg" ]; then
    rm -rf "$new_cfg.copying"
    cp -R "$old_cfg" "$new_cfg.copying"
    mv "$new_cfg.copying" "$new_cfg"
    echo "Copied your settings from $old_cfg to $new_cfg (the old folder is kept as it was)."
fi
old_addon="$ashita/addons/xifui"
if [ -d "$old_addon" ] && { [ -d "$new_cfg" ] || [ ! -d "$old_cfg" ]; }; then
    rm -rf "$old_addon"
    echo "Removed the old add-on, $old_addon (XIHQ replaces it)."
fi

# The FFXIV importer program, when one has been built for Windows (it runs under Wine with the game).
for exe in \
    "$here/xivimport/target/x86_64-pc-windows-gnu/release/xihq-xivimport.exe" \
    "$here/xivimport/target/i686-pc-windows-gnu/release/xihq-xivimport.exe" \
    "$here/xivimport/target/release/xihq-xivimport.exe"; do
    if [ -f "$exe" ]; then
        mkdir -p "$dst/tools"
        cp "$exe" "$dst/tools/xihq-xivimport.exe"
        found=1
        break
    fi
done
if [ -z "${found:-}" ]; then
    echo "Note: the XIV importer isn't built, so Import from XIV in XIHQ's settings can't run yet." >&2
    echo "      XIHQ works without it (its own drawn look)." >&2
fi

echo "Installed to $dst. In game: /addon load xihq"
