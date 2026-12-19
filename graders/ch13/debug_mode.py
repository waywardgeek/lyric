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
    # The immutable local protects this receiver. No second owner or release.
    snapshot, = (n for n in nodes if n["kind"] == "Load" and n["operands"] == [box["id"]])
    assert not any(n["kind"] == "Ref" and n["operands"] == [box["id"]] for n in nodes)
    assert not any(n["kind"] == "Unref" and n["operands"] == [snapshot["id"]] for n in nodes)
    assert call["operands"] == [snapshot["id"]]
    release, = (n for n in nodes if n["kind"] == "Unref" and n["operands"] == [box["id"]])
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


def main(*, columns=False):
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
        for soa in (False, True):
            for debug in (False, True):
                options = ["--soa" if soa else "--aos"] + (["--debug"] if debug else [])
                label = ("soa" if soa else "aos") + ("-debug" if debug else "-default")
                try:
                    emitted = run(compiler + ["--emit-c", *options, str(source)])
                    assert emitted.returncode == 0 and not emitted.stderr, emitted.stderr
                    text = emitted.stdout.decode()
                    state = ("unsigned char state;", "state = 2;")
                    if soa and columns:
                        state = ("_states;", "_states.data)[position] = 2;")
                    for marker in (*state, "invalid object retain",
                                   "invalid object release", "invalid object destruction",
                                   "empty object reference count", "unbalanced destruction references",
                                   "_identities;", "invalid object reclamation", "_resolve(uint64_t handle"):
                        assert (marker in text) == debug, (label, marker)
                    # Null unwrap remains a required checked operation in either mode.
                    null = run(compiler + ["--emit-c", *options, str(null_source)])
                    assert null.returncode == 0 and not null.stderr, null.stderr
                    assert b'ly_fail("LYR013",' in null.stdout and b"null handle unwrap" in null.stdout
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
                    # Library classes can also have destruction bodies. Select
                    # the type allocated by the fixture, not by declaration order.
                    sites = re.findall(r'= (ly_c\d+)_new\(.*case\.ly', text)
                    assert len(sites) == 1, sites
                    pattern = rf"static ly_unit f\d+\(({sites[0]}) (t\d+), ly_site site\) \{{"
                    matches = list(re.finditer(pattern, text))
                    assert len(matches) == 1, "expected one Box destruction body"
                    match = matches[0]
                    name, handle = match.groups()
                    position = (f'{name}_resolve({handle}, site, "probe")' if debug else handle)
                    if soa and columns:
                        count = f'((uint64_t *){name}_references.data)[{position}]'
                    elif soa:
                        count = f'(({name}_meta *){name}_slots.data)[{position}].refs'
                    elif debug:
                        count = f'{name}_at({position})->refs'
                    else:
                        count = f'{handle}->refs'
                    probe = f"""
    if ({count} != 1) exit(91);
    {name} probe_holder = {name}_retain({handle}, site);
    {name}_release(&probe_holder, site);
    if (probe_holder != 0) exit(92);
    if ({count} != 1) exit(93);
"""
                    instrumented = text[:match.end()] + probe + text[match.end():]
                    for broken in (False, True):
                        checked = instrumented
                        if broken:
                            # A deliberate defect must be detected before retain;
                            # never execute an uncontrolled recursive destruction.
                            start = checked.index(f'static void {name}_release({name} *holder, ly_site site) {{')
                            end = checked.index('\n}', start)
                            release, removed = re.subn(
                                r'(?m)^(    if \(--(.+)\) return;)\n    \2 = 1;$',
                                r'\1', checked[start:end])
                            assert removed == 1
                            checked = checked[:start] + release + checked[end:]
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
