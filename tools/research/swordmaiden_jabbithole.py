#!/usr/bin/env python3
"""Sanctuary of the Swordmaiden: places from the retail sightings of the Jabbithole archive.

The research pass (tools/research/sanctuary.py, docs/dungeons/sanctuary-of-the-swordmaiden.md) put the
dungeon's trash and objects on rings around the anchors of their objectives, because no client table
holds their places. The Jabbithole addon (2014 to 2016) logged where its users saw each creature: the
archive's `coordinates` table keeps one row per creature and place, x, y and z in whole metres, the
height cut toward zero (so 0.5 m lower here), no rotation. Its creature ids are the Datacube's
(https://datacube.nexus/#/creatures/<id>).

This tool patches apps/bezgelor_data/priv/data/instances/sanctuary-of-the-swordmaiden.json in place
(sanctuary.py is not rerun for the places):

  * the start is WorldLocation2 16348, with the "Exit the Sanctuary" portal (52412) behind it;
  * Selene and the exit portal in her room stand on her floor;
  * the trash packs stand where retail players met them (PACKS): the leader on the most-seen place of
    its kind within SITE_RADIUS of the site, the members on the next most-seen places of theirs (a ring
    of 3 m around the leader where the archive has too few);
  * the Temple's trash stands where two recordings after the Free-to-Play rework show it (VIDEO_PLACES);
  * the patrols walk the client's own ways (PATROLS, Spline2), and so do two minibosses (BOSS_PATROLS);
  * the Approach, the Moldwood and the terrace have the creatures and places a community tester noted in retail (TESTER_PLACES, TESTER_EITHER);
  * the datacubes and journals stand on their sightings (DATACUBES);
  * the objects of the optional objectives (Totems of Flame, Tech Clusters) stand on their sightings;
  * every spawn of the Moldwood Corruption has phase 2 and every spawn of the Temple of the Life-Speaker
    phase 3: a run has one of the two wings, and the map script brings in the one it drew;
  * the door of Selene's room is bound to the map's prop.

Input: an extract of the archive for the dungeon (made on a machine with the archive; not part of this
repository), a JSON with `creatures` (the archive's creatures rows by id) and `sightings` (its
coordinates rows of those creatures, `loc` the creature).

    python3 -I tools/research/swordmaiden_jabbithole.py EXTRACT.json CLIENT_DATA

CLIENT_DATA is the folder of the extracted client tables (Spline2.json, Spline2Node_part*.json).

Python 3.8+ standard library only.
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..')
DOC_PATH = os.path.join(ROOT, 'apps', 'bezgelor_data', 'priv', 'data', 'instances', 'sanctuary-of-the-swordmaiden.json')
sys.path.insert(0, os.path.join(HERE, '..', 'provenance'))
from canon import canonicalise  # noqa: E402

ARCHIVE = ('the retail sightings of the Jabbithole archive (its coordinates table: x, y, z of each sighting in whole '
           'metres, the height cut toward zero, so 0.5 m lower here; no rotation)')
GUIDE = 'https://wildstaronline-archive.fandom.com/wiki/Sanctuary_of_the_Swordmaiden'
SAME_PLACE = 3.0
SITE_RADIUS = 15.0
N = 'normal'
V = 'veteran'
HUB, MOLDWOOD, TEMPLE = 0, 2, 3
WING = {MOLDWOOD: 'the Moldwood Corruption', TEMPLE: 'the Temple of the Life-Speaker'}

# archive name -> (Creature2 normal, veteran, faction)
TRASH = {
    'Zealous Battlemaiden': (28580, 28585, 1306), 'Zealous Clawsister': (28612, 28613, 1306),
    'Zealous Lifesinger': (28646, 28647, 1306), 'Silent Predator': (28660, 28661, 1306),
    'Moldwood Skurge Tactician': (28878, 28892, 978), 'Moldwood Skurge Slasher': (28929, 28930, 978),
    'Blighted Moldwood Crawler': (41203, 41204, 978), 'Moldwood Corruptor': (30208, 30209, 978),
    'Moldwood Peep': (29804, 29805, 978), 'Moldwood Gorger': (43138, 43139, 978),
    'Moldwood Mauler': (29310, 29311, 978), 'Corrupted Veteran Swordmaiden': (29266, 29267, 978),
    'Corrupted Elder Priestess': (29222, 29223, 978), 'Corrupted Deathbringer': (29303, 29304, 978),
    'Corrupted Predator': (41214, 41215, 978), 'Corrupted Deathsting Swarmer': (29248, 29249, 978),
    'Corrupted Deathsting Hive Defender': (29251, 29252, 978), 'Lifeweaver Soulbinder': (28795, 28796, 978),
    'Lifeweaver Initiate': (28665, 28666, 978), 'Lifeweaver Warcaller': (28780, 28781, 978),
    'Corrupted Terrorantula': (28801, 28829, 978),
}
BM, CS, LS, SP = 'Zealous Battlemaiden', 'Zealous Clawsister', 'Zealous Lifesinger', 'Silent Predator'
TAC, SLA, CRA, COR = 'Moldwood Skurge Tactician', 'Moldwood Skurge Slasher', 'Blighted Moldwood Crawler', 'Moldwood Corruptor'
PEEP, GOR, MAU = 'Moldwood Peep', 'Moldwood Gorger', 'Moldwood Mauler'
SWM, PRI, DEA, PRE = 'Corrupted Veteran Swordmaiden', 'Corrupted Elder Priestess', 'Corrupted Deathbringer', 'Corrupted Predator'
SWA, HIV = 'Corrupted Deathsting Swarmer', 'Corrupted Deathsting Hive Defender'
BIN, INI, WAR, SPI = 'Lifeweaver Soulbinder', 'Lifeweaver Initiate', 'Lifeweaver Warcaller', 'Corrupted Terrorantula'

# (pack id, phase, site x, z, leader, members): the sites are dense spots of the archive's sightings; which kinds
# stand together is read off the kinds seen at the site, how many of each is a guess.
PACKS = [
    # Sanctuary's Approach, from the start to Shallaos and on to the hub.
    ('ssm-approach-9', HUB, 4250, -3771, LS, [BM, BM]),
    # The paths around the Inner Sanctum.
    ('ssm-hub-1', HUB, 4361, -3480, MAU, []),
    ('ssm-hub-3', HUB, 4085, -3197, MAU, []),
    ('ssm-hub-4', HUB, 4156, -3155, MAU, []),
    ('ssm-hub-5', HUB, 4018, -3462, MAU, []),
    ('ssm-hub-11', HUB, 4376, -3544, SWM, []),
    # Moldwood Corruption.
    ('ssm-moldwood-3', MOLDWOOD, 3867, -3264, COR, [COR]),
    ('ssm-moldwood-7', MOLDWOOD, 3751, -3181, COR, []),
    ('ssm-moldwood-8', MOLDWOOD, 3713, -3230, TAC, [SLA]),
    ('ssm-moldwood-12', MOLDWOOD, 3580, -3259, COR, [COR]),
    ('ssm-moldwood-13', MOLDWOOD, 3368, -3335, PEEP, [PEEP]),
    ('ssm-moldwood-15', MOLDWOOD, 3370, -3530, PEEP, [PEEP]),
    ('ssm-moldwood-16', MOLDWOOD, 3460, -3465, PEEP, [PEEP]),
    ('ssm-moldwood-17', MOLDWOOD, 3482, -3557, COR, []),
    ('ssm-moldwood-18', MOLDWOOD, 3350, -3343, GOR, []),
    ('ssm-moldwood-19', MOLDWOOD, 3383, -3531, GOR, []),
    ('ssm-moldwood-20', MOLDWOOD, 3460, -3478, GOR, []),
    # Lifeweaver Terrace.
    ('ssm-terrace-1', HUB, 4217, -2868, BIN, []),
    ('ssm-terrace-2', HUB, 4097, -2765, BIN, [INI]),
    ('ssm-terrace-12', HUB, 4335, -2613, SPI, []),
    ('ssm-terrace-13', HUB, 4244, -2534, SPI, []),
]

# (pack id, phase, Spline2, leader, members, seen): the client's Spline2 table holds 73 ways for the map (worldId 1271).
# It does not name the unit of a way; `seen` True: the kinds are those whose sightings lie along it (within 5 m, spread over
# its length), False: too few or none, the kinds are those of its mirror image or its surroundings (guess).
PATROLS = [
    ('ssm-approach-3', HUB, 12395, CS, [SP, SP], True),
    ('ssm-approach-10', HUB, 12398, CS, [SP, SP], True),
    ('ssm-approach-5', HUB, 13318, BM, [LS], True),
    ('ssm-approach-11', HUB, 13317, BM, [LS], False),
    ('ssm-approach-12', HUB, 16642, BM, [LS], True),
    ('ssm-approach-13', HUB, 16641, CS, [SP, SP], False),
    ('ssm-approach-14', HUB, 12399, CS, [SP, SP], True),
    ('ssm-approach-15', HUB, 12400, CS, [SP, SP], True),
    ('ssm-hub-2', HUB, 12436, MAU, [], True),
    ('ssm-hub-6', HUB, 12431, SWM, [SWM], True),
    ('ssm-hub-7', HUB, 12433, SWM, [SWM], True),
    ('ssm-hub-8', HUB, 12435, SWM, [SWM], True),
    ('ssm-hub-9', HUB, 12429, SWM, [SWM], True),
    ('ssm-hub-10', HUB, 12437, SWM, [], False),
    ('ssm-hub-12', HUB, 12430, SWM, [], True),
    ('ssm-hub-13', HUB, 12432, SWM, [], False),
    ('ssm-hub-14', HUB, 12434, SWM, [], False),
    ('ssm-moldwood-2', MOLDWOOD, 13321, CRA, [CRA, CRA], True),
    ('ssm-moldwood-22', MOLDWOOD, 13323, TAC, [SLA], True),
    ('ssm-moldwood-6', MOLDWOOD, 12405, CRA, [CRA, CRA], False),
    ('ssm-moldwood-4', MOLDWOOD, 12406, CRA, [CRA], True),
    ('ssm-moldwood-10', MOLDWOOD, 12407, CRA, [], True),
    ('ssm-moldwood-23', MOLDWOOD, 12408, COR, [COR], True),
    ('ssm-moldwood-14', MOLDWOOD, 12409, TAC, [SLA], True),
    ('ssm-moldwood-9', MOLDWOOD, 13324, TAC, [SLA], True),
    ('ssm-moldwood-24', MOLDWOOD, 13325, TAC, [SLA], True),
    ('ssm-moldwood-25', MOLDWOOD, 16892, SPI, [SPI, SPI], True),
    ('ssm-temple-2', TEMPLE, 12423, HIV, [SWA], False),
    ('ssm-temple-25', TEMPLE, 12426, DEA, [PRE, PRE], False),
    ('ssm-terrace-14', TEMPLE, 16914, SPI, [SPI, SPI], True),
    ('ssm-terrace-3', HUB, 13338, WAR, [], True),
    ('ssm-terrace-5', HUB, 13332, WAR, [], True),
    ('ssm-terrace-15', HUB, 21355, WAR, [], True),
    ('ssm-terrace-4', HUB, 21356, BIN, [], True),
]
# Seen in retail by a community tester: which kinds and how many walk these, side by side.
TESTER_PATROLS = {'ssm-moldwood-6', 'ssm-approach-3', 'ssm-approach-10', 'ssm-approach-5', 'ssm-approach-11', 'ssm-approach-15', 'ssm-approach-13',
                  'ssm-moldwood-2',
                  'ssm-moldwood-22', 'ssm-moldwood-25', 'ssm-terrace-4'}
# Places of a community tester (/loc in game: x, y, z, yaw in degrees), the Approach, the Moldwood and the terrace as they are in retail. A pack pulls
# together. `(pack id or None, phase, [(name, x, y, z, yaw), ...])`
TESTER = 'a community tester\'s in-game place (/loc) of retail\'s'
SIDE = 5.0


def trio(x, y, z, yaw, leader=CS, member=SP):
    """A leader, a Clawsister if none is named, with a Predator 5 m to each side."""
    a = math.radians(yaw)
    out = [(leader, x, y, z, yaw)]
    for side in (SIDE, -SIDE):
        out.append((member, round(x + side * math.cos(a), 2), y, round(z - side * math.sin(a), 2), yaw))
    return out


def three(name, x, y, z, yaw):
    """Three of a kind a little apart: one on the place, two 4 m to its sides and 3 m behind (the distances are guesses)."""
    a = math.radians(yaw)
    return [(name, x, y, z, yaw)] + [(name, round(x + s * math.cos(a) + 3 * math.sin(a), 2), y,
                                      round(z - s * math.sin(a) + 3 * math.cos(a), 2), yaw) for s in (4.0, -4.0)]


def two(name, x, y, z, yaw):
    """Two of a kind side by side, 2 m to each side of the place (the distance is a guess)."""
    a = math.radians(yaw)
    return [(name, round(x + s * math.cos(a), 2), y, round(z - s * math.sin(a), 2), yaw) for s in (2.0, -2.0)]


def wasps(x, y, z, yaw):
    """A Hive Defender and three Swarmers, as the Temple's other groups of four Deathstings: he on the place, two of them
    beside him as in `three`, the last 6 m behind (the tester named four; who stands where is a guess)."""
    a = math.radians(yaw)
    return [(HIV, x, y, z, yaw)] + three(SWA, x, y, z, yaw)[1:] + [
        (SWA, round(x + 6 * math.sin(a), 2), y, round(z + 6 * math.cos(a), 2), yaw)]


TESTER_PLACES = [
    ('ssm-approach-20', HUB, trio(4167.57, -841.06, -4157.41, -124.64)),
    (None, HUB, [(CS, 4157.54, -840.99, -4128.91, 83.69)]),
    ('ssm-approach-21', HUB, trio(4165.01, -841.10, -4100.33, -37.28)),
    ('ssm-approach-22', HUB, trio(4329.07, -841.07, -4107.96, -8.24)),
    (None, HUB, [(CS, 4362.90, -841.20, -4120.45, -109.40)]),
    (None, HUB, [(CS, 4344.62, -824.33, -3993.23, 42.90)]),
    (None, HUB, [(SP, 4342.50, -824.33, -4002.51, 175.62)]),
    (None, HUB, [(SP, 4336.51, -824.30, -3995.56, -78.97)]),
    ('ssm-approach-23', HUB, [(CS, 4088.85, -814.57, -3990.09, -96.35), (SP, 4100.78, -813.14, -3965.42, 6.16),
                         (SP, 4125.86, -812.99, -3978.42, 40.40)]),
    ('ssm-approach-24', HUB, [(CS, 4430.41, -814.84, -4000.59, 78.04), (SP, 4402.11, -813.47, -3971.99, -20.66),
                         (SP, 4423.30, -812.38, -3959.29, -21.55)]),
    ('ssm-moldwood-26', MOLDWOOD, three(CRA, 3955.05, -784.08, -3667.64, 102.51)),
    ('ssm-moldwood-27', MOLDWOOD, three(CRA, 3882.09, -784.08, -3601.43, -9.51)),
    ('ssm-moldwood-28', MOLDWOOD, three(CRA, 3493.08, -788.77, -3131.64, 47.41)),
    ('ssm-moldwood-29', MOLDWOOD, [(TAC, 3571.38, -802.74, -3217.49, -121.81), (SLA, 3571.98, -803.04, -3232.62, -96.50)]),
    ('ssm-moldwood-30', MOLDWOOD, [(TAC, 3355.55, -766.92, -3408.27, 3.56), (SLA, 3353.92, -770.41, -3422.71, 177.68)]),
    # On to the Lifeweaver Terrace, and the terrace.
    ('ssm-moldwood-31', MOLDWOOD, two(COR, 3846.78, -791.25, -3004.96, -75.22)),
    (None, MOLDWOOD, [(SPI, 3915.96, -791.46, -2898.03, 138.86)]),
    (None, MOLDWOOD, [(SPI, 3932.14, -793.20, -2896.22, 22.81)]),
    (None, MOLDWOOD, [(SPI, 3943.70, -790.01, -2908.16, 0.65)]),
    (None, HUB, [(SPI, 4102.11, -804.52, -2871.32, -96.70)]),
    (None, HUB, [(SPI, 4124.24, -804.63, -2870.46, 87.38)]),
    (None, HUB, [(INI, 4193.78, -808.58, -2864.91, -14.79)]),
    (None, HUB, [(INI, 4243.62, -807.93, -2863.07, 10.50)]),
    ('ssm-terrace-16', HUB, [(INI, 4253.10, -792.76, -2750.24, 65.12), (BIN, 4254.46, -792.74, -2757.38, 72.77)]),
    (None, HUB, [(INI, 4235.40, -795.15, -2669.48, 140.88)]),
    (None, HUB, [(INI, 4251.94, -795.33, -2648.13, 143.56)]),
    ('ssm-terrace-17', HUB, [(BIN, 4312.33, -781.93, -2535.86, -135.19), (INI, 4306.97, -781.10, -2532.18, 16.44),
                             (INI, 4295.92, -781.14, -2528.83, -0.12)]),
    ('ssm-terrace-18', HUB, three(SPI, 4198.54, -792.58, -2709.83, 10.51)),
    (None, HUB, [(WAR, 4238.50, -779.07, -2590.54, -52.72)]),
    ('ssm-terrace-19', HUB, two(SPI, 4184.95, -778.48, -2537.10, -168.77)),
    ('ssm-terrace-20', HUB, three(SPI, 4157.57, -777.04, -2616.65, -33.81)),
    (None, HUB, [(INI, 4121.62, -777.93, -2598.64, -108.68)]),
    (None, HUB, [(INI, 4131.26, -779.75, -2553.88, -70.05)]),
    (None, HUB, [(BIN, 4122.60, -781.17, -2574.77, -77.66)]),
    # (three in a retail video, too far off to tell which: the archive has Corrupted Deathbringers and Predators there, 14 to
    # 30 m off, and no other trash within 60 m, as at the mirror image on the Temple's side)
    ('ssm-moldwood-32', MOLDWOOD, trio(4036.46, -808.31, -3683.60, 1.23, DEA, PRE)),
    ('ssm-moldwood-33', MOLDWOOD, two(COR, 3703.71, -799.96, -3329.43, -126.15)),
    ('ssm-moldwood-34', MOLDWOOD, three(CRA, 3666.77, -804.65, -3276.73, 126.03)),
    ('ssm-moldwood-35', MOLDWOOD, three(CRA, 3570.35, -805.79, -3148.24, 108.65)),
    ('ssm-moldwood-17', MOLDWOOD, [(COR, 3483.89, -736.70, -3572.59, -63.22)]),
    # The Temple, and on from it to the Lifeweaver Terrace.
    ('ssm-temple-10', TEMPLE, trio(4614.05, -807.14, -3582.46, 145.95, DEA, PRE)),
    ('ssm-temple-19', TEMPLE, [(SWA, 4810.05, -788.02, -3163.47, 156.20)]),
    ('ssm-temple-26', TEMPLE, wasps(4702.45, -804.32, -2998.29, -127.49)),
    ('ssm-terrace-21', TEMPLE, three(SPI, 4537.33, -802.93, -2891.92, 106.73)),
    ('ssm-terrace-22', TEMPLE, three(SPI, 4487.73, -805.10, -2923.49, 60.75)),
    ('ssm-terrace-10', HUB, three(SPI, 4296.58, -803.01, -2835.01, 90.51)),
]
# A Battlemaiden or a Lifesinger, by lot (the map script): both stand in phase EITHER, which no event phase brings.
EITHER = 4
TESTER_EITHER = [
    (4277.87, -841.00, -4085.66, 23.32), (4237.51, -841.09, -4084.67, -6.12), (4184.98, -822.24, -3999.23, 22.72),
    (4165.38, -821.08, -3994.08, -52.26), (4138.67, -793.56, -3857.74, -52.05), (4155.79, -793.54, -3834.99, -37.95),
    (4336.07, -792.21, -3904.27, -99.25),
]
# Rows of four Chimes (52378 / 71126 "Basepop - Chime"), the first and the last of each by a community tester (/loc: x, y,
# z, yaw), the other two evenly between them. The fourth row is the third 17 m further south (+z).
CHIMES = [
    ((4152.11, -793.17, -3917.55, -51.81), (4163.41, -794.61, -3902.64, -53.60)),
    ((4125.68, -793.67, -3907.48, -57.18), (4143.64, -793.99, -3886.51, -50.02)),
    ((4246.43, -823.68, -4021.99, 6.71), (4274.83, -823.92, -4023.57, 10.96)),
    ((4246.43, -823.68, -4004.99, 6.71), (4274.83, -823.92, -4006.57, 10.96)),
    ((4383.94, -794.26, -3904.71, 58.41), (4372.21, -793.76, -3885.25, 58.41)),
    ((4367.80, -792.93, -3918.06, -127.58), (4353.64, -792.28, -3898.35, -127.81)),
]
# archive name -> (Creature2, phase, place): the lore the dungeon holds. The archive saw each at one place, two at two:
# there the one it saw last (for the Song the first, the second is the entrance itself).
DATACUBES = {
    'DATACUBE: The Laws of the Sword': (62382, HUB, 4234, -4183),
    'DATACUBE: A Place Where No Fire Shall Burn': (62383, TEMPLE, 4892, -3319),
    'DATACUBE: Kingdom of the Goddess of Life': (62384, MOLDWOOD, 3649, -3470),
    'DATACUBE: Servants of the Grove Guardian': (62385, HUB, 4077, -2752),
    'DATACUBE: The Edge Between Strength and Oblivion': (62386, HUB, 4226, -3363),
    'MY LEGS!': (60333, HUB, 4356, -3398),
    'Corruption in Hive-Mind Insects: A Hypothesis': (60362, TEMPLE, 4702, -3364),
    'Darkspeaker Diary': (60363, TEMPLE, 5082, -3307),
    "I'm Being Watched": (60364, MOLDWOOD, 3498, -3556),
    'Hunting the Ravager': (60365, MOLDWOOD, 3625, -3059),
    'Song of the Lifeweavers': (60366, HUB, 4082, -2779),
}
# In-game places for some of them: (x, y, z, yaw).
DATACUBE_LOC = {'DATACUBE: The Laws of the Sword': (4234.59, -836.99, -4182.03, -97.11)}

# The minibosses whose sightings lie along a whole way.
BOSS_PATROLS = {'ssm-guardian': 12413, 'ssm-dareia': 13339}
PATROL_SPEED = 3.0

# (id prefix, archive name, Creature2, objective, phase, what, places the archive lacks: x, y, z, why)
OBJECTS = [
    ('ssm-tech', 'Lifeweaver Tech Cluster', 43171, 496, HUB, 'e496 "Sabotage Lifeweaver Tech Clusters" (TG5755)', []),
    ('ssm-totem', 'Torine Totem of Flame', 43173, 499, TEMPLE, 'e499 "Destroy Torine Totems of Flame" (TG5756)',
     [((4817.0, -785.5, -3460.0), 'a Corrupted Elder Priestess was seen here, so it is floor'),
      ((4960.0, -780.5, -3446.0), 'a Corrupted Elder Priestess was seen here, so it is floor'),
      ((4828.0, -789.5, -3178.0), 'a Corrupted Elder Priestess was seen here, so it is floor')]),
]
TOTEMS = 8  # objective 499's count (derived)
# The air orbs that throw a player over the gaps between the platforms of the hub. (video, second it is jumped into, the
# way over the gap (x, z, x, z), [(metres along it, height)]): the way is the player's, measured by laying the recording's
# minimap over the zone map (about 5 m), the gaps on it are those of the client's platforms (collision meshes of
# Map/TorineDungeon). A gap has one orb or a row of two or three (as in the recordings): the first a few metres off the edge and
# about 3 m under it (a community tester's estimate in the client), in the way of whoever walks or jumps off it, the next ones
# where the throw of the one before passes (9 to 12 m higher). The three up to the relic holders have
# 30 m to climb with three throws of 10: they hang where the throws still clear the rim, walking or jumping off.
RUN_A, RUN_E, RUN_F = '4IhmjnZMPHM', '5E-aCD8zy0k', '0FZhfBwTlug'
ORBS = [
    (RUN_A, 1342, (4243, -2985, 4243, -3037), [(4, -823)]),
    (RUN_A, 1357, (4250, -3095, 4282, -3147), [(21, -823), (33, -812)]),
    (RUN_E, 2377, (4322, -3147, 4357, -3127), [(23, -804)]),
    (RUN_E, 2388, (4427, -3117, 4467, -3147), [(6, -823), (24, -813)]),
    (RUN_E, 2396, (4482, -3182, 4480, -3227), [(9, -821), (20, -810)]),
    (RUN_E, 2408, (4538, -3257, 4505, -3300), [(9, -817), (27, -807)]),
    (RUN_E, 2426, (4487, -3357, 4477, -3402), [(13, -812), (29, -802)]),
    (RUN_E, 2440, (4462, -3447, 4427, -3482), [(6, -806)]),
    (RUN_E, 2447, (4412, -3487, 4377, -3482), [(14, -815)]),
    (RUN_E, 2454, (4372, -3502, 4377, -3537), [(11, -811)]),
    (RUN_E, 2464, (4350, -3572, 4307, -3537), [(9, -817), (27, -807)]),
    (RUN_E, 2472, (4302, -3547, 4272, -3572), [(6, -826)]),
    (RUN_E, 2504, (4258, -3545, 4252, -3492), [(27, -818), (39, -807), (50, -798)]),
    (RUN_A, 1417, (4212, -3177, 4152, -3217), [(8, -811), (26, -801)]),
    (RUN_F, 826, (4184, -3110, 4140, -3100), [(18, -821)]),
    (RUN_A, 1465, (4072, -3157, 4077, -3192), [(5, -832), (15, -821)]),
    (RUN_F, 822, (4211, -3085, 4184, -3110), [(15, -823), (20, -815)]),
]
# The four relic holders of the hub, in a row 7 m apart: their sightings in the archive (x, y, z).
RELIC_HOLDERS = [(4159.0, -787.0, -3430.0), (4159.0, -787.0, -3438.0), (4159.0, -787.0, -3445.0), (4159.0, -787.0, -3452.0)]
RELIC_HOLDER_PROPS = [2578485, 2578486, 2578487, 2578488]
# The Soul Spores (70947) came with free-to-play, after the archive. Retail's lay on open ground, away from the Gorgers
# (https://youtu.be/5E-aCD8zy0k?t=1041): the first where the tester put it, the others 20 to 24 m from their Gorgers, where
# the archive saw a creature walk (guess).
TESTER_SPORES = {'ssm-moldwood-18-1'}
SPORES = {'ssm-moldwood-18-1': (3473.88, -771.21, -3351.12), 'ssm-moldwood-19-1': (3321.0, -745.5, -3460.0),
          'ssm-moldwood-20-1': (3416.0, -789.5, -3238.0)}
# A Gorger is drawn with the model of a prop of the map (display 27901, PRP_Strain_Spawner_000), and each sighting is the
# whole metres of such a prop's place. (prop id, place, yaw in degrees), of Map/TorineDungeon's area files; scale 0.8 (derived).
GORGER_PROPS = {'ssm-moldwood-18-1': (2348207, (3350.577, -770.68, -3343.347), -93.88),
                'ssm-moldwood-19-1': (2348199, (3383.6, -741.71, -3531.551), -140.02),
                'ssm-moldwood-20-1': (2348202, (3460.415, -740.174, -3478.816), 21.55)}
BOSS_PHASE = {'ssm-skash': MOLDWOOD, 'ssm-torian': MOLDWOOD, 'ssm-khalee': MOLDWOOD, 'ssm-ravager': MOLDWOOD,
                  'ssm-rayna': TEMPLE, 'ssm-moldjaw': TEMPLE, 'ssm-dareia': TEMPLE, 'ssm-demon': TEMPLE}
WINGS = ('Free-to-play left one wing out of a run (reference, https://wildstar.fandom.com/wiki/Patch_09/29/2015 and six '
         'recorded runs, docs/dungeons/sanctuary-of-the-swordmaiden.md)')


def sightings(extract):
    by_name = {}
    for s in extract['sightings']:
        c = extract['creatures'][s['loc']]
        by_name.setdefault(c['name'], []).append(((int(s['x']), int(s['y']) - 0.5, int(s['z'])), int(c['id'])))
    return by_name


def flat(a, b):
    return math.hypot(a[0] - b[0], a[2] - b[2])


def places(points):
    """One place per group of sightings within SAME_PLACE, the most-seen point of the group."""
    left, out = list(points), []
    while left:
        counts = [sum(1 for q in left if flat(p[0], q[0]) <= SAME_PLACE) for p in left]
        i = max(range(len(left)), key=lambda k: (counts[k], -left[k][0][0], -left[k][0][2]))
        p = left[i]
        out.append((p[0], counts[i], p[1]))
        left = [q for q in left if flat(p[0], q[0]) > SAME_PLACE]
    return sorted(out, key=lambda t: (t[0][2], t[0][0]))


def where(pos, seen, jh_id):
    return ('%s: %d sighting(s) at this place, Datacube https://datacube.nexus/#/creatures/%d' % (ARCHIVE, seen, jh_id))


def phased(spawn, phase):
    spawn.pop('phase', None)
    if phase:
        spawn['phase'] = phase
        spawn['basis'] = spawn['basis'].split(' Phase:')[0] + ' Phase: only in a run that has %s. %s.' % (WING[phase], WINGS)
    return spawn


# The Temple's trash as two recordings after the Free-to-Play rework show it: both have the same groups on their minimap, which
# draws every hostile as a red dot. The places are those dots, the recording's minimap laid over the zone map (about 5 m); the
# heights are the client's floor there. The archive's sightings are all from before the rework and show a few groups more, on the
# short way past the Demon, where these recordings have nobody (4840/-3209, 4905/-3197, 4951/-3186).
# `(pack id or None, yaw, how the kinds are known, [(name, x, y, z), ...])`
RUN_C, RUN_D = 'https://youtu.be/GraHN30eqZ8?t=%d', 'https://youtu.be/nH_xsLjS108?t=%d'
NAMED, NEAR, GUESSED = 'reference', 'derived', 'guess'
VIDEO_PLACES = [
    # The way from the hub.
    ('ssm-temple-15', 90.0, NAMED, 'the name plates read Corrupted Predator (%s); its Deathbringer is a guess' % (RUN_C % 280),
     [(DEA, 4504, -807.2, -3742), (PRE, 4512, -806.8, -3740), (PRE, 4508, -805.1, -3746), (PRE, 4500, -806.3, -3746)]),
    ('ssm-temple-16', 90.0, NAMED, 'a Swarmer and a Hive Defender are named (%s), which is how many is a guess' % (RUN_C % 450),
     [(HIV, 4655, -809.5, -3683), (SWA, 4658, -809.5, -3703), (SWA, 4669, -809.5, -3695), (SWA, 4654, -809.5, -3673)]),
    ('ssm-temple-3', 45.0, NAMED, 'the name plates read three Swarmers and a Hive Defender (%s)' % (RUN_C % 480),
     [(HIV, 4661, -807.4, -3511), (SWA, 4656, -807.2, -3525), (SWA, 4652, -805.9, -3497), (SWA, 4664, -807.0, -3506)]),
    # The first court.
    ('ssm-temple-1', 90.0, NAMED, 'the name plates read a Deathbringer between two Predators (%s)' % (RUN_D % 433),
     [(DEA, 4716, -812.4, -3323), (PRE, 4720, -810.6, -3338), (PRE, 4721, -811.7, -3309)]),
    ('ssm-temple-17', 90.0, NAMED, 'the name plates read Swarmers and a Hive Defender (%s)' % (RUN_D % 429),
     [(HIV, 4698, -808.9, -3382), (SWA, 4698, -809.4, -3402), (SWA, 4689, -810.2, -3390), (SWA, 4708, -808.8, -3384)]),
    (None, 90.0, NAMED, 'two Swarmers and a Hive Defender are named there (%s), the Hive Defender walks' % (RUN_D % 459),
     [(SWA, 4703, -810.6, -3261)]),
    (None, 90.0, GUESSED, 'the kind is that of its neighbours', [(SWA, 4720, -807.6, -3216)]),
    # Around the Demon's court.
    ('ssm-temple-4', 180.0, NAMED, 'the name plates read Swarmers (%s) and a Hive Defender (%s)' % (RUN_D % 494, RUN_C % 576),
     [(HIV, 4803, -796.3, -3280), (SWA, 4788, -796.6, -3297), (SWA, 4787, -796.6, -3275), (SWA, 4792, -796.9, -3277)]),
    # (its fourth, further south, is a community tester's: TESTER_PLACES)
    ('ssm-temple-19', 180.0, GUESSED, 'the kinds are those of the sightings 25 to 45 m off',
     [(HIV, 4787, -788.5, -3224), (SWA, 4782, -788.2, -3197), (SWA, 4798, -788.4, -3197)]),
    (None, 0.0, NEAR, 'an Elder Priestess was sighted 10 m off', [(PRI, 4777, -787.2, -3429)]),
    (None, 0.0, GUESSED, 'the kind is that of the other lone dots, all Elder Priestesses', [(PRI, 4863, -795.2, -3373)]),
    ('ssm-temple-20', 0.0, NEAR, 'Swarmers and Hive Defenders were sighted within 30 m',
     [(HIV, 4852, -787.2, -3431), (SWA, 4843, -786.8, -3438), (SWA, 4856, -785.6, -3443), (SWA, 4864, -788.7, -3419)]),
    ('ssm-temple-21', 0.0, NEAR, 'Swarmers and a Hive Defender were sighted within 15 m',
     [(HIV, 4905, -779.2, -3436), (SWA, 4896, -780.1, -3430), (SWA, 4896, -780.2, -3416), (SWA, 4900, -779.6, -3423)]),
    ('ssm-temple-23', 180.0, GUESSED, 'no Deathsting (an addon in the other recording marks each of those), the rest is open',
     [(DEA, 4891, -779.7, -3126), (PRE, 4888, -779.8, -3137), (PRE, 4900, -779.6, -3118), (PRE, 4902, -778.9, -3123)]),
    # On to Rayna.
    ('ssm-temple-24', 180.0, NEAR, 'a Deathbringer, Predators and an Elder Priestess were sighted within 30 m',
     [(DEA, 4967, -779.7, -3135), (PRE, 4955, -778.9, -3130), (PRE, 4971, -779.6, -3145), (PRI, 4982, -779.6, -3148)]),
    ('ssm-temple-22', 90.0, GUESSED, 'no Deathstings, and in the row of the group at the entrance: a Deathbringer between two Predators',
     [(DEA, 4927, -763.1, -3321), (PRE, 4928, -763.0, -3330), (PRE, 4929, -763.1, -3312)]),
    ('ssm-temple-9', 90.0, NAMED, 'the name plate reads Corrupted Elder Priestess (%s)' % (RUN_C % 594), [(PRI, 4972, -763.1, -3321)]),
    (None, 0.0, NEAR, 'an Elder Priestess was sighted on it', [(PRI, 4963, -780.9, -3442)]),
]


def video_spawns():
    out, lone = [], 0
    for pack, yaw, how, kinds, members in VIDEO_PLACES:
        for i, (name, x, y, z) in enumerate(members):
            normal, veteran, faction = TRASH[name]
            if not pack:
                lone += 1
            s = {'id': '%s-%d' % (pack, i + 1) if pack else 'ssm-temple-lone-%d' % lone, 'creature_id': {N: normal, V: veteran},
                 'name': name, 'position': [float(x), y, float(z)], 'yaw': yaw, 'faction1': faction, 'faction2': faction,
                 'provenance': how, 'basis': (
                     'The place: a red dot on the minimap of two veteran runs after the Free-to-Play rework (%s, %s), laid over '
                     'the zone map (about 5 m); the height is the client\'s floor there (derived). The kind: %s. Where it '
                     'faces is a guess%s.' % (RUN_C % 512, RUN_D % 435, kinds,
                                              ', and so is that the pack pulls together' if pack else ''))}
            if pack:
                s['pack'] = pack
            out.append(phased(s, TEMPLE))
    return out


def trash_spawns(by_name):
    near = {name: places([p for p in by_name[name]]) for name in TRASH}
    out = []
    for pack, phase, sx, sz, leader, members in PACKS:
        site, used, lead = (sx, 0, sz), [], None
        for i, name in enumerate([leader] + members):
            normal, veteran, faction = TRASH[name]
            free = [t for t in near[name] if flat(t[0], site) <= SITE_RADIUS and all(flat(t[0], u) > 2.0 for u in used)]
            free.sort(key=lambda t: -t[1])
            if free:
                pos, seen, jh = free[0]
                pos = [float(pos[0]), pos[1], float(pos[2])]
                place = 'the most-seen free place of its kind at the site, %s' % where(pos, seen, jh)
            elif lead:
                a = 2 * math.pi * (i - 1) / len(members)
                pos = [round(lead[0] + 3 * math.cos(a), 2), lead[1], round(lead[2] + 3 * math.sin(a), 2)]
                place = 'too few sightings of its kind at the site: a ring point of 3 m around the leader (guess)'
            else:
                sys.exit('no sighting of %s near %s' % (name, pack))
            lead = lead or pos
            used.append(pos)
            out.append(phased({
                'id': '%s-%d' % (pack, i + 1), 'creature_id': {N: normal, V: veteran}, 'name': name, 'position': pos,
                'yaw': 0.0, 'pack': pack, 'faction1': faction, 'faction2': faction,
                'provenance': 'reference' if free else 'guess',
                'basis': 'Pack at (%d, %d), a dense spot of the sightings; %s. The pack\'s size is a guess (the kinds are '
                         'those seen there; %s).' % (sx, sz, place, GUIDE)}, phase))
    return out


def ways(folder):
    """The map's Spline2 ways: `(points one step apart, closed)` by id. Their first and last node are control points."""
    def rows(name):
        with open(os.path.join(folder, name)) as f:
            data = json.load(f)
        return data if isinstance(data, list) else next(v for v in data.values() if isinstance(v, list))

    nodes = {r['ID']: [] for r in rows('Spline2.json') if r['worldId'] == 1271 and r['splineType'] == 1}
    for name in sorted(n for n in os.listdir(folder) if n.startswith('Spline2Node_part') and n.endswith('.json')):
        for r in rows(name):
            if r['splineId'] in nodes:
                nodes[r['splineId']].append((r['ordinal'], (r['position0'], r['position1'], r['position2'])))
    out = {}
    for sid, ns in nodes.items():
        p = [q for _, q in sorted(ns)]
        line = []
        for a, b, c, d in zip(p, p[1:], p[2:], p[3:]):
            for j in range(32):
                t = j / 32
                line.append(tuple(.5 * (2 * k + (m - h) * t + (2 * h - 5 * k + 4 * m - n) * t * t + (3 * k - h - 3 * m + n) * t ** 3)
                                  for h, k, m, n in zip(a, b, c, d)))
        out[sid] = (line + [p[-2]], math.dist(p[1], p[-2]) < 1.5)
    return out


