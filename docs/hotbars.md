# Hotbars and macros

Ten hotbars of twelve slots each. Put spells, abilities, weapon skills, items and your own macros on
them. They page through sets, keep a set for each job, and lock so nothing is dragged off by mistake.
With a gamepad, the [cross hotbar](controller.md#cross-hotbar) does the same on L2 and R2.

<!-- screenshot: hotbar 1 with the page chevrons at its left and the lock at its right, a recast sweep on one slot and a skillchain glow on another -->

## What's on a hotbar

- **Key label** at the top left of each slot: `1`, `c1` (Ctrl+1), `a1` (Alt+1), `s1` (Shift+1).
- An **MP cost** in pink at the bottom left, and an item's count (`x 12`) at the bottom right. With none
  left the slot greys out.
- A **recast sweep** that clears clockwise, with the seconds left.
- A **red tint** while it can't be used: short of MP or TP, or your target is beyond a spell's or
  ability's reach (ranged weapon skills too; melee ones aren't checked).
- A **skillchain glow**: a weapon skill or pet move that would close your target's skillchain pulses in
  the colour of what it makes (Fusion, Light...), and a spell that would magic burst it pulses in its
  element's colour. Hover to see which and how long is left.
  - Pet moves open and close chains too: Blood Pacts, Ready moves and automaton weapon skills, from your
    pet or a party member's. Wyvern breaths don't chain.
  - Your spells open and close chains under Chain Affinity or Azure Lore (blue magic) and Immanence
    (elemental magic); a helix's next step waits 5 seconds. Wild Flourish and Konzen-ittai start a
    chain too. With Aftermath on, an aeonic weapon skill opens with Light or Darkness first.
  - Only spells a burst helps light up: damage spells, and enfeebles (more accuracy on a burst). Cure I–VI
    light only on an undead target, on servers with an [undead list](servers.md#your-servers-undead-list);
    Curaga and enhancing magic never do. Blue magic lights only under Burst Affinity or Azure Lore.
- Hover over a slot for the action's tooltip: what it is, its cost, cast and recast times, and its
  description.

## Setting them up

`/xihq`, then **Hotbars > Hotbars**. Each hotbar has a row:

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
- **Gear with charges** (a Warp Ring): the first press equips it, the next uses it while worn. Its slot
  shows the charges left and a recast sweep: the reuse time, and once worn, the wait before it can be
  used. A macro with `/item "Warp Ring" <me>` shows the same sweep. With no charges left, worn, it greys out.
  Its tooltip (also in the Inventory and Armoury) says *Ready*, *Next use 12:34*, *Equipped: ready in 8*
  or *Ready 10 after equipping*, with *Charges 9/10*, and under it the item's reuse and equip wait
  (*Reuse 20h*, *Equip wait 10s*). Worn, it's also on the right-click **Items** list
  on yourself, with its wait.
- **Gear sets**: drag one from the Gear Set List. See [Gear sets](gear-sets.md).

**Use a slot**
- Click it, or press its key. The first ten slots of hotbar 1 are on **1** to **0**, of hotbar 2 on
  **Shift+1** to **0**, of hotbar 3 on **Ctrl+1** to **0**. Every other slot has no key until you give it
  one in **Keys & Mouse > Keybinds** (*Hotbars* group).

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

## Bring over your XIUI hotbars

If you played with XIUI, XI:HQ can copy its hotbars over. The first time a character with XIUI hotbars
loads in, XI:HQ offers it once. Later: **Settings > Hotbars > Hotbars > From XIUI**, or `/xihq import xiui`.

- Every job and support job XIUI has bars for comes over to that job pair's set, bar for bar. A bar XIUI
  keeps for any support job fills your other sets for that job too.
- Spells, abilities, weapon skills, pet commands and items come over by name. `/equip` slots become the
  item: XI:HQ equips gear itself.
- Every XIUI macro, on a bar or only in XIUI's macro palette, becomes an XI:HQ macro in a folder named
  XIUI, its lines as they are (add-on and server commands such as `/squad` included). An action aimed at a special target (`<stpc>`,
  `<p1>`, a name) becomes a one-line macro, so the target is kept.
- A slot's own icon in XIUI comes too, set on the action or the macro, so it shows wherever that is
  placed. Pictures are copied into `Ashita\config\addons\xihq\icons\XIUI`; an item's icon is the game's.
  An action or macro with an icon of yours keeps it. Item slots show their own picture.
- A job pair you already have hotbars for asks first: **Merge** (fill empty slots only), **Replace** (clear
  the set first) or **Skip**.
- XIUI's crossbar comes over to the [cross hotbar](controller.md#cross-hotbar) of the same job pair: its
  own slots to set 1, its crossbar palettes to sets 2 to 8.
- Not brought over, and listed when you import: pet palettes, XIUI palettes other than the one it had up,
  anything the game doesn't know by name, and icons that can't come over.

XI:HQ only reads XIUI's files and never changes them.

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
left edge. They're the same for every avatar or beast, and move and size with the bar. **Pet commands
above** on the Hotbars page puts them above any hotbar instead (above a bar that isn't a pet bar, they hide
with no pet out as the pet bars do).

| Job | Buttons (those you know) |
|---|---|
| SMN | Assault, Retreat, Release, Astral Flow, Divine Seal (/WHM), Avatar's Favor, Apogee, Mana Cede, Elemental Siphon |
| BST | Fight, Heel, Stay, Leave, Sic, Reward, Familiar, Snarl, Spur, Run Wild |
| PUP | Deploy, Retrieve, Deactivate, Repair, Overdrive, Maintenance, Role Reversal, Ventriloquy, Tactical Switch, Cooldown |
| DRG | Spirit Link, Steady Wing, Deep Breathing, Dismiss, Spirit Surge |

Click one to use it. Drag them on, off and between, as hotbar slots. They have no keys: to press them with
keys, set **Pet commands above** to *None* and drag the commands onto any hotbar yourself (they aren't put
on the pet bar for you). **Pet commands align** sets *Left*, *Centre* or *Right* over the slots.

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
or *Last pet, dimmed*), **Pet commands above** (a hotbar, or *None*), **Pet commands align**, **Copy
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

