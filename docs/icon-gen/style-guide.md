# Default action icons: style guide

Status: **draft 3, in use for the pilot and night run** (art direction, plan §7a). Uncommitted until the user
approves it. Revised after the UX review (`reviews/style-guide-ux.md`, findings U1–U22, trade-offs T1–T5) and the
accessibility audit (`reviews/style-guide-a11y.md`, findings A1–A16); the sign-off is
`reviews/style-guide-signoff.md`. `prompts.py` and `score.py` read the values in the `icon_style` block (§11);
where prose and the block disagree, the block wins and the prose is a bug. Items marked **(Dn)** follow a decision
in §12, taken on the recommendation while the user was away; the art is tuned as though the XI:HQ code changes
listed there already exist.

Style version: `icon-style-8` (2026-12-08, the end-to-end test of AltanaViewer references). Any change to §10's STYLE text or to §11 bumps it (it goes into each seed and the
manifest, plan §4). **Shipped icons are stable**: once released, an icon changes only for a real fault, and every
changed icon is listed in the release notes (players learn icons by shape; U18).

Pillars every rule below traces to (from `plan.md` and XI:HQ's UI rules):

| | Pillar | Means |
| --- | --- | --- |
| P1 | **Reads at hotbar size** | gated at ≈ 40 px (hotbar art at 1080p); checked down to 31 px (Actions rows) |
| P2 | **One UI** | agrees with XI:HQ's glyph colours (`W.ELEMENT`, `KIND`), its slot frames and the hotbar's overlays |
| P3 | **Ours** | XIV's action icons inspire the look in words only; XIV pixels are used only by the local similarity check (plan §5, R2), never by the generator |
| P4 | **Colour is never the only cue** | every element has a shape; every category a subject type; neighbours on a bar differ by shape (WCAG SC 1.4.1) |

---

## 1. Visual identity

**One bright, painted subject, lit from the upper left, glowing in its element's colour on a deep gradient in its
category's colour, with calm dark corners.** When in doubt, the version that reads better at 40 px in greyscale,
next to its neighbours, wins.

The set is the painted counterpart of XI:HQ's FFXIV-style frame: the theme supplies the slot, the gold and the
chrome; the icon supplies only a square, full-bleed picture that sits inside it. Icons are richer than the glyphs
they replace but say the same thing in the same colours: a fire spell's glyph is a `#F26140` disc, its icon an
orange-red flame on deep ember red-brown.

| Principle | Design test | Pillar |
| --- | --- | --- |
| Silhouette first, rendering second | Two candidates: pick the one whose Otsu mask at 40 px is the clearer single shape, even if the other is prettier at 128 | P1 |
| Neighbours differ by shape | Two icons that sit side by side on a real bar (tiers, one job's abilities, one weapon's skills) and look alike in greyscale at 40 px: change one's subject or composition, not its colour | P1, P4 |
| The frame belongs to the theme | Anything that looks like a border, bevel, rounded corner or outer glow in the art is removed or the candidate re-rolled | P2 |
| Active moves, passive rests | Unsure whether to add a motion arc or burst? Actions: yes. Traits: never | P1, P2 |
| Shape carries the element | Cover the colour: if the element can't be named, or could be its collapse partner (§4), re-roll | P4 |
| Describe, never reference | A prompt word that names a game, an action or a character is replaced by a plain description | P3 |

---

## 2. Frame and finish

Applied in code (`finish.py`), identical on every icon, in this order. Coordinates are at 128 × 128, origin top
left; alpha is the layer's opacity over the art.

| Step | What | Exact values |
| --- | --- | --- |
| 1 | Trim | the generation is square (768 × 768); trim 1.5 % per side (≈ 12 px) to drop edge artefacts |
| 1b | Detile | the generator often paints a tile: a straight bright or dark line ring parallel to the edges. Search each side's band **2–16 %** inset (on the trimmed image, greyscale) for the row/column with the strongest mean gradient; a side has a line when that gradient is ≥ **3×** the band's median. If **≥ 3 sides** have a line at insets within **±2 %** of each other, crop a centred square just inside the innermost of them plus **1 %**, then continue. Logged per icon; the pick's crop is shown on the sheet. If the crop would leave the subject's bounding box above 90 % of the canvas, don't crop: flag **framed** instead (re-roll) |
| 2 | Resize | Lanczos to **128 × 128**, sRGB, opaque, no alpha channel |
| 3 | Sharpen | unsharp mask radius **0.6 px**, amount **40 %**, threshold **2** (Pillow `UnsharpMask(0.6, 40, 2)`); before any frame layer so lines get no halo |
| 4 | Vignette | multiply by a radial gain: **1.00** inside r ≤ 0.55 R, smoothstep to **0.72** at the corners (R = half-diagonal = 90.5 px, centre 64, 64) |
| 5 | Gloss | white, linear, rows **1–51** (top 40 %): **10 %** at row 1 to **0 %** at row 51, smoothstep tail, no visible edge |
| 6 | Inner shadow | black: rows **118–126** ramp 0 % → **22 %** toward the bottom; cols **121–126** ramp 0 % → **10 %** toward the right |
| 7 | Inner highlight | **1 px** white at **18 %**: row 1 (x 1–126) and col 1 (y 1–126) |
| 8 | Keyline | **1 px** `#0B0D12` at **85 %** on the outermost ring (x 0, x 127, y 0, y 127) |
| 9 | JPG | quality **90**, chroma **4:4:4** (`subsampling=0`), baseline, `optimize=True`, no EXIF, no ICC (sRGB assumed) |

Art inset: none. The art is full-bleed; steps 5–8 overlay it. File size target **6–14 KB**; above **16 KB** is
flagged **busy** (fine noise or clutter compresses badly).

### Where the art is drawn, and what XI:HQ adds

Sizes are the art's own size at 1080p and UI scale 1.0; smaller UI scales and small screens shrink all of them
(a 1280 × 800 screen ≈ 0.74×: hotbar ≈ 30 px, rows ≈ 23 px).

| Surface | Art size | What XI:HQ draws with it | Art consequence |
| --- | --- | --- | --- |
| Hotbar, drawn look (`hotbar.lua` `face`) | ≈ 40 px (48 px slot, ≈ 9 % inset) | slot fill `#0D0F14` 55 %, radius 6, 1 px white 12 %; over the art a 1.5 px frame `#D9D9E6` 55 %, radius 6 | no light rim of our own: it would merge with the frame |
| Hotbar, XIV look | ≈ 40 px | XIV's slot piece under the art and XIV's frame piece **over it at full opacity** | the imported frame has its own bevel and gloss, so ours stays faint (10 %) |
| Actions & Traits tiles / rows; Icon window; macro editor | tiles ≈ 38–39 px, **rows ≈ 31 px** | `theme.slot` without an icon: fill `#141414` 90 %, radius 5, 1 px `C.line` `#8C7A5C` at 50 %; art on top at 4 % inset; **no frame over the art in either look** | square art inside a rounded line: corners must be dark so the corner wedge disappears |
| Tooltip header | ≈ 37 px | the art **bare** on the tooltip panel: no slot, no frame | the keyline and dark corners are the only edge |
| Drag ghost | ≈ 38 px | the art **bare**, in the foreground, over anything | as tooltip |
| Cast bar (yours and the target's, `hud.lua`) | per HUD size | as Actions (`theme.slot` empty, then the art) | as Actions; a monster's move keeps the glyph (D8) |
| Hover / pressed | | hover by an **outline** (D8), no fill over the art; `theme.slot`: 2 px `#FFD68A`; flash `#FFD68A` 40 % | no full-perimeter gold or bright outline in the art (reads as hover) |
| Skillchain / burst | | glow rings in `W.ELEMENT` colours outside the slot; 2 px frame; label band over the **bottom 15 px** at 72 % black | no outer glow; the band hides the bottom ≈ 30 % (and the MP cost), so the core sits at or above centre; the tier mark is placed clear of the band (D2) |
| Recast | | 60 % black (drawn look) or XIV's sweep, and the seconds, 17 px, **centred over the core**; **one dim at a time** (D8) | expected: the core is covered while recasting |
| Short of MP/TP | | 55 % `#1F0000` plus a **non-colour cue** on the MP/TP text (D8) | the state no longer rests on the tint alone |
| Text on the slot | | keybind top-left (every slot), MP cost bottom-left (spells), Ready charges top-right (pet), item count bottom-right (items), tier mark (D2); every corner label drawn with a **full outline or small dark plate** (D5) | the corner rules in §6 |

The art bakes **none of**: rounded corners, a border or bevel wider than the 1 px keyline, an outer glow, a drop
shadow, a coloured rim around the square.

---

## 3. Palette

Accent = rim light, glow, sparks, motion arcs. Background = a radial gradient, centre colour at (64, 58), corner
colour at the corners; corner = centre × 0.33 (sRGB). Prompts use the **words** columns; scripts use the hexes
(prompts never contain hex codes, §9).

**Backgrounds are a secondary cue.** Every ground is held to Y 0.02–0.14, so in greyscale nearly all pairs
collapse (A13), and several collapse under colour blindness (job ability / pet, non-elemental / Trust, weapon
skill / general). Category is carried by subject type (§7); element by shape (§4).

### Elements (spells, and the accent for any elemental action)

| Id | Element | Accent (= `W.ELEMENT`) | Accent words | Spell bg centre | Corner | Bg words |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | Fire | `#F26140` | orange-red | `#66291B` | `#220E09` | deep ember red-brown |
| 1 | Ice | `#73C7FA` | pale icy cyan | `#305469` | `#101C23` | deep cold steel-blue |
| 2 | Wind | `#73E080` | bright jade green | `#305E36` | `#101F12` | deep forest green |
| 3 | Earth | `#D1A859` | golden ochre | `#553A24` | `#1C130C` | dark umber brown |
| 4 | Thunder | `#C780FA` | electric violet | `#543669` | `#1C1223` | deep violet-indigo |
| 5 | Water | `#4D8CFA` | vivid azure blue | `#203B69` | `#0B1423` | deep ocean blue |
| 6 | Light | `#FAF2BF` | warm ivory white | `#6E6648` | `#242218` | muted dusky gold (D1) |
| 7 | Dark | `#8C59B3` | dusky purple | `#3B254B` | `#130C19` | near-black plum |
| – | Non-elemental | `#D8DCE6` | silver-white | `#45474E` | `#17171A` | dark pewter grey |

Light covers 231 in-era spells (most healing and enhancing), so its ground is the most-seen in the set. It is
lighter and less saturated than Earth's and the job-ability amber (Y 0.13 / 0.05 / 0.08). Dark's accent is only
2.70 : 1 against its own ground (A8); the colour stays (D6), and Dark icons get their contrast from a rim of
Y ≥ 0.184 (3 : 1 against `#3B254B`), checked in §6.

### Categories

| Category | Key | Glyph colour (`KIND`) | Bg centre | Corner | Bg words | Accent |
| --- | --- | --- | --- | --- | --- | --- |
| Spells | `ma` | element | per element (above) | | | element |
| Job abilities | `ja` | `#EBB859` | `#6B4614` | `#231707` | deep burnt amber | `#EBB859`, or the element if the ability has one |
| Pet commands | `pet` | `#99D999` | `#44522A` | `#161B0E` | dark moss olive | the move's element (Blood Pacts: the avatar's), else `#99D999` |
| Weapon skills | `ws` | `#F2804D` | `#4A3A34` | `#181311` | smoked steel with a warm ember tint | skillchain element (below; D3) |
| General, mounts | `cmd` | `#B3B3BF` | `#2F3E5A` | `#10141E` | dark slate blue | `#B3B3BF` silver |
| Trust | `ma` (Trust) | element (glyph) | `#1F5450` | `#0A1C1A` | deep teal | `#7FE0D8` pale aqua |
| Traits | `trait` | none | `#4E4636` | `#1A1712` | muted dark taupe brown, desaturated (not "parchment": it paints torn paper edges) | element if it has one, else `#C8B88A`; saturation ≤ 0.35 everywhere |
| Macros | `macro` | `#8CBFF2` | keep the glyph; a setting keeps glyphs for every action (D8) | | | |

### Weapon-skill accent and arc (D3)

The accent is the element of the **first** property in `lib/wsprops.lua`. Level-2 properties use the first
element of their burst pair in `modules/ui/skillchain.lua` (`M.BURST`); level-3 use their own element. This gives
each weapon skill one fixed colour. It does **not** match the hotbar's skillchain glow in general: the glow shows
the chain being made, which depends on the opener (UX answer to Q3). The colour is backed by shape: the motion
arc takes the element's cue form (below).

| Property | Element | Property | Element |
| --- | --- | --- | --- |
| Liquefaction | Fire | Fusion | Fire |
| Induration | Ice | Fragmentation | Wind |
| Detonation | Wind | Distortion | Water |
| Scission | Earth | Gravitation | Earth |
| Impaction | Thunder | Light | Light |
| Reverberation | Water | Darkness | Dark |
| Transfixion | Light | none | `#F2804D` ember |
| Compression | Dark | | |

The **motion arc takes the element's cue form** (§4) and covers **≥ 25 %** of the canvas (mask share at 40 px): a
flame-edged arc for Fire, a trail of filled shard wedges for Ice, an open curling ribbon for Wind, a trail of rock
chunks for Earth, a jagged one-line arc for Thunder, a wave-crest arc with bubbles for Water, a ray-fringed arc
with a star glint for Light, a smoke-trailed arc for Dark. The weapon stays the largest single part; arc and
weapon join into one shape (dominance, §6). Cue rank (§4) applies to weapon skills like any elemental action
(A12). Weapon skills with no property use ember `#F2804D` and a plain arc; ember and Fire collapse under
deuteranopia (ΔE 4.1), told apart by the plain arc vs the flame-edged one.

---

## 4. Element shape cues

Mandatory in every elemental motif, in the art itself, readable at 40 px in greyscale. The cue is the subject for
elemental damage spells; the weapon-skill motion arc (≥ 25 %, §3); and a small secondary element elsewhere,
**10–15 %** of the canvas on non-damage spells (healing, status removal, enhancing; D7) so it does not repeat
across a healer's bar, ≥ 10 % on other actions. Each cue is a different **kind** of
shape: filled wedges, one line, open curves, blocks, round forms, rays, soft smoke, tongues.

| Element | Primitive | Must show | Must not show |
| --- | --- | --- | --- |
| Fire | wavy **tongues** | 3–5 flame tongues rising from a shared base, wavy sides, ragged pointed tops, rising ember dots | round drops, straight edges, a single line |
| Ice | filled **wedges** | ≥ 3 filled, wedge-shaped crystals with flat facets, each ≥ 3 px wide at 40 px, straight edges, one hard white facet; no branches | a single zigzag line; thin rays; curves |
| Wind | open **curves** | 2–4 open curling ribbons with tapering ends swirling round the centre; optional leaves | filled shapes, straight edges, closed rings |
| Earth | heavy **blocks** | 2–5 opaque angular rock chunks (≤ 2 : 1), bottom-weighted, cracked; glow only inside cracks; dust puffs | thin crystals, curls, inner glow |
| Thunder | one jagged **line** | **one continuous line** turning ≥ 3 times at sharp corners, white core, branches thinner than the trunk | a cluster of separate straight spikes; filled wedges; round forms |
| Water | **round** forms | a smooth teardrop (round bottom) and/or a cresting wave curl, plus 2–4 round bubbles | points (except the drop's tip), ragged edges, straight lines |
| Light | **rays** from a point | ≥ 6 thin straight rays from one bright point, plus one four-point star glint; lines of light, no facets, no fill | facets, wedges, zigzags, curls |
| Dark | soft **smoke** | billowing violet smoke tendrils with soft edges | hard lines, bolts, facets |

### Collapse pairs and what separates them

Every pair whose accents collapse (CIEDE2000 < 10) in `J:\AITools\icon-gen\review\palette-cvd.md`, plus the
closest shape pairs. Greyscale collapses include every protan, deutan and tritan collapse, so greyscale checks
cover them all (A3). Re-run `a11y.py palette` whenever an accent changes; a new collapsing pair without a row here
fails the build (A2).

| Pair | Collapses in (ΔE) | Separated by |
| --- | --- | --- |
| Fire / Water | greyscale 0.5 | ragged tongues vs round drop and bubbles |
| Ice / Wind | greyscale 2.9, tritan 8.4 | straight filled wedges vs open curved ribbons |
| Ice / Earth | greyscale 4.3 | thin translucent wedges radiating vs heavy opaque blocks, bottom-weighted |
| Earth / Thunder | greyscale 4.5 | blocks vs one jagged line |
| Fire / Thunder | greyscale 4.8 | several wavy tongues vs one sharp-cornered line |
| Thunder / Water | protan 1.5, greyscale 5.2, deutan 8.8 | jagged line vs round drop and bubbles |
| Wind / Earth | deutan 6.8, greyscale 7.2 | open curves vs closed blocks |
| Ice / Thunder | deutan 7.8, greyscale 8.8 | several filled wedges vs one continuous line |
| Wind / Light | greyscale 8.9 | curved ribbons vs straight rays from one point |
| Fire / Earth | deutan 6.8, greyscale 9.3 | tall wavy open-topped tongues vs blocky chunks |
| Earth / Water | greyscale 9.8 | angular blocks vs round forms |
| Ice / Light (shape only; colours 11.8 in greyscale) | – | filled faceted wedges vs thin unfilled rays and a star |
| Thunder / Dark (shape only; hue-near, 17.6) | – | hard jagged line vs soft smoke |
| Weapon-skill ember / Fire | deutan 4.1 | plain arc vs flame-edged arc (D3) |

Check (`score.py`, cue rank): SigLIP zero-shot over the eight cue phrases (§11) on the **greyscale 40 px** image,
upsampled to the model's input size. **Hard pass:** the action's element ranks **top 2** and **outranks every
collapse partner** listed above. Reported, not gated: the same at 31 px. On the pilot, SigLIP's verdicts are
compared with the human review of the greyscale grids (§6) and the gate is set from that agreement.

---

## 5. Silhouette and composition

| Rule | Value |
| --- | --- |
| Subjects | **one** dominant subject; secondary elements (cue, sparks, arc) attach to it, never compete |
| Size | subject bounding box's longest side **60–80 %** of the canvas (77–102 px at 128) |
| Centring | mask centroid within **±8 %** of centre horizontally, **−10 % to +5 %** vertically (slightly high: the burst band covers the bottom) |
| Edges | the subject never touches the edge; light and effects may, but ≤ **15 %** of the outer 4 px ring is brighter than Y 0.35 |
| Light | key light from the **upper left** (10–11 o'clock); rim light in the accent colour on the lower-right edge; bright core at or just above centre |
| Values | background dark (centre Y 0.02–0.14), subject midtones, a near-white core (brightest 2 % of pixels at 128: mean Y ≥ **0.60**; Dark: its rim meets this) |
| Background | the category's radial gradient only; smooth; hue within **±25°** of the category's centre hue (low-saturation categories: saturation within ±0.12) |
| Weapons | on a **35–55°** diagonal, grip lower left, head or tip upper right, so the keybind corner stays clear |
| Viewpoint | three-quarter or flat side view; no extreme perspective, no tiny distant subjects |

**Never in the art:** text, letters, numbers, runes or glyph-like symbols, musical notes, borders, frames, UI
elements, watermarks, signatures; human or humanoid faces as the main subject (a creature may appear in side
profile); full human figures; scenery, ground, floor, horizon, sky; multiple unrelated objects; photographic
realism; flat vector clip-art.

Hands are allowed, cropped at the wrist or forearm; they appear in several categories (healing, ninjutsu, job
gestures, Trade), so the pilot watches mixed bars for a run of hands (U20).

---

## 6. Readability thresholds

Measured by `score.py` on the finished JPG. "At 40 px" = Lanczos 128 → 40; "at 31 px" likewise. Y = relative
luminance (linear sRGB, 0.2126/0.7152/0.0722). Mask = Otsu threshold on luma at the test size. **Subject class**:
the Otsu class with the smaller share of the outer 4 px ring (tie: the one whose centroid is nearer the centre);
the class taken is logged (A6). **Contrast** is WCAG's: (Y_lighter + 0.05) / (Y_darker + 0.05) of the two
classes' mean Y, whichever is lighter.

Sizes: **40 px gates**; **31 px** (Actions rows) gates contrast only and reports the rest; **23 px** (UI scale
0.74) is reported.

| Check | Hard (fail = never picked) | Target (scored) |
| --- | --- | --- |
| Contrast at 40 px | **≥ 3.0 : 1** (SC 1.4.11) | ≥ 4.5 : 1 (score 0 at 3.0, 1 at 7.0) |
| Contrast at 31 px | **≥ 3.0 : 1** | reported |
| Edge contrast at 40 px: along the mask boundary, Y 1 px inside vs 1 px outside, 10th percentile of the ratios (A7) | reported; gate set from the pilot | ≥ 3.0 : 1 |
| Subject coverage at 40 px | **25–65 %** | 35–55 % |
| Clutter: 8-connected mask components ≥ 3 px at 40 px | **≤ 5** | ≤ 3 |
| Dominance: largest component's share of the mask | **≥ 50 %** | ≥ 70 % |
| Recast dim, 60 % `#000000` over | contrast **≥ 1.4 : 1** | ≥ 1.8 : 1 |
| Can't-use dim, 66 % `#141414` over (hotbar) | **≥ 1.4 : 1** | ≥ 1.8 : 1 |
| Inactive dim, 50 % black (Actions & Traits; not traits, which are undimmed, D8) | **≥ 1.4 : 1** | ≥ 1.8 : 1 |
| Short of MP/TP, 55 % `#1F0000` over | **≥ 1.4 : 1** | ≥ 1.8 : 1 |
| Stacked: short, then recast (A9) | reported only; XI:HQ draws one dim at a time (D8) | – |
| State difference: ΔE2000 between the icon under can't-use and under short (U8) | reported; the state is carried by a non-colour cue (D8) | – |
| Text detector (SigLIP "text, letters, writing" vs "no text") | **≤ 0.60** | ≤ 0.40 |
| Element cue rank (§4) | **top 2 and above every collapse partner** | top 1 |
| Core brightness (§5) | **≥ 0.45** | ≥ 0.60 |
| Dark rim (element 7): 95th-percentile Y of the subject's outer 2 px | **≥ 0.184** (D6) | ≥ 0.25 |
| Category zero-shot (subject type, §7) | reported | – |

The dims are alpha blends in sRGB, as ImGui draws them (blending in game through the D3D path is unverified; the a11y audit lists it as NOT ASSESSED).
A 3 : 1 icon keeps ≈ 1.4 : 1 under a 60–66 % dim only on grounds with Y ≥ 0.03, so on the darkest grounds (Dark,
Fire, Water) the dim checks are usually the tighter gate. The stacked case (1.1–1.3 : 1 whatever the art does)
does not occur once XI:HQ draws one dim at a time (D8); it stays reported.

### Calm corners

XI:HQ draws every corner label with a full outline or a small dark plate (D5), so legibility no longer depends on
the art beneath; the zones keep the art from fighting the labels and the rounded frame. Sizes are width × height
at 128 (≈ 10 px at 40).

| Zone | Size | Calm for | 95th-pct Y | Mask share | Because |
| --- | --- | --- | --- | --- | --- |
| Top-left | 32 × 32 | **every** icon | ≤ 0.10 | ≤ 15 % | keybind |
| Bottom-left | 32 × 32 | spells, Trust | ≤ 0.10 | ≤ 15 % | MP cost |
| Top-right | 32 × 32 | pet commands | ≤ 0.10 | ≤ 15 % | Ready charges, maneuvers |
| Bottom-right | 32 × 32 | every tier family (spells, songs, ninjutsu), traits, general | ≤ 0.10 | ≤ 15 % | tier mark (D2); item count on items |

Weapon skills and job abilities may cross top-right and bottom-left (no label there for them). Until the outline
exists in code, the MP cost (pink, 1 px shadow) needs Y ≤ 0.062 beneath it for 4.5 : 1; the bottom-left 95th
percentile is reported against 0.06 so the pilot shows how often that would bite.

### Human checks (A16)

The art-director pass (plan §7b) and the user review the **greyscale 40 px hotbar strips** and the simulated
grids (`a11y.py grids`). Pass = the element, and the action within its group, named correctly at first sight;
a failure is a REROLL. The grids are built for comparison, not by category alone:

- **collapse pairs side by side**: Fire next to Water and Thunder; Ice next to Wind, Earth, Thunder and Light;
  Thunder next to Water and Earth; Wind next to Earth and Light; Earth next to Water;
- **category pairs side by side**: job ability next to pet command, non-elemental next to Trust, weapon skill next
  to general;
- **real bars** (U2): a WHM healing bar (Cure tiers, Curaga, Regen, Raise, the -na spells), BLM nuke tiers, a WAR
  ability bar, sword weapon skills, NIN Utsusemi, BRD songs, a mixed bar with FFXI item icons (U19);
- each strip in the drawn look and the XIV look (`preview.py`), with hover, recast and burst states shown (U16),
  drawn as the D2/D5/D8 code changes will draw them (tier mark, outlined corner text, one dim, outline hover).

### Anatomy: never approve a hallucinated limb or feature (hard rule)

An icon with an AI-invented or missing body part is never picked, approved or shipped, whatever else it scores.
This is not a quality preference or a judgement call; there are no exceptions.

- **What counts.** Count every head, face, eye, horn, arm, hand, finger group, leg, foot, tail, wing, braid, weapon
  and other feature, and compare against the action's XI reference (the model render or viewer capture). The
  picture fails if any of these is true:
  - one of them is extra, missing, merged, doubled or growing from the wrong place;
  - it has a third arm (as in the e2e test's Titan), two swords where XI shows one, or a dagger that became a sword;
  - a figure, face or body part appears where the reference has none: a body inside a spell burst, a head shaped
    out of an aura.
- **Doubt is a fail.** "Bad" is the verdict for anything doubtful, half-hidden or ambiguous. There is no
  "probably fine". Partly cropped limbs count only if the reference crops them the same way.
- **Who checks.** Every pick gets its own check against the reference, before any other review. Use the
  numbered sheets from `anatomy.py sheet`, looked at full size, never only the 40 px strips. Record the result
  with `anatomy.py set KEY IDX ok|bad NOTE`. The art director and the user may only approve a candidate that has an
  anatomy "ok".
- **What the code enforces.**
  - `score.py` never picks a candidate marked bad.
  - A bad verdict on the current pick clears it, so the next candidate is picked.
  - A review verdict naming a bad candidate is ignored.
  - `publish.py` publishes nothing while any pick lacks an "ok".
  - If every candidate of an action fails, the action is re-rolled.

---

## 7. Subject vocabulary

The motif line (`actions.csv`) names the subject; this section fixes what kind of subject each category uses, so
categories differ by shape as well as colour. Vocabularies are **disjoint** where categories share a bar (A13; D7).

| Category | Subject type | Motion |
| --- | --- | --- |
| Spells, elemental | the element's cue form itself (§4) | burst, spiral, impact |
| Healing | cupped or open hands releasing light motes; a rising leaf of light | gentle upward |
| Status removal (-na) | the ailment's symbol (as its enfeeble, below) breaking apart in light | outward |
| Enhancing | a ward, shell dome, aura or wing around a central object (never a shield held by a hand: PLD's) | still or slow orbit |
| Enfeebling | one symbol per ailment (below) | downward, binding |
| Dark magic | a siphon vortex, a dark hand pulling a glowing orb | inward |
| Divine | a beam or star of light striking down | downward strike |
| Summoning | the avatar by its signature part (horns, wings, fist, coil, gem), never its face | presence, aura |
| Songs | the instrument (harp, lyre, horn, flute) with sound-wave rings in the family's accent | rings outward |
| Ninjutsu | a hand seal, an unfurling scroll or a throwing star with the effect; Utsusemi: afterimage copies | quick |
| Blue magic | the creature part the spell comes from (tentacle, claw, horn, stinger, maw in profile), blue-violet aura plus the spell's element | the attack's motion |
| Geomancy | a floating ringed orb or bell with a translucent bubble of effect | slow pulse |
| Trust | the companion's signature weapon or emblem over a pale aqua pact ring; no portrait (D4); companions differ in **silhouette**, not colour (neighbour group: no two Trust share a weapon silhouette without a distinct emblem beside it) | still |
| Job abilities | a gesture, gauntlet, tool or emblem of the job (table below) | a shockwave, aura or burst |
| Pet commands | the creature or avatar, side profile or by its attacking part | the attack's motion |
| Weapon skills | the weapon (table below) mid-technique | one of the motion patterns below |
| General | a plain symbolic object | minimal |
| Mounts | the mount's head and neck in side profile | none |
| Traits | one still, symbolic object, centred, heraldic calm | **none** |

Ailment symbols (enfeebles and their -na cures share them): poison, a dripping vial; paralysis, a joint locked in
chains; silence, a bell with its clapper bound; blindness, a veiled eye; slow, a sinking hourglass; bind, a
chained boot; gravity, a heavy weight pressing down; curse, a cracked dark talisman; sleep, a drooping crescent;
dia, a dimming star; bio, a decaying spore cloud; stone (petrification), a cracking stone shell.

General: Attack, a forward sword with a short streak; Ranged Attack, an arrow in flight; Rest, a crescent moon over
a cushion; Check, a magnifying lens; Assist, two gauntlets pointing the same way; Follow, footprints; Lock On, a
reticle ring; Trade, two hands passing a pouch; Sit, a low stool; Dismount, a boot leaving a stirrup.

### Per job (job abilities; their own spells follow the skill rows above)

| Job | Vocabulary | Job | Vocabulary |
| --- | --- | --- | --- |
| WAR | axe, war horn, red rage aura round a gauntlet | SAM | katana, ink-brush crescent, falling petals, headband |
| MNK | wrapped fists, open palm, chi orb | NIN | throwing star, kunai, scroll, hand seal, smoke puff |
| WHM | white staff, lily, halo ring, radiant hands | DRG | lance, wyvern wing, leaping arc |
| BLM | dark grimoire, arcane circle, orb of raw mana | SMN | summoning circle, crystal, sigil ring (never an avatar part: Blood Pacts') |
| RDM | rapier, red feather, twin spell sigils | BLU | creature parts (claw, horn, tentacle) in a blue-violet aura |
| THF | dagger, coin, pouch, footprints, domino mask | COR | pistol, two dice (pips allowed), tricorne hat, card-back |
| PLD | heater shield raised in a gesture, cross-guard sword, holy aura (never a ward dome) | PUP | marionette strings, gears, an elemental cog (Maneuvers) |
| DRK | blade wreathed in shadow, broken chain, blood-red aura | DNC | silk ribbons, curved daggers, spinning foot, steps of light |
| BST | whip, leash, clay jug, feed pouch (never a creature part: pet commands') | SCH | open tome and quill, two-tone light/dark book |
| BRD | harp, lyre, horn, sound rings | GEO | ringed floating orb, bell, effect bubble |
| RNG | bow, arrowheads, quiver, a hawk's wing | RUN | smooth floating stone with an element cue in relief (no letters), runic sword |

### Per weapon (weapon skills)

| Weapon | Canonical silhouette |
| --- | --- |
| Hand-to-hand | a fist in knuckle-guard or claws, seen striking |
| Dagger | short blade, often reverse grip |
| Sword | straight one-handed blade, cross-guard |
| Great sword | broad two-handed blade, long grip |
| Axe | single-bit hand axe |
| Great axe | double-bit two-handed axe |
| Scythe | long curved blade on a long haft |
| Polearm | lance or spear, long tip, haft |
| Katana | single-edged gently curved blade, round guard |
| Great katana | long curved blade, long wrapped grip |
| Club | mace or rod with a flanged head |
| Staff | long staff, carved head or crystal |
| Archery | bow at full draw with a glowing arrow |
| Marksmanship | gun or crossbow, muzzle flash or bolt |

Motion patterns (14): single slash arc, double arc, cross slash, multi-strike lines (3–5), full spin ring,
straight thrust beam, spiral drill thrust, overhead smash with a downward burst, rising arc, descending leap
strike, charged weapon (glow gathering on the blade), projectile volley, shockwave from the point of impact,
piercing shot through a ring. The arc takes the element's cue form and ≥ 25 % of the canvas (§3, D3); with the
weapon it forms one joined shape, the weapon the larger part.

### Pet commands

BST Ready and jug-pet moves: the creature (side-profile head or full body) or its attacking part, with the move's
element cue if it has one. SMN Blood Pacts: the avatar's signature part. **Rage** (offensive): the part striking
toward the upper right with a burst. **Ward** (support): the part at rest with a protective ring or aura. Prompts
describe the creature ("a horned fire beast", "a great silver wolf under a full moon"), never by name.

### Neighbours must differ (U2–U5, U21)

A **neighbour group** is a set of icons that sit side by side on real bars: a tier family; one job's abilities;
one weapon's skills; one job's spells of one skill (e.g. WHM healing and status removal, RDM enfeebles); one
job's pet commands; Trust; General.

- **Motif rule** (prep, before the night): within a group, no two motif lines share both subject noun and
  motion pattern (or composition). Tier families are the exception and follow §8.
- **Weapon skills**: patterns are assigned per weapon in prep; a pattern repeats within one weapon only when the
  two skills also differ in strike count or arc direction.
- **Check** (`score.py`): pairwise SigLIP image cosine on greyscale 40 px within each group; pairs at or above
  **0.92** are flagged **look-alike** on the sheet (starting value, set from the pilot). Not a hard reject: the
  fix is a motif change.

---

## 8. Tiers and families

Family members share one motif and one base seed, so they read as one family: `seed = crc32(f"{family or
key}|{style_version}|{round}")` (a change from plan §4, which seeds per key). The intensity word changes, and with
it the effect; composition stays. Adjacent tiers are told apart by the **tier mark XI:HQ draws** (D2: on by
default, every family of 2+ tiers, bottom-right corner, clear of the burst band); the art's escalation is the
second cue.

Intensity ladder: **faint, steady, strong, bright, radiant, overwhelming**. A family of N tiers takes N evenly
spread steps:

| Tiers | Words |
| --- | --- |
| 2 | steady, radiant |
| 3 (ninjutsu ichi / ni / san; songs I–III) | faint, strong, radiant |
| 4 | faint, strong, radiant, overwhelming |
| 5 | faint, steady, strong, radiant, overwhelming |
| 6 (Cure I–VI) | all six |

Escalation is in the **effect**, never the subject: more particles, a brighter and larger core, more rays or
rings. Subject size stays inside §5's 60–80 %. **Minimum step** between adjacent tiers: core Y **+0.03** or
coverage **+3 points**; a smaller step or a step backward flags **check** on the sheet (U1, A4).

| Form | Composition rule |
| --- | --- |
| -ga | one motif with a wide ring around it (the ring joins the motif: one component); coverage 45–65 % (U13) |
| -ja | a towering burst: bounding box taller than wide (height ÷ width ≥ 1.3) |
| -ra (party) | the motif under a translucent dome arch |
| Bar- | a ward with the element cue inside it |
| En- | a blade wrapped in the element cue |
| Spikes | a ring of spikes in the element's cue around a small shield |
| Storms | a swirling cloud vortex with the cue |
| Songs | one instrument per family; the family motif in the rings; Threnody and Carol take the element |

Tier numerals, roman or arabic, are **never** painted. Prompts never contain them either (they would be drawn).

---

## 9. The XIV action-icon look, in words; prompt rules

Written from looking at the game. Per decision D1 (R2), XIV icons extracted from the user's own install sit in
`J:\AITools\icon-gen\xivref\`, outside the repo, used **only** by the similarity check and the local review page,
never as generator input, training data or a shipped file.

- a single object or gesture, chunky and simplified, large in the square;
- painted, soft gradients, crisp edges on the subject, little texture noise;
- a strong coloured rim light and a hot near-white core, as if the object glows from inside;
- a smooth dark ground in one colour family, darker at the corners; no setting;
- top-left key light; a faint sheen across the top;
- colour family tells the type of action, shape tells what it does.

What we deliberately do differently, so the set reads as ours: our backgrounds are XI:HQ's category colours (§3),
not XIV's job-coloured grounds; element cues are mandatory shapes (§4); weapon skills use our motion pattern list;
our gloss is lighter (10 %) because XI:HQ's frame adds its own.

Prompt rules (`prompts.py` enforces them; a prompt breaking one is a build error):

1. Never the action's name, the job's name, the game's name, "Final Fantasy", "FF", "XI", "XIV", "Square Enix",
   or any proper noun (avatar, creature, place or character names).
2. No hex codes, digits, roman numerals, quotation marks or words in quotes (Qwen-Image paints quoted text).
3. Colours in words only, from §3's words columns.
4. Exclusions live in the STYLE text: with the Lightning LoRA at CFG 1.0 the negative prompt has no effect.
5. One subject per motif line; no "and also".
6. No negations at all (CFG 1.0 draws what a prompt names, "no" included). Say what is there, never what isn't.

Motif brief (for the lines in `actions.csv`; the pilot showed each of these going wrong):

7. **No wielder.** A held object floats on its own, or a hand or gauntlet enters cropped at the wrist. Never verbs
   that need a body: "raised overhead", "at full draw", "held firm", "wielding", "spread wide", "slamming into";
   write "floating upright", "drawn bow floating with an arrow nocked", "a gauntlet cropped at the wrist".
8. **No setting.** Elemental forms and creatures float in mid-air: no campfire, ground, sea, grass, rubble floor or
   curtain. A creature is shown head and shoulders or by its attacking part, close up.
9. **No badge words.** Never "emblem", "crest", "heraldic", "badge", "icon", "tile", "frame", "border", "corners":
   they paint shields, crests and framed tiles. Name the object instead.
10. **Cue words belong to their element.** Outside its own element a motif never uses another element's shape
   words: "crackling" or "lightning" (Thunder), "flaring", "blazing", "flames" (Fire), "faceted", "crystal",
   "frost" (Ice). Non-elemental abilities use "aura", "glow", "pulse", "shockwave ring".
11. **No person in a possessive.** "a soldier's axe", "a knight's sword", "a dancer's chakram" paint the soldier,
   the knight, the dancer. Name the object and its features: "a war axe with a bronze cog on its blade".

---

## 10. Prompt text

Every prompt is `MOTIF + STYLE + CATEGORY + ELEMENT`, joined with single spaces (the motif first: icon-style-5).

```
STYLE (icon-style-8) =
"Close-up fantasy painting, hand-painted digital art with clean soft shading, rich saturated colour. It fills most
of the picture as one bold clear shape that reads at a very small size, lit by a strong coloured rim light. Behind
it a smooth dark gradient."
```

**icon-style-8 (2026-12-08, end-to-end test of AltanaViewer references).** Spells, abilities and blood pacts now
start from XI's own effects played in AltanaViewer, and weapon skills from the character animations (one race per
weapon). The test showed the weapon-skill line's `{ws_arc}` materials (stone, lightning) overriding the capture: Fast
Blade drew rock debris and Heavy Swing purple lightning. XI shows every weapon skill with the same flash: a white-gold
trail, tall shafts of golden light and amber sparks. The line now describes that flash and no longer uses `ws_arc`
(the skillchain element belongs to the skillchain, not the weapon skill). A follow-up test of
0.6 / 0.65 / 0.7 set the denoise per reference kind: 0.65 for Blender renders of XI's models (0.7 drifted Titan's
colours), 0.7 for AltanaViewer captures (`capture:` references; 0.6 kept the reference too closely), item icons
stay at 0.75. Effect references have the target taken out (effect-only picture, cropped to the effect), and blood pacts
put the effect over the avatar's own pose.

**icon-style-7 (2026-12-08, pilot of the reference run).** The pilot from XI references kept people: a silhouette
behind light magic (Cure, Raise, Banish, Benediction) and a wielder behind weapon skills. STYLE's "the subject"
reads as a person being painted, and the weapon-skill line's "mid-strike" asks for someone striking. STYLE now says
"it fills ... as one bold clear shape" and the line says "a lone {weapon} floating on a diagonal". A test on the
eight worst actions at fixed seeds: people in nearly every candidate before, 1 of 32 after.

**icon-style-6 (2026-12-08, the user's review of the first run).** The user rejected the whole first set: a
one-eyed dark blob in many icons, too many subjects inside glass bubbles and rings, and no Vana'diel in them: they
did not reference the jobs or how XI draws its summons, puppets, wyverns and spells. Every icon now starts from an
XI reference picture (img2img, `tools/icongen/xiref.py`): a render of XI's own model from the user's DATs (Noesis
export, Blender render) for pets and avatars, XI's own item icon for objects (weapons, dice, instruments, ninja
tools), or a composed element layout for magic with no object. Denoise 0.75 for renders and items, 0.88 for layouts
(a test at 0.6 / 0.75 / 0.88 kept XI's Carbuncle and die at 0.75 and lost them at 0.88). Motifs are rewritten
from the references in XI's terms. STYLE drops "glowing softly around it" (it drew bubbles); the Trust line drops
its ring and the Dark cue its rimmed void for the same reason. The reference pictures are Square Enix's art: they
stay on the user's drive (`J:\AITools\icon-gen\xiref`, `J:\AITools\xiviewer`) and are never committed.

**icon-style-5 (2026-12-08, after the era review; taken by the run's session while the user was away).** Four
art-direction reviews of the 1,302 era picks rerolled 399 (31 %), and the accessibility audit had 3 BLOCKING
findings. Two causes ran through most of it. (1) With the motif last, "one single subject ... a bright glowing core"
was drawn first as a generic subject: a dark blob or hooded head with one glowing eye, the motif's object a thin
prop beside it (job abilities, traits, commands, axe skills; heads inside the ring on spells). (2) Possessive person
nouns ("a soldier's war axe", "a knight's great sword") paint the person. The motif now leads the prompt, STYLE
says "it floats alone" and drops the glowing core, and §9 rule 11 bans possessive person nouns. An A/B test on
eight actions at fixed seeds (`J:\AITools\icon-gen\cache\tmp\ab\ab2.png`) removed the blob and the people in
all eight. The Trust line drops "Companion pact" (it drew the companion). The Dark cue drops the crescent: every
Dark Magic pick had become the same crescent (accessibility BLOCKING 2). Picks accepted at icon-style-4 are kept.

**icon-style-4 (2026-12-08, art-director pilot review).** The icon-style-3 pilot still came back framed: about
nine in ten candidates had a tile ring 2–13 % inside the edge. The words that describe a canvas ("square", "four
edges", "corners", "backdrop") and the badge words in CATEGORY ("emblem", "heraldic", "parchment") are gone;
"floating in mid-air" replaces the ground, campfires and seas the pilot drew under elemental forms and creatures.
The finish now crops a detected tile (§2, step 1b). The weapon-skill line is unchanged: that category was the
pilot's best.

**icon-style-3 (2026-12-08, after the pilot, by the run's session; for the art director to confirm).** With CFG 1.0
the negations in STYLE drew what they named: "no frame / no border / no rounded corners" gave framed rounded tiles,
"no musical notes" put notes in, "light from the upper left" put a sun in the top-left corner, "no human face" gave
human silhouettes behind hands, and "icon" read as an app tile. STYLE and the CATEGORY lines now say only what to
draw. What to avoid is left to the checks (text detector, corners, coverage) and the review.

| Category | CATEGORY line |
| --- | --- |
| spell | Magic spell art. Background: {bg_words} radial gradient. |
| spell, non-elemental | Magic spell art, silver-white glow. Background: dark pewter grey radial gradient. |
| ja | Combat ability art. Background: deep burnt amber radial gradient. |
| pet | Creature command art featuring {pet_subject}, shown in side profile or by its attacking part. Background: dark moss olive radial gradient. |
| ws | Weapon technique art: a lone {weapon} floating on a diagonal, trailed by a large {motion_pattern} of bright white-gold light joined to the weapon, with tall shafts of golden light rising behind it and amber sparks drifting around them. Background: smoked steel radial gradient with a warm ember tint. |
| cmd | Simple utility art, one plain symbolic object. Background: dark slate blue radial gradient. |
| mount | Mount art: the head and neck of {mount_subject} in side profile. Background: dark slate blue radial gradient. |
| trust | Keepsake art. Background: deep teal radial gradient. |
| trait | Passive trait art, one still symbolic object at rest, calm, muted colours. Background: muted dark taupe brown radial gradient. |

```
ELEMENT = "Accent: {accent_words} glow and rim light, {cue_phrase}."      (elemental actions)
ELEMENT = "Accent: {accent_words} glow and rim light."                    (others, and weapon skills: the cue is the arc)
ELEMENT = "Accent: {accent_words} glow and rim light, a small touch of {cue_phrase}."   (non-damage spells, D7)
{ws_arc}  = ws_arc.<n> in §11 (n = the skill's element, §3); no property: ws_arc.none
MOTIF   = the action's line from actions.csv, with its intensity word (§8) in front of the effect.
```

Example (a healing spell, tier 3 of 6): "Two cupped hands releasing a strong glowing mote of healing light." +
STYLE + "Magic spell art. Background: muted dusky gold radial gradient." + "Accent: warm ivory white glow
and rim light, a small touch of thin straight rays from one bright point and a four-point star glint."

---

## 11. Machine-readable values

```yaml
icon_style:
  version: icon-style-8
  canvas: {size: 128, generate: 768, trim_pct: 1.5, resample: lanczos}
  finish:
    sharpen: {radius: 0.6, percent: 40, threshold: 2}
    vignette: {inner: 0.55, corner_gain: 0.72}
    gloss: {rows: [1, 51], start_alpha: 0.10, end_alpha: 0.0, falloff: smoothstep}
    inner_shadow:
      bottom: {rows: [118, 126], max_alpha: 0.22}
      right: {cols: [121, 126], max_alpha: 0.10}
    inner_highlight: {width: 1, colour: "#FFFFFF", alpha: 0.18, sides: [top, left]}
    keyline: {width: 1, colour: "#0B0D12", alpha: 0.85}
    jpg: {quality: 90, subsampling: 0, progressive: false, optimize: true, exif: false}
    size_kb: {target: [6, 14], flag_above: 16}
    detile: {band: [0.02, 0.16], edge_ratio: 3.0, min_sides: 3, inset_tol: 0.02, pad: 0.01, max_subject_bbox: 0.90}   # step 1b
  gradient: {centre: [64, 58], corner_factor: 0.33}
  elements:
    0: {name: fire,    accent: "#F26140", bg: "#66291B", corner: "#220E09", accent_words: orange-red,        bg_words: deep ember red-brown,  cue: "three to five wavy flame tongues with ragged pointed tops rising from one base, with rising embers"}
    1: {name: ice,     accent: "#73C7FA", bg: "#305469", corner: "#101C23", accent_words: pale icy cyan,     bg_words: deep cold steel-blue,  cue: "a cluster of thick wedge-shaped ice crystals with flat facets and straight edges"}
    2: {name: wind,    accent: "#73E080", bg: "#305E36", corner: "#101F12", accent_words: bright jade green, bg_words: deep forest green,     cue: "open curling wind ribbons with tapering ends swirling around"}
    3: {name: earth,   accent: "#D1A859", bg: "#553A24", corner: "#1C130C", accent_words: golden ochre,      bg_words: dark umber brown,      cue: "heavy blocky rock chunks with glowing cracks and dust"}
    4: {name: thunder, accent: "#C780FA", bg: "#543669", corner: "#1C1223", accent_words: electric violet,   bg_words: deep violet-indigo,    cue: "one continuous jagged lightning bolt with sharp corners, a white core and thin branches"}
    5: {name: water,   accent: "#4D8CFA", bg: "#203B69", corner: "#0B1423", accent_words: vivid azure blue,  bg_words: deep ocean blue,       cue: "a smooth round water droplet or cresting wave with round bubbles"}
    6: {name: light,   accent: "#FAF2BF", bg: "#6E6648", corner: "#242218", accent_words: warm ivory white,  bg_words: muted dusky gold,      cue: "thin straight rays from one bright point and a four-point star glint"}
    7: {name: dark,    accent: "#8C59B3", bg: "#3B254B", corner: "#130C19", accent_words: dusky purple,      bg_words: near-black plum,       cue: "soft billowing violet smoke tendrils"}
    none: {name: non-elemental, accent: "#D8DCE6", bg: "#45474E", corner: "#17171A", accent_words: silver-white, bg_words: dark pewter grey}
  collapse_pairs:   # from palette-cvd.md (CIEDE2000 < 10); cue rank must beat each partner
    - [0, 5]
    - [1, 2]
    - [1, 3]
    - [3, 4]
    - [0, 4]
    - [4, 5]
    - [2, 3]
    - [1, 4]
    - [2, 6]
    - [0, 3]
    - [3, 5]
  shape_pairs: [[1, 6], [4, 7]]   # close in shape only; side by side on review grids
  categories:
    ja:    {glyph: "#EBB859", bg: "#6B4614", corner: "#231707", bg_words: deep burnt amber, accent: "#EBB859"}
    pet:   {glyph: "#99D999", bg: "#44522A", corner: "#161B0E", bg_words: dark moss olive, accent: "#99D999"}
    ws:    {glyph: "#F2804D", bg: "#4A3A34", corner: "#181311", bg_words: smoked steel with a warm ember tint, accent: skillchain, accent_informative: true, arc_min_share: 0.25, arc_cue: true}
    cmd:   {glyph: "#B3B3BF", bg: "#2F3E5A", corner: "#10141E", bg_words: dark slate blue, accent: "#B3B3BF"}
    trust: {bg: "#1F5450", corner: "#0A1C1A", bg_words: deep teal, accent: "#7FE0D8"}
    trait: {bg: "#4E4636", corner: "#1A1712", bg_words: muted dark taupe brown, accent: "#C8B88A", max_saturation: 0.35}
  category_pairs: [[ja, pet], [none, trust], [ws, cmd]]   # side by side on review grids
  ws_skillchain_element: {Liquefaction: 0, Induration: 1, Detonation: 2, Scission: 3, Impaction: 4,
    Reverberation: 5, Transfixion: 6, Compression: 7, Fusion: 0, Fragmentation: 2, Distortion: 5,
    Gravitation: 3, Light: 6, Darkness: 7, none: "#F2804D"}
  ws_arc:   # D3: the weapon skill's motion arc in its element's cue form
    0: "flame-edged fire with ragged tongues along its edge"
    1: "a trail of thick wedge-shaped ice crystals"
    2: "an open curling wind ribbon with tapering ends"
    3: "a trail of heavy blocky rock chunks"
    4: "one continuous jagged lightning line with sharp corners"
    5: "a cresting water wave with round bubbles"
    6: "light fringed with thin straight rays and a four-point star glint"
    7: "trailing soft billowing smoke"
    none: "a plain bright ember streak"
  cue_share: {damage_spell: subject, ws_arc_min: 0.25, non_damage_spell: [0.10, 0.15], other_min: 0.10}
  ws_motion_patterns: [single slash arc, double arc, cross slash, multi-strike lines, full spin ring,
    straight thrust beam, spiral drill thrust, overhead smash, rising arc, descending leap strike,
    charged weapon, projectile volley, impact shockwave, piercing shot through a ring]
  thresholds:
    at_px: 40
    sizes: {gate: 40, floor: 31, report: [31, 23]}
    subject_class: {rule: least_outer_ring, ring_px: 4, tie: centroid, log: true}
    contrast: {hard: 3.0, target: 4.5, score_zero: 3.0, score_one: 7.0, formula: wcag_lighter_darker, floor_hard: 3.0}
    edge_contrast: {inside_px: 1, outside_px: 1, percentile: 10, target: 3.0, hard: null}
    coverage: {hard: [0.25, 0.65], target: [0.35, 0.55], ga: [0.45, 0.65]}
    components: {min_px: 3, hard_max: 5, target_max: 3}
    dominance: {hard: 0.50, target: 0.70}
    overlays: [{name: recast, colour: "#000000", alpha: 0.60}, {name: cant_use, colour: "#141414", alpha: 0.66},
      {name: inactive, colour: "#000000", alpha: 0.50}, {name: short, colour: "#1F0000", alpha: 0.55}]
    overlay_contrast: {hard: 1.4, target: 1.8, trait_inactive_hard: null}   # D8: traits are not dimmed
    overlay_skip: {inactive: [trait]}
    overlay_report: [{name: short_then_recast, stack: [short, recast]}, {name: state_delta_e, between: [cant_use, short]}]   # D8: one dim at a time; reported only
    text_detect: {hard: 0.60, target: 0.40}
    cue_rank: {hard: 2, target: 1, image_px: 40, greyscale: true, beat_collapse_partners: true, report_px: 31}
    core: {top_fraction: 0.02, hard: 0.45, target: 0.60}
    dark_rim: {element: 7, ring_px: 2, percentile: 95, hard: 0.184, target: 0.25}
    category_zero_shot: {report: true}
    bg_centre_y: [0.02, 0.14]
    bg_hue_tolerance_deg: 25
    bg_sat_tolerance: 0.12
    centroid: {x: [-0.08, 0.08], y: [-0.10, 0.05]}
    bbox_longest: [0.60, 0.80]
    edge_ring: {px: 4, bright_y: 0.35, max_share: 0.15}
    ja_form_aspect_min: 1.3   # the "-ja" spell form, not job abilities
    corners:   # D5: corner text outlined by XI:HQ, so zones are 32 x 32
      measure: p95_y
      zones:
        top_left:     {size: [32, 32], max_y: 0.10, max_mask_share: 0.15, calm: [all]}
        bottom_left:  {size: [32, 32], max_y: 0.10, max_mask_share: 0.15, calm: [ma, trust], report_max_y: 0.06}
        top_right:    {size: [32, 32], max_y: 0.10, max_mask_share: 0.15, calm: [pet]}
        bottom_right: {size: [32, 32], max_y: 0.10, max_mask_share: 0.15, calm: [tiered, trait, cmd]}
    neighbours: {groups: [family, job_ja, weapon_ws, job_skill, job_pet, trust, general],
      measure: siglip_cosine_grey_40, flag_at: 0.92}
  tiers:
    ladder: [faint, steady, strong, bright, radiant, overwhelming]
    by_count: {2: [steady, radiant], 3: [faint, strong, radiant], 4: [faint, strong, radiant, overwhelming],
      5: [faint, steady, strong, radiant, overwhelming], 6: [faint, steady, strong, bright, radiant, overwhelming]}
    seed: family
    min_step: {core_y: 0.03, coverage: 0.03}
    mark: {drawn_by: xihq, default: on, min_family: 2, corner: bottom_right}   # D2
  decisions: {D1: dusky_gold, D2: tier_mark_on, D3: arc_cue_25, D4: weapon_or_emblem, D5: corner_text_outline,
    D6: dark_rim_tested, D7: disjoint_small_cue, D8: all_ui_changes, taken: "2026-12-08", by: recommendation}
  prompt:
    forbidden_words: ["Final Fantasy", "FFXI", "FFXIV", "FF", "XI", "XIV", "Square Enix", "Vana'diel", "Eorzea"]
    forbid_action_names: true
    forbid_proper_nouns: true
    forbid_patterns: ["#[0-9A-Fa-f]{3,8}", "[0-9]", "\\b[IVX]{1,4}\\b", "[\"“”]"]
```

---

## 12. Decisions

Plan decisions already made by the user and not reopened: D1 of the plan (R2), in-era first over two nights,
traits included, icons in the main zip, morning-only art reviews. The style questions below were open in draft 2
(options and both reviews' views: draft 2 and `reviews/style-guide-signoff.md`); each was answered with its
recommendation so the run could go ahead overnight.

- **D1. Light-element spell background** (UX, a11y): muted dusky gold `#6E6648` (recommendation, taken 2026-12-08 while the user was away; theirs to reverse).
- **D2. Telling tiers apart** (UX U1/U7/U9/T1, a11y 4): XI:HQ draws a tier mark, on by default, for every family of 2+ tiers (recommendation, taken 2026-12-08 while the user was away; theirs to reverse).
- **D3. Weapon skills** (UX U5/T3, a11y 12): the motion arc takes the element's shape and ≥ 25 % of the icon; one accent per skill (recommendation, taken 2026-12-08 while the user was away; theirs to reverse).
- **D4. Trust subjects** (UX, a11y): signature weapon or emblem on a pact ring, silhouettes kept distinct (recommendation, taken 2026-12-08 while the user was away; theirs to reverse).
- **D5. Corner text legibility** (UX U11/T4, a11y 5): XI:HQ draws an outline or small plate behind corner text; calm zones back to 32 × 32 at 95th-percentile Y ≤ 0.10 (recommendation, taken 2026-12-08 while the user was away; theirs to reverse).
- **D6. Dark accent** (a11y 8): keep `#8C59B3`, require and test a light rim, Y ≥ 0.184 (recommendation, taken 2026-12-08 while the user was away; theirs to reverse).
- **D7. Shape vocabulary on shared bars** (a11y 13, UX T5/U3): separate subjects per category; element shape kept small (10–15 %) on non-damage spells (recommendation, taken 2026-12-08 while the user was away; theirs to reverse).
- **D8. UI changes the art is tuned for** (a11y 9/10/15, UX U8/U10/U15/U16/T2): all of them, before ship (recommendation, taken 2026-12-08 while the user was away; theirs to reverse).

Reversing one: D1, D4, D6, D7 change prompts and checks only and can re-roll the affected rows; D2, D3, D5, D8
change what the art was tuned for, so reversing one means reviewing the affected categories again (D3: every
weapon skill; D5: corners of every icon; D2: tier families).

### What XI:HQ's code must do for these to hold (integration session, not tonight)

| For | Change |
| --- | --- |
| D2 | draw a small tier numeral bottom-right on every action of a 2+ tier family (spells, songs, ninjutsu), on by default with a setting to turn it off; outlined like the other corner text; placed so the skillchain/burst label band does not hide it |
| D5 | draw every corner label on a slot (keybind, MP cost, Ready charges, item count, tier mark) with a full outline or a small dark plate |
| D8 | one dim at a time (during recast, no short-of-MP tint); traits not dimmed as inactive in Actions & Traits; a non-colour cue for short of MP/TP on the MP/TP text; hover by an outline, not a white fill; monster moves in the target cast bar keep the glyph (no id lookup into player weapon skills); a setting to show glyphs (with initials) instead of default icons, and docs saying what a glyph means once defaults ship |