# The camp at the first fire: not retail's. A community tester put them there because the place looked empty.
ADDED = {'ssm-approach-20-1', 'ssm-approach-20-2', 'ssm-approach-20-3', 'ssm-single-2', 'ssm-approach-21-1',
         'ssm-approach-21-2', 'ssm-approach-21-3'}
ADDED_BASIS = ('Designed, not retail: nothing stood at this camp in retail (a community tester; the Jabbithole archive has no '
               'sighting there either). The tester added the creatures because the place looked empty; groups can '
               'walk past them. The Clawsisters count for objective 495, which can make a Temple run a little faster.')


# A single Clawsister across from the camp, which the tester takes for not retail's either.
DOUBTED = {'ssm-single-5'}
DOUBTED_BASIS = ('Designed, probably not retail: a community tester put it here and takes it for not one of retail\'s. It counts '
                 'for objective 495.')


READ_OFF_BASIS = ('The place: a community tester, after a retail video that shows three creatures there, too far off to name. '
                  'The kinds are those of the Jabbithole archive\'s sightings 14 to 30 m off (reference); one Deathbringer with '
                  'two Predators is a guess.')


def tester_spawns():
    def spawn(sid, name, pos, yaw, pack, basis, phase=0):
        normal, veteran, faction = TRASH[name]
        s = {'id': sid, 'creature_id': {N: normal, V: veteran}, 'name': name, 'position': list(pos), 'yaw': yaw,
             'faction1': faction, 'faction2': faction, 'provenance': 'reference', 'basis': basis}
        if pack:
            s['pack'] = pack
        if sid in ADDED:
            s.update(provenance='guess', basis=ADDED_BASIS)
        if sid in DOUBTED:
            s.update(provenance='guess', basis=DOUBTED_BASIS)
        if pack == 'ssm-moldwood-32':
            s.update(provenance='guess', basis=READ_OFF_BASIS)
        if phase == EITHER:
            s['phase'] = phase
        return phased(s, phase) if phase in WING else s

    out = []
    for n, (pack, phase, members) in enumerate(TESTER_PLACES):
        # (those before them stand on a sighting, and on dots of a recording's minimap)
        first = {'ssm-moldwood-17': 2, 'ssm-temple-19': 4}.get(pack, 1)
        for i, (name, x, y, z, yaw) in enumerate(members):
            out.append(spawn('%s-%d' % (pack, i + first) if pack else 'ssm-single-%d' % (n + 1), name, (x, y, z), yaw, pack,
                             'The kind and the place: %s%s.' % (TESTER, '; the pack pulls together' if pack else ''), phase))
    for i, (x, y, z, yaw) in enumerate(TESTER_EITHER):
        for name, short in ((BM, 'bm'), (LS, 'ls')):
            out.append(spawn('ssm-either-%d-%s' % (i + 1, short), name, (x, y, z), yaw, None,
                             'The place: %s. A Battlemaiden or a Lifesinger stands on it by lot (the same tester); the map '
                             'script brings one of the two in.' % TESTER, EITHER))
    return out


