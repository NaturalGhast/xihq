# NPC dialogue and choices

Talk to an NPC and their words show in a box at the bottom of the screen, as in XIV, instead of in
the chat log. When the NPC asks you something, the answers show in a small box just under the middle
of the screen. Click one.
Outside events, NPCs, trusts, pets and other players speak in speech balloons over their heads.

<!-- screenshot: talk box with a speaker's name plate and the waiting arrow, and a choice box under the middle of the screen with a band across one answer -->
<!-- screenshot: a speech balloon over an NPC in town, and a BattleTalk line near the top during a fight -->

## The talk box

- The speaker's name on a plate, the words written out quickly, and an arrow when the game waits for
  you.
- **Click the box** (or press **Enter**) to go on.
- It shows the game's own words: no timestamps from other add-ons, item and key item colours kept, and
  the game's line breaks reflowed to fit the box.
- Each line shows once. After you answer a choice, the box starts a new page.

## Choices

- The question sits on top with the answers indented below it. A light band marks the one you're on.
  **Click an answer**, or use **Up** / **Down** and **Enter** as in the game.
- The answers are the game's own text, names and numbers filled in (a home point's teleport list
  shows the real zone names).
- If XI:HQ can't read a choice for certain, it leaves it to the game's own menu rather than show a
  blank or wrong answer.
- The server's own menus (an NPC's custom menu, such as Boot Camp's "Start training!") use the same box.
- An answer that names an item (a reward, a casket's "Which item will you obtain?") shows the item's
  tooltip on hover. The item you picked keeps its tooltip by the next question ("Obtain this item?").
- A box closes when its NPC leaves the world (a casket that despawns).

## Treasure Caskets

"Enter a combination." opens XI:HQ's number box: every combination from 10 to 99 as a button, the
chances left, and the hints so far. Combinations the hints rule out turn red (still clickable); the rest
stay green. **Give Up** spends no chance. Other events that ask for a number get a plain box with a field
and **OK**.

## Speech balloons and BattleTalk

- Outside events, what NPCs, trusts and pets say floats in a balloon over them. It's in the chat log
  too.
- Enemies (and allies while you fight) speak in a **BattleTalk** window near the top of the screen.
- Lines fade in and out, and stay up for 3 to 10 seconds depending on length.
- Several lines said at once show one after another, each for its own time.
- A balloon fades out while a wall, floor or walkway hides its speaker's head, or would hide the balloon
  itself (seen past a walkway's edge), and comes back when both are in sight. XI:HQ reads the walls from
  the server's zone files (`server/ximeshes`). Without them, balloons show through walls.
- Lines take a style: a spiked box for shouts, a soft one for thoughts (lines in parentheses, or
  starting with "..."), no name plate for narration.
- Who speaks picks the box too, in the talk box, BattleTalk and balloons:
  - gods, avatars, primals and Promathia's servants (Altana, Ifrit, Carbuncle, the Aern): the
    rough-edged box, the name in gold;
  - voices heard but not seen ("Mysterious Voice", "???"): the dark box, light words;
  - constructs and automatons (Alexander, cardians, mammets, golems, gears, your puppetmaster's
    automaton): the navy box, the name in cyan.

  The lists come from the server's monster families (`tools/gen_speakers.py`) and
  `addon/xihq/lib/speakers.lua`.

## Settings

All in **Chat > NPC Dialogue** of `/xihq`:

| Setting | Does |
| --- | --- |
| NPC dialogue in its own box | The talk box. Off: dialogue goes to the game's own window and log. |
| Speech balloons over heads | Balloons for NPCs, trusts and pets. |
| Players' say, shout and yell in balloons | Players' lines (yours too) in balloons as well. |
| Enemies speak in the BattleTalk window | Off: enemies speak in balloons. |
| Shouts and thoughts in their own styles | Off: every line plain. |
| Hide during events and cutscenes | Hides XI:HQ's HUD and windows while an event runs. The game's own HUD stays hidden too. |

In **Keys & Mouse > Camera**, **Keep XIHQ's camera in NPC dialogues** (on to start) stops a plain
conversation from swinging the view. Cutscenes still use the game's camera, and the view eases back
afterwards.

## Tips

- **/** opens the chat input during an event, for commands such as `!release`.
- The mouse cursor stays visible over the choices, even after you've used the arrow keys.

## Limits

- Some choices still use the game's own menu: ones XI:HQ can't read for certain. While it's up, XI:HQ's
  chat steps aside so it can be read (it comes back as you type).
- Text with codes XI:HQ doesn't know goes to the game's own window, to be safe.
- While the talk box is up, XI:HQ hides the game's own arrow and choice menu by changing a few bytes of
  the game's drawing code in memory. It puts them back when XI:HQ unloads.
