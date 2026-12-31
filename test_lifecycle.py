"""Regression tests use synthetic devices, never the desktop's input or audio."""

import json
import os
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event, Thread
from types import SimpleNamespace
from unittest import TestCase
from unittest.mock import patch

from PySide6.QtCore import QMetaObject, QObject, Q_ARG, Qt, Slot
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuick import QQuickWindow
from PySide6.QtTest import QTest

from actions import Commands
from gui import Backend, Reader
from gesture import EdgeSwipe, defaults
from touchpad import Pad


class Cancellation(TestCase):
    def test_stop_during_player_lookup(self):
        entered, resume = Event(), Event()
        calls = []

        def lookup(*args, **kwargs):
            child = SimpleNamespace(returncode=0, terminate=lambda: None)

            def communicate(timeout):
                command = args[0]
                calls.append(command)
                if "list" in command:
                    return "org.mpris.MediaPlayer2.test 1", ""
                entered.set()
                resume.wait(1)
                return 's "Playing"', ""

            child.communicate = communicate
            return child

        with patch("actions.subprocess.Popen", lookup):
            commands = Commands(self.fail)
            commands.start()
            commands.submit("tracks", "Next", False)
            self.assertTrue(entered.wait(1))
            commands.submit("tracks", "Previous", False)
            commands.stop()
            resume.set()
            commands.join(2)
            self.assertFalse(commands.is_alive())
            self.assertEqual(len(calls), 2)
            self.assertFalse(commands.queue)

    def test_active_process_is_reaped(self):
        launched = Event()
        processes = []
        spawn = subprocess.Popen

        def child(*args, **kwargs):
            proc = spawn(
                [sys.executable, "-c", "import time; time.sleep(10)"], **kwargs
            )
            processes.append(proc)
            launched.set()
            return proc

        with patch("actions.subprocess.Popen", child):
            worker = Commands(self.fail)
            worker.start()
            worker.submit("volume", "15%", True)
            self.assertTrue(launched.wait(1))
            worker.stop()
            worker.join(2)
            self.assertFalse(worker.is_alive())
            self.assertLess(processes[0].returncode, 0)

    def test_idle_reader_wakes(self):
        r, w = os.pipe()
        reader = Reader(None, {}, False)
        device = SimpleNamespace(
            fileno=lambda: r, absinfo=lambda code: SimpleNamespace(value=0)
        )
        axis = SimpleNamespace(min=0, max=100)
        entered = Event()
        from select import select

        def wait(*args):
            entered.set()
            return select(*args)

        with patch("reader.select", wait):
            thread = Thread(
                target=reader.listen,
                args=(device, EdgeSwipe(axis, axis, defaults()), None),
                daemon=True,
            )
            thread.start()
            try:
                self.assertTrue(entered.wait(1))
                reader.stop()
                thread.join(0.5)
                self.assertFalse(thread.is_alive())
            finally:
                reader.dispose()
                os.close(w)
                os.close(r)


class Preview(Backend):
    def __init__(self):
        super().__init__()
        self.pads = [
            dict(path="/dev/input/event9", identity="A", instance="1", name="Test")
        ]
        self.starts = []
        self.stops = 0

    @Slot(result="QVariantMap")
    def load(self):
        return dict(
            self.initial(), path="/dev/input/event8", identity="A", exclusive=True
        )

    @Slot(result="QVariantList")
    def scan(self):
        return self.pads

    @Slot()
    def close(self):
        self.stops += 1

    @Slot(int, str, bool)
    def start(self, index, settings, control):
        self.starts.append((index, control))
        self.state.emit(index >= 0, "" if index >= 0 else "Выберите тачпад")