def chimes(by_name):
    seen, out = [p for p, _ in by_name['Chime']], []
    for r, (first, last) in enumerate(CHIMES):
        for i in range(4):
            pos = [round(a + (b - a) * i / 3, 2) for a, b in zip(first, last)]
            near = min(flat(pos, p) for p in seen)
            out.append({
                'id': 'ssm-chime-%d-%d' % (r + 1, i + 1), 'creature_id': {N: 52378, V: 71126}, 'name': 'Chime',
                'position': pos[:3], 'yaw': pos[3], 'faction1': 1306, 'faction2': 1306, 'provenance': 'reference',
                'basis': 'Creature2 52378 / 71126 "Basepop - Chime" (derived). Row %d of four: %s for its ends, the two between '
                         'them evenly spaced. The nearest Chime sighting of the Jabbithole archive is %.0f m away.' % (r + 1, TESTER, near)})
    return out


def datacubes(by_name):
    out = []
    for name, (creature, phase, x, z) in DATACUBES.items():
        pos, jh = next((p, i) for p, i in by_name[name] if (p[0], p[2]) == (x, z))
        yaw, basis = 0.0, 'the place is its sighting in %s, Datacube https://datacube.nexus/#/creatures/%d' % (ARCHIVE, jh)
        if name in DATACUBE_LOC:
            *pos, yaw = DATACUBE_LOC[name]
            basis = 'the place is %s, a metre from its sighting in the Jabbithole archive' % TESTER
        out.append(phased({
            'id': 'ssm-datacube-%d' % creature, 'creature_id': {N: creature, V: creature}, 'name': name,
            'position': [float(c) for c in pos], 'yaw': yaw, 'entity_type': 10, 'keep_height': True, 'faction1': 219,
            'faction2': 219, 'provenance': 'reference',
            'basis': 'Creature2 %d (derived; creation type 10); %s.' % (creature, basis)}, phase))
    return out


