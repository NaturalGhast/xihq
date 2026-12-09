# Development

Notes for working on XI:HQ itself. Players don't need any of this.

## Layout

| Path | What |
| --- | --- |
| `addon/xihq/` | The add-on, as it's copied into `Ashita/addons/xihq`. |
| `addon/xihq/xihq.lua` | Entry point: settings defaults, events, `/xihq` commands. |
| `addon/xihq/modules/` | `chat`, `camera`, `keys`, `targeting`, `jump`, `ui` (windows, HUD, packets), `classic.lua` (the on/off switch). |
| `addon/xihq/lib/` | Shared helpers and generated data tables. |
| `addon/xihq/tools/` | The XIV import scripts that ship with the add-on. |
| `tools/install.ps1`, `tools/install.sh` | Install for Windows and Linux. |
| `tools/xivimport/` | The XIV importer program (Rust). |
| `tools/gen_*.py` | Generate the data tables in `lib/` from the server's own data. |
| `tools/preview/` | Paints windows to a picture without the game. |
| `tests/` | Tests under LuaJIT. |
| `docs/` | Player guides, plus `xiv-ui-notes.md` and `phase2-menus.md` (design notes). |

## Tests

The code is tested under LuaJIT, the runtime Ashita uses, without the game:

```powershell
python -m venv .venv
.venv\Scripts\python.exe -m pip install lupa
.venv\Scripts\python.exe tests\run.py
```

`tests/run.py` also checks that every `require()` matches its file's exact case, which matters for
Linux copies.

## Previewing windows

`tools\preview\preview.py` draws XI:HQ's windows without the game and paints them into a picture, with
your imported XIV look, to check a change to how they look.

```powershell
.venv\Scripts\python.exe tools\preview\preview.py $env:TEMP\look.png character armoury --size 3840x2160
```

**Keep those pictures to yourself.** They hold XIV's art, so never commit them or put them in a
build.

## The XIV importer

`tools/xivimport` is a small Rust program, `xihq-xivimport.exe`. It reads your own XIV install and
writes the interface textures and fonts into `Ashita\config\addons\xihq\xiv`. `tools\install.ps1` builds
it with `cargo build --release` when it's missing or older than its source, and copies it into the
add-on's `tools` folder.

It also copies XIV's mouse cursors into `xiv\cursor`: one PNG per kind (`arrow`, `talk`, `interact`,
`attack`, `walk`, `examine`, `link`, `grab`, `grabbing`, the four `resize_*`, `text`, `drop`, `speech`, `no`,
and the menu's pointing hand, `menu`) at twice their standard size, `<kind>_64.png` at the standard size,
and `cursors.lua`: `{ [kind] = { file, hot = { x, y }, w, h, size = 128, scale = 2, box = { x0, y0, x1, y1 },
small = { file, hot, w, h, size = 64, scale = 1, box } } }`. The hotspot is in the PNG's pixels; `box` is
where the picture is solid (alpha at least half, its faint shadow left out), x1 and y1 exclusive. XIV keeps
them in its game program, as Windows cursors (a 64, a 128 and a 256 pixel group each), and
`tools/xivimport/src/cursors.rs` reads them from there (Wine has the same calls).

The target markers' ground ring comes from effect textures, not the interface: `xiv\tex\vfx\uitgl<NN>_o.png`
(01, 02: the ring band, lines and glow; 05, 06: the front arrowhead; 08, 09: the flank arcs; 10, 11: the
chevrons). They're written white with their light in alpha, alpha × max(r, g, b), so the drawing colour tints
them. Not themed, not in `textures.lua`; `tools/xivimport/src/vfx.rs`. The arrow over the target is the
interface `TargetCursor`, read like the others.

The controller's button pictures come from XIV's font icons (`common/font/fonticon_xinput.tex` and
`fonticon_ps5.tex`, mapped by `gfdata.gfd`): `xiv\tex\pad\<xbox|ps>\<name>.png`, the high-resolution glyph
trimmed to what shows, with `xiv\tex\pad\glyphs.lua` giving each one's size. Names: `a b x y` (by place),
`l1 r1 l2 r2 l3 r3`, `start select`, `up down left right dpad dpad_ud dpad_lr`, and `ls rs` (and `_ud`, `_lr`).
`tools/xivimport/src/padglyph.rs`; the add-on's `modules/ui/padglyph.lua` draws with them, and the cross
hotbar's slot marks from the `ActionCross` interface.

