# The party list

Your party, as XIV shows it: each member's job, name, HP, MP and TP gauges, and their status effects.
Click someone to target them, right-click for party actions, or press F1 to F6.

It's hidden while you're alone, and shows once anyone joins, a Trust too, or while your pet is out
(**Solo with a pet**, on to start). **Pets** turns the pet rows off. Both are in **Party & Targeting > Party List**. The game's own party window
never shows while XI:HQ is on.

<!-- screenshot: party list with three members, one TP gauge gold and glowing, status icons to the right of each row -->

## What's on it

- A **PARTY** (or **FULL PARTY**) header, and the party leader marked **L**.
- Each member's **job icon** in a frame of their role's colour: blue for tanks (PLD, RUN, NIN), green
  for healers (WHM, SCH, RDM, GEO), red for the rest. With the XIV look imported it carries a XIV
  job glyph, otherwise the job's name.
- Their **slot number**, **level** and **name**. Trusts' names are pale green. Members in another zone
  are dimmed.
- A long thin **HP** bar and a short **MP** bar under the name, with their numbers.
- **Status effects** to the right, with their time left (for members in your zone). A status whose icon
  can't be loaded shows as a lettered tile.
- A thin **TP gauge** under the statuses, with its thirds marked (1000, 2000). At 1000 it turns gold and
  glows: a weapon skill is ready. Hover over it to see how far off one is.
- **What they're casting**, on the right of their name's line over a thin gauge: the spell, item or
  weapon skill, red *Interrupted* when cut short. Only for members near you: the server sends no one
  else's.
- **Pets** under their owners: the pet's name and HP. Your own pet also shows MP and TP, and its ability
  timers (Blood Pact: Rage and Ward, Ready and its charges, Repair, Spirit Link...) while they recast.
  With no pet out while one recasts, a dim *No pet* row holds them. Click a pet's row to target it.
- The member you've targeted has a glowing icon.
- In an alliance, the other parties show below as small lists (**ALLIANCE B**, **C**).

## Common tasks

**Target someone**
- Click their row.
- Or press **F1** (you) or **F2** to **F6** (the others, in the list's order). Change these keys on the
  Keybind page. See [Key binds](keybinds.md).

**Party actions**
Right-click a row:
- **Yourself**: Magic, Abilities, Items, Leave party, Disband (when you lead), Dismiss all trusts.
- **A member**: Magic, Abilities, Items, Send tell, Trade, View bazaar, Check, Follow, Assist, and
  Promote to leader and Kick from party when you lead.
- **A trust**: Magic, Abilities, Items, Check, Follow, Assist, Dismiss.
- **Magic**, **Abilities** and **Items** list what you can cast or use on that one, by category (Cure,
  Protect, a Potion...). Shown only for someone in your zone and in sight. See
  [Magic, Abilities and Items](keybinds.md#magic-abilities-and-items).

**Move, size, show or hide it**
- Move and size it in [HUD Layout](hud-layout.md).
- Show or hide it on the settings' **Party & Targeting > Party List** or **HUD & Windows > On Screen**. HUD Layout shows its
  box even while you're alone.

**Only your own status effects**
- **Only your status effects** (**Party & Targeting > Party List**): each row shows only the effects you gave
  that member. Off: all of theirs.

## More party tools

**Party** on the [Main Menu](windows.md#the-main-menu) opens **Party Members**: the party with jobs,
HP/MP and zones. It also lets you invite by name, leave or disband the party, dismiss trusts, and call
trusts from its **Trusts** page (**Duty**, **Trust** on the Main Menu opens that page).

**Invites**
- A party or alliance invite opens a box with **Accept** and **Decline**. Its X puts the box away;
  the invite then waits at the top of Party Members. Typing `/join` or `/decline` works too.

## Tips

- If a status is missing, `/xihq statuscheck` lists the effects XI:HQ sees on you and your party.
- The target bar has the same kind of right-click menu: Attack, Magic, Abilities, Items or Check for
  enemies, Talk or Trade for NPCs.

## Limits

- Status effects on other members come from what the server sends about your party. Timers on them
  are counted from each spell's base duration, so they can be off when a duration is extended.
