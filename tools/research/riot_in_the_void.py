#!/usr/bin/env python3
"""Riot in the Void, the playable run (docs/dungeons/riot-in-the-void.md).

Patches apps/bezgelor_data/priv/data/instances/riot-in-the-void.json (written by dungeons/gen_json.py) with the run's votes,
branches, reports, stages, kits and bosses, and writes the adventure's public events (178, 179, 403-417 and the reports) into
public_event_dungeons.json. Every value carries a label:

  derived    from the client tables (the table and row are in the basis)
  reference  from the archived Jabbithole database, a retail video or a guide (named in the basis)
  guess      our extrapolation (the reasoning is in the basis)

The client tables hold the events, their objectives, counts, timers and votes, the creatures tagged with the event they belong
to, and most device positions (WorldLocation2). They do not hold the rule that picks the boss, where the enemies stand, the
waves or the cadence of an ability. Enemies stand on positions where Jabbithole saw them (riot_in_the_void_spots.py).

    RESEARCH_CACHE=... python3 -I tools/research/riot_in_the_void.py
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'provenance'))
sys.path.insert(0, HERE)
from canon import canonicalise  # noqa: E402
from q import row  # noqa: E402
from riot_in_the_void_spots import SIGHTINGS  # noqa: E402
from riot_in_the_void_floors import floor  # noqa: E402

DATA = os.path.join(HERE, '..', '..', 'apps', 'bezgelor_data', 'priv', 'data')
DOC_PATH = os.path.join(DATA, 'instances', 'riot-in-the-void.json')

WORLD = 1437
LEVEL = 15
N = 'normal'
GUIDE = 'http://wildstar.mmorpg-life.com/guides/riot-void-adventure-guide/'
JH = 'the archived Jabbithole database (2014-2016)'
VIDEOS = [
    'https://www.youtube.com/watch?v=P25yjE79--g&t=720s', 'https://www.youtube.com/watch?v=_0QZNhVlFNA&t=1190s',
    'https://www.youtube.com/watch?v=n3G66VElQdg&t=780s', 'https://www.youtube.com/watch?v=gMYoZ0YZ1JI&t=530s',
    'https://www.youtube.com/watch?v=DhBFLQIba7s&t=745s', 'https://www.youtube.com/watch?v=iqwU_dC28vM&t=960s',
    'https://www.youtube.com/watch?v=OzdfuDiWB_4&t=860s',
    'https://www.youtube.com/watch?v=EfFlyqOKytg&t=200s',
    'https://www.youtube.com/watch?v=phHQy118kRA&t=800s',
    'https://www.youtube.com/watch?v=cTA6of64ZVg&t=720s',
    'https://www.youtube.com/watch?v=6_hmfiqAv-M&t=680s',
    'https://www.youtube.com/watch?v=-82xUpmF7Ew&t=300s',
    'https://www.youtube.com/watch?v=uF-qa-IEhF4&t=250s',
]

# -- creatures (Creature2 ids; the rows' descriptions name the event they belong to) ---------------------------------------------
PRISONERS = [27253, 27255, 27260, 27256]    # Rioting Prisoner: Human M, Granok M, Mordesh F, Granok F: the stages' enemies
ROAMERS = [27254, 54052]                    # Rioting Prisoner: Human F, Mordesh M: the riot in the Yard, credited to no objective
INMATES = [27257, 27258]
MERCENARIES = [48940, 48942, 48946, 48941, 48943, 48947]
HOLOGRAM = 49990                            # Warden Rhadman, "Holoprojector Image"
SHOVEL, WRENCH, GUN = 32566, 32567, 32571   # Spell4 "Weapon Display": the weapon in hand and the name ("Shovel-Wielding Prisoner")
WEAPONS = {27255: SHOVEL, 27256: WRENCH, 27260: GUN}
BLOWS = {None: [46389, 46390], SHOVEL: [46391, 46392], WRENCH: [46391, 46392], GUN: [46393]}   # Spell4 "[AUTO-ATTACK] Astrovoid Adv"
PLUG_SOCKET = 1749      # the WorldSocket Maximum Security is set into
STILL = {'passive': True, 'stationary': True, 'invulnerable': True}


def wl(i):
    r = row('WorldLocation2', i)
    return [round(r['position%d' % k], 2) for k in range(3)]


def wl_yaw(i):
    r = row('WorldLocation2', i)
    return round(math.degrees(2 * math.atan2(r['facing1'], r['facing3'])), 1)


def away(p, c):
    """The yaw (degrees) that looks away from `c`: a unit faces -z at yaw 0."""
    return round(math.degrees(math.atan2(-(p[0] - c[0]), -(p[2] - c[2]))), 1)


def unit(cid, pos, yaw=0.0, mounted=False):
    """A unit of a stage, set down on the floor of the client's map (riot_in_the_void_floors.py) unless it hangs on something."""
    return {'id': cid, 'at': [round(float(v), 2) for v in pos] if mounted else floor(pos), 'yaw': yaw}


def numbered(units):
    """Devices of one checklist objective (PublicEventObjective type 4 or 18), each with its own QuestChecklistIdx: the client
    keeps the objective's progress as one bit for each index, and takes a device whose bit is set as used."""
    return [dict(u, checklist=i) for i, u in enumerate(units)]


def group(units, basis, provenance='guess', **kw):
    """One group of a stage: units that come and go together. The faction is the Creature2 row's, unless `faction` says otherwise."""
    g = {'units': units, 'faction': row('Creature2', units[0]['id'])['factionId'], 'provenance': provenance, 'basis': basis}
    g.update(kw)
    return g


def sightings(kind, centre, n, radius=25.0, gap=3.0, height=8.0):
    """The `n` sightings of `kind` nearest `centre`, at least `gap` apart; the rest stand on a ring of 5 m round it."""
    def d(p, q):
        return math.hypot(p[0] - q[0], p[2] - q[2])
    out = []
    for p in sorted(SIGHTINGS[kind], key=lambda p: (d(p, centre), p)):
        if len(out) < n and 2.0 <= d(p, centre) <= radius and abs(p[1] - centre[1]) <= height and all(d(p, q) >= gap for q in out):
            out.append(p)
    ring = n - len(out)
    for i in range(ring):
        a = 2 * math.pi * i / ring + 0.4
        out.append((round(centre[0] + 5 * math.cos(a), 2), centre[1], round(centre[2] + 5 * math.sin(a), 2)))
    return out


