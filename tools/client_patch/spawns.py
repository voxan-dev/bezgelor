"""The server's own spawns and moves (apps/bezgelor_data/priv/custom/spawns.json) for the window.

The same file the portal's content editor and the in-game builder write
(BezgelorData.CustomSpawns): `spawns` are units added to a world, `moves` are edits
of units the world already has, named by world, creature and the position they
stand at (`from`, matched within 5 cm). Every entry carries a provenance
(reference, derived or guess) and a basis. This module reads the world's units
from the repository checkout (captured spawns, designed spawns) and names them
from the local data folder (creatures.json, texts.json).
"""

import json
import math
import os
import random

CUSTOM = os.path.join("apps", "bezgelor_data", "priv", "custom", "spawns.json")
DATA = os.path.join("apps", "bezgelor_data", "priv", "data")
CLASSES = ("reference", "derived", "guess")
SPAWN_FIELDS = ["id", "world_id", "creature_id", "entity_type", "position", "rotation", "level", "faction1",
                "faction2", "respawn_time_ms", "provenance", "basis"]
MOVE_FIELDS = ["id", "world_id", "creature_id", "from", "to", "retire", "rotation", "level", "faction1",
               "faction2", "respawn_time_ms", "display_info", "provenance", "basis"]
EDIT_FIELDS = ["to", "retire", "rotation", "level", "faction1", "faction2", "respawn_time_ms", "display_info"]
COMMENT = ("The server's own spawns and moves, written by the portal's content editor "
           "(BezgelorData.CustomSpawns). Every entry has a provenance and a basis.")
NEAR = 0.05
# Creature2 CreationTypeEnum = the entity type a unit spawns as (NexusForever EntityType)
ENTITY_TYPES = {0: "NonPlayer (NPC)", 2: "Destructible", 4: "Door", 5: "HarvestUnit", 8: "CollectableUnit",
                9: "Taxi", 10: "Simple (object)", 11: "Platform", 12: "Mailbox", 13: "AiTurret",
                14: "InstancePortal", 19: "BindPoint", 32: "SimpleCollidable (object)"}


class SpawnError(Exception):
    pass


def near(a, b, d=NEAR):
    return all(abs(x - y) <= d for x, y in zip(a, b))


def round3(v):
    return [round(float(x), 3) for x in v]


def problems(doc):
    """Everything wrong with the document, as BezgelorData.CustomSpawns.problems/1 checks it."""
    out = []
    ids = [e.get("id") for e in doc["spawns"] + doc["moves"]]
    for i in sorted(set(x for x in ids if ids.count(x) > 1), key=str):
        out.append("id %r is used %d times" % (i, ids.count(i)))

    def vec(v):
        return isinstance(v, list) and len(v) == 3 and all(isinstance(x, (int, float)) and
                                                           not isinstance(x, bool) for x in v)

    def common(e, label):
        p = []
        if not isinstance(e.get("id"), str) or not e["id"]:
            p.append("has no id")
        for k in ("world_id", "creature_id"):
            if not (isinstance(e.get(k), int) and e[k] > 0):
                p.append("%s must be a positive whole number" % k)
        if e.get("level") is not None and not (isinstance(e["level"], int) and 1 <= e["level"] <= 60):
            p.append("level must be a level from 1 to 60")
        for k in ("faction1", "faction2", "respawn_time_ms", "entity_type", "display_info"):
            if e.get(k) is not None and not (isinstance(e[k], int) and e[k] >= 0):
                p.append("%s must be a whole number" % k)
        if e.get("rotation") is not None and not vec(e["rotation"]):
            p.append("rotation must be three numbers")
        if e.get("provenance") not in CLASSES:
            p.append("provenance must be one of %s" % ", ".join(CLASSES))
        if not isinstance(e.get("basis"), str) or not e["basis"].strip():
            p.append("needs a basis (why it is here)")
        return ["%s %s: %s" % (label, e.get("id") or "(no id)", x) for x in p]

    for e in doc["spawns"]:
        out += common(e, "spawn")
        if not vec(e.get("position")):
            out.append("spawn %s: position must be three numbers" % e.get("id"))
    for e in doc["moves"]:
        out += common(e, "move")
        if not vec(e.get("from")):
            out.append("move %s: from must be three numbers" % e.get("id"))
        if e.get("to") is not None and not vec(e["to"]):
            out.append("move %s: to must be three numbers" % e.get("id"))
        if all(e.get(k) in (None, False) for k in EDIT_FIELDS):
            out.append("move %s: changes nothing (set a new position, a value, or retire)" % e.get("id"))
    return out


def ordered(entry, fields):
    out = {f: entry[f] for f in fields if entry.get(f) is not None}
    for k in sorted(entry):
        if k not in fields and entry[k] is not None:
            out[k] = entry[k]
    return out


def encode(doc):
    """The file's text, in the layout the server writes (one-space indent, fixed field order)."""
    body = {"_comment": COMMENT,
            "spawns": [ordered(e, SPAWN_FIELDS) for e in doc["spawns"]],
            "moves": [ordered(e, MOVE_FIELDS) for e in doc["moves"]]}
    return json.dumps(body, indent=1, ensure_ascii=False) + "\n"


