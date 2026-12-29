SCW = 'https://wildstaronline-archive.fandom.com/wiki/Skullcano'
JH = 'https://web.archive.org/web/20160409050007/http://www.jabbithole.com/public-events/no-merrier-place-than-hell-148'
WF = 'https://wildstar.fandom.com/wiki/'

META = {
    'name': 'Skullcano', 'kind': 'dungeon',
    'level': {'normal_creature_level': 35, 'queue_min': 35, 'portal_level_range': [32, 35], 'veteran_creature_level': 50, 'prime_queue_level': 50},
    'difficulties': {'normal': {'creature_tier': 1, 'matching_game_map_id': 8}, 'veteran': {'creature_tier': 5},
                     'prime': {'matching_game_map_ids': [14, 124], 'note': 'veteran rows scaled by World.primeLevelMax=15 (derived, World 1263)'}},
    'expected_completion_minutes': 45, 'timer_bonus_minutes': 45,
}
ENTRANCES = [
    {'label': 'instance start (boat landing)', 'wl': 17870, 'source': 'guess', 'basis': 'WorldLocation2 17870 is the quest location "Skullcano Island" (Quest2 7598, 9738) at the south-east shore; the entrance is a hover boat (derived, InstancePortal 28 "Travel to Skullcano", creature 32444).'},
    {'label': 'open-world entrance boat in Whitevale (world 51)', 'position': [3383.781, -949.5827, -390.7496], 'yaw': -62.0, 'source': 'derived', 'basis': 'NF world DB capture nf-worlddb/repo/Alizar/Whitevale.sql line 42258: creature 32444, area 227, rotation -1.0823 rad.'},
]
ANCHOR_USE = {17870: 'instance start (guess)', 18692: 'objective 382 health station', 18090: 'objective 321 Stew-Shaman Tugga', 18091: 'objective 322 Thunderfoot',
              18143: 'objective 339 Chasm Branch Door', 18153: 'objective 340 Cave Branch Door', 18273: 'objective 362/820 Chief Kaskalak', 18110: 'objective 328/838 Molten Cavern (r160)',
              18129: 'objective 338 lava cores (r160)', 18109: 'objective 329/839 Molten Chasm (r250)', 18128: 'objective 337 Primal Fire Essences (r160)', 18127: 'objective 336 Redmoon prisoners (r160)',
              18092: 'objective 323 Bosun Octog', 18879: 'objective 372 Redmoon Hauling Platform', 18120: 'objective 334 Redmoon Entrenchment (r160)', 18728: 'objective 365 missile consoles (r160)',
              19718: "objective 440 Quartermaster Gruh'ar", 18113: 'objective 441 secret stash (r120)', 50961: 'objective 333 golden cavern treasures', 18093: 'objective 324/376/841 Mordechai Redmoon'}
