#!/usr/bin/env python3
"""Inspect count-overflow, Result.Err, and array-growth precondition guards.

Usage: python3 graders/ch27/precondition_guards.py [--chapter=20] COMPILER [ARG ...]
Requires no native execution: invalid unsafe preconditions must not be run.
Safe Err failure behavior is exercised by graders/ch19/error_construction.py.
Temporary sources are removed on success or failure.
"""
from pathlib import Path
import subprocess
import sys
import tempfile


SOURCE = '''value class Box {
    n:u32
    func Box(self) { self.n=7 }
}
func runtime_ok() -> Status { return Status.ok() }
func main() {
    let box=Box()
    var boxes:[Box]=[]
    boxes.resize(1)
    let _ = Result<i32>.Err(runtime_ok())
}
'''


def main():
    compiler = sys.argv[1:]
    errors_only = compiler[:1] == ["--chapter=20"]
    if errors_only:
        compiler = compiler[1:]
    if not compiler:
        raise SystemExit(__doc__)
    checks = 0
    with tempfile.TemporaryDirectory(prefix="lyric-precondition-guards-") as directory:
        source = Path(directory) / "main.ly"
        source.write_text(SOURCE)
        for layout in [["--aos"], ["--soa"]]:
            for unsafe in [False, True]:
                options = ["--unsafe"] if unsafe else []
                result = subprocess.run(
                    compiler + ["--emit-c"] + options + layout + [str(source)],
                    capture_output=True,
                    timeout=60,
                )
                assert result.returncode == 0 and not result.stderr, result.stderr
                # Inspect emitted branches before a native optimizer can erase
                # unreachable code. Never execute this invalid Err construction.
                active = subprocess.run(["cc", "-E", "-P", "-x", "c", "-"],
                                        input=result.stdout, capture_output=True,
                                        check=True, timeout=60).stdout
                for diagnostic in [
                    b"LYR012: object reference count overflow",
                    b"LYR015: Result.Err requires a non-OK status",
                    b"LYR011: array element has no default value",
                ]:
                    code, message = diagnostic.split(b": ", 1)
                    if errors_only and code != b"LYR015":
                        continue
                    # The native emitter passes code and message separately.
                    # A different message cannot make an unsafe guard disappear.
                    if unsafe:
                        assert code not in active, (layout, code)
                    else:
                        start = b'ly_fail("' + code + b'", '
                        end = b', "' + message + b'");'
                        native = any(start in line and line.rstrip().endswith(end)
                                     for line in active.splitlines())
                        assert diagnostic in active or native, (layout, diagnostic)
                    checks += 1
    print(f"precondition guards: {checks}/{checks} passed")


if __name__ == "__main__":
    main()