class Spawns:
    def __init__(self, repo, data_dir=None):
        self.repo = repo
        self.data_dir = data_dir
        self.path = os.path.join(repo, CUSTOM)
        if not os.path.isdir(os.path.join(repo, DATA)):
            raise SpawnError("%s is not a Bezgelor checkout (no %s)" % (repo, DATA))
        self.doc = self._read_doc()
        self.history = []
        self.captured = {}   # world id -> [spawn]
        self.objects = {}    # world id -> [object spawn] (the zone does not spawn most of these)
        self.world_names = {}
        self.designed = {}
        self.creatures = {}
        self.texts = {}

    # ---------------------------------------------------------------- reading
    def _read_doc(self):
        if not os.path.exists(self.path):
            return {"spawns": [], "moves": []}
        with open(self.path, encoding="utf-8") as fh:
            raw = json.load(fh)
        if not isinstance(raw, dict):
            raise SpawnError("%s is not a JSON object" % self.path)
        return {"spawns": [e for e in raw.get("spawns") or [] if isinstance(e, dict)],
                "moves": [e for e in raw.get("moves") or [] if isinstance(e, dict)]}

    def load(self):
        """Read the world data (seconds: creature_spawns.json is large)."""
        with open(os.path.join(self.repo, DATA, "creature_spawns.json"), encoding="utf-8") as fh:
            cap = json.load(fh)
        for z in cap.get("zone_spawns", []):
            w = z["world_id"]
            self.captured.setdefault(w, []).extend(z.get("creature_spawns") or [])
            self.objects.setdefault(w, []).extend(z.get("object_spawns") or [])
            self.world_names.setdefault(w, z.get("zone_name") or "")
        path = os.path.join(self.repo, DATA, "designed_spawns.json")
        if os.path.exists(path):
            with open(path, encoding="utf-8") as fh:
                for s in json.load(fh).get("spawns", []):
                    self.designed.setdefault(s["world_id"], []).append(s)
        if self.data_dir:
            cpath = os.path.join(self.data_dir, "creatures.json")
            tpath = os.path.join(self.data_dir, "texts.json")
            if os.path.exists(cpath):
                with open(cpath, encoding="utf-8") as fh:
                    self.creatures = {c["id"]: c for c in json.load(fh).get("creatures", [])}
            if os.path.exists(tpath):
                with open(tpath, encoding="utf-8") as fh:
                    self.texts = json.load(fh).get("texts", {})
        return self

    def worlds(self):
        ids = set(self.captured) | set(self.designed) | {e["world_id"] for e in self.doc["spawns"]}
        return sorted((w, self.world_names.get(w, "")) for w in ids)

    def name(self, creature_id):
        c = self.creatures.get(creature_id)
        if not c:
            return "creature %d" % creature_id
        return self.texts.get(str(c.get("name_text_id", 0))) or c.get("description") or "creature %d" % creature_id

    def creation_type(self, creature_id):
        c = self.creatures.get(creature_id)
        return c.get("creation_type", 0) if c else 0

    def find_creatures(self, query, limit=200):
        q = query.strip().lower()
        if not q:
            return []
        if q.isdigit():
            cid = int(q)
            return [(cid, self.name(cid))] if cid in self.creatures or not self.creatures else []
        out = [(cid, self.name(cid)) for cid in self.creatures if q in self.name(cid).lower()]
        out.sort(key=lambda x: (x[1].lower() != q, len(x[1]), x[0]))
        return out[:limit]

    # ---------------------------------------------------------------- units
    def units(self, world_id):
        """Every unit of the world with the server's own edits applied (moved, changed, retired)."""
        moves = [m for m in self.doc["moves"] if m.get("world_id") == world_id]
        out = []

        def base(s, source):
            u = {"source": source, "creature_id": s["creature_id"], "entity_type": s.get("entity_type", 0),
                 "orig": round3(s["position"]), "position": round3(s["position"]),
                 "rotation": list(s.get("rotation") or [0.0, 0.0, 0.0]), "level": s.get("level"),
                 "faction1": s.get("faction1"), "faction2": s.get("faction2"),
                 "respawn_time_ms": s.get("respawn_time_ms"), "display_info": s.get("display_info"),
                 "move": None, "spawn": None, "retired": False}
            m = next((m for m in moves if m.get("creature_id") == u["creature_id"] and m.get("from")
                      and near(m["from"], s["position"])), None)
            if m:
                u["move"] = m
                for k in ("rotation", "level", "faction1", "faction2", "respawn_time_ms", "display_info"):
                    if m.get(k) is not None:
                        u[k] = m[k]
                if m.get("to"):
                    u["position"] = list(m["to"])
                u["retired"] = bool(m.get("retire"))
            return u

        for s in self.captured.get(world_id, []):
            out.append(base(s, "capture"))
        for s in self.designed.get(world_id, []):
            out.append(base(s, "designed"))
        for s in self.objects.get(world_id, []):
            u = base(s, "object (not spawned)")
            out.append(u)
        for e in self.doc["spawns"]:
            if e.get("world_id") == world_id:
                out.append({"source": "own spawn", "creature_id": e["creature_id"],
                            "entity_type": e.get("entity_type", 10), "orig": list(e["position"]),
                            "position": list(e["position"]), "rotation": list(e.get("rotation") or [0, 0, 0]),
                            "level": e.get("level"), "faction1": e.get("faction1"), "faction2": e.get("faction2"),
                            "respawn_time_ms": e.get("respawn_time_ms"), "display_info": None,
                            "move": None, "spawn": e, "retired": False})
        return out

    # ---------------------------------------------------------------- changes
    def _remember(self):
        self.history.append(json.loads(json.dumps(self.doc)))
        del self.history[:-50]

    def undo(self):
        if not self.history:
            return False
        self.doc = self.history.pop()
        return True

    def new_id(self, kind):
        taken = {e.get("id") for e in self.doc["spawns"] + self.doc["moves"]}
        while True:
            i = ("s-" if kind == "spawn" else "m-") + "%08x" % random.getrandbits(32)
            if i not in taken:
                return i

    def edit_unit(self, world_id, unit, values, provenance, basis):
        """Change a unit: an own spawn directly, any other unit through a move entry.

        values may hold position, rotation, level, faction1, faction2, respawn_time_ms,
        display_info (None: leave as the world data has it), retire."""
        self._remember()
        if unit["spawn"] is not None:
            e = unit["spawn"]
            for k in ("position", "rotation", "level", "faction1", "faction2", "respawn_time_ms", "entity_type"):
                if k in values:
                    e[k] = round3(values[k]) if k in ("position", "rotation") and values[k] is not None else values[k]
            e["provenance"], e["basis"] = provenance, basis
            return e
        m = unit["move"]
        if m is None:
            m = {"id": self.new_id("move"), "world_id": world_id, "creature_id": unit["creature_id"],
                 "from": unit["orig"]}
            self.doc["moves"].append(m)
        if "position" in values:
            pos = round3(values["position"])
            m["to"] = None if near(pos, unit["orig"], 0.0005) else pos
        if "rotation" in values:
            m["rotation"] = round3(values["rotation"]) if values["rotation"] is not None else None
        for k in ("level", "faction1", "faction2", "respawn_time_ms", "display_info"):
            if k in values:
                m[k] = values[k]
        if "retire" in values:
            m["retire"] = True if values["retire"] else None
        m["provenance"], m["basis"] = provenance, basis
        for k in list(m):
            if m[k] is None:
                del m[k]
        if all(m.get(k) in (None, False) for k in EDIT_FIELDS):
            self.doc["moves"].remove(m)  # back to the world data
        return m

    def reset_unit(self, unit):
        """Forget the server's own edit of a unit (its move), or delete an own spawn."""
        self._remember()
        if unit["spawn"] is not None:
            self.doc["spawns"] = [e for e in self.doc["spawns"] if e is not unit["spawn"]]
        elif unit["move"] is not None:
            self.doc["moves"] = [e for e in self.doc["moves"] if e is not unit["move"]]

    def add_spawn(self, world_id, creature_id, position, rotation=None, entity_type=None, level=None,
                  faction1=None, faction2=None, respawn_time_ms=None, provenance="guess", basis=""):
        self._remember()
        e = {"id": self.new_id("spawn"), "world_id": world_id, "creature_id": creature_id,
             "entity_type": self.creation_type(creature_id) if entity_type is None else entity_type,
             "position": round3(position), "rotation": round3(rotation or [0, 0, 0]), "level": level,
             "faction1": faction1, "faction2": faction2, "respawn_time_ms": respawn_time_ms,
             "provenance": provenance, "basis": basis}
        e = {k: v for k, v in e.items() if v is not None}
        self.doc["spawns"].append(e)
        return e

    def write(self):
        p = problems(self.doc)
        if p:
            raise SpawnError("not written:\n  " + "\n  ".join(p))
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(encode(self.doc))
        os.replace(tmp, self.path)
        return self.path


def nudge(position, rotation, step, how):
    """A position/rotation moved by `step` metres (or degrees×10 for turns) along world axes.

    how: x+, x-, z+, z-, up, down, yaw+, yaw- (rotation[0] is the yaw in radians)."""
    x, y, z = position
    rot = list(rotation or [0.0, 0.0, 0.0])
    if how == "x+":
        x += step
    elif how == "x-":
        x -= step
    elif how == "z+":
        z += step
    elif how == "z-":
        z -= step
    elif how == "up":
        y += step
    elif how == "down":
        y -= step
    elif how in ("yaw+", "yaw-"):
        turn = math.radians(step * 10) * (1 if how == "yaw+" else -1)
        rot[0] = round((rot[0] + turn + math.pi) % (2 * math.pi) - math.pi, 6)
    return [round(x, 3), round(y, 3), round(z, 3)], rot


def teleport_command(world_id, position):
    x, y, z = position
    return "/c teleport coordinates %d %d %d %d" % (round(x), round(y + 1), round(z), world_id)
