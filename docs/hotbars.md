# Hotbars and macros

Ten hotbars of twelve slots each. Put spells, abilities, weapon skills, items and your own macros on
them. They page through sets, keep a set for each job, and lock so nothing is dragged off by mistake.

<!-- screenshot: hotbar 1 with the page chevrons at its left and the lock at its right, a recast sweep on one slot and a skillchain glow on another -->

## What's on a hotbar

- **Key label** at the top left of each slot: `1`, `c1` (Ctrl+1), `a1` (Alt+1), `s1` (Shift+1).
- An **MP cost** in pink at the bottom left, and an item's count (`x 12`) at the bottom right. With none
  left the slot greys out.
- A **recast sweep** that clears clockwise, with the seconds left.
- A **skillchain glow**: a weapon skill that would close your target's skillchain pulses in the colour of
  what it makes (Fusion, Light...), and a spell that would magic burst it pulses in its element's colour.
  Hover to see which and how long is left.
- Hover over a slot for the action's tooltip: what it is, its cost, cast and recast times, and its
  description.

## Setting them up

`/xihq`, then the **Hotbars** page. Each hotbar has a row:

- **Show**: turns the hotbar on or off. Hotbars 1 and 2 are on to start.
- **Paging**: see [Pages](#pages).
- **Layout**: 12x1, 6x2, 4x3, 3x4, 2x6 or 1x12.

The bars are centred on their slots, so hotbar 1's slots line up with the bars above it. Move and size
the hotbars in [HUD Layout](hud-layout.md). A bar you've moved stays put; **Default** there puts it back.

## Common tasks

**Put something on a hotbar**
- Drag it from **Actions & Traits** (P), the **Inventory** (I), the **Character** window (a piece of
  gear) or the macro editor, and drop it on a slot.
- To set up another job's bars, tick **Show inactive** under the categories in Actions & Traits. Actions
  you can't use now show greyed, and drag onto hotbars all the same.

**Items and gear**
- Drag an item from the Inventory or another bag's window (the Armoury Chest, the Character window, the
  Moogle's Storage) onto a slot. Only items you can use go on; others say *That can't be used.*
- An item is used on you, unless it can go on an enemy (your target) or on a player you've targeted.
- With none left the slot greys out and its key does nothing.
- **Gear** equips when pressed, in the first slot it fits. It greys out while it isn't in your
  Inventory or wardrobes.
- **Gear with charges** (a Warp Ring): the first press equips it, the next uses it while worn.

**Use a slot**
- Click it, or press its key. Hotbar 1's first ten slots are on **1** to **0**. Every other slot has no
  key until you give it one on the **Keybind** page (*Hotbars* group).

**Remove or move a slot**
- Drag it off the bar to remove it, or onto another slot to move it.
- Or right-click it, then **Remove**.

## Edit mode and the lock

The lock at the right end of hotbar 1 switches between editing the hotbars and using them.

- **Unlocked (edit mode)**: drag slots off to remove them, drag them between slots, and right-click for
  **Remove**. The hotbars start unlocked.
- **Locked**: slots stay where they are, so nothing is dragged off by mistake in a fight. Right-click
  has no *Remove*. You can still drop actions and items on from their windows.

Click the lock to switch. Its tooltip says *Hotbars locked* or *Hotbars unlocked*. **Lock hotbars** on the
Hotbars page is the same setting.

## Pages

There are ten hotbar sets, and each bar shows one of them (its own, to start).

1. Tick **Paging** for a bar on the Hotbars page. Bar 1 has it on to start.
2. A pair of chevrons appears at the bar's left, with the set's number between them. The upper one is
   **Next hotbar page**, the lower one **Previous hotbar page**.
3. To page with keys, give **Next hotbar page** and **Previous hotbar page** a key on the Keybind page
   (*Hotbars* group). They have none to start. The keys page every bar that has Paging on.

A paged bar's slot keys use whichever set it shows. Turn Paging off and the bar goes back to its own
set.

## Job locking: a set for each job

The hotbars are locked to your job: change job and they change with you.

**A set for each job and support job** (on to start) gives every main and support job pair its own
hotbars. WAR/NIN and WAR/SAM each keep their own. A pair you play for the first time starts as a copy
of your main job's last set. Turn it off to have one set for every job.

- **Support job actions follow the support job** (off to start): spells and abilities only your support
  job has (Utsusemi on WAR/NIN) stay with the support job wherever you put them. Change support job and
  only those slots change.
- **Copy from**: puts another job pair's hotbars onto the ones you're looking at now.
- **Clear these hotbars**: empties every slot of the set you're looking at. It asks first.

With the support job option on, who an action belongs to: a spell, the jobs that learn it; a job
ability, its job; a macro, the job you give it in its editor ([Tie a macro to a job](#tie-a-macro-to-a-job));
anything else, your main job.

## Pet bars

A hotbar marked **Pet** follows your pet: summon Ifrit and it shows Ifrit's Blood Pacts, call a jug pet and
it shows that pet's Ready moves. Each pet keeps its own layout.

<!-- screenshot: hotbar 3 as a pet bar with Ifrit out: Assault, Retreat, Release, Astral Flow as buttons above, his Blood Pacts on the bar -->

- **Your pet bar**: the first time you play SMN, BST, PUP or DRG (main or support job), the first hotbar
  that's off becomes your pet bar and is turned on. The chat says which.
- **Mark another**: tick **Pet** for a bar on the Hotbars page. A second pet bar shows the pet's second row,
  and so on. A pet bar uses its own bar's keys, place and layout.
- **With no pet out**, and on other jobs, pet bars are hidden. To keep a pet bar up with no pet, set
  **With no pet out** on the Hotbars page to *Summon list* (the table below) or *Last pet, dimmed*.

**Pet commands above the bar**

The commands every pet of your job shares are small buttons above your first pet bar, lined up with its
left edge. They're the same for every avatar or beast, and move and size with the bar.

| Job | Buttons (those you know) |
|---|---|
| SMN | Assault, Retreat, Release, Astral Flow, Divine Seal (/WHM), Avatar's Favor, Apogee, Mana Cede, Elemental Siphon |
| BST | Fight, Heel, Stay, Leave, Sic, Reward, Familiar, Snarl, Spur, Run Wild |
| PUP | Deploy, Retrieve, Deactivate, Repair, Overdrive, Maintenance, Role Reversal, Ventriloquy, Tactical Switch, Cooldown |
| DRG | Spirit Link, Steady Wing, Deep Breathing, Dismiss, Spirit Surge |

Click one to use it. Drag them on, off and between, as hotbar slots. They have no keys: to press them with
keys, turn off **Pet commands above Hotbar N** on the Hotbars page and drag the commands onto any hotbar
yourself (they aren't put on the pet bar for you).

Each pet bar has its own **Pet commands above Hotbar N** switch: the first pet bar's is on to start, the
others' off. Turn one on and its buttons start empty: drag commands onto them (the drop space shows while
you drag). **Pet commands align** sets *Left*, *Centre* or *Right* over the slots.

**What's on the pet bar to start**

| Job | Pet out | No pet out (Summon list) |
|---|---|---|
| SMN | The avatar's Blood Pacts: Rage, then Ward | The avatars and spirits you can summon |
| BST | The pet's Ready moves | Call Beast, Bestial Loyalty, Charm |
| PUP | The maneuvers | Activate, Deus Ex Automata |
| DRG | Restoring Breath, Smiting Breath | Call Wyvern |

Only what you know is placed. A pet move you get later (a new Blood Pact) goes in the first empty slot,
once: drag one off and it stays off.

**A layout for each pet**: each avatar; each BST pet by name (a jug pet, or a kind of monster you charm);
each automaton head and frame; the wyvern; and one for no pet out on each job. Drag and drop on a pet bar as
on any bar. Clear these hotbars doesn't touch pet bars.

**On the slots**
- BST: the Ready charges left on Sic and each Ready move (3 at most, one each 30 s).
- PUP: how many of each maneuver are up.
- Pet actions grey out with no pet out, or when your pet doesn't have the move.

**On the Hotbars page** (*Pet bars*): which pet's layout is showing, **With no pet out** (*Hide*, *Summon list*
or *Last pet, dimmed*), **Pet commands above Hotbar N** for each pet bar, **Pet commands align**, **Copy
from** another pet, and **Default** to start
this pet's layout again.

The design and the reasons: [Pet hotbars: design](pet-hotbar.md).

## Macros

Macros are lists of commands, sent in turn. Make as many as you like, file them in folders, and drag
them onto hotbars. Each one can have a tooltip, an MP or TP cost, a cooldown, and a job it belongs to.

<!-- screenshot: Actions & Traits on the Macros page, two folders, a macro open in the Macro editor beside it -->

### Where they are

- **P** opens **Actions & Traits**. Pick **Macros** at the bottom of the list on the left.
- Click a macro to open it in the **Macro** editor, a window of its own.

### Make a macro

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

**Waits**: a line `/wait 2` holds the rest of the macro for 2 seconds. Or end a line with `<wait 2>`
to wait after that line.

**On a hotbar**: drag the macro's tile from the Macros page onto a slot, or drag the icon at the top of
the editor.

### Folders

- **+ New folder** adds one. Right-click a folder's heading to **Rename** it, **Move up** / **Move down**,
  or **Delete folder** (its macros go to *General*).
- Drag a macro onto a folder's heading to file it there, or right-click the macro and pick a folder.

### Tooltip, cost and cooldown

In the editor:
- **Tooltip**: a line saying what the macro does. It shows when you hover over it on a hotbar.
- **MP** / **TP**: what it needs. On a hotbar it dims when you're short, and pressing it then does
  nothing (the chat says why).
- **Cooldown (s)**: seconds after it runs before it can run again. The hotbar counts it down.
- **Wait on its actions' recasts**: it won't run while a spell or ability it uses (`/ma`, `/ja`, `/pet`,
  `/ws`) is still recasting.

### Tie a macro to a job

- **Job**: *Any job*, your main job, your support job, or any one job. A macro tied to a job shows that
  job on its tile.
- With **Support job actions follow the support job** on, a macro tied to your support job moves with
  that job, as its spells and abilities do. See [Job locking](#job-locking-a-set-for-each-job).

### Light it up in skillchains

**In a skillchain** tells the hotbars when this macro would close your target's skillchain or burst it.
Choose *From its lines* (its first weapon skill or spell), a weapon skill property, or a spell element.
*Off* turns it off.

## Your own icons

Spells, abilities, weapon skills, general actions and macros can show a picture of your own instead of
their glyph, on the hotbars too.

- On a **hotbar slot** or in **Actions & Traits**: right-click, then **Set icon...**
- In the **macro editor**: click the macro's icon at the top left (dragging it still puts it on a
  hotbar).
- **Reset icon** on the same right-click menu puts the glyph back.

The pictures live in your own icons folder, `Ashita\config\addons\xihq\icons`, and **Import image...**
in the Icon window copies them in. All of it: [Your own action icons](icons.md).

## Tips

- **Hide empty slots** keeps the bars tidy. Empty slots come back while you drag something.
- **Show hotbar numbers** puts each bar's number at its left.
- **Light up skillchains and magic bursts** can be turned off on the Hotbars page.
- **Run** in the macro editor always runs the macro, even when it's short of MP or on cooldown. Use it
  to test.
- A deleted macro's number is never reused, so a hotbar slot never turns into a different macro.
- The game's own macro palettes still work: Ctrl and Alt keys that aren't bound in XI:HQ go to the game.

## Limits

- Only bar 1 has slot keys to start. Bars 2 to 10 need keys from the Keybind page.
- Gear with charges shows no charges or reuse time on its slot.
- XI:HQ's macros are separate from the game's macro books. They're kept in XI:HQ's settings, not the
  game's files.
- Skillchain windows follow the server's rules (a 10 second window that shortens with each step), but
  the timing can be off by a fraction of a second.
