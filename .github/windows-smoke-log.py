"""Capture startup errors from the windowed executable during Windows CI."""

import os
import sys

if log_path := os.environ.get("PADRIM_SMOKE_LOG"):
    log_file = open(log_path, "w", encoding="utf-8", buffering=1)
    sys.stdout = sys.stderr = log_file
