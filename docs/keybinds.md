# Key binds

Every control XI:HQ knows can go on any key, with or without **Ctrl**, **Alt** or **Shift**. That covers
the game's own movement, camera and targeting keys, plus XI:HQ's windows, hotbar slots and jump. Each
control has two keys, **Primary** and **Secondary**, and both work. A
gamepad's buttons are set on their own page: see [Controller](controller.md#changing-buttons).

<!-- screenshot: XIHQ Configuration, Keys & Mouse > Keybinds, a key button reading "Press a key..." and the note under the preset -->

## How to open it

- `/xihq`, then **Keys & Mouse > Keybinds**.
- Or **Esc** (with nothing open or targeted) for the System menu, then **Keybinds**.

## Default keys

The game's own controls (move, camera, zoom, walk, lock on, main menu) start on the keys you gave them in XI's own Keyboard settings, read when you log in. While XI:HQ's windows are on, XI's keys for its main menu and its log window (F by default) never open those; XI:HQ's System menu takes the main menu's key. A change in XI's Keyboard settings counts from your next login. XI's Keyboard Size (Full or Compact) doesn't matter: your XI:HQ keys work on each, from the moment you change it.

| Key | Does |
| --- | --- |
| W A S D | Move (the game's own) |
| Space | Jump |
| X | Heal: rest, again to stand (/heal) |
| Num Lock | Auto-run, standing or moving, the way the camera looks; A and D (or the pad's left stick left / right) steer it; again, W or S to stop |
| Arrow keys | Turn and tilt the camera |
| , and . | Zoom in and out (the game's own) |
| V | First person / third person (the game's own) |
| Tab / Shift+Tab | Next / previous target on screen, nearest first. Monsters only to start (see [Tab filters](#tab-filters)) |
| Ctrl+Tab / Ctrl+Shift+Tab | Next / previous of everything targetable: monsters, NPCs, doors, ???, chests, crystals, players, party, pets |
| F1 | Target yourself |
| F2 to F6 | Target party members, in the party list's order |
| F8 | Target nearest (the game's own) |
| Ctrl+C | Check your target (the game's /check). Not while typing in a text box or the chat line. Under *Targeting* > **Check target** |
| H | Lock on / off. Stays on when you change target (Tab, a click, an assist). With mouselook off, the game's own lock-on |
| Enter (and Num Enter) | Chat, or confirm on an open menu (Yes / No, a XI:HQ window). With **Use Confirm keybind** on, it acts on your target (see below) |
| Esc | Close the game's own open menu or chat line, then the top window, then drop your target (disengaging and dropping the lock first), then open the System menu (not in the 1.5 s after a game menu or dialogue closes) |
| - and Num - | System menu (- or the key you gave the game's main menu in its own Keyboard settings) |
| C | Character |
| I | Inventory |
| N | Synthesis |
| P | Actions & Traits (and macros) |
| M | Map |
| J | Journal |
| 1 to 0 | Hotbar 1, slots 1 to 10 |
| Shift+1 to Shift+0 | Hotbar 2, slots 1 to 10 |
| Ctrl+1 to Ctrl+0 | Hotbar 3, slots 1 to 10 |
| Ctrl+Shift+X | All of XI:HQ off and on (classic mode) |
| Right-click / Shift+right-click | Act on what's under the cursor, or open its menu (see [Right-click](#right-click)) |

Armoury Chest, Gear Set, Currency, Trade, Linkshells, the hotbar page keys, slots 11 and 12, and hotbars 4 to 10
have no key to start. Keys you set yourself stay as you set them.

## Right-click

**Right-click behavior** (asked once; Settings > Party & Targeting) picks what a right-click on something in
the world does. **Interact** acts at once: attack an enemy, talk to an NPC, open a door. **Menu** shows that
thing's options first, to pick from. **Shift+right-click** does the other.

| | Interact | Menu |
| --- | --- | --- |
| Enemy | Attack (again: stop) | Attack, Check, wiki |
| NPC | Talk. Auction Counter: the Auction House. Mining, Logging, Harvesting Point: the tool | Talk (or Mine...), Trade, wiki |
| Door, gate, ???, chest, casket | Open / examine | Interact, Trade, wiki |
| Mog House door | Open | Open |
| Player, trust | Their menu (Tell, Trade, Check...) | The same |
| Your pet | Its menu: Check, Retreat / Release (SMN), Heel / Leave (BST), Retrieve / Deactivate (PUP), Dismiss (DRG) | The same |
| Yourself | Your menu (with **Click to target self** on) | The same |

Players, trusts and pets have nothing to do at once, so both open their menu. The controller doesn't change.

A pet bar uses its own bar's slot keys (*Hotbar 3, slot 1* and so on, in the *Hotbars* group). The chat says
which bar became your pet bar (hotbar 3, on Ctrl+1 to 0, when it was off); any other bar needs keys there. See [Pet bars](hotbars.md#pet-bars).

## Confirm key

**Use Confirm keybind** (off to start; XI:HQ asks once) makes **Confirm** act on your target, as XI's Enter
does: talk to an NPC, open a door, examine a ???, attack an enemy (again: stop), a player's menu. Turn it on
or off under Configuration > Party & Targeting.

- Confirm is on **Enter**. Rebind it under *Targeting* > **Confirm**; picking a key there turns Use Confirm
  keybind on. The note beside Confirm says whether it acts on your target.
- With nothing targeted, Enter still opens chat. With the chat line open, Enter sends.
- Game menus and events keep their own Enter.

## Tab filters

Tab and Ctrl+Tab each go through their own list of kinds: **Monsters**, **NPCs**, **Objects** (doors, ???,
chests, crystals, gathering points), **Players**, **Party and alliance** (trusts too) and **Pets**. To start,
Tab picks monsters only and Ctrl+Tab picks everything, ??? with nothing drawn included (up close). Change
them under Configuration > Party & Targeting > Targeting.

- **Second filter** picks the key held with Tab: Ctrl (to start), Shift or Alt. With Shift, Shift+Tab is
  the second filter and Ctrl+Tab steps back through the first. Alt+Tab is usually Windows' own.
- The keys are also under *Targeting*: **Switch target**, **Switch target back**, **Switch target (filter 2)**
  and **Switch target back (filter 2)**.

## Common tasks

**Change a key**
1. On the Keybind page, click the control's key button, under **Primary** or **Secondary**. It reads **Press a key...**.
2. Press the new key. Hold **Ctrl**, **Alt** or **Shift** with it for a combination (Alt+X, Ctrl+1).
3. **Esc** keeps the old key. **Backspace** or **Delete** clears that slot. So does a right-click on it
   (controller: **X**).

A key does one thing. If another control was on it, it loses it, and a note under the preset says which. A
key already in this control's other slot stays there, and the note says so. The key you press to pick a bind does nothing else, in the game or in XI:HQ,
until you let it go.

**Two keys for one control**
- Put the second key under **Secondary**. Both work; holding both still counts once.
- Secondary is empty to start. Keys you had before stay under Primary.
- Example, the camera on the arrow keys and on I J K L: give *Camera up*, *left*, *down* and *right* the
  Secondary keys I, J, K and L. I and J are the Inventory and the Journal to start, so they lose those
  keys. Ctrl+I still opens the Inventory, or give it another key.
- **Start from** clears both slots.

**Start from a layout**
- **Start from** puts every control back on one layout's keys and clears your changes:
  - **The game's keys**: A and D turn the character to run that way.
  - **A / D turn, Q / E strafe**: A and D turn, Q and E strafe, S backs up while still facing ahead.
- The same from chat: `/xihq keys game` or `/xihq keys wow`.
- The list shows the pair the layout uses: *Move left / right* for the game's keys, *Turn left / right*
  for the other. **Show every control** shows the other pair too (it also shows once you give either of it a key).

**Turn speed**
- How fast *Turn left* and *Turn right* turn you, in degrees a second.

## How modifiers work

- A **Ctrl** or **Alt** bind needs exactly those modifiers held. Ctrl+1 doesn't fire on Ctrl+Alt+1.
- Ctrl and Alt keys that aren't bound stay the game's: its chat shortcuts and its Alt macro palette. Ctrl+1 to 0
  are hotbar 3's to start; clear them on the Keybind page to give the game its Ctrl palette back.
- The game's menu shortcuts open XI:HQ's windows instead: Ctrl/Alt+I the Inventory, Ctrl/Alt+E Character,
  Ctrl/Alt+J and Ctrl/Alt+W Actions & Traits. A bind of yours on one of them comes first.
- A plain bind still works with Shift held (for strafing and Shift-clicks), unless Shift plus that key
  is a bind of its own.
- The game never sees a bind's key. If you put one of the game's controls on a combination, the game
  sees only that control's own key.

## Tips

- **Use these keys** (off) gives the game the keyboard exactly as it is, without turning off the rest of
  XI:HQ.
- In the game's own menus and in events, every key is the game's. The arrow keys move its cursor there.
- **Ctrl+Shift+X** works even with XI:HQ's keys off, in menus and in events, so you can always get back.
- Where a control has moved off the game's key, the Keybind page shows the game's key beside it
  (`game: J`), or in its tooltip when the name is long.
- A hotbar slot shows its Primary key, or its Secondary when Primary is empty.

## Limits

- Mouse buttons can't be bound here. The mouse is set up in **Keys & Mouse > Mouse & Cursor** and **Camera**.
- Controller buttons can't be bound. XI:HQ is made for keyboard and mouse; controllers aren't officially
  supported yet.
- Turn left and Turn right are XI:HQ's own controls. While you steer with the right mouse button, they
  strafe instead.