def spread(kind, n, accept):
    """`n` sightings of `kind` as far from one another as they come (farthest-point sampling)."""
    pool = sorted(p for p in SIGHTINGS[kind] if accept(p))
    out = [pool[0]]
    while len(out) < n:
        out.append(max(pool, key=lambda p: (min(math.dist(p, q) for q in out), p)))
    return out


def pack(centre, n, creatures=PRISONERS, kind='prisoners', **kw):
    return [unit(creatures[i % len(creatures)], p, away(p, centre)) for i, p in enumerate(sightings(kind, centre, n, **kw))]


def on(cond, *do, **kw):
    return dict({'on': cond, 'do': list(do)}, **kw)


SEEN = 'The prisoners stand where %s saw prisoners nearest each device; how many guard it is a guess' % JH
UNSEEN = 'No sighting names a place here, so the prisoners stand on a ring of 5 m round each device (guess)'

# -- places ---------------------------------------------------------------------------------------------------------------------
CACHES = [38701, 38702, 38703, 38704, 38705, 38706, 38707, 38708]
TURRETS = [21748, 21749, 21750, 21751]
MINING = [39912, 39913, 39914, 39915, 39916, 39917]
GENERATORS = [22529, 22530, 22531, 22532]
GUARDS = [39822, 39823, 39824, 39825, 39826, 39827, 40795, 40796, 40797]
SIGMA = 38776
GATE = 38982
ROOM = 39110
MAX_SECURITY = [-279.0, -952.0, 926.0]
YARD = wl(39325)

STAGES = {}
DEFS = {}


def stage(event, name, groups, triggers, **kw):
    STAGES[str(event)] = dict({'name': name, 'groups': groups, 'triggers': triggers}, **kw)


def define(event, name, sequence, basis, **kw):
    DEFS[event] = dict({'id': event, 'name': '%s (Riot in the Void)' % name, 'start': {'kind': 'script'}, 'scope': 'instance', 'thresholds': [1, 1, 1],
                        'sequence': sequence}, **dict(kw, provenance='guess', basis='designed. ' + basis))


# 178 Intro -----------------------------------------------------------------------------------------------------------------------
JOKERS = [(-161, -523, -275), (-148, -525, -262), (-151, -525, -242), (-139, -525, -211), (-171, -527, -179), (-146, -526, -162), (-193, -523, -102)]
stage(178, 'Intro', {
    'triphon': group([unit(27535, [-128, -514, -473], 90.0)], 'Creature2 27535 "Agent Triphon - Intro"; the place is %s\'s only sighting (reference); the facing is a guess' % JH, 'reference', **STILL),
    'hologram': group([unit(HOLOGRAM, wl(39717), wl_yaw(39717))], 'Objective 2074 is anchored at WorldLocation2 39717; Creature2 49990 "Holoprojector Image" is in its TargetGroup 7071', 'derived', **STILL),
    'jokers': group(numbered([unit(29527 + i % 2, p, 180.0) for i, p in enumerate(JOKERS)]),
                    'Objective 652 asks for seven of TargetGroup 3294 (Creature2 29527, 29528, "Jarak\'s Joker") (derived); no source places them: they stand on sightings of prisoners along the way from the gate to the prison entrance (guess)', **STILL),
    'warden': group([unit(HOLOGRAM, wl(39185), wl_yaw(39185))], 'Objectives 608 and 646 are anchored at WorldLocation2 39185, the Warden\'s Office (derived); that her image stands on it is a guess', **STILL),
}, [on('start', {'spawn': 'triphon'}, {'spawn': 'hologram'}, {'spawn': 'jokers'}, {'spawn': 'warden'}), on('done:2074', {'open': 28242})])
define(178, 'Intro', [[2073], [610], [2074], [652], [654], [608], [646]],
       'The order of objectives 2073 (flag 0x01 initial), 610 (a 20 s TimedWin), 2074, 652, 654, 608 and 646 (a 40 s TimedWin, flag 0x10 completes the event) follows their texts and the retail videos. '
       'The disguise and the snipers of the retail intro are not built: the prisoners of the intro do not attack', counts={'652': 7})

# Stage 1 -------------------------------------------------------------------------------------------------------------------------
stage(403, 'Arms Race', {
    'caches': group([unit(27409, wl(i), wl_yaw(i)) for i in CACHES], 'WorldLocation2 38701-38708 are within a metre of the eight sightings of the Weapons Cache in %s' % JH, 'derived', **STILL),
    'guards': group([u for i in CACHES for u in pack(wl(i), 2)], SEEN),
    'armed': group(pack([-226, -499, 65], 8, radius=40.0, gap=6.0), 'Eight more armed prisoners in the middle of the caches when the last one is set off (guess)', aggro=True),
}, [on('start', {'spawn': 'caches'}, {'spawn': 'guards'}),
    on('activated:27409', repeat=True, unit={'cast': 46410, 'gone_ms': 3400}),
    on('done:602', {'spawn': 'armed'})])
define(403, 'Arms Race', [[602], [1738]],
       'Objective 602 (set off the Weapons Caches 27409) is initial, 1738 (kill armed prisoners) opens after it as in the retail videos. Neither row has a count: eight caches stand, and eight prisoners come (guess)',
       counts={'602': 8, '1738': 8}, credit={'602': {'activate': [27409]}, '1738': {'kill': PRISONERS}})

stage(405, 'Cold Storage', {
    'inmates_1': None, 'inmates_2': None, 'inmates_3': None,
}, [on('start', {'spawn': 'inmates_1'}),
    on('cleared:inmates_1', {'spawn': 'inmates_2'}),
    on('cleared:inmates_2', {'spawn': 'inmates_3'})], floor='max_security')
_inmates = spread('inmates', 20, lambda p: p[1] < -900 and math.dist(p, MAX_SECURITY) < 40)
for _i, _part in enumerate((_inmates[0::3], _inmates[1::3], _inmates[2::3])):
    STAGES['405']['groups']['inmates_%d' % (_i + 1)] = group([unit(INMATES[k % 2], p, away(MAX_SECURITY, p)) for k, p in enumerate(_part)],
                                                               'Twenty places where %s saw the inmates in Maximum Security (reference); that they come in three waves is a guess' % JH, **({'aggro': True} if _i else {}))
