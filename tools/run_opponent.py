#!/usr/bin/env python3
"""Launch the e1 AI opponent trainer (no mic)."""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "runtime"))

from trainer import main

if __name__ == "__main__":
    main()