4. Press **Run** to try it. **Close** when done.

**Saving**: there is no Save button. Macros save by themselves as you type, about a second after
you stop, and at once when you close the editor, open another macro, change zones, log out or reload
XI:HQ. **Saved** next to **Close** means it's on disk (**Saving** means it will be in a moment).

**Waits**: a line `/wait 2` holds the rest of the macro for 2 seconds. Or end a line with `<wait 2>`
to wait after that line.

**On a hotbar**: drag the macro's tile from the Macros page onto a slot, or drag the icon at the top of
the editor.

**Renaming** a macro renames the `/call` lines in your other macros that call it (unless another macro
still has the old name).

**Edit it from a hotbar**: right-click its slot and pick **Edit macro**, or Ctrl+click it. Pet bars and the
pet command buttons work the same way. The editor opens on that macro, or comes to the front if it's already
open.

### Folders

- **+ New folder** adds one. Right-click a folder's heading to **Rename** it, **Move up** / **Move down**,
  or **Delete folder** (its macros go to *General*).
- Drag a macro onto a folder's heading to file it there, or right-click the macro and pick a folder.

### Tooltip, cost and cooldown

In the editor:
- **Tooltip**: a line saying what the macro does. It shows when you hover over it on a hotbar. Colour
  words with tags: `[red]Big heal[/]`, `[#ff8800]any colour[/]`, `[fire]an element's colour[/]`. Names:
  red, green, blue, yellow, gold, orange, pink, purple, white, grey, and the eight elements. `[br]` starts a
  new line; `[[` is a plain bracket.
- **MP** / **TP**: what it needs. On a hotbar it dims when you're short, and pressing it then does
  nothing (the chat says why).
- **Cooldown (s)**: seconds after it runs before it can run again. The hotbar counts it down.
- **Range**: yalms. With your target farther than that, the slot is tinted red and pressing it does
  nothing (the chat says why). With no target it runs. For a range inside the lines, use `distance`.
- **Wait on its actions' recasts**: it won't run while a spell or ability it uses (`/ma`, `/ja`, `/pet`,
  `/ws`) is still recasting.

### Tie a macro to a job

- **Job**: *Any job*, your main job, your support job, or any one job. A macro tied to a job shows that
  job on its tile.