define(405, 'Cold Storage', [[1723], [1863]],
       'Objective 1723 (get to the Maximum Security Wing) is a gather objective with no WorldLocation2: its area is the wing\'s arrival WorldLocation2 39896 (guess). 1863 counts 20 inmates (derived) and completes the event (flag 0x10)',
       locations={'1723': 39896}, radii={'1723': 25}, credit={'1863': {'kill': INMATES}})

stage(407, 'Felony Geology', {
    'equipment': group(numbered([unit(28059, wl(i), wl_yaw(i)) for i in MINING]), 'WorldLocation2 39912-39917 are within two metres of the six sightings of the Mining Equipment in %s' % JH, 'derived', **STILL),
    'guards': group([u for i in MINING for u in pack(wl(i), 2)], UNSEEN),
}, [on('start', {'spawn': 'equipment'}, {'spawn': 'guards'})])
define(407, 'Felony Geology', [[605]], 'Objective 605 (secure six pieces of Mining Equipment, TargetGroup 7133) is the whole event: flags 0x01 and 0x10 (derived)')

# Stage 2 -------------------------------------------------------------------------------------------------------------------------
stage(406, 'Shooting Gallery', {
    'consoles': group(numbered([unit(28482, wl(i), wl_yaw(i)) for i in TURRETS]), 'WorldLocation2 21748-21751 are within a metre of the sightings of the Turret Controls in %s' % JH, 'derived', **STILL),
    'guns': group([unit(28150, p) for p in SIGHTINGS['guns']], 'The four sightings of the Prison Defense Gun in %s' % JH, 'reference', stationary=True, invulnerable=True),
    'guards': group([u for i in TURRETS for u in pack(wl(i), 4)], SEEN),
}, [on('start', {'spawn': 'consoles'}, {'spawn': 'guns'}, {'spawn': 'guards'}),
    on('done:604', {'calm': 'guns'})])
define(406, 'Shooting Gallery', [[604], [1766]],
       'Objective 604 (eliminate the prisoners who control the turrets) is initial, 1766 (reprogram the four Turret Controls 28482) completes the event (flag 0x10) (derived). 604 has no count: four prisoners at each console (guess)',
       counts={'604': 16}, credit={'604': {'kill': PRISONERS}})

_yard = {}
for _i, _wl in enumerate(GUARDS):
    _yard['guard_%d' % (_i + 1)] = group([unit(28135 + _i % 2, wl(_wl), wl_yaw(_wl))], 'WorldLocation2 %d is within two metres of a sighting of an Overwhelmed Guard in %s' % (_wl, JH), 'derived', **STILL)
    _c = wl(_wl)
    _yard['attackers_%d' % (_i + 1)] = group([unit(PRISONERS[(_i + _k) % 4], [round(_c[0] + 2.5 * math.cos(_k * math.pi), 2), _c[1], round(_c[2] + 2.5 * math.sin(_k * math.pi), 2)], -90.0 + 180.0 * _k) for _k in range(2)],
                                              'Two prisoners beat each guard (guess): the objective says "by killing Rioting Prisoners"', beats='guard_%d' % (_i + 1), reach=5.0)
stage(408, 'Yard Time', _yard,
      [on('start', *[{'spawn': g} for g in _yard])] + [on('cleared:attackers_%d' % i, {'advance': 601}) for i in range(1, 10)])
define(408, 'Yard Time', [[601]], 'Objective 601 counts nine Overwhelmed Guards (Script type, derived); a guard is saved when the prisoners at him are dead (guess)')

LAB = wl(39002)
_lab = [unit(50029, p) for p in SIGHTINGS['cannons']] + [unit(50027, p) for p in SIGHTINGS['cryo']] + [unit(50026, p) for p in SIGHTINGS['science']] + [unit(48690, p) for p in SIGHTINGS['liferafts']]
stage(413, 'Breaking Beakers', {
    'equipment': group(_lab, 'The five sightings each of the four kinds of lab equipment in %s' % JH, 'reference', passive=True, stationary=True),
    'bots': group([unit(48715, p, away(p, LAB)) for p in sightings('guardbots', LAB, 4, gap=8.0)], 'Sightings of the Reprogrammed Guardbot in the lab (reference); four of them is a guess'),
    'teleported': group([unit(52426, wl(i), wl_yaw(i)) for i in (40921, 40922, 40923, 40924)], 'WorldLocation2 40921-40924 stand round the lab and no table names their use; the "(Teleported)" Guardbot 52426 is put on them (guess)', aggro=True),
}, [on('start', {'spawn': 'equipment'}, {'spawn': 'bots'}), on('done:1730', {'spawn': 'teleported'})])
define(413, 'Breaking Beakers', [[1730], [2188]],
       'Objective 1730 (destroy the equipment) is initial, 2188 (the Guardbots) is not (derived). Neither has a count: twenty pieces were sighted, and the four Guardbots that teleport in are counted (guess)',
       counts={'1730': 20, '2188': 4}, credit={'1730': {'kill': [50026, 50027, 50029, 48690]}, '2188': {'kill': [48715, 52426]}})

# Stage 3: the boss ----------------------------------------------------------------------------------------------------------------
BOSS_PLACE = 'the objective is anchored in the Sigma Block at WorldLocation2 %d (derived)'
stage(409, 'Mind Games', {'boss': group([unit(27446, wl(38776), wl_yaw(38776))], 'Creature2 27446 "PE409 Transport 3"; ' + BOSS_PLACE % 38776, 'derived')}, [on('start', {'spawn': 'boss'})])
define(409, 'Mind Games', [[1718]], 'Objective 1718 "Kill Agent Vadim" is the whole event (derived)', counts={'1718': 1}, credit={'1718': {'kill': [27446]}})
stage(410, 'Intro to Mad Science', {'boss': group([unit(48517, wl(38930), wl_yaw(38930))], 'Creature2 48517 "Nexus 3"; ' + BOSS_PLACE % 38930, 'derived', passive=True, invulnerable=True)},
      [on('start', {'spawn': 'boss'}), on('done:1717', {'fight': 'boss', 'faction': 1450})])
define(410, 'Intro to Mad Science', [[1717], [1825]], 'Objective 1717 (talk to Professor Goldbough, TargetGroup 6822) comes first, 1825 (stop her) completes the event (derived); she turns on the group when she has been spoken to (guess)',
       credit={'1825': {'kill': [48517]}})
