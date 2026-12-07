# xifui

A modern interface for XI: Forever Offline, as an Ashita v4 add-on: chat, camera, keys, targeting and
its own windows, made to feel like a modern MMO (FFXIV in particular).

**Done: chat, mouselook, key remapping, and xifui's own windows.** Still to come: the game's
server-driven menus (shops, auction house, delivery box, Mog House, synthesis) and resolution scaling.

## Chat

- **Tabs:** your own tabs, each showing the channels you pick. Right-click a tab to rename it, change its
  channels or move it. The **+** adds one. Tabs show unread counts, and turn pink for an unread tell.
- **Look:** the game's colour codes are kept, with timestamps in FFXIV's `[12:57]` style, a text shadow,
  and a background that fades when chat is idle.
- **Scrolling:** a thin lit scrollbar runs down the log's left edge, as in FFXIV. Drag its thumb, click the
  track to jump there, or turn the wheel over it or the log. A *New lines* button jumps to the newest line.
- **Size and place:** drag the striped arrow in the log's upper-right corner to resize the log; its
  bottom-left corner stays where it is. Double-click the arrow to expand the log to most of the screen's
  height, and again to put it back. Drag a tab to move the whole window.
- **Copy:** drag across lines to select text. Double-click selects a word (or, on a timestamp, its line),
  triple-click selects a line, and Shift+click extends the selection. **Ctrl+C** or right-click **Copy**
  copies it as plain text, with auto-translate phrases as `{...}`. Timestamps are left out unless you tick
  *Copy timestamps too* in that menu.
- **Paste:** **Ctrl+V** (typing or not) or right-click the input line, then **Paste**. Pasted text is made
  safe for the game: line breaks become spaces, curly quotes and long dashes become plain ones, accented
  letters lose their accents, and emoji and other characters the game can't send are left out.
