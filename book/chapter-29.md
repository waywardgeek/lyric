# Chapter 29 — Standard-Library Floating-Point Formatting

## Introduction

Edition 2 ships Lyric Ryu alongside the native executable. Use the native commands below; the older managed regression inventory records coverage, not a second implementation to run.

A numerical library is not finished integration when users must copy its source to print a number. Our Ryu implementation already supplies independent numerical evidence and measured performance. This chapter makes that implementation the standard library's floating-point conversion engine without adding a native formatting backend, duplicating its algorithms, or changing interpolation's evaluation order.

There are no new persistent compiler objects or ownership relationships. The existing semantic facts select existing function symbols, lowering emits ordinary calls, and the returned byte arrays use ordinary aggregate ownership. Ryu's numerical records remain value-like.

## TL;DR

- Ship the authoritative `third_party/ryu/src` sources as package `std.ryu` in the compiler's adjacent standard library.
- Keep numerical spelling in Ryu and sign/width/alignment policy in `std.format`.
- Bind separate `format_f32` and `format_f64` functions. Widening an f32 to f64 before conversion would change the requested shortest representation.
- Remove the old float-capability rejection, not the type and option checks.
- Extend the existing lowering path with presentation and precision arguments. Do not create a second interpolation pipeline.
- Preserve capture of every interpolation field before converting the first one.
- Stage independently supplied numerical candidates into disposable compiler environments, and hash every environment input consumed by staging.

## Start with the public contract

The language specification already defines floating-point formatting. Implement those rules rather than choosing a backend's defaults:

- No presentation or precision means shortest, correctly rounded text for the original binary width.
- Precision without a presentation means general (`g`) formatting.
- Explicit `f`, `e`, and `g` default to precision six. Fixed counts fractional digits, scientific counts digits after the decimal point, and general counts significant digits.
- General precision zero is rejected statically, including precision-only zero.
- Precision conversion rounds the original binary value to nearest, ties to even. Do not round a shortest decimal approximation a second time.
- Preserve negative zero. Emit canonical lowercase `inf` and `nan`; ignore a NaN's stored sign bit. An explicitly requested plus or space sign still applies to `nan`.
- Nonfinite values use spaces rather than numeric zero padding. Finite sign-aware zero padding, alignment, and width reuse the existing numeric padding rules.

For example, f32 `0.1` has shortest spelling `0.1`. Widening that exact f32 value to f64 exposes its binary approximation and can require `0.10000000149011612`. The two outputs describe different original-width contracts, not an inconsistency in Ryu.

## One authoritative library, shipped with the compiler

Keep the implementation in `third_party/ryu/src`, declared as package `std.ryu`. Place those same sources under `stdlib/ryu` beside the compiler executable and ship the retained license alongside them. A build output is a distribution copy, not a second editable implementation. Edition 1 used build and publish content mappings in `compiler/Lyric.csproj`; those mappings are historical packaging mechanics, not a required Lyric project format.

Lyric imports name source directories; package names are declared by those sources. Do not assume `import std.ryu` searches a package registry. `stdlib/float/format.ly` uses `import ryu` (relative to `stdlib`, even when discovery starts at `stdlib/float`) and uses `alias std.ryu as ryu`. Because the compiler already loads the standard library, ordinary callers need neither a directory import nor a private copy of the numerical source. A direct numerical client may use the same alias.

This distinction matters for independent tests. Loading both a bundled package and a copied candidate with the same declared name produces duplicate declarations. Changing the package spelling alone does not solve candidate selection; the test environment must select exactly one implementation.

`build.sh` uses `tools/deploy_ryu.py` to adapt the retained Edition 1 source
without editing it. Output slots become `var` parameters with unmarked calls.
Read-only table rows borrow with `let`. A byte is different: binding it saves a
scalar snapshot. Write paired digits directly into the indexed output, and in
rounding write back at the current cursor before moving it. Pin the original
writer bytes so a changed loop requires review. Ship `LICENSE-APACHE` too.

Compare the installed files byte for byte with the migrated candidate, not with
the old spellings. Copy the executable and its adjacent library elsewhere and
compile from an unrelated directory. For example, `alias std.ryu as ryu` and
`println(ryu.shortest_f32(0.1f32))` in a client should produce `0.1` and LF.
A successful compiler build alone cannot establish library lookup.

## Size fixed text from the first significant block

The first native timing campaign passed both shortest conversions and owned
scientific formatting, but owned fixed formatting took 1.1800 times the C
elapsed time. The 128-byte starting buffer sometimes grew several times.
Simply raising that default wastes space on short results and still leaves a
room check on every full block. Fix the shared `fixed_text.ly`, not the
packaging script or the benchmark.

