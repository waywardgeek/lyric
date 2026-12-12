#!/usr/bin/env python3
"""Run the foundation structured IR ownership cases."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from ir import select
from ir.ownership import CASES, main

if __name__ == '__main__':
    sys.exit(main(select(CASES, classes=False)))