Each import ends by writing `xiv\import.lua`, `return { version = N }`: the importer's `FORMAT`
(`tools/xivimport/src/main.rs`). XI:HQ's `modules/ui/autoimport.lua` `FORMAT` must match it. When an import is
older (or has no stamp, 0), XI:HQ imports again by itself in the world. **Bump both whenever the importer gains
parts**; `tests/autoimport_spec.lua` checks they match. A failed try is kept in
`config\addons\xihq\xiv-autoimport-failed` and not tried again until the stamp or the importer changes.
The importer builds into `xiv.new` and swaps it in only when complete (`swap.rs`), so a failed or cut-short
run leaves the old import as it was. The automatic run starts, and the look reloads, only outside fights and
cutscenes.

Gamepad mode's own interfaces are imported like the rest: `MainCross` (Start's main menu), the WXHB
(`ActionDoubleCrossLeft`, `ActionDoubleCrossRight`), `ActionCrossEditor`, the hand (`Cursor`), the focus frame
(`CursorRect`), `CursorLocation`, the button pill (`OperationGuide`), and the controller settings' pad pictures
(`ConfigPadCustomize`, `ConfigPadCalibration`). For `Cursor`, `CursorRect`, `CursorLocation` and `MainCross`
parts.lua also has their animations, `timelines` (`tools/xivimport/src/timeline.rs`: keyframes at 30 a second,
and labels that loop them).

```
xihq-xivimport.exe [--status <file>] <XIV folder | auto> <output folder> [theme]
xihq-xivimport.exe --find
xihq-xivimport.exe --status <file> --detect
```

`--detect` only looks: it writes `found`, the time and XIV's game folder (or `missing`) to the status file
and copies nothing. XI:HQ runs it hidden on its first load (`modules/ui/welcome.lua`) to offer the import;
the answer is kept in `config\addons\xihq\welcome-done`, once per install. `/xihq welcome reset` brings
the welcome back.

## Release zips

`tools/package.ps1` (Windows) and `tools/package.sh` (Linux) make `dist/xihq-<version>.zip`: the add-on
as committed (`git archive` of `addon/xihq`), with the importer built and put in its `tools` folder.
Each file in the zip is checked against what XI:HQ is made of, so nothing from XIV and no screenshot can
slip in. On Linux the importer is cross-built for `x86_64-pc-windows-gnu`. The scripts only make the
zip; publishing it is up to you.

The importer's Rust crates are listed, with their licence texts and copyright notices, in
`addon/xihq/THIRD-PARTY-LICENSES.txt`, which ships in the zip. After any change to
`tools/xivimport/Cargo.lock`, regenerate it with `.venv\Scripts\python.exe tools\gen_licenses.py` (it needs
cargo). `tests/run.py` fails while the file and `Cargo.lock` disagree. A crate published without a licence file
gets its repository's, kept in `tools/licenses/<crate>/`.

## Generated data

The `lib/` tables below come from the server's own data and scripts. Rerun the generator when the server
data changes.

| Generator | Makes | From |
| --- | --- | --- |
| `gen_abilityjobs.py` | `lib/abilityjobs.lua` | `abilities.sql` |
| `gen_journal_names.py` | `lib/journalnames.lua` | quest and mission scripts |
| `gen_moblevels.py` | `lib/moblevels.lua` | zones' `mobs.yaml` |
| `gen_mobskills.py` | `lib/mobskills.lua` | `mob_skills.sql` |
| `gen_regions.py` | `lib/regions.lua` | zone and region tables |
| `gen_spelldur.py` | `lib/spelldur.lua` | spell scripts |
| `gen_wsprops.py` | `lib/wsprops.lua` | `weapon_skills.yaml` |

## Trying the other-server gate

`/xihq controls pretend other` makes movement and camera modes act as on another server (`modules/unsupported`),
so the first-load prompt, the warning and the off state can be seen on an XI: Forever Offline world. The saved
answers are set aside for the session, so the prompt comes again; running it again asks again. Nothing is saved,
and `/xihq controls pretend off` or a reload ends it. Jump and anything else using `lib/xifoworld` are unchanged.
It is left out of `/xihq help` and the player docs.

## Rules for the repo

- Never commit anything from XIV: textures, fonts, or pictures that show them.
- Never put screenshots in the add-on (`addon/xihq`). Images for the README and docs live outside it.
