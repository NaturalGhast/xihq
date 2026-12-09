# Playing on another server

XI:HQ was built and tested on XI: Forever Offline first. By default it counts some things the way that server
does them:

- **Skillchains**: when the window opens and closes, and which pairs make Light II and Darkness II.
- **Resting and regen**: how often a heal or a Regen, Refresh or Regain tick comes.
- **Cast bars**: how much later than its listed time a spell lands.
- **The level cap** on the EXP bar.
- **Tables made from the server's files**: weapon skill and pet move properties, monster levels, spell
  durations, ability levels and recasts, monster move times, which monsters are undead.
- **Cure on undead**: Cure damages an undead target and can burst, so the hotbars light it for a burst.
  Only XI: Forever Offline's undead list is built in; elsewhere a profile
  [brings its own](#your-servers-undead-list).

Other servers can differ. XI:HQ keeps these as a set of rules for each server, called a profile.

## Which rules are used

XI:HQ looks at the `--server` address the game was started with. That is all it reads, and nothing is sent
anywhere.

| Started for | Rules |
| --- | --- |
| This PC, when XI:HQ runs from XI: Forever Offline's Ashita, or a co-op visit set up by its launcher | XI: Forever Offline |
| A server XI:HQ knows (CatsEyeXI) | That server's |
| Any other address | LandSandBoat (the defaults most private servers run) |
| No `--server` (the live game, through PlayOnline) | Retail |

Another server on this PC counts as any other address. On the live game, XI:HQ keeps to what common retail add-ons
do: no searches of its own, no server queries; Auto-stack at most every 2 seconds (as Windower's Treasury) and repeated
synthesis 17 seconds apart at least (as Windower's Craft).

To pick other rules, open Settings, then **General > Server**, or type `/xihq server <name>`. The choice is kept for
that server. **Auto** goes back to the detected rules.

| Profile | Changes |
| --- | --- |
| `forever` | XI: Forever Offline's. The rest and level cap come from its own settings files. |
| `lsb` | LandSandBoat's defaults. Monster levels come from `/check` only, Cure never lights for a burst (no undead list), and fame isn't asked. |
| `era` | Like `lsb`, with a level cap of 75. Skillchain tips say "likely". Ability levels, listed recasts and spell durations are hidden. |
| `horizon` | Like `era`, with HorizonXI's skillchain window: 1 to 6 seconds after the last weapon skill. |
| `retail` | Like `lsb`, with retail's spell durations (helixes 90 seconds) and monster levels by name, both shown as likely, and retail's automaton weapon skills. |

Some values aren't confirmed for every profile. `/xihq server` lists them under "Not confirmed here".

## What XI:HQ learns

On every server but XI: Forever Offline, XI:HQ measures what it can see while you play:

- how long each of your spells and items takes to cast,
- the time between resting ticks, and between Regen, Refresh and Regain ticks,
- the skillchains you make, and the ones that fail while the window should be open.

Once it has enough of a kind (5, or 3 casts of a spell), it uses them in place of the profile's values.
Samples far from the rest, like a tick missed at full HP, are left out. If most predicted skillchains fail,
skillchain tips say "likely".

On XI: Forever Offline the rules are the server's own, so XI:HQ only shows what it measured.

`/xihq server` shows the server, the rules and what was learned. `/xihq server reset`, or **Clear** on the
Server page, forgets what was learned on this server.

What's learned is kept in `Ashita\config\addons\xihq\servers\learned\`, one file per server.

## Your own profile

Put a file in `Ashita\config\addons\xihq\servers\`, named for the profile (`myserver.lua`), then
`/addon reload xihq`:

```lua
return {
    label = 'My Server',
    base = 'era',                       -- start from forever, lsb, era, horizon or retail
    hosts = { 'play.myserver.net' },    -- the --server addresses that pick it on Auto
    rules = {
        sc_open = 1,                    -- seconds after a weapon skill before the next can chain
        sc_close = 6,                   -- seconds the window lasts (from that weapon skill)
        sc_step = 1,                    -- seconds less each step of a chain
        sc_level4 = true,               -- Light + Light, Darkness + Darkness make Light II, Darkness II
        mb_window = false,              -- seconds to burst after a skillchain (false: as long as the window)
        rest_tick = 10,                 -- seconds between resting ticks
        rest_first = 2,                 -- ticks before the first heal
        regen_tick = 3,                 -- seconds between Regen, Refresh and Regain ticks
        regen_min = 2.5, regen_max = 4, -- the regen beat is learned between these
        level_cap = 75,
        cast_lag = 0.7,                 -- seconds a cast lands after its listed time
        cure_undead = true,             -- Cure on an undead target damages it and can burst
    },
    data = {                            -- true, 'soft' (shown as likely) or false (hidden)
        wsprops = true,                 -- weapon skill properties
        mobskills = true,               -- monster move times
        spelldur = false,               -- spell durations
        abilityinfo = false,            -- ability levels and recasts
        moblevels = false,              -- monster spawn levels
        undead = false,                 -- which monsters are undead (for Cure bursts)
    },
    uncertain = { 'sc_step' },          -- shown as "Not confirmed here"
    source = 'Where the values come from.',
}
```

Leave out anything that matches the base. The file can only hold values: it can't run anything.

### Your server's undead list

Cure lights for a burst only on monsters XI:HQ knows are undead. Monster ids differ between servers, so
XI:HQ's own list is used on XI: Forever Offline only. For a LandSandBoat server whose files you have, make its
list with Python, from the XI:HQ repository, naming the profile and the server's folder:

```
python tools/gen_undead.py "Ashita\config\addons\xihq\servers\data\myserver\undead.lua" "C:\path\to\server"
```

It reads only `data\ecosystems.yaml` and the zones' `mobs.yaml`. Then `/addon reload xihq`. `/xihq server`
shows where the undead list comes from, and whether Cure bursts on undead.

A file named like a built-in profile (`lsb.lua`) changes that one.

To share a profile, open a pull request on [GitHub](https://github.com/NaturalGhast/xihq) adding it to
`M.PROFILES` (and its address to `M.KNOWN`) in `addon/xihq/lib/serverprofile.lua`, with a link to where the
values come from.
