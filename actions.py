"""Translate gestures into previews and desktop commands."""

import json
import shutil
import subprocess
from threading import Condition, Thread
from collections import deque
from time import monotonic

from gesture import ANALOG


def action_for(zone, direction, level):
    action = zone["action"]
    positive = (direction in ("up", "right")) != zone["invert"]
    if action == "tracks":
        return (
            ("Следующий трек", "Next") if positive else ("Предыдущий трек", "Previous")
        )
    if action == "pause":
        return "Пуск / пауза", "PlayPause"
    fixed = {"next": ("Следующий трек", "Next"), "previous": ("Предыдущий трек", "Previous"),
             "mic": ("Микрофон", "ToggleMute")}
    if action in fixed:
        return fixed[action]
    title = "Громкость" if action != "brightness" else "Яркость"
    value = f"{level:+d}%" if zone.get("relative", False) and not zone["stepped"] else f"{level}%"
    if zone["stepped"]:
        sign = "+" if positive else "-"
        value = f"{sign}{zone['step']}%"
    elif not zone.get("relative"):
        value = f"{max(zone['minimum'], min(zone['maximum'], level))}%"
    return f"{title}  {value}", value


def run(*args):
    return subprocess.run(
        args, timeout=1, text=True, check=True, capture_output=True
    ).stdout


def bounded(value, current, bounds):
    target = int(value.rstrip("%"))
    if value.startswith(("+", "-")):
        target += current
    return max(bounds[0], min(bounds[1], target))


def execute(action, value, runner=None, bounds=(0, 100)):
    invoke = runner or run
    if action == "mic":
        invoke("wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle")
        return
    if action == "appVolume":
        pid = json.loads(invoke("hyprctl", "activewindow", "-j")).get("pid")
        streams = json.loads(invoke("pactl", "-f", "json", "list", "sink-inputs"))
        matching = [stream for stream in streams if pid and
                    stream["properties"].get("application.process.id") == str(pid)]
        if not matching:
            raise RuntimeError("У активного окна нет звукового потока.")
        for stream in matching:
            channels = stream["volume"].values()
            current = max(int(channel["value_percent"].rstrip("%")) for channel in channels)
            target = bounded(value, current, bounds)
            invoke("pactl", "set-sink-input-volume", str(stream["index"]), f"{target}%")
        return
    if bounds != (0, 100) and value.startswith(("+", "-")):
        if action == "volume":
            current = round(float(invoke("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@").split()[1]) * 100)
        else:
            actual = int(invoke("brightnessctl", "-c", "backlight", "get"))
            maximum = int(invoke("brightnessctl", "-c", "backlight", "max"))
            current = round(100 * actual / maximum)
        value = f"{bounded(value, current, bounds)}%"
    if action in ("tracks", "pause", "next", "previous"):
        players = [
            line.split()[0]
            for line in invoke(
                "busctl", "--user", "--no-pager", "--no-legend", "list"
            ).splitlines()
            if line.startswith("org.mpris.MediaPlayer2.")
        ]
        if not players:
            raise RuntimeError("Откройте проигрыватель с поддержкой MPRIS.")
        path = "/org/mpris/MediaPlayer2"
        interface = "org.mpris.MediaPlayer2.Player"
        for player in players:
            if '"Playing"' in invoke(
                "busctl",
                "--user",
                "get-property",
                player,
                path,
                interface,
                "PlaybackStatus",
            ):
                break
        else:
            player = players[0]
        invoke("busctl", "--user", "call", player, path, interface, value)
    elif action == "volume":
        if value[0] in "+-":
            value = value[1:] + value[0]
        invoke("wpctl", "set-volume", "--limit", "1.0", "@DEFAULT_AUDIO_SINK@", value)
    elif action == "brightness":
        if value.startswith("-"):
            value = value[1:] + "-"
        invoke("brightnessctl", "-c", "backlight", "set", value)


