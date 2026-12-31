"""Shared settings for the PadRim window and background process."""

import os
import sys
from pathlib import Path
from gesture import ACTIONS, EDGES, LIMITS, OPTIONS, CORNER_ACTIONS

if sys.platform == "win32":
    CONFIG = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "PadRim/config.json"
else:
    CONFIG = Path.home() / ".config/padrim/config.json"


def validate(data):
    zones = data["zones"]
    if (
        set(zones) != set(EDGES)
        or type(data["exclusive"]) is not bool
        or type(data.get("background", False)) is not bool
    ):
        raise ValueError
    for zone in zones.values():
        zone.setdefault("segments", [])
        segments = zone["segments"]
        if not isinstance(segments, list) or len(segments) > 12:
            raise ValueError("segments")
        end = 0
        for segment in sorted(segments, key=lambda item: item["start"]):
            start, stop = segment["start"], segment["end"]
            if type(start) is not int or type(stop) is not int or not end <= start < stop <= 100:
                raise ValueError("segment range")
            if stop - start < 5 or segment["action"] not in ACTIONS or segment["reverseAction"] not in ("same", *ACTIONS):
                raise ValueError("segment action")
            end = stop
        zone.setdefault("relative", False)  # Existing configurations used position.
        for key, default in OPTIONS.items():
            value = zone.setdefault(key, default)
            if type(value) is not type(default):
                raise ValueError(key)
            if isinstance(default, str):
                allowed = ("same", *ACTIONS) if default == "same" else CORNER_ACTIONS
                if value not in allowed:
                    raise ValueError(key)
        if not (0 <= zone["minimum"] <= zone["maximum"] <= 100 and 0 <= zone["hold"] <= 1000):
            raise ValueError
        if (
            zone["action"] not in ACTIONS
            or type(zone["invert"]) is not bool
            or type(zone["stepped"]) is not bool
            or type(zone["relative"]) is not bool
        ):
            raise ValueError
        for key, (low, high) in LIMITS.items():
            if type(zone[key]) is not int or not low <= zone[key] <= high:
                raise ValueError
    return data