stage(411, 'Hardened Criminal', {'boss': group([unit(27445, wl(39102), wl_yaw(39102))], 'Creature2 27445 "PE411 Arkship 3"; ' + BOSS_PLACE % 39102, 'derived')}, [on('start', {'spawn': 'boss'})])
define(411, 'Hardened Criminal', [[1716]], 'Objective 1716 "Kill Jarak" is the whole event (derived)', counts={'1716': 1}, credit={'1716': {'kill': [27445]}})

# Stage 4 -------------------------------------------------------------------------------------------------------------------------
WAVES = 8
WAVE_MS = 20000
SIEGE = ('A prisoner who reaches the controls and fights no player takes 1 % off them every two seconds (guess); '
         'the objective shows what is left as a percentage (its count is 100 in event 412, derived)')


def siege(controls, objective, start, waves, label):
    trig = [on('start', {'spawn': 'controls'}),
            on('active:%d' % start, {'siege': 'controls', 'objective': objective, 'by': PRISONERS, 'radius': 8.0, 'percent': 1}, {'timer': 'wave_1', 'ms': 3000})]
    groups = {'controls': controls}
    for i in range(1, WAVES + 1):
        groups['wave_%d' % i] = group(waves(i), label, march=True, beats='controls', reach=8.0)
        do = [{'spawn': 'wave_%d' % i}]
        if i < WAVES:
            do.append({'timer': 'wave_%d' % (i + 1), 'ms': WAVE_MS})
        trig.append(on('timer:wave_%d' % i, *do))
    return groups, trig


# The ways of the sieges' prisoners to the controls. The server walks a unit in a straight line, so each has its points: the shortest
# way over the floors of the client's collision geometry (0.5 m grid, free of walls half a metre around, 1.9 m of headroom, steps
# up to 0.55 m; the start gate, which is open by then, left out), cut to its corners. The four ends are free spots at the controls.
WAYS = {
    '-145.62 -523.60 -331.59': [[-146.0, -524.94, -289.0], [-142.0, -525.03, -283.5], [-140.0, -525.0, -284.0], [-139.5, -524.69, -284.5], [-139.5, -524.06, -285.5], [-139.0, -523.75, -287.0]],
    '-166.12 -522.95 -332.75': [[-154.5, -524.16, -318.0], [-144.5, -525.03, -285.5], [-140.0, -525.0, -283.5], [-138.0, -523.75, -284.5], [-137.5, -523.5, -286.5]],
    '-143.22 -521.62 -362.62': [[-147.0, -522.94, -352.0], [-146.0, -524.94, -289.0], [-142.0, -525.03, -283.5], [-140.0, -525.0, -284.0], [-139.5, -524.69, -284.5], [-139.5, -524.06, -285.5], [-140.0, -523.75, -289.0], [-139.0, -523.37, -290.0], [-138.5, -523.37, -290.0]],
    '-169.38 -522.12 -359.73': [[-152.0, -523.66, -331.5], [-145.5, -524.97, -288.5], [-142.0, -525.03, -283.5], [-140.0, -525.0, -284.0], [-139.5, -524.69, -284.5], [-139.5, -524.06, -285.5], [-140.0, -523.75, -288.5]],
    '-147.79 -522.13 -373.69': [[-146.0, -524.94, -289.0], [-142.0, -525.03, -283.5], [-140.0, -525.0, -284.0], [-139.5, -524.69, -284.5], [-139.5, -524.06, -285.5], [-139.0, -523.75, -287.0]],
    '-155.74 -523.00 -376.07': [[-152.0, -523.78, -327.5], [-145.0, -525.0, -286.0], [-140.5, -525.03, -283.5], [-137.0, -523.5, -286.0], [-137.5, -523.5, -286.5]],
    '-160.01 -522.85 -376.31': [[-152.0, -523.66, -331.5], [-145.5, -524.97, -288.5], [-142.0, -525.03, -283.5], [-140.0, -525.0, -284.0], [-139.5, -524.69, -284.5], [-139.5, -524.06, -285.5], [-140.0, -523.75, -289.0], [-139.0, -523.37, -290.0], [-138.5, -523.37, -290.0]],
    '-163.87 -521.56 -374.52': [[-161.0, -522.97, -367.5], [-152.0, -523.59, -334.5], [-145.5, -524.97, -288.5], [-142.0, -525.03, -283.5], [-140.0, -525.0, -284.0], [-139.5, -524.69, -284.5], [-139.5, -524.06, -285.5], [-140.0, -523.75, -288.5]],
    '-231.36 -595.22 83.33': [[-231.5, -595.46, 104.0], [-230.0, -597.87, 108.5], [-224.0, -597.91, 126.5]],
    '-229.36 -595.30 85.33': [[-230.5, -595.46, 104.0], [-230.0, -597.87, 108.5], [-222.0, -597.87, 125.5]],
    '-236.19 -595.30 83.27': [[-234.5, -595.22, 96.5], [-234.0, -595.46, 104.0], [-229.5, -597.82, 109.0], [-225.0, -597.91, 128.0]],
    '-238.19 -595.18 85.27': [[-235.0, -595.3, 85.5], [-234.0, -595.46, 104.0], [-229.5, -597.82, 109.0], [-223.5, -597.91, 124.5]],
}


def attacker(cid, pos):
    u = unit(cid, pos, 180.0)
    return dict(u, way=WAYS[' '.join('%.2f' % v for v in u['at'])])


def gate_wave(i):
    spots = [50258, 50259, 50260, 50261] if i % 2 else [39554, 39556, 39557, 39558]
    return [attacker(PRISONERS[(i + k) % 4], wl(w)) for k, w in enumerate(spots)]


def room_wave(i):
    a, b = wl(38953), wl(39627)
    spots = [a, [a[0] + 2.0, a[1], a[2] + 2.0], b, [b[0] - 2.0, b[1], b[2] + 2.0]]
    return [attacker(PRISONERS[(i + k) % 4], p) for k, p in enumerate(spots)]


_g, _t = siege(group([unit(49719, wl(GATE), wl_yaw(GATE))], 'Creature2 49719 at the anchor of objective 1838, WorldLocation2 38982', 'derived', passive=True, stationary=True), 1838, 1836, gate_wave,
               'WorldLocation2 39554-39558 and 50258-50261 lie on the way to Void\'s Gate and no table names their use; that the waves come from them, four prisoners every 20 s, is a guess; their ways round the walls are read off the collision geometry of the client (derived)')
