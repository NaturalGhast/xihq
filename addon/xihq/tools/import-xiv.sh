#!/bin/sh
# Copies FFXIV's interface textures and typefaces from YOUR OWN installed FFXIV client into Ashita's config
# folder for XIHQ (Ashita/config/addons/xihq/xiv), for Linux and Steam Deck players running the game under
# Wine or Proton. Nothing is copied into XIHQ itself, and nothing from FFXIV is ever part of XIHQ.
#
# XIHQ's settings (Import from FFXIV) do the same from inside the game. This runs the importer program,
# xihq-xivimport.exe (beside this script), by hand with Wine:
#
#   import-xiv.sh                              (run from Ashita/addons/xihq/tools; finds FFXIV by itself)
#   import-xiv.sh /path/to/Ashita              (the Linux path to Ashita, if this is elsewhere)
#   import-xiv.sh /path/to/Ashita /path/to/FFXIV   (where FFXIV is installed, if it isn't found)
#
# WINE picks the Wine to run it with (default: wine), WINEPREFIX the prefix; for Proton's, for example:
#   WINE=~/.steam/steam/steamapps/common/Proton\ 9.0/files/bin/wine WINEPREFIX=.../pfx import-xiv.sh
# Then in game: /addon reload xihq
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
ashita="${1:-}"
if [ -z "$ashita" ]; then ashita="$(cd "$here/../../.." && pwd)"; fi
if [ ! -d "$ashita/addons" ]; then
    echo "Ashita folder not found. Pass it: import-xiv.sh /path/to/Ashita (the folder with addons/ in it)" >&2
    exit 1
fi
exe="$here/xihq-xivimport.exe"
if [ ! -f "$exe" ]; then
    echo "The importer program (xihq-xivimport.exe) isn't beside this script. Install XIHQ again with tools/install.sh." >&2
    exit 1
fi
out="$ashita/config/addons/xihq/xiv"
mkdir -p "$out"
# The program reads Linux paths (/home/...) as Wine's drive Z:, so both go as they are.
"${WINE:-wine}" "$exe" "${2:-auto}" "$out" && echo "Done. In game: /addon reload xihq"