In `fixed64_bits`, defer allocation until the first nonzero integer block.
Its digit count plus nine times the number of blocks still to write gives
the integer width. If none appears, write a single zero. Add the minus slot
when negative, the precision widened to `u64` **before** addition, and one
byte each for a possible point and rounding carry. Use `resize`, not just
`reserve`: indexed stores need initialized elements. Write the sign before
rounding, preserve ties to even, and truncate to the used length.

`write_nine` writes two four-digit groups from the right using the digit-pair
table, then the leading digit. Only call it directly for complete blocks in
that initialized range. Keep `buffer_block` for partial blocks and callers
like scientific formatting that still need to check room. At precision 1,080
the fixed allocation probe’s peak request fell from 2,048 to 1,083 bytes.
That observation is neither a timing result nor a bound on other inputs.

Sizing once brought the owned fixed ratio to 1.1048, still outside 1.10.
The last fractional block needs only the retained prefix and one more digit.
For `k` retained digits (zero through eight), divide the nine-digit block by
`10^(8-k)` using nine constant `u32` divisors. With `k = 2`, 123456789 becomes
123: keep 12 and round on 3. This replaces up to nine dependent iterations.
A discarded 5 alone does **not** establish a tie. Keep the exact test on the
original binary value, then apply nearest-even rounding as before.

## Keep library integration affordable during checking

Ship the library without making every client check it. Keep the two wrappers
in a separate installed directory, still in package `std.format`. The base
library loads only its immediate files. Arithmetic on a float does not need
its decimal spelling. The first eager native build took about 373 ms to
check an empty client; an on-demand prototype took 33 ms. Checking a client
printing an f32 went from 373 to 393 ms (five-process medians, O0 compiler,
one host). This trades a bounded retry for removing work from nonusers,
not a speed claim for the conversion algorithm.

1. Start `Compilation.float_library` at `Deferred`. Validate options before
   choosing a formatter. When `semantic_bind_format` selects either floating
   helper, request the extra library. Nested conversion reaches that same
   decision through specialization. Do not scan tokens or walk every type.
2. A direct numerical user need not print a float. In alias resolution and
   qualified package lookup, a missing exact installed `std.ryu` also requests
   it. An alias requires a valid target even when unused. No user-supplied
   package name becomes a filesystem path.
3. On semantic failure with `Requested`, suppress the provisional diagnostic,
   save the retry decision and destroy the compilation. Do not splice sources
   under live bindings. The discovery index is temporary; a fresh discovery
   keeps directory identity and library provenance consistent. Reuse the
   permanent canonical table, not the old declarations or analysis.
4. Retry once with `Included`, preserving all options. In `source_load_roots`
   discover the installed `float` directory after the base library and before
   user input. Its normal import loads the selected numerical sources. Only
   `Deferred` can become `Requested`: report real errors on this attempt.
   This is compile-time demand, not runtime reachability.

With a malformed candidate, check that empty, integer, text and float-arithmetic
clients still succeed. Scalar and nested float display, an alias and a qualified
numerical call must each diagnose the named candidate file.

Automatically loading Ryu also makes its function bodies part of ordinary checking. The retained generic-discovery boundary fixture specializes a legal chain to depth 1,024 and reuses an existing specialization at that boundary. Its 30-second limit exposed a cost that numerical formatting tests did not: with the new library, checking took about 74 seconds, compared with about 5.4 seconds for the same Debug compiler using the earlier standard library. These are diagnostic measurements, not a general compiler benchmark.

The Edition 1 lifetime phase in `compiler/Semantics/LifetimeEffects.cs` computes shared interprocedural summaries to a fixed point. A forward-only sweep can run against the direction in which facts need to travel. On this fixture, instrumentation observed 1,027 sweeps of 1,106 bodies: most rounds changed only one summary while rechecking unrelated library functions. Convergence alone consumed about 71.8 seconds.

In Edition 1, alternating complete forward and reverse sweeps let facts travel
along a chain in either direction. Because summaries only grew, a complete
unchanged sweep established convergence. Final diagnosis still used body order.

The isolated C# alternate-order experiment reduced this fixture to five sweeps and about 1.2 seconds of total checking. Preserve the unchanged retained generic grader—including its timeout—and the broader lifetime regressions as acceptance checks. Do not raise a deadline to hide avoidable work, or treat a faster diagnostic experiment as full compiler verification.

