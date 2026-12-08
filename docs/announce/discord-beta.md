# Discord post: XI:HQ beta (draft)

> **Post this only after the repo is public.** The releases, issues and FAQ links below go to
> github.com/NaturalGhast/xihq and don't work while it's private.

Five messages, posted in a row. Each is under Discord's 2000-character limit. Copy what's inside each fence.

The three bugs from before the beta (typing after `/`, a stuck mouse cursor, Ctrl+Shift+X) were fixed
in af5249a and the cursor commits after it, so none is listed.

## Message 1

````text
# XI:HQ beta: a full UI and control overhaul for XI
-# For XI: Forever Offline on Ashita v4 · version 0.9.0 · beta

**Vana'diel, with a new interface from top to bottom.** XI:HQ's goal is a full replacement of XI's UI. Menus, HUD, chat log, NPC dialogue, camera and controls are rebuilt as one modern, XIV-style interface that fits together: one look, one set of keys, one settings page. Not one more add-on for one more window. Only Mog House gardening, layout and remodel still use the game's screens.
**Ctrl+Shift+X** (or `/xihq off`) brings the classic interface back at any time.

## Controls, overhauled
Steer with the mouse, circle your target, swing the view wherever you want to look. XI's own camera is slow and stiff by today's standards; XI:HQ's keeps up with your hand.
- **WASD** and auto-run on Num Lock, or the **A/D turn, Q/E strafe** preset (`/xihq keys wow`)
- **Hold right mouse to steer**: the camera turns and your character with it. S backs up facing the camera's way; both buttons run forward
- **Drag left mouse** to look around without turning; let go and the camera eases back behind you
- **Lock-on (H)**: the camera frames you and the target, A/D strafe round it, and the lock follows a new target
- **Camera keys**: the arrows turn and tilt, the wheel zooms out to 30 yalms. Height, sensitivity, invert and tilt limits on the Camera page
- **Collision**: the camera comes in front of walls, follows you through doorways and stays above the ground. It stays yours in battle and NPC talk
- **Rebind anything**, with Ctrl/Alt/Shift, starting from either preset
- **Click** to target; **right-click** to talk, attack, open a door or a player's menu; **Tab** for enemies, **F1–F6** for your party
````

## Message 2

````text
## Jump
For over twenty years, your adventurer has crossed Vana'diel with both feet on the ground. Not anymore. Press **Space** and leap: onto a rock in the Gustaberg hills, up onto a crate, off a ledge and down to the path below. The same world, with room to play in it.
- Standing or running; you land wherever the game's own fall would put you
- The game's `/jump` emote plays with it (`/xihq jump emote off` to skip it)
-# The jump works on XI: Forever Offline worlds only, your own or a co-op visit.

## The interface, rebuilt
- **Every menu, rebuilt** as a window you open with a key and drag anywhere: Character, Inventory, Armoury Chest, Actions & Traits, Journal with quest and mission details, Map, Currency, Gear Set, Synthesis, Party Members, Search, Bazaar, Trade, Shop, the Auction House, Main Menu and System menu
- **Mog House**: the whole Moogle menu, Storage and Mog Safe with drag and drop, the Delivery Box, Change Jobs with levels
- **Hotbars**: 10 bars of 12, pages, a set for each job and support job, recast sweeps, skillchain glows. Drag items and gear on from your inventory
- **Pet hotbars** follow your summoned pet, with a layout for each pet
- **Macros** in folders, with tooltips, MP/TP cost, cooldown and job; **gear sets** on the game's own equip sets (`/equipset` works)
- **Tabbed chat**: the channels you pick, tabs you can split off into windows, auto-translate on Tab, item tooltips on hover, Japanese text and special symbols
- **NPC dialogue** in a talk box, with clickable choices and speech balloons; Yes/No questions in XI:HQ's own box
- **A HUD you lay out yourself**: drag and size every piece, four saved layouts, sharp from 1080p to 4K
- **Party list** with HP/MP/TP and everyone's status effects; a target bar with level, cast bar and timers; a ring and arrow on your target. Tick timers for Rest, Regen, Refresh and Regain by your HP; the cast bar names items you use
````

## Message 3

````text
## Skillchains, lit up
Open with Liquefaction, close with Impaction, burst the Fusion with Fire. XI:HQ watches the chain on your target and lights the way on your hotbar: the weapon skill that would close it glows in the colour of what it makes, and the spells that would magic burst it glow by element. No counting seconds in your head.
- Every weapon skill on your target counts: yours, your party's, your trusts'
- The server's own timing: a 3-second wait, then a 10-second window, a second shorter each step
- Every level, up to **Light II** and **Darkness II**
- Hover a glowing slot to see the skillchain and the time left
- Macros can light up too; turn it all off on the Hotbars page