DOORS = [
    {'creature': 32942, 'opens_on_objective': 339, 'position': [104.7, -920.49, -552.07], 'yaw': -137.8, 'source': 'guess', 'basis': 'Creature2 32942 "[SK] e340 - Cave Door" is the door unit (creation type 4, invisible) that speaks for a gate of the client\'s own map (`active_prop_id`), prop 1138023, whose model opens and closes with the unit. Place and yaw: that prop\'s. The units the path selectors name (24695, 24694) are drawn as monitors (PRP_Monitor_Marauder_000), no Jabbithole player ever recorded one, and none opens the way, so they are not spawned. That the same unit serves this gate too is a guess: the tables name none for it. Closed until Thunderfoot is down; the script opens the gate of the chosen path.'},
    {'creature': 32942, 'opens_on_objective': 340, 'position': [74.88, -921.86, -534.23], 'yaw': -96.3, 'source': 'derived', 'basis': 'Creature2 32942 "[SK] e340 - Cave Door" is the door unit (creation type 4, invisible) that speaks for a gate of the client\'s own map (`active_prop_id`), prop 1138004, whose model opens and closes with the unit. Place and yaw: that prop\'s. The units the path selectors name (24695, 24694) are drawn as monitors (PRP_Monitor_Marauder_000), no Jabbithole player ever recorded one, and none opens the way, so they are not spawned. Closed until Thunderfoot is down; the script opens the gate of the chosen path.'},
    {'creature': 32943, 'opens_on_objective': 323, 'position': [-834.74, -697.6, -463.94], 'yaw': -86.1, 'source': 'derived', 'basis': 'Creature2 32943 "[SK] e324 - Mordechai Redmoon - Door", bound to the round door of the client\'s own map at the arena\'s entrance (prop 1383494): place and yaw are that prop\'s. Closed until Bosun Octog is down (guess).'},
]
SPAWNS = [
    {'id': 'sk-tugga', 'label': 'Stew-Shaman Tugga (optional boss)', 'creature': {'normal': 24493, 'veteran': 24898}, 'wl': 18090, 'encounter': 'tugga', 'role': 'boss', 'source': 'guess', 'basis': 'Objective 321 anchor (derived).'},
    {'id': 'sk-tugga-pot', 'label': 'Stew Pot', 'creature': 32751, 'wl': 18090, 'offset': [5, 0, 0], 'encounter': 'tugga', 'role': 'helper', 'source': 'guess', 'basis': 'Creature2 32751 "e321 - Tugga - Stew Pot - Invis Unit"; next to the boss.'},
    {'id': 'sk-thunderfoot', 'label': 'Thunderfoot (boss 1)', 'creature': {'normal': 24475, 'veteran': 24893}, 'position': [114.0, -923.4, -494.0], 'yaw': -113.0, 'encounter': 'thunderfoot', 'role': 'boss', 'source': 'guess', 'basis': 'Where retail players who recorded him stood closest together (Jabbithole); objective 322 is anchored at the way in (WL18091).'},
    {'id': 'sk-kaskalak', 'label': 'Chief Kaskalak (escort)', 'creature': 33452, 'wl': 18273, 'role': 'npc', 'source': 'derived', 'basis': 'Objectives 362/820 anchored at WorldLocation2 18273; Creature2 33452 "e328 - Lava Tube - Chief Kaskalak".'},
    {'id': 'sk-laveka', 'label': 'Laveka the Dark-Hearted (Molten Chasm hazard caster)', 'creature': {'normal': 24488, 'veteran': 34551}, 'wl': 18109, 'offset': [0, 30, 0], 'role': 'hazard', 'source': 'guess', 'basis': 'Creature2 24488 "e329 - Laveka - Flavor"; objective 839 (struck by Laveka) is anchored on the chasm (WL18109 r250); height offset is a guess (she attacks from above).'},
    {'id': 'sk-octog', 'label': 'Bosun Octog (boss 2)', 'creature': {'normal': 24486, 'veteran': 24894}, 'wl': 18092, 'encounter': 'octog', 'role': 'boss', 'source': 'guess', 'basis': 'Objective 323 anchor (derived).'},
    {'id': 'sk-gruhar', 'label': "Quartermaster Gruh'ar (optional)", 'creature': {'normal': 24490, 'veteran': 24896}, 'wl': 19718, 'encounter': 'gruhar', 'role': 'miniboss', 'source': 'guess', 'basis': 'Objective 440 anchor (derived).'},
    {'id': 'sk-stash', 'label': 'Secret Redmoon Stash', 'creature': 26458, 'wl': 18113, 'role': 'object', 'source': 'guess', 'basis': 'Objective 441 area WorldLocation2 18113 r120 (derived); exact spot unknown.'},
    {'id': 'sk-mordechai', 'label': 'Mordechai Redmoon (final boss)', 'creature': {'normal': 24489, 'veteran': 24895}, 'wl': 18093, 'encounter': 'mordechai', 'role': 'boss', 'source': 'guess', 'basis': 'Objective 324 anchor (derived).'},
    {'id': 'sk-terraformer', 'label': 'Skullcano Terraformer', 'creature': 34647, 'wl': 26952, 'encounter': 'mordechai', 'role': 'helper', 'source': 'guess', 'basis': 'Creature2 34647; "the central Terraformer" (reference ' + SCW + '); the anchor beside the client map\'s machine (guess).'},
    {'id': 'sk-exit', 'label': 'Leave Skullcano', 'creature': 40772, 'wl': 18093, 'offset': [-20, 0, 0], 'role': 'portal', 'source': 'guess', 'basis': 'Creature2 40772 (InstancePortal 43).'},
]
PACKS = [
    {'id': 'sk-grim-1', 'label': 'Grim-Grim Blightmask + Curseblade', 'wl': 18090, 'offset': [-60, 0, -40], 'radius': 3, 'members': [(24499, None, 1), (24498, None, 1)], 'basis': 'Pairing (reference ' + SCW + '); first area is Grim-Grim territory before Tugga (guess).'},
    {'id': 'sk-grim-2', 'label': 'Ravenous Razorbeak + Grim-Grim Hexweaver', 'wl': 18090, 'offset': [-120, 0, -80], 'radius': 3, 'members': [(25564, None, 1), (24495, None, 1)], 'basis': 'Pairing (reference ' + SCW + ').'},
    {'id': 'sk-grim-3', 'label': 'Grim-Grim Doomcaller', 'wl': 18091, 'offset': [80, 0, 60], 'radius': 0, 'members': [(24494, None, 1)], 'basis': 'Reference ' + SCW + '.'},
    {'id': 'sk-jailor', 'label': 'Redmoon Jailor + 3 Redmoon Prisoners', 'wl': 18127, 'radius': 4, 'members': [(24510, None, 1), (24507, None, 1), (24508, None, 1), (24509, None, 1)], 'basis': 'Objective 336 frees prisoners by killing Jailors inside WL18127 r160 (derived); Jailor + 3 prisoners (reference ' + SCW + ').'},
    {'id': 'sk-gold-1', 'label': 'Redmoon Gold Guardian + Gold Hoarder', 'wl': 50961, 'radius': 3, 'members': [(24512, None, 1), (24514, None, 1)], 'basis': 'Golden cavern (objective 333 anchor, derived); composition (reference ' + SCW + ').'},
    {'id': 'sk-redmoon-1', 'label': 'Redmoon Cannoneer + 2 Razortails', 'wl': 18120, 'offset': [-40, 0, 0], 'radius': 3, 'members': [(24578, None, 1), (25561, None, 2)], 'basis': 'Objective 334 counts 35 Redmoon in WL18120 r160 (derived); composition (reference ' + SCW + ').'},
    {'id': 'sk-redmoon-2', 'label': 'Redmoon Wrestler, Crusher, Furyspitter', 'wl': 18120, 'offset': [40, 0, 40], 'radius': 4, 'members': [(37751, 37752, 1), (24618, None, 1), (24580, None, 1)], 'basis': 'See sk-redmoon-1.'},
    {'id': 'sk-redmoon-3', 'label': 'Redmoon Necromancer + Sniper', 'wl': 18728, 'radius': 4, 'members': [(24581, None, 1), (24579, None, 1)], 'basis': 'See sk-redmoon-1.'},
]
for p in PACKS:
    p['source'] = 'guess'

