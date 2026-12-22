#!/usr/bin/env python3
"""Where the units of Riot in the Void stand on the floor of the client's map (docs/dungeons/riot-in-the-void.md).

The archived sightings are rounded to whole metres and some places are our own, so a unit put there can hang in the air or stick
in a rock. riot_in_the_void_floors.json gives the standing spot of each such place: the floor straight under it, or the nearest
free spot when it is inside something. riot_in_the_void.py asks `floor/1` for every unit it places.

    python3 -I tools/research/riot_in_the_void_floors.py --index <Patch/ClientData.index> --points <points.json>

writes the table. points.json is a list of [x, y, z]: what `floor/1` was asked for (RIOT_POINTS=<file> riot_in_the_void.py writes
it). Needs NumPy; the geometry is read with tools/placement_check/geometry.py.
"""
import atexit
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TABLE = os.path.join(HERE, 'riot_in_the_void_floors.json')
WORLD = 1437
# Maximum Security is a plug: Map/AdvAstroVoidPrisonPlugMap's cells of World 1442, moved into WorldSocket 1749 (32 m cells and the
# two rows' heights in eighths of a metre).
PLUG_WORLD = 1442
PLUG_OFFSET = (31232.0, 111.5, 33408.0)
NEAR = 0.1      # a unit this close to its floor stays where it is
REACH = 2.5     # the floor straight under a unit is its own when it is no further away than this
ASKED = []


def key(pos):
    return ' '.join('%.2f' % v for v in pos)


def _table():
    return json.load(open(TABLE)) if os.path.exists(TABLE) else {}


FLOORS = _table()


def floor(pos):
    """`pos` set down on the floor ([x, y, z], two decimals)."""
    pos = [round(float(v), 2) for v in pos]
    ASKED.append(pos)
    return list(FLOORS.get(key(pos), pos))


def _write_points():
    if os.environ.get('RIOT_POINTS'):
        json.dump(sorted(set(map(tuple, ASKED))), open(os.environ['RIOT_POINTS'], 'w'))


atexit.register(_write_points)


def standing(patch, pos, look, spots):
    """The standing spot for `pos` in its patch of triangles, or None when there is no floor near it."""
    seen = look(patch, pos)
    free = not any(h >= 0.6 for _, h in seen['inside'])
    if free and seen['floor'] is not None and pos[1] - seen['floor'] <= REACH:
        return [pos[0], seen['floor'], pos[2]]
    found = spots(patch, pos)
    if not found:
        return None
    # a spot at the unit's own height comes before one on the rock over it
    return list(min(found, key=lambda s: math.hypot(s[1] - pos[0], s[3] - pos[2]) + 2 * abs(s[2] - pos[1]))[1:])


def main():
    import argparse
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--index', required=True)
    ap.add_argument('--points', required=True)
    ap.add_argument('--out', default=TABLE)
    args = ap.parse_args()
    sys.path.insert(0, os.path.join(HERE, '..', 'placement_check'))
    from geometry import Geometry, Patch, R, look, spots
    geo = Geometry(args.index)
    tiles = {}
    for pos in json.load(open(args.points)):
        wing = pos[1] < -900
        at = [p - o for p, o in zip(pos, PLUG_OFFSET)] if wing else list(pos)
        tiles.setdefault((PLUG_WORLD if wing else WORLD, math.floor(at[0] / 64), math.floor(at[2] / 64)), []).append((pos, at))
    out, missing = {}, []
    for (world, tx, tz), units in sorted(tiles.items()):
        ys = [at[1] for _, at in units]
        scene, names, _bad = geo.scene(world, [tx * 64 - 14, min(ys) - 40, tz * 64 - 14], [tx * 64 + 78, max(ys) + 40, tz * 64 + 78])
        for pos, at in units:
            spot = None
            if scene is not None:
                near = ((scene.low[:, 0] <= at[0] + R) & (scene.high[:, 0] >= at[0] - R)
                        & (scene.low[:, 2] <= at[2] + R) & (scene.high[:, 2] >= at[2] - R))
                spot = standing(Patch(scene.faces[near], scene.ids[near], names), at, look, spots)
            if spot is None:
                missing.append(pos)
                continue
            if world == PLUG_WORLD:
                spot = [s + o for s, o in zip(spot, PLUG_OFFSET)]
            if math.dist(spot, pos) > NEAR:
                out[key(pos)] = [round(float(v), 2) for v in spot]
    json.dump(dict(sorted(out.items())), open(args.out, 'w'), indent=0)
    print('%d places moved' % len(out), 'no floor near:', missing)


if __name__ == '__main__':
    main()
