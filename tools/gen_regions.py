import re, sys
# usage: gen_regions.py OUT.lua [zone.codegen.lua] [region.codegen.lua]   (default: the server's own, next to Ashita)
#
# Which region each zone is in, as the server decides it: LandSandBoat's zoneutils::GetCurrentRegion
# (src/map/utils/zoneutils.cpp, a switch in C++ the server's data files don't carry), copied below by name,
# joined to the zone ids of the server's scripts/enum/zone.codegen.lua and the region ids of region.codegen.lua.
zone_enum = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/scripts/enum/zone.codegen.lua'
region_enum = sys.argv[3] if len(sys.argv) > 3 else 'D:/XIForeverOffline/server/scripts/enum/region.codegen.lua'

GET_CURRENT_REGION = """
Ronfaure: BostaunieuxOubliette, EastRonfaure, FortGhelsba, GhelsbaOutpost, HorlaisPeak, KingRanperresTomb, WestRonfaure, YughottGrotto
Zulkheim: GusgenMines, KonschtatHighlands, LaTheinePlateau, OrdellesCaves, Selbina, ValkurmDunes
Norvallen: BatalliaDowns, CarpentersLanding, Davoi, TheEldiemeNecropolis, JugnerForest, MonasticCavern, PhanauetChannel
Gustaberg: DangrufWadi, KorrolokaTunnel, NorthGustaberg, PalboroughMines, SouthGustaberg, WaughroonShrine, ZeruhnMines
Derfland: Beadeaux, CrawlersNest, PashhowMarshlands, QulunDome, RolanberryFields
Sarutabaruta: BalgasDais, EastSarutabaruta, FullMoonFountain, Giddeus, InnerHorutotoRuins, OuterHorutotoRuins, ToraimaraiCanal, WestSarutabaruta
Kolshushu: BibikiBay, BuburimuPeninsula, LabyrinthOfOnzozo, Manaclipper, MazeOfShakhrami, Mhaura, TahrongiCanyon
Aragoneu: AltarRoom, AttohwaChasm, BoneyardGully, CastleOztroja, GarlaigeCitadel, MeriphataudMountains, SauromugueChampaign
Fauregandi: BeaucedineGlacier, CloisterOfFrost, Feiyin, Psoxja, QubiaArena, RanguemontPass, TheShroudedMaw
Valdeaunia: BearclawPinnacle, CastleZvahlBaileys, CastleZvahlKeep, ThroneRoom, UleguerandRange, Xarcabard
QufimIsland: BehemothsDominion, LowerDelkfuttsTower, MiddleDelkfuttsTower, QufimIsland, StellarFulcrum, UpperDelkfuttsTower
Litelor: TheBoyahdaTree, CloisterOfStorms, DragonsAery, HallOfTheGods, Romaeve, TheSanctuaryOfZitah
Kuzotz: CloisterOfTremors, EasternAltepaDesert, ChamberOfOracles, QuicksandCaves, Rabao, WesternAltepaDesert
Vollbow: CapeTeriggan, CloisterOfGales, GustavTunnel, KuftalTunnel, ValleyOfSorrows
ElshimoLowlands: Kazham, Norg, SeaSerpentGrotto, YuhtungaJungle
ElshimoUplands: CloisterOfFlames, CloisterOfTides, DenOfRancor, IfritsCauldron, SacrificialChamber, TempleOfUggalepih, YhoatorJungle
Tulia: TheCelestialNexus, LaloffAmphitheater, RuaunGardens, TheShrineOfRuavitau, VelugannonPalace
Movalpolos: MineShaft2716, NewtonMovalpolos, OldtonMovalpolos
TavnazianArchipelago: LufaiseMeadows, MisareauxCoast, MonarchLinn, PhomiunaAqueducts, RiverneSiteA01, RiverneSiteB01, Sacrarium, SealionsDen
TavnazianMarquisate: TavnazianSafehold
Sandoria: SouthernSanDoria, NorthernSanDoria, PortSanDoria, ChateauDoraguille
Bastok: BastokMines, BastokMarkets, PortBastok, Metalworks
Windurst: WindurstWaters, WindurstWalls, PortWindurst, WindurstWoods, HeavensTower
Jeuno: RuludeGardens, UpperJeuno, LowerJeuno, PortJeuno
Dynamis: DynamisBastok, DynamisBeaucedine, DynamisBuburimu, DynamisJeuno, DynamisQufim, DynamisSanDoria, DynamisTavnazia, DynamisValkurm, DynamisWindurst, DynamisXarcabard
Promyvion: PromyvionDem, PromyvionHolla, PromyvionMea, PromyvionVahzl, SpireOfDem, SpireOfHolla, SpireOfMea, SpireOfVahzl, HallOfTransference
Lumoria: Altaieu, EmpyrealParadox, TheGardenOfRuhmet, GrandPalaceOfHuxzoi
Limbus: Apollyon, Temenos
WestAhtUrhgan: AlZahbi, AhtUrhganWhitegate, BhaflauThickets, TheColosseum
MamoolJaSavage: MamoolJaTrainingGrounds, Mamook, WajaomWoodlands, AydeewaSubterrane, JadeSepulcher
Halvung: Halvung, MountZhayolm, LebrosCavern, NavukgoExecutionChamber
Arrapago: ArrapagoReef, CaedarvaMire, LeujaoamSanctum, Nashmau, HazhalmTestingGrounds, TalaccaCove, Periqia, IlrusiAtoll, TheAshuTalif
Alzadaal: NyzulIsle, ArrapagoRemnants, AlzadaalUnderseaRuins, BhaflauRemnants, SilverSeaRemnants, ZhayolmRemnants
RonfaureFront: SouthernSanDoriaS, EastRonfaureS
GustabergFront: BastokMarketsS, NorthGustabergS, RuhotzSilvermines, GraubergS
SarutabarutaFront: WindurstWatersS, WestSarutabarutaS, GhoyusReverie, FortKarugoNarugoS
NorvallenFront: BatalliaDownsS, JugnerForestS, LaVauleS, EverbloomHollow, TheEldiemeNecropolisS
DerflandFront: RolanberryFieldsS, PashhowMarshlandsS, CrawlersNestS, BeadeauxS, VunkerlInletS
AragoneuFront: SauromugueChampaignS, MeriphataudMountainsS, CastleOztrojaS, GarlaigeCitadelS
FauregandiFront: BeaucedineGlacierS
ValdeauniaFront: XarcabardS, CastleZvahlBaileysS, CastleZvahlKeepS, ThroneRoomS
Abyssea: AbysseaAltepa, AbysseaAttohwa, AbysseaEmpyrealParadox, AbysseaGrauberg, AbysseaKonschtat, AbysseaLaTheine, AbysseaMisareaux, AbysseaTahrongi, AbysseaUleguerand, AbysseaVunkerl
TheThreshold: WalkOfEchoes
Abdhaljs: DioramaAbdhaljsGhelsba, AbdhaljsIslePurgonorgo, MaquetteAbdhaljsLegionA, MaquetteAbdhaljsLegionB
AdoulinIslands: WesternAdoulin, EasternAdoulin, RalaWaterways, RalaWaterwaysU
EastUlbuka: CeizakBattlegrounds, ForetDeHennetiel, SihGates, MohGates, CirdasCaverns, CirdasCavernsU, YahseHuntingGrounds, MorimarBasaltFields
"""

