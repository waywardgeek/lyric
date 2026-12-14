#!/usr/bin/env python3
"""Retained Ch13 debug-only allocator invariant contract.

Run from repository root: python3 graders/ch13/debug_mode.py COMPILER [ARG ...]
Requires Python3 and C11 compiler (CC, default clang). No downloads.
Checks generated metadata/guards in both layouts and executes a valid counted
program at O0/O2 in both modes. Debug assertions are not language safety checks.
"""
import json
import os
import re
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

SOURCE = '''value class Box {
    func Box(self) {}
    pub func show(self) { print("live") }
    pub func keep(self)->Box { return self }
    final func finish(self) { print("drop") }
}
func main() {
    if true {
        let box=Box()
        box.show()
    }
    print("done")
}
'''
NULL_SOURCE = '''class Box { func Box(self) {} }
func main() { let box:Box?=null; box!.destroy() }
'''


def run(command):
    return subprocess.run(command, capture_output=True, timeout=30)


def check_receivers(functions):
    show, = (f for f in functions if f["name"] == "show")
    keep, = (f for f in functions if f["name"] == "keep")
    # The caller holds the evaluated snapshot through the call, not a Move.
    main, = (f for f in functions if f["name"] == "main")
    nodes = main["nodes"]
    call, = (n for n in nodes if n["kind"] == "Call" and n["symbol"] == "show")
    box, = (n for n in nodes if n["kind"] == "Local" and n["symbol"] == "box")
    snapshot, = (n for n in nodes if n["kind"] == "Ref" and n["operands"] == [box["id"]])
    assert call["operands"] == [snapshot["id"]]
    release, = (n for n in nodes if n["kind"] == "Unref" and n["operands"] == call["operands"])
    order, = (n["children"] for n in nodes if n["kind"] == "Region" and call["id"] in n["children"])
    assert order.index(snapshot["id"]) < order.index(call["id"]) < order.index(release["id"])

    for method in (show, keep):
        assert method["borrowedReceiver"] is True
        nodes = method["nodes"]
        receiver, = (n for n in nodes if n["kind"] == "Local" and n["symbol"] == "self")
        # Both fixture methods are straight-line. Arena order is not execution order.
        region, = (n for n in nodes if n["kind"] == "Region")
        order = region["children"]
        ownership = [n for n in nodes if n["kind"] in ("Ref", "Move", "Unref")]
        if method is show:
            assert not ownership
            continue

        # Only the new holder may be moved. Its cleanup sees an empty slot.
        retain, = (n for n in ownership if n["kind"] == "Ref")
        move, = (n for n in ownership if n["kind"] == "Move")
        result, = (n for n in nodes if n["kind"] == "Return")
        assert retain["operands"] == [receiver["id"]]
        assert move["operands"] == [retain["id"]]
        assert result["operands"] == [move["id"]]
        assert (order.index(receiver["id"]) < order.index(retain["id"]) <
                order.index(move["id"]) < order.index(result["id"]))
        for cleanup in ownership:
            if cleanup["kind"] == "Unref":
                assert cleanup["operands"] == [retain["id"]]
                assert order.index(move["id"]) < order.index(cleanup["id"]) < order.index(result["id"])