For Edition 2, audit [Chapter 27’s dependency queue](chapter-27.md#which-bodies-need-another-visit)
instead. Seed every body once. When a summary grows, follow the IR users or
implicit destruction dependencies back to the affected functions. Remove a
pending function before its walk so recursion can schedule it again. Keep the
final diagnostic pass in program order. On a long helper chain this avoids
rechecking unrelated bodies at every step, but finding dependents costs work
and a heavily shared helper can wake many callers. The C# timings above do
not measure the Lyric queue.

## Typed formatter contracts

Add two ordinary library operations in `stdlib/float/format.ly`, with the same option types and only their first argument differing:

```text
format_f32(value: f32, presentation: u8, precision: u32,
           sign: u8, width: u32, left: bool, zero: bool) -> [u8]
format_f64(value: f64, presentation: u8, precision: u32,
           sign: u8, width: u32, left: bool, zero: bool) -> [u8]
```

The presentation byte is an internal call contract, not new language syntax: ASCII `f`, `e`, and `g` request the corresponding precision conversion; zero requests shortest. The checker admits the options before lowering makes this call. The precision argument is unused by shortest conversion.

Ryu returns an owned spelling including any minus. Return that owner directly
if no new sign or padding is needed. Otherwise borrow the spelling while
building one independent result. Share the padding loop with `pad_field`.
Account for a requested plus or space in the field length only when adding a
sign. Skip an existing sign by advancing the starting index, not by allocating
a suffix. Write leading spaces, sign, numeric zeros, digits and trailing spaces
in that order. Left alignment needs trailing spaces, not leading ones.

An all-ones exponent in `f32_bits` or `f64_bits` disables zero padding.
Do not use the sign bit to add a minus: Ryu preserves negative zero but drops
a NaN’s sign. The ordinary local cleanup releases the temporary after padding.

## Admit floats without weakening validation

In `src/semantics/expressions.ly`, select the helper by the actual scalar kind
and validate all seven parameter types and the byte-array result. Use the same
binding for `to_string` and interpolation. Remove the scalar capability refusal
and the `DisplayFloat` search in `types.ly`: there is no reason to traverse a
record just to ask whether it contains a now-printable type. A record holding
`0.1f32` and `0.1f32 as f64` must show both original-width spellings.

Retain all incompatible-option checks. Integer presentations on floats, float presentations on integers, and general precision zero remain errors. The retained Chapter 23 semantic cases that previously expected capability refusal now become positive admissions; unrelated negative fixtures must not change.

## Extend the shared lowering path

The formatting path in `src/ir/lowering.ly` already loads a captured field, widens it to the selected helper's declared parameter type, appends option values, and emits an ordinary call. Preserve that structure.

For a float field, append presentation, precision, and sign. Choose presentation as follows:

1. Use the explicit presentation if supplied.
2. Otherwise use `g` if precision was supplied.
3. Otherwise use the zero tag for shortest.

Use the supplied precision or six when omitted. Continue through the shared width, alignment, and zero-padding argument construction. Nonfloat fields keep their existing radix/uppercase/sign argument shape.

Do not eagerly convert f32 into a universal f64 argument. The selected f32 helper's first parameter is the mechanism that preserves original width through the existing widening operation.

Neither this branch nor the library wrapper should reevaluate a field expression. Interpolation first captures all fields once, left to right, and only then performs conversion. Test this with observable mutations and later fields reading the final state. Output comparisons must occur outside Lyric assertions so they remain meaningful in unsafe execution.

## Independent candidates need independent environments

`third_party/ryu/graders/candidate_environment.py` provides setup, not numerical grading. The original C# adapter copied neighboring managed runtime files and the adjacent standard library into a temporary environment, replaced that copy's bundled `ryu` with the supplied candidate, and returned the staged DLL path. The staged `graders/ch27/native_environment.py` adapter instead copies the chosen executable and adjacent library, excluding the bundled package from copying and hashing. Preserve exactly one selected candidate and leave the original installation unchanged.

Every oracle, vector test, allocation check, and benchmark must actually invoke the staged compiler. Merely creating the staged tree while still executing the original compiler silently tests the wrong library. Generated clients use `alias std.ryu as ryu`, not an import of a second candidate directory.

Keep candidate source hashes separate from compiler-environment hashes. The environment fingerprint covers the compiler runtime assets and the standard library except bundled `ryu`, which staging replaces. Numerical campaigns compare both fingerprints before and after execution. The performance gate requires a numerical receipt for the same candidate, grader tree, compiler executable and required runtime assets, and staged environment. Old receipts without that environment identity remain historical evidence, not current acceptance.

Prove selection directly: a supplied candidate containing a deliberately malformed uniquely named source file must produce a diagnostic naming that file. A generic nonzero exit could instead be a broken launcher and is not sufficient. Also test that a non-Ryu standard-library change alters the fingerprint, while a change to the replaced bundled package does not.

## Exercises and verification

From `edition-2`, set `O0` and `O2` to absolute paths of the two native
executables. Stage once before either numerical campaign. This also migrates
the borrowed input rows in the precision and timing clients; changing a client
later would invalidate the grader fingerprint. `/usr/bin/env` launches the
native executable in drivers that still call their launcher `--dotnet`.

```bash
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
evidence=$(mktemp -d)
python3 graders/ch27/stage_ryu.py "$evidence/port"
g="$evidence/port/graders"
for mode in O0 O2; do
    compiler=${!mode}
    args=(--dotnet /usr/bin/env --compiler "$compiler" --candidate "$evidence/port/src")
    python3 "$g/environment.py" "${args[@]}"
    python3 graders/ch22/semantics.py "$compiler"
    for layout in '--aos' '--soa' '--aos --debug' '--soa --debug'; do
        python3 graders/ch22/formatting.py $layout "$compiler"
        python3 graders/ch22/formatting.py --unsafe $layout "$compiler"
    done
    python3 "$g/run_all.py" "${args[@]}" --receipts "$evidence/$mode"
done
# Only after all correctness work is idle, with UPSTREAM from Ryu Chapter 6:
python3 "$g/performance.py" "${args[@]}" --upstream "${UPSTREAM:?}" \
    --numerical-receipts "$evidence/O2" --results "$evidence/performance"
```

The retained runner takes the compiler command positionally. Do not substitute the named options used by the Ryu graders. Passing means exit zero with all exact stdout and specified failure checks satisfied, not merely successful compilation.

Required final coverage includes semantic admission/rejection, all four layout combinations in safe and valid unsafe execution, full Debug/Release Ryu campaigns, the retained compiler regressions, and the public four-workload performance gate. Ryu Chapter 6 documents the latter campaigns and their evidence contracts. Execute timing only after correctness work is idle. No reviewer, student reconstruction, or human walkthrough is implied by a passing automated campaign.

### Broader regression commands

The original cumulative recipe used `DOTNET` set to the installed SDK and the
repository root as the working directory:

```sh
DOTNET_GENERATE_ASPNET_CERTIFICATE=false make test DOTNET="$DOTNET"
```

Run the published matrix in `graders/ch25/README.md` with this repository as
`CANDIDATE` and the same SDK. The built assembly is `Lyric.dll` (capital L); use
that spelling on case-sensitive filesystems. Then run the retained suites into
a fresh evidence directory:

```sh
set -eu
: "${DOTNET:?Set DOTNET to the installed .NET 10 executable}"
REGRESSION_RESULTS=$(mktemp -d)
for suite in focused later layouts model-syntax; do
    python3 graders/fixit-copy/regressions.py \
        --candidate "$PWD" --dotnet "$DOTNET" \
        --suite "$suite" --output "$REGRESSION_RESULTS/$suite"
done
printf 'Retained regression receipts: %s\n' "$REGRESSION_RESULTS"
```

The four suites currently contain 23, 114, 112, and 39 commands respectively.
Require zero exits, complete passing receipts, and unchanged inputs. Retain the
printed results directory until its logs are reviewed; remove only that disposable
directory when the evidence is no longer needed. Ryu Chapter 6 provides the full
numerical and performance commands: 53 checks per compiler configuration, then
the four-workload Release unsafe/O3 gate. A numerical receipt must match the
candidate, graders, compiler, and standard-library environment used for timing.

## Take it for a Spin

Use the absolute native executable path. No network or credentials are needed.

```sh
set -eu
: "${COMPILER:?Set COMPILER to the native executable}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.ly" <<'LYRIC'
package main
func main() {
    println(to_string(0.1f32));
    println(f"{1.25:.1f}");
    println(f"{1250.0:.2e}");
    println(f"{-0.0:08.1f}");
}
LYRIC
"$COMPILER" "$work/main.ly" -o "$work/demo"
"$work/demo" > "$work/actual" 2> "$work/stderr"
printf '0.1\n1.2\n1.25e+03\n-00000.0\n' > "$work/expected"
cmp "$work/expected" "$work/actual"
test ! -s "$work/stderr"
cat "$work/actual"
```

The lines demonstrate original-width shortest conversion, ties-to-even rounding, scientific precision, and negative-zero padding. This small demonstration does not establish full numerical correctness or performance; those have separate independent checks. Human use and acceptance remain separate from our execution of these commands.
