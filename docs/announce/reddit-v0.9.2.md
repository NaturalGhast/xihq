# Reddit post: XI:HQ 0.9.2, testers wanted (draft)

Reddit markdown (no Discord syntax). Paste the title into the title field and everything inside the fence
into the body, in the Markdown editor. Its pictures show as links; for pictures in the post, see
**Rich-text editor** below.

Images: the links below go to images hosted on GitHub (user attachments), as the README's do. Nothing is
attached from the repo.

## Rich-text editor (images inline)

Reddit's Markdown editor never embeds images from links: they show as hyperlinks. To have the pictures in the
post, upload them in the rich-text editor (the subreddit has to allow images in text posts):

1. Start the post in the **Markdown** editor and paste the **Body for the rich-text editor** below. Then switch
   to the rich-text editor: the formatting carries over.
2. At each `[IMAGE: file: what it shows]` line, delete the line and upload that file in its place, from your
   promo folder (`Pictures\XIHQ promo`). The image files are never in the repo.
3. `G1-jump.gif` is 9 MB. If Reddit refuses it, upload `G1-jump.mp4` instead.

Seven images, well under Reddit's 20.

**If the subreddit doesn't allow images in text posts:** make an image (gallery) post with the same seven
pictures, the same title, and post the Markdown body below as the first comment.

## Title

```text
XI:HQ 0.9.2 beta: a new interface and controls for Final Fantasy XI (FFXI) on Ashita v4, modelled on Final Fantasy XIV. Testers wanted
```

## Body

````text
**XI:HQ** is an Ashita v4 add-on that replaces the interface of Final Fantasy XI (FFXI) with one modelled on Final Fantasy XIV's: windows you open with a key and drag anywhere, hotbars, a tabbed chat window, an NPC talk box and a HUD you lay out yourself, plus mouselook, WASD movement and a jump. **Ctrl+Shift+X** switches back to the game's own interface at any time.

