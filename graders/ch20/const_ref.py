#!/usr/bin/env python3
"""Retained read-only reference semantics and native execution checks.

Usage: python3 graders/ch20/const_ref.py COMPILER [ARG ...]
Positive checks require exit zero and empty stdout/stderr, without normalization.
Native cases require exit zero, exact marker stdout and empty stderr in four layouts.
"""
import pathlib
import subprocess
import sys
import tempfile


# Keep the generic and split contracts ordinary. Only the final foreign
# call uses a marker; both spellings borrow with the formal's permission.
POSITIVE = []
for marker, suffix in [("const ref", ""), ("ref", "-plain-ref")]:
    for name, source in [
        ("generic-const", "func inspect<T>(const item:T)->T { return item }\nfunc f()->u8 { let n:u8 = 7; return inspect(n) }"),
        ("split-const", "func inspect(const item:u8)->u8\nfunc inspect(const item:u8)->u8 { return item }\nfunc f()->u8 { let n:u8 = 7; return inspect(n) }"),
        ("immutable-array", "func f(const storage:[u8])->u8 { let bytes = storage; return first(bytes) }"),
        ("const-forwarding", "func relay(const bytes:[u8])->u8 { let view = bytes; return first(view) }"),
        ("writable-to-const", "func relay(var bytes:[u8])->u8 { return first(bytes) }"),
    ]:
        prefix = ('extern "C" func read_byte(input:const ref [u8])->u8\n'
                  f'ffi func first(const bytes:[u8])->u8 {{ return read_byte({marker} bytes) }}\n')
        POSITIVE.append((name + suffix, prefix + source))
POSITIVE.append(("immutable-field", """
struct Input { bytes:[u8] }
func first(const bytes:[u8])->u8 { return bytes[0] }
func f(const storage:Input)->u8 {
    let input = storage;
    return first(input.bytes);
}
"""))

# A scalar const argument is now a snapshot, not a lease. Select the
# actual byte backing before evaluating the argument which grows it.
def growth(marker):
    return ('extern "C" func use(item:const ref [u8], ignored:u8)->u8\n'
            'func grow(var bytes:[u8])->u8 { bytes.resize(9); return 0 }\n'
            'ffi func f()->u8 { var bytes:[u8] = [7]; return use(' + marker + ' bytes, grow(bytes)) }')


WRITE = 'extern "C" func sink(bytes:ref [u8])\n'
NEGATIVE = {
    # Chapter 10 rejects the field alone with LYC343. It also disqualifies
    # the entire record from use as a native value, before checking bodies.
    "const-field-deferred": ('struct View { item:const ref u8 }\nextern "C" func send(view:View)', "LYC306"),
    "generic-split-mode": ("func inspect<T>(const item:T)->T\nfunc inspect<T>(item:T)->T { return item }", "LYC342"),
    "later-growth": (growth("const ref"), "LYC326"),
    "plain-ref-later-growth": (growth("ref"), "LYC326"),
    "immutable-to-writable": (WRITE + "ffi func f(const storage:[u8]) { let bytes = storage; sink(ref bytes) }", "LYC308"),
    "element-write": ("func f(const bytes:[u8]) { bytes[0] = 7 }", "LYC308"),
    "resize": ("func f(const bytes:[u8]) { bytes.resize(2) }", "LYC308"),
    "derived-writable-alias": (WRITE + "ffi func f(const rows:[[u8]]) { sink(ref rows[0]) }", "LYC308"),
    "forward-const-as-writable": (WRITE + "ffi func f(const bytes:[u8]) { sink(const ref bytes) }", "LYC325"),
    "reacquire-writable": (WRITE + "ffi func f(const bytes:[u8]) { sink(ref bytes) }", "LYC308"),
    "annotated-escalation": (WRITE + "ffi func f(const bytes:[u8]) { let alias:[u8] = bytes; sink(const ref alias) }", "LYC325"),
    "alias-write": ("func f(const bytes:[u8]) { let alias = bytes; alias[0] = 9 }", "LYC308"),
}