- With **Support job actions follow the support job** on, a macro tied to your support job moves with
  that job, as its spells and abilities do. See [Job locking](#job-locking-a-set-for-each-job).

### Light it up in skillchains

**In a skillchain** tells the hotbars when this macro would close your target's skillchain or burst it.
Choose *From its lines* (its first weapon skill, pet move or spell), a weapon skill property, or a spell element.
*Off* turns it off.

### Macro lines

XI:HQ reads these lines itself, so the game never sees them. Any other line is sent to the game as written.
Hover **?** beside *Commands* in the editor for a short list.

| Line | Does |
|---|---|
| `/wait 2`, or `<wait 2>` at the end of a line | waits 2 seconds before the next line |
| `/call Pact Punch` | runs the macro named *Pact*. Inside it, `$1` is `Punch`, `$2` the next word, `$*` all of them. Use quotes for a name with spaces |
| `/slot 3 5`, `/slot pet 4`, `/slot pet2 4` | presses that hotbar slot, using whatever it shows now |
| `/if ...` `/elif ...` `/else` `/end` | runs lines only when a condition holds. A condition is checked when its line is reached |
| `/first Apogee \| Mana Cede` | sends the first one that's ready: learned, off recast, with the MP/TP it needs |
| `/gear "BP Delay"`, `/gear 41`, `/gear before` | puts on a gear set by name or number. `before` is the set you wore before the macro started |
| `/stop` | ends the macro here |

**Conditions** can be combined with `and`, `or` and `not`. A list such as `pet=Ifrit,Ramuh` matches any of
its names.

- `pet` (any pet out), `pet=Ifrit`, `head=Valoredge`, `frame=Sharpshot`
- `job=SMN`, `sub=WHM`, `level>=75`
- `buff=Astral Flow`
- `mp`, `mpp`, `tp`, `hp`, `hpp`, `pethpp`, `pettp`, compared with a number: `>=`, `>`, `<=`, `<`, `=`, `!=`
- `distance` (to your target, in yalms; no target: never holds): `/if distance<=20`
- `ready=Apogee`, `charges>=2` (BST Ready charges), `maneuvers>=3`, `maneuvers.Fire<1`
- `target=enemy`, `player`, `npc`, `pet`, `me` or `none`
- `skillchain` (your target has a skillchain open), `skillchain=Fusion`, `burst=Fire`
- `day=Firesday`, `weather=Fire`
- `$1 is physical`, `magical`, `ward`, `heal`, `astral`, `rage` or `ready`: what kind of pet move it is

**Placeholders** are filled in when their line runs:

| Placeholder | Becomes |
|---|---|
| `<bp.rage.1>`, `<bp.ward.2>` | your avatar's first Blood Pact: Rage, second Ward... |
| `<bp.rage.last>`, `<bp.ward.last>` | the newest one you've learned |
| `<bp.astral>` | its Astral Flow pact |
| `<ready.1>`, `<ready.last>` | your pet's Ready moves (BST) |
| `<pet>` | your pet's name |
| `<spirit.day>`, `<spirit.weather>` | the elemental spirit for today's day or the weather |
| `{Carbuncle: Poison Nails \| Ifrit: Punch \| *: Assault}` | a choice by pet. `*` matches any other pet. An empty choice skips the line |

Blood Pacts are numbered in the order each avatar learns them, and the numbers count pacts you haven't
learned yet. So `<bp.rage.3>` is always Ifrit's Burning Strike. A position you haven't learned stops the
macro.

`{...}` works anywhere on a line, gear included:

```
/equip head {Carbuncle: "Glyphic Horn +1" | *: }
/gear {Garuda, Ramuh: "BP Magical" | *: "BP Physical"}
```

A `/pet`, `/ja` or `/ma` line without a target gets one, the same way a hotbar slot picks it: `<t>` for a
Rage, `<me>` for a Ward.

**Example: one macro for every Blood Pact.** Name it *Pact*:

```
/gear "BP Delay"
/pet $1 <wait 1>
/if $1 is physical
/gear "BP Physical" <wait 4>
/elif $1 is magical
/gear "BP Magical" <wait 6>
/else
/gear "BP Ward" <wait 2>
/end
/gear "Idle"
```

Then, on the Hotbars page under *Pet bars*, set **Blood Pact moves run through** to *Pact*. Every pact on
your pet bars now runs through it. Or put `/call Pact <bp.rage.1>` on an ordinary hotbar slot, and it
fires whichever avatar is out. *Ready moves run through* does the same for BST, and *Summons run through*
for SMN's summon list, with the summon as `$1`. These lists scroll; type to search them, and use Up / Down and
Enter to pick.

**The editor**:

- **Problems** under the box are listed by line; click one to go to its line. Red ones keep the macro from running (its slot greys
  out): a line the game would refuse (bad syntax, over 255 characters), a call to a missing macro, calls
  that come back around (A calls B, B calls A) or go more than 4 deep, and a wait over 60 seconds. Orange
  ones are warnings, and the macro still runs: a /command that isn't the game's (an add-on's, or a typo), a
  line without a `/` (it goes out as chat), waits that add up past 60 seconds, and more than 30 commands.
- **Preview** shows what a press would send right now, with your current pet, buffs and target, and where
  it would stop. It sends nothing.
- On a hotbar, hovering a macro that uses these lines shows **A press sends:** and the commands it would
  send right now. If it would stop (no pet out, a pact not learned yet) or has a red problem, it's greyed
  out and the tooltip says why (**Won't run:**, or **Then stops:** after what it would send first).

**Limits**:

- One press runs the macro once. Nothing repeats, and nothing runs unless pressed.
- Lines go out one per frame, in order.
- A macro can call another up to 4 deep, and can't call itself.
- One run sends at most 30 commands and lasts at most 60 seconds. At most 4 macros run at once, and a
  macro still running ignores another press.
- Zoning or being knocked out ends any running macro. `/xihq stop` ends them all.
- With `/xihq debug` on, `xihq-debug.log` gets a line for each command a macro sends (call depth and seconds
  since the press), each `/if` branch and `/first` pick, and how the run ended.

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
- The game's own macro palettes: Ctrl+1 to 0 are hotbar 3's to start, so only its Alt palette (and Ctrl
  keys you clear on the Keybind page) still reach the game.

## Limits

- Only bars 1 to 3 have slot keys to start (slots 1 to 10). The rest need keys from the Keybind page.
- XI:HQ's macros are separate from the game's macro books. They're kept in XI:HQ's settings, not the
  game's files.
- Skillchain windows follow the server's rules (a 10 second window that shortens with each step), but
  the timing can be off by a fraction of a second.
