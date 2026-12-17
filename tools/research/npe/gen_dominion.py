"""Generate the Dominion arkship tutorial (the Destiny, world 1634) instance data
(bezgelor.instance.v2 plus a `tutorial` block, variant "arkship") from the client
tables, the counterpart of gen_arkship.py (the Exile Gambler's Ruin, world 1537).

There is no spawn capture of this map either: every spawn is placed on the map's
own WorldLocation2 anchors (quest givers and receivers on their quest's receiver
location, objects and targets on their objective marker), labelled derived when
the anchor names the creature's spot and guess otherwise. docs/dungeons/dominion-arkship.md
explains the joins and what is not built.

    RESEARCH_CACHE=<dir with tbl.pkl> python3 tools/research/npe/gen_dominion.py

The cache needs the WorldLocation2 table (tools/research/extract.py writes it).
"""
import json, math, os, sys
import os as _os
import sys as _sys
_sys.path.insert(0, _os.path.join(_os.path.dirname(_os.path.abspath(__file__)), '../..', 'provenance'))
from canon import canonicalise  # noqa: E402  (provenance + basis, docs/design/provenance.md)

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from q import T  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, '..', '..', '..'))
OUT = os.path.join(ROOT, 'apps/bezgelor_data/priv/data/instances/dominion-arkship.json')
WL = {r['ID']: r for r in T['WorldLocation2']}


def yaw_deg(w):
    """Yaw about +y in degrees from a WorldLocation2 facing quaternion (x, y, z, w)."""
    return round(math.degrees(2 * math.atan2(w['facing1'], w['facing3'])), 1)


def pos(w):
    return [round(w['position0'], 2), round(w['position1'], 2), round(w['position2'], 2)]


def loc(wl_id, label, source, basis, zone=None, yaw=None):
    w = WL[wl_id]
    return {'label': label, 'world_id': w['worldId'], 'zone_id': zone if zone is not None else w['worldZoneId'],
            'world_location_id': wl_id, 'position': pos(w), 'yaw': yaw if yaw is not None else yaw_deg(w),
            'source': source, 'basis': basis}


def spawn(sid, label, creature_id, at, source, basis, faction='both', group='always', yaw=None, role='flavour'):
    w = WL[at]
    return {'id': sid, 'label': label, 'creature_id': {'normal': creature_id}, 'position': pos(w),
            'yaw': yaw if yaw is not None else yaw_deg(w), 'role': role, 'faction': faction, 'group': group,
            'source': source, 'basis': '%s (WorldLocation2 %d)' % (basis, at)}


def ring(sid, label, creature_id, wl_id, radius, n, basis, role='add', start=0.0, source='guess'):
    """`n` spawns on a circle of `radius` around WorldLocation2 `wl_id` (its height)."""
    w = WL[wl_id]
    out = []
    for i in range(n):
        a = start + 2 * math.pi * i / n
        p = [round(w['position0'] + radius * math.cos(a), 2), round(w['position1'], 2), round(w['position2'] + radius * math.sin(a), 2)]
        out.append({'id': '%s_%d' % (sid, i + 1), 'label': label, 'creature_id': {'normal': creature_id}, 'position': p,
                    'yaw': round(math.degrees(a + math.pi), 1), 'role': role, 'faction': 'both', 'group': 'always',
                    'source': source,
                    'basis': '%s; on a %.0f-unit circle around WorldLocation2 %d' % (basis, radius, wl_id)})
    return out


# The Veteran landings of Quest2 7057 "Ready for the Big Time" (NexusForever character_create, creationStart 3).
DESTINATIONS = {
    'crimson_isle': {'label': 'Crimson Isle landing (Lieutenant Ticus)', 'world_id': 870, 'zone_id': 0,
                     'position': [-8261.398, -995.471, -242.3648], 'yaw': round(math.degrees(-2.215535), 1),
                     'source': 'derived', 'basis': 'NF character_create Dominion Draken/Chua Veteran; Lieutenant Ticus 53620 '
                     '(Bon Voyage 10530 receiver, WorldLocation2 42150) stands 7 units away'},
    'levian_bay': {'label': 'Levian Bay landing (Lieutenant Ticus)', 'world_id': 1387, 'zone_id': 0,
                   'position': [-3835.341, -980.2174, -6050.524], 'yaw': round(math.degrees(-0.45682), 1),
                   'source': 'derived', 'basis': 'NF character_create Dominion Cassian/Mechari Veteran; Lieutenant Ticus 53619 '
                   '(Bon Voyage 10530 receiver) stands 3 units away'},
}

