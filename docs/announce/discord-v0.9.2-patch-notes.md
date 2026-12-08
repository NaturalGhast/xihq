# Discord post: XI:HQ 0.9.2 patch notes (draft)

One message, under Discord's 2000-character limit. Copy what's inside the fence. Post it once the 0.9.2
release is up at github.com/NaturalGhast/xihq/releases.

## Message 1

````text
# XI:HQ 0.9.2
-# Beta update · XI: Forever Offline on Ashita v4

## Bring your XIUI hotbars over
Coming from XIUI? XI:HQ now brings your XIUI hotbars over. It reads XIUI's saved settings and never changes them.
- **Every job and support job** XIUI has bars for goes to that job pair's set, bar for bar. Spells, abilities, weapon skills, pet commands and items by name; `/equip` slots as the item
- **XIUI macros** become XI:HQ macros in a folder named XIUI. An action aimed at `<stpc>`, `<p1>` or a name becomes a one-line macro, so the target is kept
- **Icons come too**, each slot's or macro's own picture. Items show the game's picture. Icons you set in XI:HQ are kept
- Where you already have hotbars, each job pair asks **Merge** (fill empty slots), **Replace** or **Skip**
- Not brought over, and listed: the crossbar, pet palettes, palettes other than the one XIUI had up, names the game doesn't know, and icons that can't come over

Offered once per character on the first load. Later: **Settings > Hotbars > From XIUI**, or `/xihq import xiui`. More: <https://github.com/NaturalGhast/xihq/blob/master/docs/hotbars.md#bring-over-your-xiui-hotbars>

## Fixed in 0.9.1.1, in case you missed it
- Mouse look no longer lets the cursor run to the screen's edges or onto another monitor when the game is slow to move it (30 fps, the DirectX 8 client)
- At low frame rates a big, fast swipe keeps turning the camera
- Letting go of a left-button drag puts the cursor back where you pressed

## Get it
- **From 0.9.1 or 0.9.1.1:** `/xihq update` in game. It reloads XI:HQ by itself
- **From 0.9.0:** download `xihq-0.9.2.zip` from <https://github.com/NaturalGhast/xihq/releases>, replace `Ashita\addons\xihq` with its `xihq` folder, then `/addon reload xihq`

-# Controllers: XI:HQ is made for keyboard and mouse. A gamepad isn't officially supported yet.
Bugs: <https://github.com/NaturalGhast/xihq/issues> (**Bug report** or **Old XI UI showing**)
````
