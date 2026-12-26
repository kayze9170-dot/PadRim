"""Shared settings for the PadRim window and background process."""

import os
import sys
from pathlib import Path
from gesture import ACTIONS, EDGES, LIMITS

if sys.platform == "win32":
    CONFIG = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "PadRim/config.json"
else:
    CONFIG = Path.home() / ".config/padrim/config.json"


def validate(data):
    zones = data["zones"]
    if set(zones) != set(EDGES) or type(data["exclusive"]) is not bool:
        raise ValueError
    for zone in zones.values():
        if (
            zone["action"] not in ACTIONS
            or type(zone["invert"]) is not bool
            or type(zone["stepped"]) is not bool
        ):
            raise ValueError
        for key, (low, high) in LIMITS.items():
            if type(zone[key]) is not int or not low <= zone[key] <= high:
                raise ValueError
    return data