LOCATIONS = {
    'cap_start': loc(50231, 'Cryo Awakening Protocol start', 'guess',
                     'WorldLocation2 50231 (with 50637/50638 on the same spot) at the south end of zone 4844, whose anchors '
                     'line up along x 4088 from it to Noelia (50629): the mirror of the Exile map\'s 50230'),
    'cryo_bay': loc(38721, 'Cryo-Recovery, where the character wakes', 'guess',
                    'WorldLocation2 38721, the far end of the x 769 corridor of zone 1679 that runs to Emperor Myrcalus (42655)'),
    'garden': loc(39795, 'Garden of the Vigilant, the tram stop', 'guess',
                  'WorldLocation2 39795, the tram stop north of Mondo\'s Lab on the same x (806) as the Cryo-Recovery stop (41412)'),
    'behavioral': loc(40665, 'Behavioral Research Facility, beside Kezrek Warbringer', 'guess',
                      'WorldLocation2 40665 five units from Kezrek\'s receiver location 40616'),
    'main_bridge': loc(50562, 'Main Bridge, beside Axis Pheydra', 'guess',
                       'WorldLocation2 50562 three units from Axis Pheydra\'s objective marker 50384'),
    'departures': loc(40664, 'Departures Terminal B', 'guess',
                      'WorldLocation2 40664, the first anchor of zone 2994, which the Sanctorium teleporter 42729 leads to'),
}

