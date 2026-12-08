# Macros 2: design

**Status: built (2026-12-08), all six slices.** The user guide is [Hotbars: macro lines](hotbars.md#macro-lines).
The code is `modules/ui/macrolang.lua`, the pet move table `lib/petmoves.lua` (made by
`tools/gen_petmoves.py`), and the tests `tests/macros_spec.lua`.

The problem, from the Summoner guide on BG Wiki (*The Heretical Art*, "Abilities and Macros"):

- It takes **two macro books**: a hub page, plus one page per avatar. On each page, 10 Ctrl buttons are that
  avatar's Blood Pacts and 10 Alt buttons are the same utility buttons copied again (Release, Astral Flow +
  Conduit, Cure III/IV, two weapon skills, Avatar's Favor, Apogee, Assault, Retreat). Elemental Siphon has
  another page of its own.
- **Every Blood Pact is its own macro**, with the same 4–5 lines each time: put on the BP delay set, send the
  pact, wait, put on the physical / magical / ward set, wait, put the idle set back on. Only the pact's name
  changes, and which set goes on after it.
- **Summons and Release switch pages** (`/macro book 1`, `/macro set N`) so the right avatar's buttons show.

XI:HQ already removes two of these: pet bars follow the avatar, so no page switching is needed, and the
shared commands sit in one strip, not ten copies. What it can't do yet is let the **gear lines** be shared.
So a summoner who wants the guide's gear swaps still needs about one macro per pact.

## What XI:HQ macros are today

- `S.macros['mN'] = { name, text, folder, job, tip, mp, tp, cooldown, follow, sc }`
  ([game.lua](../addon/xihq/modules/ui/game.lua)), edited in
  [macroedit.lua](../addon/xihq/modules/ui/windows/macroedit.lua).
- A press goes through `game.use` (`kind = 'macro'`). That checks `macroBlocked` (MP, TP, cooldown, and with
  *follow*, the recasts of the actions it uses), then calls `runMacro(text)`.
- `runMacro` uses `macroSteps`, which turns the whole text into a schedule at the moment of the press:
  `/wait N` and a trailing `<wait N>` add delay. Lines due now go to `QueueCommand` at once, and the rest go
  to `game.pending`, which `game.tick` sends when they are due. Nothing is evaluated after the press, and a
  run can't be cancelled.
- `/equipset N` sent from a macro comes back through XI:HQ's command hook ([xihq.lua](../addon/xihq/xihq.lua)
  → `gearsets.command`), so XI:HQ's own gear sets work in macros already.

Because XI:HQ sends every line itself, it can **interpret its own directives** before anything reaches the
game. The game only ever sees ordinary commands.

## The proposal at a glance

```
/call Pact <bp.rage.1>               call another macro, with arguments
/slot 3 5                            press hotbar 3, slot 5 (what it shows now)
/if pet=Ifrit and mp>=100            conditions, checked when the line is reached
/elif buff=Astral Flow
/else
/end
/first <ready.3> | <ready.2> | Sic   send the first one that is ready
/gear "BP Physical"                  put on an XI:HQ gear set by name
/stop                                end this run here
<bp.rage.1>  <bp.ward.2>  <bp.astral>  <bp.rage.last>   your avatar's pacts, by position
<ready.2>  <spirit.day>  <pet>                           other placeholders
{Carbuncle: Poison Nails | Ifrit: Punch | *: Assault}   a choice by pet
$1 $2 $*                             a called macro's arguments
/if $1 is physical                   what kind of move an argument is
```

Any line that isn't a directive is sent as it is today. **Every existing macro keeps working as written.**

## 1. Calling

### `/call <name> [args...]`

This runs another macro's lines as part of this run, then carries on with the next line.

- **Name lookup:** by macro name, ignoring case. Quote a name that has spaces: `/call "BP Gear" Punch`.
- **Arguments** are separated by spaces. Quote one that has spaces. Placeholders in them are expanded first, so
  `/call Pact <bp.rage.1>` passes `Poison Nails` when Carbuncle is out. In the called macro, `$1`..`$9` are the
  arguments and `$*` is all of them.