class WindowTests(TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QGuiApplication.instance() or QGuiApplication(
            ["test", "-platform", "offscreen"]
        )

    def setUp(self):
        startup = patch("gui.autostart.enabled", return_value=False)
        startup.start()
        self.addCleanup(startup.stop)
        self.backend = Preview()
        self.engine = QQmlApplicationEngine()
        self.engine.setInitialProperties({"backend": self.backend})
        self.engine.load(str(Path(__file__).with_name("Main.qml")))
        self.window = self.engine.rootObjects()[0]
        self.assertIsInstance(self.window, QQuickWindow)
        self.assertEqual(self.backend.starts, [(0, False)])

    def tearDown(self):
        self.window.close()
        self.engine.deleteLater()
        QTest.qWait(20)

    def test_segment_selection_with_keyboard(self):
        QMetaObject.invokeMethod(self.window, "openZone", Q_ARG("QVariant", 0))
        QMetaObject.invokeMethod(self.window, "addSegment")
        QTest.qWait(30)
        choice = self.window.findChild(QObject, "segmentChoice")
        choice.forceActiveFocus()
        QTest.keyClick(self.window, Qt.Key_Up)
        self.assertEqual(self.window.property("segmentIndex"), 0)
        self.assertTrue(self.window.findChild(QObject, "actionChoice").property("enabled"))

    def test_drag_custom_zone_keeps_mouse_grab(self):
        from PySide6.QtCore import QPointF, QPoint
        self.window.resize(1024, 680)
        self.window.show()
        QMetaObject.invokeMethod(self.window, "openZone", Q_ARG("QVariant", 0))
        QMetaObject.invokeMethod(self.window, "addSegment")
        QTest.qWait(50)
        QMetaObject.invokeMethod(self.window, "edit", Q_ARG("QVariant", "width"), Q_ARG("QVariant", 25))
        # Create free space so the remaining segment can move.
        QMetaObject.invokeMethod(self.window, "updateSegments",
            Q_ARG("QVariant", [dict(start=20, end=70, action="volume", reverseAction="same")]),
            Q_ARG("QVariant", 0))
        QTest.qWait(30)
        def find(item):
            if item.objectName() == "segmentDrag0":
                return item
            for child in item.childItems():
                result = find(child)
                if result is not None:
                    return result
        area = find(self.window.contentItem())
        self.assertIsNotNone(area)
        point = area.mapToScene(QPointF(area.width()/2, area.height()/2)).toPoint()
        QTest.mousePress(self.window, Qt.LeftButton, Qt.NoModifier, point)
        QTest.mouseMove(self.window, point + QPoint(0, 10), 20)
        QTest.mouseMove(self.window, point + QPoint(0, 20), 20)
        QTest.mouseRelease(self.window, Qt.LeftButton, Qt.NoModifier, point + QPoint(0, 20))
        config = self.window.property("config").toVariant()
        item = config["zones"]["right"]["segments"][0]
        self.assertGreater(item["start"], 20)
        self.assertEqual(item["end"] - item["start"], 50)

    def test_editor_keeps_selection_across_language_changes(self):
        self.window.resize(1024, 680)
        edge = self.window.findChild(QObject, "edgeChoice")
        action = self.window.findChild(QObject, "actionChoice")
        for index, title in enumerate(("Volume", "Brightness", "Skip tracks", "Disabled")):
            QMetaObject.invokeMethod(self.window, "openZone", Q_ARG("QVariant", index))
            self.assertEqual(self.window.property("page"), 1)
            self.window.setProperty("english", False)
            self.window.setProperty("english", True)
            QTest.qWait(20)
            self.assertEqual(edge.property("currentIndex"), index)
            self.assertEqual(action.property("displayText"), title)
        self.assertFalse(self.window.property("dirty"))

    def test_keyboard_apply_and_reset_leave_saved_file_intact(self):
        QMetaObject.invokeMethod(self.window, "openZone", Q_ARG("QVariant", 3))
        action = self.window.findChild(QObject, "actionChoice")
        action.forceActiveFocus()
        QTest.keyClick(self.window, Qt.Key_Down)
        self.assertTrue(self.window.property("dirty"))
        with TemporaryDirectory() as directory:
            config = Path(directory) / "settings.json"
            with (
                patch("gui.CONFIG", config),
                patch("gui.autostart.enabled", return_value=False),
                patch("gui.autostart.configure"),
            ):
                QTest.keyClick(self.window, Qt.Key_S, Qt.ControlModifier)
                for _ in range(100):
                    QTest.qWait(10)
                    if not self.window.property("saving"):
                        break
                self.assertFalse(self.window.property("dirty"))
                self.window.findChild(QObject, "resetButton").click()
                self.assertTrue(self.window.property("dirty"))
                self.assertEqual(action.property("currentIndex"), 0)
                self.assertEqual(json.loads(config.read_text())["zones"]["top"]["action"], "volume")

    def test_background_can_be_saved_without_enabling_autostart(self):
        self.window.setProperty("page", 3)
        with (
            TemporaryDirectory() as directory,
            patch("gui.CONFIG", Path(directory) / "config.json") as config,
            patch("gui.autostart.configure") as configure,
        ):
            self.window.findChild(QObject, "backgroundToggle").click()
            self.assertFalse(self.window.findChild(QObject, "autoStartToggle").property("checked"))
            QMetaObject.invokeMethod(self.window, "apply")
            for _ in range(100):
                QTest.qWait(10)
                if not self.window.property("saving"):
                    break
            self.assertFalse(self.window.property("dirty"))
            data = json.loads(config.read_text())
            self.assertTrue(data["background"])
            configure.assert_called_once_with(False, data, background=True)

    def test_refresh_does_not_transfer_control(self):
        for identity in ("A", "B"):
            self.window.setProperty("deviceIndex", 0)
            self.window.setProperty("control", True)
            self.backend.pads = [
                dict(
                    path="/dev/input/event9",
                    identity=identity,
                    instance=identity,
                    name="Replacement",
                )
            ]
            QMetaObject.invokeMethod(self.window, "scan", Q_ARG("QVariant", False))
            self.assertEqual(self.backend.starts[-1], (-1, False))

    def test_unplug_and_reconnect_require_selection(self):
        self.window.setProperty("control", True)
        self.backend.pads = []
        self.backend.disconnected.emit()
        self.assertEqual(self.window.property("deviceIndex"), -1)
        self.assertFalse(self.window.property("control"))
        self.backend.pads = [
            dict(path="/dev/input/event9", identity="A", instance="2", name="Test")
        ]
        QMetaObject.invokeMethod(self.window, "scan", Q_ARG("QVariant", False))
        self.assertEqual(self.backend.starts[-1], (-1, False))

    def test_debounce(self):
        self.window.setProperty("control", True)
        for _ in range(4):
            QMetaObject.invokeMethod(self.window, "changedSettings")
        self.assertFalse(self.window.property("control"))
        self.assertEqual(self.backend.stops, 1)
        self.assertEqual(len(self.backend.starts), 1)
        QTest.qWait(250)
        self.assertEqual(self.backend.starts, [(0, False), (0, False)])

    def test_static_contact_stops_painting(self):
        def descendants(item):
            for child in item.childItems():
                yield child
                yield from descendants(child)

        paints = []
        for item in descendants(self.window.contentItem()):
            if "Canvas" in item.metaObject().className():
                item.painted.connect(lambda: paints.append(1))
        self.backend.frame.emit(
            dict(
                points=[dict(key=1, x=10, y=30, rawX=10, rawY=30)],
                status="Test",
                result="",
                edge="left",
            )
        )
        QTest.qWait(1050)
        self.assertTrue(paints)
        paints.clear()
        QTest.qWait(150)
        self.assertFalse(paints)

    def test_only_latest_request_starts_after_release(self):
        backend = Backend()
        backend.devices = [Pad(Path("/dev/input/event1"), "Test", "A", "1")]
        settings = json.dumps(backend.initial())
        with patch("gui.Reader") as factory:
            old = factory.return_value
            old.connected = False
            old.error = ""
            old.snapshot = None
            old.lost = False
            old.stop_event.is_set.return_value = False
            old.is_alive.return_value = True
            backend.start(0, settings, True)
            old.stop_event.is_set.return_value = True
            for mode in [False, True, False]:
                backend.start(0, settings, mode)
            self.assertEqual(factory.call_count, 1)
            old.is_alive.return_value = False
            backend.poll()
            self.assertEqual(factory.call_count, 2)
            self.assertFalse(factory.call_args.args[2])
            backend.close()
            self.assertIsNone(backend.pending)
