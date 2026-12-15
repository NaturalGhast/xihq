# Controller

Play with a gamepad: targeting, fighting, casting, items, menus and the camera, with no keyboard or
mouse. XI:HQ turns controller mode on the first time you press a pad button. Until then, keyboard and
mouse play is unchanged.

XInput pads (Xbox and most PC pads) and DirectInput pads (PlayStation, Switch Pro and others) both work.

<!-- screenshot: the cross hotbar with L2 held, its eight lit and R2's dimmed, the set number between them -->

## Before you start

- Plug the pad in before starting the game. The game only looks for pads as it starts.
- The game's own gamepad option must be on: **FINAL FANTASY XI Config > Gamepad**, tick **Enable Gamepad**, plus
  **XInput** for an Xbox-style pad. Restart the game after changing it.
- On Ashita, the boot config can set it instead: `[ffxi.registry]` `padmode000 = 1,0,0,0,0,1` (gamepad on, XInput
  on). `-1` there keeps the game's own setting.
- Windows shows the pad but the game doesn't react: try another USB port, on the PC itself rather than a hub,
  and restart the game.
- XI:HQ says in chat if a pad is plugged in that the game isn't reading, and the Controller page says if the
  game's option is off.

- **Input mode**: the switch atop **XIHQ Configuration**'s list (a gamepad and a mouse, the one on lit).
  - **Mouse mode**: the HUD is the mouse's (keyboard hotbars, no cross hotbar swap, no hand or button hints
    until the pad is pressed in a window).
  - **Gamepad mode**: the cross hotbar, hand and hints stay up; the mouse still works but doesn't switch it.
  - Either way the pad moves you and turns the camera.
  - Switching hands the windows over at once: to the mouse, the pad leaves them (buttons held then do nothing
    till let go); to the pad, it goes to the window on top.
  - The first time a pad is used, **Gamepad detected** asks **Use gamepad mode?** (Yes / No). Until then the
    HUD is the mouse's.
  - **Toggle gamepad / mouse mode** on a key (Keybinds) or a pad button (Controller > Gamepad Buttons), none
    to start, switches; so does `/xihq pad mode mouse|gamepad`.

## Turning it on and off

- It comes on by itself at the first pad button. Chat says **Controller mode on**.
- **Settings > Controller > Controller mode**, or `/xihq pad on` / `/xihq pad off`. Off: the pad is the
  game's own. `/xihq pad on` also switches to Gamepad mode (the cross hotbar), `off` to Mouse mode; chat says
  which.

## Default buttons

Buttons are named as on an Xbox pad, with PlayStation's in brackets. The left stick moves you and the right
stick turns the camera. The right stick is inverted by default: up looks down and left turns right. Turn
**Invert camera up/down** or **Invert camera left/right** off on the Controller page for the other way. These
are the pad's own settings; the mouse keeps its own. With XI:HQ's camera on, the right stick turns it
as the mouse does, held close behind you rather than trailing like the game's own camera. **Camera speed:
left/right** and **up/down** on the Controller page set how fast. With XI:HQ's camera off, the stick turns the
game's camera.