# Const references observe original storage; explicit copies remain snapshots.
NATIVE = """
#include "lyric_native.h"
int32_t const_alias(const uint8_t *view, uint64_t view_count,
                    uint8_t *writable, uint64_t writable_count) {
    if (view_count != 1 || writable_count != 1) { return 0; }
    writable[0] = 73;
    return view[0] == 73;
}
"""

EXECUTION = """
extern "C" func const_alias(view:const ref [u8], writable:ref [u8])->i32
ffi func native_view(const view: [u8], var writable: [u8])->i32 {
    return const_alias(ref view, ref writable);
}
func inspect<T>(const item: T)->T { return item; }
func observe(const view: [u8], var writable: [u8])->u8 {
    writable[0] = 91;
    let alias = view;
    return alias[0];
}
func snapshot(value:[u8], var writable: [u8])->u8 {
    writable[0] = 42;
    return value[0];
}
func main() {
    var bytes:[u8] = [65];
    if observe(bytes, bytes) != 91 { println("bad borrow"); }
    if snapshot(copy bytes, bytes) != 91 { println("bad snapshot"); }
    if bytes[0] != 42 { println("bad write"); }
    if inspect(bytes[0]) != 42 { println("bad generic"); }
    if native_view(bytes, bytes) != 1 { println("bad native borrow"); }
    println("const references");
}
"""


def main():
    compiler = sys.argv[1:]
    if not compiler:
        raise SystemExit("usage: const_ref.py COMPILER [ARG ...]")
    with tempfile.TemporaryDirectory(prefix="lyric-const-ref-") as directory:
        for name, source in POSITIVE:
            path = pathlib.Path(directory) / (name + ".ly")
            path.write_text(source, encoding="utf-8")
            result = subprocess.run(
                [*compiler, "--check-library", str(path)],
                capture_output=True, text=True, timeout=30,
            )
            if result.returncode != 0 or result.stdout or result.stderr:
                raise AssertionError(
                    f"{name}: expected exit zero and empty streams\n"
                    f"exit={result.returncode}\nstdout={result.stdout}\nstderr={result.stderr}"
                )
            print("PASS " + name)
        for name, (text, diagnostic) in NEGATIVE.items():
            source = pathlib.Path(directory) / (name + ".ly")
            source.write_text(text + "\n", encoding="utf-8")
            result = subprocess.run(
                [*compiler, "--check-library", str(source)],
                capture_output=True, text=True, timeout=30)
            expected = ("error " + diagnostic + ":")
            if result.returncode != 1 or result.stdout or expected not in result.stderr:
                raise AssertionError(
                    f"{name}: expected exit 1 and {diagnostic}\n"
                    f"exit={result.returncode}\nstdout={result.stdout!r}\nstderr={result.stderr!r}")
            print("PASS " + name)
        source = pathlib.Path(directory) / "execution.ly"
        source.write_text(EXECUTION, encoding="utf-8")
        adapter = pathlib.Path(directory) / "native.c"
        adapter.write_text(NATIVE, encoding="utf-8")
        for index, flags in enumerate([["--aos"], ["--soa"], ["--aos", "--debug"], ["--soa", "--debug"]]):
            executable = pathlib.Path(directory) / ("execution-" + str(index))
            build = subprocess.run(
                [*compiler, str(source), *flags, "--c-source", str(adapter), "-o", str(executable)],
                capture_output=True, text=True, timeout=60)
            if build.returncode != 0 or build.stdout or build.stderr:
                raise AssertionError(f"native build {flags}: {build}")
            run = subprocess.run([str(executable)], capture_output=True, timeout=30)
            if run.returncode != 0 or run.stdout != b"const references\n" or run.stderr:
                raise AssertionError(f"native execution {flags}: {run}")
            print("PASS native " + str(flags))


if __name__ == "__main__":
    main()
