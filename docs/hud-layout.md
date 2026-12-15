# HUD Layout and scaling

Move and size everything that stays on screen, as in XIV's HUD Layout: the HP/MP/TP bars and tick
timers, the target bar, cast bars, party list, hotbars, Main Menu (the inventory grid moves and sizes with it), gil, minimap,
chat window and Duty Tracker. Keep up to four layouts and switch between
them. Three layers of size keep everything sharp on any screen, from 1080p to 4K.

<!-- screenshot: HUD Layout open: the dimmed grid, every element outlined with its name, one selected in orange, the dialog with layouts 1-4 and the element dropdown -->

## How to open it

- `/xihq hudlayout` (or `/xihq hud`).
- **Esc** (with nothing open or targeted) for the System menu, then **HUD Layout**.
- The settings' **HUD & Windows > Size**: **Open HUD Layout**.

## What you see

- The screen dims under a grid. Every HUD element shows as an outlined box with its name, including
  hidden ones (marked *hidden*).
- The selected element is outlined in orange.
- A dialog with:
  - **1 to 4**: the layout you're editing (the one in use is gold). A layout not saved yet starts as
    the one shown. The gear beside them turns **Snap to the grid** and **Show the grid** on or off.
  - **System**, **Hotbars** and **Duty**: which kinds of element are shown. Duty holds the
    [Duty Tracker](windows.md#the-duty-tracker). Untick one and its elements leave
    the screen and the list, so you can't pick them by mistake.
  - **Current UI Element**: a dropdown with the selected element. Click it for a list of every
    element, grouped by kind. Hidden ones are greyed and marked *hidden*. Picking one selects it, the
    same as clicking it on the screen, and clicking one on the screen updates the field. The gear
    beside it hides or shows the element, or puts it back to its default place and size.
  - The selected element's **SIZE** (50% to 200%), **Shown**, and its X and Y.
  - **Default All**, **Default**, **Save**. Save is greyed until something changes. Close with the
    X or **Esc**.

Elements take no clicks while HUD Layout is open, and windows opened by keys are hidden.

## Common tasks

**Move something**
1. Click it on the screen, or pick it from the **Current UI Element** dropdown.
2. Drag it where you want it. It snaps to the grid unless you turn snapping off.

**Resize something**
- Select it, then step **SIZE** up or down. It keeps its middle where it was.

**Hide or show something**
- Select it, then tick or untick **Shown** (or use the gear beside the dropdown).

**Keep and switch layouts**
1. Pick **LAYOUT 2** (say), arrange things, then **Save**.
2. Switch any time with `/xihq hudlayout 2`.

**Undo**
- **Default** puts the selected element back in its default place and size. **Default All** puts
  everything back, after asking. Nothing changes on screen or in your saved layouts until **Save**.
- Default places follow XIV's default layout. Along the bottom, centred and piled up from the bottom
  edge: the EXP bar, HP/MP/TP over it (the tick timers to its left), then the hotbars (the shown ones first), then the cast bar. The
  gaps grow with your sizes. Buffs and debuffs at the top centre over the target bar; the party list at
  the top left; the minimap at the top right; the chat at the bottom left; the inventory grid, main
  menu and gil at the bottom right.
- An element in its default place stays there when the screen or sizes change: it is placed again
  for the new screen, so a hotbar shown later joins the pile and nothing overlaps.
- Closing (the X or **Esc**) with unsaved changes asks: **Save and close**, **Close without
  saving**, or **Keep editing**. **Esc** with the dropdown's list open closes the list first.

## Scaling

Sizes come in three layers, as in XIV. The first two are in the settings' **HUD & Windows > Size**, under
**Size**:

1. **Base size**: **Auto (by screen height)** grows with your screen: 100% at 1080p, 200% at 4K. Or
   pick a step, **100%**, **150%**, **200%** or **300%**, read as XIV's UI scale: XIV at 150% looks
   like XI:HQ at 150%.
2. **Default size** (60% to 160%): every window, and every HUD element without a size of its own.
3. Each HUD element's own size, from HUD Layout.

The chat window follows the same three layers. Its **Text size** setting comes on top of them, and
when its size changes the window grows or shrinks with its text, keeping its bottom-left corner.

While you drag **Default size**, the HUD follows it as you go and the settings window keeps its size
until you let go. Then everything settles once.

**Apply to every HUD element** clears the sizes set in HUD Layout, so all of it follows the default
size.

When the base size, default size or screen changes, elements keep their anchor, as in XIV. Something
in the left third of the screen keeps its left edge, something in the right third keeps its gap to the
right edge, and something in the middle stays centred.

## Tips

- Windows opened by keys (Character, Inventory, Map...) aren't part of HUD Layout. Drag them by their
  title bar, and resize them from the gold corner at the bottom right.
- To show or hide HUD elements without opening HUD Layout: the settings' **HUD & Windows > On Screen**.
  Hotbars have their own page.
- An element missing for no clear reason? `/xihq hudcheck` lists what each one did last frame.

## Limits

- Four layouts.
- No Duty filter: XI:HQ has no duty elements yet.
- The chat window has no **Shown** tick in HUD Layout: turn it off in its own settings. Its place
  and size can still be set there, or by dragging its tab bar's empty parts and its corner arrow as
  usual.
- The target's cast bar sits on the target bar and moves with it. Show or hide it on the settings'
  **HUD & Windows > On Screen**.
