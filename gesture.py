"""Gesture recognition in normalized touchpad coordinates."""

from enum import Enum, auto
from time import monotonic

EDGES = ("right", "left", "bottom", "top")
ANALOG = ("volume", "brightness", "appVolume")
ACTIONS = ("off", "volume", "brightness", "tracks", "pause", "next", "previous", "mic", "appVolume")
CORNER_ACTIONS = ("off", "pause", "next", "previous", "mic")
OPTIONS = dict(accelerate=False, twoFingers=False, hold=0, minimum=0, maximum=100,
               secondAction="same", reverseAction="same", secondReverse="same",
               upperSwipe="off", upperHold="off", lowerSwipe="off", lowerHold="off")
LIMITS = {
    "width": (2, 35),
    "threshold": (1, 30),
    "timeout": (50, 1000),
    "step": (1, 30),
}


def defaults():
    return {
        edge: dict(
            action=action,
            width=8,
            threshold=6,
            timeout=250,
            step=3,
            stepped=False,
            relative=True,
            invert=False,
            segments=[],
            **OPTIONS,
        )
        for edge, action in zip(EDGES, ACTIONS[1:4] + ("off",))
    }


class Mode(Enum):
    IDLE = auto()
    PENDING = auto()
    PASS = auto()
    CONSUME = auto()