- **Rules:** the called macro's own rules apply (MP, TP, cooldown). If it is blocked, the run stops and says
  why, in one line, exactly as a press would.
- **Waits** in the called macro are part of the run, in order, just as if its lines were pasted in.
- **Renaming** a macro also updates the `/call` lines that name it. If two macros share a name, the editor
  flags any `/call` to that name.

**Why not `/macro`:** `/macro` is the game's own command (`/macro book 1`, `/macro set 3`), so using it would
break players who still type it. `/call` is free in both the game and Ashita.

### `/slot <bar> <n>`

This presses a hotbar slot, using whatever the slot shows **now**: the current job's set, or the pet's row
for a pet bar. `/slot 3 5` means hotbar 3, slot 5. `/slot pet 4` means slot 4 of the first pet bar, and
`/slot pet2 4` means the second pet bar. It goes through `game.use`, the same path as a key press, with the
same checks. If the slot holds a macro, that counts as a `/call` for the limits below.

### Limits (no loops, ever)

- **Call depth: 4.** A macro that calls a macro that calls a macro… stops at the fifth level, with
  `Too many nested calls (Pact).`
- **No cycles:** a macro already on the call stack can't be called again, directly or through `/slot`. The
  run stops with `Pact calls itself.` The editor reports this before you ever press it (section 8).
- There is no `/goto`, `/repeat` or `/loop`. Lines only ever move forward, so a run always ends.

## 2. Conditions

```
/if <condition>
...
/elif <condition>
...
/else
...
/end
```

- A condition is checked **when its line is reached, after the waits above it**, not at the press. So this
  works:

  ```
  /ja "Astral Flow" <me> <wait 1>
  /if buff=Astral Flow
  ```

- Blocks can nest, up to 8 deep. A missing `/end`, a stray `/else`, or an `/elif` after `/else` is an editor
  error, and that macro won't run until it's fixed.
- Combine conditions with `and`, `or` and `not`. `and` binds tighter than `or`, and there are no parentheses
  (keep them short). A value with spaces may be quoted, but needn't be: `buff=Astral Flow and mp>=50`.
- A list means "any of these": `pet=Ifrit,Ramuh`.

| Condition | True when | Read from |
|---|---|---|
| `pet` | any pet is out | `pethotbar.pet()` |
| `pet=Ifrit` | the pet's name (an avatar, a spirit, a jug pet's name) | `pethotbar.pet().name` |
| `head=Valoredge` / `frame=Sharpshot` | the PUP automaton's parts | `S.pet_pup` (packet 0x044) |
| `job=SMN` / `sub=WHM` | your main or support job | `game.me()` |
| `level>=75` | your main job's level | `game.me()` |
| `buff=Astral Flow` | that status is on you (by its name in the game's resources) | `game.buffs()` |
| `mp>=200` `mpp<50` `tp>=1000` `hp<500` `hpp<50` | your MP, MP%, TP, HP, HP% | `game.me()` |
| `pethpp<50` / `pettp>=1000` | your pet's HP% / TP | party / entity data |
| `ready=Apogee` | you know it, its recast is 0, and you have the MP/TP for it (and the pet has it, for a pet move) | `game.recast`, `pethotbar.petHas` |
| `charges>=2` | BST Ready charges | `pethotbar.readyCharges()` |
| `maneuvers>=3` / `maneuvers.Fire>=1` | PUP maneuvers up (all, or one element) | `pethotbar.maneuvers()` |
| `target=enemy` | what you have targeted: `enemy`, `player`, `npc`, `pet`, `me`, `none` | target index → entity kind (`game.isPlayerIndex`...) |
| `skillchain` | your target has a skillchain window open | `skillchain.on(target)` |
| `skillchain=Fusion` / `burst=Fire` | its open chain has that property / bursts that element | `skillchain` |
| `day=Firesday` / `weather=Fire` | Vana'diel day / weather element | game clock, `weather.current()` |
| `$1 is physical` | what kind of move an argument is: `physical`, `magical`, `ward`, `heal`, `astral`, `rage`, `ready` | `lib/petmoves` (section 3) |

**Astral Flow active** is just `buff=Astral Flow`, so it needs no special case.

## 3. Pet-relative placeholders

Placeholders are written in `<...>`, like the game's own `<t>` and `<me>`, and are **expanded when the line
runs**. Anything XI:HQ doesn't know (`<t>`, `<stnpc>`, `<wait 2>` and so on) goes to the game untouched.

### Blood Pacts by position

| Placeholder | Means |
|---|---|
| `<bp.rage.N>` | the current avatar's Nth Blood Pact: Rage |
| `<bp.ward.N>` | the current avatar's Nth Blood Pact: Ward |
| `<bp.rage.last>` / `<bp.ward.last>` | the highest-level one you have learned |
| `<bp.astral>` | the avatar's Astral Flow pact (Searing Light, Inferno, Howling Moon...) |

**The order is fixed per avatar, by the level each pact is learned at. This includes the ones you haven't
learned yet.** So `<bp.rage.3>` for Ifrit is always Burning Strike, at level 10 or at 99, and a key never
changes meaning as you level. Astral Flow pacts aren't counted in the Rage list. A position you haven't
learned yet stops the run with `Ifrit: Rage 5 not learned yet.`

From the server's own data (`sql/abilities.sql`: level, recast 173 = Rage / 174 = Ward, addType 2 = Astral
Flow; its ids come in a block of 16 per avatar):

