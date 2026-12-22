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
  * the objects of the optional objectives (Totems of Flame, Tech Clusters) stand on their sightings;
  * every spawn of the Moldwood Corruption has phase 2 and every spawn of the Temple of the Life-Speaker
    phase 3: a run has one of the two wings, and the map script brings in the one it drew;
  * the door of Selene's room is bound to the map's prop.

Input: an extract of the archive for the dungeon (made on a machine with the archive; not part of this
repository), a JSON with `creatures` (the archive's creatures rows by id) and `sightings` (its
coordinates rows of those creatures, `loc` the creature).

    python3 -I tools/research/swordmaiden_jabbithole.py EXTRACT.json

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
    ('ssm-approach-1', HUB, 4258, -4184, SP, [CS]),
    ('ssm-approach-2', HUB, 4234, -4155, CS, [CS, SP]),
    ('ssm-approach-3', HUB, 4201, -4125, CS, [SP]),
    ('ssm-approach-4', HUB, 4244, -4092, BM, [BM, LS]),
    ('ssm-approach-5', HUB, 4162, -4035, BM, [BM, LS]),
    ('ssm-approach-6', HUB, 4100, -3990, CS, [SP]),
    ('ssm-approach-7', HUB, 4132, -3977, SP, [CS]),
    ('ssm-approach-8', HUB, 4178, -3876, BM, [BM, LS]),
    ('ssm-approach-9', HUB, 4250, -3771, LS, [BM, BM]),
    # The paths around the Inner Sanctum.
    ('ssm-hub-1', HUB, 4361, -3480, MAU, []),
    ('ssm-hub-2', HUB, 4465, -3423, MAU, []),
    ('ssm-hub-3', HUB, 4085, -3197, MAU, []),
    ('ssm-hub-4', HUB, 4156, -3155, MAU, []),
    ('ssm-hub-5', HUB, 4018, -3462, MAU, []),
    ('ssm-hub-6', HUB, 3963, -3292, SWM, [SWM]),
    ('ssm-hub-7', HUB, 4247, -3033, SWM, [SWM]),
    ('ssm-hub-8', HUB, 4510, -3311, SWM, [SWM]),
    ('ssm-hub-9', HUB, 4278, -3574, SWM, [SWM]),
    ('ssm-hub-10', HUB, 4052, -3517, SWM, []),
    ('ssm-hub-11', HUB, 4376, -3544, SWM, []),
    # Moldwood Corruption.
    ('ssm-moldwood-1', MOLDWOOD, 3896, -3656, DEA, [PRE]),
    ('ssm-moldwood-2', MOLDWOOD, 3938, -3750, CRA, []),
    ('ssm-moldwood-3', MOLDWOOD, 3867, -3264, COR, [COR]),
    ('ssm-moldwood-4', MOLDWOOD, 3783, -3289, CRA, [CRA]),
    ('ssm-moldwood-5', MOLDWOOD, 3813, -3333, CRA, []),
    ('ssm-moldwood-6', MOLDWOOD, 3772, -3351, COR, [COR]),
    ('ssm-moldwood-7', MOLDWOOD, 3751, -3181, COR, []),
    ('ssm-moldwood-8', MOLDWOOD, 3713, -3230, TAC, [SLA]),
    ('ssm-moldwood-9', MOLDWOOD, 3642, -3140, TAC, [SLA]),
    ('ssm-moldwood-10', MOLDWOOD, 3608, -3161, CRA, []),
    ('ssm-moldwood-11', MOLDWOOD, 3572, -3196, TAC, [SLA]),
    ('ssm-moldwood-12', MOLDWOOD, 3580, -3259, COR, [COR]),
    ('ssm-moldwood-13', MOLDWOOD, 3368, -3335, PEEP, [PEEP]),
    ('ssm-moldwood-14', MOLDWOOD, 3391, -3407, TAC, [SLA]),
    ('ssm-moldwood-15', MOLDWOOD, 3370, -3530, PEEP, [PEEP]),
    ('ssm-moldwood-16', MOLDWOOD, 3460, -3465, PEEP, [PEEP]),
    ('ssm-moldwood-17', MOLDWOOD, 3482, -3557, COR, []),
    ('ssm-moldwood-18', MOLDWOOD, 3350, -3343, GOR, [GOR]),
    ('ssm-moldwood-19', MOLDWOOD, 3383, -3531, GOR, []),
    ('ssm-moldwood-20', MOLDWOOD, 3460, -3478, GOR, []),
    # Temple of the Life-Speaker.
    ('ssm-temple-1', TEMPLE, 4714, -3322, DEA, [PRE]),
    ('ssm-temple-2', TEMPLE, 4671, -3247, HIV, [SWA]),
    ('ssm-temple-3', TEMPLE, 4678, -3536, HIV, [SWA, SWA]),
    ('ssm-temple-4', TEMPLE, 4772, -3307, HIV, [SWA, SWA]),
    ('ssm-temple-5', TEMPLE, 4840, -3208, HIV, [SWA, SWA]),
    ('ssm-temple-6', TEMPLE, 4905, -3197, HIV, [SWA]),
    ('ssm-temple-7', TEMPLE, 4818, -3322, PRI, [PRI]),
    ('ssm-temple-8', TEMPLE, 4951, -3186, DEA, [PRE, PRE]),
    ('ssm-temple-9', TEMPLE, 4973, -3313, PRI, []),
    # Lifeweaver Terrace.
    ('ssm-terrace-1', HUB, 4219, -2867, INI, [BIN]),
    ('ssm-terrace-2', HUB, 4097, -2765, BIN, [INI]),
    ('ssm-terrace-3', HUB, 4184, -2791, WAR, []),
    ('ssm-terrace-4', HUB, 4248, -2663, BIN, [INI]),
    ('ssm-terrace-5', HUB, 4340, -2678, WAR, []),
    ('ssm-terrace-6', HUB, 4125, -2572, BIN, [INI]),
    ('ssm-terrace-7', HUB, 4238, -2582, WAR, []),
    ('ssm-terrace-8', HUB, 4305, -2550, BIN, [INI]),
    ('ssm-terrace-9', HUB, 4361, -2859, SPI, []),
    ('ssm-terrace-10', HUB, 4296, -2843, SPI, []),
    ('ssm-terrace-11', HUB, 4198, -2709, SPI, []),
    ('ssm-terrace-12', HUB, 4335, -2613, SPI, []),
    ('ssm-terrace-13', HUB, 4244, -2534, SPI, []),
    ('ssm-terrace-14', HUB, 4438, -2878, SPI, []),
]

