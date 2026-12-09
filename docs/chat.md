# The chat window and tabs

XI:HQ replaces the game's chat log with a tabbed window in XIV's style. Each tab shows the channels
you pick. The window keeps the game's colours, fades when idle, and scrolls back as far as you like.

<!-- screenshot: chat window with the General tab active, an unread pip on Tells, the channel name over the input line -->

## What it does

- **Tabs** in one bar at the bottom, each with a pip: gold for the tab you're looking at, orange for new
  lines, pink for a new tell. Each tab is as wide as its name. When the bar runs out of room, the widest
  names are shortened with dots, and hovering shows the whole name.
- **Up to four tabs**, General included, as in XIV. At four, **+** greys out. Tabs you made before
  this limit are all kept, with their channels; **+** stays grey until you remove some.
- **The channel** you're speaking in shows over the input line, and what you type shows in its colour.
  The round button beside it picks another.
- **Colours**: the game's colour codes are kept. Timestamps (XIV's `[12:57]` style), a text shadow,
  and a background that fades when chat is idle are all optional.
- **Scrolling**: a thin lit scrollbar runs down the log's left edge, as in XIV. Drag its thumb, click
  the track to jump there, or turn the wheel over it or the log. A **New lines** button jumps back to the
  newest line.
- **Size and place**: drag the striped arrow in the log's upper-right corner to resize it. Its
  bottom-left corner stays put. Double-click the arrow to stretch the log to most of the screen's height,
  and again to put it back. **Default** under Size and place in the chat settings, or Default in HUD
  Layout, puts it back at its starting size and place. Its place is kept per character, and it stays on
  the screen when the game's window is smaller or changes size. To move the whole window, drag any empty
  part of the tab bar (its ends, the space past the tabs, the gaps by the buttons), or drag the first tab.
- **Tabs in their own windows**: drag any other tab a few pixels off the tab bar, or right-click it and
  pick **Split into window**. While you drag, a ghost of the tab follows the mouse. Move the new window by
  the empty part of its bar, or by its tab, and resize it by its corner arrow. Its place is saved per character. To put it back,
  drop it on the log's tabs (they light up when it would go back), or right-click it and pick **Merge
  back**. One tab always stays in the log, and the four-tab limit counts every window.
- **Japanese text** shows properly.
- **Scaling**: text is drawn at its real size for your screen, not stretched. The size is set for 1080p
  and grows on bigger screens. The window follows XI:HQ's **Base size** and **Default size**, and its own
  size in HUD Layout, like the rest of the HUD.

You start with four tabs:

| Tab | Shows |
| --- | --- |
| General | Say, Shout, Yell, Tell, Party, Linkshell 1 and 2, Unity, Assist, Emotes, NPC dialogue, System, Echo & add-ons |
| Battle | Battle messages |
| Party | Party, Linkshell 1 and 2, Tell |
| Tells | Tell |

## Typing

- **Enter** or **/** starts typing. (With something targeted, Enter is the game's: it talks or acts.)
  **Space** is Jump, but **Space starts typing** can be turned on in the chat settings.
- The game gets no keys while you type.
- The channel stays where you put it. `/s`, `/p`, `/l`, `/l2`, `/sh`, `/y`, `/u` and `/em` switch it
  when sent alone, or send once when followed by text. `/l1` and `/linkshell1` are Linkshell 1 too.
- `/t Name` switches to tells to Name. `/r` replies to your last tell.
- **Up** / **Down** step through what you've sent.
- **Auto-translate**: start a word and press **Tab**. The auto-translate phrases that start with it are
  listed over the line, after the names of people who spoke recently. **Up** / **Down** pick one, and
  **Tab** or **Enter** puts it in (or click it). **Tab** with no word lists the categories. Typing **{**
  lists phrases as you type. Phrases show as `{Nice to meet you.}` and are sent as the game's phrases, so
  others see them in their language.
- In an event, **/** still opens the input line (for commands such as `!release`).

## Common tasks

**Make a tab**
1. Click **+** at the end of the tab bar (grey when you already have four).
2. Right-click the new tab to name it and tick its channels.

**Change a tab**
- Right-click it: type a **Name**, tick or untick channels, **Move left** / **Move right**,
  **Split into window**, or **Remove tab**.
- Settings, **Chat > Tabs**: **Reset to the defaults** brings back the four tabs above.

**Act on a line**
- Hover over an item's name in a line (a `{link}`, or "You obtain a Potion.") to see its tooltip.
- Right-click a line: **Tell**, **Invite to party**, **Check** or **Target** its sender, **Copy line**,
  or **Copy tab**.

**Copy and paste**
- Drag across lines to select text. Double-click selects a word (on a timestamp, its whole line),
  triple-click selects a line, and **Shift**+click extends the selection.
- **Ctrl+C**, or right-click **Copy**, copies it as plain text. Auto-translate phrases come out as
  `{...}`. Timestamps are left out unless you tick **Copy timestamps too** in that menu.
- **Ctrl+V** pastes, whether you're typing or not. Or right-click the input line, then **Paste**. Pasted
  text is cleaned up so the game can send it: line breaks become spaces, curly quotes and long dashes
  become plain ones, accents are dropped, and emoji and other characters the game can't send are left
  out.

**Change the look**
- The gear on the chat window opens the **Chat** settings page: text size, timestamps and their format,
  text shadow, background and idle background, how long until idle.
- **Chat Colours**: a colour for each channel. These are the same setting as the game's own font
  colours, so changing one changes both.

**Save chat to text files**
- **Save chat to text files** (off to start) writes `Ashita\chatlogs\xihq\<character>\<date>.txt`.

## Tips

- Load XI:HQ after other add-ons that change or filter chat, so it shows what they leave.
- **Show lines as the game sent them** (on to start) ignores what other add-ons do to chat lines, such
  as adding their own timestamps.
- To give the game its own chat log back: `/xihq chat off`. To show both: `/xihq native on`.
- NPC dialogue during events goes to XI:HQ's talk box. See [NPC dialogue and choices](npc-dialogue.md).

## Limits

- Auto-translate covers the game's phrase list, not item or key item names.