def way(sid, closed):
    """How it is walked: as retail's captured walkers do (entity_splines.json: closed ways mostly mode 2, open ones
    mode 8, out and back with a pause at each end, both mostly at 3 m/s)."""
    return {'id': sid, 'mode': 2 if closed else 8, 'speed': PATROL_SPEED}


def way_basis(sid):
    return ('The way is the client\'s Spline2 %d (worldId 1271, derived); its mode and speed are those most of retail\'s '
            'captured walkers have on such a way (entity_splines.json), a guess here' % sid)


def patrol_spawns(splines):
    out = []
    for pack, phase, sid, leader, members, seen in PATROLS:
        line, closed = splines[sid]
        names = [leader] + members
        # side by side, as retail's captured walkers mostly are (entity_splines.json: the formation vector, x 4 m or 2 m):
        # two 2 m to either side of the way, the leader of three on it and the others 4 m (the tester's trios 5 m) to its sides
        step = SIDE if pack in ('ssm-approach-3', 'ssm-approach-10') else 4.0
        sides = {1: [0.0], 2: [-2.0, 2.0], 3: [0.0, -step, step]}[len(names)]
        hx, hz = next((b[0] - line[0][0], b[2] - line[0][2]) for b in line if flat(b, line[0]) > 0.5)
        h = math.hypot(hx, hz)
        for i, name in enumerate(names):
            normal, veteran, faction = TRASH[name]
            who = ('the kinds are those whose sightings in the Jabbithole archive lie along it (reference)' if seen else
                   'hardly any sighting lies along it: its kinds are a guess')
            many = 'How many walk it and how they are placed is a guess'
            if pack in TESTER_PATROLS:
                many = 'How many walk it, side by side, is retail\'s (a community tester)'
            walk = way(sid, closed)
            if len(names) > 1:
                # (all set out from one point: beside a bend each has another point of the way nearest to it)
                walk['from'] = [round(v, 2) for v in line[0]]
            if sides[i]:
                walk['formation'] = [sides[i], 0.0, 0.0]
            x, y, z = line[0]
            out.append(phased({
                'id': '%s-%d' % (pack, i + 1), 'creature_id': {N: normal, V: veteran}, 'name': name,
                'position': [round(x - sides[i] * hz / h, 2), round(y, 2), round(z + sides[i] * hx / h, 2)], 'yaw': 0.0,
                'pack': pack, 'spline': walk, 'faction1': faction, 'faction2': faction,
                'provenance': 'guess', 'basis': 'Patrol. %s; %s. %s.' % (way_basis(sid), who, many)}, phase))
    return out


