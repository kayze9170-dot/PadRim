"""Synthetic Precision Touchpad reports and Windows level calculations."""

import sys
from types import SimpleNamespace
from unittest import TestCase, skipUnless

from gesture import defaults

if sys.platform == "win32":
    from windows_actions import target_level
    from windows_input import Axis, WindowsReader


@skipUnless(sys.platform == "win32", "Windows Raw Input backend")
class WindowsInputTests(TestCase):
    def setUp(self):
        self.axes = Axis(0, 1000), Axis(0, 500)
        self.reader = WindowsReader(
            SimpleNamespace(session=None, error=""), None, dict(zones=defaults()), False
        )
        self.addCleanup(self.reader.stop)
        self.reader.start()
        self.reader.feed((0, [], False))

    def contact(self, key, x, y):
        return (key, x, y), self.axes, False

    def test_right_edge_swipe(self):
        self.reader.feed((1, [self.contact(4, 970, 420)], False))
        self.reader.feed((1, [self.contact(4, 970, 210)], False))
        self.assertTrue(self.reader.snapshot["active"])
        self.assertEqual(self.reader.snapshot["result"], "Громкость  +42%")
        self.reader.feed((0, [], False))
        self.assertFalse(self.reader.snapshot["active"])
        self.assertEqual(self.reader.snapshot["points"], [])

    def test_hybrid_multitouch_is_processed_as_one_frame(self):
        self.reader.feed((2, [self.contact(1, 960, 400)], False))
        self.assertIsNone(self.reader.snapshot)
        self.reader.feed((0, [self.contact(2, 800, 400)], False))
        self.assertEqual(len(self.reader.snapshot["points"]), 2)
        self.assertFalse(self.reader.snapshot["active"])
        self.assertEqual(self.reader.snapshot["status"], "Несколько пальцев")

    def test_windows_level_commands_clamp_steps(self):
        self.assertEqual(target_level("+15%", 90), 100)
        self.assertEqual(target_level("-35%", 25), 0)
        self.assertEqual(target_level("25%", 90), 25)
