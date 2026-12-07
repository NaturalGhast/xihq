# Hotbars

Ten hotbars of twelve slots each, in FFXIV's look. Put spells, abilities, weapon skills, items and
macros on them. They can page through sets, keep a set for each job, and be locked so nothing is
dragged off by mistake.

<!-- screenshot: hotbar 1 with paging arrows and the lock at its left, a recast sweep on one slot and a skillchain glow on another -->

## What's on a hotbar

- **Key label** at the top left of each slot, written as FFXIV does: `1`, `c1` (Ctrl+1), `a1` (Alt+1),
  `s1` (Shift+1).
- An **MP cost** in pink at the bottom left, and an item's count (`x 12`) at the bottom right.
- A **recast sweep** that clears clockwise, with the seconds left.
- A **skillchain glow**: a weapon skill that would close your target's skillchain pulses in the colour of
  what it makes (Fusion, Light...), and a spell that would magic burst it pulses in its element's colour.
  Hover to see which and how long is left.
- Hover over a slot for the action's full tooltip: what it is, its cost, cast and recast times, and its
  description.

## How to set them up

Open the settings (`/xifui`) and go to the **Hotbars** page. Each hotbar has a row:

- **Show**: turns the hotbar on or off. Hotbars 1 and 2 are on to start.
- **Paging**: see [Pages](#pages) below.
- **Layout**: 12x1, 6x2, 4x3, 3x4, 2x6 or 1x12.

Move and size the hotbars in [HUD Layout](hud-layout.md).

## Common tasks

**Put something on a hotbar**
- Drag it from **Actions & Traits** (P), the **Inventory** (I), the **Character** window (a piece of
  gear) or the macro editor, and drop it on a slot.

**Use a slot**
- Click it, or press its key. Hotbar 1's first ten slots are on **1** to **0**. Every other slot has no
  key until you give it one on the **Keybind** page (*Hotbars* group).

**Remove or move a slot**
- Drag it off the bar to remove it, or onto another slot to move it.
- Or right-click it, then **Remove**.

**Lock the hotbars**
- Click the lock at the left of hotbar 1, or turn on **Lock hotbars** on the Hotbars page.
- While locked, nothing can be dragged off or between slots, and right-click has no *Remove*. You can
  still drop actions and items on from their windows.

### Pages

Like FFXIV, there are ten hotbar sets, and each bar shows one of them (its own, to start).

1. Turn on **Paging** for a bar. Bar 1 has it on to start.
2. Arrows and the set's number appear at the bar's left. Click them to step through the sets.
3. To page with keys, give **Next hotbar page** and **Previous hotbar page** a key on the Keybind page.
   They have none to start.

A paged bar's slot keys use whichever set it shows. Turn Paging off and the bar goes back to its own
set.

### A set for each job

**A set for each job and support job** (on to start) gives every main and support job pair its own
hotbars. WAR/NIN and WAR/SAM each keep their own. A pair you play for the first time starts as a copy
of your main job's last set.

- **Support job actions follow the support job** (off to start): spells and abilities only your support
  job has (Utsusemi on WAR/NIN) are kept with the support job wherever you put them. Change support job
  and only those slots change.
- **Copy from**: puts another job pair's hotbars onto the ones you're looking at now.
- **Clear these hotbars**: empties every slot of the set you're looking at. It asks first.

Turn the per-job option off to have one set for every job.

## Tips

- **Hide empty slots** keeps the bars tidy. Empty slots come back while you drag something.
- **Show hotbar numbers** puts each bar's number at its left.
- **Light up skillchains and magic bursts** can be turned off on the Hotbars page.
- A macro can glow in skillchains too: set *In a skillchain* in its editor. See [Macros](macros.md).

## Limits

- Skillchain windows follow the server's rules (a 10 second window that shortens with each step), but
  the timing can be off by a fraction of a second.
- Only bar 1 has slot keys to start. Bars 2 to 10 need keys from the Keybind page.
