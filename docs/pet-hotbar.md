# Pet hotbars: design

How XI:HQ gives summoners, beastmasters, puppetmasters and dragoons a hotbar that follows their pet. The
user guide is [Hotbars: pet bars](hotbars.md#pet-bars); this page is the reasoning behind it.

## The three models

| Model | What it is | For | Against |
|---|---|---|---|
| **A dedicated pet hotbar** | An eleventh bar of its own, only for pets | Simple to explain; its own place in HUD Layout | 12 slots is too few: Ifrit alone has 11 Blood Pacts plus Assault, Retreat and Release. A second one means a twelfth bar, and so on |
| **Extra pet hotbars** | Two or three pet-only bars beside the ten | Room enough | More bars to place, key and turn on; most players use one |
| **Mark any hotbar as a pet bar** | A **Pet** switch on each of the ten bars | Uses what players already know (position, layout 12x1..1x12, slot keys, Show); as many pet bars as wanted; nothing new to place | A bar marked Pet stops showing its job set |

**Recommendation: mark any hotbar as a pet bar, with one marked for you.** It is the user's "assigning
existing hotbars as pet hotbars", and it covers the other two:

- The first time you play a pet job, XI:HQ marks one bar as your pet bar and turns it on: the first bar
  that is off (hotbar 3 to start). That is the "dedicated pet hotbar" a new player sees.
- Want more room? Mark a second bar as Pet. Pet bars are rows of the pet's layout in order: the first pet
  bar shows row 1, the second row 2. Unmark one and its row is kept for when you mark it again.
- On a job with no pet, a pet bar is hidden. It never shows an empty or stale pet row to a WAR.

## What each pet bar holds

Each layout is two rows of 12 (24 slots). The first pet bar shows row 1. When a pet's layout is first made,
its own moves go in; what doesn't fit in row 1 goes in row 2.

### The pet commands: buttons above the bar

The commands every pet of a job shares are the same for every avatar or beast, so they aren't kept per pet:
they are a row of small buttons above the first pet bar, one set per job (the user's call). They are part of
that bar's HUD element, so they move and size with it. They line up with the slots' left edge to start;
**Pet commands align** offers *Left*, *Centre* or *Right* (the user's call).

Each pet bar has its own switch, **Pet commands above Hotbar N** (the first pet bar's on to start, the
others' off). Every pet bar's buttons hold their own (sets `strip`, `strip2`...), so a second set of buttons
starts empty and the player drags commands onto it; the job's commands are filled in once, onto the first
pet bar that has buttons.

| Job | Buttons |
|---|---|
| **SMN** | Assault, Retreat, Release, Astral Flow, Divine Seal (/WHM), Avatar's Favor, Apogee, Mana Cede, Elemental Siphon |
| **BST** | Fight, Heel, Stay, Leave, Sic, Reward, Familiar, Snarl, Spur, Run Wild |
| **PUP** | Deploy, Retrieve, Deactivate, Repair, Overdrive, Maintenance, Role Reversal, Ventriloquy, Tactical Switch, Cooldown |
| **DRG** | Spirit Link, Steady Wing, Deep Breathing, Dismiss, Spirit Surge |

Those you know are placed, once each; they drag on, off and between like hotbar slots. They have no keys.
Turning a bar's buttons off is for players who want the commands on keys:
they then drag them onto any hotbar themselves. Nothing is moved onto the pet bar for them (the user's
call). A pet layout made before the buttons existed loses its shared commands once, when the buttons are on.

### With a pet out

| Job | Row 1, in order |
|---|---|
| **SMN** (an avatar or spirit) | Its Blood Pacts: Rage, then Ward, by level |
| **BST** (jug pet or charmed) | The pet's Ready moves |
| **PUP** (automaton) | The eight maneuvers |
| **DRG** (wyvern) | Restoring Breath, Smiting Breath |

*Blood Pact: Rage*, *Blood Pact: Ward* and BST's *Ready* are menus the game files with the abilities, not
commands: they are never placed, and are taken off a layout that has them.

Only actions you know now are placed. "Known" is the game's own lists: your job abilities, and the pet
abilities the server sends for the pet you have out (that is how a Blood Pact or Ready move appears only
for the avatar or beast that has it).

### With no pet out: hidden, or the summon list

| Job | Row 1 |
|---|---|
| **SMN** | The avatars and spirits you can summon (your Summoning Magic) |
| **BST** | Call Beast, Bestial Loyalty, Charm, Gauge |
| **PUP** | Activate, Deus Ex Automata |
| **DRG** | Call Wyvern |

With no pet out, pet bars are **hidden** to start (the user's call: no bar when there's no pet). **With no
pet out** on the Hotbars page can show the **Summon list** above instead (a layout like any other: kept per
job, editable), or the **last pet, dimmed**.

### When new abilities arrive

A pet learns moves as you level. Each layout remembers which of its pet's actions it has ever placed. A
pet action it hasn't seen before goes in the first empty slot, once. Drag one off and it stays off.

## A layout for each pet

| Job | A layout per | Key | Why |
|---|---|---|---|
| **SMN** | avatar and spirit | `SMN:Ifrit`, `SMN:Fire Spirit` | Each has its own pacts |
| **BST** | pet name | `BST:CourierCarrie`, `BST:Forest Hare` | A jug pet's name is its jug: one family, one set of Ready moves. A charmed pet's name is its monster, so each kind of monster keeps its own. |
| **PUP** | head and frame | `PUP:Valoredge/Sharpshot` | The head and frame decide the role (melee, ranged, mage). A new head and frame starts from your last layout with that head |
| **DRG** | the wyvern | `DRG:wyvern` | There is one |
| each job | no pet | `SMN:none`, `BST:none` ... | The summon list (when shown) |

The job in the key is the pet job you have: your main job, else your support job (WAR/BST charming, or
/DRG). A /BST charm and a BST charm share `BST:<monster>`.

**Copy from** puts another pet's layout on the one you see now; **Reset** builds the default again. Pet
layouts are separate from the job sets: a pet bar's slots are never in your WAR/NIN set, and Clear these
hotbars leaves them alone.

### Why not by family for charmed pets, or by attachments for PUP

- **BST families**: the client doesn't name a monster's family. The set of Ready moves comes close, but it
  grows with the pet's level, so the key would change as you level. By name is stable. A family's
  monsters share their moves, so **Copy from** one is quick.
- **PUP attachments**: a set changes a slot at a time while you tune it, and the attachments change what
  the automaton does by itself more than what you press. The head and frame are what change your buttons.

## When the bars switch

| Event | What happens |
|---|---|
| Summon, call or charm a pet | The pet bars show that pet's layout (made the first time it is seen) |
| Pet released, dies or despawns | Pet bars hide (or the summon list, or the last pet dimmed) |
| A pet's name shows up late (it spawns before its name loads) | Read each frame; switches when the name is known |
| Job or support job change | Pet bars show or hide; the pet job may change (WAR/BST to SMN) |
| Zoning | The pet is read again after the zone; nothing is lost |
| PUP: head or frame changed | The game sends the new set (packet 0x044); the next Activate shows its layout |

The bars read the pet once a frame (a few calls). No packet is needed for SMN, BST or DRG.

## On each slot

- **Ready charges** (BST): the number of charges at the slot's top right on Sic and every Ready
  move, from Ready's recast (each charge 30 s, 3 at most). Zero: the slot dims.
- **Maneuvers** (PUP): how many of that element's maneuver are up (1 to 3) on its slot.
- **No pet**: a pet move (Blood Pact, Ready move, a command) dims while no pet is out or the pet doesn't
  have it now. Pressing it is still allowed (the game says why it can't).
- **Recasts**: as on every slot. Blood Pacts share Rage's or Ward's timer; Ready moves share Ready's.

## Keys

A pet bar uses its own bar's slot keys: mark hotbar 3 as Pet and hotbar 3's keys press the pet's slots. No
new keys to learn, and a player who wants pet actions on 1-0 marks hotbar 1. The Keybind page is unchanged.

## Icons

Pet slots are ordinary slots (`kind = 'pet'` or `'ja'`), so the default icons planned for actions (one per
ability id) show on them when they arrive, and **Set icon...** works now.

## Where the data comes from

| What | From |
|---|---|
| Pet ability ids, names, kinds, recast timers | The game's own resources: `GetAbilityById` (Type 2 pet commands, 6 / 9 Blood Pacts, 10 Ready) |
| What you know now | `IPlayer:HasAbility` and `IPlayer:HasPetCommand` (the server's 0x0AC lists, which follow the pet out) |
| Your pet, its name | `IEntity:GetPetTargetIndex(you)`, then `GetName` and `GetRenderFlags0` for "really there" |
| Summons you know | `GetSpellById`, Summoning Magic (skill 38), `HasSpell` |
| Ready charges | Ready's recast timer (`IRecast`), 30 s a charge |
| Maneuvers up | Your status icons (300-307: Fire to Dark Maneuver) |
| Automaton head and frame | Packet 0x044 (PUP's job data): head at 0x08, frame at 0x09; their names from the items 0x2000 + id |

## Built

`modules/ui/pethotbar.lua` holds all of the above: which bars are pet bars, the layouts, the defaults, the
switching, badges and dimming. The hotbar files call it in a few places (`hotbars.lua`: a pet bar's set and
its slots; `windows/hotbar.lua`: hide, badge, dim, the buttons' room above the first pet bar; the Hotbars
page: the Pet switch and the pet block). `windows/petstrip.lua` draws the buttons. Tests:
`tests/pethotbar_spec.lua`, and a draw test in `tests/ui_spec.lua`.
