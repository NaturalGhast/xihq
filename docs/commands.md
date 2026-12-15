# Commands

Every command starts with `/xihq` (or the short `/xui`). `/xihq help` lists them in game. `/xifui`, the
name before 0.9.0, still works through the beta.

## Everyday

| Command | Does |
| --- | --- |
| `/xihq` | Opens the settings ([XIHQ Configuration](settings.md)). |
| `/xihq guide` | The XIHQ Help Guide: these guides in a window, with search. Also in the System menu. |
| `/xihq guide pictures on` / `off` | The XIHQ Help Guide's pictures, downloaded as you scroll to them, or links only. |
| `/xihq off` / `on` / `toggle` | All of XI:HQ off and back on: classic mode. Same as **Ctrl+Shift+X**. |
| `/xihq ui on` / `off` | XI:HQ's own windows and HUD. Off: the game's own menus. On also brings back a HUD left hidden. |
| `/xihq chat on` / `off` | The chat window. Off gives the game its chat log back. |
| `/xihq chat shadow glyph` / `band` / `none` | The chat text's shadow: under each letter (the default), one soft bar behind each line, or none. With no word, says which is on. |
| `/xihq native on` / `off` | Show or hide the game's own chat log while XI:HQ's chat is on. |
| `/xihq camera on` / `off` | Mouselook. |
| `/xihq keys wow` / `game` | Movement keys: A/D turn and Q/E strafe, or the game's own. |
| `/xihq controls [movement\|camera on\|off]` | Movement and camera modes on a server other than XI: Forever Offline's (off until turned on, warned). Alone: how they're set. [More](camera-and-jump.md#on-other-servers) |
| `/xihq server [reset \| auto \| list \| <profile>]` | The server XI:HQ sees, the rules it uses there and what it learned. `reset`: forget what was learned. A profile name or `auto`: pick the rules. [More](servers.md) |
| `/xihq others [ask on\|off \| always on\|off]` | Other add-ons that draw what XI:HQ draws (XIUI, Minimap, tparty, distance, ...). Alone: which are loaded and which XI:HQ turned off, and the prompt about them. `ask off`: never ask. `always on`: turn them off whenever XI:HQ loads. What XI:HQ turned off stays off (classic mode and unloading XI:HQ too) until loaded by hand. Plugins (Minimap) are never unloaded: take them out of the startup script. |
| `/xihq import xiui` | Bring over your XIUI hotbars: every job pair it has, Merge or Replace where you have bars already. See [Hotbars](hotbars.md#bring-over-your-xiui-hotbars). |
| `/xihq hudlayout [1-4]` | Opens HUD Layout. With a number, switches to that saved layout. `/xihq hud` works too. |
| `/xihq win <name>` | Shows or hides one window: `character`, `inventory`, `actions`, `system`, `party`, `target`, `parameters`, `hotbar1` to `hotbar10`, `menubar`, and the others by their id. |
| `/xihq zone [fade on\|off] [title on\|off\|show\|seconds]` | Zone changes: the fade out and in, and the zone name while loading. `title 2` keeps it 2 seconds once you're in; `title show` shows it for where you are now. |
| `/xihq gains [on\|off\|test\|seconds]` | Pop-ups for items, gil and points you get. `test` shows a few; `6` keeps each 6 seconds. Placed in HUD Layout. |
| `/xihq stop` | Stop every macro running. ([Macro lines](hotbars.md#macro-lines).) |
| `/xihq targetmark [on\|off \| arrow\|ring\|self on\|off \| size 0.5-2 \| opacity 0.1-1 \| probe]` | The arrow over your target and the ring round it (also in Settings, Party & Targeting > Targeting). `self on` adds a ring under you. `probe` shows the size, height and ground the markers use for your target. |
| `/xihq pad [on\|off]` | Controller mode on (Gamepad mode) or off (Mouse mode). Alone: the mode, and whether a pad is in use. See [Controller](controller.md). |
| `/xihq jump [on\|off] [emote on\|off]` | Whether Space jumps (off: Space opens the chat line), and with the `/jump` emote. See [Camera and jump](camera-and-jump.md). |
| `/xihq target game on\|off` | **Use the game's targeting**: Tab, Shift+Tab and the controller's D-pad left / right do the game's own targeting, in its own order. Off (the default): XI:HQ's, by screen side. Clicking someone still targets them. Also in Settings, Party & Targeting > Targeting. |
| `/xihq target tabself on\|off` | Whether Tab, with nothing targeted, starts on you (as the game's own left / right do). Off (the default): the nearest. |
| `/xihq target padself on\|off` | The same for the controller's D-pad left / right. |
| `/xihq target self on\|off` | Whether a left or right click in the world can land on your own character. Off (the default): it goes to whoever is behind you. The party list, F1 and `<me>` always target you. Also in Configuration, Windows. |
| `/xihq cursor` | Puts the mouse cursor back when it's missing or blank. |
| `/xihq cursor size [n\|auto]` | The mouse cursor's size: Auto sizes it with the HUD, `150` at 150% of that. Alone: the size now. Also in Configuration, Windows: Size, with **Game's cursor** to use the game's own instead (for cursor mods). |
| `/xihq cursor hover [on\|off]` | Hover cursors (talk, interact, attack over NPCs and enemies) on or off. Alone: the cursor settings now. Also in Configuration, Windows: Size. |
| `/xihq camfeel [pivot game\|char] [give on\|off] [steer autorun\|keys] [smooth s] [height y] [lock on\|off]` | How the camera follows and steers: orbit the game's look-at (the default) or the character, a little give when you start and stop running, steer with auto-run or the game's keys, how smoothly it follows (0 to 0.5 s), how far the camera is raised or lowered (-1 to 1.5 yalms; also the Camera height slider), and the lock-on (also H). |

## Updates

XI:HQ checks GitHub's releases once a day and says when a newer one is out. It installs only when you
ask, unless you turn on automatic installs. Also in Configuration, Updates.

| Command | Does |
| --- | --- |
| `/xihq update` | Downloads the newest release, checks its checksum, installs it and reloads XI:HQ. Your settings are kept. |
| `/xihq update check` | Checks now. |
| `/xihq update rollback` | Puts back the version you had before the last update. Works in safe mode too. |
| `/xihq update auto on\|off` | Installs updates by itself, though never in a fight or a cutscene. Off by default. |
| `/xihq update daily on\|off` | The daily check. Off: XI:HQ never goes online. |
| `/xihq update beta on\|off` | Whether pre-releases count. On during the beta. |

## Social

| Command | Does |
| --- | --- |
| `/sea [all] [job] [level or 30-40] [race] [nation] [name]` | Searches in [Social](windows.md#the-menu-bar)'s Player Search. Without `all`: your area. `/search` too. |
| `/blacklist [add\|delete <name>]` | The Blacklist tab; with a name, adds or removes it. |
| `/seacom` | Your search comment, on Player Search. |
| `/lsmes [text]` / `/ls2mes` | The linkshell message in [Linkshells](windows.md#the-menu-bar); with text, ready to post. |
| `/makelinkpearl` / `/makelinkpearl2` | Asks to make a linkpearl from Linkshell 1 or 2. |
| `/breaklinkpearl <name>` / `/sack <name>` | Asks to kick a member, or to change their rank. |

## Wiki

| Command | Does |
| --- | --- |
| `/wiki <words>` | Opens the wiki's page of that name in your web browser. If the wiki has none, BG Wiki's page; if neither has one, the wiki's search. |
| `/wiki` | The wiki's main page. |
| `/wiki <t>` | Your target's page. Also `<bt>`, `<st>`, `<pet>`, `<p1>`-`<p5>` and the others the game knows. Players have none. |
| Right-click, **Wiki** | On an item (Inventory, Armoury Chest), an action (Actions & Traits), or a monster or NPC (on the target bar): its page, or a search if there's no page of that name. |
| Globe button | On the quest or mission picked in the [Journal](windows.md#the-journal), and on each [Duty Tracker](windows.md#the-duty-tracker) entry: its page, or a search. |
| `/xihq wiki site classic\|bg\|ffxiclopedia\|horizon\|custom` | Which wiki: the Classic FFXI wiki (the default), BG Wiki, FFXIclopedia, the HorizonXI wiki, or your own (set its addresses in Configuration, Wiki). |

## Gear sets

These are the game's own commands. XI:HQ answers them for sets you've changed in its Gear Set window.

| Command | Does |
| --- | --- |
| `/equipset N` | Puts on gear set N. |
| `/lockstyleset N` | Locks your look to set N. |

## Troubleshooting

| Command | Does |
| --- | --- |
| `/xihq debug` | Turns logging on or off: keys, camera, event dialogue, packets, fonts. Writes `Ashita\logs\xihq-debug.log`. Stays on across a reload until turned off. |
| `/xihq safe on\|off` | Safe mode from the next load: XI:HQ loads but runs nothing. Holding **Shift** while it loads does the same for that load. Also turns on by itself after a load that froze or crashed the game. |
| `/xihq patches on\|off` | From the next load, XI:HQ doesn't change the game's code. Turns off hiding the game's menus, the facing hold while backing up, camera collision and zoom past 6 yalms, and the jump's landing test. |
| `/xihq hudcheck` | What each HUD element did last frame, to find why one is missing. |
| `/xihq entities [yalms]` | Every entity slot near you (15 yalms unless given): name, render and spawn flags, to the debug log. To find what a click misses. |
| `/xihq statuscheck` | The status effects XI:HQ sees on you and your party. |
| `/xihq export actions` | Writes every spell, ability, weapon skill, trait, general action and your mounts to `Ashita\config\addons\xihq\actions.json`, each with the key its icon is kept by. For the icon tools. |
| `/xihq inputstate` | What the game believes is held (mouse buttons, keys, cursor), for a stuck input. |
| `/xihq menu` | Prints the name of the game menu that's open. |
| `/xihq report` | Opens the report for a game menu XI:HQ doesn't cover yet (with **Help find unsupported menus** on); with more than one waiting, the **Unsupported Menu Reporter** (also in the System menu). |
| `/xihq menugap shots off` / `on` | No screenshots of unsupported menus this session (a full disk); the reports still come. |
| `/xihq camtrace [seconds]` | Logs what the game does to the camera every frame. |
| `/xihq perf [seconds]` | Times XI:HQ for 20 seconds (2 to 120): how long a frame takes, how much of it is XI:HQ's, and the parts that cost the most, in milliseconds a frame. A short summary in chat; every part, with its worst frame, in the debug log (written even with `/xihq debug` off). `/xihq perf stop` ends it early. For a low frame rate: stand where it's slow, then run it. |

## For development

`/xihq lsprobe`, `/xihq talkprompt`, `/xihq facetest`, `/xihq jumptest ...` and `/xihq dumpgame` are research tools.
They write to the debug log or to files, and some change the game's memory while they run. You won't
need them to play.
