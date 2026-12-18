# Windows, menus and the HUD

XI:HQ's own windows, in XIV's look, take the place of the game's menus. Every window can be dragged by
its title bar and resized from the gold corner at its bottom right. **Esc** closes the one on top.

<!-- screenshot: Character window with Armoury Chest open beside it, a slot lit up -->
<!-- screenshot: Actions & Traits, a magic category in tiles, a tooltip showing cost and recast -->

## Windows on keys

| Key | Window |
| --- | --- |
| C | **Character**. Your attributes on a panel to the left. Your gear in two columns on the right, either side of your job's crest, race, nation, rank, title and weapon. Click a slot for other gear for it, double-click to take a piece off, or drag a piece to another slot, to the Inventory or Armoury (takes it off) or onto a hotbar. Drop gear on a slot to wear it. Tabs for **Profile**, **Classes/Jobs**, **Skills**, **Merits** and **Reputation**. |
| I | **Inventory**. Bags as tabs, items as icons. Double-click to use or equip, right-click for more, search every bag. Gear you're wearing has an **E** (or hide it with *Hide equipped*). The order dropdown shows items by **Type**, **Name**, **Level**, **Stack** or **Newest** (a view: nothing moves), and **Sort** has the server merge part stacks in the open bag. **Auto-stack** (in the same dropdown, off to start) merges them when two part stacks of an item turn up, never in a fight, an event or a trade. An item moved into a bag joins a part stack of it there at once; a **Split** stays split. The Mog Safe, Storage and Locker sort only in the Mog House. **Grid / List** in the footer (or **Items shown as** under HUD & Windows > Bags) shows the bag as a list: Item, Type, Lv and Qty headers sort it (click again for the other way), with the Auction House's filters over it. **Move to...** on an item's menu sends it from any bag to any other (Sack to Case straight), or drag it onto a bag's tab; the Mog Safe, Storage and Locker only in the Mog House, the Wardrobes gear only. **Split...** makes a new stack of some of a stack, in the same bag. **Stack +N** in the footer shows up while an item sits in part stacks that could be one (in one bag or across bags you can reach now; N is the slots merging frees): it lists them from every bag, and **Stack all** (or **Stack** on an item's menu) brings them together (into the Inventory when some are there: nothing is moved out of it) and has the server merge them, one request at a time, each waiting for the last to show. Worn, bazaar and traded items are left alone. A bag's merge is the server's sort, so it merges that bag's other part stacks too. |
| None | **Armoury Chest**. A panel beside Character listing everything in your Inventory and wardrobes for the slot you clicked there, under a heading for each bag, what you wear first. Double-click to wear a piece, or drag it onto a slot in Character. Gear is worn from the bag it's in, and stays there when taken off. It opens with Character. |
| P | **Actions & Traits**. Categories down the side, each with its lists: Magic by skill, Weapon Skills by weapon, Job Abilities and Pet Commands by job, then Traits, Mounts, General and [macros](hotbars.md#macros). **Show inactive** (under the categories, off to start) adds what your jobs and weapon can't use now, greyed: drag it onto a hotbar for later. Magic for your main job, support job or both, and a search across all. Click to use, drag onto a hotbar, right-click to set [your own icon](icons.md). |
| M | **Map**. The zone's map, north up, kept on you. Your party, markers and Home Points (crystals) on it. Maps from XIPivot overlays, such as Remapster's, are used as the game uses them. Wheel to zoom, drag to move, the breadcrumb at the top for other areas. Right-click places a marker, removes the one under the mouse, or clears the map; **Open Wide Scan** is there too. |
| J | **Journal**. **Key Items** (grouped and searchable, new ones marked NEW), **Quests** (current and complete, by area) and **Missions**. Pick one for its details. See [The Journal](#the-journal). |
| N | **Synthesis**. See below. |
| - | **System menu**. See below. |

Tooltips say what a double-click will do, or why it can't (wrong job, level too low, in the wrong bag).
Item and key item names and descriptions show the game's own symbols (an element reads as a word:
Fire+20).

## The Main Menu

At the bottom right, as in XIV: seven round buttons, the **inventory grid** and your **gil**. Click a
button for its list, each entry with its key. A button with one entry opens it at once.

| Button | Its list |
| --- | --- |
| Character | Actions & Traits, Character, Skills, Merits, Armoury Chest, Inventory, Gear Set, Currency |
| Duty | Journal, Trust |
| Logs | Reputation, Conquest, Synthesis |
| Travel | Map, Wide Scan |
| Party | Party Members |
| Social | Player Search, Blacklist, Friend List, Linkshells, Bazaar, Auction House |
| System | The [System menu](#the-system-menu)'s entries |

- **Inventory grid**: each bag you carry as blocks of dots, one dot a slot, lit when something is in it.
  Hover for how full it is, click for the Inventory, right-click to pick which bags it shows. It sits
  over the Main Menu and moves with it.
- **Gil**: click for Currency.

With the XIV look imported, the buttons, icons and digits are XIV's.

## The menu bar

XI:HQ's older menu bar is hidden to start: show it in [XIHQ Configuration](settings.md), **HUD & Windows > On Screen**,
**Menu bar**. Its buttons: Character, Inventory, Armoury Chest, Actions & Traits, Journal, Currency, Map,
**More windows**, Native XI Configuration and XIHQ Settings. Hover over a button for its key.

**More windows** lists the windows without a button of their own:

- **Party Members**: the party with jobs, HP/MP and zones, invite by name, leave or disband, dismiss
  trusts, and a **Trusts** page to call them (also **Duty**, **Trust** on the Main Menu). An invite waiting
  for you shows at its top with **Accept** and **Decline**.
- **Synthesis**: recipes by craft with your skill, materials from the Inventory (and what's in other
  bags), results and repeats. Recipes come from the Craftzilla add-on.
- **Social**: tabs **Party Members**, **Friend List**, **Blacklist** and **Player Search**.
  - **Player Search**: the last search's results (the server lists 40 at most). Click a column to sort by it,
    again for the other way; filter by part of a name, job, area or **LFP** (seeking a party). **Near you** lists
    players close by. Hover a player for their search comment, click to target them (when near), right-click for
    their menu. **Search Conditions** opens the Search window: name, job, levels, location (the world, this
    area or a region), race, nation, seeking a party. **Comment** sets your own search comment. `/sea` and
    `/search` search here too.
  - **Blacklist**: add a name or your target, remove, filter. `/blacklist add <name>` and `/blacklist delete
    <name>` work too. A player's right-click menu has **Add to blacklist** (or **Remove**).
  - **Friend List**: PlayOnline keeps it, and XI:HQ can't read it yet: **Open the game's Friend List**.
- **Linkshells**: a tab for Linkshell 1 and 2, and **Your Shells**.
  - **Linkshell 1 / 2**: the shell's name, colour and your rank. The message, and **Edit** to post Linkshell 1's
    if your rank may (the server takes Linkshell 1's only). The shell picks **Who may post**. The members
    online (the server lists 64 at most): rank, job, area; sort, filter. Right-click a member: tell, invite, and as
    your rank allows **Give a pearlsack** / **Make a linkpearl** and **Kick** (their pearl breaks). **Make Linkpearl**
    (a pearlsack or the shell) and **Unequip** at the top. Nothing equipped: your shells, to equip there.
  - **Your Shells**: every linkshell, pearlsack and linkpearl you carry. **Equip 1**, **Equip 2** (from the
    inventory), **Unequip**. A **New Linkshell**: **Create**, with a name and a colour.
  - A linkshell's right-click menu in the Inventory equips it too. `/lsmes`, `/makelinkpearl`, `/breaklinkpearl`
    and `/sack` open this window and ask first.
- **Bazaar**, **Auction House**: see [Trading, shops and the auction house](trading-shops-auction.md).
- **Gear Set**: see [Gear sets](gear-sets.md).

**Currency** lists the server's Currencies 1 and 2 by category, with search and *Show empty*. It's also
a button beside the gil in the Inventory.

## The System menu

**Esc** (with nothing open or targeted) or **-** opens it:

- **XIHQ Configuration**: XI:HQ's settings (also `/xihq`). See [XIHQ Configuration](settings.md).
- **Native XI Configuration**: the game's own settings (sound, display, camera, effects, font colours and
  more) in XIV's style. They're the game's own settings, so changes take effect as if made in its menu.
- **HUD Layout**: see [HUD Layout and scaling](hud-layout.md).
- **Keybinds**: see [Key binds](keybinds.md).
- **XIHQ Help Guide**: these guides in a window, with search (also `/xihq guide`). Links between pages open in
  it; web links open in your browser. Pictures download as you scroll to them; click one to see it larger.
  `/xihq guide pictures off` shows them as links instead, with no downloads.
- **Original Main Menu**: the game's own main menu.
- **Log Out** and **Exit Game** (both ask first).

## On screen

- **HP / MP / TP**, with the **tick timers**: Regen, Refresh and Regain sweep along the HP, MP and TP
  bars toward the next tick and glow as it lands; resting has a ring to the left of the bars. They're
  timed from your HP, MP and TP coming up, as nothing tells the game when a tick is due. Turn each on or
  off in **HUD & Windows > On Screen**, **Tick timers**; move the ring in [HUD Layout](hud-layout.md) (*Tick Timers*).
- The **EXP line** under the bars: your job and level, your support job (`SMN Lv 75 /WHM37`), and EXP or
  limit points. Under SJ Restriction the support job stays, dimmed.
- Your **cast bar**, which counts down your spell and learns how long your casts really take. An item
  shows its name and icon; a ranged attack shows *Ranged Attack*. A use or action the server refuses
  shows no bar.
- The **target bar**: name, a long thin HP bar, level (`Lv 12`, or `??` for notorious monsters), HP %,
  distance, whom it's after, its status effects with timers, and what it's casting above its right end.
- The [party list](party-list.md) (hidden while you're alone), [hotbars](hotbars.md), the
  [Main Menu](#the-main-menu) and the **minimap**.
- The **minimap**: XIV's ring with the compass letters, the camera's cone, your party and markers, the
  weather and Vana'diel's time. The cog locks the compass (north up, or turning with the camera).

## Wide Scan

**Travel > Wide Scan** (or **Open Wide Scan** on the map's or minimap's right-click menu) lists what the server finds around you, in the
game's colours: enemies red, NPCs green, players blue. Tabs by kind, a name search, nearest first or by name,
each row with its distance and way (and an enemy's level). The list shows as dots on the map and minimap for
a while after a scan, and as long as the window is open; the row you pick is ringed white.

**Track** (or double-click a row) follows one: its name, distance and way at the top of the window, ringed gold
on the maps, and pointed to at the minimap's edge when it's beyond the ring. **Stop** ends it. **Scan** asks
again. A Wide Scan picked from the game's own map opens this window too. Turn it off with **Wide Scan in
XIHQ's window** (HUD & Windows > Shops & Trade) for the game's own list. Show or hide the dots with **Wide
Scan results** on the same menus.

Show or hide each in the settings' **HUD & Windows > On Screen**. Move and size them in
[HUD Layout](hud-layout.md).

While one of these is shown, the game's own piece it replaces isn't drawn: your status icons, the target
window (and the box over its command menu with your enemy's HP while you fight), the cast bar and the
compass. Hide XI:HQ's and the game's comes back. The game's party list never shows while XI:HQ is on, even
with XI:HQ's hidden or while you're alone.

The rest of the game's HUD goes too while XI:HQ is on:

- its **macro palette** (Ctrl / Alt): the hotbars take its place. Alt + a number still runs the game's
  own macros. Ctrl + a number is hotbar 3 to start (clear those keys to give the game its Ctrl macros back).
- its **item info** strip under its own item lists: XI:HQ shows the item's tooltip by the mouse instead. In
  an event that asks about an item (a casket's "Obtain this item?"), the item's tooltip sits beside XI:HQ's
  choice box; with a choice left to the game, the game's own strip shows.
- the **title and help line** at the top: only while one of the game's own menus has the focus (its main
  menu, an NPC's trade), as they explain that menu.
- its **connection icon**: the server runs on your PC; if it stops, the game says so in its own box.
- its **command menu**, in any form (Chat / Magic / ... with nothing targeted, Attack / Check on a target,
  Switch Target ... Disengage while you fight): never drawn, and closed as it comes up. The hotbars,
  right-click and XI:HQ's menus do all of it; a right-click menu has its Magic, Abilities and Items (see
  [Magic, Abilities and Items](keybinds.md#magic-abilities-and-items)). A left click on empty ground and an Enter with nothing
  targeted no longer reach the game at all.
- its **K.O.** window: XI:HQ's box near the top shows the time left to be raised (from when you fell; not
  shown if XI:HQ was loaded after) and **Return to Home Point**, which asks first. A Raise or Tractor
  offered shows in it too ("Petpal wishes to cast Raise III on you." when the cast was seen; otherwise
  "Accept revival?"), with **Accept** and **Decline**; the game's own Yes / No box and its help line
  aren't drawn. Declined, the box goes back to waiting; the next offer asks again.
- its **treasure pool** and its Lot / Pass box: never drawn, and closed if they come up. XI:HQ's
  [Treasure Pool](#treasure-pool) takes their place.

**Show the game's own HUD** (same page) draws them all again, to compare. Classic mode (Ctrl+Shift+X)
gives the game everything back.

## Treasure Pool

When something drops, the **Treasure Pool** opens on its own and lists what's in the pool, oldest first:

- each item's icon (hover it for the item's tooltip and who has lotted or passed), its name and a bar with
  the time it has left. An item stays 5 minutes, or until everyone has lotted or passed.
- your lot (or *Passed*) and the best lot so far, with who holds it.
- **Lot** and **Pass** on each item. **Lot All** and **Pass All** do the same for every item you haven't
  lotted or passed yet (Lot All leaves a Rare item you already have). Lot is greyed for a Rare item you
  already have. Passing after lotting takes your lot back.
- When the pool is full (10/10), the next drop pushes out the oldest item that isn't Rare or Ex. That item
  shows *Out on next drop*.

Click its title, or press Esc, to fold it to one line: the count and the time left on the soonest item.
Click the title again to open it. It goes when the pool is empty. It sits under the [Duty Tracker](#the-duty-tracker), or under the
minimap when the Duty Tracker isn't showing. Move and size it in [HUD Layout](hud-layout.md) (*Treasure Pool*).

The game prints finds, lots and results in chat as usual. Nothing is lotted or passed unless you click.
Loaded mid-pool, XI:HQ reads the pool from the game; item times it can't learn show as `—`.

## Targeting

- **Click** someone to target them at once. Clicking an NPC you've already targeted acts on it, as the
  game's second click does (talk, open). Clicking a player or yourself when already targeted opens
  XI:HQ's menu for them. Clicking an enemy you've targeted does nothing (the game would open its command
  menu).
- **Right-click** acts: talk to an NPC, attack an enemy (again to stop), open a door, a player's menu
  (tell, trade, bazaar, check, follow, assist, invite). Gathering points get their tool traded when it's
  in your Inventory.
- **Tab** steps to the next target to the right on screen (with nothing targeted, the nearest): monsters
  to start (see [Targeting order](keybinds.md#targeting-order)). **Ctrl+Tab** cycles everything
  targetable: NPCs, doors, ???, chests, players, party, pets, monsters. Add **Shift** to go left. What each
  goes through, and the key held for the second, are settings: see [Tab filters](keybinds.md#tab-filters).
- **F1** targets you, **F2** to **F6** your party, in the party list's order.
- **Target markers**: an arrow over your target's head and a ring on the ground round it, blue for anyone
  friendly, red for an enemy, gold for a sub-target being picked. Locked on, a small ring turns round its
  chest. With the XIV look imported and on, they're drawn in XIV's art. The **Target markers** settings
  (**Party & Targeting > Targeting**) turn the arrow and ring on or off, add a ring under yourself, and set size and opacity.
  The arrow sits over the top of the model and the ring fits round its body, both read from its bones,
  tails and wings included. Anyone in front of your target, you too, hides the markers they cover, by the
  outline of their pose. The lock ring fades out while most of its target is hidden. On a creature it
  goes round the body, not the wings, and on one that hovers, from its belly up.
- **What a click lands on**: a box by kind, a monster's from its size. A right-click on a body bigger than
  its box, a door or a gate goes to the game, which picks what's there.
- **Enter** opens chat, or confirms on an open menu. With **Use Confirm keybind** on, Enter on a target acts
  on it as a right-click does. See [Key binds](keybinds.md#confirm-key).
- **Esc** closes a game menu first, then XI:HQ's window on top, then drops your target. Fighting or locked on, the same Esc disengages and drops the lock first.

## Zone changes

The windows, HUD and hotbars fade out as you leave a zone and fade back once you're in the next. The
chat stays. Over the loading screen the zone's name shows in gold, with its region above it ("RONFAURE"
over "West Ronfaure"). Through a zone line it fades in as the screen goes black; after a warp or a
teleport, once the new zone is known. The name fades as the zone appears. A Mog House shows its zone
over "Mog House". The name is in XIV's Jupiter when imported, else in Cinzel Decorative when it's
installed (a free font), else a serif.

Turn the fade or the name off, or set how long the name stays once you're in, in **HUD & Windows >
Zone Changes**, or with `/xihq zone`. See [Commands](commands.md).

## The Journal

**J** opens it. Each page has a list on the left and the one you picked on the right.

- **Quests**: pick an area, then **Current** or **Complete**, then a quest. You see its area, its status, and
  the client and summary from the game's own quest log. The number beside each area counts the tab you're on.
  Only quests in the game's own log are listed.
- **Missions**: your current mission in each storyline: your nation, Rise of the Zilart, Chains of
  Promathia, Treasures of Aht Urhgan, Wings of the Goddess, the three add-on scenarios, Seekers of Adoulin and
  Rhapsodies of Vana'diel. You see its mission orders. For Promathia, Adoulin and Rhapsodies you also see
  the chapter and the step you're on.
- **Keys**: with the Journal in front, **Up** and **Down** move through the list and **Left** and **Right**
  switch Current and Complete. The game doesn't get these presses.
- The globe just after the name of the quest or mission you picked opens its wiki page in your browser.
  With a controller, move to it and press **A**.

The text is read from your game's files, so it's the game's own. Where there is none, the Journal says
*No description.* The server sends your quest and mission logs when you change zones. Until then a page
says *Not received yet*.

## The Duty Tracker

On the right side of the screen, under the minimap: your current mission and the quests under way in one area.

- Each entry shows its name in the accent colour, with what to do under it.
- For Promathia, Adoulin and Rhapsodies, the mission's step is also shown.
- The arrows on each heading switch the storyline and the area. Only storylines you've begun and areas with
  quests under way are listed. Your picks are kept.
- Click an entry to open it in the Journal. Its globe button opens its wiki page in your browser.
- **Quests & Duty Tracker** in the settings, **Quests in the Duty Tracker**: how many quests are shown, from 0 to 5.
- **Duty Tracker details** (on by default): off shows only the names, without what to do or the mission's step.
- **Hide finished storylines** (on by default): a storyline whose last mission you've completed leaves the Duty
  List, and the next one shows. The Journal still lists it.
- Hide it with **Duty Tracker** at the top of the settings' **Quests & Duty Tracker** page, or in **HUD & Windows > On Screen**.
- Move it, size it or hide it in [HUD Layout](hud-layout.md), under **Duty**.

## The Moogle

Talk to the Moogle in your Mog House and its menu opens in a XI:HQ window. Click a row, or use the arrow keys
and Enter. Esc goes back a level; the X closes the menu.

- **Storage** lists your bags with how full each is. Pick one and it opens beside the list: the bag on the
  left, your Inventory on the right. Double-click an item, right-click it, or drag it to the other side to
  move the stack across. Items dragged from the Inventory window onto the bag are stored too.
- **Change Jobs** lists Main Job and Support Job, then the jobs with their levels.
- **Delivery Box** has Receive and Send. Each opens the box's eight cells beside your Inventory.
  - Receive: pick a cell, then **Take**, **Drop** or **Return** it to its sender. Drop and Return ask once more.
    Items waiting past the eight cells move in as cells empty.
  - Send: enter the recipient's name and press **OK**. Then double-click items in your Inventory, or enter an
    amount of gil and press **Put in**, and press **Send**. A cell not sent yet can be taken back; a sent one can
    be canceled until it's received.
- **Remodel** lists the house styles by the game's own names. A style the house can't take is greyed. Picking
  one asks Yes or No first.
- **Gardening**: pick a flowerpot and its menu opens in the same window. Examine, Plant Seeds, Feed, Dry,
  Uproot and Harvest, as the pot allows. Dry, Uproot and Harvest ask Yes or No first.
- **Layout**: its menus (Layout, Remove All, Back; for a piece, Move, Remove) and the Mog Safe choice open in
  the same window. Remove All asks Yes or No first. Picking and placing furniture is still the game's own, with
  a short line in the window; Esc there leaves Layout.
- **Open Mog House** opens your house to party and alliance members, and then reads **Close Mog House**.
- Away from your own Mog House, the Moogle's menu (Storage, Delivery Box, Change Jobs) opens the same way.
- **The exit door**: Stay, the area you came from, Change floors, or pick an area (the Mog Garden greyed until
  you can go there).
- Still the game's: the item lists that Layout, Plant Seeds and Feed open.

## Reputation

The Character window's **Reputation** tab shows your fame in each area. XI never sends fame to the
client, so XI:HQ asks the server for it. On XI: Forever Offline this needs the character editor's
server module. Areas it can't learn show as not known.

## Settings

These windows' settings are in [XIHQ Configuration](settings.md): **General** (XI:HQ's windows, Esc and
'-'), **HUD & Windows** (size, XIV look, what's on screen, shops, zone changes), **Keys & Mouse** (clicks and
the cursor), **Chat** (NPC dialogue) and **Party & Targeting** (Tab, target markers, names). **Hide during
events and cutscenes** (On Screen) steps XI:HQ's windows and HUD aside while an event runs; the game's own HUD
stays hidden too.