# How each region is named on screen (the game's own names where it has them).
NAMES = {
    0: 'Ronfaure', 1: 'Zulkheim', 2: 'Norvallen', 3: 'Gustaberg', 4: 'Derfland', 5: 'Sarutabaruta',
    6: 'Kolshushu', 7: 'Aragoneu', 8: 'Fauregandi', 9: 'Valdeaunia', 10: 'Qufim', 11: "Li'Telor",
    12: 'Kuzotz', 13: 'Vollbow', 14: 'Elshimo Lowlands', 15: 'Elshimo Uplands', 16: "Tu'Lia",
    17: 'Movalpolos', 18: 'Tavnazian Archipelago', 19: "San d'Oria", 20: 'Bastok', 21: 'Windurst',
    22: 'Jeuno', 23: 'Dynamis', 24: 'Tavnazian Marquisate', 25: 'Promyvion', 26: 'Lumoria', 27: 'Limbus',
    28: 'Aht Urhgan', 29: 'Mamool Ja Savagelands', 30: 'Halvung', 31: 'Arrapago Islands', 32: 'Alzadaal',
    33: 'Ronfaure Front', 34: 'Norvallen Front', 35: 'Gustaberg Front', 36: 'Derfland Front',
    37: 'Sarutabaruta Front', 38: 'Aragoneu Front', 39: 'Fauregandi Front', 40: 'Valdeaunia Front',
    41: 'Abyssea', 42: 'The Threshold', 43: 'Abdhaljs Isle', 44: 'Adoulin Islands', 45: 'East Ulbuka',
}


def norm(s):
    return re.sub(r'[^A-Z0-9]', '', s.upper())


def enum(path):
    src = open(path, encoding='utf-8').read()
    return {norm(m.group(1)): (int(m.group(2)), m.group(1))
            for m in re.finditer(r'^\s*([A-Z0-9_]+)\s*=\s*(\d+)', src, re.M)}


zones, regions = enum(zone_enum), enum(region_enum)
pairs, missing = {}, []
for line in GET_CURRENT_REGION.strip().splitlines():
    r, zs = line.split(':', 1)
    if norm(r) not in regions:
        missing.append('region ' + r)
        continue
    rid = regions[norm(r)][0]
    for z in zs.split(','):
        z = z.strip()
        if norm(z) not in zones:
            missing.append('zone ' + z)
            continue
        zid, zname = zones[norm(z)]
        pairs[zid] = (rid, zname)
if missing:
    sys.exit('not in the server\'s enums: ' + ', '.join(missing))

lines = ["--[[",
         "* xifui - which region each zone is in (Ronfaure, Gustaberg, Vollbow...), for the zone title.",
         "* Made by tools/gen_regions.py: the server's zoneutils::GetCurrentRegion (LandSandBoat) joined to its",
         "* scripts/enum zone and region ids. Zones in no region (Mog Garden, Celennia Memorial Library...) aren't here.",
         "--]]", "", "local M = {};", "", "-- [region id] = its name on screen", "M.NAMES = {"]
for rid in sorted(NAMES):
    lines.append("    [%d] = %s," % (rid, '"' + NAMES[rid] + '"' if "'" in NAMES[rid] else "'" + NAMES[rid] + "'"))
lines += ["};", "", "-- [zone id] = region id", "M.ZONES = {"]
for zid in sorted(pairs):
    lines.append("    [%d] = %d,  -- %s" % (zid, pairs[zid][0], pairs[zid][1]))
lines += ["};", "",
          "---The region id a zone is in (nil: none).",
          "function M.of(zone) return M.ZONES[tonumber(zone) or -1]; end", "",
          "---The name of the region a zone is in (nil: none).",
          "function M.name(zone)",
          "    local r = M.of(zone);",
          "    return r and M.NAMES[r] or nil;",
          "end", "", "return M;"]
open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write("\n".join(lines) + "\n")
print(len(pairs), 'zones')
