# Phase 2: the game's menus as xifui windows

The user's list of FFXI main-menu pages that xifui doesn't cover yet (2026-12-06), sorted by where each
page's data comes from. That decides how much work it is: what the client already holds can be read every
frame; what the server sends only on request needs a packet sent and its answer read; and what changes
something on the server (trade, bazaar, synthesis, party search, ...) needs xifui to send the same packets
the game's menu sends, in the same order.

Ashita's IPlayer reads most of the Status pages straight from the client (checked in plugins\sdk\Ashita.h).

## A. Read from the client (no packets)

| Page | Ashita / source |
| --- | --- |
| Profile: nation, race, home point, rank, rank points, title | GetNation, entity race, GetHomepoint, GetRank, GetRankPoints, GetTitle |
| Job levels | GetJobLevel(job) for every job |
| Master levels | GetJobMasterLevel(job), GetJobMasterFlags; Exemplar: GetMasteryExp/Needed |
| Mastery rank | GetMasteryJob, GetMasteryJobLevel, GetMasteryFlags (meaning to confirm in game) |
| Combat skills, magic skills | GetCombatSkill(id) (level + capped flag); skill names from the resources |
| Craft skills | GetCraftSkill(id) (level, rank, capped) |
| Merit points | GetMeritPoints, GetMeritPointsMax, GetLimitPoints, GetIsLimitModeEnabled |
| Job points | GetCapacityPoints(job), GetJobPoints(job), GetJobPointsSpent(job) |
| Unity | GetUnityFaction, GetUnityPoints, GetUnityPersonalEvaluationPoints |
| Key items | HasKeyItem(id) over every key item id; names/descriptions from the resources |
| Mog House bags | already in Inventory (Mog Safe 1/2, Storage, Locker) |
| Emote list | fixed list; sends /emote commands |

## B. Asked of the server, answer read from a packet

| Page | Packets (to confirm against this kit's server) |
| --- | --- |
| Currencies, Currencies 2 | ask 0x10F / 0x115, answers 0x113 / 0x118. Planned: tabs in Inventory, or their own window |
| Alter Ego points | in the currency answers (to confirm) |
| Missions, Quests | 0x056 (per-area completed/current bit fields), sent at login and on change: keep the last one |
| Play time | /playtime (the answer arrives as a chat line) |
| Region info: Conquest, Besieged, Campaign, Colonization | 0x05E (conquest) and friends; Besieged/Campaign may be off on this server |
| Linkshell: member list, message | the linkshell message packet; members via /sea linkshell |
| Friend list | the client's friend list packets (to find) |
| Monstrosity rank, prestige; Mentor | probably not on this server (to check) |

## C. Changes something on the server (send the game's own packets)

| Page | Notes |
| --- | --- |
| Trade + trade window | 0x032/0x033/0x034 (offer, accept/cancel, items) and their answers |
| Bazaar | set prices (0x10A/0x10B), view others' (0x105/0x106/0x109) |
| Synthesis | 0x096 with the crystal and ingredients |
| Search | 0x0E0-style search request and its result pages |
| Party: Seek Party, Find Member, Request, View Request, Autogroup, Languages, Alarm Type | mostly server-side flags; several may not exist on this server |
| Help Desk | GM calls: likely leave native |
| Config: Gameplay, Chat Filters, Font Colors, Windows, Log, Misc 1-4, Effects, Mouse/Cam, Global, Gamepad | the client's own settings: need finding where it keeps them (and some are sent to the server). xifui's own settings first, in an FFXIV-style System Configuration window |

## Suggested order

1. **Status**: one FFXIV-style window with tabs (Profile, Jobs, Skills, Merits & Job Points, Unity), all
   from group A, so it can be built and checked quickly.
2. **Key Items, Missions, Quests**: a Journal-like window (group A + the 0x056 cache).
3. **Currencies**: tabs in Inventory (or a Currency window), from the 0x113/0x118 answers.
4. **Config**: an FFXIV-style System Configuration holding xifui's own settings (replacing the plain
   settings window), then the game's own options as they are found.
5. Group C one at a time (Trade, then Bazaar, Synthesis, Search, Party), each confirmed in game before the
   next.