class EdgeSwipe:
    def __init__(self, x_axis, y_axis, zones):
        self.x_axis, self.y_axis = x_axis, y_axis
        self.zones = zones
        self.mode = Mode.IDLE
        self.edge = ""
        self.status = "Ожидание касания"
        self.result = ""
        self.level = None
        self.deadline = None
        self.candidates = {}
        self.corner = None
        self.active_zone = None

    def normalize(self, x, y):
        def percent(value, axis):
            return max(0, min(100, 100 * (value - axis.min) / (axis.max - axis.min)))

        return percent(x, self.x_axis), percent(y, self.y_axis)

    def cancel(self, reason):
        self.status = reason
        self.deadline = None
        self.level = None
        if self.mode != Mode.CONSUME:
            self.mode = Mode.PASS

    def expire(self, now):
        if self.corner and self.mode == Mode.PENDING and now >= self.deadline:
            zone, prefix = self.corner
            if zone[prefix + "Hold"] != "off":
                return self.corner_action(zone[prefix + "Hold"])
        self.candidates = {
            edge: end for edge, end in self.candidates.items() if end > now
        }
        self.deadline = min(self.candidates.values(), default=None)
        if not self.candidates:
            self.cancel("Время распознавания истекло")
        else:
            self.edge = next(iter(self.candidates))

    def corner_action(self, action):
        self.active_zone = dict(self.zones[self.edge], action=action)
        self.mode = Mode.CONSUME
        self.level = 0
        self.deadline = None
        self.corner = None
        self.status = "Распознано"
        return "corner", 0

    def begin(self, points, tracking, x, y, now, joining):
        allowed = [edge for edge, end in self.candidates.items() if end > now] if joining else self.zones
        self.origin = tracking, x, y
        self.started = self.last_motion = now
        self.corner = None
        candidates = {}
        self.parts = {}
        for edge in allowed:
            zone = self.zones[edge]
            if len(points) == 2 and not zone["twoFingers"]:
                continue
            vertical = edge in ("left", "right")
            distances = [(px if edge == "left" else 100-px) if vertical else
                         (py if edge == "top" else 100-py) for px, py in points]
            if max(distances) > zone["width"]:
                continue
            prefix = "upper" if y <= zone["width"] else "lower" if 100-y <= zone["width"] else None
            if vertical and prefix and len(points) == 1 and not zone["twoFingers"] and any(
                zone[prefix + kind] != "off" for kind in ("Hold", "Swipe")
            ):
                self.corner = zone, prefix
                candidates = {edge: now + (0.45 if zone[prefix+"Hold"] != "off" else zone["timeout"]/1000)}
                break
            second = (y if vertical else x) >= 50 and zone["secondAction"] != "same"
            action = zone["secondAction"] if second else zone["action"]
            reverse = zone["secondReverse" if second else "reverseAction"]
            if zone.get("segments"):
                positions = [py if vertical else px for px, py in points]
                segment = next((item for item in zone["segments"]
                                if all(item["start"] <= position <= item["end"] for position in positions)), None)
                if segment is None:
                    continue
                action, reverse = segment["action"], segment["reverseAction"]
            self.parts[edge] = action, reverse
            if action != "off" or reverse not in ("off", "same"):
                candidates[edge] = now + (zone["hold"] + zone["timeout"]) / 1000
        self.candidates = candidates
        if not candidates and len(points) == 2:
            return self.cancel("Несколько пальцев")
        if not self.candidates:
            return self.cancel("Вне активных зон")
        self.deadline = min(self.candidates.values())
        self.edge = next(iter(self.candidates))
        self.status = "Ожидание движения"
        self.mode = Mode.PENDING
        return

    def update(self, contacts, blocked):
        if not contacts:
            if self.mode == Mode.PENDING:
                self.status = "Недостаточное движение"
            self.mode = Mode.PASS if blocked else Mode.IDLE
            self.deadline = None
            self.edge = ""
            self.level = None
            return
        if self.mode == Mode.PASS:
            return
        if self.mode == Mode.IDLE:
            self.result = ""
        if blocked or len(contacts) > 2:
            return self.cancel("Кнопка или мультитач")
        if any(x is None or y is None for _, x, y in contacts):
            return self.cancel("Нет координат")
        points = [self.normalize(x, y) for _, x, y in contacts]
        x, y = (sum(axis) / len(points) for axis in zip(*points))
        tracking = tuple(sorted(key for key, _, _ in contacts))
        now = monotonic()
        joining = (self.mode == Mode.PENDING and len(tracking) == 2
                   and len(self.origin[0]) == 1 and self.origin[0][0] in tracking)
        if self.mode == Mode.IDLE or joining:
            return self.begin(points, tracking, x, y, now, joining)
        if tracking != self.origin[0]:
            return self.cancel("Смена касания")
        direction = None
        if self.mode == Mode.PENDING:
            if self.corner:
                zone, prefix = self.corner
                if max(abs(x-self.origin[1]), abs(y-self.origin[2])) >= zone["threshold"]:
                    if zone[prefix+"Swipe"] != "off" and now < self.deadline:
                        return self.corner_action(zone[prefix+"Swipe"])
                    return self.cancel("Движение поперёк зоны")
                return self.expire(now) if now >= self.deadline else None
            self.expire(now)
            if not self.candidates:
                return
            dx, dy = x - self.origin[1], self.origin[2] - y
            vertical = abs(dy) > abs(dx)
            delta = dy if vertical else dx
            edge = next(
                (k for k in self.candidates if (k in ("right", "left")) == vertical),
                None,
            )
            if edge is None:
                if abs(delta) >= self.zones[self.edge]["threshold"]:
                    self.cancel("Движение поперёк зоны")
                return
            self.edge = edge
            if abs(delta) < self.zones[edge]["threshold"]:
                self.status = (
                    f"Порог {abs(delta):.1f} / {self.zones[edge]['threshold']}%"
                )
                return
            zone = self.zones[edge]
            if len(points) != (2 if zone["twoFingers"] else 1) or now - self.started < zone["hold"] / 1000:
                return self.cancel("Недостаточное удержание или число пальцев")
            action, reverse = self.parts[edge]
            if delta < 0 and reverse != "same":
                action = reverse
            if action == "off":
                return self.cancel("Отключено")
            self.active_zone = dict(zone, action=action)
            self.mode = Mode.CONSUME
            self.deadline = None
            direction = (
                ("up" if delta > 0 else "down")
                if vertical
                else ("right" if delta > 0 else "left")
            )
            self.status = (
                "Распознано "
                + {"up": "↑", "down": "↓", "right": "→", "left": "←"}[direction]
            )
        elif self.level is None:
            return

        zone = self.active_zone
        level = 100 - y if self.edge in ("right", "left") else x
        level = round(100 - level if zone["invert"] else level)
        if zone.get("relative", False) and not zone["stepped"] and zone["action"] in ANALOG:
            origin = 100 - self.origin[2] if self.edge in ("right", "left") else self.origin[1]
            origin = round(100 - origin if zone["invert"] else origin)
            previous = self.level if self.level is not None else origin
            delta = level - previous
            self.level = level
            if not delta:
                return
            if zone["accelerate"]:
                speed = abs(delta) / max(now - self.last_motion, 0.001)
                delta = round(delta * (1 + min(2, max(0, speed - 30) / 100)))
            self.last_motion = now
            return direction, delta
        if direction is None and (
            self.level == level
            or zone["stepped"]
            or zone["action"] not in ANALOG
        ):
            return
        self.level = level
        return direction, level


class RightEdgeSwipe(EdgeSwipe):
    def __init__(self, x_axis, y_axis, edge_percent=8, threshold_percent=6):
        zone = defaults()["right"]
        zone.update(width=edge_percent, threshold=threshold_percent, relative=False)
        super().__init__(x_axis, y_axis, {"right": zone})