[Screenshot: town, Character and Inventory](https://github.com/user-attachments/assets/6310e4e0-6cfd-4583-b1c1-f64255ec0b4c) · [GIF: running and jumping in North Gustaberg](https://github.com/user-attachments/assets/294cffcb-ea0e-417c-8ec4-0c9632ae33e7) · [Screenshot: a fight](https://github.com/user-attachments/assets/520c848d-4886-4fc8-902d-90186cae2951)

## Scope: please read first

- **Built for XI: Forever Offline (XI:FO).** It's designed and played on XI:FO, an offline XI world on your own PC. **It has not been tested on any other server.**
- **Other servers:** XI:HQ picks a rule set from the server address: LandSandBoat, 75 era, HorizonXI or retail-like (skillchain windows, regen ticks, level cap). **These are untested.** There, mouselook and the A/D-turn movement start off, and the jump doesn't work. A server may not allow those controls; turning them on is at your own risk. Reports from other servers are welcome.
- **Renderer:** designed and tested with **XIris**, the D3D12 renderer. It may not work on the standard DirectX 8 client. That needs testing.
- **Controllers:** XI:HQ is made for keyboard and mouse. Playing with a gamepad isn't tested and isn't officially supported yet.
- **Beta (0.9.x).** Expect rough edges.

## What it does

- **Controls:** WASD, or A/D turn and Q/E strafe. Hold the right mouse button to steer, drag the left to look around. Lock-on (H) with strafing round the target. The arrow keys turn and tilt the camera. Every key can be rebound.
- **Jump:** Space, standing or running. You land where the game's own fall would put you. XI:FO worlds only.
- **Windows:** Character, Inventory, Armoury Chest, Actions & Traits, Journal, Map, Currency, Gear Set, Synthesis, Party Members, Search, Bazaar, Trade, Shop, the Auction House (with level, job and race filters), the Treasure Pool, the Treasure Casket number box, and the Mog House Moogle menu with Storage, the Mog Safe and the Delivery Box.
- **Journal:** quests by area and your current mission in each storyline, with the game's own log text. Screenshots: [Quests](https://github.com/user-attachments/assets/e085068e-4efd-401b-867a-3e50a0734b6c) · [Missions](https://github.com/user-attachments/assets/bae965b9-a99f-4d97-9a73-bea14de900a8)
- **Hotbars:** 10 bars of 12, a set for each job and support job. Spells, abilities, items, gear and gear sets. Recast sweeps; a slot turns red while your target is out of reach. Pet hotbars follow your summoned pet.
- **Coming from XIUI:** your XIUI hotbars come over, job by job, with their macros and icons. Offered on the first load, or `/xihq import xiui`.
- **Skillchains:** the weapon skill that would close your target's skillchain glows in that skillchain's colour; once one is made, the spells a burst helps (damage spells and enfeebles) light up by element. Blood Pacts, Ready moves and automaton weapon skills open and close chains too, from your pet or a party member's, so a summoner chains with their avatar either way. [Screenshot](https://github.com/user-attachments/assets/10d01afc-2951-4e16-b141-f99a9cc5f733) · [GIF](https://github.com/user-attachments/assets/aa65e64d-a1c7-4f1c-9a3b-a55e28fca6d8)
- **Macros:** folders, tooltips, MP/TP cost, cooldowns, and lines such as `/if`, `/call`, `/first` and `/gear`, with conditions on pet, buffs, MP, TP, distance and more.
- **Chat:** tabs you can split off into windows, auto-translate on Tab, item tooltips.
- **HUD:** party list with status effects, casts and pets; target bar; Rest, Regen, Refresh and Regain tick timers; four saved layouts, 1080p to 4K.
- **Updates in game:** `/xihq update`, with `/xihq update rollback`.
- **XIV look (optional):** with XIV installed on the same PC, an importer copies its window art and fonts from **your own install** into your Ashita settings, for your copy only. XI:HQ ships no XIV files.

## Install

Needs Ashita v4.3 or newer. Windows; Linux and Steam Deck under Wine or Proton should work but haven't been tried.

1. Download `xihq-0.9.2.zip` from the [Releases page](https://github.com/NaturalGhast/xihq/releases).
2. Put its `xihq` folder in `Ashita\addons\`.
3. In game: `/addon load xihq`.

If you use XIUI, XI:HQ offers to bring its hotbars over on the first load. With XIUI, Minimap or other UI add-ons loaded, it asks whether to turn them off. Settings live in `Ashita\config\addons\xihq`.

## Feedback wanted

- **Anywhere the game's own UI still shows** with XI:HQ on. That's a bug: say what you were doing, the zone, and add a screenshot.
- **Other servers:** does it load, and do the skillchain windows and ticks match?
- **The standard DirectX 8 client:** does it draw and click correctly?
- **Linux and Steam Deck:** not tried at all yet.
- **Controllers:** not officially supported yet. If you try one and something breaks, Ctrl+Shift+X gives you the game's own interface back. Please report it.
- **Pets** (SMN, BST, PUP) and their skillchains, macros, the Treasure Pool and the Auction House: these have had the least play.

**Report** on [GitHub Issues](https://github.com/NaturalGhast/xihq/issues) with the **Bug report** or **Old XI UI showing** template. For a log: `/xihq debug`, make the bug happen, `/xihq debug` again, then attach `Ashita\logs\xihq-debug.log`. Read it first: it can hold names, chat and dialogue.

[GitHub](https://github.com/NaturalGhast/xihq) · [FAQ](https://github.com/NaturalGhast/xihq/blob/master/docs/faq.md)

*XI:HQ is an unofficial, non-commercial fan project under the GPL (3.0 or later). It contains no game files.*
````

## Body for the rich-text editor

The same body, with a marker on its own line where each picture goes.

````text
**XI:HQ** is an Ashita v4 add-on that replaces the interface of Final Fantasy XI (FFXI) with one modelled on Final Fantasy XIV's: windows you open with a key and drag anywhere, hotbars, a tabbed chat window, an NPC talk box and a HUD you lay out yourself, plus mouselook, WASD movement and a jump. **Ctrl+Shift+X** switches back to the game's own interface at any time.

[IMAGE: R1-hero.png: town, Character and Inventory]

[IMAGE: G1-jump.gif: running and jumping in North Gustaberg]

## Scope: please read first

- **Built for XI: Forever Offline (XI:FO).** It's designed and played on XI:FO, an offline XI world on your own PC. **It has not been tested on any other server.**
- **Other servers:** XI:HQ picks a rule set from the server address: LandSandBoat, 75 era, HorizonXI or retail-like (skillchain windows, regen ticks, level cap). **These are untested.** There, mouselook and the A/D-turn movement start off, and the jump doesn't work. A server may not allow those controls; turning them on is at your own risk. Reports from other servers are welcome.
- **Renderer:** designed and tested with **XIris**, the D3D12 renderer. It may not work on the standard DirectX 8 client. That needs testing.
- **Controllers:** XI:HQ is made for keyboard and mouse. Playing with a gamepad isn't tested and isn't officially supported yet.
- **Beta (0.9.x).** Expect rough edges.

## What it does

- **Controls:** WASD, or A/D turn and Q/E strafe. Hold the right mouse button to steer, drag the left to look around. Lock-on (H) with strafing round the target. The arrow keys turn and tilt the camera. Every key can be rebound.
- **Jump:** Space, standing or running. You land where the game's own fall would put you. XI:FO worlds only.
- **Windows:** Character, Inventory, Armoury Chest, Actions & Traits, Journal, Map, Currency, Gear Set, Synthesis, Party Members, Search, Bazaar, Trade, Shop, the Auction House (with level, job and race filters), the Treasure Pool, the Treasure Casket number box, and the Mog House Moogle menu with Storage, the Mog Safe and the Delivery Box.
- **Journal:** quests by area and your current mission in each storyline, with the game's own log text.
- **Hotbars:** 10 bars of 12, a set for each job and support job. Spells, abilities, items, gear and gear sets. Recast sweeps; a slot turns red while your target is out of reach. Pet hotbars follow your summoned pet.
- **Coming from XIUI:** your XIUI hotbars come over, job by job, with their macros and icons. Offered on the first load, or `/xihq import xiui`.
- **Skillchains:** the weapon skill that would close your target's skillchain glows in that skillchain's colour; once one is made, the spells a burst helps (damage spells and enfeebles) light up by element. Blood Pacts, Ready moves and automaton weapon skills open and close chains too, from your pet or a party member's, so a summoner chains with their avatar either way.
- **Macros:** folders, tooltips, MP/TP cost, cooldowns, and lines such as `/if`, `/call`, `/first` and `/gear`, with conditions on pet, buffs, MP, TP, distance and more.
- **Chat:** tabs you can split off into windows, auto-translate on Tab, item tooltips.
- **HUD:** party list with status effects, casts and pets; target bar; Rest, Regen, Refresh and Regain tick timers; four saved layouts, 1080p to 4K.
- **Updates in game:** `/xihq update`, with `/xihq update rollback`.
- **XIV look (optional):** with XIV installed on the same PC, an importer copies its window art and fonts from **your own install** into your Ashita settings, for your copy only. XI:HQ ships no XIV files.

[IMAGE: R2-combat.jpg: a fight, with the cast bar, target bar and hotbars]

[IMAGE: SC1-skillchain-hotbar.gif: a weapon skill lights up to close the chain, then the burst spells]

[IMAGE: SC4-skillchain-burst.png: a ready weapon skill and lit burst spells]

[IMAGE: J1-journal-quests.png: the Journal's Quests page]

[IMAGE: J2-journal-missions.png: the Journal's Missions page]

## Install

Needs Ashita v4.3 or newer. Windows; Linux and Steam Deck under Wine or Proton should work but haven't been tried.

1. Download `xihq-0.9.2.zip` from the [Releases page](https://github.com/NaturalGhast/xihq/releases).
2. Put its `xihq` folder in `Ashita\addons\`.
3. In game: `/addon load xihq`.

If you use XIUI, XI:HQ offers to bring its hotbars over on the first load. With XIUI, Minimap or other UI add-ons loaded, it asks whether to turn them off. Settings live in `Ashita\config\addons\xihq`.

## Feedback wanted

- **Anywhere the game's own UI still shows** with XI:HQ on. That's a bug: say what you were doing, the zone, and add a screenshot.
- **Other servers:** does it load, and do the skillchain windows and ticks match?
- **The standard DirectX 8 client:** does it draw and click correctly?
- **Linux and Steam Deck:** not tried at all yet.
- **Controllers:** not officially supported yet. If you try one and something breaks, Ctrl+Shift+X gives you the game's own interface back. Please report it.
- **Pets** (SMN, BST, PUP) and their skillchains, macros, the Treasure Pool and the Auction House: these have had the least play.

**Report** on [GitHub Issues](https://github.com/NaturalGhast/xihq/issues) with the **Bug report** or **Old XI UI showing** template. For a log: `/xihq debug`, make the bug happen, `/xihq debug` again, then attach `Ashita\logs\xihq-debug.log`. Read it first: it can hold names, chat and dialogue.

[GitHub](https://github.com/NaturalGhast/xihq) · [FAQ](https://github.com/NaturalGhast/xihq/blob/master/docs/faq.md)

*XI:HQ is an unofficial, non-commercial fan project under the GPL (3.0 or later). It contains no game files.*
````