stage(412, 'Demented Demolition', _g, _t)
define(412, 'Demented Demolition', [[600], [1836, 1838]],
       'Objective 600 gathers the group at Void\'s Gate, then 1836 (hold it for 180 s, a TimedWin with flag 0x10) and 1838 (protect the Gate Controls 49719) run together (derived). ' + SIEGE, counts={'1838': 100})
_g, _t = siege(group([unit(49691, [-222.0, -595.0, 128.0], 180.0)], 'The one sighting of the Cloaking Controls in %s' % JH, 'reference', passive=True, stationary=True), 1987, 1886, room_wave,
               'WorldLocation2 38953 and 39627 are the entrance of the Master Control Room, by its elevator; that the waves come from there, four prisoners every 20 s, is a guess; their ways round the walls are read off the collision geometry of the client (derived)')
stage(414, 'Hidden Agendas', _g, _t, floor='control_room')
define(414, 'Hidden Agendas', [[1719], [1886, 1987]],
       'Objective 1719 gathers the group in the Master Control Room, then 1886 (hold it for 180 s, flag 0x10) and 1987 (protect the Cloaking Controls 49691) run together (derived); 1719 has no WorldLocation2: its area is WorldLocation2 39110, the middle of the room (guess). ' + SIEGE,
       counts={'1987': 100}, locations={'1719': ROOM}, radii={'1719': 14})
stage(404, 'The Sky Is Falling', {
    'generators': group(numbered([unit(48275, wl(i), wl_yaw(i), mounted=True) for i in GENERATORS]), 'WorldLocation2 22529-22532 are within two metres of the sightings of the Shield Generator in %s' % JH, 'derived', **STILL),
    'guards': group([u for i in GENERATORS for u in pack(wl(i), 4)], SEEN),
}, [on('start', {'spawn': 'generators'}, {'spawn': 'guards'})])
define(404, 'The Sky Is Falling', [[603, 1739]],
       'Objectives 603 (the prisoners at the generators) and 1739 (reboot four Shield Generators 48275) are both initial and the event fails after 209 s (derived). 603 has no count: four prisoners at each generator (guess). The meteors are not built',
       counts={'603': 16}, credit={'603': {'kill': PRISONERS}})

# Stage 5 -------------------------------------------------------------------------------------------------------------------------
stage(415, 'Catching a Ride', {
    'channelers': group([unit(50079, p, away(p, wl(38944))) for p in SIGHTINGS['channelers']], 'The six sightings of the Esper Channeler in %s' % JH, 'reference'),
    'vadim': group([unit(50752, wl(38944), wl_yaw(38944))], 'Creature2 50752 "Agent Vadim - Transport 5" at the anchor of objective 1897, WorldLocation2 38944', 'derived', passive=True, invulnerable=True, stationary=True),
}, [on('start', {'spawn': 'channelers'}, {'spawn': 'vadim'}), on('done:1720', {'fight': 'vadim', 'faction': 1450})])
define(415, 'Catching a Ride', [[1720], [1897]], 'Objective 1720 (the Espers who guard Vadim) is initial, 1897 (kill Agent Vadim) completes the event (derived); he joins the fight when they are dead (guess)',
       counts={'1720': 6}, credit={'1720': {'kill': [50079]}})
_bots = sightings('guardbots', YARD, 6, gap=6.0, radius=40.0)
stage(416, 'Final Exam', {
    'goldbough': group([unit(48846, wl(39860), wl_yaw(39860))], 'Creature2 48846 "Professor Goldbough - Nexus 5" at the anchor of objective 1721, WorldLocation2 39860', 'derived', passive=True, invulnerable=True, stationary=True),
    'bots': group([unit(68274 if i < 2 else 50184, p, away(p, YARD)) for i, p in enumerate(_bots)], 'Sightings of the Guardbots in the Yard (reference); two Enhanced (68274) and four Reprogrammed (50184) are a guess', passive=True, invulnerable=True),
    'anchors': group([unit(50156, p) for p in SIGHTINGS['anchors']], 'The six sightings of the Cryo Pod Anchor in %s; Creature2 50156 is neutral and takes the faction of the lab equipment (988) so that it can be hit (guess)' % JH, 'reference', faction=988, passive=True, stationary=True),
}, [on('start', {'spawn': 'goldbough'}, {'spawn': 'bots'}),
    on('done:1721', {'fight': 'goldbough', 'faction': 1450}, {'fight': 'bots', 'faction': 1450}, {'spawn': 'anchors'}, {'activate': 2107})])
define(416, 'Final Exam', [[1721], [1867]],
       'Objective 1721 (find Professor Goldbough in the Yard) is a gather objective for one player, 1867 (defeat her and her bots) completes the event, 2107 (cut five Cryo Pod tethers) runs beside it (derived). 1867 has no count: Goldbough and six bots (guess)',
       counts={'1867': 7}, credit={'1867': {'kill': [48846, 50184, 68274]}, '2107': {'kill': [50156]}}, radii={'1721': 20}, may_fail=[2107])
stage(417, "This Guy's a Riot!", {
    'jarak': group([unit(27445, wl(39325), wl_yaw(39325))], 'Creature2 27445 "PE417 Arkship 5" at the anchor of objective 1722, WorldLocation2 39325', 'derived'),
    'pods': group([unit(48937, p) for p in SIGHTINGS['pods']], 'The five sightings of the Gambler\'s Ruin Drop Pod in %s' % JH, 'reference', **STILL),
    'mercenaries': group([unit(MERCENARIES[i % 6], [p[0] + 2.5 * math.cos(k * math.pi), float(p[1]), float(p[2])]) for i, (p, k) in enumerate([(p, k) for p in SIGHTINGS['pods'] for k in range(2)])],
                         'Two Exile Mercenaries at each drop pod (guess); the pods are sightings', aggro=True),
}, [on('start', {'spawn': 'jarak'}), on('done:1722', {'spawn': 'pods'}, {'spawn': 'mercenaries'})])
define(417, "This Guy's a Riot!", [[1722], [1891]],
       'Objective 1722 (kill Jarak) is initial, 1891 (kill the Exile Mercenaries) completes the event (flag 0x10) and so comes after it (derived order, guess that they land when he is dead). 1891 has no count: two at each of the five pods (guess)',
       counts={'1722': 1, '1891': 10}, credit={'1722': {'kill': [27445]}, '1891': {'kill': MERCENARIES}})