| Button | What it does |
|---|---|
| **A** (Cross) | Nothing targeted: target the nearest. An enemy: attack. Anyone else: talk or act. Yourself: your menu |
| **B** (Circle) | Back out of the top thing: a menu, the pad's cursor, the top window, the target. With nothing left, hide the mouse cursor (it's back when the mouse moves or clicks) |
| **X** (Square) | Your target's menu, beside its name (X again closes it); with no target, the Map |
| **Y** (Triangle) | Jump |
| **D-pad left / right** | The next target to the left / right on screen, from Tab's filter (**Settings > Party & Targeting**). With nothing targeted, the nearest, or you with **D-pad starts on yourself**. With **Use the game's targeting** on, the game's own left / right |
| **L1 + D-pad left / right** | The same from the second filter (the one Ctrl+Tab uses) |
| **D-pad up / down** | Previous / next party member |
| **L1** (tap) | Auto-run (First person / third: on no button to start). The left stick left / right steers it; up or down stops it |
| **L1 + right stick up / down** | Zoom in / out, faster the further it's pushed (**Zoom speed** on the Controller page); left / right still turns the camera |
| **L1 + R1** | Heal (rest / stand) |
| **L1 + L3** | Auto-run |
| **L1 + D-pad up** | Target yourself |
| **L1 + X / Y / B** | Inventory / Actions / Character |
| **L1 + D-pad down** | Map |
| **L2 + R1 / L2 + L1** | Next / previous enemy |
| **L2 or R2** (hold) | [Cross hotbar](#cross-hotbar) |
| **R1** | Next cross hotbar set. Held: pick a set |
| **L3** (press the left stick) | Attack the target / disengage |
| **R3** | Lock on / off |
| **LB + R3** | The pad's cursor on / off (see below) |
| **Start** | [Main Menu](#main-menu) |
| **Select** | [HUD focus](#hud-focus): the hand on the HUD |
| **L1 + Select** | Go to your open windows |
| **L2 + Select** | Controller settings |

Journal and Party have no button to start (they're in the Main Menu); give them one on **Controller > Gamepad Buttons**.
L1's tap fires on letting go, and only when nothing else was pressed or pushed with it.

## HUD focus

**Select** in the world puts the hand on the HUD, starting on the chat (its tab shown). **Select** again steps to
the next HUD element: the chat, the minimap, the Duty Tracker, then the rest (the Treasure Pool, the party list,
the Main Menu bar, the target, the hotbars) top to bottom, and round again. The cross hotbar isn't one: its
triggers drive it. In the chat, each tab, the channel, and the add tab, settings and hide buttons are stops.
The D-pad moves the hand to the nearest stop that way. **A** clicks it, as the mouse would (a party member:
target them; the channel: the next one), and **X** right-clicks it (its menu, where it has one; the channel:
its list). Its tooltip shows beside it (no button hints here, as XIV's). **B** closes a menu it opened (the
channel list, a tab's menu) first, the hand staying put; then **B** or the mouse leaves; **Start** leaves to the
Main Menu. A window opened from the HUD with **A** (the map, the journal, a menu), backed out of with **B** (one
window a press) or closed, puts the hand back on the element it was opened from (gone: the chat again).

While the pad is in use, the mouse cursor is hidden (Windows', XIHQ's and ImGui's, as **B** with nothing left
to close hides it) and tooltips show beside the element the pad is on, never at the mouse; moving or clicking
the mouse shows it again. The pad's own cursor (**LB** + **R3**) stays shown.

With XIHQ on, the game never gets the pad's buttons, so its own Select can't put its (hidden) log window in
focus. If the log takes the focus anyway, outside an event, XIHQ gives the game Esc to take it back.

## Main Menu

**Start** opens the Main Menu, laid out as XIV's controller menu: a blue band across the top of the screen
with the seven categories (Character, Duty, Logs, Travel, Party, Social, System) as pills, the chosen one raised
and edged in gold. Its entries are one column under its pill, the lit one just under the band (those before it
run up behind the band), and the strip above the band says what the lit one does.

- **D-pad left / right**: the category. **D-pad up / down**: its entries.
- **A** opens the entry. **B** or **Start** closes the menu.
- System also has **Controller**, which opens these settings.

## The pad's cursor

**LB + R3** turns on a mouse cursor the right stick moves, for anything the D-pad can't reach. **A** is a left
click and **X** a right click, held for as long as the button is. The camera doesn't turn while it's on.
**LB + R3** again turns it off. A hint at the screen's lower right shows the buttons while the pad is in use.

## In windows

| Button | What it does |
|---|---|
| **D-pad** | Move from button to button (the left stick still moves you) |
| **A** | Press it (a click). On an item: its menu |
| **X** | Its menu (a right-click); on an action, set it to the cross hotbar |
| **Y** | Use or equip (a double-click); on an action, its menu |
| **B** | Close the menu, else the window |
| **L1 / R1** | The tab before / after (Character, Inventory, Journal, Party, shops); with no tabs, the window before / after. In XIHQ Configuration: the page before / after; in Actions & Traits: the category before / after |
| **L2 or R2 + L1 / R1** | The second tab row before / after (Inventory's bags, the Journal's Current / Complete); with none, the window before / after |
| **D-pad left / right on a slider** | Change it (hold to keep going) |
| **Select** | Back to the field (the windows stay open) |

While the pad is in use:

- A hand points at the element the pad is on.
- In gamepad mode, LB and RB (L1 and R1 on other pads) sit at both ends of each tab row, and either side of the page name in XIHQ Configuration and Actions & Traits. A second row has LT+LB and LT+RB (either trigger works). Badges are dim where they don't switch that row (a window without the focus).
- A B badge sits on the close button.
- A pill on the window's bottom edge names what A, X and Y do on that element (on XIV's own dark backing, `OperationGuide`, when imported).
- The element's tooltip shows beside the window after a moment, not over it.

All of these hide once the mouse or keyboard is used. Button badges follow the pad: Xbox letters in
their colours, PlayStation shapes.

In **Actions**, A on a category goes into its list and B goes back to the categories. On an action, A uses
it, X puts it on the cross hotbar and Y opens its menu. Macros work the same, with A to edit.

Text fields need a keyboard.

## Game menus and conversations

While one of the game's own menus, a conversation or a choice is up, the D-pad moves, **A** confirms and
**B** goes back.

## Cross hotbar

Hold **L2** or **R2** to bring up eight slots, the D-pad's four and the face buttons' four. Press one to
use it.

- **Expanded hold** (on to start; not with Toggle controls): hold L2, then R2 as well. The bar becomes one
  block of eight in its middle, fired by the D-pad and face buttons until either trigger is let go. R2 first,
  then L2, gives the other one. Each shows half of a set, **Cross Hotbar 8 - Left** and **- Right** to start.
- **WXHB** (double tap, on to start): tap L2 or R2 quickly, then press and hold it within the **Double tap window** (0.3 s to start). A hold, or a tap that used a slot, doesn't count. Each side shows half of a set too (set 8's
  to start), in a box of its own above the bar. **Face buttons only** (to start) uses the four face buttons
  and keeps the D-pad on the trigger's own eight; **D-pad and face buttons** uses all eight.
  - **Always show WXHB** (on to start) keeps the boxes up. They sit just past the bar's two ends, raised, part of it.
    **WXHB apart** makes them HUD elements of their own, placed in HUD Layout.
  - **Back to L2 / R2 after a WXHB slot** drops back to the trigger's own eight once one is used.
  - **Double tap window** sets how quick the second tap must be.
  - Which set half each of the four shows: **Settings > Controller**, under Expanded hold and WXHB. **Its own
    eight (older XIHQ)** shows what an earlier XI:HQ kept there.
- **Hotbar help** (on to start): while a trigger is held, the names of its eight float over it in the shape of
  their buttons.
- **Eight sets**, kept for each job and support job like the [hotbars](hotbars.md). The set shown is under
  the bar's middle. Tap **R1** for the next set. Hold **R1** to show **Change Set** over the bar, then press a
  button for a set: Y 1, B 2, A 3, X 4, D-pad up 5, right 6, down 7, left 8. Nothing else acts while R1 is
  held.

Putting things on it:

- In **Actions**, press **X** on an action or macro (in **Inventory**, its menu's **Set to cross hotbar...**).
  The windows step aside and the **Hotbar Palette** asks for a button combination: hold L2 or R2 and press
  a D-pad or face button, and it goes there at once. Both triggers held: the expanded hold's half (the first
  held picks). Hold R1 and press a button to pick the set first. **B** or **Esc** leaves. After one, you're back
  in the window. It also ends if the window you came from closes, the set changes elsewhere, the input mode
  switches, or the bar goes off screen (a cutscene, a game menu). With the mouse, it's a menu of the slots. With XIV's look imported, the prompt sits on XIV's own blue
  glow (`ActionCrossEditor`), and a held set (the WXHB too) on its soft backing (`ActionCross`).
- **Settings > Controller > Fill from a hotbar** copies a hotbar's twelve onto the set shown: the first
  eight to L2, the rest to R2's D-pad.
- With a mouse, drag actions, items and gear sets onto its slots, as onto a hotbar.
- [From XIUI](hotbars.md#bring-over-your-xiui-hotbars): XIUI's crossbar comes over with its hotbars.

Its other settings, under **Settings > Controller**:

- **Controls**: Hold (up while a trigger is held), Toggle (a tap brings it up, another puts it down) or Mixed
  (either).
- **Display type**: each side's D-pad and buttons together, or both D-pads at the left and both buttons'
  diamonds at the right.
- **Button marks on slots** (off to start) puts each slot's button in its corner; **Trigger names over the bar**
  turns its LT / RT names off.
- **Opacity** for the bar with nothing held, for the side held, and for the other side.
- **Pet set** (off to start): when a pet, avatar, wyvern or automaton comes out, the bar shows its set, **PET**:
  L2 and R2 hold the [pet hotbar](pet-hotbar.md)'s first two rows. R1 goes to your set and back; picking a set
  (R1 held) leaves it. The expanded holds and double taps keep their own sets. Off: a pet never changes the bar.

**Own HUD layout with the pad** (Settings > Controller, on to start): what you place in
[HUD Layout](hud-layout.md) while the pad is in use stays with the pad, and the mouse and keyboard keep
their own. HUD Layout's title says which one it's editing.

**Settings > Controller > Show** sets when it's up: while a controller is in use, always, or never. While a
controller is in use, the cross hotbar takes the keyboard hotbars' place; they come back once the mouse or
keyboard is used. **Keyboard hotbars with the pad** keeps both up. It starts where hotbar 1 is, the WXHB
past its ends; move and size it in [HUD Layout](hud-layout.md).

## The settings with the pad

**A** on a category opens it, the hand on its first page; **A** on a page goes straight to its first setting.
**B** steps back: from a setting to its page, then its category, then closes the window. The D-pad moves
row by row.

## Changing buttons

**Settings > Controller > Gamepad Buttons** lists every control with two buttons each. Select one of a control's two
buttons with A or a click, then press the new button. Hold L1, R1, L2 or R2 as you press for a pair. **Start**
cancels. **X** or a right-click clears it. A button another control had moves to the new one.
**Reset the buttons** puts every control back.

Only XI:HQ's own pad controls are here. The game's own gamepad setup is left alone.

## DirectInput pads

**Settings > Controller > DirectInput pad** picks the layout: PlayStation / most pads, Nintendo Switch, or
Xbox (DirectInput). XInput pads need nothing. **Button names** picks Xbox, PlayStation or Switch names, or
Auto.

## Limits

- Text fields need a keyboard.
- Dragging needs a mouse: use **Set to cross hotbar** or **Fill from a hotbar** instead.
- With XI:HQ off or in classic mode, the pad is the game's own.
