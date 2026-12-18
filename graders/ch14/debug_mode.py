"""Run the retained Chapter 13 debug_mode workload on the Chapter 14 layout."""
from pathlib import Path
import runpy
import sys


if __name__ == "__main__":
    grader = Path(__file__).resolve().parents[1] / "ch13" / "debug_mode.py"
    sys.path.insert(0, str(grader.parent))
    main = runpy.run_path(str(grader))["main"]
    raise SystemExit(main(columns=True))