def main():
    compiler = sys.argv[1:]
    if not compiler:
        raise SystemExit("supply compiler command")
    passed = 0
    with tempfile.TemporaryDirectory(prefix="lyric-debug-mode-") as directory:
        root = Path(directory)
        source = root / "case.ly"
        source.write_text(SOURCE)
        null_source = root / "null.ly"
        null_source.write_text(NULL_SOURCE)
        # Check the input convention separately from ownership of the result.
        inspected = run(compiler + ["--inspect-ir", str(source)])
        assert inspected.returncode == 0 and not inspected.stderr, inspected.stderr
        functions = json.loads(inspected.stdout)["functions"]
        check_receivers(functions)
        print("PASS borrowed receivers and owned self result")
        for layout in ([], ["--soa"]):
            for debug in (False, True):
                options = layout + (["--debug"] if debug else [])
                label = ("soa" if layout else "aos") + ("-debug" if debug else "-default")
                try:
                    emitted = run(compiler + ["--emit-c", *options, str(source)])
                    assert emitted.returncode == 0 and not emitted.stderr, emitted.stderr
                    text = emitted.stdout.decode()
                    for marker in ("unsigned char state;", "_destroying_state", "invalid object retain",
                                   "invalid object release", "invalid object destruction",
                                   "empty object reference count", "unbalanced destruction references",
                                   "_identities;", "_identity_next;", "_resolve(uint64_t handle"):
                        assert (marker in text) == debug, (label, marker)
                    # Null unwrap remains a required checked operation in either mode.
                    null = run(compiler + ["--emit-c", *options, str(null_source)])
                    assert null.returncode == 0 and not null.stderr, null.stderr
                    assert b"LYR013: null handle unwrap" in null.stdout
                    c_source = root / "case.c"
                    c_source.write_bytes(emitted.stdout)
                    for optimization in ("-O0", "-O2"):
                        executable = root / "case"
                        built = run(shlex.split(os.environ.get("CC", "clang")) +
                                    ["-std=c11", optimization, str(c_source), "-o", str(executable)])
                        assert built.returncode == 0, built.stderr
                        result = run([str(executable)])
                        assert (result.returncode, result.stdout, result.stderr) == (0, b"livedropdone", b""), result
                    # Exercise the real generated helpers independently of source
                    # effect restrictions and mandatory IR ownership simplification.
                    # This is runtime instrumentation, not a source-language pass.
                    pattern = r"static ly_unit (\w+)_destroy_body\(uint64_t index\)\n\{"
                    matches = list(re.finditer(pattern, text))
                    assert len(matches) == 1, "expected one Box destruction body"
                    match = matches[0]
                    name = match.group(1)
                    # Runtime debug handles are allocation identities, not slots.
                    # Resolve freshly after calls rather than retain a metadata pointer.
                    metadata_index = (f'{name}_resolve(index, __FILE__, __LINE__, 1, "probe")'
                                      if debug else 'index')
                    probe = f"""
    if ((({name}_slot *){name}_slots.data)[{metadata_index}].references != 1) exit(91);
    uint64_t probe_holder = {name}_retain(index, __FILE__, __LINE__, 1);
    {name}_release(&probe_holder, __FILE__, __LINE__, 1);
    if (probe_holder != UINT64_MAX) exit(92);
    if ((({name}_slot *){name}_slots.data)[{metadata_index}].references != 1) exit(93);
"""
                    instrumented = text[:match.end()] + probe + text[match.end():]
                    for broken in (False, True):
                        checked = instrumented
                        if broken:
                            # A deliberate defect must be detected before retain;
                            # never execute an uncontrolled recursive destruction.
                            assert checked.count("slot->references = 1;") == 1
                            checked = checked.replace("slot->references = 1;", "/* missing hold */")
                        c_source.write_text(checked)
                        for optimization in ("-O0", "-O2"):
                            built = run(shlex.split(os.environ.get("CC", "clang")) +
                                        ["-std=c11", optimization, str(c_source), "-o", str(executable)])
                            assert built.returncode == 0, built.stderr
                            result = run([str(executable)])
                            expected = (91, b"live", b"") if broken else (0, b"livedropdone", b"")
                            assert (result.returncode, result.stdout, result.stderr) == expected, result
                    passed += 1
                    print("PASS", label, "including destruction hold and missing-hold control")
                except (AssertionError, subprocess.TimeoutExpired) as error:
                    print("FAIL", label, error)
    print(f"{passed}/4 debug-mode contracts passed")
    return 0 if passed == 4 else 1


if __name__ == "__main__":
    raise SystemExit(main())
