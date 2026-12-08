# Style guide review: UX

Reviewer: ux-designer role (Claude Code Game Studio `ux-designer.md`, lens `lens-ux-designer.md`; `ui-programmer.md`
read for constraints). Reviewed: `docs/icon-gen/style-guide.md` (`icon-style-1`, draft), `plan.md` §1 and §7c,
and the code that draws icons today (`widgets.lua` `W.actionGlyph`, `hotbar.lua`, `actions.lua`,
`actiontip.lua`, `theme.lua`, `hud.lua` cast bar). Player docs: `hotbars.md`, `windows.md`, `icons.md`.

This is the player-side view only. It makes no style choices. Where it conflicts with the art direction, both
positions are under "Trade-offs for the user"; the choice is yours.

Severity: **S1** the player will pick the wrong action in combat; **S2** a slower or error-prone read, or wrong
information shown; **S3** confusion or inconsistency with a workaround; **S4** polish.

---

## 1. Overall

The guide is strong on the single-icon read: one subject, contrast against its ground, calm corners for the
labels, legible under the dims, element told by shape. Those are the right rules, and they are measurable.

What it does not test is the read that matters on a hotbar: **telling one icon from its neighbours**. A
player rarely asks "is this a fire spell?" mid-fight; they ask "is this Fire IV or Fire V?", "Cure III or
Cure IV?", "Utsusemi: Ichi or Ni?", "which of my WAR abilities is this?", "Savage Blade or Vorpal Blade?". The
guide's family rules (shared seed and composition, only the intensity word changes) deliberately make those
icons look alike. Nothing in §6 checks that look-alikes stay apart.

The second gap is **state**: the guide checks the icon survives each dim, not that the player can see which
state the slot is in.

---

## 2. Telling actions apart at 40 px

| Group | What the guide gives | Where it fails |
| --- | --- | --- |
| Tiers of one family (Cure I–VI, Fire I–V, Protect I–V, songs I–V, Utsusemi ichi/ni/san) | same seed, same composition; the effect grows (§8) | Adjacent steps ("steady" vs "strong") won't read at 40 px. The check only flags a step *backward*; it never asks for a minimum step. For spells the MP cost text (bottom left) is a partial tier cue, but **songs and ninjutsu cost no MP**, so they have none. |
| Spells of one element | -ga / -ja / -ra / Bar- / En- / Spikes / Storm forms (§8) | Good where a form rule exists. Plain nukes across tiers fall back to the tier problem above. |
| One job's healing / status removal (Cure, Curaga, Regen, Raise, Poisona, Paralyna, Silena, Cursna ...) | "Healing: hands releasing light" (§7), Light ground, rays + star cue | All on one ground, one cue, one subject type. The -na spells must differ by *what they cure*; the guide has no rule saying so. |
| Enfeebling (Slow, Paralyze, Silence, Blind, Bind, Gravity, Dia, Bio ...) | five subject ideas for ~15 spells (§7) | Same risk: subjects will repeat. |
| One job's abilities (WAR has ~12) | 3–5 nouns per job, one amber ground, one gold accent (§3, §7) | With one ground, one accent and a few nouns, a job's bar becomes a row of near-twins. Abilities have no MP text and no element. |
| Weapon skills of one weapon (sword has ~15 in era) | same canonical weapon, one of 10 motion patterns, accent from skillchain property (§3, §7) | 10 patterns < 15 skills, so patterns repeat; the motion arc is secondary to the weapon and small at 40 px; then the accent colour is the only difference, which P4 forbids. |
| Trust (~122) | weapon or emblem on a pact ring, all teal with a pale aqua accent (§7) | Many companions share a weapon type; the colours are identical. Low stakes (summoned out of combat), but expect look-alikes. |
| General | lens, reticle ring, two pointers on a target ring ... | Lock On (reticle ring) and Assist (pointers on a target ring) are both ring-based. |

**Sizes smaller than 40 px are real.** Actions & Traits rows draw the art at about **31 px** at 1080p (row 40,
slot 34, 4 % inset); tiles at about **39 px**; the tooltip at about **37 px**. The UI scale setting and HUD
Layout bar size go lower, and a 1280 × 800 screen under Proton scales everything by about 0.74 (hotbar art
≈ 30 px, rows ≈ 23 px). The guide tests only 40 px.

