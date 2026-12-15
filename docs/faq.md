# FAQ

- [Can I use XI:HQ on the live game (retail)?](#can-i-use-xihq-on-the-live-game-retail)
- [Can I use XI:HQ on another server?](#can-i-use-xihq-on-another-server)
- [Which rules does XI:HQ use on another server?](#which-rules-does-xihq-use-on-another-server)
- [How do I get the XIV look?](#how-do-i-get-the-xiv-look)
- [Does XI:HQ include any XIV files?](#does-xihq-include-any-xiv-files)
- [How do I get the normal XI interface back?](#how-do-i-get-the-normal-xi-interface-back)
- [What if the game froze or went black when XI:HQ loaded?](#what-if-the-game-froze-or-went-black-when-xihq-loaded)
- [What if I'm using XIUI, Minimap or other UI add-ons?](#what-if-im-using-xiui-minimap-or-other-ui-add-ons)
- [Can I bring my XIUI hotbars over?](#can-i-bring-my-xiui-hotbars-over)
- [Does XI:HQ lot or pass for me?](#does-xihq-lot-or-pass-for-me)
- [Can I change the keys?](#can-i-change-the-keys)
- [Can I use a controller?](#can-i-use-a-controller)
- [How do I jump?](#how-do-i-jump)
- [Does it work on Linux and the Steam Deck?](#does-it-work-on-linux-and-the-steam-deck)
- [What happens to my settings if I used xifui?](#what-happens-to-my-settings-if-i-used-xifui)
- [How do I update XI:HQ?](#how-do-i-update-xihq)
- [Can I look things up on a wiki in game?](#can-i-look-things-up-on-a-wiki-in-game)
- [Where do I report the old XI interface showing?](#where-do-i-report-the-old-xi-interface-showing)
- [Where do I report bugs?](#where-do-i-report-bugs)

## Can I use XI:HQ on the live game (retail)?

Yes. Started without `--server`, XI:HQ knows it's the live game. It runs as a plain Ashita add-on, with
retail's rules, and keeps to what common retail add-ons do. What differs there:

- **Movement mode and camera mode start off**, as on every server but XI: Forever Offline: the game may not
  allow these controls, and using them could lead to action against your account. XI:HQ asks first, with a
  warning; you turn them on at your own risk. [More](#can-i-use-xihq-on-another-server).
- **No searches of its own.** XI:HQ makes no server queries there. The Auction House window browses through the
  game's own auction menu, one request per pick, as the game's keys make them, anywhere in a zone with an
  auction house.
- **Paced as retail add-ons are:** Auto-stack at most every 2 seconds (as Windower's Treasury), repeated
  synthesis 17 seconds apart at least (as Windower's Craft).
- **Retail's data:** spell durations and monster levels (from XIUI and MobDB), and the spells and job
  abilities that open skillchains (from chains).
- **XI: Forever Offline only:** the jump, and the Reputation tab's fame.

Any third-party tool on the live game is against Square Enix's terms of service. You use XI:HQ there at your
own risk.

**Want XIUI back?** XI:HQ asks before it turns XIUI off. `/addon load xiui` loads it again, and
`/xihq others` asks again. To keep both, turn off XIUI's party list, target bar and hotbars, or XI:HQ's
(`/xihq ui off`): [UI add-ons](#what-if-im-using-xiui-minimap-or-other-ui-add-ons).

## Can I use XI:HQ on another server?

It was built and tested on XI: Forever Offline first. On another server it loads, but two things start off:

- **Movement mode**: A / D turn, Q / E strafe, S backs up.
- **Camera mode**: mouselook, camera height, XI:HQ's lock-on.

You get the game's own keys, camera and lock-on until you turn them on. XI:HQ asks the first time it's on
there; later, use *Movement mode* (Settings, Keys & Mouse > Keybinds), *Camera mode* (Settings, Keys & Mouse > Camera) or
`/xihq controls`. Turning one on shows a warning first: the server may not allow these controls, and
using them could lead to action against your account. You use them at your own risk. The answer is kept
per character.

The **jump** never works there: it only works on XI: Forever Offline worlds.

More: [Camera and jump](camera-and-jump.md#on-other-servers).

## Which rules does XI:HQ use on another server?

Skillchain windows, resting and regen ticks, and a few other timings can differ between servers. XI:HQ keeps
a set of rules for each one, and picks them from the address the game was started with:

- your own world or a co-op visit: XI: Forever Offline's,
- another private server: LandSandBoat's defaults,
- the live game: retail's.

To pick other rules (75 era, HorizonXI, ...), open Settings, then **Server**, or type `/xihq server`.

While you play, XI:HQ also measures your casts, the ticks and the skillchains you make, and uses what it
measured once it has enough. `/xihq server reset` forgets it.

More, and how to write rules for your server: [Playing on another server](servers.md).

## How do I get the XIV look?

You need XIV installed on the same PC. The first time XI:HQ loads, it looks for XIV and offers
**Import XIV look**, with a theme to start with. Press it, and you're done. Chose **Not now**? Then:

1. `/xihq`, **HUD & Windows > XIV Look**.
2. Press **Import from XIV**. It runs in the background; the look changes when it's done.

The importer finds XIV by itself. If it can't, type the folder XIV is installed in under **XIV folder**
and press the button again.

On Linux and the Steam Deck it looks in your home folder:

| Install | Where it looks |
| --- | --- |
| XIVLauncher.Core | The game path in `~/.xlcore/launcher.ini`, then `~/.xlcore/ffxiv` |
| Steam | `~/.steam/steam`, `~/.steam/root`, `~/.local/share/Steam`, `~/.steam/debian-installation`, and their libraries |
| Steam (Flatpak) | `~/.var/app/com.valvesoftware.Steam/.local/share/Steam`, `~/.var/app/com.valvesoftware.Steam/data/Steam` |
| Steam (Snap) | `~/snap/steam/common/.local/share/Steam` |
| Lutris | The prefixes in `~/Games` and `~/.local/share/lutris/prefixes` |
| Wine | `$WINEPREFIX`, `~/.wine`, and the prefixes in `~/.local/share/wineprefixes` |

On Linux, **XIV folder** takes a Linux path too.

More: [The XIV look](xiv-look.md), [Linux](linux.md#the-xiv-look-on-linux).

## Does XI:HQ include any XIV files?

No. XI:HQ's source and its release zips hold no XIV art, fonts or other files. The importer copies them
from **your own** XIV install into `Ashita\config\addons\xihq\xiv`, where only your copy of XI:HQ reads
them. Without the import, XI:HQ draws its own look.

## How do I get the normal XI interface back?

Press **Ctrl+Shift+X**, or type `/xihq off`. That's classic mode: the game's own menus, HUD, camera,
chat log and controls, as without XI:HQ. Ctrl+Shift+X again, or `/xihq on`, brings XI:HQ back as it was.

- The key works in the game's menus and events too.
- Classic mode is kept per character, across reloads.
- To turn off just one part instead: `/xihq ui off` (windows and HUD), `/xihq chat off`, or
  `/xihq camera off`.

## What if the game froze or went black when XI:HQ loaded?

XI:HQ keeps track of how far each load gets. If a load freezes or crashes the game, the next load starts in
**safe mode**: XI:HQ loads but runs nothing, and says where the last load stopped. You can also hold
**Shift** while it loads, or type `/xihq safe on` for the next load.

- `/xihq safe off`, then `/addon reload xihq`, to load it normally again.
- `/xihq patches off` keeps XI:HQ running without changing the game's code. If that load works, the
  cause is one of those changes.
- Play in windowed or borderless mode until it's fixed. A hang in exclusive fullscreen can leave a black
  screen.
- Please report it, with `Ashita\logs\xihq.log` and the newest log from `Ashita\logs`.

## What if I'm using XIUI, Minimap or other UI add-ons?

Some add-ons draw what XI:HQ draws or use the same keys: XIUI, HXUI, ConsolidatedUI, tparty, distance,
tHotBar, tCrossBar, the Minimap plugin and minimapmon. cleancs hides XI:HQ's dialogue box in events (XI:HQ
hides its own windows there). XICamera sets the camera's distance, so XI:HQ's zoom stops at its limit. Balloon draws a second dialogue box
over XI:HQ's (asked about only while XI:HQ's dialogue box is on). When XI:HQ loads beside one, it asks:

- **Turn them off** or **Keep them**.
- **Always turn them off when XIHQ loads**, for a startup script that loads them every time.
- **Don't ask again**.

**Turn them off** unloads the add-ons one at a time, a second or two apart. XI:HQ never unloads a
plugin (Minimap): to turn it off, take `/load minimap` out of `Ashita\scripts\default.txt`.

What XI:HQ turns off stays off, in classic mode and after XI:HQ unloads, until you load it again by hand
(`/addon load xiui`). `/xihq others` lists them and asks again.

## Can I bring my XIUI hotbars over?

Yes: every job pair's bars, with their macros and icons. XI:HQ offers it once, the first time a character
with XIUI hotbars loads. Later: **Settings > Hotbars > Hotbars > From XIUI**, or `/xihq import xiui`. Where you
already have hotbars, it asks **Merge**, **Replace** or **Skip**. XIUI's crossbar comes over to the
[cross hotbar](controller.md#cross-hotbar); pet palettes don't. See
[Bring over your XIUI hotbars](hotbars.md#bring-over-your-xiui-hotbars).

## Does XI:HQ lot or pass for me?

No. **Lot**, **Pass**, **Lot All** and **Pass All** in the [Treasure Pool](windows.md#treasure-pool)
send only when you click them. There's no automatic lotting.

## Can I change the keys?

Yes, every one. `/xihq`, **Keys & Mouse > Keybinds** (or Esc, then **Keybinds**):

1. Click a control's key, then press the new one. Ctrl, Alt and Shift combinations work.
2. **Esc** keeps the old key; **Backspace** or **Delete** clears it.

**Start from** puts every key back on a layout: **The game's keys** (A / D turn to run that way) or
**A / D turn, Q / E strafe**. The list shows the move or turn pair your layout uses; **Show every
control** shows the other pair too.

More: [Key binds](keybinds.md).

## Can I use a controller?

Yes. Press any pad button and XI:HQ turns controller mode on: targeting, fighting, an XIV-style cross
hotbar on L2 and R2, a Main Menu on Start, and the D-pad through every window. XInput and DirectInput pads
both work. Text fields still need a keyboard. `/xihq pad off` gives the pad back to the game. See
[Controller](controller.md).

## How do I jump?

Press **Space**. It works standing and running, and lands where the game's own fall would put you: on
rocks, boxes, slopes, or the ground below a ledge.

It only works on XI: Forever Offline worlds (your own, or a co-op visit the launcher set up). Elsewhere,
Space says once that the jump is off.

More: [Camera and jump](camera-and-jump.md#jump).

## Does it work on Linux and the Steam Deck?

It's made to run under Wine and Proton, and the release zip is the same on every system. But it **hasn't
been played on Linux yet**: the mouse, keys and jump are the parts most likely to differ. Reports welcome.

- Fonts: install Noto Sans for the closest look.
- Mouselook needs Wine to move the pointer: if the view stops turning on Wayland, try an X11 session or
  the game fullscreen.

More: [Linux and the Steam Deck](linux.md).

## What happens to my settings if I used xifui?

XI:HQ was called xifui before this beta. On its first load XI:HQ copies your settings from
`Ashita\config\addons\xifui`; the old folder is left as it was. Remove the old `Ashita\addons\xifui`
folder so only XI:HQ loads.

## How do I update XI:HQ?

Type `/xihq update` in game. XI:HQ downloads the newest release from GitHub, checks its checksum,
installs it and reloads itself. Your settings in `Ashita\config\addons\xihq` aren't touched.

- XI:HQ checks once a day and says when there's a new version. To turn that off, use `/xihq update daily off`.
- Changed your mind? `/xihq update rollback` puts back the version you had. It also works in safe mode.
- The download and unpacking are done by `tools\xihq-xivimport.exe`, in the background, so the game
  keeps going. It works under Wine and Proton too.
- Downloads and backups are kept in `Ashita\addons\xihq-update`. You can delete that folder, but the
  rollback goes with it.
- Updating from 0.9.0: that version has no updater, so install the new zip by hand once.

## Can I look things up on a wiki in game?

Yes: `/wiki <words>`, for example `/wiki kraken club`. The page opens in your web browser.

Right-click an item, an action, or a monster or NPC on the target bar and pick **Wiki** to open its page.
The Journal and the Duty Tracker have a globe button for quests and missions.

- The Classic FFXI wiki is the default. Pick BG Wiki, FFXIclopedia, the HorizonXI wiki or your own in
  Configuration, Wiki, or with `/xihq wiki site <name>`.
- The Classic FFXI wiki stops at Treasures of Aht Urhgan. For a page it doesn't have, XI:HQ opens BG Wiki's
  page of that name. If neither has one, you get the wiki's search.
- Under Wine and Proton, pages open in the browser your Linux desktop uses.

## Where do I report the old XI interface showing?

XI:HQ aims to replace XI's interface completely, so any of the game's own windows, menus or HUD pieces
showing while XI:HQ is on is a bug. Please report it on the [issue tracker](https://github.com/NaturalGhast/xihq/issues) with the
**Old XI UI showing** template:

- what you were doing,
- the zone,
- a screenshot, if you can.

Known already: **Gardening**, **Layout** and **Remodel** in the Mog House still open the game's own
screens.

## Where do I report bugs?

On the [issue tracker](https://github.com/NaturalGhast/xihq/issues), with the **Bug report** template (or **Old XI UI showing** for any of
XI's own interface on screen).

Each load's steps are always in `Ashita\logs\xihq.log`. For more, `/xihq debug` starts logging to `Ashita\logs\xihq-debug.log`; do what goes
wrong, then `/xihq debug` again to stop. Read the log before you send it: it can hold names and lines
of dialogue and chat.