# -- the reports between the stages ------------------------------------------------------------------------------------------------
REPORTS = {}
for _ev, _obj, _wl, _after, _where in (
        (449, 1916, 39185, [403], "the Warden's Office"), (450, 1917, 39186, [407], 'the entrance of Rockbreaker Mine'), (451, 1918, 39187, [405], 'Maximum Security'),
        (453, 1920, 39185, [406, 408, 413], "the Warden's Office"), (454, 1921, 39185, [409, 410, 411], "the Warden's Office")):
    REPORTS[str(_ev)] = {'after': _after, 'units': [unit(HOLOGRAM, wl(_wl), wl_yaw(_wl))], 'provenance': 'guess',
                         'basis': 'Objective %d meets Warden Rhadman at WorldLocation2 %d, %s (derived); the reports of the places follow the stage played there and the rest follow the stages in order (guess)' % (_obj, _wl, _where)}
    define(_ev, 'Holoreport', [[_obj]], 'Objective %d (flags 0x01 and 0x10) is the whole event: the group meets the Warden\'s image at WorldLocation2 %d (derived)' % (_obj, _wl))
REPORTS['456'] = {'after': [404, 412, 414], 'units': [unit(HOLOGRAM, wl(39185), wl_yaw(39185))], 'provenance': 'guess', 'basis': 'Objective 1922 meets Warden Rhadman at WorldLocation2 39185 (derived); it is the last of the reports, so it follows the fourth stage (guess)'}
define(456, 'Holoreport', [[1922]], 'Objective 1922 (flags 0x01 and 0x10) is the whole event: the group meets the Warden\'s image at WorldLocation2 39185 (derived)')

# -- kits and bosses -----------------------------------------------------------------------------------------------------------------
SPELLS = 'The abilities are those %s lists for the creature; casts, telegraphs and damage are the spells\' own (derived); when they come is a guess' % JH


def ability(name, spell, first, every, target='target'):
    return {'name': name, 'spell4_id': spell, 'first_ms': first, 'every_ms': every, 'jitter_ms': 1000, 'target': target, 'provenance': 'guess', 'basis': 'Spell4 %d (derived); the cadence is a guess' % spell}


def script(auto, abilities, leash, **kw):
    enc = {'tuning': {N: {'damage_scale': 1.0}}, 'leash_range': leash, 'auto_attack': auto, 'abilities': abilities,
           'phases': [{'id': 1, 'health_below': 100, 'provenance': 'guess', 'basis': 'One phase: the thresholds of the retail fight are not known'}]}
    enc.update(kw)
    return {'provenance': 'guess', 'basis': SPELLS, 'encounter': enc}


def kit(kid, name, creature, auto, abilities, leash=60.0, **kw):
    return {'id': kid, 'name': name, 'role': 'trash', 'creature_id': {N: creature}, 'provenance': 'derived', 'basis': 'Creature2 %d' % creature, 'script': script(auto, abilities, leash, events=False, **kw)}


def kits():
    out = []
    for cid in PRISONERS + ROAMERS:
        weapon = WEAPONS.get(cid)
        if weapon == GUN:
            out.append(kit('prisoner-%d' % cid, 'Gun-Wielding Prisoner', cid, BLOWS[GUN], [ability('Longshot', 46402, 6000, 13000)]))
        elif weapon:
            out.append(kit('prisoner-%d' % cid, 'Shovel-Wielding Prisoner' if weapon == SHOVEL else 'Wrench-Wielding Prisoner', cid, BLOWS[weapon], [ability('Whirlwind', 46400, 6000, 13000, 'self')]))
        else:
            out.append(kit('prisoner-%d' % cid, 'Rioting Prisoner', cid, BLOWS[None], [ability('Flourishing Combo', 46398, 5000, 11000)]))
    for cid in INMATES:
        out.append(kit('inmate-%d' % cid, 'Max-Sec Inmate', cid, False, [ability('Telekinetic Strike', 32829, 1000, 4000)]))
    out.append(kit('esper-channeler', 'Esper Channeler', 50079, False, [ability('Telekinetic Strike', 32829, 1500, 5000)]))
    out.append(kit('prison-defense-gun', 'Prison Defense Gun', 28150, False, [ability('Defense Gun Blast', 46693, 4000, 9000, 'random_player')], leash=200.0, stationary=True))
    for cid in (48715, 52426, 50184, 68274):
        out.append(kit('guardbot-%d' % cid, 'Enhanced Guardbot' if cid == 68274 else 'Reprogrammed Guardbot', cid, [65735], [ability('Chain Gun', 66148, 5000, 11000), ability('Default Attack Sequence', 66352, 9000, 15000)]))
    for i, cid in enumerate(MERCENARIES):
        out.append(kit('mercenary-%d' % cid, 'Exile Mercenary', cid, [65717], [ability('Shell Storm', 66281, 5000, 12000)]) if i % 2 == 0
                   else kit('mercenary-%d' % cid, 'Exile Mercenary', cid, [65950, 65951], [ability('Triple Threat', 66275, 5000, 12000)]))
    return out


def boss(bid, name, creature, health, scr):
    return {'id': bid, 'name': name, 'creature_id': {N: creature}, 'role': 'boss', 'notes': '%s, %s health in %s' % (name, format(health, ','), JH), 'script': scr, 'sources': [GUIDE],
            'provenance': 'reference', 'basis': '%s lists the health and the abilities' % JH}


def bosses():
    vadim = [ability('Telekinetic Strike', 51591, 4000, 7000), ability('Shockwave', 32630, 9000, 18000, 'self')]
    goldbough = [ability('Loftice Cannon', 47731, 5000, 9000)]
    jarak = [ability('Shockwave', 65991, 5000, 13000), ability('Wild Swing', 32563, 9000, 14000), ability('Smiting Blow', 32513, 13000, 17000), ability('Whirlwind', 46400, 17000, 19000, 'self')]
    return [
        boss('vadim', 'Agent Vadim (Mind Games)', 27446, 78180, script(False, vadim, 90.0)),
        boss('goldbough', 'Professor Goldbough (Intro to Mad Science)', 48517, 55000, script([65717], goldbough, 90.0)),
        boss('jarak', 'Jarak', 27445, 101880, script([32510, 47835], jarak, 90.0, interrupt_armor=1)),
        boss('vadim_final', 'Agent Vadim (Catching a Ride)', 50752, 77000, script(False, vadim + [ability('No One Can Hear You', 48162, 14000, 21000, 'random_player')], 90.0)),
        boss('goldbough_final', 'Professor Goldbough (Final Exam)', 48846, 55000, script([65717], goldbough, 90.0)),
    ]


