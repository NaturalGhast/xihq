# The XIV look: import, themes and typefaces

Out of the box, XI:HQ draws its windows itself, in XIV's colours and layout. If you have XIV
installed, XI:HQ can import XIV's own interface textures and typefaces from your copy, so its windows,
bars, hotbars, maps and chat look like XIV's.

<!-- screenshot: XIHQ Configuration, HUD & Windows > XIV Look and the Theme picker, taken with XIV's look switched off (drawn look only) -->

## Why it's an import

XIV's art and fonts aren't XI:HQ's to give away, so **XI:HQ never ships any of it**: not in its source,
not in its releases. The importer copies them from **your own** XIV install into your Ashita settings
folder, `Ashita\config\addons\xihq\xiv`, where only your copy of XI:HQ reads them.

Without the import, XI:HQ works fully in its own drawn look.

## How to import

The first time XI:HQ loads, it looks for XIV on this PC (nothing is copied yet) and asks once: **Import XIV
look** or **Not now**, and which theme to start with. The theme is set for the character you're playing.
Either answer is kept, and it doesn't ask again. Later, or after **Not now**:

1. `/xihq`, then **HUD & Windows > XIV Look**.
2. Press **Import from XIV**.
3. The import runs in the background while you play. Its progress shows under the button.
4. When it's done the look changes at once, with no reload. The section then says *Imported from your
   XIV client*, and the button reads **Re-import**.

Import again after updating XI:HQ, since newer versions may use more of XIV's pieces.

### If XIV isn't found

The importer looks for XIV by itself: XIVLauncher's setting, Windows' list of installed programs, the
official and Steam installs and every Steam library, and the usual folders on each drive. On Linux it
also looks in your home folder: Steam (native, Flatpak and Snap), XIVLauncher.Core, Lutris and Wine
prefixes.

If it says XIV wasn't found:
1. Type the folder XIV is installed in (or its `game` folder, the one with `sqpack` in it) in
   **XIV folder**. On Linux, a Linux path works too.
2. Press the button again.

### If the button says the importer is missing

The importer is a small program of XI:HQ's own, `xihq-xivimport.exe`, in the add-on's `tools`
folder. It holds nothing from XIV. Release zips include it, ready to run, on Windows and Linux alike.

If it's missing, XI:HQ was probably installed from source without it. Either install from a release
zip, or build it: with [Rust](https://rustup.rs) installed, run `tools\install.ps1` again (on Linux,
see [Linux](linux.md)).

## The two switches

Beside the button, each on its own:

- **XIV's look**: windows, bars and buttons in the imported textures. Off (or not imported): XI:HQ's
  drawn look in XIV's colours. It switches at once, so you can compare the two.
- **XIV's typefaces**: titles, labels, text and numbers in XIV's fonts. Off (or not imported): Segoe
  UI (on Linux, the system's sans). Either switch can be on without the other.

Once imported, XI:HQ's mouse cursor is XIV's arrow.

When an update of XI:HQ draws more of XIV than your import holds, it imports again by itself once you're in
the world, and says "XIV look updated." If it can't, your look stays as it was and it says so once: press
**Re-import** in XIHQ Configuration.

With XIV's look on, controller buttons are XIV's own pictures: the badges on tabs and prompts, and
the cross hotbar's slot marks. Xbox and PlayStation pads get theirs. A Switch pad keeps XI:HQ's drawn badges.

## Themes

XIV's interface themes are all here: **Dark**, **Light**, **Classic FF**, **Clear Blue**, **Clear
White**, **Clear Green**, and the two newer clear ones, which XI:HQ calls **Clear Black** and **Clear
Pink** by how they look. Pick one in **Theme**, under the two switches. It changes at once.

- The import brings every theme your XIV client has. An import from an older XI:HQ had only Dark:
  press **Re-import** to get the rest.
- Each theme comes with its colours: the window background, frames and accents of XI:HQ's drawn look,
  and the text in windows (dark text on Light and Clear White). They apply with or without the import,
  so a theme that isn't imported is still drawn in its colours. The picker marks those *colours only*.
- The bars, party list, target and other HUD parts drawn over the game keep light text on every theme,
  so they stay readable.

### Your own themes

Under **Your themes**, **Make one** starts a theme of your own from the one chosen, and picks it. Then:

- **Name**: its name, also the name of its folder of pictures (letters, digits, spaces, `-` and `_`).
- **Based on**: the XIV theme whose textures and colours it starts from.
- **Accent**, **Window background** (with how see-through it is), **Text**, **HP bar**, **MP bar**,
  **TP bar**: click a swatch to change it. Until you do, each is the base theme's. Accent, text and the
  bars apply to the HUD too; the window background only to windows.
- **Reset colours** goes back to the base theme's. **Delete theme** removes it.

Your themes are saved with XI:HQ's settings, in `settings.ui`: `xiv_theme` is the one chosen (a XIV
theme's id, or `user:<name>`), and `xiv_themes` lists yours:

```lua
xiv_themes = {
    { name = 'Night', base = 'clearblue',            -- dark, light, classic, clearblue, clearwhite,
      colours = {                                    -- cleargreen, clearblack, clearpink
          accent = { 1.0, 0.8, 0.4, 1 },             -- red, green, blue, alpha (0 to 1 each)
          bg     = { 0.05, 0.07, 0.15, 0.85 },       -- the window background
          text   = { 0.95, 0.95, 1.0, 1 },
          hp = { 0.4, 0.9, 0.4, 1 }, mp = { 0.9, 0.4, 0.7, 1 }, tp = { 0.4, 0.7, 1.0, 1 },
      } },
}
```

Leave a colour out to keep the base theme's.

**Pictures of your own**, if you like: put PNGs in `Ashita\config\addons\xihq\themes\<name>\`, each
named as the imported texture it replaces, for example `ButtonA.png` or `WindowA_BgNormal_Corner.png`.
Start from a copy of that texture in `Ashita\config\addons\xihq\xiv\tex` (or `xiv\tex\<theme>` for
another theme's) and keep its size and layout: XI:HQ cuts the same pieces from it. Pictures are read when
XI:HQ loads, so after changing them: `/addon reload xihq`. Like the import, they stay on your PC.

### Running the importer by hand

```powershell
tools\import-xiv.ps1
```

Then in game: `/addon reload xihq`. Options:
- `-Theme light` (or `dark`, `classic`, `clearblue`, ...) imports that one theme alone, as the base.
  The default, `all`, imports every theme.
- `-GameDir 'X:\path\to\XIV'` points it at XIV (the folder it's installed in, or its `game` folder).
- On Linux, from `Ashita/addons/xihq/tools`, run `./import-xiv.sh`. It runs the importer with `wine`.
  Set `WINE` and `WINEPREFIX` to use Proton's, as the script's notes say.
- The program itself: `xihq-xivimport.exe [--status <file>] <XIV folder | auto> <output folder> [theme]`.
  `xihq-xivimport.exe --find` prints where it finds XIV.

## Tips

- Screenshots of XI:HQ with the import on show XIV's own art. Keep those to yourself; switch **XIV's
  look** and **XIV's typefaces** off before taking any you'll share.
- The import doesn't touch XIV's files. It only reads them.

## Limits

- You need a XIV install on the same PC. XI:HQ can't download the art for you.
- The import, every theme with it, takes about 35 MB in `Ashita\config\addons\xihq\xiv`.
