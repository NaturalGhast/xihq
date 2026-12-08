# Discord post: XI:HQ 0.9.1 patch notes (draft)

> **Post this once the 0.9.1 release is up** at github.com/NaturalGhast/xihq/releases. The links don't work
> while the repo is private.

Three messages, posted in a row. Each is under Discord's 2000-character limit. Copy what's inside each fence.

Pictures come from the promo-media session. Attach each to the message it's listed under. They are never
committed to the repo.

## Message 1

Attach: the pet in the party list image.

````text
# XI:HQ 0.9.1
-# Beta update · XI: Forever Offline on Ashita v4

**From 0.9.0:** download `xihq-0.9.1.zip` from <https://github.com/NaturalGhast/xihq/releases> and replace your `Ashita\addons\xihq` folder, then `/addon reload xihq`. Settings are kept. Needs Ashita 4.3 or newer. It's the last update by hand: from 0.9.1 on, XI:HQ updates itself.

## Updates in game
XI:HQ checks GitHub's releases once a day and says when a new one is out. `/xihq update` downloads it, checks its checksum, installs it and reloads. Settings are kept.
- `/xihq update rollback` puts the last version back, even in safe mode
- `/xihq update auto on` installs by itself, never in a fight or a cutscene. Off by default
- `/xihq update daily off`: XI:HQ never goes online

## Skillchains with pets
- **Blood Pacts, Ready moves and automaton weapon skills** now open and close chains, from your pet or a party member's. Your weapon skills light to close a pact's chain, and pacts on the pet bar and in macros light as closers, so a summoner chains with their avatar either way. Wyvern breaths don't chain
- **Burst** lights only on spells a burst helps: damage spells, and enfeebles (more accuracy). Cure I–VI light only on an undead target; Curaga and enhancing magic never do

## Pets
- **Your pet in the party list**, under you: HP, MP, TP and its ability timers (Blood Pact: Rage and Ward, Ready and its charges, Spirit Link, Repair and Deploy). It shows when you're solo too. Party members' pets sit under them
- **Pet hotbars**: the shared pet commands (Assault, Retreat, Fight, Heel, Deploy...) as buttons above the hotbar you pick
- Blood Pacts and Ready moves can run through a macro, the move as `$1`
````

## Message 2

Attach: the Treasure Pool image, the casket number box image, the Auction House filters image.

````text
## Smarter macros
- New lines: `/if` `/elif` `/else` `/end`, `/call` another macro with arguments, `/first A | B` (the first one that's ready), `/gear "Set"`, `/slot 3 5`, `/stop`
- Conditions on pet, gear, job, level, buffs, MP, TP, HP, Ready charges, maneuvers, target, distance, day and weather, and your target's skillchain: `/if skillchain=Scission`, `/if burst=Fire`
- Blood Pacts by position (`<bp.rage.3>`), a choice by pet (`{Ifrit: Punch | *: Assault}`), `<spirit.day>`
- A **Range** rule, and colour in tooltips: `[fire]Flaming Crush[/]`
- The editor marks problems by line (click one to go to it) and shows what a press would send now. Renaming a macro renames the calls to it
- Edit a macro from its hotbar slot: right-click, or Ctrl+click

## Loot
- **Treasure Pool** in XI:HQ's own window: each item's time left, the best lot and who holds it, Lot and Pass, **Lot All** and **Pass All**. Esc folds it to one line. Nothing is lotted unless you click
- **Treasure Caskets**: XI:HQ's own number box, every combination from 10 to 99 on a grid. The lock's hints rule combinations out in red; chances left and Give Up beside it. The item choice is XI:HQ's too, with each item's tooltip
- Any event choice that names an item shows its tooltip on hover

## Auction House
Browse filters by level, job and **My race**, and for sale only. Click a column to sort. **All browsed** searches every category you've opened. The filters are kept.

## Safer loading
- **Safe mode**: if a load freezes, the next one starts safe and says where it stopped. Or hold Shift as it loads
- `/xihq patches off` runs XI:HQ without changing the game's code
- Each load is logged in `Ashita\logs\xihq.log`
````

## Message 3

````text
## Also new
- **Mog House**: Remodel, Gardening and Layout menus in XI:HQ's Moogle window, and Open / Close Mog House
- **Raise and Tractor** offers in XI:HQ's box, naming who cast it when seen
- **Party invites**: Accept or Decline in a box; one you put away waits in Party Members. Break up party is now Disband
- **Inventory**: order by type, name, level, stack or newest; **Sort** merges part stacks; Auto-stack if you want it
- **Gear sets on hotbars**: drag one from the Gear Set List, and give it an icon
- A hotbar slot turns red while your target is out of its reach
- Regen, Refresh and Regain ticks sweep along their bars
- Each party member's cast on their row
- The EXP line shows your support job
- Your name over your head: shown, hidden in cutscenes, or hidden. Everyone's can hide in cutscenes
- Target markers and click areas sized to each body, tails, wings and pets included. Anyone in front of your target, you too, hides the markers they cover. The lock ring fades out while its target is mostly hidden, and goes round a creature's body, not its wings
- Esc in a fight: disengage, then drop the lock, then the target
- First load offers the XIV look import and a theme
- `/xihq server`: rules for other servers: skillchain windows, ticks, level cap. The undead list for Cure bursts is built in for XI: Forever Offline; elsewhere a profile can bring its own

## Changed
- The jump's height and timing are set by design. `/xihq jump` only turns the emote on or off
- XI:HQ no longer unloads plugins (Minimap). Take them out of your startup script instead
- Needs Ashita 4.3 or later

## Fixes
- Mouselook no longer stops at the screen's edge on a fast swipe
- The HUD no longer blocks a window's close button
- A chat tab opens at its newest lines
- Timed NPC lines stay in the talk box

Report bugs: <https://github.com/NaturalGhast/xihq/issues>
````
