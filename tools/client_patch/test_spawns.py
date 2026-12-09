"""Tests of spawns.py (the window's NPC and object editor). Run: python3 -m unittest test_spawns"""

import json
import os
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import spawns  # noqa: E402


class SpawnTests(unittest.TestCase):
    def setUp(self):
        self.repo = tempfile.mkdtemp()
        d = os.path.join(self.repo, spawns.DATA)
        os.makedirs(d)
        with open(os.path.join(d, "creature_spawns.json"), "w") as fh:
            json.dump({"zone_spawns": [{"world_id": 22, "zone_name": "Auroria", "creature_spawns": [
                {"creature_id": 100, "entity_type": 0, "position": [10.0, 5.0, 20.0], "rotation": [0, 0, 0],
                 "faction1": 1, "faction2": 1}], "object_spawns": []}]}, fh)
        self.s = spawns.Spawns(self.repo).load()

    def tearDown(self):
        shutil.rmtree(self.repo)

    def test_move_change_and_reset(self):
        u = self.s.units(22)[0]
        self.s.edit_unit(22, u, {"position": [11, 5, 20], "level": 7}, "guess", "test")
        m = self.s.doc["moves"][0]
        self.assertEqual((m["from"], m["to"], m["level"]), ([10.0, 5.0, 20.0], [11.0, 5.0, 20.0], 7))
        u = self.s.units(22)[0]
        self.assertEqual((u["position"], u["level"]), ([11, 5, 20], 7))
        # back at the original spot with no other change: the move entry goes away
        self.s.edit_unit(22, u, {"position": [10, 5, 20], "level": None}, "guess", "test")
        self.assertEqual(self.s.doc["moves"], [])
        self.assertTrue(self.s.undo())
        self.assertEqual(len(self.s.doc["moves"]), 1)

    def test_retire_and_new_spawn_written_in_server_layout(self):
        u = self.s.units(22)[0]
        self.s.edit_unit(22, u, {"retire": True}, "derived", "duplicate")
        self.s.add_spawn(22, 200, [1, 2, 3], entity_type=10, provenance="guess", basis="a crate")
        path = self.s.write()
        text = open(path, encoding="utf-8").read()
        self.assertTrue(text.startswith('{\n "_comment": '))
        doc = json.loads(text)
        self.assertEqual(list(doc["spawns"][0])[:4], ["id", "world_id", "creature_id", "entity_type"])
        self.assertTrue(doc["moves"][0]["retire"])
        again = spawns.Spawns(self.repo).load()
        self.assertTrue(again.units(22)[0]["retired"])
        self.assertEqual(again.units(22)[1]["source"], "own spawn")

    def test_invalid_entries_are_not_written(self):
        self.s.add_spawn(22, 200, [1, 2, 3], provenance="guess", basis=" ")
        with self.assertRaises(spawns.SpawnError):
            self.s.write()
        self.assertFalse(os.path.exists(self.s.path))

    def test_nudge(self):
        pos, rot = spawns.nudge([0, 0, 0], [3.1, 0, 0], 1.0, "yaw+")
        self.assertLess(rot[0], 0)  # wraps past pi
        pos, _ = spawns.nudge([0, 0, 0], None, 0.5, "up")
        self.assertEqual(pos, [0, 0.5, 0])


if __name__ == "__main__":
    unittest.main()
