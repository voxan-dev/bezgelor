#!/usr/bin/env python3
"""Tests of edit_trailer.py: python3 -I tools/trailer/test_edit_trailer.py (the last one needs ffmpeg)."""
import array
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import edit_trailer as edit  # noqa: E402


def shown_at(setpts, source_time):
    """The second at which a setpts filter shows the frame of `source_time`."""
    expression = re.match(r"setpts='(.*)/TB'", setpts).group(1)
    expression = expression.replace("if(", "choose(").replace("lt(", "less(")
    names = {"T": source_time, "sqrt": math.sqrt, "max": max, "less": lambda a, b: a < b,
             "choose": lambda test, yes, no: yes if test else no}
    return eval(expression, {"__builtins__": {}}, names)


class Speed(unittest.TestCase):
    def test_slowdown_starts_at_full_speed_and_ends_still(self):
        self.assertAlmostEqual(edit.slow_position(0.01, 5), 0.01, places=4)
        self.assertAlmostEqual(edit.slow_position(5, 5), 2.5)
        self.assertLess(edit.slow_position(5, 5) - edit.slow_position(4.9, 5), 0.002)

    def test_rewind_gains_speed_and_reaches_the_first_frame(self):
        steps = [edit.rewind_position(u, 8, 50) for u in range(9)]
        gains = [b - a for a, b in zip(steps, steps[1:])]
        self.assertEqual(gains, sorted(gains))
        self.assertEqual((steps[0], steps[-1]), (0, 50))

    def test_picture_and_sound_agree(self):
        length, slow, rewind = 50.0, 5.0, 8.0
        turn = length - slow / 2
        for u in (0.0, 1.0, 2.5, 4.9):
            self.assertAlmostEqual(shown_at(edit.slow_pts(length, slow), turn + edit.slow_position(u, slow)), turn + u, places=3)
        for u in (0.5, 3.0, 7.9):
            source = length - edit.rewind_position(u, rewind, length)
            self.assertAlmostEqual(shown_at(edit.rewind_pts(length, rewind), source), rewind - u, places=3)

    def test_soundtrack_is_as_long_as_the_picture_and_silent_under_the_logo(self):
        length, slow, rewind = 4.0, 2.0, 2.0
        cut = edit.timeline(length, slow, rewind)
        out = edit.soundtrack(array.array("h", [1000] * int(length * edit.RATE * 2)), length, slow, rewind)
        self.assertAlmostEqual(len(out) / 2 / edit.RATE, cut["end"], places=3)
        silent = out[int(cut["black"] * edit.RATE) * 2:int(cut["back"] * edit.RATE) * 2]
        self.assertFalse(any(silent))
        self.assertEqual(out[100], 1000)


@unittest.skipUnless(shutil.which("ffmpeg"), "needs ffmpeg")
class Film(unittest.TestCase):
    def test_the_cut_has_the_planned_length_and_loses_its_colour(self):
        with tempfile.TemporaryDirectory() as tmp:
            recording, out = os.path.join(tmp, "in.mp4"), os.path.join(tmp, "out.mp4")
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=red:s=160x90:r=10:d=5", recording], check=True)
            edit.main([recording, out, "--freeze", "4", "--slow", "2", "--rewind", "2", "--size", "160x90", "--fps", "10"])
            cut = edit.timeline(4, 2, 2)
            self.assertAlmostEqual(edit.probe(out)[0], cut["end"], delta=0.2)

            def pixel(at):
                raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", "%.2f" % at, "-i", out, "-frames:v", "1", "-vf",
                                      "crop=2:2:4:4", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], check=True, capture_output=True)
                return tuple(raw.stdout[:3])

            red, green, _ = pixel(1)
            self.assertGreater(red - green, 150)
            red, green, _ = pixel(cut["still"] + 0.2)
            self.assertLess(abs(red - green), 12)
            self.assertGreater(red, 30)
            self.assertLess(max(pixel(cut["logo"] - 0.3)), 12)
            red, green, _ = pixel(cut["end"] - 0.6)
            self.assertGreater(red - green, 100)


if __name__ == "__main__":
    unittest.main()