# -- what stands from the start -----------------------------------------------------------------------------------------------------------
PAD = wl(39688)
UP = wl(39905)
# floor: (the console's WorldLocation2, the arrival's WorldLocation2, the console's prop yaw)
ELEVATORS = {'max_security': (39896, 39628, 59.3), 'control_room': (39895, 39627, -118.5)}
MAIN_ARRIVAL = 20975


def spawn_entry(sid, creature, name, pos, yaw, basis, **extra):
    f = row('Creature2', creature)['factionId']
    return dict({'id': sid, 'creature_id': {N: creature}, 'name': name, 'position': pos, 'yaw': yaw, 'provenance': 'guess', 'basis': basis, 'faction1': f, 'faction2': f}, **extra)


EXIT_BASIS = 'Creature2 36869 "Exit Simulation" (the exit the adventures share) on a sighting in %s (reference); entity type 14 (portal) and its display as in the other adventures (guess)' % JH


# The doors. The client draws a door prop of its map shut until a door unit bound to it (ServerEntityCreate's ActivePropId) says
# open. (prop, creature, display, name, position, yaw, open from the start, where): read from Map/AdventureAstrovoidPrison and the
# layout STR_ShipHand_003 it places as prop 5540203 with tools/research/expedition_door_props.py's readers.
FACILITY = 5540203
DOORS = [
    (3551653, 28242, 33127, 'Entrance Gate', [-156.56, -525.2, -299.14], 172.6, False, "PRP_Fence_ImperiumMilitary_004 across Void's Gate, between the arrival pad and the Yard"),
    (5543946, 28242, 24641, 'Entrance Gate', [-243.51, -506.36, -133.28], 1.6, True, 'PRP_Fence_ImperiumMilitaryQuest_000 between the Yard and its western part'),
    (5543683, 28242, 24641, 'Entrance Gate', [-367.74, -465.52, -200.87], 154.6, True, 'PRP_Fence_ImperiumMilitaryQuest_000 in the gate to the shield generators and the lab'),
    (5681212, 27494, 24764, "Warden's Office Door", [-252.72, -495.75, 75.02], 153.7, True, "PRP_Shiphand_Door_000, 9 m from the Warden's Office (WorldLocation2 39185)"),
    ((11714 << 32) | FACILITY, 50233, 24764, 'Prisoner Entrance Door', [-205.76, -498.43, -19.8], 153.7, True, "PRP_Shiphand_Door_000 of the main facility, the one nearest the Yard"),
] + [((prop << 32) | FACILITY, 50232, 24764, 'Gen Pop Door', pos, yaw, True, 'PRP_Shiphand_Door_000 of the main facility') for prop, pos, yaw in (
    (3925, [-261.32, -498.43, -3.49], -116.3), (3851, [-185.19, -498.43, 34.17], -116.3), (3850, [-312.9, -506.45, 69.47], -161.3),
    (11718, [-234.14, -503.31, 120.75], -116.3), (3852, [-207.58, -503.75, 134.01], -116.3), (11720, [-332.17, -503.24, 157.35], 153.7))] + [
    # Maximum Security (Map/AdvAstroVoidPrisonPlugMap, moved into its socket): layout STR_ShipHand_000, placed as prop 1181232
    ((3169 << 32) | 1181232, 49378, 25963, 'Open Door', [-274.28, -955.45, 967.15], 91.6, True, "PRP_Fence_ProtostarSpaceGeneric_009 of Maximum Security, the gate 6 m in front of the elevator, on the only way to the inmates (49378's own model; bound with the plug's WorldSocket 1749, a guess)"),
]


def doors():
    out = []
    for i, (prop, creature, display, name, pos, yaw, is_open, where) in enumerate(DOORS):
        when = 'open from the start (designed: no door locks a group in)' if is_open else 'shut until the group has heard the Warden\'s hologram before it (guess)'
        out.append(spawn_entry('riot-door-%d' % (i + 1), creature, name, pos, yaw,
                               '%s: the door unit is bound to the map prop by ActivePropId %d and stands on it (derived). That Creature2 %d is this door\'s is a guess; %s' % (where, prop, creature, when),
                               role='door', phase=0, entity_type=4, display_info=display, active_prop_id=prop, **({'socket_id': PLUG_SOCKET} if pos[1] < -900 else {}), **({'open': True} if is_open else {})))
    return out


def spawns():
    out = [spawn_entry('riot-exit', 36869, 'Exit Simulation', [-187.0, -518.0, -464.0], 0.0, EXIT_BASIS, role='portal', phase=0, entity_type=14, display_info=22237),
           spawn_entry('riot-elevator', 27501, 'Elevator', UP, 50.2, 'Creature2 27501 at WorldLocation2 39905, within a metre of its sighting in %s (derived)' % JH, role='door', phase=0)]
    for name, (console, _arrival, yaw) in ELEVATORS.items():
        out.append(spawn_entry('riot-elevator-%s' % name.replace('_', '-'), 27525, 'Elevator to Main Facility', wl(console), yaw,
                               'Creature2 27525 at WorldLocation2 %d, on the wall monitor the map draws there (its model; position and yaw derived)' % console, role='door', phase=0))
    out += doors()
    where = {'vadim': 38776, 'goldbough': 38930, 'jarak': 39102, 'vadim_final': 38944, 'goldbough_final': 39860}
    for i, b in enumerate(bosses()):
        out.append(spawn_entry('riot-%s' % b['id'].replace('_', '-'), b['creature_id'][N], b['name'].split(' (')[0], wl(where[b['id']]), wl_yaw(where[b['id']]),
                               'WorldLocation2 %d anchors the boss\'s objective (derived); the stage spawns the boss' % where[b['id']], role='boss', encounter=b['id'], phase=3 if i < 3 else 5))
    return out


