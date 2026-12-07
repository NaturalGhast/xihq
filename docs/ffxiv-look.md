# The FFXIV look: import, themes and typefaces

Out of the box, xifui draws its windows itself, in FFXIV's colours and layout. If you have FFXIV
installed, xifui can import FFXIV's own interface textures and typefaces from your copy, so its windows,
bars, hotbars, maps and chat look like FFXIV's.

<!-- screenshot: the same window twice, drawn look (no import) and imported look side by side -->
<!-- screenshot: xifui Configuration, Windows page, the FFXIV look section with the import status under the button -->

## Why it's an import

FFXIV's art and fonts belong to Square Enix. **xifui never ships any of it**: not in its source, not in
its releases. The importer copies them from **your own** FFXIV install into your Ashita settings
folder, `Ashita\config\addons\xifui\xiv`, where only your copy of xifui reads them.

Without the import, xifui works fully in its own drawn look.

## How to import

1. `/xifui`, then the **Windows** page, down to **FFXIV look**.
2. Press **Import from FFXIV**.
3. The import runs in the background while you play. Its progress shows under the button.
4. When it's done the look changes at once, with no reload. The section then says *Imported from your
   FFXIV client*, and the button reads **Re-import**.

Import again after updating xifui, since newer versions may use more of FFXIV's pieces.

### If FFXIV isn't found

The importer looks for FFXIV by itself: XIVLauncher's setting, Windows' list of installed programs, the
Square Enix and Steam installs and every Steam library, and the usual folders on each drive. On Linux it
also looks in your home folder: Steam (native, Flatpak and Snap), XIVLauncher.Core, Lutris and Wine
prefixes.

If it says FFXIV wasn't found:
1. Type the folder FFXIV is installed in (or its `game` folder, the one with `sqpack` in it) in
   **FFXIV folder**. On Linux, a Linux path works too.
2. Press the button again.

### If the button says the importer is missing

The importer is a small program of xifui's own, `xifui-xivimport.exe`. It holds nothing from FFXIV.
`tools\install.ps1` builds it with [Rust](https://rustup.rs) the first time and puts it beside the
add-on. Install Rust, run the install again, and the button works. See [Linux](linux.md) for Linux.

## The two switches

Beside the button, each on its own:

- **FFXIV's look**: windows, bars and buttons in the imported textures. Off (or not imported): xifui's
  drawn look in FFXIV's colours. It switches at once, so you can compare the two.
- **FFXIV's typefaces**: titles, labels, text and numbers in FFXIV's fonts. Off (or not imported): Segoe
  UI (on Linux, the system's sans). Either switch can be on without the other.

## Themes

FFXIV has four interface themes, and the importer can take any of them: **dark** (the default),
**light**, **classic** and **clear**. The in-game button imports the dark theme. For another, run the
importer by hand:

```powershell
tools\import-xiv.ps1 -Theme light
```

Then in game: `/addon reload xifui`.

Other options for running it by hand:
- `-GameDir 'X:\...\FINAL FANTASY XIV - A Realm Reborn'` points it at FFXIV.
- On Linux, from `Ashita/addons/xifui/tools`, run `./import-xiv.sh`. It runs the importer with `wine`.
  Set `WINE` and `WINEPREFIX` to use Proton's, as the script's notes say.
- The program itself: `xifui-xivimport.exe [--status <file>] <FFXIV folder | auto> <output folder> [theme]`.
  `xifui-xivimport.exe --find` prints where it finds FFXIV.

## Tips

- Screenshots of xifui with the import on show Square Enix's art. Keep that in mind before posting them.
- The import doesn't touch FFXIV's files. It only reads them.

## Limits

- You need an FFXIV install on the same PC. xifui can't download the art for you.
- The in-game button always imports the dark theme. Other themes need the importer run by hand.
