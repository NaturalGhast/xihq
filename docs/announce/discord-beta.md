# Discord post: XI:HQ beta, updated for 0.9.2 (draft)

Five messages, the same five as the 0.9.0 post: edit each posted message to the new text, **Message 1 replaces
message 1**, 2 replaces 2, and so on. Each is under Discord's 2000-character limit. Copy what's inside each fence.
The patch notes are their own posts: [0.9.1](discord-v0.9.1-patch-notes.md), [0.9.2](discord-v0.9.2-patch-notes.md).

What moved since the 0.9.0 post:
- Message 2 adds the Journal, the Auction House filters, loot and the Mog House menus; hotbars and macros move to 3.
- Message 3 adds summoner skillchains and a "Hotbars, pets and macros" section; the commands move to 5.
- Message 4's test list covers 0.9.1; the known issues drop Gardening, Layout and Remodel.
- Message 5 adds the commands, the update question and the Minimap plugin note.

For 0.9.2: the version and zip name; the XIUI hotbar import in message 3's hotbars, message 4's test list and
message 5's add-on answer.

Pictures come from the promo-media session and are never committed to the repo. Attach each to the message it's
listed under.

## Message 1 (replaces message 1)

Attach: the main promo image (town, full HUD).

````text
# XI:HQ beta: a full UI and control overhaul for XI
-# For XI: Forever Offline on Ashita v4 · version 0.9.2 · beta

**Vana'diel, with a new interface from top to bottom.** XI:HQ's goal is a full replacement of XI's UI. Menus, HUD, chat log, NPC dialogue, camera and controls are rebuilt as one modern, XIV-style interface that fits together: one look, one set of keys, one settings page. Not one more add-on for one more window. Only Mog House furniture placement and a few of its item lists still use the game's screens.
**Ctrl+Shift+X** (or `/xihq off`) brings the classic interface back at any time.

## Controls, overhauled
Steer with the mouse, circle your target, swing the view wherever you want to look. XI's own camera is slow and stiff by today's standards; XI:HQ's keeps up with your hand.
- **WASD** and auto-run on Num Lock, or the **A/D turn, Q/E strafe** preset (`/xihq keys wow`)
- **Hold right mouse to steer**: the camera turns and your character with it. S backs up facing the camera's way; both buttons run forward
- **Drag left mouse** to look around without turning; let go and the camera eases back behind you
- **Lock-on (H)**: the camera frames you and the target, A/D strafe round it, and the lock follows a new target. Esc in a fight disengages, then drops the lock
- **Camera keys**: the arrows turn and tilt, the wheel zooms out to 30 yalms. Height, sensitivity, invert and tilt limits on the Camera page
- **Collision**: the camera comes in front of walls, follows you through doorways and stays above the ground. It stays yours in battle and NPC talk
- **Rebind anything**, with Ctrl/Alt/Shift, starting from either preset
- **Click** to target; **right-click** to talk, attack, open a door or a player's menu; **Tab** for enemies, **F1–F6** for your party
````

## Message 2 (replaces message 2)

Attach: the jump GIF.

````text
## Jump
For over twenty years, your adventurer has crossed Vana'diel with both feet on the ground. Not anymore. Press **Space** and leap: onto a rock in the Gustaberg hills, up onto a crate, off a ledge and down to the path below. The same world, with room to play in it.
- Standing or running; you land wherever the game's own fall would put you
- The game's `/jump` emote plays with it (`/xihq jump emote off` to skip it)
-# The jump works on XI: Forever Offline worlds only, your own or a co-op visit.

## The interface, rebuilt
- **Every menu, rebuilt** as a window you open with a key and drag anywhere: Character, Inventory, Armoury Chest, Actions & Traits, Map, Currency, Gear Set, Synthesis, Party Members, Search, Bazaar, Trade, Shop, Main Menu and System menu
- **Journal**: your quests by area and your current mission in every storyline, with the game's own log text
- **Auction House** with filters for level, job and race, sorting by any column, and a search across every category you've browsed
- **Loot**: the Treasure Pool with Lot All and Pass All; Treasure Caskets with every combination on a grid, the lock's hints ruling them out
- **Mog House**: the Moogle menu, Storage and Mog Safe with drag and drop, the Delivery Box, Change Jobs, Remodel, Gardening and Layout
- **Tabbed chat**: tabs you can split off into windows, auto-translate on Tab, item tooltips, Japanese text
- **NPC dialogue** in a talk box with clickable choices; Yes/No, raises and party invites in XI:HQ's own boxes
- **A HUD you lay out yourself**: four saved layouts, sharp from 1080p to 4K
- **Party list** with status effects, each member's cast and their pets; a target bar with a ring and arrow on your target; tick timers for Rest, Regen, Refresh and Regain on your bars
````

## Message 3 (replaces message 3)

