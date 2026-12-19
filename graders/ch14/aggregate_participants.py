#!/usr/bin/env python3
"""Recheck the ordinary owning containers introduced in Chapter 13."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ch13"))
from participant_aggregates import CASES, NEGATIVE_CASES, field_source, helper
from tuples import main

# Chapter 30 admits the managed buffer declaration but forbids replacement
# with an owning array. Never accept either diagnostic for the same stage.
MANAGED_BUFFER_CASE = ("managed-handle-array-owning-replacement", field_source, "LYC308")

if __name__ == "__main__":
    if sys.argv[1:2] == ["--managed-buffers"]:
        sys.argv.pop(1)
        NEGATIVE_CASES = [MANAGED_BUFFER_CASE if case[1] == field_source else case
                          for case in NEGATIVE_CASES]
    options = []
    while len(sys.argv) > 1 and sys.argv[1] in ("--aos", "--soa", "--runtime-debug"):
        option = sys.argv.pop(1)
        options.append("--debug" if option == "--runtime-debug" else option)
    sys.exit(main(CASES, NEGATIVE_CASES, "aggregate-participants",
                  emission_options=tuple(options)))