def object_spawns(by_name, gorgers):
    out = []
    for kind, name, creature, objective, phase, what, extra in OBJECTS:
        found = [(p, 'reference', 'the place is one of %s' % where(p, seen, jh)) for p, seen, jh in places(by_name[name])]
        if kind == 'ssm-totem':
            found += [(p, 'guess', 'the archive saw fewer than the objective needs; %s (guess)' % why)
                      for p, why in extra][:TOTEMS - len(found)]
        for i, (p, provenance, place) in enumerate(found):
            out.append(phased({
                'id': '%s-%d' % (kind, i + 1), 'creature_id': {N: creature}, 'name': name,
                'position': [float(p[0]), p[1], float(p[2])], 'yaw': 0.0, 'role': 'object', 'objective': objective,
                'faction1': 219, 'faction2': 219, 'provenance': provenance,
                'basis': 'Creature2 %d, objective %d %s (derived); %s.' % (creature, objective, what, place)}, phase))
    for i, p in enumerate(RELIC_HOLDERS):
        out.append(phased({
            'id': 'ssm-relic-holder-%d' % (i + 1), 'creature_id': {N: 28459}, 'name': 'Torine Spirit-Relic Holder',
            'position': list(p), 'yaw': -90.0, 'role': 'object', 'objective': 482, 'quest_checklist_idx': i,
            'active_prop_id': RELIC_HOLDER_PROPS[i], 'faction1': 219, 'faction2': 219, 'provenance': 'reference',
            'basis': 'Creature2 28459, objective 482 (TG3164, derived), a checklist: each holder takes one relic, any three of '
                     'the four do. The place is its sighting in %s. That it faces east, to WorldLocation2 22069 to 22071 '
                     'before three of them, and which has which checklist entry is a guess. Its model shows nothing: it stands for the '
                     'statue PRP_Relic_Statue_Torine_000 the client\'s map has there (derived).' % ARCHIVE}, HUB))
    for i, (video, at, (x0, z0, x1, z1), row) in enumerate(ORBS):
        for n, (along, y) in enumerate(row):
            part = along / math.hypot(x1 - x0, z1 - z0)
            out.append(phased({
                'id': 'ssm-orb-%d-%d' % (i + 1, n + 1), 'creature_id': {N: 43514}, 'name': 'Featherlight Totem',
                'position': [round(x0 + (x1 - x0) * part, 1), float(y), round(z0 + (z1 - z0) * part, 1)], 'yaw': 0.0,
                'role': 'object', 'entity_type': 10, 'keep_height': True, 'faction1': 219, 'faction2': 219, 'provenance': 'guess',
                'basis': 'Creature2 43514 "[TS] e166 - Featherlight Totem - Hub" (derived; creation type 10), an air orb that throws '
                         'players over a gap between the platforms (data/speed_pads.json). The gap, and how many orbs hang over it: '
                         'https://youtu.be/%s?t=%d (reference), its edges and heights the client\'s collision meshes (derived). The '
                         'place is measured from the recording\'s minimap, to about 5 m, and set where the throws pass (guess), '
                         'the first of a gap about 3 m under the edge (a community tester\'s estimate in the client).'
                         % (video, at)}, HUB))
    for i, g in enumerate(gorgers):
        x, y, z = SPORES[g['id']]
        placed = g['id'] in TESTER_SPORES
        place = ('the place is %s' % TESTER if placed else
                 'open ground where the Jabbithole archive saw something stand, %.0f m from the nearest Gorger: about as far as the '
                 'one whose place a community tester gave (124 m), since a Spore is passed on over a distance; which place is a '
                 'guess' % min(flat((x, y, z), other['position']) for other in gorgers))
        out.append(phased({
            'id': 'ssm-spore-%d' % (i + 1), 'creature_id': {N: 70947}, 'name': 'Soul Spore',
            'position': [x, y, z], 'yaw': 101.73 if placed else 0.0, 'role': 'object', 'objective': 497,
            'faction1': 219, 'faction2': 219, 'provenance': 'reference' if placed else 'guess',
            'basis': 'Creature2 70947, objective 497 e497 "Use the Soul Spore on Moldwood Gorgers" (derived). It came with '
                     'free-to-play, after the archive: %s.' % place}, MOLDWOOD))
    return out


