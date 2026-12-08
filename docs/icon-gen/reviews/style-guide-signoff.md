AD-ART-BIBLE: APPROVE

# Style guide sign-off: art direction

Reviewed: `docs/icon-gen/style-guide.md` draft 3 (`icon-style-2`, decisions D1–D8 of 2026-12-08), against the UX
review (`reviews/style-guide-ux.md`, U1–U22, T1–T5) and the accessibility audit (`reviews/style-guide-a11y.md`,
findings 1–16, cited here as A1–A16). Gate: `ad-art-bible.md` (APPROVE / CONCERNS / REJECT). This document is an
icon-set style guide, not a full art bible; the gate's questions are applied to what an icon set needs.

Earlier verdict (draft 2): CONCERNS [§6 calm corners, §8 tiers, §3/§7 weapon skills, §12], pending Q2, Q3 and
Q5. The coordinator relayed the user's instruction to run overnight without waiting on approvals, so every open
question took its recommended option (§12, "Decisions"; each is the user's to reverse).

## Verdict: APPROVE

The guide is production-ready for the pilot and the night run: every rule production depends on is now decided,
stated once, and mirrored in the yaml; no section contradicts another. The approval is of the art direction. It
rests on two conditions that are outside the art and recorded in the guide's §12:

1. The decisions were taken on recommendation, not by the user. Reversing D2, D3, D5 or D8 means re-reviewing the
   categories tuned for them (§12 says which).
2. The art is tuned as though XI:HQ's code draws the tier mark (D2), outlines corner text (D5) and makes the D8
   UI changes. Until the integration session builds them, in game: tiers are told apart by the art alone, the MP
   cost can be hard to read over a bright corner, and dims can stack. That is a ship condition for the
   accessibility gate (plan §7c), not a production blocker for the art.

## Rationale, by the gate's questions

- **Colour system vs identity.** Accents equal `W.ELEMENT` and `KIND`; grounds are declared a secondary cue; the
  Light ground is fixed (D1); Dark keeps its colour with a tested rim (D6). Consistent with the glyphs and with P4.
- **Shape language follows the identity.** Eight distinct cue primitives; every collapse pair in `palette-cvd.md`
  separated by shape; weapon skills now carry their element in the arc's shape, not by colour alone (D3), so the
  draft-2 "decorative accent" caveat is gone and cue rank applies to them.
- **Asset standards achievable.** Unchanged: 128 px JPG q90 4:4:4, 6–14 KB, scripted finish; all checks
  computable. The ≥ 25 % arc fits inside the 25–65 % coverage and ≥ 50 % dominance limits when arc and weapon
  join, as §3 requires.
- **Subject direction.** Per category, job, weapon, ailment, pet and Trust (D4: distinct silhouettes), with
  disjoint vocabularies (D7) and the neighbour rule. Enough to write ~1,800 motifs without per-icon specs.
- **Contradictions.** The two draft-2 tensions are resolved: §1's "neighbours differ" vs §8's shared composition
  (the tier mark carries adjacent tiers, D2); §6's corner zones vs §5's subject size (32 px zones, outline in
  code, D5).
- **Could another team produce from it without a briefing?** Yes. Four thresholds are starting values to be set
  from the pilot (edge contrast, cue-rank agreement with human review, neighbour cosine 0.92, tier minimum step);
  that is stated where each appears.

## Findings closed by the decisions

| Decision | Closes |
| --- | --- |
| D1 | UX's Q1 view (ground fixed; healer distinction handled by §7's ailment symbols and neighbour rule) |
| D2 | U1, U7, U9, T1; A4 (BLOCKING) on the art side: tier mark on by default for 2+ tier families, bottom-right calm for them, mark placed clear of the burst band. In-game closure needs the code |
| D3 | U5, T3; A12 and a11y trade-off 4: arc in cue form, ≥ 25 %, under cue rank; ember/Fire deutan pair separated by plain vs flame-edged arc |
| D4 | UX's and a11y's Q4 views: distinct silhouettes, Trust as a neighbour group |
| D5 | U11, T4; A5 (BLOCKING) and a11y trade-off 2: outlined corner text, zones back to 32 × 32; bottom-left Y ≤ 0.06 kept as a reported number until the outline exists. In-game closure needs the code |
| D6 | A8 and a11y trade-off 3: rim Y ≥ 0.184 gated |
| D7 | A13, a11y trade-off 5, T5, U3: disjoint vocabularies; cue at 10–15 % on non-damage spells |
| D8 | A9, A10, A15, U8, U10, U15, U16, T2: art tuned for one dim, undimmed traits, a non-colour short cue, outline hover; monster moves keep the glyph; a glyph setting. All need the code |

## Findings resolved earlier (draft 2), unchanged

U2, U3, U4, U6, U12, U13, U14, U18, U19, U20, U21, U22; A1, A2, A3, A6, A7, A11, A14, A16; fact corrections
(Light 231 in-era spells; D1 of the plan recorded as R2). Details in the guide's §2, §4, §6, §7 and §8.

## Not closed by the guide

| Item | Where it goes |
| --- | --- |
| U17 (Default icons toggle home, Reset icon wording, `icons.md` / `hotbars.md`, per-action glyph, `:default/` paths, the two `icons` folders) | the code session for plan §1 |
| D2, D5, D8 code | the integration session (§12 table) |
| a11y NOT ASSESSED items (every check on real art, the XIV-look sweep and frame over real art, measured label boxes, in-game blending) | the pilot and the user's hand check in game |