## 3. Hotbar states and overlays

| Overlay (as drawn today) | How the guide handles it | UX note |
| --- | --- | --- |
| Keybind, top left, 12 px outlined white ("c10" is ~20 px wide) | top-left zone calm for every icon | The calm zone is 32 px at 128 = **10 px at 40**; a three-character label covers about half the art's width. The outline carries it, but the zone is smaller than the label. |
| MP cost, bottom left, 12 px outlined pink, up to 3 digits | calm for spells and Trust | Same size mismatch. A macro given a default job-ability icon (via the Icon window's Default folder) can show an MP cost over a non-calm corner. |
| Recast: dark sweep + seconds, 17 px, **centre** | dim threshold ≥ 1.4 : 1 | The timer sits on the icon's bright core. Fine while the dim is on, but the guide should say the centre is covered during recast. The XIV look uses XIV's sweep frames, not a flat 60 % black; the scorer's flat dim is a proxy. In Actions rows the seconds are 13 px bold with no outline. |
| Can't use: 66 % `#141414`; short of MP/TP: 55 % `#1F0000` | both must keep ≥ 1.4 : 1 | Checks the icon survives; nothing checks the **state reads**. With dark grounds and dark corners, a dim mostly darkens the subject, so "usable vs not" rests on the core dimming. And the two states differ **by colour only** (grey vs dark red), on a set where fire, ember, amber and umber grounds are common: a red tint over an ember icon is nearly invisible. This is a UI-side problem the painted set makes worse. |
| Skillchain / burst: element glow rings outside, 2 px element frame, 15 px label band at the bottom | no outer glow; subject core above centre | Good. A burst lights spells of that element, so the frame's colour matches the icon's own rim and ground; the dark keyline and corners are what separate them. The label band also **covers the MP cost** (and any bottom-right tier mark), so during a burst window, when a BLM picks the tier, both tier cues are hidden. |
| Hover: 12 % white fill over the art (hotbar); 2 px gold outline (`theme.slot` hover) | no gold or bright perimeter in the art | A 12 % white fill over a painted icon that already has a 10 % top gloss is faint, most on Light-ground icons. |
| Pressed flash (gold 40 % or XIV's pressed piece) | n/a | Fine. |
| Drag ghost (40 px, foreground, **no slot, no frame**) | not listed | The art's own 1 px keyline is its only edge here. Fine, but list it. |
| Cast bar (`hud.lua`): yours and the **target's** casts show the action icon | not listed | A monster's TP move is resolved as `kind = 'ws'` with the **monster's ability id**. With id-keyed defaults this can show an unrelated player weapon skill's picture if the ids overlap. Wrong information is worse than a glyph. Needs checking in code. |

**Corrections to the guide's "What the game adds" table** (§2): the tooltip header draws the icon **bare**
(no `theme.slot` under it, `W.actionGlyph` straight onto the tooltip panel), not inside a rounded border.
Actions rows and tiles draw no XIV frame over the art even in the XIV look (`theme.slot` only lays
`slotFrame` over an item icon); only the hotbar lays XIV's frame over an action, and it does so at full
opacity, not 40 % (the 40 % is the item case). The cast bar and drag ghost are missing. `preview.py` (plan
§7c) should paint all of these.

## 4. Actions & Traits, tooltips, macros

- **Rows** draw at ~31 px (above). Inactive actions get a 50 % black dim plus a dimmed name; the name carries
  the state there, so rows are safe.
- **Traits** gain painted icons but can't be used, dragged or given a picture. "Active moves, passive rests"
  and the muted parchment help them read as passive; the tile and its hover look the same as an ability's.
- **Macros keep the round glyph.** After defaults land, a round glyph means two things: "this is a macro" and
  "this action has no default" (the in-era set is ~1,120 of ~1,820). Players will read a glyph as "missing
  icon".
- **Item icons** next to painted actions: FFXI's item pictures are small transparent objects on a dark slot;
  next to full-bleed glowing squares they look darker and emptier, close to how a dimmed (unusable) slot
  looks.

## 5. Consistency with the rest of XI:HQ

- **Drawn look**: the colours agree with `W.ELEMENT` and `KIND`, so a player who learned the glyphs keeps
  the colour meaning. The gold of selection (`#FFD68A`) and the job-ability accent (`#EBB859`) are close;
  the "no gold perimeter" rule covers it.
- **XIV look**: on the hotbar the icon sits under XIV's own frame; elsewhere (Actions, tooltips, cast bar) it
  sits under XI:HQ's drawn gold line or nothing. That's a UI-side inconsistency, not art, but the review
  pictures should show both so the art isn't tuned for only one.
- **Glyph fallback**: the glyphs stay the accessible fallback (Default icons off). They carry initials, which
  painted icons lose; the tooltip becomes the only place the name shows on a hotbar. That matches XIV and is
  fine, but it is why tier and family distinction must come from the picture or an overlay.

## 6. The new player controls (plan §1)

- **Default icons toggle**: "System or the Actions window's gear" is two candidate homes. Players look for it
  where they meet icons: the Actions gear or the Hotbars page.
- **Reset icon** shows only when the player set a picture, and now goes back to the default, or to the glyph
  when defaults are off. `icons.md` ("To go back to the glyph") and `hotbars.md` ("puts the glyph back")
  must change with it.
- **No way back to the glyph for one action** while keeping the other defaults: the only choices are another
  picture or all defaults off. A player who finds one default confusing has no per-action out.
- **A default picked from the Icon window's Default folder** is stored as the player's own (`:default/...`),
  so it still shows after Default icons is turned off. Either the toggle covers those paths or the docs say so.
- **Two folders called `icons`**: shipped `addon\xihq\icons\` and the player's `config\addons\xihq\icons\`.
  Players will drop pictures in the shipped one and lose them on update.
- **Stability**: players learn icons by shape. A later style bump or reroll that changes shipped pictures
  breaks their muscle memory. Treat a shipped icon as stable; when one changes, say so in the release notes.

---

## Findings

| # | Finding | Where in the guide | Severity | Recommendation |
| --- | --- | --- | --- | --- |
| U1 | Adjacent tiers of a family (shared seed, only intensity changes) won't tell apart at 40 px; songs and ninjutsu have no MP text to fall back on | §8 | **S1** if Q2 is "Art only"; S2 with a tier overlay | Decide Q2; add a **minimum** step between adjacent tiers to the scorer (not only "non-decreasing") |
| U2 | No check that look-alikes stay apart (tiers, a job's abilities, one weapon's skills, -na spells, enfeebles) | §6 | S2 | Add a within-group distinctness check at 40 px greyscale: pairwise similarity inside a family, a job, a weapon, a skill; flag pairs above a threshold set from the pilot. Show batch strips as real bars (WHM, BLM nuke tiers, WAR abilities, sword WS, NIN Utsusemi) |
| U3 | Status-removal and enfeebling spells share one subject type; the guide has no rule that they differ by what they do | §7 | S2 | Require that spells of one skill and job differ by subject, not by intensity; the art side chooses how |
| U4 | A job's abilities: one ground, one accent, 3–5 nouns for ~12 abilities | §3, §7 | S2 | Require no two abilities of one job share subject and motion; check with U2 |
| U5 | Weapon skills of one weapon outnumber the 10 motion patterns; the motion is secondary and small at 40 px; repeats fall back to colour only (against P4) | §3, §7 | S2 | Either more patterns or a rule for what differs when a pattern repeats; size the motion so it reads at 40 px (see Trade-off T3) |
| U6 | Only 40 px is tested; rows draw ~31 px, smaller UI scales and 800p screens go to ~23–30 px | §6, P1 | S2 | Add a floor size (e.g. 32 px) to the hard checks; 40 px stays the target |
| U7 | The guide says bottom right is "already kept calm" for a tier mark (Q2), but the corner table and yaml keep it calm only for traits and general | §6, §11, §12 Q2 | S2 | If a tier mark is chosen, make bottom right calm for every tiered family (spells, songs, ninjutsu) |
| U8 | Can't-use and short-of-MP/TP differ by colour only (grey vs dark red); the red tint is near-invisible on fire, ember, amber, umber grounds; no check that a state is visible at all | §6 | S2 (UI side) | Add a "state visible" check (subject luminance drop under each overlay vs normal); ask the UI side for a non-colour cue for "short" (the MP/TP text is the natural place) |
| U9 | Burst/skillchain label band covers the bottom 15 px: MP cost and any bottom-right tier mark vanish exactly when a tier is being chosen | §2 table, Q2 | S2 (UI side) | Note it in the guide; the overlay's placement is a UI decision to make with Q2 |
| U10 | Target cast bar resolves a monster's TP move as `ws:<monster id>`; id-keyed defaults may show a wrong player WS picture | not covered (plan §1) | S2 (UI side, verify) | Defaults only for the player's own actions; monster moves keep the glyph |
| U11 | Calm zones (10 px at 40) are smaller than the keybind and MP labels (~20 × 12 px) | §6 | S3 | Size the top-left and bottom-left zones from the longest label at default font, or state that the outline carries the rest (Trade-off T4) |
| U12 | "What the game adds" table is wrong for tooltips (bare), Actions in the XIV look (no XIV frame), hotbar XIV frame opacity (full, not 40 %); cast bar and drag ghost missing | §2 | S3 | Correct the table; have `preview.py` paint every surface in both looks |
| U13 | -ga "motif repeated 3–5 times" fights the clutter (≤ 5 components) and dominance (≥ 50 %) hard limits | §6, §8 | S3 | Pick one: exempt -ga from dominance, or drop the repeated-motif form |
| U14 | yaml `ja_aspect_min` means the "-ja" spell form but reads as the `ja` (job ability) category key | §11 | S3 | Rename (e.g. `ja_form_aspect_min`) so the scorer can't apply it to job abilities |
| U15 | A round glyph will mean both "macro" and "no default yet" | §3 (Macros row) | S3 | Decide what a glyph means once defaults ship; say it in the docs |
| U16 | Hover (12 % white) is faint over painted icons with a 10 % gloss, most on the Light ground | §2 table | S3 (UI side) | Check hover on the review strips; the outline, not the fill, may need to carry it |
| U17 | Default icons toggle home not fixed; Reset icon now means "default"; docs say "glyph"; no per-action glyph; `:default/` picks survive the toggle; two `icons` folders | plan §1 | S3 | One home for the toggle; update `icons.md` and `hotbars.md`; offer the glyph as a choice in the Icon window; say what the toggle covers; name the shipped folder clearly in the docs |
| U18 | Shipped icons that change later break learned shapes | header (style version) | S3 | Treat shipped icons as stable; list changed icons in release notes |
| U19 | Mixed bars: FFXI item icons look darker and emptier than painted actions, close to a dimmed slot | not covered | S4 | Include items on the review strips |
| U20 | Hands appear in many categories (healing, ninjutsu, job gestures, Trade, MNK) | §5, §7 | S4 | Watch for it on mixed bars in the pilot |
| U21 | Lock On and Assist are both ring-based | §7 General | S4 | Keep their silhouettes apart in the motif lines |
| U22 | Recast timer covers the centre core; the guide doesn't say so | §5, §6 | S4 | One line in §2's table; no art change needed |

Accessibility floor (lens checks): colour is not the only cue for **element** (shape cues) or **category**
(subject type); it still is for **weapon skills of one weapon** when patterns repeat (U5) and for **hotbar
state** (U8). No flashing in the art; the skillchain pulse is existing UI. Keyboard-only use is not affected by
the art. Scaling: see U6.

---

## Trade-offs for the user

**T1. Family unity vs telling tiers apart.**
- Art: one seed and composition per family so the family reads as one; only the effect grows.
- UX: adjacent tiers must be told apart at 40 px; matched compositions make that hardest.
- Ways through: keep the shared composition and add a code overlay (Q2); or let composition change by tier
  (clearer, less family unity); or both. Cost of the first: a fourth text element on the slot. Cost of the
  second: families look less related.

**T2. Rich category grounds vs state readability.**
- Art: deep, saturated category and element grounds; warm ones are common (fire, ember, amber, umber, gold).
- UX: the short-of-MP/TP state is a dark red tint, which those grounds hide; can't-use vs short is colour only.
- Ways through: a UI-side non-colour cue for "short" (keeps the palette); or cooler or less saturated grounds
  (changes the palette). The first touches no art.

**T3. Weapon leads vs motion tells skills apart.**
- Art: the weapon is the dominant subject (60–80 %); the motion and element cue are secondary.
- UX: within one weapon, the motion is the only shape difference; secondary and small, it won't read at 40 px.
- Ways through: give the motion more of the canvas for weapon skills (weaker weapon read); or keep the weapon
  lead and accept look-alikes, with the tooltip as the fallback.

**T4. Subject size vs calm corners.**
- Art: subject fills 60–80 %; calm zones are 32 px at 128.
- UX: the labels are about twice the calm zone's width.
- Ways through: larger calm zones (subject smaller or more central, less impact); or keep them and rely on the
  labels' outline. The second is what XIV does.

**T5. Mandatory element cue vs sameness inside a job.**
- Art and accessibility (P4): every elemental motif carries its cue (≥ 10 % when secondary).
- UX: on a healer's bar every Light spell carries the same rays and star, on the same ground, which adds
  sameness across the bar.
- Ways through: keep the cue at its minimum for non-damage spells; or exempt spells whose element is not what
  they're about (healing, status removal) from the cue (P4 then rests on subject alone for them).

---

## Answers to §12 from the UX side

**Q1. Light-element ground.** No option fixes the real healer problem (U3: telling Cure, Regen, Raise and
the -na spells apart); that rests on subject rules. Between them:
- *Dusky gold*: keeps the colour players learned from the glyphs and agrees with the burst glow for Banish
  and Holy. Costs: the lightest ground in the set (Y 0.13) gives the ivory subject the least room for
  contrast, and four warm grounds sit together on hybrid bars.
- *Pale dawn blue*: separates healing from warm grounds, but lands near Ice, Water and General slate on RDM,
  SCH and BLM bars, where ice nukes and enhancing share a bar.
- *Split by skill*: helps healer bars most (healing vs enhancing at a glance), at the price of the one rule
  players can learn quickly ("ground = element"), and a mismatch with `W.ELEMENT`.

**Q2. Tier marks.** This is the biggest UX question in the guide (U1).
- *Art only* leaves adjacent tiers to an intensity step that won't read at 40 px; for songs and ninjutsu
  there is no other cue. S1 for those players.
- *Overlay by XI:HQ, on* gives the clearest read. To work it needs bottom right kept calm for every tiered
  family (U7), and its placement must survive the burst label band (U9).
- *Optional, off by default* is the weakest for discovery; a variant is *on by default with a switch to turn
  it off*, which keeps the clean look one click away.

**Q3. Weapon-skill accent for two-element properties.** The hotbar glow shows the element of the skillchain
**made**, which depends on the opener, not on the weapon skill's first property. So "agrees with the glow"
holds only sometimes, whichever option is picked. The accent's real UX value is as an extra cue to tell a
weapon's skills apart (U5), not as skillchain information; the highlight's label carries that.
- *First of the burst pair*: one colour per skill, keeps that extra cue. Colour only.
- *Two-tone arc*: more information, more clutter at 40 px; works against U2.
- *Ember for all*: the most uniform; removes the only cue left when motion patterns repeat.

**Q4. Trust subjects.** Trusts are summoned out of combat, mostly from Actions where the name shows, so the
stakes are lower than for combat bars.
- *Weapon or emblem*: the most distinct of the no-face options; expect look-alikes among companions with
  the same weapon type, since colours are shared.
- *One shared emblem*: a Trust bar becomes a row of identical icons; players who summon from a bar lose all
  picture cues.
- *Profile busts*: the most recognisable to players who know the characters, but faces don't survive 40 px,
  and the likeness risk is the art side's call.