def entrances(doc):
    out = [e for e in doc['entrances'] if e['kind'] != 'start' and e.get('creature_id') != 52412]
    out.insert(0, {
        'kind': 'start', 'world_id': 1271, 'position': [4259.66, -840.48, -4245.1], 'yaw': 176.5,
        'world_location_id': 16348, 'provenance': 'reference',
        'basis': 'WorldLocation2 16348 (derived), at the south end of Sanctuary\'s Approach. The recorded runs start here, '
                 'with the exit portal behind the group: https://youtu.be/4IhmjnZMPHM?t=60'})
    out.append({
        'kind': 'exit_portal', 'label': 'Exit the Sanctuary of the Swordmaiden', 'world_id': 1271, 'creature_id': 52412,
        'instance_portal_id': 51, 'position': [4259.0, -825.5, -4264.0], 'yaw': 176.5, 'trigger_radius': 1.5, 'provenance': 'reference',
        'basis': 'Creature2 52412 "e166 - Exit the Sanctuary of the Swordmaiden - Portal" (InstancePortal 51, derived); the '
                 'place is its sighting in ' + ARCHIVE + '. The trigger radius is Stormtalon\'s Lair\'s (23701, the same '
                 'portal type 2, walked into)'})
    for e in out:
        if e.get('creature_id') == 41148:
            e.update(position=[4246.15, -774.58, -3250.54], yaw=-10.2, world_location_id=44407, provenance='guess',
                     basis='Creature2 41148 "e166 - Leave the Sanctuary of the Swordmaiden - Portal" (InstancePortal 53, portal '
                           'type 3 = exit) on WorldLocation2 44407 (derived), the anchor at the far end of Selene\'s room; '
                           'that this is its anchor is a guess')
    doc['entrances'] = out


