# xifui

A modern interface for XI: Forever Offline, as an Ashita v4 add-on. It works next to XIUI, which already
covers the party list, target bars, hotbars and inventory. xifui replaces the parts XIUI doesn't.

**Done: chat and mouselook.** Still to come: main menus, keybinds, and resolution scaling.

## Chat

- **Tabs:** your own tabs, each showing the channels you pick. Right-click a tab to rename it, change its
  channels or move it. The **+** adds one. Tabs show unread counts, and turn pink for an unread tell.
- **Look:** the game's colour codes are kept, with timestamps, a text shadow, and a background that fades
  when chat is idle.
- **Scrolling:** scroll back freely. A *New lines* button jumps to the newest line.
- **Typing:** **Space** or **/** starts typing, and Enter can too if you turn it on. The game gets no keys
  while you type.
  - The channel stays where you put it. `/p`, `/l`, `/l2`, `/s`, `/sh`, `/y`, `/u` and `/em` switch it
    when sent alone, or send once with text after them.
  - `/t Name` switches to tells to Name. `/r` replies to your last tell.
  - **Up/Down** steps through what you sent before. **Tab** completes names.
- **Right-click a line:** Tell, Invite, Check or Target its sender, or copy the line or the whole tab.
- **Game log:** the game's own log is hidden. NPC dialogue stays there as well, because events show
  their text in it.
- **Japanese text** shows properly (the game's Shift-JIS text is converted to UTF-8).
- **Text files:** chat can be saved to `Ashita\chatlogs\xifui\<character>\<date>.txt` (off by default).
- **Scaling:** text is drawn at its real size for your resolution, not stretched. The size is set for
  1080p and doubles on a 4K screen.

Settings: `/xifui`. To give the game its log back: `/xifui chat off`. All commands: `/xifui help`.

## Mouselook

A camera that handles like WoW or FFXIV.

- **Right button:** hold it and move the mouse to turn the camera. Your character turns with it, even
  standing still.
- **Left button:** drag to look around while your character keeps going its own way. When you let go
  while moving (or start moving later), the camera eases back behind you. A plain left click still
  targets.
- **Both buttons** run forward. The **wheel** zooms, up to 30 yalms.
- **Collision:** the camera comes in front of walls, follows you into doorways, and slides along the
  ground up behind your feet instead of going under it.
- The game's own camera takes over again for events, first person and lock-on.

Settings are on the Camera tab of `/xifui`. To turn it off: `/xifui camera off`.

The camera's distance limit and wall push use memory locations documented by XICamera (Hokuten85, BSD
licence). xifui leaves them alone when another camera tool such as VanaCam already holds them, and puts
them back when it unloads.

## Install

```powershell
tools\install.ps1
```

Then in game: `/addon load xifui`. Load it after other add-ons that change or filter chat.

## Tests

The chat code is tested under LuaJIT, the runtime Ashita uses, without the game:

```powershell
python -m venv .venv
.venv\Scripts\python.exe -m pip install lupa
.venv\Scripts\python.exe tests\run.py
```

## Not yet

- Typing auto-translate phrases (lines that contain them show fine).
- Splitting tabs into separate windows.
