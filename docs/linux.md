# Linux and the Steam Deck (Wine/Proton)

On Linux and the Steam Deck, FFXI, Ashita and xifui all run inside Wine or Proton. xifui is the same
add-on there: it makes Windows calls, and Wine answers them. There's nothing separate to download.

## Install

1. Find your Ashita folder's Linux path, inside the Wine or Proton prefix. For example:
   - Wine: `~/.wine/drive_c/.../Ashita`
   - Proton (Steam): `~/.steam/steam/steamapps/compatdata/<app id>/pfx/drive_c/.../Ashita`
2. From a copy of xifui's source, run:

   ```sh
   tools/install.sh /path/to/Ashita
   ```

   (or `ASHITA_DIR=/path/to/Ashita tools/install.sh`).
3. In game: `/addon load xifui`.

Without the script, copy `addon/xifui` to `Ashita/addons/xifui` by hand. Replace the whole folder.
Your settings live in `Ashita/config/addons/xifui` and are kept either way.

## The FFXIV look on Linux

The importer finds FFXIV under Wine too: Steam (native, Flatpak and Snap) and its libraries,
XIVLauncher.Core, Lutris and Wine prefixes, and `$WINEPREFIX`. The in-game **Import from FFXIV** button
runs the importer program directly, with no PowerShell, so it works under Wine and Proton.

The importer program, `xifui-xivimport.exe`, has to be built first. `tools/install.sh` copies it into
the add-on if a build exists in `tools/xivimport/target/`. If none does, it says so, and the button
can't run. xifui works fine without it, in its own drawn look.

To run the import by hand, from `Ashita/addons/xifui/tools`:

```sh
./import-xiv.sh                              # finds FFXIV by itself
./import-xiv.sh /path/to/Ashita /path/to/FFXIV
```

It uses `wine`. For Proton's Wine, set `WINE` and `WINEPREFIX` as the script's notes say. Then in game:
`/addon reload xifui`. See [The FFXIV look](ffxiv-look.md).

## Fonts

Windows' Segoe UI isn't there under Wine, so xifui uses the Linux system's own sans: Noto Sans, DejaVu
Sans or Liberation Sans, read through Wine's `Z:` drive. Failing that, whatever the prefix has (Arial in
Proton, Tahoma in Wine). For the closest look, install Noto:

| Distribution | Package |
| --- | --- |
| Debian, Ubuntu | `fonts-noto-core` |
| Arch, SteamOS | `noto-fonts` |
| Fedora | `google-noto-sans-fonts` |

FFXIV's typefaces, once imported, are used just as on Windows.

## Mouselook

Mouselook puts the cursor back in the middle of the window each frame. Wine can do that on X11. A
Wayland desktop may not let a program move the pointer, so if the view stops turning or the cursor
escapes the window, try an X11 session, or the game fullscreen.

## Limits

- **Not yet tried on Linux.** xifui has only been played on Windows so far. The mouse, keys and jump are
  the parts most likely to behave differently under Wine. Reports welcome.
- `tools/install.sh` doesn't build the importer. It needs a Windows build of `tools/xivimport`, made with
  Rust on Windows or cross-compiled for `x86_64-pc-windows-gnu`.
- The text-file chat logs and the debug log are written inside the prefix, under `Ashita/chatlogs` and
  `Ashita/logs`.
