"""python -I -m unittest discover -s tools/custom_spawns"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export  # noqa: E402

CAPTURED = {'world_id': 22, 'creature_id': 4064, 'from': [-2414.938, -925.6245, -1461.655]}


class ExportTest(unittest.TestCase):
    def run_build(self, custom, scenery=None):
        return export.build(custom, scenery or {'spawns': []}, {4064: {'ID': 4064, 'maxLevel': 7, 'factionId': 5}})

    def test_a_placed_unit_becomes_a_scenery_entry_with_the_creatures_level(self):
        custom = {'spawns': [{'id': 's-1', 'world_id': 22, 'creature_id': 4064, 'position': [1, 2, 3],
                              'rotation': [1.5, 0, 0], 'provenance': 'guess', 'basis': 'b'}], 'moves': []}
        _, new, moves, notes = self.run_build(custom)
        self.assertEqual(moves, [])
        self.assertEqual(notes, [])
        e = new[0]
        self.assertEqual((e['builder_id'], e['level'], e['faction1'], e['rotation'], e['entity_type']), ('s-1', 7, 5, [1.5, 0, 0], 10))
        self.assertEqual((e['provenance'], e['basis']), ('guess', 'b'))

    def test_a_plain_move_stays_a_move(self):
        custom = {'spawns': [], 'moves': [dict(CAPTURED, id='m-1', to=[0, 0, 0], provenance='guess', basis='b')]}
        _, new, moves, _ = self.run_build(custom)
        self.assertEqual(new, [])
        self.assertEqual((moves[0]['to'], moves[0]['builder_id'], 'retire' in moves[0]), ([0, 0, 0], 'm-1', False))

    def test_a_turned_unit_is_retired_and_stands_again_with_the_captures_fields(self):
        custom = {'spawns': [], 'moves': [dict(CAPTURED, id='m-2', rotation=[0.5, 0, 0], provenance='guess', basis='b')]}
        _, new, moves, _ = self.run_build(custom)
        self.assertTrue(moves[0]['retire'])
        e = new[0]
        self.assertEqual((e['rotation'], e['display_info'], e['faction1'], e['area_id']), ([0.5, 0, 0], 21720, 682, 384))
        self.assertEqual(e['position'], [-2414.938, -925.625, -1461.655])

    def test_a_unit_that_is_not_there_is_left_out_with_a_note(self):
        custom = {'spawns': [], 'moves': [{'id': 'm-3', 'world_id': 22, 'creature_id': 4064, 'from': [0, 0, 0],
                                           'rotation': [1, 0, 0], 'provenance': 'guess', 'basis': 'b'}]}
        _, new, moves, notes = self.run_build(custom)
        self.assertEqual((new, moves), ([], []))
        self.assertIn('m-3', notes[0])

    def test_an_earlier_export_is_replaced_and_hand_entries_kept(self):
        scenery = {'spawns': [{'creature_id': 1, 'basis': 'hand'}, {'creature_id': 2, 'builder_id': 's-old'}]}
        all_scenery, _, _, _ = self.run_build({'spawns': [], 'moves': []}, scenery)
        self.assertEqual(all_scenery, [{'creature_id': 1, 'basis': 'hand'}])


if __name__ == '__main__':
    unittest.main()