| Avatar | Rage, in order | Ward, in order |
|---|---|---|
| Carbuncle | Poison Nails, Meteorite, Holy Mist | Healing Ruby, Shining Ruby, Glittering Ruby, Healing Ruby II, Soothing Ruby, Pacifying Ruby |
| Ifrit | Punch, Fire II, Burning Strike, Double Punch, Fire IV, Flaming Crush, Meteor Strike, Conflag Strike | Crimson Howl, Inferno Howl |
| Ramuh | Shock Strike, Thunder II, Thunderspark, Thunder IV, Chaotic Strike, Thunderstorm, Volt Strike | Rolling Thunder, Lightning Armor, Shock Squall |

So `<bp.rage.1>` gives exactly the user's example: Poison Nails, Punch or Shock Strike, depending on who is
out.

**Where the data comes from:** a generated table, `lib/petmoves.lua`, made the same way as
`lib/abilityjobs.lua`. A script reads the server's `abilities.sql` and the pet scripts
(`scripts/actions/abilities/pets/*.lua`) for each move's `attackType` (physical or magical). Each entry
records the avatar, Rage or Ward, level, astral, and kind. The client's resources have the names and
types, but not which avatar owns a pact, or physical versus magical. `pethotbar.petHas(id)` still decides
what you can use **now**.

*Alternative, if the user prefers:* number only the pacts you know today, the same order the pet bar fills
in. That needs no table, but `<bp.rage.3>` would shift when you learn a new pact. **Recommended: fixed order.**

### Other placeholders

| Placeholder | Means |
|---|---|
| `<pet>` | your pet's name |
| `<ready.N>` / `<ready.last>` | BST: your pet's Nth Ready move (in the server's list for that pet, by level) |
| `<spirit.day>` / `<spirit.weather>` | the elemental spirit of today's element, or of the weather (`Fire Spirit`...) |
| `$1`..`$9`, `$*` | a called macro's arguments |

### A choice by pet: `{...}`

```
/pet {Carbuncle: Poison Nails | Ifrit: Punch | Ramuh: Shock Strike} <t>
/gear {Garuda, Ramuh: "BP Magical" | *: "BP Physical"}
```

- Keys are pet names. For an automaton the key is its head (`Valoredge`) or `head/frame`. Several names can
  share one choice, and `*` is the fallback.
- If nothing matches and there's no `*`, the run stops (`No choice for Titan.`).
- An empty choice (`*: ` with nothing after it) skips its line and the run goes on. Example:
  `/equip head {Carbuncle: "Glyphic Horn +1" | *: }`.
