# HUD Layout and scaling

Move and size everything that stays on screen, as in FFXIV's HUD Layout: the HP/MP/TP bars, the target
bar, cast bars, party list, hotbars, menu bar and minimap. Keep up to four layouts and switch between
them. Three layers of size keep everything sharp on any screen, from 1080p to 4K.

<!-- screenshot: HUD Layout open: the dimmed grid, every element outlined with its name, one selected in orange, the dialog with layouts 1-4 -->

## How to open it

- `/xifui hudlayout` (or `/xifui hud`).
- **Esc** (with nothing open or targeted) for the System menu, then **HUD Layout**.
- The settings' **Windows** page: **Open HUD Layout**.

## What you see

- The screen dims under a grid. Every HUD element shows as an outlined box with its name, including
  hidden ones (marked *hidden*).
- The selected element is outlined in orange.
- A dialog with:
  - **LAYOUT 1 to 4**: the layout you're editing. A layout not saved yet starts as the one shown.
  - **Elements**: every element with a tick box to show or hide it, and its size.
  - The selected element's **SIZE** (50% to 200%) and its X and Y.
  - **Snap to the grid**.
  - **Default**, **Default All**, **Save**, **Close**.

Elements take no clicks while HUD Layout is open, and windows opened by keys are hidden.

## Common tasks

**Move something**
1. Click it on the screen (or in the Elements list).
2. Drag it where you want it. It snaps to the grid unless you turn snapping off.

**Resize something**
- Select it, then step **SIZE** up or down. It keeps its middle where it was.

**Hide or show something**
- Tick or untick it in the Elements list.

**Keep and switch layouts**
1. Pick **LAYOUT 2** (say), arrange things, then **Save**.
2. Switch any time with `/xifui hudlayout 2`.

**Undo**
- **Default** puts the selected element back. **Default All** puts everything back.
- **Close** with unsaved changes asks: **Save and close**, **Close without saving**, or **Keep
  editing**.

## Scaling

Sizes come in three layers, as in FFXIV. The first two are on the settings' **Windows** page, under
**Size**:

1. **Base size**: matches your screen, so the art stays sharp. **Auto (by screen height)**, or FFXIV's
   steps: **100% (HD)**, **150% (Full HD)**, **200% (WQHD)**, **300% (4K)**.
2. **Default size** (60% to 160%): every window, and every HUD element without a size of its own.
3. Each HUD element's own size, from HUD Layout.

**Apply to every HUD element** clears the sizes set in HUD Layout, so all of it follows the default
size.

When the base size, default size or screen changes, elements keep their anchor, as in FFXIV. Something
in the left third of the screen keeps its left edge, something in the right third keeps its gap to the
right edge, and something in the middle stays centred.

## Tips

- Windows opened by keys (Character, Inventory, Map...) aren't part of HUD Layout. Drag them by their
  title bar, and resize them from the gold corner at the bottom right.
- To show or hide HUD elements without opening HUD Layout: the settings' **Windows** page, **On screen**.
  Hotbars have their own page.
- An element missing for no clear reason? `/xifui hudcheck` lists what each one did last frame.

## Limits

- Four layouts.
- The chat window isn't part of HUD Layout.
- The target's cast bar sits on the target bar and moves with it. Show or hide it on the settings'
  **Windows** page, **On screen**.