SPAWNS = (
    # Cryo Awakening Protocol 10108 (zone 4844, the same pre-tutorial as the Exile map)
    [spawn('noelia', 'Noelia', 47431, 50629, 'derived', 'Cryo Awakening Protocol 10108 receiver location', role='helper')]
    + ring('holobot_w', 'Holobot', 47436, 50633, 8.0, 5, 'Objective 19320 area (radius 15), TargetGroup 13001 "Pre-Tutorial - Combat Kill Targets"')
    + ring('holobot_e', 'Holobot', 47436, 50634, 8.0, 5, 'Objective 19320 area (radius 15)')
    # Cryo-Recovery: Rise and Shine 6992
    + [spawn('pheydra_giver', 'Axis Pheydra', 49941, 39808, 'guess',
             'Rise and Shine giver; the corridor anchor nearest the wake-up spot', role='helper'),
       spawn('myrcalus', 'Emperor Myrcalus', 52584, 42655, 'derived', 'Rise and Shine 6992 receiver location', role='helper'),
       spawn('scanner', 'Cerebral Scanner Console', 50312, 39821, 'derived', 'Objective 12875 marker', role='object'),
       spawn('citizen', 'Apprehensive Citizen', 52546, 42883, 'guess', 'Objective 12875: the citizen to scan, on an anchor beside the console'),
       spawn('suspect', 'Particularly Suspicious Citizen', 54184, 42659, 'derived', 'Objective 19154 marker', role='object'),
       spawn('pheydra_tram', 'Axis Pheydra', 71210, 50529, 'derived', 'Objective 19190 marker, near the tram', role='helper')]
    + ring('phantom', 'Jaillyn\'s Phantom', 71087, 50326, 20.0, 3, 'Objective 19156 area (radius 45), TargetGroup 14036')
    # Mondo's Lab: Moving Targets 6994
    + [spawn('mondo', 'Mondo Zax', 54243, 25217, 'derived', 'Objective 16149 marker', role='helper'),
       spawn('rehabilitator', 'Cerebral Rehabilitator', 52246, 41283, 'derived', 'Objective 19183 marker', role='object')]
    + ring('citizen_w', 'Unfortunate Citizen', 52178, 25733, 12.0, 2, 'Objective 12873 area 1 (radius 29), TargetGroup 14041')
    + ring('citizen_e', 'Unfortunate Citizen', 52178, 41305, 12.0, 2, 'Objective 12873 area 2 (radius 37), TargetGroup 14041', start=0.7)
    # Behavioral Research Facility: Misplaced Mordesh 7013, Burning Trees, Busting Skulls 7017
    + [spawn('kezrek', 'Kezrek Warbringer', 32864, 25529, 'derived', 'Moving Targets 6994 receiver location', role='helper'),
       spawn('orderly', 'Chief Orderly', 71165, 50360, 'derived', 'Objective 16103 marker', role='helper')]
    + ring('test_subject_a', 'Mordesh Test Subject', 71168, 50360, 12.0, 2, 'Objective 16104 (event 628) TargetGroup 14042', start=0.4)
    + ring('test_subject_b', 'Mordesh Test Subject', 71169, 50360, 12.0, 2, 'Objective 16104 (event 628) TargetGroup 14042', start=2.0)
    + ring('sapling', 'Sapling', 50883, 40514, 18.0, 3, 'Objective 16111 area (radius 93), TargetGroup 7482', role='object')
    # Arkship Intellicore, Main Bridge, Sanctorium: Seizing the Saboteur 7018
    + [spawn('jaillyn_boss', 'Psi-Armored Jaillyn Sweetspur', 71195, 40631, 'derived', 'Objective 12806 marker', role='boss'),
       spawn('prisoner', 'Jaillyn Sweetspur', 71178, 50587, 'derived', 'Objective 19186 marker', role='object'),
       spawn('pheydra_bridge', 'Axis Pheydra', 71182, 50384, 'derived', 'Objective 19185 marker on the Main Bridge', role='helper'),
       spawn('pheydra_sanctorium', 'Axis Pheydra', 52557, 41413, 'derived', 'Seizing the Saboteur 7018 receiver location', role='helper')]
    # Departures Terminal B and Shuttle Bay 46: Ready for the Big Time 7057
    + [spawn('zin', 'Artemis Zin', 51117, 40658, 'derived', 'Objective 16131 marker', role='helper'),
       spawn('juro', 'Chancellor Juro Takigurian', 62234, 46190, 'derived', 'Objective 19198 marker', role='helper'),
       spawn('terminal_lb', 'Departures Terminal: Levian Bay', 51014, 26122, 'derived',
             'Objective 12936 "via Levian Bay" marker', role='object'),
       spawn('terminal_ci', 'Departures Terminal: Crimson Isle', 33803, 26123, 'derived',
             'Objective 17992 "via Crimson Isle" marker', role='object')]
)

PROMPTS = [
    {'on': 'arrival', 'tutorials': [122, 124], 'basis': 'Tutorial 122 Movement, 124 Camera: the Cryo Awakening Protocol teaches movement '
                                                       'and camera (Reloaded dev blog, 25 Aug 2015)'},
    {'on': 'accepted', 'quest': 10108, 'tutorials': [363, 128, 276, 277, 278, 279, 280, 281],
     'basis': 'Tutorial 363/128 Limited Action Set, 276-281 Class Resource: "destroy holobots" with the action bar'},
]

