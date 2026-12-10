#!/usr/bin/env python3
"""Export the server's own spawns (the in-game builder's file) into the project's spawn data.

The builder and the content editor write `apps/bezgelor_data/priv/custom/spawns.json`
(BezgelorData.CustomSpawns). Only a server with that code reads it. This tool writes the same
units into the two hand-written files every Bezgelor server already reads, so a server needs
no new code to show them, only a restart:

  * a placed unit (`spawns`)                  -> designed_scenery.json, a spawn entry
  * a moved or retired unit (`moves`, only `to` or `retire`)
                                              -> designed_spawn_moves.json, a move entry
  * a unit given a new facing, level, faction, respawn time or look (`moves` with any of
    `rotation`, `level`, `faction1`, `faction2`, `respawn_time_ms`, `display_info`): a move
    entry can only change the position, so the unit is retired there (designed_spawn_moves.json)
    and stands again as a spawn entry with the changes (designed_scenery.json). Its fields come
    from the captured spawn (creature_spawns.json) or the designed one it edits.

Every exported entry carries `builder_id` (the id in spawns.json). A new run first takes out
every entry with a `builder_id`, then writes the current ones: run it again after any change,
and an entry removed in the builder is removed here too. Hand-written entries are not touched.

Levels and factions a placed unit does not give come from the creature (Creature2 in the
server's data folder, `creatures_part*.json`); without that folder they are level 1 and no
faction, and the tool says so.

Afterwards the provenance totals of docs/community/wildstar-delta.md are rewritten
(tools/provenance/report.py), as the data tests require.

    python -I tools/custom_spawns/export.py              # export, then refresh the delta document
    python -I tools/custom_spawns/export.py --dry-run    # only say what would change
"""
import argparse
import json
import math
import os
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
DATA = os.path.join(ROOT, 'apps', 'bezgelor_data', 'priv', 'data')
CUSTOM = os.path.join(ROOT, 'apps', 'bezgelor_data', 'priv', 'custom', 'spawns.json')
DATA_HOME = os.path.join(os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share'), 'bezgelor')

SCENERY = 'designed_scenery.json'
MOVES = 'designed_spawn_moves.json'
NEAR = 0.05  # metres: a move names its unit by creature and position, as the server matches it
EDITS = ('rotation', 'level', 'faction1', 'faction2', 'respawn_time_ms', 'display_info')
DEFAULT_ENTITY_TYPE = 10  # Simple, as BezgelorData.CustomSpawns


def read(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def write(path, doc):
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(json.dumps(doc, indent=1, ensure_ascii=False) + '\n')


def near(a, b):
    return isinstance(a, list) and isinstance(b, list) and len(a) == 3 and len(b) == 3 and math.dist(a, b) <= NEAR


def creature_table(data_dir):
    """Creature2 rows by id from the server's data folder, or {} when it is not there."""
    rows = {}
    for i in range(1, 10):
        path = os.path.join(data_dir, 'creatures_part%d.json' % i)
        if not os.path.exists(path):
            break
        d = read(path)
        keys = [k for k in d if k != '_comment']
        for c in (d[keys[0]] if len(keys) == 1 else d):
            rows[c['ID']] = c
    return rows


def known_units(scenery_spawns):
    """Every unit a move can name: (world, creature, position) -> its fields, captured first."""
    units = []
    captured = read(os.path.join(DATA, 'creature_spawns.json'))
    for z in captured.get('zone_spawns', []):
        for key in ('creature_spawns', 'object_spawns'):
            for s in z.get(key, []) or []:
                units.append(dict(s, world_id=z['world_id']))
    designed = read(os.path.join(DATA, 'designed_spawns.json'))
    units.extend(designed.get('spawns', []))
    units.extend(scenery_spawns)
    return units


def find_unit(units, move):
    for u in units:
        if (u.get('world_id') == move['world_id'] and u.get('creature_id') == move['creature_id']
                and near(u.get('position'), move['from'])):
            return u
    return None


def level_and_faction(entry, creatures, missing):
    c = creatures.get(entry['creature_id'])
    level = entry.get('level')
    if level is None:
        level = (c and (c.get('maxLevel') or c.get('minLevel'))) or 1
        if c is None:
            missing.add(entry['creature_id'])
    f1 = entry.get('faction1', c and c.get('factionId'))
    f2 = entry.get('faction2', c and c.get('factionId'))
    return level, f1, f2


def scenery_entry(builder_id, base, provenance, basis):
    out = {
        'world_id': base['world_id'],
        'creature_id': base['creature_id'],
        'entity_type': base.get('entity_type', DEFAULT_ENTITY_TYPE),
        'position': [round(v, 3) for v in base['position']],
        'rotation': [round(v, 6) for v in (base.get('rotation') or [0.0, 0.0, 0.0])],
        'area_id': base.get('area_id') or 0,
        'display_info': base.get('display_info') or 0,
        'faction1': base.get('faction1'),
        'faction2': base.get('faction2'),
        'level': base.get('level', 1),
        'respawn_time_ms': base.get('respawn_time_ms') or 0,
        'quest_id': 0,
        'role': 'scenery',
    }
    if base.get('active_prop_id'):
        out['active_prop_id'] = base['active_prop_id']
    out.update({'basis': basis, 'provenance': provenance, 'builder_id': builder_id})
    return out


def build(custom, scenery, creatures):
    """The new scenery and moves documents, and notes for the operator."""
    notes = []
    missing = set()
    kept_scenery = [e for e in scenery['spawns'] if 'builder_id' not in e]
    units = known_units(kept_scenery)
    new_scenery, new_moves = [], []

    for s in custom.get('spawns', []):
        level, f1, f2 = level_and_faction(s, creatures, missing)
        base = dict(s, level=level, faction1=f1, faction2=f2)
        new_scenery.append(scenery_entry(s['id'], base, s['provenance'], s['basis']))

    for m in custom.get('moves', []):
        move = {'world_id': m['world_id'], 'creature_id': m['creature_id'], 'from': m['from']}
        edits = {k: m[k] for k in EDITS if k in m}
        if m.get('retire') or not edits:
            if m.get('retire'):
                move['retire'] = True
            elif m.get('to'):
                move['to'] = m['to']
            else:
                notes.append('%s changes nothing: left out' % m['id'])
                continue
            move.update({'label': 'builder %s' % m['id'], 'basis': m['basis'], 'builder_id': m['id']})
            new_moves.append(move)
            continue
        unit = find_unit(units, m)
        if unit is None:
            notes.append('%s: no captured or designed unit %d at %s in world %d: left out'
                         % (m['id'], m['creature_id'], m['from'], m['world_id']))
            continue
        base = dict(unit)
        base['position'] = m.get('to') or unit['position']
        base.update(edits)
        if 'level' not in base:
            base['level'], _, _ = level_and_faction(base, creatures, missing)
        new_moves.append(dict(move, retire=True, label='builder %s (stands again as a spawn entry)' % m['id'],
                              basis=m['basis'], builder_id=m['id']))
        new_scenery.append(scenery_entry(m['id'], base, m['provenance'], m['basis']))

    if missing:
        notes.append('no Creature2 row for %s (no data folder?): level 1 where the entry gives none'
                     % ', '.join(str(i) for i in sorted(missing)))
    return kept_scenery + new_scenery, new_scenery, new_moves, notes


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--custom', default=CUSTOM, help='the builder\'s file (default: %(default)s)')
    ap.add_argument('--data-dir', default=os.environ.get('BEZGELOR_DATA_DIR') or os.path.join(DATA_HOME, 'data'),
                    help='the server\'s data folder with creatures_part*.json (default: %(default)s)')
    ap.add_argument('--dry-run', action='store_true', help='only say what would change')
    ap.add_argument('--no-report', action='store_true', help='do not rewrite docs/community/wildstar-delta.md')
    args = ap.parse_args()

    custom = read(args.custom)
    scenery_path, moves_path = os.path.join(DATA, SCENERY), os.path.join(DATA, MOVES)
    scenery, moves = read(scenery_path), read(moves_path)
    creatures = creature_table(args.data_dir)

    all_scenery, new_scenery, new_moves, notes = build(custom, scenery, creatures)
    kept_moves = [e for e in moves['moves'] if 'builder_id' not in e]
    old = sum(1 for e in scenery['spawns'] if 'builder_id' in e) + sum(1 for e in moves['moves'] if 'builder_id' in e)

    print('%d spawn entries -> %s, %d move entries -> %s (%d from an earlier export replaced)'
          % (len(new_scenery), SCENERY, len(new_moves), MOVES, old))
    for n in notes:
        print('  note: ' + n)
    if args.dry_run:
        return 0

    scenery['spawns'] = all_scenery
    moves['moves'] = kept_moves + new_moves
    write(scenery_path, scenery)
    write(moves_path, moves)
    if not args.no_report:
        report = os.path.join(ROOT, 'tools', 'provenance', 'report.py')
        if subprocess.run([sys.executable, '-I', report]).returncode != 0:
            print('  note: docs/community/wildstar-delta.md was not rewritten; run python -I tools/provenance/report.py')
    print('Done. Restart the server to load them; commit the two files and docs/community/wildstar-delta.md.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
