# XIHQ Configuration

XI:HQ's settings. Open them with `/xihq`, from the System menu (Esc) > **XIHQ Configuration**, or from the
gear on the chat window.

<!-- screenshot: XIHQ Configuration, Keys & Mouse open on the left, the Camera page with Only look around greyed under the left button -->

- **Categories** run down the left. Click one to open it and show its pages; click a page to see it.
- **Search settings** (over the list) finds settings by name or by their tooltip, on every page. The matches
  show with their page's name over them, and can be changed right there. Parts too big to show there, such
  as the keybinds or the hotbar table, have a **Go to page** button. Clear the search to go back.
- **Reset this page** (top right) puts the page's settings back to their defaults. It asks first. Your
  keybinds, hotbars, themes and which HUD elements are shown aren't touched, except where the page says so
  (Keybinds puts the keys back to the game's layout; Colours, the chat colours).
- A setting that only works while another is on sits indented under it, and is greyed until that one is on.
- Hover over a setting's name for its tooltip.

Your settings carry over from older versions as they were. The `/xihq` commands change the same settings
(see [Commands](commands.md)).

## General

| Page | Settings |
| --- | --- |
| XIHQ | XI:HQ's windows (`/xihq ui on\|off`). Esc and '-' open the System menu. All of XI:HQ off: Ctrl+Shift+X or `/xihq off`. |
| XIHQ, Menus | **Help find unsupported menus** (asked once, off unless you say yes): when a game menu XI:HQ has no window for opens, XI:HQ captures the screen (without XI:HQ on it) and offers **Report**. The report window shows the issue's text (the menu, the zone, XI:HQ's version, the server profile, the last key or button) beside the picture: **Retake**, a recent screenshot instead, **Show file**. **Report** copies the picture and opens GitHub's new-issue page filled in; paste the picture (Ctrl+V) and press Submit. Nothing is sent by XI:HQ itself. Any such menu shows a hint either way: "Not in XI:HQ yet. Ctrl+Shift+X for the game's menus." Menus not yet reported or skipped wait in the **Unsupported Menu Reporter** (System menu; a glowing green dot on the System button and beside the entry while a new one waits, gone once the list is opened): Report, Skip or Delete each. |
| Server | The rules XI:HQ uses on this server, and what it learned in play. See [Servers](servers.md). |
| Add-ons | Add-ons that clash with XI:HQ (XIUI, Minimap...): ask when they load beside it, or turn them off without asking (`/xihq others`). |

## HUD & Windows

| Page | Settings |
| --- | --- |
| Size | Base size and default size, sizes for every HUD element, Open HUD Layout. See [HUD Layout and scaling](hud-layout.md). |
| XIV Look | XIV's look and typefaces, the theme, Import, the XIV folder, your own themes. See [The XIV look](xiv-look.md). |
| On Screen | The game's own HUD, hiding in events, each HUD element shown or hidden (bars, buffs, party list, EXP bar, Duty Tracker, Treasure Pool, gains, minimap, main menu, gil, chat, hotbars), the tick timers. |
| Bags | Items shown as a grid or a list, Hide equipped, Auto-stack. See [Windows](windows.md#windows-on-keys). |
| Shops & Trade | Shops, the Auction House and trading in XI:HQ's windows; the Treasure Pool shown or hidden, and opening on a drop. See [Trading, shops and the auction house](trading-shops-auction.md). |
| Zone Changes | The fade, and the zone name while loading and how long it stays (`/xihq zone`). |
| Gains | Pop-ups on the screen for what you get: items, gil, EXP, limit and capacity points, levels, merit and job points. Each kind on or off, how long they stay, and Show to try them (`/xihq gains`). Placed in HUD Layout. |

## Hotbars

| Page | Settings |
| --- | --- |
| Hotbars | Each hotbar: shown, paging, pet, layout. Empty slots, numbers, skillchains, lock. Import from XIUI. See [Hotbars](hotbars.md). |
| Per Job | A set for each job and support job; support job actions following the support job; copy another set; clear. |
| Pet Bars | What shows with no pet out, where the pet commands sit, the macros pet moves run through. See [Pet hotbar](pet-hotbar.md). |

## Keys & Mouse

| Page | Settings |
| --- | --- |
| Keybinds | Use these keys, the layout to start from (`/xihq keys wow\|game`), turn speed, jumping with the /jump emote (`/xihq jump emote`), every key (Primary and Secondary). See [Keybinds](keybinds.md). |
| Mouse & Cursor | Click someone to target them, hover cursors (`/xihq cursor hover`), click to target self (`/xihq target self`), right-click self for your menu (left clicks still pass through you), the cursor's size (`/xihq cursor size`), the game's cursor (for cursor mods). With the game's cursor on and hover cursors off, the cursor is always the game's own. |
| Camera | Mouselook (`/xihq camera on\|off`) and its buttons, the camera in battle and in dialogues. See [Camera and jump](camera-and-jump.md). |
| Camera Feel | Sensitivity, inverting, the lowest and highest angles, zoom, camera height. |

On another server than XI: Forever Offline, **Movement mode** (Keybinds) and **Camera mode** (Camera) come
first: see [Servers](servers.md).

## Controller

Controller mode, the pad's layout, the cross hotbar and each button.

## Chat

| Page | Settings |
| --- | --- |
| Chat Window | The chat window, the game's chat log (`/xihq chat`, `/xihq native`), the keys that start typing, saving chat to files. |
| Text | Timestamps and their format, shadow, XIV's typeface, size, background. |
| Colours | Each channel's colour, shared with the game's font colours. |
| Tabs | Reset the tabs. Right-click a tab in the chat window to edit it. See [Chat](chat.md). |
| NPC Dialogue | The dialogue box, styles, balloons, BattleTalk. See [NPC dialogue and choices](npc-dialogue.md). |

## Party & Targeting

| Page | Settings |
| --- | --- |
| Targeting | **Use the game's targeting** (Tab and the D-pad's left / right: the game's own), **Tab starts on yourself** and **D-pad starts on yourself** (see [Targeting order](keybinds.md#targeting-order)), Tab's two filters (what Tab and Ctrl+Tab go through, the second's key: see [Tab filters](keybinds.md#tab-filters)), **Use Confirm keybind** (Enter acts on your target), **Right-click behavior** (Interact: acts at once; Menu: its options first; Shift+right-click: the other), only your status effects on the target, the target arrow and ring (`/xihq targetmark`). |
| Party List | Shown or hidden (the same as On Screen), pets, solo with a pet, how names are shown, only your status effects. See [Party list](party-list.md). |
| Names | Your name over your head; others' names in cutscenes. |

## Quests & Duty Tracker

The Duty Tracker shown or hidden (the same as On Screen), how many quests it shows (0 to 5), and its details (off: names only). See
[Windows](windows.md#the-duty-tracker).

## Wiki & Help

| Page | Settings |
| --- | --- |
| Wiki | Which wiki `/wiki` and the wiki buttons open in your browser (`/xihq wiki`). |
| XIHQ Help Guide | Opens the XIHQ Help Guide (`/xihq guide`); its pictures, or links only (`/xihq guide pictures`); the first load's welcome again. |

## Updates

The installed version, checking daily, betas, installing by itself, Check now, Install, Roll back
(`/xihq update`).

## Advanced

Changes to the game's code (from the next load, `/xihq patches`) and the debug log (`/xihq debug`).

## For add-on authors

Every row comes from one list, `addon/xihq/modules/ui/settingsreg.lua`: its page, heading, saved name,
kind, label, tooltip, default, and what it needs on. To add a setting, add an entry there; the comment at its
top says how. The window, search and Reset this page pick it up.