TUTORIAL = {
    'variant': 'arkship',
    'faction': 'dominion',
    'label': 'guess',
    'basis': 'The 2015 Reloaded Destiny as the client\'s tables hold it (Quest2 zone 1678 tree: Cryo Awakening Protocol, Rise and '
             'Shine, Moving Targets, Misplaced Mordesh, Burning Trees Busting Skulls, Seizing the Saboteur, Ready for the Big Time), '
             'its order from the quests\' prerequisites. The tram and the teleporters are server-side, as on the Exile map: '
             'no Spell4 Teleport effect points into world 1634, so a step that rides one moves the player when the step '
             'before it completes (the EnterZone steps then credit on arrival).',
    'first_quest_giver': 47431,
    'quest_teleports': [
        {'quest': 10108, 'state': 'completed', 'to': 'cryo_bay',
         'basis': 'the Reloaded flow: after the Cryo Awakening Protocol the character wakes in Cryo-Recovery'},
        {'quest': 7057, 'state': 'accepted', 'to': 'departures',
         'basis': 'Ready for the Big Time starts with "Take the teleporter to Departures Terminal B" (EnterZone 2994, '
                  'marker 42729 in the Sanctorium); the server takes the player when the quest is accepted (design)'},
    ],
    'objective_teleports': [
        {'objective': 16148, 'to': 'garden', 'basis': 'Moving Targets "Board the tram to the Garden of the Vigilant" (EnterArea 6021, marker 41412)'},
        {'objective': 12873, 'to': 'behavioral',
         'basis': 'Moving Targets "Use the teleporter in Mondo\'s Lab" (EnterZone 1686, marker 50347): the server takes the player '
                  'when the kills before it are done (design); reaching zone 1686 credits the step'},
        {'objective': 19186, 'to': 'main_bridge',
         'basis': 'Seizing the Saboteur "Escort the prisoner to the Main Bridge" (19185): the escort is not built, so the '
                  'server takes the player to the Main Bridge when Jaillyn is secured (design)'},
    ],
    'auto_objectives': [
        {'quest': 6992, 'after': 19190, 'objective': 19303,
         'basis': 'Objective 19303 "CONTROLS BRAIN SCANNER ANIMATION, RED SKYBOX CHANGE" (ActivateEntity, no data, no unit): '
                  'a client-side effect step nobody can do; credited once the step before it is done'},
        {'quest': 7013, 'after': 16103, 'objective': 16104,
         'basis': 'Objective 16104 is CompleteEvent 628, "Defend the Chief Orderly from test subjects"; the event is not built, '
                  'so the step is credited once the Chief Orderly has been spoken to (design)'},
        {'quest': 7018, 'after': 19187, 'objective': 19188,
         'basis': 'Objective 19188 "CINEMATIC" (ActivateEntity, no data); no cinematic was captured, so it is credited once '
                  'the player is in the Sanctorium'},
    ],
    'escorts': [],
    'voyage': 7057,
    'departure_gate': 2,
    'departures': [
        {'creature_id': 51014, 'destination': 'levian_bay', 'objective_id': 12936},
        {'creature_id': 33803, 'destination': 'crimson_isle', 'objective_id': 17992},
    ],
    'locations': LOCATIONS,
    'destinations': DESTINATIONS,
    'prompts': PROMPTS,
}

DOC = {
    'schema': 'bezgelor.instance.v2',
    'generated_by': 'tools/research/npe/gen_dominion.py (client tables via tools/research/q.py; no capture exists)',
    'slug': 'dominion-arkship',
    'name': 'The Destiny (Dominion arkship tutorial)',
    'kind': 'tutorial',
    'world_id': 1634,
    'world_asset': 'Map/DominionArkShipTutorial',
    'zone_ids': [1678, 1679, 1680, 1681, 1682, 1683, 1684, 1685, 1686, 1687, 2962, 2963, 2964, 2965, 2994, 2995, 2996, 2997,
                 2999, 3021, 3022, 4844],
    'public_event_ids': [],
    'level': {'min': 1, 'max': 3, 'source': 'derived', 'basis': 'Quest2 conLevel 1-3; 327+328 xp reach level 2, +527+528 level 3 (XpPerLevel)'},
    'group_size': {'max': 1, 'source': 'guess', 'basis': 'World 1634 flags 0x5, as 1537 (0x1 like the instanced shiphand maps); the steps are scripted per player'},
    'lockout': {'period': 'none', 'source': 'guess', 'basis': 'A tutorial'},
    'coordinate_note': 'position = [x, y, z] with y up; yaw in degrees about +y',
    'labels': {'derived': 'client tables', 'reference': 'public record', 'guess': 'extrapolated; see basis'},
    'entrances': [dict(LOCATIONS['cap_start'], kind='start')],
    'spawns': SPAWNS,
    'encounters': [],
    'tutorial': TUTORIAL,
    'sources': ['https://web.archive.org/web/2015/https://www.wildstar-online.com/en/news/ (Reloaded dev blog, 25 Aug 2015)'],
}

if __name__ == '__main__':
    with open(OUT, 'w') as f:
        json.dump(canonicalise(DOC), f, indent=1)
        f.write('\n')
    print('wrote', OUT, len(SPAWNS), 'spawns')