- `{{` and `$$` are a literal `{` and `$`, should a line ever need them.

### An unresolved placeholder stops the run

If a placeholder can't be resolved (no pet out, a position not learned, no matching choice), **that line is
not sent and the run stops there**, with one line saying why. That is safer than sending `/pet  <t>` or
putting on damage gear without a pact behind it.

## 4. Shared snippets and `/first`

### Snippets are just macros you `/call`

No new concept is needed. Put the lines you share in a macro (a folder named *Snippets*, say) and `/call` it
with arguments. The Summoner case collapses to one `Pact` macro (Example 1).

*Optional:* add **Only called** to the editor's rules. A macro with it on is hidden from Actions' hotbar
dragging and from the tooltip list, but `/call` still works.

### `/first A | B | C`

This sends the first alternative that is **ready**, then carries on with the next line.

- Each alternative is a single command (`/ja "Apogee" <me>`), a bare action name (the right verb and target
  are filled in, as a hotbar slot does), a placeholder, or a `/call`.
- "Ready" means the same as `ready=`: known, recast 0, enough MP/TP, and for a pet move the pet has it and
  (BST) there is a charge. For a `/call`, it means the macro isn't blocked.
- If none is ready, it says `Nothing ready.` and the run goes on. That one line was simply a no-op.

## 5. Gear-set lines

| Line | Does |
|---|---|
| `/gear "BP Delay"` | puts on the XI:HQ gear set with that name (ignoring case) |
| `/gear 41` | set 41, the same as `/equipset 41` |
| `/gear before` | *(optional)* the set you last put on before this run began, to go back to TP or idle gear |

- `/gear` is turned into `/equipset N` and **queued in line order**, through the same command queue as the
  `/pet` and `/ja` lines. So the delay set always arrives before the pact, and the damage set after it.
  (Calling `gearsets.equip` directly would send its packet ahead of a `/pet` still waiting in the queue.
  Going through the queue keeps the order a native macro has.)
- The editor flags a set name that doesn't exist. `/equip head "Glyphic Horn +1"` and `/equipset N` work as
  they always have.
- `/gear` is one explicit line. XI:HQ never puts on gear by itself when you use a move. See *Left out*.

## 6. Pet bars: moves through a macro *(optional, needs the pet-hotbar session)*

With positions alone, a summoner still needs one small macro per position (`/call Pact <bp.rage.1>` …,
about 14 of them) on a normal hotbar. The pet bars already hold every avatar's pacts, though. So add one
option per job on the Hotbars page:

> **Pet moves run through** [ none | a macro ]

