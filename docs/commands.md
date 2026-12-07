# Commands

Every command starts with `/xifui` (or the short `/xui`). `/xifui help` lists them in game.

## Everyday

| Command | Does |
| --- | --- |
| `/xifui` | Opens the settings (xifui Configuration). |
| `/xifui off` / `on` / `toggle` | All of xifui off and back on: classic mode. Same as **Ctrl+Shift+X**. |
| `/xifui ui on` / `off` | xifui's own windows and HUD. Off: the game's own menus. |
| `/xifui chat on` / `off` | The chat window. Off gives the game its chat log back. |
| `/xifui native on` / `off` | Show or hide the game's own chat log while xifui's chat is on. |
| `/xifui camera on` / `off` | Mouselook. |
| `/xifui keys wow` / `game` | Movement keys: WoW / FFXIV style (A/D turn, Q/E strafe) or the game's own. |
| `/xifui hudlayout [1-4]` | Opens HUD Layout. With a number, switches to that saved layout. `/xifui hud` works too. |
| `/xifui win <name>` | Shows or hides one window: `character`, `inventory`, `actions`, `system`, `party`, `target`, `parameters`, `hotbar1` to `hotbar10`, `menubar`, and the others by their id. |
| `/xifui zone [fade on\|off] [title on\|off\|show\|seconds]` | Zone changes: the fade out and in, and the zone name as you arrive. `title show` shows it for where you are now. |
| `/xifui jump [height y \| time s \| land arc\|game \| emote on\|off \| lead s]` | How Space jumps. See [Camera and jump](camera-and-jump.md). |
| `/xifui camfeel [pivot char\|game] [give on\|off] [steer autorun\|keys] [smooth s]` | How the camera follows and steers: orbit the character or the game's look-at, a little give when you start and stop running, steer with auto-run or the game's keys, and how smoothly it follows (0 to 0.5 s). |

## Gear sets

These are the game's own commands. xifui answers them for sets you've changed in its Gear Set window.

| Command | Does |
| --- | --- |
| `/equipset N` | Puts on gear set N. |
| `/lockstyleset N` | Locks your look to set N. |

## Troubleshooting

| Command | Does |
| --- | --- |
| `/xifui debug` | Turns logging on or off: keys, camera, event dialogue, packets. Writes `Ashita\logs\xifui-debug.log`. |
| `/xifui hudcheck` | What each HUD element did last frame, to find why one is missing. |
| `/xifui statuscheck` | The status effects xifui sees on you and your party. |
| `/xifui inputstate` | What the game believes is held (mouse buttons, keys, cursor), for a stuck input. |
| `/xifui menu` | Prints the name of the game menu that's open. |
| `/xifui camtrace [seconds]` | Logs what the game does to the camera every frame. |

## For development

`/xifui talkprompt`, `/xifui facetest`, `/xifui jumptest ...` and `/xifui dumpgame` are research tools.
They write to the debug log or to files, and some change the game's memory while they run. You won't
need them to play.
