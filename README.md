# xifui

A modern interface for XI: Forever Offline, as an Ashita v4 add-on. It works next to XIUI, which already
covers the party list, target bars, hotbars and inventory. xifui replaces the parts XIUI doesn't.

**Phase 1: chat.** Phases 2 to 4 cover main menus, keyboard and mouse, and resolution scaling.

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
