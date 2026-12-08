# Accessibility Audit: default action icons, style guide draft (`icon-style-1`)

Date: 2026-12-08
Reviewer: accessibility-specialist (plan §7a/§7c)
Target: WCAG 2.1 AA, icons treated as UI graphics. Scope: the written rules in `docs/icon-gen/style-guide.md`
only. No icon exists yet. Not in scope: gamepad, subtitles, audio and screen readers.

**This audit reviews the rules only. No image was checked.** Every result that needs a real icon is listed
under NOT ASSESSED below. A rule that passes here has not passed in practice.

Sources: the style guide (all sections), plan §7c, `J:\AITools\icon-gen\review\palette-cvd.md` (re-run with
`a11y.py palette`, same result), `hotbar.lua`, `widgets.lua`, and `windows/actions.lua` (for the Actions & Traits
dims and icon sizes). My own numbers use `a11y.py`'s Machado 2009 matrices, CIEDE2000 and the WCAG luminance
formula. Dims are blended in sRGB, as the guide assumes.

---

## Findings

| # | Finding | WCAG Criterion | Severity | Gate | Recommendation |
|---|---------|---------------|----------|------|----------------|
| 1 | **Ice and Thunder cues overlap by definition.** Their accents collapse under deuteranopia (ΔE 7.8) and in greyscale (8.8). §4 defines both cues as thin, bright, sharp shapes with a white core or specular. Ice is "radiating", Thunder "branching". At 40 px a radiating cluster of shards and a branched bolt are both a few bright spikes, and §4 has no rule that tells them apart. | SC 1.4.1 Use of Color | S2 High | BLOCKING | Add an Ice/Thunder row to §4 and make the shapes differ in kind. Ice: 3 or more **filled, wedge-shaped** crystals with flat facets, each at least 3 px wide at 40 px, no branches. Thunder: **one continuous line** that turns at least 3 times, with branches thinner than the trunk. Add to "Must not look like": Ice "a single zigzag line"; Thunder "a cluster of separate straight spikes". |
| 2 | **§4's "Tells it apart from" column misses 7 of the 11 pairs that collapse in `palette-cvd.md`.** Not named: **Thunder/Water** (protanopia 1.5, nearly the same colour; deuteranopia 8.8; greyscale 5.2), **Ice/Thunder** (finding 1), **Ice/Wind** (tritanopia 8.4, greyscale 2.9), **Earth/Thunder** (greyscale 4.5), **Fire/Thunder** (greyscale 4.8), **Wind/Light** (greyscale 8.9), **Earth/Water** (greyscale 9.8). Named and correct: Fire/Earth, Wind/Earth, Ice/Earth, Fire/Water (greyscale 0.5). The column was written from the plan's guesses, not from the computed table. For example, it marks Ice/Water as the tritan pair (13.4, no collapse), but the real tritan collapse is Ice/Wind. | SC 1.4.1 Use of Color | S2 High | BLOCKING | Rebuild the column from `palette-cvd.md` so every collapsing pair is named with the shape difference that separates it (for example, Thunder/Water: jagged line vs round drop and bubbles; Ice/Wind: straight filled wedges vs open curved ribbons). Add the pair list to §11 (`collapse_pairs`) so `score.py` can use it (finding 3). Re-run `a11y.py palette` whenever an accent changes. |
| 3 | **The automated cue check is too weak to support the guide's claim in P4.** The hard gate is "top 3 of 8", so an icon passes even when two other elements outrank its own, and those two can be its colour-collapse partners. The check also runs at **64 px**, while the guide's own rule says "readable at 40 px in greyscale". Finally, SigLIP zero-shot is a stand-in for a human reader and has not been calibrated. | SC 1.4.1 Use of Color | S2 High | BLOCKING | Hard pass: the action's element **outranks every element it collapses with** (from finding 2's list) **and** ranks in the top 2. Score the greyscale image at **40 px**, upsampled to the model's input size, not at 64 px. Greyscale is enough for the accents: every pair that collapses under protanopia, deuteranopia or tritanopia also collapses in greyscale (checked). On the pilot, measure agreement between SigLIP and human verdicts on the greyscale 40 px grids, and set the gate from that. |
| 4 | **Tiers within a family differ only in intensity, and the corner kept for a tier mark is not kept calm on the icons that have tiers.** Under §8, Cure III and Cure IV differ only in brightness, particle count and core size. At 40 px adjacent steps may not be told apart, and the family check only flags steps that go backward, with no minimum step size. On the hotbar, the MP cost is an indirect text cue for most spells, but **songs (I–V) and ninjutsu (ichi/ni/san) have no MP cost**, so nothing at a glance shows their tier. Q2 is still open. Its recommended fix puts the mark bottom-right, "already kept calm", but §6 and §11 keep bottom-right calm only for `trait` and `cmd`, not for spells, songs or ninjutsu. | SC 1.4.1 Use of Color (information by brightness and amount alone); SC 1.4.11 Non-text Contrast | S2 High | BLOCKING | Resolve Q2 with the **XI:HQ-drawn tier numeral, on by default**, for every family of 2 or more tiers (at least the families with no MP cost). The "off by default" option does not resolve this finding. Add `ma` (and Trust if it ever has tiers) to `corners.calm.bottom_right`, and correct Q2's "already kept calm". As a secondary rule, require a minimum step between adjacent tiers (for example, core Y +0.03 or coverage +3 points per step), flagged when it is not met. |
| 5 | **The calm-corner rule allows MP-cost text below 4.5:1.** The MP cost is 12 px pink (`M.MP_COLOUR`, Y 0.452) with only a 1 px one-sided drop shadow, which is not an outline. Over a corner with mean Y 0.10 (the guide's limit) it reaches **3.35:1**. It needs a corner Y of at most **0.062** for 4.5:1. The keybind label (`C.title`, Y 0.937) is fine at 6.6:1. Two further gaps: the rule uses a **mean**, so bright sparks under the glyphs pass; and the 32×32 zones (≈10 px at 40) look **smaller than the labels**. By estimate, a "c1" keybind covers about 14×11 art px at 40 px (≈45×35 at 128) and a 3-digit MP cost about 18×12 (≈58×38). | SC 1.4.3 Contrast (Minimum) | S3 Medium | BLOCKING | Bottom-left zone (spells, Trust): **95th-percentile Y ≤ 0.06**. Other zones: 95th-percentile Y ≤ 0.10, keeping the 15 % mask share. Size each zone from the real label boxes measured in `preview.py` at UI scale 1.0, including 2- and 3-character labels. Alternative on the UI side (see the trade-offs): a full outline or a small dark plate behind corner text makes it legible over any art and lets the zones stay small. |
| 6 | **The contrast formula assumes the subject is lighter than the background.** The guide uses (Ȳs + 0.05) / (Ȳb + 0.05), with the subject defined as the Otsu class whose centroid is nearer the centre. A ring (Dark's "hollow void with a bright rim", Bar- wards, -ga rings) has its centroid at the centre for **both** classes, so the dark class can be chosen. The ratio then drops below 1 and the icon fails for the wrong reason. | SC 1.4.11 Non-text Contrast (measurement) | S3 Medium | ADVISORY | Use WCAG's form: (L_lighter + 0.05) / (L_darker + 0.05). Choose the subject class by a defined tie-break (for example, the class with less of the outer 4 px ring). Log which class was taken. |
| 7 | **Comparing mean class luminance does not check the thin parts that carry the cue.** Bolts, rays and shard edges blend into the background after Lanczos 128→40, so they may fall outside the Otsu mask while the mean still passes 3:1. SC 1.4.11 applies to the parts needed to understand the graphic. | SC 1.4.11 Non-text Contrast | S3 Medium | ADVISORY | Add a boundary check at 40 px: along the mask edge, compare the pixel 1 px inside with the one 1 px outside. The 10th percentile of those ratios should be ≥ 3:1 as the target (report it at first and set the gate from the pilot). |
| 8 | **The Dark accent is 2.70:1 against its own background centre**, the only accent below 3:1 (Water 3.41, Fire 3.46, Thunder 3.74 are close). Dark icons get their contrast only from a near-white rim, and the cue rules allow a dark core. | SC 1.4.11 Non-text Contrast | S3 Medium | ADVISORY | Either require Dark's rim to be at least Y 0.184 (3:1 against `#3B254B`) and test it, or lighten the Dark accent slightly. That also changes `W.ELEMENT` for glyphs and skillchain glows (see the trade-offs). |
| 9 | **Dims are tested one at a time, but the hotbar stacks them.** A spell that is short of MP **and** on recast (common right after a cast) gets 55 % `#1F0000` and then 60 % black. Any icon then falls to **1.10–1.30:1**, whatever the art does (computed for 3:1 and 4.5:1 icons on backgrounds with Y 0.02–0.14). Under the single recast dim, a 3:1 icon on a very dark background (Y 0.02) keeps 1.38:1, below the guide's 1.4 hard limit. The guide's note "a 3:1 icon keeps 1.4:1" holds only for background Y ≥ about 0.03, so on dark grounds the dim test is the tighter gate. The recast timer text also sits on the subject's core. Dimmed and inactive states are exempt from SC 1.4.11, so this is a playability issue, not a compliance failure. | SC 1.4.11 Non-text Contrast (inactive components exempt) | S3 Medium | ADVISORY | For ui-programmer: draw at most one dim. During recast, skip the short-of-MP dim or use a lighter one and let the timer say "recast". Add the stacked case to `score.py`'s overlays as a reported (not gated) number. The guide could note that icons on the darkest grounds (Dark, Fire, Water) will usually fail the dim test before the 3:1 test. |
| 10 | **Traits are always dimmed.** In Actions & Traits, `canUse` is false for every trait, so each trait icon always sits under 50 % black, its "inactive" look. Traits are also held to saturation ≤ 0.35. A 4.5:1 trait drops to 1.97–2.65:1. | SC 1.4.11 (inactive exempt) | S3 Medium | ADVISORY | Either score traits' inactive-dim contrast against the **target** (1.8), since it is their normal look, or have ui-programmer not dim traits (passive is not "unusable"). Decide before the pilot so trait art is tuned for the right look. |
| 11 | **40 px is not the smallest size drawn.** In Actions & Traits, list rows draw the art at about **31 px** (40 px row, 34 px slot, 4 % inset) and tiles at about 38 px. A UI scale below 1.0 shrinks every size. | SC 1.4.11 Non-text Contrast; SC 1.4.1 | S3 Medium | ADVISORY | Run the contrast, clutter and cue-rank checks at the smallest size drawn (31 px) as a reported second size, and gate on 40 px. State the smallest UI scale XI:HQ supports, and test icons at that size. |
| 12 | **The weapon-skill element is colour only at 40 px.** The cue is "sparks or fragments, ≤ 15 % of the canvas". At 40 px those are 1–3 px dots, too small to have a shape, and the ≤ 5-component clutter limit pushes against them. Ember `#F2804D` (no property) and the Fire accent collapse under deuteranopia (ΔE 4.1). Skillchain properties are also shown as text (tooltip, and the live skillchain label on the slot), so colour is not the only carrier. | SC 1.4.1 Use of Color | S3 Medium | ADVISORY | Choose one: (a) the motion arc itself takes the cue form (flame-edged arc, zigzag arc, wave arc, shard trail), so it is part of the main shape and is checked by cue rank; or (b) the guide states that the weapon-skill accent is decorative and carries no information on its own. Do not claim (a) while drawing (b). |
| 13 | **Category backgrounds collapse widely, and §7's subject types overlap where categories sit side by side.** Pairs of background centres with ΔE < 10, out of 105: normal vision 7 (Water spell / General **4.9**), protanopia 32, deuteranopia 32, tritanopia 20, greyscale **92**. The greyscale result is expected, because every centre is held to Y 0.03–0.13. Pairs that matter on a bar: **Job ability / Pet** (protanopia 4.9, deuteranopia 6.6, greyscale 0.2), **Non-elemental / Trust** (deuteranopia 0.9), **Weapon skill / General** (greyscale 0.1). So shape must carry category, but the vocabularies overlap: BST job abilities ("beast paw, claw marks") vs pet commands ("attacking part"); SMN job abilities ("avatar sigil") vs Blood Pacts ("the avatar's signature part"); PLD's "heater shield" vs Enhancing's "ward, shield"; job-ability "emblem" vs General and Trait "symbolic object". Partial text cues exist: MP cost on spells, the Ready badge, and the "Trait" label in Actions & Traits. | SC 1.4.1 Use of Color | S3 Medium | ADVISORY | Say in §3 that backgrounds are a secondary cue. Make the vocabulary disjoint for categories that share a bar: BST job abilities use whip, leash or jug, never a creature part; SMN job abilities use circle or crystal, never an avatar part; PLD job abilities show a gesture with the shield, never a ward dome. Optional: a category zero-shot check like cue rank, reported only. |
| 14 | **Ice and Light are both "thin straight things radiating from a centre"** (shards vs rays). Their colours do not collapse in any simulation (lowest is greyscale 11.8), so this is not a failure today. It is the closest shape pair, and close to the line in greyscale. | SC 1.4.1 Use of Color | S4 Low | ADVISORY | Add a Light/Ice row: Light is lines of light from one point with a star glint and no facets; Ice is filled faceted wedges (as in finding 1). |
| 15 | **The painted defaults drop the initials that the glyphs show today.** `W.actionGlyph` draws the action's initials, a text cue that does not depend on colour or on recognising the art. Painted icons replace it on every action. | SC 1.4.1 Use of Color (supporting cue removed) | S3 Medium | ADVISORY | Keep a setting to use glyphs instead of painted defaults (or to overlay the initials). It is cheap, and it gives a fallback to players who cannot read the art at 40 px. |
| 16 | **The human greyscale test is not measurable as written.** §1's "Cover the colour: if the element can't be named, re-roll" names no reviewer, no grid size and no pass rate, and the planned CVD grids do not place colour-collapse partners next to each other. | SC 1.4.1 Use of Color (verification) | S4 Low | ADVISORY | Define it: the art-director or the user reviews the greyscale 40 px hotbar strips. Grids for each simulation put each collapse pair side by side (Thunder next to Water, Ice next to Wind and Thunder, Job ability next to Pet). Pass means the element is named correctly at first sight; failures get REROLL. |

**BLOCKING: 5** (findings 1–5). ADVISORY: 11.

---

## NOT ASSESSED

| Criterion | WCAG Criterion | Gate |
|---|---|---|
| Subject/background contrast of any real icon at 40 px and 31 px | SC 1.4.11 | NOT ASSESSED — no icons generated yet |
| Whether each element cue is recognisable at 40 px in greyscale and under each simulation | SC 1.4.1 | NOT ASSESSED — no icons; no simulated grids (`a11y.py grids` has nothing to read) |
| SigLIP cue rank compared with human judgement | SC 1.4.1 | NOT ASSESSED — no pilot verdicts to calibrate against |
| Whether adjacent tiers can be told apart at 40 px | SC 1.4.1 | NOT ASSESSED — no tier families generated |
| Recognisability under each dim, and under the stacked dims, on real art | SC 1.4.11 (inactive exempt) | NOT ASSESSED — no icons |
| XIV look: darkness of the imported recast sweep, and the bevel and gloss of the imported slot frame over the art | SC 1.4.11 | NOT ASSESSED — the imported pieces are not in the repo; needs `preview.py` pictures with the XIV look (kept under `J:\AITools\icon-gen\review\`) |
| Real sizes of the corner labels (font metrics, 2- and 3-character keybinds, 3-digit MP) | SC 1.4.3 | NOT ASSESSED — sizes in finding 5 are estimates; needs `preview.py` measurements |
| Colour space of in-game blending. The guide assumes sRGB alpha blending, but Ashita's ImGui goes through the game's D3D path, and the result there has not been checked. | SC 1.4.11 | NOT ASSESSED — needs a hand check in game (the user's, per plan §7c) |
| Category recognisability by subject type on real art | SC 1.4.1 | NOT ASSESSED — no icons |

---

## What the planned automated checks should add

1. **Contrast:** use the WCAG lighter/darker order (finding 6). Add a boundary-contrast percentile (finding 7). Run at 40 px (gate) and 31 px (reported).
2. **Overlays:** keep the four single dims and add short + recast as a reported number (finding 9). Score traits' inactive dim against the target (finding 10).
3. **Coverage and components:** keep as they are. For tier families, add a minimum step in core Y or coverage (finding 4).
4. **Cue rank:** run at 40 px, in greyscale (enough for the accents, because the greyscale collapse set covers every CVD collapse set). The action's element must beat each of its collapse partners from `collapse_pairs` (findings 2 and 3).
5. **Corners:** use 95th-percentile Y instead of the mean; bottom-left ≤ 0.06; zone sizes from measured label boxes; bottom-right calm for spells (findings 4 and 5).
6. **CVD and greyscale grids (`a11y.py grids`):** show 40 px hotbar strips, place collapse partners next to each other, and include the Job ability/Pet and Non-elemental/Trust background pairs (findings 13 and 16).
7. **Palette guard:** re-run `a11y.py palette` and fail the build if a new collapsing pair has no row in §4 (finding 2).

---

## Trade-offs for the user

Each item below is one where an accessibility need meets the art direction. Both sides are stated. Accessibility
stays as recommended unless you choose otherwise and accept the cost.

1. **Tier numeral overlay (Q2, finding 4).**
   - *Accessibility:* a small numeral drawn by XI:HQ, on by default, is the only at-a-glance tier cue for songs and ninjutsu, and the most reliable one for everything else.
   - *Art:* the guide prefers a clean square, and the numeral needs a third calm corner on spells (top-left keybind, bottom-left MP, bottom-right tier), which limits composition.
   - *Middle option:* draw the numeral only on families with no MP cost. That fixes the blocking cases with less change to the look.
2. **Corner text legibility (finding 5).**
   - *Accessibility, art side:* larger, darker corner zones (bottom-left 95th-percentile Y ≤ 0.06) push the subject toward the centre and dim more of every spell's corner.
   - *Accessibility, UI side:* a full outline or a small dark plate behind corner text fixes legibility over any art and lets the zones stay small. It adds a visible element that XIV's look does not have.
   - One of the two is needed. You choose which.
3. **Dark accent (finding 8).**
   - *Accessibility:* lighten `#8C59B3` until it reaches 3:1 against its ground, or require and test a light rim.
   - *Art and P2 ("One UI"):* the accent equals `W.ELEMENT`, so lightening it also changes the Dark glyph and the skillchain glow, and moves Dark closer to Thunder in hue. The tested-rim option leaves the colour as it is.
4. **Weapon-skill element (finding 12).**
   - *Accessibility:* if the icon is meant to show the element, the arc must take the cue's shape.
   - *Art:* the guide wants the weapon and its motion to lead, with the element as small sparks.
   - Either way is acceptable if the guide says which one it is. Claiming information that only colour carries is not acceptable. Q3's two-tone arc would add colour without shape and does not help here.
5. **Category vocabulary (finding 13).**
   - *Accessibility:* disjoint subjects for BST and SMN job abilities vs pet commands, and for PLD shields vs Enhancing wards.
   - *Art:* this removes some of the most natural job emblems (BST's paw, SMN's avatar).
   - Backgrounds cannot fix this without breaking the dark, calm grounds: any set of grounds held to Y 0.02–0.14 collapses in greyscale.
6. **Stacked dims and the trait dim (findings 9 and 10).** These are UI changes, not art changes.
   - One dim at a time keeps the icon recognisable, but loses the visual "short of MP" signal while a recast runs (the MP text still shows the cost).
   - Not dimming traits makes passive skills look usable.
7. **Glyph fallback (finding 15).**
   - *Accessibility:* a setting that keeps the initials glyphs.
   - *Art:* two looks to maintain, and players who switch it on never see the painted set.

Q1 (Light background): neutral for accessibility. Backgrounds are not a reliable category or element cue under
colour blindness whichever option is chosen, so the Light rays-and-star cue (findings 2 and 14) matters more than
the ground. Q4 (Trust): the teal ground and aqua ring are the same for every Trust, so the emblem's shape alone
tells companions apart. Choose emblems that differ in silhouette, not only in colour.

---

Next steps, if you want them: turn findings 1–5 into exact edits for the art-director's next draft, and turn
findings 5, 9, 10 and 15 into requirements for ui-programmer.