- **Typing:** **Space** or **/** starts typing, and Enter can too if you turn it on. The game gets no keys
  while you type.
  - The channel stays where you put it. `/p`, `/l`, `/l2`, `/s`, `/sh`, `/y`, `/u` and `/em` switch it
    when sent alone, or send once with text after them.
  - `/t Name` switches to tells to Name. `/r` replies to your last tell.
  - **Up/Down** steps through what you sent before. **Tab** completes names.
- **Right-click a line:** Tell, Invite, Check or Target its sender, or copy the selection, the line or the
  whole tab.
- **Game log:** the game's own log is hidden. During events, what NPCs say shows in a box at the bottom
  of the screen, as FFXIV's talk window: the speaker's name on a plate, the words written out, an arrow
  when it waits for you. Click the box (or press Enter) to go on. As Balloon does, the box shows the
  game's own words: no timestamps from other add-ons, the name only on its plate, item and key item
  colours kept, and the game's line breaks reflowed to the box. An event's choices show as a list above
  it, read from the game's own dialogue files: click an answer (or use Up/Down and Enter as before).
  Meanwhile the game's own arrow and choice menu are not drawn: xifui changes a few bytes of the game's
  drawing code in memory to skip them (their keys still work), and puts them back when it unloads.
  Off: Windows tab, *NPC dialogue in its own box*.
- **Speech balloons:** outside events, what NPCs, trusts, pets and players (say, shout, yell) say shows
  in a balloon over their head, as in FFXIV; the log has it too. What enemies say (and allies, while you
  fight) shows in the BattleTalk window near the top. Each line fades in and stays 3 to 10 s by its
  length. The talk box and balloons take a style from the line, by these rules, in order: no speaker
  is narration (a dark box); a shout or yell is a shout (a spiked box); a line all in ( ) is a thought (a
  soft box); "!!", or a "!" with mostly capitals, is a shout; a line starting with "..." and no ! or ? is
  a thought; anything else is plain. With the FFXIV look imported they are FFXIV's own balloons and boxes
  (MiniTalk, Talk, BattleTalk); otherwise the same shapes are drawn. Windows tab: *Speech balloons over
  heads*, *Players' say, shout and yell in balloons*, *Enemies speak in the BattleTalk window*, *Shouts
  and thoughts in their own styles*.
- **Japanese text** shows properly (the game's Shift-JIS text is converted to UTF-8).
- **Text files:** chat can be saved to `Ashita\chatlogs\xifui\<character>\<date>.txt` (off by default).
- **Scaling:** text is drawn at its real size for your resolution, not stretched. The size is set for
  1080p and doubles on a 4K screen.

Settings: `/xifui`. To give the game its log back: `/xifui chat off`. All commands: `/xifui help`.

## Mouselook

A camera that handles like WoW or FFXIV.

- **Right button:** hold it and move the mouse to turn the camera. Your character turns with it, even
  standing still.
- **Left button:** drag to look around while your character keeps going its own way. When you let go
  while moving (or start moving later), the camera eases back behind you. A plain left click still
  targets.
- **Both buttons** run forward. The **wheel** zooms, up to 30 yalms.
- **Collision:** the camera comes in front of walls, follows you into doorways, and slides along the
  ground up behind your feet instead of going under it.
- The game's own camera takes over for events, first person and lock-on; xifui takes it back as soon as
  they end, at the zoom you had.

Settings are on the Camera tab of `/xifui`. To turn it off: `/xifui camera off`.

The camera's distance limit and wall push use memory locations documented by XICamera (Hokuten85, BSD
licence). xifui leaves them alone when another camera tool such as VanaCam already holds them, and puts
them back when it unloads.

## Windows

xifui's own windows, in the look of FFXIV, take the place of the game's menus:

| Key | Window |
| --- | --- |
| C | **Character**: your attributes on a panel to the left; your gear in two columns on the right, either side of your job's crest, race, nation, rank, title and weapon. Click a slot for other gear for it; double-click to take a piece off; drag a piece to another slot, onto the Inventory or Armoury (takes it off) or onto a hotbar; drop gear on a slot to wear it. |
| I | **Inventory**: bags as tabs, items as icons. Double-click to use or equip; right-click for more; search every bag. |
| N | **Armoury Chest**: a panel beside Character listing everything in your inventory and wardrobes for the slot you clicked there (lit up), under a heading for each bag (Inventory, Wardrobe, Wardrobe 2...), what you wear first; double-click to wear it, or drag it onto a slot in Character. Gear is worn from the bag it is in, and stays there when taken off. N opens it with Character. |
| P | **Actions & Traits**: categories down the side (job abilities, pet commands, weapon skills, each kind of magic, general actions, macros); magic for your main job, support job or both; search across all. Click to use; drag onto a hotbar. Write macros here (a name and lines of commands, with `/wait`). |
| - or Esc | **System menu**: xifui Configuration, System Configuration, HUD Layout, Keybind, the **Original Main Menu** (the game's own), Log Out and Exit Game. Esc opens it when nothing is open or targeted. The menu bar's *More windows* lists the windows without a button on it (Party Members, Synthesis, Search, Bazaar, Trade, Auction House). |

Gear you're wearing has an **E** in the inventory (or hide it with *Hide equipped*); double-click it, or right-click > *Take off*, to take it off. Tooltips say what a
double-click will do, or why it can't (wrong job, level too low, in the wrong bag).

On screen: **hotbars** (bar 1 on 1-0; drag actions and items onto them, drag one off to remove it),
your **HP/MP/TP** and cast bar, your **target**, your **party** (click someone to target them) and a
**menu bar**, and the **minimap**.

**HUD Layout** (`/xifui hudlayout`, or the System menu) moves and sizes them, as in FFXIV: the
screen dims under a grid, each element shows as a box with its name, and you drag it into place (it snaps
to the grid). The dialog picks an element, its size (50% to 200%) and whether it shows, and one of four
layouts; nothing changes until Save. `/xifui hudlayout 2` switches to saved layout 2 at any time. Windows
opened by keys are not part of it: drag them anywhere by their title bar.

Sizes come in three layers, as in FFXIV: **Base size** for your screen (Auto, or FFXIV's steps 100% / 150%
/ 200% / 300%, where 150% is a 1080p screen and 300% a 4K one), **Default size** for everything, and each
HUD element's own size from HUD Layout. They are on the Windows tab of `/xifui`.

- **Targeting:** click someone to target them at once. Clicking a player or NPC you have targeted acts
  on them as the game's second click does; clicking an enemy you have targeted does nothing (the game
  would open its command menu). **Tab** cycles enemies on screen, nearest first; **Shift+Tab** goes back.
  **F1** targets you and **F2-F6** your party members, in the party list's order.
- **Esc** closes a game menu first (the command menu included), then xifui's window on top, then drops
  your target. With nothing open or targeted it opens the System menu.
- **Zone changes:** as in FFXIV, the windows, HUD, hotbars and chat fade out as you leave a zone (the
  server's zone-out, packet 0x00B) and fade back in once you stand in the next (its zone-in, 0x00A, and
  the game drawing you again). Chat lines that arrive during the load are kept. If a zone change fails or
  never finishes, the UI comes back by itself (after 30 s without a zone-in, or 25 s of loading). On
  arrival the zone's name rises in as a large title, its region above in smaller type ("Ronfaure" over
  "West Ronfaure"), between thin rules, then fades. Going into a Mog House shows "Mog House". With
  FFXIV's fonts imported the title is in its Jupiter type; otherwise in a serif the system has (Georgia,
  or DejaVu / Liberation / Noto Serif under Wine). Regions come from the server's own zone-to-region
  table (`tools/gen_regions.py` rebuilds `lib/regions.lua`). Turn the fade or the title off, or set how
  long the title stays, on the Windows tab or with `/xifui zone [fade on|off] [title on|off|seconds]`;
  `/xifui zone title show` shows it for where you are now. FFXI has no named places within a zone
  (FFXIV's smaller place names), so only the Mog House gets one.
- **Zone changes:** as in FFXIV, the windows, HUD, hotbars and chat fade out as you leave a zone (the
  server's zone-out, packet 0x00B) and fade back in once you stand in the next (its zone-in, 0x00A, and
  the game drawing you again). Chat lines that arrive during the load are kept. If a zone change fails or
  never finishes, the UI comes back by itself (after 30 s without a zone-in, or 25 s of loading). On
  arrival the zone's name rises in as a large title, its region above in smaller type ("Ronfaure" over
  "West Ronfaure"), between thin rules, then fades. Going into a Mog House shows "Mog House". With
  FFXIV's fonts imported the title is in its Jupiter type; otherwise in a serif the system has (Georgia,
  or DejaVu / Liberation / Noto Serif under Wine). Regions come from the server's own zone-to-region
  table (`tools/gen_regions.py` rebuilds `lib/regions.lua`). Turn the fade or the title off, or set how
  long the title stays, on the Windows tab or with `/xifui zone [fade on|off] [title on|off|seconds]`;
  `/xifui zone title show` shows it for where you are now. FFXI has no named places within a zone
  (FFXIV's smaller place names), so only the Mog House gets one.

Keys are on the Keys tab of `/xifui`, and the rest on its Windows tab. A key can be bound with
modifiers: hold Ctrl, Alt or Shift while picking it (Alt+X, Ctrl+1). Ctrl and Alt keys that aren't
bound stay the game's (macro palettes). To get the game's own menus back: `/xifui ui off`. If XIUI is
loaded too, turn off its party list, target bar and hotbars.

**Ctrl+Shift+X** (or `/xifui off`) turns all of xifui off at once: the game's own menus, HUD, camera,
chat log and controls, as without xifui, in case something goes wrong. The controls go back to the game's
too: Space, Tab, the F-keys and the movement keys do what the game does with them (no jump, no remapping),
and the mouse is the game's (no mouselook, no click targeting). It stays off across reloads until
Ctrl+Shift+X again (or `/xifui on`) puts back what was on. The key can be changed with the others.

### The FFXIV look

xifui carries nothing from FFXIV. If FFXIV is installed on your PC, the import copies its interface
textures and typefaces (titles, labels, text and numbers) from your own client into
`Ashita\config\addons\xifui\xiv`. Nothing from FFXIV goes into xifui, its source or its releases.

In game: `/xifui`, the **Windows** page, **FFXIV look**, **Import from FFXIV** (**Re-import** once
imported; run it again after updating xifui). It runs in the background while you play, says how it is
going under the button, and the look changes when it is done, with no reload.

It finds FFXIV by itself. It counts a folder only when FFXIV's files are in it (`game\sqpack`). Where it
looks, in order:

- XIVLauncher's own setting, and Windows' list of installed programs (the Square Enix installer, and
  Steam's FFXIV, app 39210);
- Steam: its folder from the registry, and every library in its `steamapps\libraryfolders.vdf`;
- on Linux and the Steam Deck, under Wine or Proton (the Linux side is drive `Z:`): in your home folder
  (`$HOME`), Steam (`~/.steam/steam`, `~/.local/share/Steam`, Flatpak's
  `~/.var/app/com.valvesoftware.Steam/...`, Snap's) and its libraries, XIVLauncher.Core (its
  `launcher.ini`, then `~/.xlcore/ffxiv`), and Wine prefixes (`$WINEPREFIX`, `~/.wine`, Lutris'
  `~/Games/<game>` and `~/.local/share/lutris/prefixes`), in their `drive_c`;
- the usual Square Enix and Steam folders on every fixed drive.

If it says FFXIV wasn't found, put the folder FFXIV is installed in (or its `game` folder) in **FFXIV
folder**, and import again. It is saved with xifui's settings. On Linux a Linux path works there too
(`/home/you/.xlcore/ffxiv`).

The importer is a small program of xifui's own, `xifui-xivimport.exe`, with nothing from FFXIV in it. It
ships with the add-on, in `addons\xifui\tools`: `tools\install.ps1` (Linux: `tools/install.sh`) builds it
from `tools\xivimport` with [Rust](https://rustup.rs) the first time and puts it there, so pressing the
button needs no Rust. The button runs that program directly, with no PowerShell, so it works under Wine
too. To run it by hand, from the source on Windows:

```powershell
tools\import-xiv.ps1
```

then in game `/addon reload xifui`. `-GameDir 'X:\...\FINAL FANTASY XIV - A Realm Reborn'` points it at
FFXIV; `-Theme light` (or `classic`, `clear`) picks another of FFXIV's themes. On Linux, from
`Ashita/addons/xifui/tools`, run `./import-xiv.sh` (it runs the program with `wine`; set `WINE` and
`WINEPREFIX` for Proton's, as the script's notes say). The program itself takes
`xifui-xivimport.exe [--status <file>] <FFXIV folder | auto> <output folder> [theme]`, and
`xifui-xivimport.exe --find` prints where it finds FFXIV.

Two switches beside the button, each on its own:

- **FFXIV's look**: windows, bars and buttons in the imported textures. Off (or not imported): drawn by
  xifui in FFXIV's colours. It switches at once, to compare the two.
- **FFXIV's typefaces**: text in FFXIV's typefaces. Off (or not imported): Segoe UI. It doesn't follow
  the look: either can be on without the other.

### Previewing windows

`tools\preview\preview.py` draws xifui's windows without the game and paints them into a picture, with
your imported FFXIV look, to check a change to how they look. Keep those pictures to yourself: they hold
FFXIV's art, so never commit them or put them in a build.

```powershell
.venv\Scripts\python.exe tools\preview\preview.py $env:TEMP\look.png character armoury --size 3840x2160
```

## Install

```powershell
tools\install.ps1
```

Then in game: `/addon load xifui`. Load it after other add-ons that change or filter chat.

## Linux (Wine/Proton)

On Linux and the Steam Deck, FFXI, Ashita and xifui all run inside Wine or Proton, so xifui is the same
add-on there: it makes Windows calls, and Wine answers them. Copy it in with the shell script, giving the
Linux path of your Ashita folder (inside the Wine or Proton prefix):

```sh
tools/install.sh ~/.wine/drive_c/path/to/Ashita
```

On Steam, Proton's prefix is `~/.steam/steam/steamapps/compatdata/<app id>/pfx/drive_c/`. Without the
script, copy `addon/xifui` to `Ashita/addons/xifui` by hand (replace the folder; your settings live in
`Ashita/config/addons/xifui` and are kept). Then in game: `/addon load xifui`.

- **Text.** Windows' Segoe UI isn't there under Wine, so xifui's windows use the Linux system's own sans
  (Noto Sans, DejaVu Sans or Liberation Sans, read through Wine's `Z:` drive), then whatever the prefix has
  (Arial in Proton, Tahoma in Wine). Installing `fonts-noto-core` (Debian, Ubuntu), `noto-fonts` (Arch) or
  `google-noto-sans-fonts` (Fedora) gives the closest look. FFXIV's typefaces, when imported, are used
  as on Windows.
- **Mouselook** puts the cursor back in the middle each frame. Wine does that on X11; a Wayland desktop
  may not let a program move the pointer, so if the view stops turning or the cursor escapes the window,
  try an X11 session, or the game fullscreen.
- **Not yet tried on Linux.** xifui has only been played on Windows so far; the mouse, keys and jump are
  the parts most likely to behave differently under Wine. The FFXIV importer is covered in
  [The FFXIV look](#the-ffxiv-look).

## Tests

The code is tested under LuaJIT, the runtime Ashita uses, without the game:

```powershell
python -m venv .venv
.venv\Scripts\python.exe -m pip install lupa
.venv\Scripts\python.exe tests\run.py
```

## Not yet

- Typing auto-translate phrases (lines that contain them show fine).
- Splitting tabs into separate windows.
