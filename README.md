# XI:HQ

**A XIV-style interface for XI: an Ashita v4 add-on that runs on the live game (retail) and private servers.**

<!-- web-only -->
[![Support on Ko-fi](https://img.shields.io/badge/Ko--fi-Support-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/naturalghast)
<!-- /web-only -->

<p align="center">
  <img src="https://github.com/user-attachments/assets/6310e4e0-6cfd-4583-b1c1-f64255ec0b4c" alt="XI:HQ in Southern San d'Oria: the Character and Inventory windows, two hotbars, the chat window, the minimap and the Main Menu" width="100%">
</p>

**Status: beta test (0.9.4.1).** Expect rough edges. If something misbehaves, **Ctrl+Shift+X** gives
you the game's own interface back at once. Please report bugs on the [issue tracker](https://github.com/NaturalGhast/xihq/issues)
(**Bug report** template), with a `/xihq debug` log if you can: see [Troubleshooting](#troubleshooting). Questions: [FAQ](docs/faq.md).

**More than twenty years on, Vana'diel gets a new interface.** The goal is a full replacement of XI's:
its menus, HUD, chat log, camera and controls give way to ones inspired by XIV, with windows you open
with a key and drag anywhere, hotbars, a tabbed chat window, an NPC talk box, and a HUD you lay out
yourself. One shortcut, **Ctrl+Shift+X**, puts the game's own interface back at any time.

**New controls:**
- **WASD movement**, with A / D turn and Q / E strafe as a preset.
- **Mouselook**: hold the right button to steer the camera and your character; drag the left to look
  around. The arrow keys turn and tilt the camera.
- **Lock-on** (H) that stays on when you change target, with A / D strafing round it.
- **Jump** with **Space**, and your feet leave Vana'diel's ground at last: up onto rocks and crates,
  down off ledges. XI: Forever Offline only.
- **Every key rebindable**, with Ctrl, Alt and Shift, from two presets.
- **Click targeting**: click to target, right-click to talk, attack or open.

<p align="center">
  <img src="https://github.com/user-attachments/assets/294cffcb-ea0e-417c-8ec4-0c9632ae33e7" alt="Running across North Gustaberg and jumping up onto the rocks, the camera steered with the mouse" width="100%"><br>
  <sub>Space to jump, the right mouse button to steer. North Gustaberg.</sub>
</p>

### Help test

The aim is that none of XI's own windows, menus or HUD pieces show while XI:HQ is on. If you see one,
please report it on the [issue tracker](https://github.com/NaturalGhast/xihq/issues) with the **Old XI UI showing** template: what you
were doing, the zone, and a screenshot if you can.

It runs as a plain Ashita add-on on the live game (retail) and other private servers. It was built and tested
first on [XI: Forever Offline](#requirements), an offline XI world on your own PC; a few extras (the jump, the
Reputation tab's fame) work there only.

XI:HQ is an unofficial, non-commercial fan project. It contains no game files; the optional look import
reads them from your own XIV installation. FINAL FANTASY is a registered trademark of Square Enix Holdings
Co., Ltd. XI:HQ is not affiliated with or endorsed by Square Enix.

## Highlights

- **The whole interface, replaced**: the aim is that every window, menu and gauge between you and
  Vana'diel is XI:HQ's. Spot one of XI's own? [Help test](#help-test)
- **Controls**: circle a Goblin under lock-on, or swing Ronfaure round you with the mouse. WASD
  movement, mouselook with right-button steering, lock-on, a jump on Space (XI: Forever Offline), and
  every key rebindable from two presets. [Camera and jump](docs/camera-and-jump.md), [Key binds](docs/keybinds.md)
- **Controller**: play with a gamepad, no keyboard or mouse needed. An XIV-style **cross hotbar** on L2 and
  R2 with eight sets per job, a Main Menu on Start, and the D-pad through every window. It turns on at
  your first button press. [More](docs/controller.md)
- **XIV-style windows** for Character, Inventory, Armoury Chest, Actions & Traits, Journal, Map,
  Currency, Gear Set, Synthesis, Party Members, Search, Bazaar, Trade, Shop and the Auction House,
  opened by key or from XIV's seven **Main Menu** buttons at the bottom right, plus a System menu on Esc.
  Pick a quest or mission in the Journal for its details. [More](docs/windows.md)

<p align="center">
  <img src="https://github.com/user-attachments/assets/e085068e-4efd-401b-867a-3e50a0734b6c" alt="The Journal's Quests page: quests by area on the left, the picked quest's client and summary on the right" width="100%"><br>
  <sub>The Journal: pick a quest or mission for its details.</sub>
</p>

- **Duty List** on the HUD, under the minimap: your current mission and the quests under way in one area,
  each with what to do next from the game's own log. Arrows switch the storyline and the area; click an
  entry to open it in the Journal, or the globe for its wiki page in your browser. [More](docs/windows.md#the-duty-list)
- **Loot**: a **Treasure Pool** opens when something drops, with each item's time left, the best lot and
  who holds it, Lot, Pass, **Lot All** and **Pass All**. A Treasure Casket gets a number box with every
  combination as a button, the ones its hints rule out in red. [More](docs/windows.md#treasure-pool)
- **The Mog House Moogle** in XI:HQ's windows: **Storage** and the **Mog Safe** with drag and drop,
  **Change Jobs** with each job's level, the **Delivery Box** (Receive and Send), and the **Remodel**,
  **Gardening** and **Layout** menus. [More](docs/windows.md#the-moogle)
- **Inventory**: a grid or a list with sortable columns and the Auction House's filters; sort by type,
  name, level, stack or newest; **Sort** merges part stacks, and **Auto-stack** does it for you. **Move to**
  sends an item to another bag. The **Auction House** filters gear by level, job and race and sorts by
  any column. [More](docs/windows.md#windows-on-keys)

<p align="center">
  <img src="https://github.com/user-attachments/assets/93b7dfe6-8769-4483-bead-a8b563aced1f" alt="The Mog House Moogle in XI:HQ's windows: Storage and the Mog Safe beside the Inventory, and the Delivery Box with an item to take" width="100%"><br>
  <sub>Storage and the Mog Safe (left), the Delivery Box (right).</sub>
</p>

- **Hotbars**: ten bars of twelve, pages, a set for each job and support job, a lock, recast sweeps, and
  skillchain and magic burst highlights. **Items**, **gear** and **gear sets** go on them too: items show
  their count, and gear equips (a Warp Ring equips, then is used). A spell or ability turns red while
  your target is out of its reach. [More](docs/hotbars.md)
- **Coming from XIUI?** XI:HQ brings your XIUI hotbars over: every job pair's bars and its crossbar, with
  their macros and icons. It offers once on first load; later, **Settings > Hotbars > From XIUI** or `/xihq import xiui`.
  [More](docs/hotbars.md#bring-over-your-xiui-hotbars)

<p align="center">
  <img src="https://github.com/user-attachments/assets/520c848d-4886-4fc8-902d-90186cae2951" alt="A fight in East Ronfaure: a Paralyze cast bar, the Wild Rabbit's target bar, two hotbars and the Battle chat tab" width="100%"><br>
  <sub>In a fight: the cast bar, the target bar and the hotbars.</sub>
</p>

- **Skillchains and magic bursts**: open on a Quadav with Liquefaction, and Impaction on your bar pulses
  in Fusion's colour, ready to close the chain. XI:HQ follows the skillchain on your target from every
  weapon skill and pet move that lands on it (Blood Pacts, Ready moves, automaton weapon skills), a party
  member's too, so a summoner chains with their avatar either way. The weapon skill or pact that would
  close it glows in the colour of what it makes, and once a skillchain is made, the nukes and enfeebles
  that would burst it light up by element. The timing is the server's own: a 3 s wait before the next step
  counts, a 10 s window that shortens by a second each step, level 1 up to Light II and Darkness II.
  Macros can join in (*In a skillchain*), and it can be turned off on the Hotbars page. [More](docs/hotbars.md#whats-on-a-hotbar)

<p align="center">
  <img src="https://github.com/user-attachments/assets/10d01afc-2951-4e16-b141-f99a9cc5f733" alt="Fusion made on a Forest Hare: Banish and Banish II on the hotbar light up to burst it, while the Cures stay dark" width="100%"><br>
  <sub>A skillchain made, and the spells that would burst it.</sub>
</p>

<p align="center">
  <img src="https://github.com/user-attachments/assets/aa65e64d-a1c7-4f1c-9a3b-a55e28fca6d8" alt="A hotbar during a fight: Full Swing opens a chain, Rock Crusher glows to close it in Fusion, then Banish and Banish II light up to burst it" width="660"><br>
  <sub>Open, close, burst: the hotbar follows the chain.</sub>
</p>

- **Pet bars**: a hotbar that follows your avatar, beast, automaton or wyvern, with a layout for each
  pet, hidden while no pet is out, and your pet's commands as buttons above it.
  [More](docs/hotbars.md#pet-bars)
- **Macros that think**: `/call` another macro with arguments, `/if` your pet, buffs, MP, TP, distance or
  an open skillchain, `/first` of a list that can go, `/gear` for a set, and your pet's moves by name or
  place. The editor marks problems by line and shows what a press would send. Folders, tooltips, costs,
  cooldowns and a job per macro, as before. [More](docs/hotbars.md#macros)
- **Gear sets** on the game's own equip sets, with glamour links. `/equipset` still works.
  [More](docs/gear-sets.md)
- **Mouselook camera** with wall collision and lock-on. [More](docs/camera-and-jump.md)
- **Jump** on Space: leap onto a rock or a crate, or off a ledge to the ground below, and land where
  the game's own fall puts you. XI: Forever Offline worlds only. [More](docs/camera-and-jump.md#jump)
- **Key binds** for everything, with Ctrl, Alt and Shift. [More](docs/keybinds.md)
- **Click and Tab targeting**, right-click to talk, attack or open a player's menu, F1 to F6 for your
  party. **Tab filters** pick what Tab and Ctrl+Tab go through. **Target markers**: an arrow over your
  target and a ring round it, drawn in the game's scene so walls and people in front hide them. Both, and
  what a click can land on, are sized from each model's bones, tails and wings included. **Enter** opens
  chat or confirms a menu; with **Use Confirm keybind** on, it acts on your target. [More](docs/windows.md#targeting)
- **Names over heads**: hide your own, always or in cutscenes, and everyone else's in cutscenes.
  [More](docs/settings.md#party--targeting)
- **Zone changes**: the HUD fades out and back, and the zone's name shows while it loads.
  [More](docs/windows.md#zone-changes)
- **A tabbed chat window** with channels you pick, copy and paste, and XIV's scrollbar. The game's own
  symbols and Japanese text show properly, in chat and in item names. [More](docs/chat.md)
- **NPC dialogue** in a talk box, clickable choices, and speech balloons over heads.
  [More](docs/npc-dialogue.md)
- **HUD Layout**: drag and size every part of the HUD, keep four layouts, sharp from 1080p to 4K.
  [More](docs/hud-layout.md)
- **HP / MP / TP** with your next Regen, Refresh and Regain tick sweeping along each bar and a ring for
  resting, a **cast bar** that names the spell, item or ranged attack, and an **EXP line** with your
  support job. [More](docs/windows.md#on-screen)
- **Party list** with HP, MP and TP gauges and everyone's status effects, what each member is casting,
  and pets under their owners (yours with its ability timers). Hidden while you're alone, unless your pet
  is out. The game's own party window never shows. [More](docs/party-list.md)
- **Prompts in XI:HQ's style**: a party invite asks **Accept** or **Decline**, and so does a Raise,
  naming who cast it. [More](docs/party-list.md#more-party-tools)
- **The XIV look**, optional: import XIV's own textures and fonts from your own XIV install. XI:HQ offers
  it the first time it loads. [More](docs/xiv-look.md)
- **Updates in game**: `/xihq update` downloads, checks and installs the newest release, and
  `/xihq update rollback` takes it back. [More](docs/faq.md#how-do-i-update-xihq)
- **Rules per server**: skillchain windows, ticks and the level cap follow the server you play on.
  [More](docs/servers.md)
- **Linux and Steam Deck** under Wine or Proton. [More](docs/linux.md)

## Requirements

- **XI with [Ashita v4](https://www.ashitaxi.com/)** 4.3 or newer, on Windows, or on Linux under Wine or
  Proton (not tried yet: [Linux](docs/linux.md)).
- **The live game (retail):** XI:HQ runs as a plain Ashita add-on, with retail's rules and data, and keeps
  to what common retail add-ons do: no searches or server queries of its own, and Auto-stack and repeated
  synthesis paced as Windower's Treasury and Craft pace them. The Auction House window browses through the
  game's own auction menu. Movement mode and camera mode start off, as on other servers. Third-party tools
  are against Square Enix's terms of service: you use XI:HQ there at your own risk.
  [More](docs/faq.md#can-i-use-xihq-on-the-live-game-retail).
- **XI: Forever Offline:** where XI:HQ was built and tested first. Its extras: the jump only works on its
  worlds, and the Character window's Reputation tab asks its server for your fame.
- **Other servers:** movement mode (A / D turn, Q / E strafe) and camera mode (mouselook) start off.
  You can turn them on, but the server may not allow them and could act against your account. You use
  them at your own risk; XI:HQ and its author accept no liability.
  [More](docs/camera-and-jump.md#on-other-servers). Timings follow the server: [Servers](docs/servers.md).
- **Keyboard and mouse**, or a gamepad: XInput (Xbox and most PC pads) or DirectInput (PlayStation,
  Switch Pro and others). [Controller](docs/controller.md)
- Optional:
  - **XIV** installed on the same PC, for [the XIV look](docs/xiv-look.md).
  - **[Rust](https://rustup.rs)**, only when installing from source, to build the XIV importer.
  - The **Craftzilla** add-on, for the Synthesis window's recipes.

## Install

### From a release (Windows; Linux and Steam Deck untried)

1. Download the latest release, `xihq-0.9.4.1.zip`, from the [Releases page](https://github.com/NaturalGhast/xihq/releases).
2. Unzip it. Put its `xihq` folder in Ashita's `addons` folder, replacing any older one:
   `Ashita\addons\xihq`. On Linux, that's inside your Wine or Proton prefix.
3. In game: `/addon load xihq`. Load it after other add-ons that change or filter chat.

The zip holds the XIV importer, ready to run, so **Import from XIV** works straight away. Nothing else
needs installing.

To load XI:HQ every time, add `/addon load xihq` to your Ashita startup script. To update, type
`/xihq update` in game. From 0.9.0, which has no updater, replace the `xihq` folder with the new one,
then `/addon reload xihq`. Your settings live in `Ashita\config\addons\xihq` and are kept.

**Coming from xifui?** XI:HQ was called xifui before this beta. On its first load XI:HQ copies your
settings from `Ashita\config\addons\xifui` (each character's hotbars, macros, gear sets and layouts, the
imported look, your themes); the old folder is left as it was. Remove the old `Ashita\addons\xifui`
folder so only XI:HQ loads. `/xifui` still works as a command through the beta.

### From source

For the latest changes, or to work on XI:HQ. Clone `https://github.com/NaturalGhast/xihq.git`, then:

- **Windows**, in PowerShell from its folder:

  ```powershell
  tools\install.ps1 -AshitaDir 'C:\path\to\Ashita'
  ```

  This copies the add-on to `Ashita\addons\xihq` and, with [Rust](https://rustup.rs) installed,
  builds the XIV importer. Without `-AshitaDir`, it looks for Ashita where the XI: Forever Offline
  launcher keeps it. The DLL that draws the target ring in the game's scene isn't in the source: build it
  first with `tools\scene\build.bat` (Visual Studio Build Tools, C++), or the ring is drawn over the screen.
- **Linux**:

  ```sh
  tools/install.sh /path/to/Ashita
  ```

  Give it the Linux path of the Ashita folder inside your Wine or Proton prefix. It copies an importer
  you've already built; see [Linux](docs/linux.md).

Then in game: `/addon load xihq`. Fonts and mouselook under Wine: see [Linux](docs/linux.md).

### Using another UI add-on too?

Some add-ons draw what XI:HQ draws, or use the same keys: XIUI, the Minimap plugin, tparty, distance
and a few more. When XI:HQ loads beside one, it asks: **Turn them off** (for now), **Keep them**, or tick
**Always turn them off when XIHQ loads** (the XI: Forever Offline startup script loads them on every
launch) or **Don't ask again**. XI:HQ never unloads a plugin: to turn Minimap off, take `/load minimap`
out of `Ashita\scripts\default.txt`. What XI:HQ turns off stays off, in classic mode (Ctrl+Shift+X) and after
unloading XI:HQ too, until you load it by hand (`/addon load xiui`). `/xihq others` lists
them and asks again. To keep XIUI instead, turn off its party list,
target bar and hotbars, or XI:HQ's (`/xihq ui off`).

Switching from XIUI? XI:HQ offers to bring its hotbars over on the first load:
[Bring over your XIUI hotbars](docs/hotbars.md#bring-over-your-xiui-hotbars).

## The XIV look (optional)

XI:HQ draws its windows itself, in XIV's colours and layout. If you have XIV installed, it can
import XIV's own interface textures and typefaces from **your copy**, for the full look:

XI:HQ offers it the first time it loads, when it finds XIV. Or later: `/xihq`, **HUD & Windows > XIV Look**,
**Import from XIV**.

It's an import because XIV's art and fonts aren't XI:HQ's to give away. **XI:HQ never ships any of
them**, in its source or its releases. The importer copies them from your own XIV install into your
Ashita settings folder, where only your copy of XI:HQ reads them. Two switches turn the imported look
and typefaces on and off, each on its own.

<p align="center">
  <img src="https://github.com/user-attachments/assets/e1d6ba89-d313-47b6-8c93-65dd1b2b99cd" alt="The same scene as the top image with the XIV look on: XIV's window art and typefaces on the Character and Inventory windows and the HUD" width="100%"><br>
  <sub>Optional: the XIV look, imported from your own XIV install.</sub>
</p>

Themes, finding XIV, running it by hand: [The XIV look](docs/xiv-look.md).

## Quick start

### Keys

| Key | Does |
| --- | --- |
| W A S D, Space | Move, jump |
| Num Lock | Auto-run |
| X | Heal (rest, again to stand) |
| Right mouse (hold) | Turn the camera and your character |
| Left mouse (drag) | Look around |
| Both buttons | Run forward |
| Arrow keys | Turn and tilt the camera |
| Click / right-click | Target / act on (talk, attack, open, a player's menu) |
| Tab, Shift+Tab | Next / previous enemy |
| Ctrl+Tab, Ctrl+Shift+Tab | Next / previous of anything targetable |
| H | Lock on / off |
| F1, F2 to F6 | Target yourself, your party |
| 1 to 0 | Hotbar 1 |
| Shift+1 to 0 | Hotbar 2 |
| Ctrl+1 to 0 | Hotbar 3 |
| C, I, N, P, M, J | Character, Inventory, Synthesis, Actions & Traits, Map, Journal |
| Esc or - | System menu (Esc closes windows and drops your target first) |
| Enter or / | Type in chat (Enter confirms an open menu instead) |
| PrintScreen | Screenshot, with XI:HQ in it (saved in `Ashita\screenshots`) |
| Ctrl+Z | Hide all of XI:HQ for a clean view, and show it again |
| **Ctrl+Shift+X** | **All of XI:HQ off and on (classic mode)** |

Every key can be changed: [Key binds](docs/keybinds.md).

### Commands

| Command | Does |
| --- | --- |
| `/xihq` | Settings |
| `/xihq help` | Lists every command |
| `/xihq guide` | The XIHQ Help Guide: these docs in game (also in the System menu) |
| `/wiki <words>` | Opens that page on an XI wiki in your browser ([more](docs/commands.md#wiki)) |
| `/xihq off` / `on` | Classic mode: the game's own interface and controls, and back |
| `/xihq hudlayout` | Move and size the HUD |
| `/xihq ui off`, `chat off`, `camera off` | Turn off one part: the windows, the chat window, mouselook |
| `/xihq keys wow` | A/D turn, Q/E strafe (`/xihq keys game`: the game's keys) |
| `/xihq others` | Other add-ons that clash with XI:HQ (XIUI, Minimap, ...): which are loaded, and the prompt |
| `/xihq import xiui` | Bring your XIUI hotbars over |

All of them: [Commands](docs/commands.md).

### Classic mode: Ctrl+Shift+X

**Ctrl+Shift+X** (or `/xihq off`) turns all of XI:HQ off at once: the game's own menus, HUD, camera,
chat log and controls, exactly as without XI:HQ. Space, Tab, the F-keys and the movement keys do what
the game does with them, and the mouse is the game's. Other UI add-ons XI:HQ turned off, such as XIUI,
stay off. It stays off across reloads until Ctrl+Shift+X again (or `/xihq on`) puts back
what was on.

The key works even in the game's menus and events, so you can always get back.

### Settings

`/xihq` opens **XIHQ Configuration**: categories on the left, each with its pages, a search over every
setting, and **Reset this page**.

| Category | Pages |
| --- | --- |
| General | XIHQ (windows on or off, Esc and `-`), Server, Add-ons |
| HUD & Windows | Size, XIV Look, On Screen, Bags, Shops & Trade, Zone Changes |
| Hotbars | Hotbars, Per Job, Pet Bars |
| Keys & Mouse | Keybinds, Mouse & Cursor, Camera, Camera Feel |
| Controller | Controller (the cross hotbar, input mode, the stick), Gamepad Buttons |
| Chat | Chat Window, Text, Colours, Tabs, NPC Dialogue |
| Party & Targeting | Targeting (and target markers), Party List, Names |
| Quests & Duty List | Duty List |
| Wiki & Help | Wiki, XIHQ Help Guide |
| Updates, Advanced | Updates; the game-code patches and the debug log |

[More](docs/settings.md)

The game's own settings are in **Native XI Configuration** (Esc, then Native XI Configuration).

<!-- screenshot: XIHQ Configuration, the category list with Keys & Mouse open -->

## Feature tour

| Guide | Covers |
| --- | --- |
| [FAQ](docs/faq.md) | Other servers, the XIV look, classic mode, a freeze on load, other UI add-ons, keys, jump, Linux, updating, reporting bugs |
| [Windows, menus and the HUD](docs/windows.md) | Every window, the Main Menu, the System menu, the HUD, the Journal, the Duty List, the Treasure Pool, the Mog House Moogle, targeting and markers, zone changes |
| [Mouselook camera and jump](docs/camera-and-jump.md) | The camera, its settings, the jump |
| [Key binds](docs/keybinds.md) | Default keys, changing them, Ctrl / Alt / Shift binds |
| [Controller](docs/controller.md) | Gamepad play, its buttons, the cross hotbar, the Main Menu, windows on the pad |
| [Hotbars and macros](docs/hotbars.md) | Pages, job locking, edit mode and the lock, items, gear and gear sets, pet bars, skillchain highlights, macros, their lines and their editor, XIUI hotbars brought over |
| [Your own action icons](docs/icons.md) | Pictures for spells, abilities and macros, the icons folder, importing |
| [Gear sets](docs/gear-sets.md) | Saving sets, glamour links, `/equipset` |
| [The chat window and tabs](docs/chat.md) | Tabs, channels, typing, copy and paste |
| [NPC dialogue and choices](docs/npc-dialogue.md) | The talk box, choices, speech balloons, BattleTalk |
| [Trading, shops and the auction house](docs/trading-shops-auction.md) | NPC and player trades, shops, bazaars, the auction house |
| [HUD Layout and scaling](docs/hud-layout.md) | Moving and sizing the HUD, layouts, base and default size |
| [The party list](docs/party-list.md) | Gauges, status effects, casts, pets, party actions, invites |
| [The XIV look](docs/xiv-look.md) | The import, themes, typefaces |
| [Linux and the Steam Deck](docs/linux.md) | Install, fonts, the importer and mouselook under Wine |
| [Playing on another server](docs/servers.md) | The rules per server, what's learned in play, profile files |

## Troubleshooting

See also the [FAQ](docs/faq.md).

- **The game froze or went black as XI:HQ loaded:** the next load starts in safe mode and says where the
  last one stopped. See the [FAQ](docs/faq.md#what-if-the-game-froze-or-went-black-when-xihq-loaded).
- **You see XI's own window, menu or HUD piece while XI:HQ is on:** that's a bug. Report it with what you
  were doing, the zone, and a screenshot if you can ([Help test](#help-test)).
- **Something's wrong and you need the game back:** press **Ctrl+Shift+X** (or `/xihq off`). Everything
  of XI:HQ's goes, controls included. Press it again to come back.
- **Only one part misbehaves:** turn just that off. `/xihq ui off` (windows and HUD), `/xihq chat off`
  (chat), `/xihq camera off` (mouselook), or **Use these keys** off on the Keybind page (key remapping).
- **Logs for a bug report:** `/xihq debug` turns on logging to `Ashita\logs\xihq-debug.log`. Do what
  goes wrong, then `/xihq debug` again to stop. Debug stays on across a reload until you stop it. Attach the log to a
  **Bug report** on the [issue tracker](https://github.com/NaturalGhast/xihq/issues). Read it first: it can hold names and lines of
  dialogue and chat.
- **A HUD element is missing:** `/xihq hudcheck` says what each one did last frame.
- **A status effect is missing:** `/xihq statuscheck`.
- **A key or mouse button seems stuck:** `/xihq inputstate` reports what the game thinks is held.
- **The jump says it's off:** it only works on XI: Forever Offline worlds. See
  [Camera and jump](docs/camera-and-jump.md#where-the-jump-works).
- **Import from XIV says the importer is missing:** install from a release zip, which has it. See
  [The XIV look](docs/xiv-look.md#if-the-button-says-the-importer-is-missing).
- **Windows show in a plain font on Linux:** install Noto Sans. See [Linux](docs/linux.md#fonts).

## Not yet

- Built and tested on XI: Forever Offline with XIris, the D3D12 renderer. The live game with the standard
  DirectX 8 client loads and runs it. Other private servers are untested: see
  [Playing on another server](docs/servers.md).
- Linux and the Steam Deck aren't tried yet: see [Linux](docs/linux.md).
- Controllers: text fields need a keyboard, and dragging needs a mouse. See
  [Controller](docs/controller.md#limits).
- Some NPC choices XI:HQ can't read for certain still use the game's own menu: see
  [NPC dialogue](docs/npc-dialogue.md#limits).
- In the Mog House, placing furniture and the item lists for furniture, seeds and feed are still the game's
  own.
- Tab's line of sight and balloons behind walls need the server's collision meshes (`server\ximeshes`, in
  XI: Forever Offline's kit). Without them, Tab can pick someone behind a wall, and balloons show through walls.

<!-- web-only -->
## Support

XI:HQ is free and always will be. If it's made your time in Vana'diel better and you'd like to support its
development, you can buy me a coffee on [Ko-fi](https://ko-fi.com/naturalghast).
<!-- /web-only -->

## Credits

Where XI:HQ copies code, data or byte patterns, the licence is named and its text is in
[THIRD-PARTY-NOTICES.md](addon/xihq/THIRD-PARTY-NOTICES.md). "Inspired by" means an idea or behaviour, no code.

- **Ashita** (atom0s and the Ashita Development Team, GPL-3.0-or-later, as XI:HQ): ahgo's way of opening the
  auction house away from a counter (its distance-check patch and the counter's open answer); the config
  add-on's signatures (Native XI Configuration); the stepdialog add-on's way of moving dialogue on; and
  atom0s's XiPackets and XiEvents documentation of the game's packets and events.
- **ahpro** (Relli, from facelift): the byte patterns and menu layouts the Auction House window uses on the
  live game to work through the game's own auction menu.
- **XICamera** (Hokuten85, BSD licence): the memory locations for the camera's distance limit and wall push.
- **TargetRing** (Broguypal, BSD 3-Clause licence): how the target's markers are drawn inside the game's scene,
  so walls hide them.
- **XIUI** (tirem, MIT licence): the retail profile's spell durations; the interface-hidden and drawn-player
  signatures (credited there to Velyn); the status message ids. **Bring over your XIUI hotbars** reads XIUI's
  own settings.
- **MobDB** (ThornyFFXI, MIT licence, as XIUI ships it): the retail profile's monster levels.
- **chains** (Ivaar's SkillChains, BSD 3-Clause licence): the spells and job abilities that open
  skillchains, helix timing, aeonic weapon skills, and retail's automaton weapon skills.
- **LandSandBoat** (GPL-3.0 licence): the server data behind the generated tables (weapon skill and pet move
  skillchain properties, which spells a burst helps, which monsters are undead, monster levels and move times,
  spell durations, ability levels and recasts, pet moves, quest names, Home Points, zone lines and regions,
  monster families in the talk box) and the skillchain rules; the fame checkers and fame levels on the
  Reputation page; the navmeshes and collision meshes XI:HQ reads from the server's folder (jump landings,
  Tab's line of sight, balloons and markers behind walls).
- **physis** (redstrate, GPL-3.0 licence): reads XIV's game files for **Import from XIV**. The XIV look is
  copied from your own XIV install; none of XIV ships with XI:HQ. It and the importer's other Rust crates
  are listed in [THIRD-PARTY-NOTICES.md](addon/xihq/THIRD-PARTY-NOTICES.md).
- **Craftzilla**: the Synthesis window's recipes, read from your own Craftzilla add-on when it's installed.
- **Remapster**: sharper maps, used when installed.
- **Windower**'s packet notes. Inspired by its Itemizer, Treasury and Craft add-ons: the pace XI:HQ keeps on
  the live game for Auto-stack and repeated synthesis.
- Inspired by **Balloon**: showing the game's own words in the talk box.
- **BG Wiki, FFXIclopedia, the Classic FFXI wiki and the HorizonXI wiki**: the pages `/wiki` and the wiki
  buttons open.

For working on XI:HQ itself (tests, the preview tool, generated data): [Development](docs/development.md).

## Licence

XI:HQ is free software under the [GNU General Public License](LICENSE), version 3 or (at your option)
any later version: GPL-3.0-or-later, as XI: Forever Offline is. You may share and change it under those
terms. It comes with no warranty.
