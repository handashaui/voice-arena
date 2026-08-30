#!/usr/bin/env python3
"""Launch the voice-arena controller."""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "runtime"))

from loop import main

if __name__ == "__main__":
    main()
