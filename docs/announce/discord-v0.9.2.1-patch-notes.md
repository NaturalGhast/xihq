# Discord post: XI:HQ 0.9.2.1 patch notes (draft)

One message, under Discord's 2000-character limit. Copy what's inside the fence. Post it once the 0.9.2.1
release is up at github.com/NaturalGhast/xihq/releases.

## Message 1

````text
# XI:HQ 0.9.2.1
-# Beta update · XI: Forever Offline on Ashita v4

A small update to 0.9.2: XI:HQ draws its own mouse cursor, more of XIUI comes over, and hotbars 2 and 3 get keys.

## Mouse cursor
- **XI:HQ draws its own arrow**, whatever cursor files the game has. No more playing with no cursor at all. With the XIV look imported, it's XIV's arrow
- It's sized with the HUD; **Mouse cursor** under **Configuration > Windows > Size** sets it
- Text boxes and window edges keep Windows' cursor. Mouse look, events, game menus and classic mode keep the game's
- Using a cursor mod? **Game's cursor**, next to it, brings the game's own back

## From XIUI
- **Every XIUI macro comes over now**, on a bar or only in a palette, Global ones too, with its icon
- Lines like `!squad attack` are kept and sent as typed
- Imported with 0.9.2 already? Run `/xihq import xiui` again and pick **Merge**

## Keys
- **Hotbar 2** starts on **Shift+1–0** and **hotbar 3** on **Ctrl+1–0**. Keys you've set yourself are kept
- Ctrl+number no longer opens the game's Ctrl macro palette. Alt+number still does

## Fixes
- A Windows cursor the game leaves blank is put back as the arrow. `/xihq cursor` resets it by hand

## Get it
- **From 0.9.1 on:** `/xihq update`
- **From 0.9.0:** `xihq-0.9.2.1.zip` from <https://github.com/NaturalGhast/xihq/releases>: replace `Ashita\addons\xihq`, then `/addon reload xihq`

Bugs: <https://github.com/NaturalGhast/xihq/issues> (**Bug report** or **Old XI UI showing**)
````