ENCOUNTERS = [
    {'id': 'tugga', 'name': 'Stew-Shaman Tugga (optional)', 'objective_id': 321, 'creature': {'normal': 24493, 'veteran': 24898}, 'spell_patterns': [r'e321', r'Tugga'],
     'interrupt_armor': {'normal': '1, removed during Feeding Frenzy and +1 per interrupt', 'source': 'derived', 'basis': 'Spell4 43557 Reset IA = 1, 43556 Remove IA = 0, 74841 Increase IA +1 on interrupt; reference ' + SCW + ' says 2 IA in the caster phase'},
     'phases': [{'phase': 1, 'from_pct': 100, 'to_pct': 75, 'rotation': ['Fiery Bolt (36097)', 'Molten Rain (41016, 13 x 3 m circles)', 'Magma Totems (36033/40988/40989 summon 32664; totems cast Magma Plume crosses 36005)', 'Into the Stew (63303): a player is rooted in the pot 20 s; interrupt']},
                {'phase': 2, 'trigger': '75% ("Stew-Shaman Tugga enters a feeding frenzy!")', 'rotation': ['Blast Force (36172): knockdown + Subdue 7.5 s, meat spills (Meat Wave 40981 summons 32616)', 'Devour Flesh (41010): heals and +10% damage per piece; players eat the meat to deny him']}],
     'notes': 'Phases from ' + SCW + ' and ' + WF + 'Stew-Shaman_Tugga'},
    {'id': 'thunderfoot', 'name': 'Thunderfoot', 'objective_id': 322, 'creature': {'normal': 24475, 'veteran': 24893}, 'spell_patterns': [r'e322', r'Thunderfoot'],
     'interrupt_armor': {'normal': 'not interruptible; Colossal Mushroom destruction stuns him (MoO 31147, 5 s)', 'source': 'reference', 'basis': SCW},
     'enrage': {'source': 'reference', 'basis': 'Enraging Fury (36324): stacking +20% damage; veteran spawns no new mushrooms (' + SCW + ')'},
     'phases': [{'phase': 1, 'rotation': ['Swipe (36309/36310, 20 m 95-degree cone)', 'Thunder Pound (36341, two 8 m circles in front) -> Seismic Tremor (36437, room-wide, jump to avoid)', 'Pulverize (36283, 15 m circle anywhere, leap)', 'Summon Mushroom (36380 -> 33071) / Spore Cloud (36332/36320)', 'Grim-Grim Sacrificers (33164) via Summon Moodie (36387)']}],
     'notes': 'Reference ' + SCW + ', ' + WF + 'Thunderfoot'},
    {'id': 'octog', 'name': 'Bosun Octog', 'objective_id': 323, 'creature': {'normal': 24486, 'veteran': 24894}, 'spell_patterns': [r'e323', r'Octog'],
     'phases': [{'phase': 1, 'from_pct': 100, 'to_pct': 70, 'rotation': ['Swipe autos', 'Hookshot (31283: 60 m line grip, 2 s stun) -> Shred (41850, interruptible)', 'Scab Stab (41443: 10 m x 100 m lines, the parrot Scab 39152)', 'Monkey Drop Pod (41455: Razooki 39419 lands in a 12.5 m circle)', 'veteran Monkey Mines (63339 -> 33556; each detonation gives Broken Armor 63273, +5% damage taken)']},
                {'phase': 2, 'trigger': '70% (Ink Shield, ' + WF + 'Bosun_Octog)', 'rotation': ['Ink Shield (41872/41503)', 'Ink Bomb / Noxious Ink trail (36613/36614; veteran Blind 10 s)', 'Squirgs grow and explode (Squirgsplosion 44380, 10 m, 10 s cast)']}],
     'notes': 'Reference ' + SCW},
    {'id': 'gruhar', 'name': "Quartermaster Gruh'ar (optional)", 'objective_id': 440, 'creature': {'normal': 24490, 'veteran': 24896}, 'spell_patterns': [r'e44[01]', r'Gruh'],
     'interrupt_armor': {'normal': 3, 'source': 'reference', 'basis': SCW},
     'phases': [{'phase': 1, 'rotation': ['Kneecap (80251, snare 7 s) then Dead Eye line', 'Debilitating Barrage (70217, 14 m cone)', 'Roundhouse (63673, 10 m knockback + Subdue)', 'veteran Fatal Shot (63677: 3 s cast + 6 s channel; disarm, target dies unless interrupted)']}]},
    {'id': 'mordechai', 'name': 'Mordechai Redmoon', 'objective_id': 324, 'creature': {'normal': 24489, 'veteran': 24895}, 'spell_patterns': [r'e324', r'Mordechai'],
     'interrupt_armor': {'normal': 2, 'source': 'reference', 'basis': SCW},
     'enrage': {'source': 'derived', 'basis': 'Challenge 841: stop him before he activates the Terraformer, 600 s limit (PublicEventObjective 841)'},
     'phases': [{'phase': 'laser', 'trigger': 'fight start, then about 3 times, faster each time', 'rotation': ['he leaves; Molten Torrent (39391: cross 7 m x 175 m, 4 s cast, 15 s channel) rotates from the Terraformer', 'Molten Gold swells (38560/38567, 3.8 m pools, snare/stun)', 'centre lava pit is instant death']},
                {'phase': 'boss', 'rotation': ['Cross Shot (38532/38536: 4 m x 37 m front and back lines)', 'Terraformer overcharge: Combustion (39501, 125 m) blinds whoever faces it (Seared Eyes 63397); he is stunned (MoO) if he faces it', 'Turret Grenade (39477 -> 39478/39493)', 'Big Bang (Pin 39481 -> 39491: 6 m x 65 m line); interrupt', 'after the 2nd laser phase: Vicious Barrage (38465: rotating X of cones, 7 s channel); interrupt']}],
     'notes': 'Reference ' + SCW + ', ' + WF + 'Mordechai_Redmoon_(Skullcano)'},
]
SOURCES = [SCW, JH, WF + 'Skullcano', WF + 'Stew-Shaman_Tugga', WF + 'Thunderfoot', WF + 'Bosun_Octog', WF + 'Mordechai_Redmoon_(Skullcano)', WF + 'List_of_Skullcano_achievements']