def show_level(action, value, invoke):
    """Use the same Omarchy OSD as the hardware keys."""
    if action not in ("volume", "brightness") or not shutil.which("omarchy-shell"):
        return
    try:
        muted = False
        if value.startswith(("+", "-")):
            if action == "volume":
                result = invoke("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@")
                level = round(float(result.split()[1]) * 100)
                muted = "[MUTED]" in result
            else:
                actual = int(invoke("brightnessctl", "-c", "backlight", "get"))
                maximum = int(invoke("brightnessctl", "-c", "backlight", "max"))
                level = round(100 * actual / maximum)
        else:
            level = round(float(value.removesuffix("%")))
        level = max(0, min(100, level))
        icon = "brightness"
        if action == "volume":
            icon = "volume-muted" if muted or level == 0 else "volume-high"
        payload = json.dumps({"icon": icon, "value": level, "max": 100})
        invoke("omarchy-shell", "-q", "osd", "show", payload)
    except (
        OSError,
        ValueError,
        IndexError,
        ArithmeticError,
        subprocess.SubprocessError,
    ):
        # The adjustment already succeeded even if the shell is restarting.
        return


class Commands(Thread):
    """Serialize desktop actions without stalling evdev or the window."""

    def __init__(self, report):
        super().__init__(daemon=True)
        self.report = report
        self.queue = deque()
        self.lock = Condition()
        self.closed = False
        self.process = None

    def gesture(self, swipe, update, control):
        if update:
            zone = swipe.active_zone
            swipe.result, value = action_for(zone, *update)
            if control:
                continuous = zone["action"] in ANALOG and not zone["stepped"]
                self.submit(zone["action"], value, continuous, (zone["minimum"], zone["maximum"]))

    def submit(self, action, value, continuous, bounds=(0, 100)):
        with self.lock:
            if self.closed:
                return
            if (
                continuous
                and self.queue
                and self.queue[-1][0] == action
                and self.queue[-1][2] and self.queue[-1][3] == bounds
            ):
                previous = self.queue[-1][1]
                if value.startswith(("+", "-")):
                    if previous.startswith(value[0]):
                        self.queue.pop()
                        value = f"{int(previous[:-1]) + int(value[:-1]):+d}%"
                elif not previous.startswith(("+", "-")):
                    self.queue.pop()
            self.queue.append((action, value, continuous, bounds))
            self.lock.notify()

    def stop(self):
        with self.lock:
            self.closed = True
            self.queue.clear()
            if self.process is not None:
                self.process.terminate()
            self.lock.notify()

    def invoke(self, *args):
        # Serialize cancellation and launch, including each MPRIS lookup.
        with self.lock:
            if self.closed:
                raise InterruptedError
            child = subprocess.Popen(
                args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True
            )
            self.process = child
        try:
            try:
                output, _ = child.communicate(timeout=1)
            except subprocess.TimeoutExpired:
                child.kill()
                child.communicate()
                raise
            if child.returncode:
                raise subprocess.CalledProcessError(child.returncode, args)
            return output
        finally:
            with self.lock:
                self.process = None

    def perform(self, action, value, bounds=(0, 100)):
        execute(action, value, self.invoke, bounds)
        if not self.closed:
            show_level(action, value, self.invoke)

    def run(self):
        next_write = 0
        while True:
            with self.lock:
                self.lock.wait_for(lambda: self.closed or self.queue)
                if self.closed:
                    return
                delay = next_write - monotonic()
                if delay > 0:
                    self.lock.wait(delay)
                    continue
                action, value, continuous, bounds = self.queue.popleft()
            next_write = monotonic() + 1 / 30 if continuous else 0
            try:
                self.perform(action, value, bounds)
            except (OSError, RuntimeError, ValueError, KeyError, ArithmeticError, subprocess.SubprocessError) as error:
                if not self.closed:
                    self.report(str(error))
