defmodule BezgelorWorld.Scripts.DungeonFinale do
  @moduledoc """
  Five players kill the last boss of a dungeon: one short scene in each of seven dungeons, for a video. Their equipment gets
  better from one dungeon to the next, from the starter set to the raid set.

  `/c script signal endboss` in one of the dungeons sets it up, and `BezgelorWorld.Cinematic.DungeonFinale` films it for
  everyone there: a Granok warrior, a Human spellslinger, an Aurin esper, a Mordesh medic and a Human stalker fight the
  boss, it falls, they turn to the camera and cheer. `endboss` again starts over, `endboss_off` takes them away.

  No two takes are alike: where each of the five stands, where they run to in the middle of the fight, when exactly they
  strike and whom the boss strikes is drawn anew for each `endboss` (`take/1`).

  | tier | dungeon | world | boss |
  | --- | --- | --- | --- |
  | 1 | Protogames Academy | 3173 | Wrathbone |
  | 2 | Stormtalon's Lair | 382 | Stormtalon |
  | 3 | Ruins of Kel Voreth | 1336 | Forgemaster Trogun |
  | 4 | Skullcano | 1263 | Mordechai Redmoon |
  | 5 | Sanctuary of the Swordmaiden | 1271 | Spiritmother Selene the Corrupted |
  | 6 | Ultimate Protogames | 2980 | Bev-O-Rage |
  | 7 | Coldblood Citadel | 3522 | Harizog Coldblood |

  All of them are creatures of the zone. A fighter is a creature of its class, for the weapon the client puts in its
  hands (Creature2 `itemIdDisplayItemRight`), in the same body each time (`display_info`) and the armour of the tier
  (`outfit_info`, a Creature2OutfitInfo). The boss is another creature with the boss's look, so that neither the boss's
  encounter nor the dungeon's own script hears of it; the real one is out of sight until `endboss_off`. Every spell is cast
  for its visuals alone (`visual_only`), and nobody is hurt until the script kills the boss.

  All of this is designed; nothing like it was on retail.
  """
  use BezgelorWorld.Script, map: [3173, 382, 1336, 1263, 1271, 2980, 3522]

  alias BezgelorWorld.Script.Context

  @typedoc """
  Where and how it is fought:

    * `tier` - the equipment, 1 to 7
    * `center` - the boss's place, on the floor
    * `ahead` - the way the fighters look at the boss, in degrees from +Z towards +X
    * `reach`, `height` - how far the fighters stay from the boss's middle, and how tall it is (m)
    * `near`, `far` - the free places, `{right, up, ahead}` of the boss as `ahead` looks: a ring in reach of a blade, and
      the ground behind it. The floor under each was measured, and the cameras see them all (m)
    * `shots` - the camera's shots in order, each with its side (1 right, -1 left): `BezgelorWorld.Cinematic.DungeonFinale`
    * `boss` - `%{creature:, scale:, effects:}`: who plays it, and the boss's own glow (VisualEffect)
    * `strikes` - `[{at, spell}]` (ms into the film), each at one of the five
    * `real` - the dungeon's own boss (Creature2, normal and veteran), and others who would be in the picture
    * `film` - the cinematic
  """
  @type stage :: map()

  # The floors are the client's (its terrain and the collision of its props).
  @stages %{
    3173 => %{
      tier: 1,
      center: {-15_779.0, -906.2, -29_627.0},
      ahead: 20,
      reach: 8.2,
      height: 17.0,
      near: [
        {-9.4, 0.56, -0.4},
        {-9.0, 0.52, -2.7},
        {-8.0, 0.49, -4.9},
        {-6.5, 0.48, -6.8},
        {-4.6, 0.37, -8.2},
        {-2.4, 0.10, -9.1},
        {0.0, 0.21, -9.4},
        {2.4, 0.29, -9.1},
        {4.6, 0.21, -8.2},
        {6.5, 0.24, -6.8},
        {8.0, 0.30, -4.9},
        {9.0, 0.42, -2.7},
        {9.4, 0.44, -0.4},
        {-10.9, 0.63, -1.7},
        {-10.3, 0.62, -4.0},
        {-5.7, 0.47, -9.4},
        {-3.5, 0.25, -10.4},
        {-1.2, 0.28, -10.9},
        {1.2, 0.44, -10.9},
        {3.5, 0.40, -10.4},
        {5.7, 0.48, -9.4},
        {7.6, 0.48, -7.9},
        {9.1, 0.52, -6.1},
        {10.3, 0.53, -4.0},
        {10.9, 0.59, -1.7}
      ],
      far: [
        {-4.7, 0.42, -11.9},
        {-2.4, 0.47, -12.6},
        {0.0, 0.51, -12.8},
        {2.4, 0.45, -12.6},
        {4.7, 0.46, -11.9},
        {6.8, 0.52, -10.8},
        {8.7, 0.67, -9.4},
        {-5.8, 0.70, -13.8},
        {-3.6, 0.69, -14.6},
        {-1.2, 0.67, -15.0},
        {1.2, 0.62, -15.0},
        {3.6, 0.66, -14.6},
        {5.8, 0.70, -13.8},
        {8.0, 0.69, -12.7}
      ],
      shots: [{:wide, 1}, {:line, -1}, {:crane, 1}, {:last, 1}],
      # The fire on him (Creature2ActionSet 3776).
      boss: %{creature: 42_699, scale: 1.0, effects: [44_781, 44_780, 44_787]},
      strikes: [
        {-200, 76_740},
        {1_300, 76_741},
        {2_900, 76_740},
        {4_400, 76_741},
        {5_900, 76_740},
        {7_300, 76_741}
      ],
      real: [67_944, 71_226],
      film: BezgelorWorld.Cinematic.DungeonFinale.ProtogamesAcademy
    },
    382 => %{
      tier: 2,
      center: {54.0, -11.5, 257.0},
      ahead: 240,
      reach: 8.0,
      height: 15.0,
      near: [
        {-9.2, -0.20, -0.1},
        {-8.9, -0.17, -2.4},
        {-8.0, -0.13, -4.6},
        {-6.5, -0.09, -6.5},
        {-4.6, -0.05, -8.0},
        {-2.4, -0.01, -8.9},
        {0.0, 0.02, -9.2},
        {2.4, 0.05, -8.9},
        {4.6, 0.07, -8.0},
        {6.5, 0.09, -6.5},
        {8.0, 0.10, -4.6},
        {8.9, 0.09, -2.4},
        {9.2, 0.09, -0.1},
        {-10.7, -0.21, -1.4},
        {-10.2, -0.18, -3.7},
        {-9.1, -0.14, -5.8},
        {-7.6, -0.10, -7.7},
        {-5.7, -0.05, -9.2},
        {-3.5, -0.01, -10.2},
        {-1.2, 0.01, -10.7},
        {1.2, 0.05, -10.7},
        {3.5, 0.08, -10.2},
        {5.7, 0.10, -9.2},
        {10.2, 0.14, -3.7},
        {10.7, 0.12, -1.4},
        {10.8, 0.12, 1.0}
      ],
      far: [
        {-10.3, -0.15, -7.3},
        {-8.7, -0.10, -9.1},
        {-6.8, -0.05, -10.6},
        {-4.7, -0.01, -11.7},
        {-2.4, 0.02, -12.4},
        {0.0, 0.05, -12.6},
        {2.4, 0.08, -12.4},
        {4.7, 0.11, -11.7},
        {-11.5, -0.14, -9.3},
        {-9.9, -0.10, -11.0},
        {-8.0, -0.06, -12.5},
        {-5.8, 0.0, -13.6},
        {-3.6, 0.03, -14.4},
        {-1.2, 0.05, -14.8},
        {1.2, 0.09, -14.8},
        {3.6, 0.11, -14.4},
        {5.8, 0.14, -13.6},
        {8.0, 0.16, -12.5}
      ],
      shots: [{:crane, -1}, {:low, 1}, {:line, 1}, {:last, -1}],
      boss: %{creature: 42_991, scale: 1.0, effects: []},
      strikes: [
        {-400, 39_580},
        {900, 39_596},
        {3_100, 39_579},
        {4_500, 39_580},
        {5_900, 39_596},
        {7_500, 39_579}
      ],
      real: [17_163, 33_406],
      film: BezgelorWorld.Cinematic.DungeonFinale.StormtalonsLair
    },
    1336 => %{
      tier: 3,
      center: {-18.0, -737.1, 1_006.0},
      ahead: 320,
      reach: 4.0,
      height: 10.0,
      near: [
        {-5.1, 0.52, -1.0},
        {-2.3, -0.02, -4.7},
        {0.0, -0.02, -5.2},
        {2.3, -0.02, -4.7},
        {4.1, -0.02, -3.1},
        {-6.4, 0.52, -2.2},
        {-5.3, 0.08, -4.3},
        {-3.4, -0.02, -5.9},
        {-1.2, -0.02, -6.7},
        {1.2, -0.02, -6.7},
        {3.4, -0.02, -5.9},
        {5.3, -0.02, -4.3}
      ],
      far: [
        {-7.7, 0.08, -3.8},
        {-6.4, 0.08, -5.8},
        {-4.6, -0.02, -7.3},
        {-2.4, -0.08, -8.3},
        {0.0, -0.06, -8.6},
        {2.4, -0.02, -8.3},
        {4.6, -0.02, -7.3},
        {6.4, -0.02, -5.8},
        {-7.6, 0.37, -7.7},
        {-3.5, 0.0, -10.2},
        {-1.2, -0.02, -10.7},
        {1.2, 0.0, -10.7},
        {5.7, -0.02, -9.2},
        {7.6, -0.02, -7.7}
      ],
      shots: [{:low, -1}, {:orbit, 1}, {:wide, -1}, {:last, 1}],
      # The Creature2 is 1.1 of the model.
      boss: %{creature: 53_825, scale: 0.91, effects: []},
      strikes: [
        {-200, 38_793},
        {900, 51_970},
        {3_400, 38_794},
        {4_500, 38_793},
        {5_900, 51_970},
        {7_500, 38_794}
      ],
      real: [32_531, 32_533],
      film: BezgelorWorld.Cinematic.DungeonFinale.RuinsOfKelVoreth
    },
    1263 => %{
      tier: 4,
      # On the rim, with the Terraformer behind him.
      center: {-713.0, -692.7, -419.0},
      ahead: 200,
      reach: 2.6,
      height: 6.5,
      near: [
        {-3.6, 0.0, -1.2},
        {-2.2, 0.0, -3.1},
        {0.0, 0.01, -3.8},
        {2.2, 0.01, -3.1},
        {3.6, 0.01, -1.2},
        {-4.8, 0.0, -2.4},
        {-3.3, 0.01, -4.2},
        {-1.2, 0.01, -5.3},
        {1.2, 0.01, -5.3},
        {3.3, 0.01, -4.2},
        {4.8, 0.01, -2.4},
        {5.4, 0.01, -0.1}
      ],
      far: [
        {-6.1, 0.0, -3.9},
        {-4.5, 0.01, -5.7},
        {-2.4, 0.01, -6.8},
        {0.0, 0.01, -7.2},
        {2.4, 0.01, -6.8},
        {4.5, 0.01, -5.7},
        {-7.3, 0.0, -5.9},
        {-5.6, 0.01, -7.5},
        {-3.5, 0.01, -8.7},
        {-1.2, 0.02, -9.3},
        {1.2, 0.02, -9.3},
        {3.5, 0.02, -8.7},
        {5.6, 0.02, -7.5},
        {7.3, 0.02, -5.9}
      ],
      shots: [{:orbit, -1}, {:line, 1}, {:crane, -1}, {:last, -1}],
      # The Creature2 is twice the model.
      boss: %{creature: 51_690, scale: 0.5, effects: []},
      strikes: [
        {-200, 38_458},
        {900, 38_461},
        {3_000, 38_458},
        {4_500, 38_458},
        {5_900, 38_461},
        {7_500, 38_458}
      ],
      real: [24_489, 24_895],
      film: BezgelorWorld.Cinematic.DungeonFinale.Skullcano
    },
    1271 => %{
      tier: 5,
      # On the pavement of the terrace.
      center: {4_245.0, -785.46, -3_278.0},
      ahead: 350,
      reach: 2.0,
      height: 5.5,
      near: [
        {-3.2, -0.01, -0.2},
        {-2.2, 0.01, -2.3},
        {0.0, 0.03, -3.2},
        {2.2, 0.03, -2.3},
        {3.2, 0.01, -0.2},
        {-4.6, 0.0, -1.5},
        {-3.3, 0.02, -3.5},
        {-1.2, 0.04, -4.7},
        {1.2, 0.05, -4.7},
        {3.3, 0.05, -3.5},
        {4.6, 0.03, -1.5}
      ],
      far: [
        {-2.3, 0.22, -6.2},
        {0.0, 0.07, -6.6},
        {2.3, 0.07, -6.2},
        {4.4, 0.07, -4.9},
        {5.9, 0.05, -3.0},
        {-5.5, 0.21, -6.8},
        {-1.2, 0.08, -8.7},
        {1.2, 0.09, -8.7},
        {3.5, 0.10, -8.1},
        {5.5, 0.09, -6.8},
        {7.2, 0.08, -5.1}
      ],
      shots: [{:line, -1}, {:wide, 1}, {:low, -1}, {:last, 1}],
      # Her body, outfit and sword on a Creature2 of 1.6 of the model; hers is 3.0.
      boss: %{creature: 38_218, scale: 1.875, effects: []},
      strikes: [
        {-200, 42_378},
        {900, 42_534},
        {3_300, 42_379},
        {4_500, 42_378},
        {5_900, 42_534},
        {7_500, 42_379}
      ],
      # Selene, and the Moldwood Maulers and Corrupted Veteran Swordmaidens round the terrace.
      real: [28_735, 28_736, 29_310, 29_311, 29_266, 29_267],
      film: BezgelorWorld.Cinematic.DungeonFinale.SanctuaryOfTheSwordmaiden
    },
    2980 => %{
      tier: 6,
      center: {-12_737.0, -797.1, 1_326.0},
      ahead: 40,
      reach: 3.0,
      height: 11.0,
      near: [
        {-4.2, -0.02, 0.6},
        {-3.8, 0.01, -1.7},
        {-2.3, 0.0, -3.5},
        {0.0, 0.0, -4.2},
        {2.3, -0.01, -3.5},
        {3.8, -0.03, -1.7},
        {4.2, 0.0, 0.6},
        {-5.8, 0.0, -0.7},
        {-5.0, 0.0, -3.0},
        {-3.4, -0.01, -4.7},
        {-1.2, 0.01, -5.7},
        {1.2, -0.02, -5.7},
        {3.4, -0.02, -4.7},
        {5.0, -0.03, -3.0},
        {5.8, -0.06, -0.7}
      ],
      far: [
        {-4.5, -0.02, -6.1},
        {-2.4, 0.0, -7.2},
        {0.0, -0.01, -7.6},
        {2.4, -0.03, -7.2},
        {4.5, -0.04, -6.1},
        {6.2, -0.04, -4.4},
        {-7.4, -0.02, -6.4},
        {-5.6, -0.03, -8.0},
        {-3.5, -0.01, -9.1},
        {-1.2, 0.0, -9.7},
        {1.2, -0.03, -9.7},
        {3.5, -0.05, -9.1},
        {5.6, -0.05, -8.0},
        {7.4, -0.05, -6.4},
        {8.7, -0.08, -4.4}
      ],
      shots: [{:crane, 1}, {:orbit, -1}, {:line, -1}, {:last, 1}],
      boss: %{creature: 36_472, scale: 1.5, effects: []},
      strikes: [
        {-500, 71_196},
        {800, 71_182},
        {2_900, 71_197},
        {4_300, 71_196},
        {5_700, 71_182},
        {7_300, 71_197}
      ],
      real: [61_463],
      film: BezgelorWorld.Cinematic.DungeonFinale.UltimateProtogames
    },
    3522 => %{
      tier: 7,
      # Before the cauldron. The server has nothing else in this world.
      center: {107.0, -357.5, 152.0},
      ahead: 0,
      reach: 5.0,
      height: 13.0,
      near: [
        {-6.2, 0.0, -0.1},
        {-5.7, 0.0, -2.5},
        {-4.3, 0.0, -4.4},
        {-2.3, 0.0, -5.7},
        {0.0, 0.0, -6.2},
        {2.3, 0.0, -5.7},
        {4.3, 0.0, -4.4},
        {5.7, 0.0, -2.5},
        {6.2, 0.0, -0.1},
        {-7.7, 0.0, -1.4},
        {-6.9, 0.0, -3.7},
        {-5.4, 0.0, -5.6},
        {-3.5, 0.0, -7.0},
        {-1.2, 0.0, -7.7},
        {1.2, 0.0, -7.7},
        {3.5, 0.0, -7.0},
        {5.4, 0.0, -5.6},
        {6.9, 0.0, -3.7},
        {7.7, 0.0, -1.4},
        {7.7, 0.0, 0.9}
      ],
      far: [
        {-8.1, 0.0, -5.2},
        {-6.5, 0.0, -7.0},
        {-4.6, 0.0, -8.4},
        {-2.4, 0.0, -9.3},
        {0.0, 0.0, -9.6},
        {2.4, 0.0, -9.3},
        {4.6, 0.0, -8.4},
        {6.5, 0.0, -7.0},
        {8.1, 0.0, -5.2},
        {-9.4, 0.0, -7.2},
        {-7.7, 0.0, -8.9},
        {-5.7, 0.0, -10.3},
        {-3.5, 0.0, -11.3},
        {-1.2, 0.0, -11.7},
        {1.2, 0.0, -11.7},
        {3.5, 0.0, -11.3},
        {5.7, 0.0, -10.3},
        {7.7, 0.0, -8.9},
        {9.4, 0.0, -7.2},
        {10.6, 0.0, -5.2}
      ],
      shots: [{:low, 1}, {:crane, -1}, {:orbit, 1}, {:last, 1}],
      boss: %{creature: 75_459, scale: 1.0, effects: []},
      strikes: [
        {-200, 87_944},
        {900, 88_198},
        {3_400, 87_945},
        {4_500, 87_944},
        {5_700, 88_187}
      ],
      real: [],
      film: BezgelorWorld.Cinematic.DungeonFinale.ColdbloodCitadel
    }
  }

  # Each fighter: their body (Creature2DisplayInfo, those of the client's own "[CAPTURE] Granok_M_War" and so on), where
  # they stand (`near` or `far`), what they cast before they run to another place (ms into the film) and after (ms from
  # when they are there), and by tier the
  # creature with the weapon and the armour. The spells are ones that cost nothing: a creature has no class resource, and a cast it
  # cannot pay for is refused. The weapons go from the client's letter A to G, the last two armours are the
  # raid sets it has.
  @fighters [
    warrior: %{
      body: 32_911,
      ring: :near,
      # Breaching Strikes, Smackdown, Atomic Slash; Tremor, Rive, Atomic Slash, Atomic Spear.
      before: [{-300, 32_353}, {1000, 57_978}, {2200, 87_964}],
      after: [{0, 36_227}, {900, 88_012}, {1900, 87_964}, {2900, 32_129}],
      gear: [
        {22_689, 10_235},
        {17_817, 10_522},
        {21_649, 10_196},
        {56_464, 10_025},
        {60_194, 10_207},
        {34_064, 10_537},
        {47_914, 10_441}
      ]
    },
    stalker: %{
      body: 33_101,
      ring: :near,
      # Decimate, Punish twice; Razor Storm, Punish, Maelstrom, Punish.
      before: [{-200, 48_033}, {1000, 48_584}, {2100, 48_584}],
      after: [{0, 39_561}, {900, 48_584}, {1800, 88_168}, {2800, 48_584}],
      gear: [
        {22_533, 10_013},
        {17_947, 9_964},
        {23_606, 10_194},
        {63_694, 10_031},
        {54_835, 10_135},
        {60_306, 10_533},
        {67_593, 10_183}
      ]
    },
    medic: %{
      body: 33_281,
      ring: :far,
      # Discharge, Fissure, Nullifier; Discharge, Atomize, Discharge.
      before: [{-400, 58_832}, {1100, 41_843}, {2200, 70_757}],
      after: [{0, 58_832}, {1400, 41_496}, {2100, 58_832}],
      gear: [
        {11_730, 10_142},
        {60_308, 10_185},
        {60_329, 10_138},
        {47_527, 10_188},
        {61_835, 10_190},
        {60_227, 10_402},
        {67_586, 10_532}
      ]
    },
    spellslinger: %{
      body: 32_948,
      ring: :far,
      # Flame Burst, Ignite, Quick Draw; Magnum, Chill, Ignite.
      before: [{-400, 46_690}, {700, 34_756}, {2000, 43_468}],
      after: [{0, 88_040}, {800, 43_609}, {2000, 34_756}],
      gear: [
        {11_950, 9_468},
        {19_327, 10_178},
        {59_793, 10_173},
        {17_170, 10_144},
        {63_297, 10_191},
        {31_823, 8_098},
        {67_590, 10_534}
      ]
    },
    esper: %{
      body: 33_164,
      ring: :far,
      # Telekinetic Strike, Illusionary Blades, Telekinetic Strike; Telekinetic Strike twice.
      before: [{-600, 32_893}, {900, 77_278}, {1700, 32_893}],
      after: [{0, 32_893}, {1500, 32_893}],
      gear: [
        {14_272, 9_222},
        {25_722, 10_158},
        {60_339, 10_157},
        {60_256, 10_150},
        {65_121, 9_945},
        {61_399, 9_917},
        {67_580, 10_535}
      ]
    }
  ]

  @neutral 219

  # Body to body (m).
  @apart 1.9
  # The run to another place: m/s, how far (m), when it starts, and by when all are there (ms into the film).
  @run_speed 7.0
  @run_least 2.5
  @run_most 6.5
  @run_at 3_500
  @there_at 5_000
  # Cheer and flex.
  @cheers [28, 17]

  # From the signal until the film starts: the client loads the models.
  @load_ms 5_000
  @kill_at 8_600
  @turn_at 10_300
  @turn_ms 300
  @cheer_at 10_700

  @doc "The stages by world."
  @spec stages() :: %{pos_integer() => stage()}
  def stages, do: @stages

  @doc "The stage in `world`."
  @spec stage(pos_integer()) :: stage()
  def stage(world), do: Map.fetch!(@stages, world)

  @doc "When the boss falls (ms into the film)."
  def kill_at, do: @kill_at

  @doc "From the signal until the film starts (ms)."
  def load_ms, do: @load_ms

  @doc """
  The five on a stage, placed at random: `%{class:, creature:, body:, outfit:, from:, to:, casts:}`, where `from` and `to`
  are their two places from the boss and `casts` is `[{at, spell}]` (ms into the film).
  """
  @spec take(stage()) :: [map()]
  def take(stage) do
    # In random order, so that the first to choose is not always the same.
    drawn = Enum.shuffle(@fighters)
    from = draw(drawn, fn _class, fighter -> stage[fighter.ring] end)

    to =
      draw(drawn, fn class, fighter ->
        Enum.filter(stage[fighter.ring], &run?(stage, from[class], &1))
      end)

    for {class, fighter} <- @fighters do
      {creature, outfit} = Enum.at(fighter.gear, stage.tier - 1)
      late = :rand.uniform(300)

      %{
        class: class,
        creature: creature,
        body: fighter.body,
        outfit: outfit,
        from: from[class],
        to: to[class] || from[class],
        casts:
          for({at, spell} <- fighter.before, do: {at + late, spell}) ++
            for({at, spell} <- fighter.after, do: {@there_at + at + late, spell})
      }
    end
  end

  # A place for each, `%{class => place}`, none within a body of another. One who finds none has none.
  defp draw(fighters, places) do
    Enum.reduce(fighters, %{}, fn {class, fighter}, taken ->
      free =
        Enum.filter(places.(class, fighter), fn place ->
          Enum.all?(taken, fn {_, other} -> apart(place, other) >= @apart end)
        end)

      if free == [], do: taken, else: Map.put(taken, class, Enum.random(free))
    end)
  end

  # A run worth seeing, and not through the boss.
  defp run?(stage, {x, _, z} = from, {to_x, _, to_z} = to) do
    apart(from, to) >= @run_least and apart(from, to) <= @run_most and
      Enum.all?([0.25, 0.5, 0.75], fn part ->
        apart({x + (to_x - x) * part, 0.0, z + (to_z - z) * part}, {0.0, 0.0, 0.0}) >=
          stage.reach + 0.5
      end)
  end

  defp apart({x, _, z}, {to_x, _, to_z}), do: :math.sqrt((x - to_x) ** 2 + (z - to_z) ** 2)

  @doc "The point `{right, up, ahead}` of the boss, as the fighters look at it."
  @spec place(stage(), {number(), number(), number()}) :: {float(), float(), float()}
  def place(stage, from_boss) do
    {x, y, z} = stage.center
    {dx, dy, dz} = turned(stage, from_boss)
    {x + dx, y + dy, z + dz}
  end

  @doc "The direction `{right, up, ahead}` in the world."
  @spec turned(stage(), {number(), number(), number()}) :: {float(), float(), float()}
  def turned(stage, {right, up, ahead}) do
    angle = stage.ahead * :math.pi() / 180
    {sin, cos} = {:math.sin(angle), :math.cos(angle)}
    {-cos * right + sin * ahead, up / 1, sin * right + cos * ahead}
  end

  @impl true
  def on_signal(name, _data, ctx) when name in ["endboss", "endboss_off"] do
    {world, _} = Context.zone(ctx)
    stage = stage(world)
    if name == "endboss", do: start(stage), else: clear(stage) ++ real_boss(stage, false)
  end

  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  def on_timer(:cinematic, film, _ctx), do: [{:cinematic, :players, film}]

  def on_timer({:cast, who, _}, {spell, target}, _ctx),
    do: [{:cast, tagged(who), spell, tagged(target), visual_only: true}]

  def on_timer(:kill, _data, _ctx),
    do: [
      {:stop_casting, tagged(:boss)},
      {:set_flags, tagged(:boss), %{invulnerable: false}},
      {:kill, tagged(:boss)}
    ]

  def on_timer({:turn, who}, point, _ctx), do: [{:face, tagged(who), point, @turn_ms}]
  def on_timer({:run, who}, to, _ctx), do: [{:move_to, tagged(who), to, @run_speed}]

  def on_timer({:cheer, who}, _data, _ctx),
    do: [{:emote, tagged(who), Enum.random(@cheers), :silent}]

  def on_timer(_name, _data, _ctx), do: :ok

  defp start(stage) do
    fighters = take(stage)
    camera = place(stage, BezgelorWorld.Cinematic.DungeonFinale.last_place(stage))

    clear(stage) ++
      for(id <- stage.real, do: {:hide_from, :players, {:creature_id, id}}) ++
      real_boss(stage, true) ++
      boss(stage) ++
      Enum.flat_map(fighters, &fighter(stage, &1, camera)) ++
      for {at, spell} <- stage.strikes do
        {:timer, {:cast, :boss, at}, @load_ms + at, {spell, Enum.random(fighters).class}}
      end ++
      [{:timer, :cinematic, @load_ms, stage.film}, {:timer, :kill, @load_ms + @kill_at}]
  end

  defp clear(stage) do
    [{:cancel_timers}] ++
      for(who <- [:boss | Keyword.keys(@fighters)], do: {:despawn, tagged(who)}) ++
      for(id <- stage.real, do: {:show_to, :players, {:creature_id, id}})
  end

  # The dungeon's own boss stands there unseen; it is not to attack the players who watch.
  defp real_boss(stage, passive?),
    do: for(id <- stage.real, do: {:set_flags, {:creature_id, id}, %{passive: passive?}})

  defp boss(%{boss: boss} = stage) do
    [
      {:spawn, boss.creature, stage.center,
       tag: :boss,
       yaw: yaw(stage.center, place(stage, {0.0, 0.0, -10.0})),
       scale: boss.scale,
       faction: @neutral,
       keep_height: true,
       scenery: true},
      {:set_flags, tagged(:boss), %{invulnerable: true, passive: true, stationary: true}}
      | for(effect <- boss.effects, do: {:visual_effect, tagged(:boss), effect})
    ]
  end

  defp fighter(stage, fighter, {x, _, z}) do
    who = fighter.class
    from = place(stage, fighter.from)
    {_, y, _} = to = place(stage, fighter.to)

    [
      {:spawn, fighter.creature, from,
       tag: who,
       yaw: yaw(from, stage.center),
       faction: @neutral,
       display_info: fighter.body,
       outfit_info: fighter.outfit,
       keep_height: true,
       scenery: true},
      {:set_flags, tagged(who), %{invulnerable: true, passive: true, stationary: true}},
      {:timer, {:run, who}, @load_ms + @run_at + :rand.uniform(400), to},
      {:timer, {:turn, who}, @load_ms + @turn_at + :rand.uniform(300), {x, y, z}},
      {:timer, {:cheer, who}, @load_ms + @cheer_at + :rand.uniform(500)}
      | for(
          {at, spell} <- fighter.casts,
          do: {:timer, {:cast, who, at}, @load_ms + at, {spell, :boss}}
        )
    ]
  end

  defp tagged(who), do: {:spawned, who}

  defp yaw({x, _, z}, {to_x, _, to_z}), do: :math.atan2(x - to_x, z - to_z)
end
