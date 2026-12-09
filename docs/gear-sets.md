# Gear sets

Save what you're wearing as a set, then put it all back on with a double-click, a hotbar slot or a
macro. It works like XIV's Gear Set window. Sets are the game's own equip sets, so your old macros
still work.

<!-- screenshot: Gear Set window with a few sets, one selected, its tooltip showing the glamour link -->

## What it does

- Lists your sets with their number, job, name, item level, glamour link, and a warning when a piece is
  missing.
- **Set N here is the game's equip set N.** XI:HQ reads the sets the game already keeps (up to 200), so
  `/equipset 3` in one of your macros still means set 3.
- A set can link another set as its **glamour**, like XIV's glamour plates. Equipping the set then
  locks your look to the linked set's gear, as `/lockstyleset` does.
- If a piece has moved to another bag since you saved the set, XI:HQ finds it by the item.

## How to open it

- **Character**, then **Gear Set**, on the [Main Menu](windows.md#the-main-menu).
- Or a key: **Keys & Mouse > Keybinds**, *Menus*, **Gear Set**. It has no key until you give it one.

## Common tasks

**Save what you're wearing as a new set**
1. Put on the gear.
2. In Gear Set, click **+**. The set takes the next free number.

**Equip a set**
- Double-click it, or select it and press **Equip Set**.
- In a macro or chat: `/equipset N`.

**Update a set after changing gear**
- Right-click the set, then **Reassign Gear (what you wear now)**.

**Put a set on a hotbar**
- Drag it from the list onto a slot. The slot shows the set's icon with its number; a click or its key
  equips it. Its tooltip names the set and any missing pieces.

**Pick a set's icon**
- Right-click it, then **Change Icon**: its main weapon (the default), its job, any of its pieces, or a
  picture of your own. The icon shows in the list and on hotbar slots.

**Rename, reorder or delete**
- Right-click it: **Change Set Name**, **Move Set Up** / **Move Set Down**, **Delete Set** (it asks
  first).

**Link a glamour**
1. Save the look you want as a set of its own.
2. Right-click the set you fight in, then **Link Glamour**.
3. Click the look's set in the list. (**Cancel** backs out.)
4. Equipping the set now also locks your look to the linked set. **Remove Glamour Link** undoes it.

## Tips

- Pieces shown in **red** aren't in your Inventory or wardrobes. Hover over a set to see which.
- `/equipset N` and `/lockstyleset N` go through XI:HQ only for sets you've changed in XI:HQ or that
  have a glamour link. Every other set is equipped by the game itself, as before.

## Limits

- XI:HQ only **reads** the game's own equip set files. Changes you make in XI:HQ are kept in XI:HQ's
  settings and win over the game's. The game's own Equip Set menu won't show them.
- All 200 sets in use: **+** says so. Delete one first.
