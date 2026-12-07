# Macros and the macro editor

xifui's macros are lists of commands, sent in turn. You can make as many as you like, file them in
folders, and drag them onto hotbars. Each macro can have a tooltip, an MP or TP cost, a cooldown, and a
job it belongs to.

<!-- screenshot: Actions & Traits on the Macros page, two folders, a macro open in the Macro editor beside it -->

## How to open it

- **P** opens **Actions & Traits**. Pick **Macros** at the bottom of the list on the left.
- Click a macro to open it in the **Macro** editor, a window of its own.

## Common tasks

**Make a macro**
1. On the Macros page, click **+ New macro**. The editor opens.
2. Give it a **Name**.
3. Write its **Commands**, one per line, for example:

   ```
   /ja "Provoke" <t>
   /wait 1
   /ma "Cure" <me>
   /p Pulling <t>!
   ```

4. Press **Run** to try it. Changes are saved as you go. **Close** when done.

**Wait between lines**
- A line that says `/wait 2` holds the rest of the macro for 2 seconds.
- Or end a line with `<wait 2>` to wait after that line.

**Put it on a hotbar**
- Drag the macro's tile from the Macros page onto a hotbar slot. You can also drag the icon at the top
  of the editor.

**Folders**
- **+ New folder** adds one. Right-click a folder's heading to **Rename** it, **Move up** / **Move down**,
  or **Delete folder** (its macros go to *General*).
- Drag a macro onto a folder's heading to file it there. You can also right-click the macro and pick a
  folder.

**Give it a tooltip and rules**
In the editor:
- **Tooltip**: a line describing what the macro does. It shows when you hover over it on a hotbar.
- **MP** / **TP**: what it needs. On a hotbar it dims when you're short, and pressing it then does
  nothing (the chat says why).
- **Cooldown (s)**: seconds after it runs before it can run again. The hotbar counts it down.
- **Wait on its actions' recasts**: the macro won't run while a spell or ability it uses (`/ma`, `/ja`,
  `/pet`, `/ws`) is still recasting.

**Tie it to a job**
- **Job**: *Any job*, your main job, your support job, or any one job. A macro tied to a job shows that
  job on its tile.
- With the hotbars' *Support job actions follow the support job* on, a macro tied to your support job
  moves with that job, as its spells and abilities do. See [Hotbars](hotbars.md).

**Light it up in skillchains**
- **In a skillchain** tells the hotbars when this macro would close your target's skillchain or burst
  it. Choose *From its lines* (its first weapon skill or spell), a weapon skill property, or a spell
  element. *Off* turns it off.

## Tips

- **Run** in the editor always runs the macro, even when it's short of MP or on cooldown. Use it to
  test.
- A deleted macro's number is never reused, so a hotbar slot never turns into a different macro.
- The game's own macro palettes still work: Ctrl and Alt keys that aren't bound in xifui go to the
  game.

## Limits

- xifui's macros are separate from the game's macro books. They're kept in xifui's settings, not the
  game's files.
- Skillchain highlights follow the server's timing closely, but not exactly (about 3 to 10 seconds per
  window).