def routes():
    plots = {'vadim': [403, 406, 409, 412, 415], 'goldbough': [407, 413, 410, 404, 416], 'jarak': [405, 408, 411, 414, 417]}
    vote = 'PublicEventVote %d: its option texts name the missions in this order'
    riot = spread('prisoners', 24, lambda p: p[1] < -505 and -230 < p[0] < -80 and -260 < p[2] < -90)
    return {
        'votes': {str(v): {'options': o, 'provenance': 'derived', 'basis': vote % v} for v, o in ((42, [403, 407, 405]), (43, [406, 413, 408]), (44, [404, 414]), (50, [412, 414]), (51, [412, 404]))},
        'plots': dict({k: {'stages': v} for k, v in plots.items()}, provenance='derived',
                      basis='The Creature2 rows tag each event with its plot: "Transport" 1-5 (Agent Vadim), "Nexus" 1-5 (Professor Goldbough), "Arkship" 1-5 (Jarak)'),
        'rule': {'same_plot': {'vadim': 'jarak', 'goldbough': 'jarak', 'jarak': 'vadim'}, 'provenance': 'reference',
                 'basis': ('The boss of the third stage is of a plot chosen in neither of the first two; the fourth vote offers the other two plots (PublicEventVote 44, 50 and 51 are these three pairs, derived), and the finale is the plot not chosen there. '
                           'Read off thirteen runs on video, which all fit: ' + ', '.join(VIDEOS) + '. When the first two stages are of one plot two bosses remain; Jarak came after two stages of Vadim and after two of Goldbough, Vadim after two of Jarak (reference, a video each); that the choice is fixed, as every pair of choices is in the Hycrest Insurrection, is a guess')},
        'final_vote': {'vadim': 44, 'goldbough': 50, 'jarak': 51},
        'reports': REPORTS,
        'stages': STAGES,
        'weapons': {'auras': {str(c): s for c, s in WEAPONS.items()}, 'blows': {str(c): BLOWS[WEAPONS.get(c)] for c in PRISONERS}, 'provenance': 'guess',
                    'basis': 'Spell4 32566, 32567 and 32571 "Weapon Display" put the weapon in hand and change the name (derived); which prisoner carries which is a guess. Their blows are the auto-attacks the client has of those weapons, "[AUTO-ATTACK] Astrovoid Adv" (derived); that they strike a guard or the controls with them every 2 s is a guess'},
        'riot': group([unit(ROAMERS[i % 2], p) for i, p in enumerate(riot)], 'Twenty-four places in the Yard, spread over the sightings of prisoners in %s (reference); how many stood there at a time is a guess. They count for no objective' % JH),
        'elevators': {'main': {'creature_id': 27501, 'at': wl(MAIN_ARRIVAL)}, 'back': 27525, 'floors': {f: {'at': wl(a)} for f, (_c, a, _y) in ELEVATORS.items()}, 'provenance': 'guess',
                      'basis': 'Spell4 59773 and 59774 name the elevator\'s two destinations, Maximum Security and the Master Control Room (derived). WorldLocation2 39628, 39627 and 20975, all of radius 1, lie on the floor in front of the three consoles and no table names their use: the group is let out there (guess)'},
        'gate': {'creature_id': 28242, 'provenance': 'guess', 'basis': 'Creature2 28242 "Entrance Gate - AstrovoidAdv": opened when objective 2074 (the hologram before it) is done, and by the main event if it is still shut'},
        'main': {'event': 179, 'objective': 1714, 'provenance': 'derived', 'basis': 'Objective 1714 of event 179 has flags 0x01 and 0x10: it is open from the start and completes the adventure'},
        'exit': {'creature_id': 36869, 'entity_type': 14, 'display_info': 22237, 'at': {'415': [-182.0, -520.0, -374.0], '416': [-120.0, -525.0, -190.0], '417': [-120.0, -525.0, -190.0]}, 'provenance': 'guess', 'basis': EXIT_BASIS + '; in the Yard it stands near the finale (guess)'},
    }


def main():
    define(179, 'Riot in the Void', [[1714]],
           'Objective 1714 completes the adventure (derived). The timed objectives 606 and 607 belong to an older intro and are not built. Every medalPointValue is 0: a finished run is bronze (5000 points); the silver and gold clocks are not built',
           omit=[606, 607], medal='points', points={'1714': 5000}, counts={'1714': 1})
    DEFS[179]['thresholds'] = [5000, 7500, 10000]
    doc = json.load(open(DOC_PATH))
    doc['spawns'] = spawns()
    doc['encounters'] = bosses()
    doc['trash'] = kits()
    doc['routes'] = routes()
    doc['faction'] = 'Dominion'
    # Maximum Security is not in the map itself: it is a plug the server puts in one of the map's sockets.
    doc['plugs'] = [{'socket': PLUG_SOCKET, 'world': 1442, 'provenance': 'derived',
                     'basis': 'World 1442 (Map/AdvAstroVoidPrisonPlugMap, 14 x 14 cells) in WorldSocket 1749 (14 x 14 cells, x -480 to -32, z 672 to 1120): set down there by the two rows\' heights (plugAverageHeight, averageHeight) its floor lies under all eleven WorldLocation2 rows of Maximum Security and 87 of the 88 sightings of its inmates (within a metre), and the map itself has no floor there'}]
    for e in doc['entrances']:
        if e['kind'] == 'start':
            e['position'] = floor(e['position'])
    doc['entrances'] = [e for e in doc['entrances'] if e.get('kind') != 'exit_portal'] + [
        {'kind': 'exit_portal', 'label': 'Exit Simulation (portal)', 'world_id': WORLD, 'creature_id': 36869, 'position': [-187.0, -518.0, -464.0], 'yaw': 0.0, 'provenance': 'guess', 'basis': EXIT_BASIS}]
    doc['lockout'] = {'period': 'none', 'provenance': 'reference', 'basis': 'Adventures had no lockout'}
    doc['medals'] = {'event_id': 179, 'provenance': 'guess', 'basis': 'See event 179 in public_event_dungeons.json: a finished run is bronze'}
    doc['generated_by'] = 'tools/research/riot_in_the_void.py over tools/research/dungeons/gen_json.py'
    json.dump(canonicalise(doc), open(DOC_PATH, 'w'), indent=1, ensure_ascii=False)
    path = os.path.join(DATA, 'public_event_dungeons.json')
    d = json.load(open(path))
    keep = [e for e in d['events'] if e['id'] not in DEFS]
    d['events'] = keep + [DEFS[k] for k in sorted(DEFS)]
    json.dump(canonicalise(d), open(path, 'w'), indent=2)
    print('riot-in-the-void.json: %d spawns, %d kits, %d bosses, %d stages; %d events' % (len(doc['spawns']), len(doc['trash']), len(doc['encounters']), len(STAGES), len(DEFS)))


if __name__ == '__main__':
    main()
