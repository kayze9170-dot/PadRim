from types import SimpleNamespace
from unittest import TestCase
from unittest.mock import Mock, patch

from actions import execute
from gesture import EdgeSwipe, Mode, defaults
from test_padrim import finger
from touchpad import FrameRouter


class ConfigurableGestures(TestCase):
    def setUp(self):
        axis = SimpleNamespace(min=0, max=100)
        self.zones = defaults()
        self.swipe = EdgeSwipe(axis, axis, self.zones)
        self.zone = self.zones["right"]

    def move(self, y):
        return self.swipe.update([(1, 99, y)], False)

    def test_corner_hold_and_swipe_fire_once(self):
        self.zone.update(upperHold="mic", upperSwipe="pause")
        self.move(2)
        self.assertIsNotNone(self.swipe.expire(self.swipe.deadline))
        self.assertEqual(self.swipe.active_zone["action"], "mic")
        self.assertIsNone(self.move(15))
        self.swipe.update([], False)
        self.move(2)
        self.assertIsNotNone(self.move(12))
        self.assertEqual(self.swipe.active_zone["action"], "pause")

    def test_second_half_reverse_assignment(self):
        self.zone.update(secondAction="appVolume", secondReverse="previous")
        self.move(65)
        self.move(75)
        self.assertEqual(self.swipe.active_zone["action"], "previous")

    @patch("gesture.monotonic")
    def test_hold_and_acceleration(self, clock):
        self.zone.update(hold=100, accelerate=True)
        clock.return_value = 1
        self.move(50)
        clock.return_value = 1.05
        self.assertIsNone(self.move(40))
        self.assertEqual(self.swipe.mode, Mode.PASS)
        self.swipe.update([], False)
        self.move(50)
        clock.return_value = 1.25
        self.assertEqual(self.move(44), ("up", 6))
        clock.return_value = 1.26
        self.assertEqual(self.move(38), (None, 18))

    def test_scroll_forwarded_outside_and_suppressed_inside(self):
        from evdev import InputEvent, ecodes as e
        self.zone["twoFingers"] = True
        for x, captured in [(50, False), (99, True)]:
            with self.subTest(x=x):
                output = Mock()
                swipe = EdgeSwipe(self.swipe.x_axis, self.swipe.y_axis, self.zones)
                router = FrameRouter(swipe, 0, output)
                router.process(finger(x, 50))
                router.process(finger(x, 60, 1) + [InputEvent(0, 0, e.EV_KEY, e.BTN_TOOL_DOUBLETAP, 1)])
                update = router.process([InputEvent(0, 0, e.EV_ABS, e.ABS_MT_POSITION_Y, 40)])
                self.assertEqual(update is not None, captured)
                self.assertEqual(output.write_event.called, not captured)

    def test_limits_use_current_system_level(self):
        invoke = Mock(side_effect=["Volume: 0.65", ""])
        execute("volume", "+15%", invoke, (10, 70))
        self.assertEqual(invoke.call_args.args[-1], "70%")


    def test_custom_segments_select_action_and_leave_gaps(self):
        self.zone["segments"] = [
            dict(start=10, end=40, action="volume", reverseAction="same"),
            dict(start=60, end=90, action="brightness", reverseAction="previous"),
        ]
        self.move(20)
        self.move(10)
        self.assertEqual(self.swipe.active_zone["action"], "volume")
        self.swipe.update([], False)
        self.move(70)
        self.move(80)
        self.assertEqual(self.swipe.active_zone["action"], "previous")
        self.swipe.update([], False)
        self.move(50)
        self.assertEqual(self.swipe.mode, Mode.PASS)

    def test_segment_validation_rejects_overlap(self):
        from settings import validate
        self.zone["segments"] = [
            dict(start=0, end=60, action="volume", reverseAction="same"),
            dict(start=50, end=90, action="brightness", reverseAction="same"),
        ]
        with self.assertRaises(ValueError):
            validate(dict(zones=self.zones, exclusive=False))