# Where the dead wake: (name, place, yaw in radians, the objective that opens it). Three relics placed (482) shut all others.
CRYPTS = [
    ('the start', (4259.66, -840.48, -4245.1), None, None),
    ('Shallaos\' room', (4259.54, -799.45, -3886.19), 0.0, 479),
    ('Skash\'s room', (3607.26, -728.58, -3484.01), 0.0, 483),
    ('Rayna\'s room', (5040.48, -758.07, -3319.17), 0.0, 486),
    ('the way from the terrace to the middle', (4230.0, -813.8, -2950.0), 0.0, 480),
    ('the relic holders', (4190.0, -786.0, -3433.0), 1.5708, 482),
]


def holocrypts(doc):
    start = next(e for e in doc['entrances'] if e['kind'] == 'start')
    stations = []
    for name, place, yaw, after in CRYPTS:
        s = {'name': name, 'position': list(place), 'yaw': yaw}
        if after is None:
            s.update(position=start['position'], yaw=round(math.radians(start['yaw']), 4))
        else:
            s['after'] = after
        if after != 482:
            s['until'] = 482
        stations.append(s)
    doc['routes'] = {'holocrypts': {'stations': stations, 'provenance': 'guess', 'basis':
        'Where a player who dies wakes: the nearest of the places the group has reached (`after`), until (`until`) the three '
        'relics are placed. Reference: a player who falls to death with Ondu down wakes on the terrace\'s side of the middle '
        '(https://youtu.be/0FZhfBwTlug?t=851), and after the third relic beside the holders (https://youtu.be/0FZhfBwTlug?t=888); '
        'both places are measured from the recording\'s minimap, to about 5 m, their heights are the client\'s collision meshes. '
        'The start is the instance\'s own; that the rooms of Shallaos, Skash and Rayna are such places too is a guess (as in every '
        'other dungeon). No Holo-Crypt unit stands there.'}}


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    by_name = sightings(json.load(open(sys.argv[1])))
    splines = ways(sys.argv[2])
    doc = json.load(open(DOC_PATH))
    entrances(doc)
    holocrypts(doc)

    kept = [s for s in doc['spawns'] if s.get('role') and s.get('objective') is None and
            s['id'] not in ('ssm-exit-start', 'ssm-relic-holder') and not s['id'].startswith('ssm-orb-')]
    for s in kept:
        if s['id'] in BOSS_PHASE:
            phased(s, BOSS_PHASE[s['id']])
        if s['id'] == 'ssm-khalee':
            s.update(yaw=-48.4, basis=s['basis'].split(' Faces: ')[0] + ' Faces: turned about by a community tester (retail).')
        if s['id'] == 'ssm-selene':
            s.update(position=[4248.0, -785.21, -3312.0], yaw=0.0, provenance='reference',
                     basis='The place she was seen at in %s; the height is WorldLocation2 44541\'s, 11 m from it (derived). The '
                           'objective\'s own anchor, WorldLocation2 22128, lies 9 m under this floor. She arrives when her '
                           'escort ends (the map script starts the event\'s phase 1).' % ARCHIVE)
        if s['id'] in BOSS_PATROLS:
            line, closed = splines[BOSS_PATROLS[s['id']]]
            s.update(position=[round(c, 2) for c in min(line, key=lambda q: flat(q, s['position']))],
                     spline=way(BOSS_PATROLS[s['id']], closed),
                     basis=s['basis'].split(' Walks: ')[0] + ' Walks: %s; its sightings in the Jabbithole archive lie along all '
                     'of it (reference).' % way_basis(BOSS_PATROLS[s['id']]))
        if s['id'] == 'ssm-exit':
            s.update(position=[4246.15, -774.58, -3250.54], yaw=-10.2,
                     basis='Creature2 41148 (InstancePortal 53) on WorldLocation2 44407, the anchor at the far end of Selene\'s '
                           'room (guess). Entity type 14 (portal) with the display of the entrance portal (guess).')
    start_exit = dict(next(s for s in kept if s['id'] == 'ssm-exit'))
    start_exit.update(id='ssm-exit-start', creature_id={N: 52412}, name='Exit the Sanctuary of the Swordmaiden',
                      position=[4259.0, -825.5, -4264.0], yaw=176.5, provenance='reference',
                      basis='Creature2 52412 (InstancePortal 51); the place is its sighting in %s. Entity type 14 (portal) with '
                            'the display of the entrance portal (guess).' % ARCHIVE)
    trash = trash_spawns(by_name) + video_spawns() + patrol_spawns(splines) + tester_spawns() + chimes(by_name) + datacubes(by_name)
    gorgers = [s for s in trash if s['name'] == GOR]
    for g in gorgers:
        prop, place, yaw = GORGER_PROPS[g['id']]
        g.update(position=list(place), yaw=yaw, active_prop_id=prop, scale=0.8, keep_height=True, provenance='derived', basis=(
            'It stands in place of the map\'s own prop %d, PRP_Strain_Spawner_000 (Map/TorineDungeon\'s area files: place, '
            'turn and scale 0.8), the model it is drawn with itself (display 27901): the client drew both, one beside the '
            'other. Its sightings in the Jabbithole archive are that place in whole metres, Datacube '
            'https://datacube.nexus/#/creatures/19190. %s' % (prop, g['basis'][g['basis'].index('Phase:'):])))
    doc['spawns'] = kept + [start_exit] + trash + object_spawns(by_name, gorgers)
    doc['doors'] = [{
        'creature_id': 39856, 'name': 'Torine Route Door', 'opens_on_objective': 655, 'position': [4239.73, -788.0, -3433.11],
        'yaw': 0, 'active_prop_id': 1294653, 'provenance': 'guess',
        'basis': 'Creature2 39856 "e166 - Torine Route Door" (a Door with no model, derived) on the map prop 1294653, '
                 'PRP_Door_TorineBoss_000 of Map/TorineDungeon (position and id, derived), as its ActivePropId. It is the only '
                 'prop of that model and shuts Selene\'s room off from the hub; the recorded runs show it open for her escort '
                 '(https://youtu.be/GraHN30eqZ8?t=2030). That 39856 is the unit of this door is a guess; the yaw is not drawn.'}]
    doc['medals'] = {
        'event_id': 166, 'timer_minutes': 60, 'provenance': 'guess',
        'basis': 'Medal "points" of event 166 in public_event_dungeons.json (thresholds and their evidence there): bronze a clear '
                 'within the 60 minutes of the timer bonus 3204 (derived), silver with four optional objectives, gold with '
                 'nearly every objective and challenge of the run'}
    json.dump(canonicalise(doc), open(DOC_PATH, 'w'), indent=1, ensure_ascii=False)
    print('patched sanctuary-of-the-swordmaiden.json: %d spawns (%d of packs)' % (len(doc['spawns']), sum(1 for s in trash if s.get('pack'))))


if __name__ == '__main__':
    main()