With `Pact` chosen, pressing a pet move on a pet bar runs `Pact` with the move as `$1`, instead of sending
`/pet "Punch" <t>`. The no-pet summon list can do the same through a `Summon` macro. **This is the biggest
saving: every pact of every avatar goes through one macro, and no positional macros are needed.** It lives in
[pethotbar.lua](../addon/xihq/modules/ui/pethotbar.lua) (`local_b510cebb`'s code), so it's built with that
session.

## 7. BST and PUP

| | BST | PUP | DRG |
|---|---|---|---|
| By position | `<ready.N>`, `<ready.last>` | (maneuvers have fixed names) | — |
| Conditions | `pet=CourierCarrie`, `charges>=1`, `pethpp<50` | `head=`, `frame=`, `maneuvers.Fire<1`, `pethpp<50` | `pethpp<50` |
| `/first` | `/first <ready.3> \| <ready.1>` (charge-aware) | `/first Fire Maneuver \| Light Maneuver` | — |
| Choice | `{CourierCarrie: Sic \| *: Fight}` | `{Valoredge: Fire Maneuver \| Sharpshot: Wind Maneuver \| Stormwaker: Ice Maneuver}` | — |
| Move kinds | `$1 is physical` / `magical` from the same server scripts | — | — |
| Through a macro | Ready moves through one gear macro | — | — |

BST Ready moves come from the server's list for the pet you have out (charmed pets vary), ordered by level.
They aren't fixed per family the way avatars are.

## 8. The editor

- **A `?` button** by *Commands* opens a short cheat sheet with the table from *At a glance*. It's terse.
- **Checked as you type.** Under the box goes a list of problems, each with its line number. Click one to put
  the cursor there. A macro with errors won't run (its hotbar slot shows the problem in its tooltip).
  - errors: `/if` without `/end`, a stray `/else` or `/elif`, an unknown condition, `/call` to no macro or to
    two, a call cycle, `$2` with no caller passing it (a warning only), more than 8 nested blocks, a bad
    `/slot` bar or slot
  - warnings: an unknown gear set name, an unknown pet name in `{...}` or `pet=`, `<bp.rage.9>` past the
    list's end for every avatar
- **Preview** (beside **Run**) shows what a press would send **right now**, with your current pet, buffs,
  MP and target, and sends nothing. It shows a timeline:

  ```
  0.0  /equipset 41            (BP Delay)
  0.0  /pet "Punch" <t>        <bp.rage.1> (Ifrit)
  1.0  /equipset 42            (BP Physical)   $1 is physical
  5.0  /equipset 40            (Idle)
  ```

  It also shows the branch taken at each `/if` and where it would stop, and why.
- **The hotbar shows the resolved move.** A macro whose first action resolves to a pet move (the
  `/call Pact <bp.rage.1>` kind) shows that move's name, recast and greyed-out state in its tooltip, and is
  dimmed when it can't be used (no pet, not learned). *Follow* (waiting on recasts) and *In a skillchain:
  from its lines* use the resolved lines, not the raw text.

## 9. Safety

- **One press is one bounded run.** Nothing ever runs without a press: no triggers, no timers that fire on
  their own, no repeats.
- **Lines only go forward.** There is no jump back. Call depth is at most 4, there are no cycles, and
  `/slot` counts as a call.
- **Caps per run:** at most **30 commands sent** and **60 seconds** from the press to the last line. Hitting
  either stops the run with one line.
- **One command per frame**, in order, through the game's command queue (gear lines included). That is no
  faster than typing, and slower than a native macro's lines. The game still refuses a second action while
  one is going, as always.
- **At most 4 runs at once.** Pressing a macro that is still running is ignored, with `Pact is running.` A
  different macro may run alongside it, as native macros can.
- **Runs are cancelled** when you zone, are knocked out, log out, or reload the add-on, and with
  `/xihq stop`.
- **Conditions only read what the UI already shows you** (your stats, buffs, pet, target kind, recasts).

Implementation note: every macro now runs through a small interpreter. Each run is
`{ frames = { { prog, pc, args } }, wakeAt, sent, started }`, and `game.tick` steps each run, at most one
command per frame. A wait right after a line counts from that line. Old macros are unchanged apart from
being one line per frame. `macroSteps` / `runMacro(text)` stay for any caller that has only text.

## 10. Before and after

The guide's macros below are paraphrased line by line. Set letters stand for the guide's equip sets: D = BP
delay, P = physical, M = magical, W = ward, I = idle, FC = fast cast. Counts are estimates from the guide's
layout. Its later pages (Fenrir onwards, Cait Sith, Siphon) were read from a summary.

### Example 1: every Blood Pact (Rage and Ward), every avatar

**Before, one macro per pact.** Carbuncle's Poison Nails:

```
/equipset <D> <wait 0>
/pet "Poison Nails" <t> <wait 1>
/equipset <P> <wait 4>
/equipset <I>
```

Shining Ruby is the same, with `<me>` and the W set after a 2-second wait. Multiply by every pact.

**After, one macro, `Pact`:**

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

- `/pet $1` with no target gets one filled in from the move: `<t>` for a Rage, `<me>` for a Ward, as a hotbar
  slot does.
- With section 6, pressing any pact on the pet bar runs `Pact`. Without it, one line each on a normal
  hotbar, which then works for every avatar:

  ```
  /call Pact <bp.rage.1>
  ```

### Example 2: the two-hour (Astral Flow), every avatar

**Before, one per avatar page.** Carbuncle:

```
/equip head "Glyphic Horn +1" <wait 0>
/ja "Astral Flow" <me> <wait 1>
/pet "Searing Light" <t> <wait …>
/equipset <M> <wait 6>
/equipset <I>
```

**After, one macro:**

```
/if not buff=Astral Flow
/equip head "Glyphic Horn +1"
/ja "Astral Flow" <me> <wait 1>
/end
/call Pact <bp.astral>
```

Pressing it again during Astral Flow skips straight to the pact.

### Example 3: Elemental Siphon

**Before, a page of 8, one per spirit:** cast the spirit, `/ja "Elemental Siphon"`, `/pet "Release"`,
`/macro book 1`, `/macro set 1`, then idle.

**After, one macro:**

```
/ma "<spirit.day>" <me> <wait 7>
/ja "Elemental Siphon" <me> <wait 1>
/pet "Release" <me>
```

`<spirit.weather>` can be used instead, or `{...}` for a choice of your own.

### Counts (estimates)

| | Native (the guide) | XI:HQ today | Proposed, with 6 | Proposed, without 6 |
|---|---|---|---|---|
| Summons | 14 macros, ~70 lines | 14, ~42 (no page lines) | 1, 3 | 14 one-liners + 1, ~17 |
| Blood Pacts (Rage, Ward) | ~88, ~350 | ~88, ~350 | **1, 10** | 1 + ~14 one-liners, ~24 |
| Astral Flow pacts | 10, ~50 | 10, ~50 | 1, 5 | 1, 5 |
| Shared row (Release, AF+AC, cures, WS, Favor, Apogee, Assault, Retreat) | 100 (10 per page × 10), ~290 | strip + 4 gear macros, ~12 | same, ~12 | same, ~12 |
| Elemental Siphon | 8, ~48 | 8, ~32 | 1, 3 | 1, 3 |
| **Total** | **~220 macros, ~810 lines** | **~124, ~490** | **~8, ~35** | **~36, ~60** |

## Left out on purpose

- **Loops, `/goto`, `/repeat`, `/until`, or waiting on a condition.** A run must end, and waits are fixed
  seconds. A "wait until ready, then fire" line is how a macro becomes a bot.
- **Triggers:** nothing runs on an event (a pet out, a buff off, HP low) or on a timer. Only presses run
  macros.
- **Automatic gear per action (GearSwap's model).** Gear changes only where a line says so. It's explicit,
  easy to read, and Preview shows it.
- **Variables, maths, state kept between presses.**
- **Target details beyond its kind** (its HP%, its buffs, its distance). This keeps targeting decisions with
  the player and keeps conditions to what XI:HQ already shows.
- **Native macro books.** `/macro book` and `/macro set` still go to the game, but XI:HQ's macros don't use
  them, and nothing converts between the two.
- **`/call` typed in chat.** *(Cheap to add later through the command hook, if wanted.)*

## Build order (as built)

Each slice is usable on its own, with tests in `tests/macros_spec.lua` (`.venv/Scripts/python.exe
tests/run.py`):

1. **The runner**: the interpreter, `/call`, `/if`, `/stop`, the limits and caps, cancel on zone, `/xihq stop`.
   Old macros unchanged.
2. **Conditions** (section 2) and **`/gear`**.
3. **Placeholders**: `lib/petmoves.lua` generated from the server, `<bp.*>`, `<ready.N>`, `{...}`, `$1`,
   `is`.
4. **`/first` and `/slot`.**
5. **Editor**: the cheat sheet, checks with line numbers, Preview, resolved tooltips on the hotbar.
6. **Pet moves through a macro**, with the pet-hotbar session (`local_b510cebb`).

Docs go in [hotbars.md § Macros](hotbars.md#macros), installed to `D:\XIForeverOffline\Ashita\addons\xihq`.

## Questions for the user

1. Should `/call` be the name (since `/macro` is the game's), or something else?
2. Positions: fixed per avatar, by learn level (recommended), or only the pacts you know?
3. Build section 6 (pet moves through a macro)? It's the largest saving.
4. Keep the optional bits: **Only called**, `/gear before`, `<spirit.*>`?
