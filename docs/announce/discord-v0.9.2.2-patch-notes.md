# Discord: 0.9.2.2 patch notes

One message, ready to paste.

````text
# XI:HQ 0.9.2.2
-# Beta hotfix · XI: Forever Offline on Ashita v4

Fixes from your reports: Tab reaches everything, no more Mog House jump crash, Enter can act on your target, and the game's own mouse camera stays out of the way.

## Targeting
- **Tab** now picks monsters only. **Ctrl+Tab** goes through everything on screen, nearest first: monsters, NPCs, doors, ???, chests, crystals, players, party and pets. Hidden ??? are reached up close. Add **Shift** to go back
- New **Tab filters**: pick what Tab and Ctrl+Tab each go through, and which key (Ctrl, Shift or Alt) switches to the second, under **Configuration > Windows**

## Confirm key
- New **Use Confirm keybind**: Enter acts on your target like XI's Enter does: talk, open a door, examine a ???, attack
- XI:HQ asks once. With nothing targeted, Enter still opens chat. Rebind it under **Keybind > Targeting > Confirm**

## Fixes
- Jumping in a Mog House crashed the game. Space does nothing there now
- A quick right double click could drop you into the game's own drag-to-spin camera. The game's mouse camera (right-drag and Screen Edge Panning) is now off while XI:HQ is on. **Ctrl+Shift+X** gives it back
- With mouselook off, a right drag no longer turns the game's camera

## Get it
- **From 0.9.1 on:** `/xihq update`
- **From 0.9.0:** `xihq-0.9.2.2.zip` from <https://github.com/NaturalGhast/xihq/releases>: replace `Ashita\addons\xihq`, then `/addon reload xihq`

Bugs: <https://github.com/NaturalGhast/xihq/issues> (**Bug report** or **Old XI UI showing**)
````
