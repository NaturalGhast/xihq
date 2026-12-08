# Default action icons: plan and runbook

Status: **plan only, for review.** Nothing has been generated, downloaded or installed. The run happens after
the beta is published, when you say so.

The goal: one painted icon for every spell, job ability, pet command, weapon skill, general action and mount,
made overnight on this PC with the local tools in `J:\AITools`, shipped with XI:HQ as the default picture in
Actions & Traits, on the hotbars and in tooltips. XIV's action icons are the style reference. No XIV file is
copied, committed or shipped, and a similarity check rejects anything that comes out too close to one.

Contents:

1. [What XI:HQ does now, and how defaults fit](#1-what-xihq-does-now-and-how-defaults-fit)
2. [The actions](#2-the-actions)
3. [Tools](#3-tools)
4. [One style for all of them](#4-one-style-for-all-of-them)
5. [XIV as reference without copying it](#5-xiv-as-reference-without-copying-it)
6. [The overnight pipeline](#6-the-overnight-pipeline)
7. [Art direction and UI governance](#7-art-direction-and-ui-governance)
8. [Runbook](#8-runbook)
9. [Decisions for you](#9-decisions-for-you)
10. [Downloads to approve](#10-downloads-to-approve)

---

## 1. What XI:HQ does now, and how defaults fit

### Today

- `addon/xihq/modules/ui/icons.lua` keeps a player's own picture per action. The key is `kind:id`
  (`icons.key`), stored as a path under `Ashita\config\addons\xihq\icons\` in `S.action_icons['ma:1']`;
  a macro keeps its own in `macro.icon`. Items are excluded (they have the game's item icons).
- Pictures are PNG, JPG or BMP, read through `lib/wfs` and Direct3D's loader (`gfx.fromMemory`), scaled to
  at most 128 × 128 (`M.DIM`), cached per path, retried after `icons.forget()`.
- `W.actionGlyph` (`modules/ui/widgets.lua:381`) draws the action everywhere (hotbar slots, Actions & Traits
  rows and tiles, tooltips, drag ghost): the player's picture if `icons.texture(a)` returns one, inset 4 %,
  else the round glyph, a disc in the element's colour (spells, `W.ELEMENT`) or the kind's (`KIND`) with the
  name's initials.
- The abilities-window session (commit `b9a3316`, "Actions: categories with lists under them, Show
  inactive; your own action icons") added `modules/ui/actcats.lua` (Magic by skill, Weapon Skills by weapon,
  Job Abilities and Pet Commands by job, Traits, Mounts, General, Macros), "Show inactive", the Icon window
  (`windows/iconpick.lua`) with Import image..., and Set icon / Reset icon on right-click in Actions and on
  hotbars. Traits are listed but can't take a picture (`a.kind ~= 'trait'`).

The kinds and their ids, as `icons.key` writes them:

| Kind | Key | id is | Source in the client |
| --- | --- | --- | --- |
| Spell | `ma:<id>` | spell id (= server `spell_list.spellid`) | `GetSpellById(1..0x400)` |
| Job ability | `ja:<id>` | server `abilities.abilityId` (its resource sits at id + 0x200, see `actiontip.lua`) | `GetAbilityById(0x200..0x600)`, Type not 3/4 |
| Pet command | `pet:<id>` | same as job ability; Type 2, 6 or 10 | same |
| Weapon skill | `ws:<id>` | weapon skill id (= `weapon_skills.yaml` id) | `GetAbilityById(1..0x1FF)`, Type 3 |
| Trait | `trait:<id>` | ability resource id (= `traits.yaml` id + 1536) | Type 4 |
| General action | `cmd:<1..10>` | index in `game.GENERAL` | XI:HQ's own list |
| Mount | `cmd:<1000 + key item id>` | key item id + 1000 | `actcats.mounts()` |
| Macro | `macro:<id>` | the player's own | none: keeps the glyph |

### How shipped defaults fit

**Files.** A new folder in the add-on, beside the code:

```
addon\xihq\icons\
    index.lua          -- key -> file, made by the pipeline (several keys may share a file)
    manifest.json      -- per file: sha256, the prompt, model, seed, date (provenance; also what packaging checks)
    ma\0001.jpg ...    -- one folder per kind, file named by id, zero-padded
    ja\0528.jpg  pet\  ws\  cmd\  trait\
```

`index.lua` lets duplicates share one picture: the client has a few actions under the same name with two
ids, and XI:HQ already folds those by name. Files are lowercase ASCII so nothing depends on a case-insensitive
file system (Linux, Wine).

**Lookup order** in `icons.texture(a)`:

1. the player's own picture (`S.action_icons[key]` or `macro.icon`), if its file loads;
2. the shipped default (`addons\xihq\icons\` via `index.lua`), if **Default icons** is on;
3. the glyph.

"Reset icon" then means "back to the default", which is what a player expects; the menu says
**Reset icon** as now. A new **Default icons** toggle (System or the Actions window's gear) turns step 2 off
for anyone who prefers the glyphs. Traits get their default too (shown in the list; still not settable). The
Icon window can show the defaults as a read-only **Default icons** folder at the top, so any default can be put
on any action or macro (it stores a path like `:default/ma/0001.jpg`, which `icons.full` resolves to the
add-on folder). That's optional; the first two changes are the core.

**Size and format.** 128 × 128, matching `icons.DIM`; the hotbar draws them at 40 px at 1080p (`theme.s`
scales that to about 80 px at 4K), tiles at 46 px, tooltips at 40–48 px. Opaque **JPG at quality 90**: the
icons are full-bleed squares (no transparency needed; the slot frame is drawn by the theme), and Direct3D's
loader reads JPG under Wine too. Expected 7–10 KB each. PNG would be 25–35 KB each.

| Set | Count | JPG q90 | PNG |
| --- | --- | --- | --- |
| In-era actions (see §2) | ~1,120 | ~10 MB | ~34 MB |
| Everything the client lists, traits included | ~1,820 | ~16 MB | ~55 MB |

**In the release zip.** `tools/package.ps1` / `package.sh` only allow `.lua .ps1 .sh .md .txt` and fail on
anything else. They'd allow `xihq/icons/**/*.jpg` and `xihq/icons/manifest.json` **only** when every JPG's
sha256 is in the manifest (so nothing else can ride along: no screenshot, no XIV file), plus the existing
screenshot and `xiv/` name checks. Packages are made with `git archive`, so the icons must be committed for that
to work; see decision D4 for the alternative.

Code work for this (a later session, not the overnight job): `icons.lua` lookup and index, the toggle,
`actcats` traits drawing the default, packaging allow-rule and hash check (both scripts), `docs/icons.md`,
tests in `tests/ui_spec.lua`.

---

## 2. The actions

### Where the list comes from

Both sources, joined:

- **The client, through XI:HQ** (authoritative for keys, names and descriptions). `actcats.everything()`
  already reads every spell, ability, weapon skill and trait from Ashita's resource manager, with type, skill,
  element, jobs, MP/TP, targets and description. A small new command, `/xihq export actions`, writes that plus
  `game.GENERAL` and `actcats.mounts()` to `Ashita\config\addons\xihq\actions.json`, each with its exact
  `icons.key`. You run it once, by hand, in game (no session drives the game).
- **The server's data** in `D:\XIForeverOffline\server` (for era, job and level, and as a fallback if the
  export isn't there yet): `sql/spell_list.sql` (job levels, element, skill, `content_tag`),
  `sql/abilities.sql` (job, level, `content_tag`), `data/weapon_skills.yaml` (weapon, jobs, skillchain),
  `data/traits.yaml`, plus XI:HQ's own `lib/wsprops.lua` (skillchain properties, used for weapon-skill
  colour). The same files the repo's `tools/gen_*.py` generators already read.

A prep script, `tools/icongen/build_actions.py`, joins them by key into `actions.csv`:
`key, name, kind, category (skill / weapon / job), element, jobs, level, era, description, motif` (the last
column is written in prep, see §4).

### Counts (from the server's data, 2026-12-08)

The server enables the base game, Rise of the Zilart, Chains of Promathia and Treasures of Aht Urhgan
(`ENABLE_COP/ROTZ/TOAU = 1`; WotG, Abyssea, SoA, RoV off).

| Kind | All player-usable | In era (base, RotZ, CoP, ToAU) | Notes |
| --- | --- | --- | --- |
| Spells | 836 | 582 | in era: Blue 107, Enhancing 83, Songs 78, Elemental 76, Ninjutsu 28, Enfeebling 24, Healing 22, Summoning 18, Dark 17, Divine 7, Trust 122 |
| Job abilities and pet commands | 600 | 354 | in era includes 129 BST (mostly Ready/jug-pet moves) and 85 SMN (mostly Blood Pacts) |
| Weapon skills | 226 | ~150 (estimate; the YAML has no era tag) | 14 weapon types, 12–23 each |
| General actions | 10 | 10 | `game.GENERAL` |
| Mounts | ~25 | ~25 | Chocobo plus mount key items |
| **Hotbar total** | **~1,700** | **~1,120** | |
| Traits (optional) | 125 | ~90 | not on hotbars; listed in Actions & Traits |

Names fold a little (XI:HQ shows one entry per name), so the unique count is a few percent lower. The export
gives the exact figure; the pipeline's work list is that file.

In-era spell elements: Light 231 (most healing and enhancing), Wind 53, Dark 48, Fire 42, Earth 41, Water 39,
Thunder 39, Ice 38, none 51.

---

## 3. Tools

### What's in `J:\AITools` (RTX 5090, 32 GB; J: has 309 GB free)

ComfyUI portable at `J:\AITools\ComfyUI\ComfyUI_windows_portable` (ComfyUI-Manager, two Hunyuan3D wrappers,
seamless tiling; separate ComfyUI installs for TRELLIS and Hi3DGen). Models relevant to 2D:

| Model | Licence (per the research notes) | Use here |
| --- | --- | --- |
| Qwen-Image fp8 + Qwen-Image-Lightning 8-step V2.0 LoRA | Apache 2.0 | **primary generator** |
| Qwen-Image-Edit fp8 + Lightning 8-step | Apache 2.0 | re-rolls by edit ("same icon, less clutter") |
| HiDream-I1 dev fp8 | MIT | alternate in the pilot |
| FLUX.1 schnell fp8 | Apache 2.0 | fallback |
| FLUX.1 dev fp8, Flux Redux dev | non-commercial | **never for shipped output** |
| krea2_turbo fp8 | Krea community licence, unverified | not used |
| `sigclip_vision_patch14_384` | Apache 2.0 | vision half only; scoring needs the text half too |

`ASSET-GEN-RESEARCH-2026-07-18.md` and `research\2026-07-18-2d-art.md` already settled the licence rules:
Qwen-Image (original and -Edit, -2512) is Apache 2.0, **Qwen-Image-2.1 is non-commercial, so don't upgrade**;
FLUX.1 dev is banned; BRIA RMBG is on the blocklist. The 2D notes say icon-set consistency usually comes from a
LoRA, and that Civitai icon LoRAs are mostly SDXL with mixed licences. There's no earlier icon work on disk;
`tools\contact_sheet.py` (3D review sheets) is the nearest relative.

Speed, from this ComfyUI's own logs (`user\comfyui_8188*.log`): Qwen-Image with the Lightning LoRA runs 8 steps
at ~1 s/step, **~9.3 s per image** at about 1 MP; full-step runs took ~40–50 s. A cold first load took
4–7 minutes.

### Approaches

| | Needs | Consistency | Risk | Verdict |
| --- | --- | --- | --- | --- |
| A. Text-to-image, fixed style prompt | Qwen-Image + Lightning (installed) | good within a category; drifts across 1,800 | low | **base** |
| B. A + our own style LoRA | ai-toolkit, Qwen-Image bf16 base (~40 GB), 1–2 h training on 30–40 icons picked from the pilot | best | needs a download and an evening | **if the pilot drifts** |
| C. Reference images (XIV icons) as conditioning: Qwen-Image-Edit, Redux, IP-Adapter | XIV pixels fed in | high, toward XIV | outputs derived from XIV art; Redux dev non-commercial; no mature IP-Adapter for Qwen | **rejected** |
| D. SDXL + a Civitai icon LoRA | SDXL base + LoRA | good | per-uploader licences, lower quality, more downloads | rejected |
| Upscaling | | | | **not needed**: generate at 768–1024, shrink to 128 |
| Background removal | | | | **not needed**: full-bleed squares; if ever wanted, BiRefNet (MIT), never BRIA RMBG |

**Pick: A, with a pilot that decides whether B is needed.** Qwen-Image is installed, licence-clean,
follows long prompts best of what's here, and is fast with the Lightning LoRA. Consistency comes from three
things that don't depend on the model: a fixed style block in every prompt, per-category background and colour
rules (§4), and a frame and finish applied in code after generation (so every border is identical). If the
pilot shows drift between categories anyway, the 30–40 icons you like best become the training set for a style
LoRA (B), which keeps everything ours: no XIV image is ever trained on.

---

## 4. One style for all of them

### Style notes (what "XIV-like" means here, in words)

Written from looking at the game, not from its files:

- One subject, centred, filling 60–75 % of the square; nothing touching the edges except light and effects.
- Painterly but clean: soft gradients, crisp edges on the subject, strong rim light, a bright core.
- High value contrast between subject and background, so the shape reads in silhouette.
- Background: a smooth radial gradient in the category's colour, darker toward the corners, with a soft
  vignette. No scenery, no ground, no horizon.
- Slight top-left light; a faint glassy highlight across the top third.
- No text, letters, numbers, UI frames, borders or watermarks inside the art.
- Hands, weapons, symbols, creatures and elemental forms over faces and full figures (faces are mush at 40 px).

### Frame and finish (applied in code, identical on every icon)

1. Crop the generation to its centre square, Lanczos to 128 × 128.
2. 1 px dark keyline (`#0B0D12`, 85 %), 1 px inner highlight on top and left (white, 18 %), a soft inner
   shadow at the bottom.
3. Gloss: a white gradient over the top 40 %, 0 % → 10 %.
4. Mild unsharp mask (radius 0.6, 40 %) after the resize so 40 px stays crisp.
5. JPG quality 90, 4:4:4 chroma (no colour bleed on thin edges).

The rounded corners and the slot border come from XI:HQ's theme in game (`theme.slot`, XIV look or drawn look),
so the art is square and the frame doesn't double up.

### Colours

Background colour by category; an accent (rim light, sparks, glow) by element. The values are XI:HQ's own
glyph colours (`W.ELEMENT`, `KIND` in `widgets.lua`), so defaults and glyphs agree.

| Element (id) | Accent | Kind | Background |
| --- | --- | --- | --- |
| Fire (0) | `#F26140` | Spells | deep version of the element colour; non-elemental: slate `#3A4254` |
| Ice (1) | `#73C7FA` | Job abilities | warm amber `#EBB859` → `#5A3A12` |
| Wind (2) | `#73E080` | Pet commands | moss green `#99D999` → `#1F3A22` |
| Earth (3) | `#D1A859` | Weapon skills | steel and ember `#F2804D` → `#3A1A10` |
| Thunder (4) | `#C780FA` | General, mounts | slate blue `#B3B3BF` → `#22283A` |
| Water (5) | `#4D8CFA` | Trust | teal `#3FB8B0` → `#10302E` |
| Light (6) | `#FAF2BF` | Traits | parchment `#C8B88A` → `#2E281A`, desaturated (passive) |
| Dark (7) | `#8C59B3` | | |

Weapon skills take their accent from their first skillchain property's element (`lib/wsprops.lua`:
Liquefaction fire, Induration ice, Detonation wind, Scission earth, Impaction thunder, Reverberation water,
Transfixion light, Compression dark; Fusion, Fragmentation, Distortion, Gravitation, Light and Darkness use
their pair's first).

### Readable at 40 px and 128 px

Checked automatically on every candidate (§6) and by eye on the contact sheet, which shows both sizes:

- At 40 px, the subject's mask (Otsu threshold on luminance) covers 25–65 % of the square.
- Subject/background contrast ratio ≥ 3:1 at 40 px (WCAG SC 1.4.11; see §7c).
- Fewer than ~6 separate blobs at 40 px (clutter check).
- Spell tiers that share a motif (Cure, Cure II, ... Cure VI) get the same motif with escalating intensity,
  more particles and a brighter core, plus one rule: tier marks are never drawn in the art (XI:HQ can overlay
  a small tier numeral later if you want).

### Prompts

Every prompt is `STYLE + CATEGORY + MOTIF + ELEMENT`, with no action name, no game name, no "Final Fantasy" or
"XIV" (those would pull the model toward memorised art, and many names are shared with XIV).

```
STYLE   = "Square fantasy MMO action icon, painterly digital painting, single centred subject filling most of
           the frame, strong rim light, bright glowing core, high contrast, smooth radial gradient background,
           soft vignette, clean silhouette readable at small size, no text, no letters, no border, no frame,
           no watermark."
CATEGORY (examples):
  spell        "Magic spell icon. Background: deep {element_bg} radial gradient."
  ja           "Combat ability icon. Background: warm amber radial gradient."
  pet          "Pet command icon featuring {pet_subject}. Background: moss green radial gradient."
  ws           "Weapon technique icon: a {weapon} mid-strike with a sweeping motion arc. Background: dark steel
                and ember radial gradient."
  cmd          "Simple utility icon, symbolic. Background: slate blue radial gradient."
  trait        "Passive emblem icon, heraldic, calm. Background: muted parchment radial gradient."
ELEMENT  = "Accent colour {accent_name} ({hex}): {element_flavour}."
           element_flavour e.g. fire "flickering flames and embers", ice "frost crystals and cold mist",
           light "warm holy light and soft feathers", dark "violet smoke and shadow tendrils".
MOTIF    = the per-action line from actions.csv, e.g.
           Cure        "two cupped hands releasing a soft glowing green-white mote of healing light"
           Provoke     "a clenched gauntlet fist with a red shockwave ring around it"
           Fast Blade  "a straight sword blade slicing twice in quick bright arcs"
```

**Motifs are written before the night, not at run time.** A prep session drafts one line per action from its
name and description (≈1,800 lines, an hour or two of model time), grouped so tiers share a motif, and you
skim `actions.csv` before the pilot. Spells of one family (Cure I–VI, Fire I–V, the -ga and -ja forms) share a
motif with an intensity word (`faint`, `strong`, `radiant`, `overwhelming`; `-ga` adds "in a wide ring",
`-ja` "in a towering burst").

### Seeds

`seed = crc32(f"{key}|{style_version}|{round}") & 0x7FFFFFFF`; candidates are the batch (4 latents from one
seed, batch index = candidate number), so any icon is regenerated exactly from `key`, `style_version`, `round`
and its index. A re-roll bumps `round`. `style_version` changes only when the style block changes, and goes in
the manifest.

---

## 5. XIV as reference without copying it

What must never happen: an XIV file in the repo or zip, XIV pixels feeding the generator, or a generated icon
that is a recognisable copy of an XIV icon.

### Options

| Option | How XIV guides the style | Copy risk | Effort |
| --- | --- | --- | --- |
| **R1. Written notes only** | §4's style notes and colour rules, written from looking at the game | lowest | done in this plan |
| **R2. Notes + a local reference set for checking only** | as R1; XIV icons are extracted from your own install to `J:\AITools\icon-gen\xivref\` (outside the repo), used only by the similarity check and shown beside flagged candidates on the review page | lowest, and measured | a new `--icons` mode in `tools/xivimport` (it already reads `ui/icon/*.tex` for the map and weather icons) |
| R3. XIV icons as conditioning (edit / Redux / IP-Adapter / LoRA trained on them) | the model sees XIV art | high: output is derived from XIV art | rejected |

**Recommendation: R2.** The style is steered by words and our own colour rules, never by XIV pixels, and the
check proves the outputs aren't near-copies. The reference set never leaves your PC, never enters the repo (it
lives under `J:\AITools`), and the review page that shows it is local.

### The similarity check

Against XIV's action icon ranges (`ui/icon/000000`–`004999`, a few thousand files) in `xivref\`:

1. **Perceptual hash** (pHash, 64-bit, `imagehash`, BSD): both at 64 × 64 grey. Hamming distance ≤ 10 →
   **reject** (near-duplicate layout and shading).
2. **SigLIP image embedding** cosine similarity: a copy scores very high, but two fire icons will also score
   high just for being fire. So the threshold is set from data in the pilot: take each candidate's best match
   in `xivref`, and **flag** anything above the 99th percentile of that distribution and **reject** anything
   ≥ 0.95. Starting values; the pilot report prints the distribution and the closest pairs so you can move
   them.
3. Flagged candidates are shown on the review page next to their closest XIV icon; rejected ones are never
   picked and are re-rolled automatically.

Rejected or flagged icons get logged with their match; the manifest records each shipped icon's highest
similarity score, as evidence.

Trade-offs to weigh: R1 alone needs no extraction and keeps XIV pixels entirely out of the job, but can't
show that nothing came out too close. R2 adds one local extraction and a few hundred MB under `J:\AITools`,
and gives a measured answer. Both keep the shipped icons free of XIV files.

---

## 6. The overnight pipeline

### Layout

Scripts (no images) in the repo, data and outputs outside it:

```
xifui\tools\icongen\              (committed when built; never ships: not under addon\)
    build_actions.py   actions.json + server data -> actions.csv
    prompts.py         style, category, element and motif -> prompt; seed scheme
    workflow_qwen.json ComfyUI API workflow (UNETLoader qwen_image_fp8_e4m3fn, LoraLoaderModelOnly Lightning
                       8-step V2.0, CLIPLoader qwen_2.5_vl_7b_fp8_scaled type qwen_image, VAELoader qwen_image_vae,
                       ModelSamplingAuraFlow shift 3.1, EmptySD3LatentImage 768x768 batch 4, KSampler 8 steps
                       cfg 1.0 euler/simple, VAEDecode, SaveImage)
    run.py             the night's job: generate, score, pick, finish, sheet
    score.py           SigLIP alignment, readability, similarity, style consistency
    finish.py          crop, resize, frame, gloss, sharpen, JPG
    review.py          serves the contact sheet on 127.0.0.1 and records your choices
    publish.py         chosen icons -> addon\xihq\icons\ + index.lua + manifest.json

J:\AITools\icon-gen\              (never committed)
    .venv\             Python for the scripts (torch, open_clip or transformers, pillow, imagehash)
    actions.csv        the work list, with motifs
    state.sqlite       what's done: one row per (key, round, candidate) with status, seed, scores
    raw\<kind>\<id>\r<round>_c<n>.png      generations at 768
    final\<kind>\<id>.jpg                  picked and finished, 128
    review\index.html, thumbs\             the contact sheet
    xivref\                                XIV reference icons for the check (option R2)
    logs\run-YYYYMMDD-HHMM.log
```

### What `run.py` does

```
start:   set "keep awake" (SetThreadExecutionState ES_CONTINUOUS|ES_SYSTEM_REQUIRED; released on exit)
         start ComfyUI (run_nvidia_gpu.bat --port 8190 --disable-auto-launch) if 127.0.0.1:8190 doesn't answer
         warm up: one throwaway prompt so the 4-7 min cold load happens once
loop:    for each action in actions.csv not done in state.sqlite (in-era first, then by kind):
             POST /prompt with the workflow (prompt, seed, batch 4); wait on /history/<id>; fetch the 4 images
             save to raw\, write rows to state.sqlite (commit per action), log a line
         every 25 actions: print rate and ETA
         on a ComfyUI error or timeout (120 s): retry twice, then restart ComfyUI, then skip and log
score:   load SigLIP once; for each new candidate: alignment, readability at 40 px, similarity to xivref,
         distance to the style anchors (the pilot's approved icons)
pick:    per action, the best candidate that passes the hard checks (below); none pass -> "needs re-roll"
         round 2 for those, once, automatically, if time is left before 06:30
finish:  finish.py on the picks -> final\
sheet:   review\index.html
end:     release keep awake; write a summary (counts, rejects, time, disk) to the log and the sheet's header
```

It is **resumable**: every finished action is committed to `state.sqlite` before the next starts; a crash,
a reboot or Ctrl+C loses at most the batch in flight, and running `run.py` again continues. Scoring, picking,
finishing and the sheet are idempotent and can be run alone (`run.py --only score,pick,finish,sheet`).
`--stop-at 06:30` ends generation in time to score and build the sheet before you're up.

### Picking

Hard checks (a candidate failing any is never picked): pHash distance to XIV ≤ 10 or SigLIP ≥ the reject
threshold; readability at 40 px out of range (§4); text detected (SigLIP zero-shot "text, letters, writing"
vs. "no text" above 0.6).

Score for the rest:
`0.45 × alignment` (SigLIP text-image, the motif line vs. the image) `+ 0.30 × style` (cosine to the centroid
of the approved anchors) `+ 0.25 × readability` (contrast and coverage at 40 px, normalised).
Low-confidence picks (top two within 0.02, or best alignment in the bottom 5 %) are marked **check** on the
sheet.

### The contact sheet

`review.py` serves `review\index.html` on `127.0.0.1:8765` (nothing leaves the PC). Per action, one row:
name, kind, element, motif; the four candidates at 128 and at 40 px on a hotbar-coloured strip, scores under
each, the pick outlined; flags (**check**, **similar to XIV** with the reference beside it, **re-roll
failed**). Filters by kind, element, job and flag; a "40 px only" view of a whole category, to judge
consistency at hotbar size.

Your actions per row: click another candidate to pick it; **Re-roll** (optionally with a note that's appended
to the motif, e.g. "no hands, just the light"); **Edit motif**. Every click is saved at once to
`review\decisions.json`. `run.py --reroll` then generates a new round for exactly the re-roll rows, ~30 s per
action, and the sheet refreshes.

### Time and disk

At 768 × 768 the Lightning run should take about 0.56 × 9.3 s ≈ **5–6 s per image** (the pilot measures it).

| Run | Actions | Candidates | Images | Generation | Scoring etc. | Raw disk |
| --- | --- | --- | --- | --- | --- | --- |
| Pilot | 48 | 4 | 192 | ~20 min (+ cold load) | ~5 min | ~0.2 GB |
| Night 1: in era | ~1,120 | 4 | ~4,500 | **~6.8 h** | ~25 min | ~4.2 GB |
| Night 2: the rest, traits, re-rolls | ~700 | 4 | ~2,800 | ~4.3 h | ~15 min | ~2.6 GB |
| Everything in one night | ~1,820 | 3 | ~5,460 | ~8.3 h | ~30 min | ~5 GB |

Plus review thumbnails (~150 MB) and the reference set (~0.5 GB). Everything goes on J: (309 GB free). **Not
on C:** (21 GB free): the venv, pip's cache (`PIP_CACHE_DIR`), Hugging Face's cache (`HF_HOME`) and ComfyUI's
temp all point at `J:\AITools\icon-gen\`. Shipped: ~11 MB (era) or ~17 MB (everything), see §1.

### Keeping the PC up overnight

- `run.py` holds the system awake itself while it runs (no power settings changed).
- You pause Windows Update for the night (Settings > Windows Update > Pause) so it can't reboot mid-run.
- Optional: a Task Scheduler entry "at log on: `run.py --resume`" so a reboot continues. It's a standing
  change to your PC, so it's off unless you approve it; without it, a reboot just means running the same
  command in the morning.
- Close the game and anything else on the GPU; ComfyUI wants all 32 GB for Qwen-Image fp8 plus its 7B text
  encoder.

---

## 7. Art direction and UI governance

Four reviews wrap the generation (style guide, batch reviews, UI and accessibility, release check), using the role definitions in **Claude Code Game Studio**
(`I:\Clones\ClaudeCodeGameStudio`, MIT). That repo is read-only reference material: nothing is written there,
and its instructions are followed only where they fit this plan.

| Role file there | Used for |
| --- | --- |
| `.claude/agents/art-director.md` | writes the icon style guide; reviews batches |
| `.claude/skills/art-bible/references/lens-art-director.md`, `lens-ux-designer.md`, `lens-technical-artist.md` | the checklists each review applies |
| `.claude/docs/director-gates/ad-art-bible.md` | the sign-off on the style guide (APPROVE / CONCERNS / REJECT) |
| `.claude/agents/accessibility-specialist.md` | the 40 px, colour-blind and contrast audit (its findings table: WCAG criterion, severity, BLOCKING or ADVISORY, NOT ASSESSED when it couldn't look) |
| `.claude/agents/ux-designer.md`, `ui-programmer.md` | consistency with XI:HQ's other UI |
| `.claude/agents/qa-lead.md` | the final release check on the shipped set |

`technical-artist.md` adds nothing the pipeline doesn't already cover (finish and packaging are scripted),
so it's read only for its lens file.

### How they run: subagents that read the role files where they are

The icon-gen session (the one that builds the scripts, and later runs the reviews) spawns a general-purpose
subagent per review. Each subagent's prompt:

1. names the role file(s) in `I:\Clones\ClaudeCodeGameStudio\.claude\...` to read and act as;
2. gives this plan, the action list and XI:HQ's rules (no FFXIV files, terse in-game text, Linux/Wine);
3. names the exact file to write, so the role's "orchestrated run" rule lets it write a new file there
   without asking, and only there;
4. says what doesn't apply (below).

**Nothing is copied.** The alternatives, and why not:

- *Copying the agent files into `xifui\.claude\agents`*: puts studio files into a shared checkout many sessions
  work in, would need edits to drop studio-only parts, and drifts from the source when that repo updates.
- *A session started in that repo*: its skills write `production/` and `design/` files and session state
  there, which breaks read-only; it also wouldn't have XI:HQ's context.

**What's set aside from those files**, because it doesn't fit here: the `[category]_[name]_[variant]_[size]`
asset naming (icons are named by XI:HQ's action keys); `production/session-state` logging; the
`design/art/art-bible.md` location and the full nine-section art bible (only the parts an icon set needs);
gamepad, subtitle and audio checks; questions the agent would ask you one at a time (the session collects them
and asks you once).

### 7a. Style guide (before the pilot)

The **art-director** subagent turns §4 into `docs/icon-gen/style-guide.md`, uncommitted until you approve it.
It fixes, as rules with numbers:

- the frame and finish (keyline, highlight, gloss, inset; what the theme's slot frame adds in game);
- the palette: category backgrounds, the eight element accents, Trust, traits, non-elemental;
- **each element's shape cue** (see 7c), so no element is told apart by colour alone;
- silhouette rules (one subject, 60–75 % fill, light direction, what never appears);
- readability rules at 40 px and 128 px, as measurable thresholds the scorer uses;
- tier escalation (Cure → Cure VI, -ga, -ja) and per-job / per-weapon subject vocabulary;
- the style notes written from looking at XIV, in words (§5, R1).

The **ux-designer lens** and **accessibility-specialist** then review the draft in their own blocks; where they
conflict with the art direction, both positions are written down as a trade-off for you to decide, not
settled by the agents. The **AD-ART-BIBLE** checklist signs it off. Once you approve it, `prompts.py` and
`score.py` read their values from it (the colours, thresholds and cues in §4 are the draft it starts from).

### 7b. Batch reviews (pilot, during or after the night)

`run.py` writes one review sheet per finished batch: a PNG grid per category (or per element for spells) of the
picked icons at 128 px and at 40 px on a hotbar strip, ~48 icons each, ~30–40 grids for night 1, with
`batch.json` (keys, motifs, scores, flags). The **art-director** subagent reads the grids against the style
guide and returns:

- per batch: **APPROVE / CONCERNS / REJECT** (the gate words);
- per icon it calls out: **ACCEPT**, **REROLL** with a note (appended to the motif for the next round), or
  **FIX** with a note (a motif or style-guide change, or a finish tweak; applied by the session, not the
  agent).

Verdicts go to `J:\AITools\icon-gen\review\ad-verdicts.json`. `run.py --reroll` picks up the REROLL lines
like your own; the contact sheet shows the verdict and note on each row. **Your clicks always win** over a
verdict.

When it runs:

- **Pilot**: once, on all 48 actions; its comments feed the style guide before the night.
- **Morning (default)**: the icon-gen session reviews every batch before you open the sheet, about 30–45 min of
  model time. You start it with one message (see §8).
- **During the night (optional, D10)**: the icon-gen session is left open in the app and wakes itself every
  ~60 min (`/loop`) to review the batches finished since, queueing REROLLs so the run redoes them before 06:30.
  Uses model time overnight, and the app must stay open.

### 7c. UI and accessibility check

Run by the **accessibility-specialist** subagent (with the ux-designer and ui-programmer files as context) on
the pilot, then on the full set after the art-direction pass. Most of the measuring is scripted
(`tools/icongen/a11y.py`, numpy and Pillow, no download); the agent reads the numbers and the images and
writes the findings table to `J:\AITools\icon-gen\review\a11y-audit-<date>.md`.

**Readability at 40 px** (WCAG 2.1 AA as the target, applied to icons as UI graphics):

- subject/background **contrast ratio ≥ 3:1** at 40 px (SC 1.4.11 Non-text Contrast), replacing §4's
  luminance-difference rule;
- the §4 coverage and clutter limits;
- still recognisable under XI:HQ's own overlays: the recast dim (60 % black plus the timer text), the
  "can't use" dim (50 % black), and greyed inactive actions in Actions & Traits.

**Colour-blind-safe element cues** (SC 1.4.1 Use of Color):

- every element has a **shape cue** that reads at 40 px in greyscale: fire flame tongues, ice faceted shards,
  wind curling streaks, earth angular rocks, thunder zigzag bolts, water droplets and waves, light rays and a
  four-point star, dark smoke and a crescent. The cue is part of every elemental motif (the style guide fixes
  it), not optional flavour;
- the eight accents are simulated for protanopia, deuteranopia and tritanopia (Machado 2009 matrices) and in
  greyscale; pairs that collapse (ΔE2000 < 10, likely fire/earth and wind/earth under red-green, ice/water
  under tritanopia) are listed, and those pairs must be told apart by their shape cue, checked on simulated
  grids;
- weapon skills' skillchain accent follows the same rule.

**Consistency with XI:HQ's other UI** (by eye, with pictures made offline: no game driven):

- `tools/preview/preview.py` paints the hotbar, Actions & Traits (grid and list) and a tooltip with the
  candidate defaults in place, in the **drawn look** and the **XIV look**. Pictures with the XIV look hold
  imported XIV art: they stay under `J:\AITools\icon-gen\review\`, never in the repo or a build;
- defaults sit with the glyphs still used for macros: same element and kind colours (`W.ELEMENT`, `KIND`), no
  double frame with `theme.slot`, no clash with the gold and blue of XI:HQ's titles and highlights;
- defaults don't fight XI:HQ's hotbar states (recast sweep, skillchain highlight, out-of-range tint).

BLOCKING findings stop publishing until fixed or until you accept them; ADVISORY ones are listed for you.
Anything it couldn't check is listed as NOT ASSESSED, never passed. The last check, in game by hand, is yours.

### 7d. Release check

Before `publish.py` runs, a **qa-lead** subagent checks the set: every hotbar action has a file and an index
entry, every file is in the manifest with its hash and its similarity score below the thresholds, no
BLOCKING finding is open, sizes match §1, and the in-game test list in §8 is ready for you.

---

## 8. Runbook

### Before (daytime, a prep session, after the release)

1. Approve the downloads in §10 and the decisions in §9.
2. A session builds `tools/icongen/` and the `/xihq export actions` command, sets up
   `J:\AITools\icon-gen\.venv` on J:, and (option R2) adds `--icons` to the XIV importer.
3. You, in game: `/xihq export actions` once (any character; it writes
   `Ashita\config\addons\xihq\actions.json`).
4. The session runs `build_actions.py` and drafts the motifs; you skim `actions.csv` (sort by kind; spot-check
   a few jobs you know).
5. **Style guide (§7a):** the art-director subagent drafts `docs/icon-gen/style-guide.md`, the UX and
   accessibility reviews add their blocks, and the AD-ART-BIBLE checklist signs it off. You approve it
   (decide any trade-offs it lists); the scripts then read it.
6. Option R2: run the importer's `--icons` once to fill `J:\AITools\icon-gen\xivref\`.

### Pilot (an evening, ~45 min, you around)

```powershell
J:\AITools\icon-gen\.venv\Scripts\python.exe J:\XIForeverOffline-Dev\xifui\tools\icongen\run.py --pilot
```

48 actions: one per element for spells (8), a healing and an enfeebling family across tiers (6), job
abilities from 8 jobs (8), pet commands BST and SMN (4), one weapon skill per weapon type (14), general and
mounts (4), traits (4). Also compares Lightning 8-step against 30 steps on 12 of them, and HiDream-I1 on 12.

Then on the sheet (`http://127.0.0.1:8765`):

- pick 30–40 you'd ship as is: they become the **style anchors**;
- decide Lightning vs. full steps, Qwen vs. HiDream (D5);
- check the similarity distribution the pilot printed and confirm or move the thresholds;
- decide whether consistency needs the style LoRA (approach B). If yes, that's one more evening (train
  ~1–2 h) and its own pilot;
- read the art-director's pilot verdicts (§7b) and the first accessibility audit (§7c: 40 px contrast,
  colour-blind simulations, the drawn-look and XIV-look previews), and approve any style-guide changes they
  bring.

### The night

1. Close the game and other GPU apps; pause Windows Update.
2. Start it:

   ```powershell
   J:\AITools\icon-gen\.venv\Scripts\python.exe J:\XIForeverOffline-Dev\xifui\tools\icongen\run.py --era-first --stop-at 06:30
   ```

3. Watch the first few lines: ComfyUI up, warm-up done, the first actions at ~20–25 s each (4 images). Then
   leave it.
4. Optional (D10): in the icon-gen session, start the overnight art-direction reviews (`/loop 60m` review the
   batches finished since the last pass, §7b). Leave the app open.

### The morning

1. If the PC rebooted or the window is gone: run the same command; it continues where it stopped.
2. Tell the icon-gen session "review last night's icons". It runs the art-director pass on every batch
   (§7b) and the accessibility check (§7c), ~45–60 min; REROLL verdicts start regenerating at once.
3. Open the sheet:

   ```powershell
   J:\AITools\icon-gen\.venv\Scripts\python.exe J:\XIForeverOffline-Dev\xifui\tools\icongen\review.py
   ```

4. Go through **similar to XIV**, the art director's **REROLL / FIX** notes and any **BLOCKING** accessibility
   findings first, then **check**, then skim each category in "40 px only". Your picks override the verdicts.
5. Re-roll what you don't like (they run in the background, ~30 s each), or leave them for night 2.
6. Night 2 (the rest of the list and the re-rolls) runs the same way with `--rest`.
7. When every row is accepted, the qa-lead check passes (§7d) and no BLOCKING finding is open: `publish.py`
   writes `addon\xihq\icons\`, `index.lua` and `manifest.json`. A session then makes
   the XI:HQ code changes from §1, and you test in game by hand (hotbars at 40 px, Actions & Traits grid and list, tooltips, Default icons off and on, Reset icon) before anything is committed.

---

## 9. Decisions for you

| | Decision | Recommendation |
| --- | --- | --- |
| D1 | How XIV guides the style: R1 (notes only) or R2 (notes + local reference set for the similarity check) | **R2** |
| D2 | Scope: in-era (~1,120) first, the rest on night 2; or everything in one night at 3 candidates | **in-era first, 2 nights** |
| D3 | Traits: include (default icons shown in the Traits list) or leave as glyphs | include, on night 2 |
| D4 | Shipping: commit the ~11–17 MB of JPGs and ship them in the main zip; or keep them out of git and have `package.ps1/.sh` add them from `J:\AITools\icon-gen\final` (no history bloat, but builds depend on that folder); or a separate icon-pack zip | **commit and ship in the main zip** (one download, `git archive` keeps working; the hash check in packaging keeps it honest) |
| D5 | Generator: Qwen-Image Lightning 8-step, Qwen full steps, or HiDream-I1 | decide after the pilot; default Qwen Lightning |
| D6 | Style LoRA (approach B) if the pilot drifts: needs the ai-toolkit and Qwen-Image bf16 downloads | only if the pilot shows drift |
| D7 | A Task Scheduler entry to resume after a reboot | not needed; rerun by hand |
| D8 | Macros: keep the glyph, or show the default icon of the macro's first `/ma` `/ja` `/ws` line | first line's icon, as a follow-up |
| D9 | How the Game Studio roles run: subagents reading the role files in place, copies in `xifui\.claude\agents`, or a session in that repo | **subagents reading them in place; nothing copied** (§7) |
| D10 | Art-direction reviews during the night (session left open, hourly) or only in the morning | **morning only**; overnight if you want re-rolls done by the time you're up |

---

## 10. Downloads to approve

Nothing is downloaded until you say so. All go on J:.

| What | For | Licence | Size | Needed |
| --- | --- | --- | --- | --- |
| SigLIP so400m-patch14-384 (`google/siglip-so400m-patch14-384`, text + vision) | alignment, text detection, similarity, style scores | Apache 2.0 | ~3.5 GB (fp32) | yes |
| Python packages in a new venv: `torch` (CUDA 12.8 build, for the 5090), `transformers` or `open_clip_torch`, `pillow`, `numpy`, `imagehash`, `requests`, `websocket-client` | the scripts | BSD/MIT/Apache | ~3.5 GB | yes |
| Ostris **ai-toolkit** | style LoRA training (approach B) | MIT | ~1 GB with deps | only for D6 |
| Qwen-Image **bf16** base weights (`Qwen/Qwen-Image`, the original Apache release, **not 2.1**) | LoRA training | Apache 2.0 | ~40 GB | only for D6 |

No download for the governance step: the role files are read where they are, and the colour-blind simulation and
contrast checks are a few lines of numpy and Pillow (already in the list above).

Already on disk and used as is: Qwen-Image fp8, Qwen-Image-Lightning 8-step V2.0, Qwen-Image-Edit fp8 and its
Lightning LoRA, `qwen_2.5_vl_7b_fp8_scaled`, `qwen_image_vae`, HiDream-I1 dev fp8 (pilot comparison only).
Not used: FLUX.1 dev, Flux Redux dev, krea2_turbo, BRIA RMBG, any Civitai LoRA.
