# Mouselook camera and jump

A camera that handles like XIV's or WoW's, and a jump on Space.

<p align="center">
  <img src="https://github.com/user-attachments/assets/c48180e2-fdaf-4228-bc9f-ee3084e67dbe" alt="At the top of a jump over a rock in North Gustaberg, the HUD in its default places" width="100%">
</p>

## Mouselook

- **Right button**: hold it and move the mouse to turn the camera. Your character turns with it, even
  standing still. A plain right click doesn't move the view: it acts on what's under the cursor (talk,
  attack, open a door, a player's menu), or opens its menu (see [Right-click](keybinds.md#right-click)).
- **Left button**: drag to look around while your character keeps going its own way. Let go while moving
  (or start moving later) and the camera eases back behind you. A plain left click still targets.
- **Both buttons** run forward. Holding the right button, S walks back, still facing where the camera looks.
- The **wheel** zooms, up to 30 yalms.
- **Arrow keys** turn the camera too.
- **Collision**: the camera goes through the game's own wall test each frame, and what that test answers is the
  camera you see: it stops in front of walls and above the ground exactly where the game's own camera would, once, and
  never sits inside them. Locked on, the game's camera takes another way, and XI:HQ's earlier collision is used
  (`/xihq camgame off` uses it always; `/xihq camnative off` for the oldest).
- **In battle** (with *Keep XIHQ's camera in battle* on) the camera stays XI:HQ's through lock-on. It
  comes round behind you, facing the target, and keeps you in view when the target is far away. A / D
  strafe around the target.
- **Lock on** (H, or `/xihq camfeel lock on|off`) stays on when you change target, and moves to the new
  one. It goes off when you press H again, clear your target, or the target dies.
- **In conversations** (with *Keep XIHQ's camera in NPC dialogues* on) the view stays put. Cutscenes
  use the game's camera, then ease back to where you were.
- First person is the game's own camera. XI:HQ takes the camera back as soon as you leave it, at the
  zoom you had.
- The game's own mouse camera (right-drag to spin, and its Screen Edge Panning) is off while XI:HQ is on.
  Ctrl+Shift+X gives it back.

### Camera settings

`/xihq`, **Keys & Mouse > Camera** and **Camera Feel**. Each has a tooltip.

| Setting | Does |
| --- | --- |
| Mouselook | Off: the game's camera, turned with the arrow keys (also `/xihq camera off`). |
| Hold the right button to turn the camera | |
| Turn the character with it | Your character faces where the camera looks. |
| Drag with the left button to turn it | A plain click still targets. |
| Only look around (the character keeps its way) | You keep running the way you were while you look. |
| Ease back behind the character when you move | Off: the camera stays, and you run where it looks. |
| Both buttons run forward | |
| The wheel zooms | |
| Camera collision | Walls and the ground stop the camera by default. |
| Hold zoom distance | Off by default. Keep your chosen zoom when moving or turning. Walls can obscure your character. With collision on, the ground limits downward tilt instead of pulling the camera in. Lock-on keeps its usual framing. |
| Mouse smoothing | Off by default. Spread each mouse movement across two frames to soften uneven turns. Adds a small delay. The wheel, keys and controller are unaffected. |
| Keep XIHQ's camera in battle | Off: the game's lock-on camera while engaged. |
| Keep XIHQ's camera in NPC dialogues | Off: the game's event camera for every conversation. |
| Sensitivity | Degrees per pixel of mouse movement. |
| Invert left / right, Invert up / down | Shared with the game's own camera setting. |
| Lowest angle, Highest angle | How far down and up the camera can tilt. |
| Closest zoom, Farthest zoom | |
| Left drag starts after | How far a left press moves before it turns the camera. |
| Camera height | Raises or lowers the camera, -1 to +1.5 yalms. |

`/xihq camfeel` fine-tunes how the camera follows you. See [Commands](commands.md).

## Jump

**Space** jumps. XI has no jump of its own, so XI:HQ makes one: an arc up and down that lands where
the game's own fall would put you, on rocks, boxes, slopes, or the ground below a ledge. It works
standing and running.

Its height and timing are fixed. `/xihq jump emote on` / `off` turns the game's `/jump` emote on or off
(on by default).

**No jump**: turn off **Space jumps** (Settings > Keys & Mouse), or `/xihq jump off`. Space then opens
the chat line. `/xihq jump on` brings the jump back.

### Where the jump works

The jump changes your character's height, which the game reports to the server. So it **only works on
XI: Forever Offline worlds**: the world on your own PC, hosting or not, or a co-op visit the launcher set
up. Anywhere else there is no jump, and Space opens the chat line.

Space does nothing in a Mog House.

In co-op, others see your height through the position the game sends. With the emote on, they need
XI:HQ too for it to look right.

## On other servers

On a server other than an XI: Forever Offline world (the same check the jump makes), **movement mode**
(A / D turn, Q / E strafe, S backs up) and **camera mode** (mouselook, camera height, the lock-on and
its framing) start off: the game's own keys, camera and lock-on (H). The first time XI:HQ is on there,
it asks whether to turn them on; later, use *Camera mode* (Settings > Keys & Mouse > Camera), *Movement mode*
(Settings > Keys & Mouse > Keybinds) or `/xihq controls`. Turning one on shows this warning first:

> This server may not allow these controls. Using them could lead to action against your account. You
> use them at your own risk; XI:HQ and its author accept no liability.

The answer is kept with each character's settings. Ctrl+Shift+X still turns all of XI:HQ off.

## Credits

The camera's distance limit and wall push use memory locations documented by
XICamera (Hokuten85, BSD licence). XI:HQ leaves them alone when
another camera tool such as VanaCam already holds them, and puts them back when it unloads.
