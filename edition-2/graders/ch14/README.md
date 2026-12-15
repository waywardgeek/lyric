# Chapter 14 — single-threaded safety

Run from `edition-2` with Python 3.10+, a C11 compiler (`CC` to override)
and the native compiler built as in Chapter 13. No downloads or network
services are needed. These are black-box checks. With Bash, run:

```sh
set -euo pipefail
for compiler in build/O0/lyric build/O2/lyric; do
    python3 graders/ch14/aggregate_participants.py "$compiler"
    python3 graders/ch14/aggregate_participants.py --soa "$compiler"
    python3 graders/ch14/aggregate_participants.py --runtime-debug "$compiler"
    python3 graders/ch14/aggregate_participants.py --soa --runtime-debug "$compiler"
    for suite in safety_calls safety_initialization safety_access safety_boundaries handles debug_mode allocation; do
        python3 "graders/ch14/$suite.py" "$compiler"
    done
    python3 graders/ch13/debug_identity.py "$compiler"
done
```

Compiler optimization, generated C optimization, runtime debug instrumentation
and class layout are independent. `--runtime-debug` requests compiler `--debug`.

## Owning containers

All 19 executions and two compile-only refusals are retained per mode.
Each execution must emit C successfully with empty stderr, compile at
both O0/O2, and exit 0 with exact expected stdout bytes and empty stderr. Each negative
must exit 1 with empty stdout and its intended LYC304 type or LYC306 unsupported-field diagnostic, not crash or
time out. The shared public `graders/ch10/tuples.py` harness defines comparisons;
there is no output normalization. Temporary artifacts are removed by the harness.

Ordinary arrays/tuples retain their counted elements, including copies from borrowed
relationship observations. The tests cover inferred/annotated/nested literals,
array push, element replacement, mixed sources, independent copies, helper
arguments/results, and application containers. A separate negative retains the older exclusion of
direct class-handle-array fields such as `held:[C]`; this is not a recursive
ban on tuple-nested counted arrays, which remain subject to other admission and
lifetime checks.
Finalization timing distinguishes retained container contents from structural links.
These output tests do not directly measure every intermediate reference count.

This runner shares Chapter 13’s owning cases, including concrete `Node`
destinations as well as participant views. Run it in place of the earlier
aggregate invocation. Do not use Chapter 30’s `--managed-buffers` here:
that later endpoint admits the declaration and checks replacement instead.

No complete safety, representation-migration, independent-review, student or human
acceptance claim follows from these focused cases.

## Ordered cross-call safety audit

The 18 cases test direct and forwarded owner destruction, nested-array
replacement through overlapping arguments, nested aggregate aliases, finalizer
cleanup, generic specialization, loop back edges with fresh-acquisition controls,
and direct/mutual recursion with safe descent versus unsafe unwinding.
Each unsafe ordering requires exit 1,
empty stdout and `LYC326: Borrowed storage may have been invalidated.` in stderr.
The corresponding use-before-mutation control requires exit 0 and empty streams.
Programs are checked, never executed. All cases are retained and included in the
cumulative suite. These tests supplement, not replace, the required source
audit in Chapter 14 and earlier retained lifetime checks.

## Initialization and cleanup admission audit

Nine retained compile-only cases challenge labeled contributed-field initialization
at branches, explicit returns, field reads and partial-receiver escape, plus a
nested counted-container finalizer cycle and two unsupported mandatory-parent
construction refusals. Positives require exit 0 and empty streams;
negatives require exit 1, empty stdout and the specified full LYC308, LYC328 or LYC334 message.
The public runner in `safety_calls.py` implements this comparison. Its rejection
contract requires exactly one diagnostic line: the exact quoted input path,
positive line and column, `error`, the exact code and message, and a nonnegative
byte offset, ending in LF. Additional diagnostics or trailing output fail. These cases never
execute invalid programs. Earlier Chapter 9 ordinary-field checks remain required.

## Initialized-length runtime access audit

The regrowth control requires exit 0 and exact stdout `ok`. Three safe-mode failure
cases attempt a read in reserved-empty storage, a read in a truncated tail, and a
write past initialized length despite spare capacity. They require exit 1, empty
stdout, the exact located `LYR006: array index out of bounds` diagnostic and main
frame, using the public tuple harness's positive source-coordinate contract.
Each runs at C O0/O2. Invalid cases are never executed in unsafe mode. The retained
Chapter 12 nullable runner and Chapter 13 relationship runtime suites remain required.

## Supported-call admission audit

Three retained compile-only cases require a successful
known direct body, an exact LYC306 FunctionType refusal for function-valued
parameters, and an exact LYC342 refusal for a missing body. Chapter 18 recognizes
separate declarations, replacing Chapter 14’s LYC306 Function refusal without
allowing a call whose effects cannot be checked. Exit/stream
checks use `safety_calls.py`. No opaque-call or callback safety support is claimed.

## Required cumulative audit checkpoint

Run all earlier retained checks in both native configurations, including
Chapter 13’s migration, relationship, participant IR and identity checks.
Use the Chapter 14 aggregate, debug-mode and allocation runners in place of
their predecessors. Keep comparison self-checks and PEG fixtures. Check each
exit and diagnostic; a partial run cannot establish cumulative success.
The [source audit](../../book/chapter-14.md#required-safety-audit) and
walkthrough are separate requirements.

## Production handle representation and preserved debug contracts

`handles.py` checks both
production layouts: actual typed AoS pointers with in-record metadata, and u32 SoA
handles with separate next-free/count arrays. Valid C executions at O0/O2 require
exit 0, exact stdout and empty stderr. A generated-C allocator probe verifies
nonnull initial allocation and slot reuse through the real emitted helpers.
For SoA it sets the private high-water counter beyond the u32 range, verifies a
free slot is still reusable, keeps that slot occupied, then requests fresh storage.
That request must exit 1 with stdout `X` and exactly
`probe:1:1: runtime error LYR007: class allocation size overflow\n` on stderr.
No billion-element allocation or invalid stale access is attempted. These two
layout contracts do not measure performance or prove every representable index
can physically be allocated.

`debug_mode.py` is the Chapter 14 successor to the Chapter 13 file. It preserves
all four layout/mode combinations, observing-versus-escaping receiver IR checks,
normal execution, destruction count/empty-holder checks, and the deliberately
removed destruction-hold control at O0/O2. Only metadata addressing in the injected
probe changes. The Chapter 13 runner defaults to its original record layout. The unchanged
64-case debug-identity suite remains required; debug identities need not have the
production representation. Debug instrumentation is not production safety proof.

## Layout-specific allocation growth

The allocation runner exercises Chapter 9’s one-versus-257
reuse workload and 257 simultaneously live ordinary objects, both layouts at O0/O2.
Reuse must make the same positive number of allocation calls. Growth must make
nine calls for AoS (four directory allocations and five chunks; metadata embedded)
and eighteen for SoA (next-free and field arrays each grow through capacities
2,4,...,512 because slot zero is reserved). Exact exit 0, empty stdout and measured
count on stderr are required. Counts test the growth strategy,
not elapsed time, peak memory, or leak freedom.