# (id prefix, archive name, Creature2, objective, phase, what, places the archive lacks: x, y, z, why)
OBJECTS = [
    ('ssm-tech', 'Lifeweaver Tech Cluster', 43171, 496, HUB, 'e496 "Sabotage Lifeweaver Tech Clusters" (TG5755)', []),
    ('ssm-totem', 'Torine Totem of Flame', 43173, 499, TEMPLE, 'e499 "Destroy Torine Totems of Flame" (TG5756)',
     [((4817.0, -785.5, -3460.0), 'a Corrupted Elder Priestess was seen here, so it is floor'),
      ((4960.0, -780.5, -3446.0), 'a Corrupted Elder Priestess was seen here, so it is floor'),
      ((4828.0, -789.5, -3178.0), 'a Corrupted Elder Priestess was seen here, so it is floor')]),
]
TOTEMS = 8  # objective 499's count (derived)
# The Soul Spores (70947) came with free-to-play, after the archive: one 5 m beside each Moldwood Gorger (guess).
SPORE_GAP = 5.0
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
    for i, g in enumerate(gorgers):
        x, y, z = g['position']
        out.append(phased({
            'id': 'ssm-spore-%d' % (i + 1), 'creature_id': {N: 70947}, 'name': 'Soul Spore',
            'position': [round(x + SPORE_GAP, 2), y, z], 'yaw': 0.0, 'role': 'object', 'objective': 497,
            'faction1': 219, 'faction2': 219, 'provenance': 'guess',
            'basis': 'Creature2 70947, objective 497 e497 "Use the Soul Spore on Moldwood Gorgers" (derived). It came with '
                     'free-to-play, after the archive: %.0f m beside the Gorger %s (guess).' % (SPORE_GAP, g['id'])}, MOLDWOOD))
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


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    by_name = sightings(json.load(open(sys.argv[1])))
    doc = json.load(open(DOC_PATH))
    entrances(doc)

    kept = [s for s in doc['spawns'] if s.get('role') and s.get('objective') is None and s['id'] != 'ssm-exit-start']
    for s in kept:
        if s['id'] in BOSS_PHASE:
            phased(s, BOSS_PHASE[s['id']])
        if s['id'] == 'ssm-selene':
            s.update(position=[4248.0, -785.21, -3312.0], yaw=0.0, provenance='reference',
                     basis='The place she was seen at in %s; the height is WorldLocation2 44541\'s, 11 m from it (derived). The '
                           'objective\'s own anchor, WorldLocation2 22128, lies 9 m under this floor. She arrives when her '
                           'escort ends (the map script starts the event\'s phase 1).' % ARCHIVE)
        if s['id'] == 'ssm-exit':
            s.update(position=[4246.15, -774.58, -3250.54], yaw=-10.2,
                     basis='Creature2 41148 (InstancePortal 53) on WorldLocation2 44407, the anchor at the far end of Selene\'s '
                           'room (guess). Entity type 14 (portal) with the display of the entrance portal (guess).')
    start_exit = dict(next(s for s in kept if s['id'] == 'ssm-exit'))
    start_exit.update(id='ssm-exit-start', creature_id={N: 52412}, name='Exit the Sanctuary of the Swordmaiden',
                      position=[4259.0, -825.5, -4264.0], yaw=176.5, provenance='reference',
                      basis='Creature2 52412 (InstancePortal 51); the place is its sighting in %s. Entity type 14 (portal) with '
                            'the display of the entrance portal (guess).' % ARCHIVE)
    trash = trash_spawns(by_name)
    gorgers = [s for s in trash if s['name'] == GOR]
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
    print('patched sanctuary-of-the-swordmaiden.json: %d spawns (%d of packs)' % (len(doc['spawns']), len(trash)))


if __name__ == '__main__':
    main()
