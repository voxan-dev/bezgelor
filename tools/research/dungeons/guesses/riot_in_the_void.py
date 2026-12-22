GUIDE = 'http://wildstar.mmorpg-life.com/guides/riot-void-adventure-guide/'
VIDEO = 'https://www.youtube.com/watch?v=P25yjE79--g'
META = {'name': 'Riot in the Void', 'kind': 'adventure', 'level': {'creature_level': 15, 'queue_min': 15},
        'difficulties': {'normal': {'note': 'Dominion only; no veteran version in the client tables'}},
        'faction': 'Dominion', 'votes': [42, 43, 44, 50, 51]}
ENTRANCES = [{'label': 'Sim Core entrance (Illium)', 'position': [-2746.385, -952.5882, -1193.144], 'yaw': -180, 'source': 'derived',
              'basis': 'NF world DB capture tools/spawn_importer/nexusforever_sql/Olyssia/Illium.sql: creature 53446 "Simulation Entrance" (InstancePortal 99 "Riot in the Void"), world 22.'},
             {'label': 'start: the landing pad (the Perch)', 'wl': 39688, 'source': 'guess', 'basis': 'WorldLocation2 39686-39690 are five arrival spots around WorldLocation2 20720, where objectives 2073 and 610 (Agent Triphon, the briefing) are anchored (derived); that the group arrives there is a guess.'}]
SPAWNS = []       # tools/research/riot_in_the_void.py writes the spawns, encounters and stages
ENCOUNTERS = []
SOURCES = [GUIDE, VIDEO]
