# Linux and the Steam Deck (Wine/Proton)

On Linux and the Steam Deck, XI, Ashita and XI:HQ all run inside Wine or Proton. XI:HQ is the same
add-on there: it makes Windows calls, and Wine answers them. There's nothing separate to download.

## Install

### From a release

1. Download the latest release, `xihq-0.9.0-beta.zip`, from the [Releases page](https://github.com/NaturalGhast/xihq/releases).
2. Unzip it and put its `xihq` folder in `Ashita/addons/` inside your Wine or Proton prefix, replacing
   any older one.
3. In game: `/addon load xihq`.

The zip is the same on Windows and Linux. It includes the XIV importer, so **Import from XIV** works
straight away.

### From source

1. Find your Ashita folder's Linux path, inside the Wine or Proton prefix. For example:
   - Wine: `~/.wine/drive_c/.../Ashita`
   - Proton (Steam): `~/.steam/steam/steamapps/compatdata/<app id>/pfx/drive_c/.../Ashita`
2. From a copy of XI:HQ's source, run:

   ```sh
   tools/install.sh /path/to/Ashita
   ```

   (or `ASHITA_DIR=/path/to/Ashita tools/install.sh`).
3. In game: `/addon load xihq`.

Without the script, copy `addon/xihq` to `Ashita/addons/xihq` by hand. Replace the whole folder.
Your settings live in `Ashita/config/addons/xihq` and are kept either way.

## The XIV look on Linux

The importer finds XIV under Wine too: Steam (native, Flatpak and Snap) and its libraries,
XIVLauncher.Core, Lutris and Wine prefixes, and `$WINEPREFIX`. The in-game **Import from XIV** button
runs the importer program directly, with no PowerShell, so it works under Wine and Proton.

Release zips include the importer program, `xihq-xivimport.exe`. From source, `tools/install.sh`
copies it into the add-on only if you've built it (in `tools/xivimport/target/`). If not, it says so,
and the button can't run until you build it or install from a release. XI:HQ works fine without it, in
its own drawn look.

To run the import by hand, from `Ashita/addons/xihq/tools`:

```sh
./import-xiv.sh                              # finds XIV by itself
./import-xiv.sh /path/to/Ashita /path/to/XIV
```

It uses `wine`. For Proton's Wine, set `WINE` and `WINEPREFIX` as the script's notes say. Then in game:
`/addon reload xihq`. See [The XIV look](xiv-look.md).

## Fonts

Windows' Segoe UI isn't there under Wine, so XI:HQ uses the Linux system's own sans: Noto Sans, DejaVu
Sans or Liberation Sans, read through Wine's `Z:` drive. Failing that, whatever the prefix has (Arial in
Proton, Tahoma in Wine). For the closest look, install Noto:

| Distribution | Package |
| --- | --- |
| Debian, Ubuntu | `fonts-noto-core` |
| Arch, SteamOS | `noto-fonts` |
| Fedora | `google-noto-sans-fonts` |

XIV's typefaces, once imported, are used just as on Windows.

## Mouselook

Mouselook puts the cursor back in the middle of the window each frame. Wine can do that on X11. A
Wayland desktop may not let a program move the pointer, so if the view stops turning or the cursor
escapes the window, try an X11 session, or the game fullscreen.

## Limits

- **Not yet tried on Linux.** XI:HQ has only been played on Windows so far. The mouse, keys and jump are
  the parts most likely to behave differently under Wine. Reports welcome.
- From source, `tools/install.sh` doesn't build the importer. It needs a Windows build of
  `tools/xivimport`, made with Rust on Windows or cross-compiled for `x86_64-pc-windows-gnu` (as
  `tools/package.sh` does). Release zips don't have this problem.
- The text-file chat logs and the debug log are written inside the prefix, under `Ashita/chatlogs` and
  `Ashita/logs`.