Attach: the hotbar skillchain GIF (uploaded at https://github.com/user-attachments/assets/aa65e64d-a1c7-4f1c-9a3b-a55e28fca6d8; save it and attach the file, or paste the link under the message).

````text
## Skillchains, lit up
Open with Liquefaction, close with Impaction, burst the Fusion with Fire. XI:HQ watches the chain on your target and lights the way on your hotbar: the weapon skill that would close it glows in the colour of what it makes, and the spells a magic burst helps glow by element. No counting seconds in your head.
- Every weapon skill on your target counts: yours, your party's, your trusts'
- **Pets chain too**: Blood Pacts, Ready moves and automaton weapon skills open and close chains, from your pet or a party member's, so a summoner chains with their avatar either way
- The server's own timing, every level up to **Light II** and **Darkness II**; hover a glowing slot for the time left

## Hotbars, pets and macros
- **10 hotbars of 12**, a set for each job and support job: spells, items, gear and gear sets. A slot turns red while your target is out of reach. Coming from XIUI? Your bars come over
- **Your pet** under you in the party list with its ability timers. **Pet hotbars** follow your summoned pet, a layout for each, the pet commands as buttons above
- **Macros that think**: `/if pet=Ifrit`, `/call`, `/first Apogee | Mana Cede`, `/gear "BP Physical"`, Blood Pacts by position (`<bp.rage.3>`)

## Install
-# Ashita 4.3 or newer. Windows, or Linux and Steam Deck under Wine/Proton (not tried there yet).
1. Download `xihq-0.9.2.zip` from <https://github.com/NaturalGhast/xihq/releases>
2. Unzip it and put the `xihq` folder in `Ashita\addons\` (on Linux, inside your Wine/Proton prefix).
3. In game: `/addon load xihq`. Load it after any add-on that changes or filters chat.
-# From then on, `/xihq update` keeps it current. Settings live in `Ashita\config\addons\xihq` and survive updates.
````

## Message 4 (replaces message 4)

````text
## Help us test
**First: tell us anywhere the game's own UI still shows with XI:HQ on.** That's a bug. Use the **Old XI UI showing** issue form: what you were doing, the zone, a screenshot.

Much of this has **barely been played**. Please try:
- **Treasure Pool and caskets**: lots, passes, a full pool; a casket's number box and hints
- **Auction House**: Browse filters, bids, sales; bazaars and player trades
- **Pets**: SMN, BST and PUP; the pet row, the bars switching with your pet, Blood Pact macros
- **Macros**: `/if`, `/call`, `/first`, `/gear`
- **Skillchains**: the glows with pets, a party and trusts, and the timing
- **Raise and party invite boxes**, Yes/No boxes and Log Out
- **Camera and jump**: steering, lock-on, landing on rocks and ledges
- **Keybinds and chat**: new keys and combos; auto-translate, split tabs
- **Updates**: `/xihq update check`
- **XIUI import**: your bars, macros and icons, on first load or `/xihq import xiui`
- **Linux / Steam Deck**: not tried at all yet
- **Controllers**: made for keyboard and mouse; a gamepad isn't officially supported yet. Tried one? Please report it

**Report** at <https://github.com/NaturalGhast/xihq/issues> with the **Bug report** form: what you did, expected and got; your resolution; Windows or Linux.
1. `/xihq debug` to start logging
2. Make the bug happen
3. `/xihq debug` again to stop
4. Attach `Ashita\logs\xihq-debug.log` to the issue
-# Read the log first: it can hold names, chat and dialogue. Debug turns itself off on reload.

## Known issues
- Mog House furniture placement, the lists for furniture, seeds and feed, and the exit door's menu are still the game's.
- An event choice XI:HQ can't name for certain uses the game's menu.
- Item names can't be typed as auto-translate yet, only the phrase list.
- AH Browse needs the game's search server running.
- Merit, shop and a few other confirm boxes are still the game's own.
````

## Message 5 (replaces message 5)

````text
## Commands
`/xihq` settings · `/xihq help` every command · `/xihq off` / `on` or **Ctrl+Shift+X** classic mode · `/xihq hudlayout` move the HUD · `/xihq update` · `/xihq keys wow` A/D turn, Q/E strafe
**Keys:** C I N P M J for windows · Esc or `-` for the System menu · Enter or `/` to chat · X to rest

## FAQ
**Can I use it on another server?**
It loads, but it's built for XI: Forever Offline. On another server, **movement mode** and **camera mode** start off, and the jump never works. XI:HQ asks the first time, with a warning: the server may not allow them, and you use them at your own risk. `/xihq controls` changes it later; `/xihq server` picks that server's timings.

**How do I get the XIV look?**
Have XIV installed on the same PC. The first load offers **Import XIV look**; later, `/xihq` → **Windows** → **XIV look**.
> XI:HQ never ships any XIV files. The importer only **reads** your own install and copies what it needs into your Ashita settings folder, for your copy alone.

**What if I'm using XIUI, Minimap or other UI add-ons?**
Bring your XIUI hotbars, macros and icons over: XI:HQ offers it on the first load, or `/xihq import xiui`. It also asks on load whether to turn the others off, and they stay off until you load them again. It never unloads a plugin (Minimap): take it out of your startup script. `/xihq others` asks again.

**How do I update?**
`/xihq update`. Coming from 0.9.0, download the latest once by hand: 0.9.0 has no updater.

**Full FAQ:** <https://github.com/NaturalGhast/xihq/blob/master/docs/faq.md>
-# XI:HQ is an unofficial, non-commercial fan project under the GPL (3.0 or later). It contains no game files.
````
