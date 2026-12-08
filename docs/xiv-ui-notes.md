# XIV UI reference notes

Observed in XIV (the XIV Forever offline client, patch 7.58, 3840x2160, borderless) on 2026-12-06, to
style-match XI:HQ. Text only: no XIV images belong in this repo.

## Two kinds of UI

- **HUD elements** (parameter bar, target bar, party list, hotbars, minimap, chat, exp bar, limit gauge,
  scenario guide, ...) stay on screen and are moved only in the **HUD Layout** editor.
- **Windows** opened by hotkeys or menus (Character, Armoury Chest, Actions & Traits, Journal, Social,
  Search, Map, ...) are always free to drag by their title bar.

## Scaling (System Configuration > Display)

1. **High Resolution UI Settings**: a base step chosen by screen size, so art stays sharp:
   100% (HD), 150% (Full HD, 1728x972+), 200% (WQHD, 2304x1296+), 300% (4K, 3456x1944+). 4K uses the
   double-resolution UI art.
2. **Default UI Size**: a percentage (e.g. 80%) with "Apply All" to set every element to it.
3. Each HUD element then has its own size, set in HUD Layout.

XI:HQ does the same: Base size (Auto: screen height / 1080; or a step, as XIV's: 100% = 1x), Default size, and each HUD element's
size in its HUD Layout editor (modules/ui/hudlayout.lua).

## HUD Layout editor (/hudlayout)

- The world dims, a fine grid covers the screen, and every HUD element shows as a thin outlined box with
  its name at the top-left corner, hidden elements included. The selected one has an orange outline and
  a soft orange fill.
- A small dialog: layouts 1-4 (big numbered buttons, the current one gold) with a gear for the editor's
  options; System / Hotbars / Duty tick boxes (which groups are shown); "Current UI Element" (a list of
  every element) with a gear for its own settings (size and so on); Default All, Default, Save.
- Elements are dragged directly and snap to the grid. Nothing changes until Save.

## Common window look

- Title at top-left in a narrow condensed face, a thin light rule under the title bar, a plain x at
  top-right; some add a ? (help) or small round icon buttons (+, reset) at the left of the title bar.
- Body: dark slate with a faint texture; panels slightly darker with rounded corners.
- Section headings: small icon + text with a thin gold rule under them (Character: Attributes, Offensive
  Properties, ...). Form labels in gold small capitals with a serif face (Search: NAME, CLASS/JOB, LEVEL).
- Tabs: slanted, joined tabs across the top; the active one is darker with a small gold pip at its left.
- Counters (0/100, 0/200) in orange outlined digits at the bottom right; footers sit under a thin rule.
- Controls: small square tick boxes filled orange when on; +/- steppers next to number boxes;
  segmented pill buttons (First Name | Last Name, the chosen one ringed gold); square icon toggles
  (online status, grand company, language J/E/D/F); flat dark buttons (Reset, Execute, Cancel).
- Empty states are a centred grey sentence ("You have no gear sets saved.").

## Windows seen

- **Character**: tabs Attributes / Profile / Classes/Jobs / Reputation; the character's name in gold at
  the title bar's right. Left: HP/MP with thin coloured bars and big current/max numbers, then two
  columns of stats under icon headings (strength/dexterity/vitality in green, intelligence/mind in pink).
  Right: Gear Set row (icons + "No gear set is chosen"), a level + job banner (job crest, LEVEL 5,
  MARAUDER in gold serif, item level with a star), the 3D model between two columns of gear slots with
  blue condition bars on their outer edges, and small round toggles under the model (weapon, hat, visor;
  pose, eye, rotate).
- **Armoury Chest**: category icons in two columns (weapons/armour left, accessories right) each with a
  small orange count badge; the middle is a 5x7 grid under the category's name. Opened from a gear slot,
  a banner over it says "Select an item to equip. EQUIP". A Gear Set window docks beside it.
- **Actions & Traits**: left nav in gold small capitals (Actions, Role, Traits, Duties, Performance,
  Orders, General, Main Commands, Extras), some with rows of icon buttons; greyed when empty. Right: a
  header bar (ACTIONS), a one-line description, then a three-column grid of tiles (icon, name, Lv.).
  Title bar's right: LEVEL 5 + job crest + job name. Footer: a help line and a DISPLAY MODE toggle
  (grid / list).
- **Journal**: list with a Current / Complete switch; footer counters Quests 0/30, Levequests 0/16,
  Allowances 0.
- **Social**: tabs Party Members / Friend List / Player Search; column headers (Name, Class/Job,
  Location, Company, Lang.); footer button Search Conditions and a 0/200 counter.
- **Search**: a labelled form (see controls above), Reset / Execute / Cancel.
- **Map** (small mode): the map in an ornate thin brass frame, a round brass x at the top-right,
  coordinates "X: 24.0 Y: 26.4 Z: 0.6" under it; markers are pins (orange for enemies/FATE, cyan for
  you). In its large mode a region / area / sub-area tree sits at the top-left (La Noscea > Middle
  La Noscea > Zephyr Drift).

## HUD seen

- **Minimap**: brass compass ring with N (red) / E / S / W on it, a sun/moon dial on the ring, round
  buttons on its right edge (lock/north-up, zoom + and -, gear). Server name, a signal icon and the
  clock above it; X/Y/Z coordinates under it.
- **Chat**: faint log background; a round chat-mode icon and a "Say" input line; tabs General / Battle
  / Event with a pip for new messages; round +, gear and x buttons.
- **Hotbars**: slot keys in the top-left corner of each slot (the second bar shows its modifier, e.g.
  C1 = Ctrl+1), the bar's number to its left, a lock icon at its right.
- **Parameter bar**: thin green HP and pink MP bars with large thin digits beside the labels; an
  "ALL" marker above for the current target filter.
- **Experience bar**: a thin line across the bottom, "MRD Lv5 EXP 1,321/1,440" over it.