## Install
-# Windows, or Linux and Steam Deck under Wine/Proton (not tried there yet).
1. Download `xihq-0.9.0.zip` from <https://github.com/NaturalGhast/xihq/releases>
2. Unzip it and put the `xihq` folder in `Ashita\addons\` (on Linux, inside your Wine/Proton prefix).
3. In game: `/addon load xihq`. Load it after any add-on that changes or filters chat.
-# To load it every launch, add `/addon load xihq` to your Ashita startup script. Settings live in `Ashita\config\addons\xihq` and survive updates.

## Commands
- `/xihq`: settings
- `/xihq help`: every command
- `/xihq off` / `on` (or **Ctrl+Shift+X**): classic mode, the game's own UI and controls, and back
- `/xihq hudlayout`: move and size the HUD
- `/xihq ui off` · `chat off` · `camera off`: turn off just one part
- `/xihq keys wow`: A/D turn, Q/E strafe
- `/xihq others`: clashing add-ons, and the prompt again
- `/xihq controls`: movement and camera modes on another server

**Keys:** C I N P M J for windows · Esc or `-` for the System menu · Enter or `/` to chat · X to rest

-# XI:HQ is an unofficial, non-commercial fan project under the GPL (3.0 or later). It contains no game files.
````

## Message 4

````text
## Help us test
**First: tell us anywhere the game's own UI still shows with XI:HQ on.** That's a bug. Use the **Old XI UI showing** issue form: what you were doing, the zone, a screenshot.

Much of this has **barely been played**. Please try:
- **Auction House, bazaars, player trades**: browse, bid, sell; run and buy from a bazaar; trade with a second character
- **HUD Layout**: move, size and switch layouts at your resolution
- **Area map** (M), **gear sets** and `/equipset`
- **Yes/No boxes and Log Out**: the game's questions in XI:HQ's box; the 30-second countdown
- **Clashing add-ons**: the prompt with XIUI, Minimap and others loaded
- **Camera**: right-mouse steering, lock-on, the camera in NPC dialogue and cutscenes
- **Jump**: landing on rocks, boxes, slopes and ledges
- **Hotbar items**: dragging items and gear onto the hotbar and using them
- **Pet hotbars**: SMN, BST and PUP; the bar switching with your pet
- **Keybinds**: picking new keys, Ctrl/Alt/Shift combos
- **Chat**: auto-translate on Tab, splitting tabs off and back
- **Right-click**: talk, attack, doors, player menus, dropping items on NPCs
- **Linux / Steam Deck**: not tried at all yet

**Report** at <https://github.com/NaturalGhast/xihq/issues> with the **Bug report** form: what you did, expected and got; your resolution; Windows or Linux.
1. `/xihq debug` to start logging
2. Make the bug happen
3. `/xihq debug` again to stop
4. Attach `Ashita\logs\xihq-debug.log` to the issue
-# Read the log first: it can hold names, chat and dialogue. Debug turns itself off on reload.

## Known issues
- An event choice XI:HQ can't name for certain uses the game's menu.
- Item names can't be typed as auto-translate yet, only the phrase list.
- Mog House gardening, layout and remodel use the game's own screens.
- AH Browse needs the game's search server running.
- Merit, shop and a few other confirm boxes are still the game's own.
````

## Message 5

````text
## FAQ
**Can I use it on another server?**
It loads, but it's built for XI: Forever Offline. On another server, **movement mode** (A/D turn, Q/E strafe) and **camera mode** (mouselook, lock-on) start off, and the jump never works. XI:HQ asks the first time, with a warning: the server may not allow them, and you use them at your own risk. Change it later with `/xihq controls`. The answer is kept per character.

**How do I get the XIV look?**
Have XIV installed on the same PC, then `/xihq` → **Windows** → **XIV look** → **Import from XIV**.
> XI:HQ never ships any XIV files. The importer only **reads** your own install and copies what it needs into your Ashita settings folder, for your copy alone. XIV's files are never changed.

**How do I get the normal UI back?**
**Ctrl+Shift+X** or `/xihq off`, and again to come back. It works in menus and events too, and is kept per character across reloads. To drop just one part: `/xihq ui off`, `chat off` or `camera off`.

**What if I'm using XIUI, Minimap or other UI add-ons?**
They draw the same things, so XI:HQ asks on load whether to turn them off. What it turns off stays off until you load it again yourself. `/xihq others` asks again.

**Full FAQ:** <https://github.com/NaturalGhast/xihq/blob/master/docs/faq.md>
````
