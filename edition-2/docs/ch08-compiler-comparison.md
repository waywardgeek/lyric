# Chapter 8: checking and emitting the same programs

Edition 2 469c0a7, OPT=2 (development bootstrap with --fast, **not**
used on benchmark inputs), against original 91de0ec Release on .NET 10.
Only the original skips lifetime analysis on the measured sources. Neither
uses unsafe. Commands from `build/ch08-ir/perf01`, for each N and mode:

```sh
./lyric --MODE series/N.ly
dotnet ../fast01/bin/Lyric.dll --MODE --fast series/N.ly
```

Fresh processes on one host, elapsed milliseconds around subprocess.call,
stdout and stderr to separate new regular files opened before timing.
One excluded pair per cell, then five pairs alternating first compiler
(C# first in measured pair one). No compiler build, native compilation or
execution in timings. Each excluded emission compiled with cc -x c -O0
and -lm, ran the assertions and printed exactly `ok` plus newline. All 84
stages exited zero with empty stderr. Checks produced no stdout. Exact
commands, outputs and statuses retained locally under series (raw.jsonl).

## Reproduce the input

Use this LF template. Split immediately after the opening brace of main.
Repeat the functions before main N times, then one main with the two
assertion lines repeated N times in the same order. Append decimal i to
scalar, append and arrays in definitions and calls (i = 0 through N-1).
Each assertion pair starts and ends with LF; add LF before the single
indented println even at N=0. The helper uses the selected slot before
invalidating it. The copy must be independent; all groups execute.

```lyric
func scalar(n: i32) -> i32 {
    var x = 0
    var i = 0
    while i < n {
        if i < 3 { x += i } else { x -= 1 }
        i += 1
    }
    return x
}
func append(a: ref [i32], first: ref i32) {
    first += 1
    a.push(7)
}
func arrays(n: i32) -> i32 {
    var a = [n, 1]
    append(ref a, ref a[0])
    var b = copy a
    b.push(a[1])
    return b[0] + b[3]
}
func main() {
    assert(scalar(4) == 2)
    assert(arrays(4) == 6)
    println("ok")
}
```

## Samples (ms, run order; spread shown by the full samples)

```
mode N bytes   compiler   samples                                     median
check    0     34 ly     2.792     2.121     2.824     2.171     2.577     2.577
check    0     34 cs   432.651   427.655   432.429   428.975   431.723   431.723
C# / Lyric 167.50x
check  256 112014 ly    21.178    20.131    21.871    21.231    20.781    21.178
check  256 112014 cs   668.723   674.846   684.875   671.365   676.296   674.846
C# / Lyric 31.87x
check  512 224654 ly    40.753    40.817    40.871    41.075    41.787    40.871
check  512 224654 cs  1171.284  1157.442  1184.994  1164.759  1162.356  1164.759
C# / Lyric 28.50x
emit-c   0     34 ly     3.205     2.247     2.776     2.402     2.661     2.661
emit-c   0     34 cs   566.526   556.601   554.435   552.593   552.651   554.435
C# / Lyric 208.38x
emit-c 256 112014 ly    34.257    35.735    34.459    35.615    35.410    35.410
emit-c 256 112014 cs  1257.151  1241.911  1334.655  1240.051  1263.233  1257.151
C# / Lyric 35.50x
emit-c 512 224654 ly    67.866    72.382    68.638    69.892    68.188    68.638
emit-c 512 224654 cs  2616.776  2979.901  2971.578  2973.411  3071.497  2973.411
C# / Lyric 43.32x
```

Don't extrapolate the tiny program: startup, JIT and automatic library
work differ. Even at 512 groups the first C outputs were 5,771,806 bytes
(original) and 2,592,713 (Edition 2). Adding the second 256 groups cost
about 490 vs 20 ms checking and 1,716 vs 33 ms emitting by differences
of medians. This is a substantial advantage beyond fixed overhead on
this mix, not a general language ratio or an isolated phase profile.
No peak memory, checked-bootstrap build or chapter acceptance claim here.

## Many branches in a single function

Separate development probe, not another C# comparison. In `main`, initialize
`var x = 0`, then repeat `if x == 1 { x += 1 }` on separate lines. In the
second variant add `var a = [1]` and `let r = ref a[0]` before the sequence
and `assert(r == 1)` after it. Three fresh `--check` processes per cell;
median wall milliseconds, optimized Edition 2 development builds, lifetime
checks on. Before: frozen compiler above. After: capture list change only.

| Branches | Scalar before | Scalar after | Borrow before | Borrow after |
| ---: | ---: | ---: | ---: | ---: |
| 128 | 5.59 | 2.73 | 5.62 | 2.79 |
| 256 | 15.04 | 3.60 | 14.99 | 3.84 |
| 512 | 63.35 | 5.42 | 63.45 | 5.95 |

The earlier workload scaled the number of functions, hiding repeated arena
scans *within* each function. These timings don't bound the case where both
branches and captures grow. They don't measure the resident cost of links.
Local receipts: `build/ch08-ir/branch01`. The first semantic harness invocation
forwarded the chapter selector to the compiler; putting it first in the grader
arguments corrected that run without rebuilding or changing public tests.

## Handwritten model review

At `fa18d8a`, `src/common/ir.ly` and `src/ir/model.ly` total 261 physical
lines. At `1aa497c`, `compiler/Common/IR.cs` and `compiler/IR/Model.cs` total
812. These counts include comments and declarations, not generated relationship
implementations. They measure the source a student maintains, not runtime space.

Both models preserve operand positions. In `add a, a` the consumer owns two
occurrences. Removing the producer leaves two unresolved inputs; removing the
consumer destroys both occurrences and unlinks both uses. The Lyric `owns` and
`refs` declarations put these two policies side by side. Keep explicit preflight
for edits: generated teardown cannot decide whether a proposed edge is legal.

C# `RemoveUse` and `RemoveOperand` locate a known occurrence with `IndexOf`
before `RemoveAt`. Even teardown from the last slot searches from the front:
removing n uses that way can require n + (n−1) + … + 1 comparisons. The two
Lyric doubly linked relationships unlink a known occurrence directly. Detaching
n uses still takes n unlinks. The tradeoff is resident links per occurrence and
no constant-time arbitrary indexing. Ordered passes should follow siblings,
not repeatedly request the nth item. This is a source-level cost comparison,
not a measured allocation saving or an attribution of the timing results above.

## Lowering and execution review

The same revisions give 695 lines in `src/ir/lowering.ly` versus 903 in
`compiler/IR/Lowering.cs` (physical lines, not a complete accounting of shared
helpers). Both defer work explicitly. Lyric uses a symbol’s unique storage
user rather than a storage dictionary. Its owner stack records acquisition
order across open regions. `ReturnValue` secures the result, then `ir_cleanup`
reads the suffix backwards without popping it: a runtime exit is not the end
of the compiler’s work on a sibling arm. `Restore` shortens the stack when the
compiler leaves that scope. This replaces region-owner lookup, not the need to
emit cleanup on each exit. A false test releases condition owners; the true
edge keeps them through the body. A break before an allocation must not release it.

`execution.ly` is longer than `ExecutionValidation.cs` (232 versus 175 lines).
C# copies availability and pending sets and takes explicit unions of obligations.
That states the rule more directly. Lyric instead restores an ordered prefix of
definitions and logs cross-region consumption. Keep this design for the common
case of many available definitions and few transfers: a branch need not copy
all earlier definitions. The cost is subtler joins and a search up the open
frames for a nonlocal consumer. Deep nesting with many such consumers is not
constant work per consumer. Chapter 8 §6 gives the two-move proof and the
separate loop check; the optimization depends on unique consuming uses.

### Structure and inspection

`Validation.cs` builds arena and visited sets and a pending stack. In
`validation.ly` we already know each node’s function, and the execution
relationship gives each child at most one parent. Starting at a parentless
body, two paths cannot converge and a cycle cannot be entered. Follow first
child, next sibling and parent; reject foreign nodes and compare the total
with the arena count. That catches even a disconnected cycle. This proof
would fail for a shared subtree. It does **not** apply to operands: check
both directions of each occurrence, including both inputs of `add a,a`.
Checking enclosing loop targets also costs the ancestor distance per transfer.

`inspection.ly` is longer than `Inspection.cs` (249 versus 131 lines).
C# uses `Utf8JsonWriter`, enum names and an operator string. Lyric writes
JSON directly; lines 93–164 spell out kinds, roles, results and operators.
Keep the explicit wire vocabulary rather than letting an internal rename
change a document. C# is easier to read for punctuation and escaping; the
Lyric writer relies on shared quoting for text and numeric arrays for raw
bytes. It fills the caller’s buffer without the C# stream-to-array-to-string
conversion. Both buffer the document.

C# builds a symbol dictionary per document and a node dictionary per function.
Lyric assigns one-based labels in first-mention and arena order respectively;
zero means unassigned. Forward calls can label a later declaration. This
trades temporary dictionaries for resident fields and two arena walks to
assign and clear them. Inspection and C generation share the fields, so they
must not overlap. Inspection checks before labeling; C generation saves its
result, clears labels even on error and discards partial output. Neither
writer uses a printed number to resolve an operand.

### Storage effects

Compare `compiler/Semantics/Check.cs` at `1aa497c` (especially the invalidation
causes and call substitution) with `ir/effects.ly` and `semantics/lifetimes.ly`.
C# keeps the cause because two different parameters may overlap at the caller.
Lyric first discovers mutations, then walks the same ordered IR once per cause
on each scheduled visit. One invalid bit per capture suffices **during that
walk**. A later foreign use adds a directional requirement to that cause.
After convergence, one local walk checks actual overlap before applying effects.
This avoids another execution graph but revisits the body for distinct effects;
branch transitions still visit all candidate captures, including stale ones.
The historical checker also handles classes; this comparison covers arrays only.

Use both owners of a mutation fact. `lifetime_effect` now searches only the
known root’s list, comparing function and depth. Enumerate the function’s list
when applying its effects. No new field, no change to insertion or scheduling.
The optimized development build and semantic, array and two inspection suites
passed (`root01`); this is a search-cost argument, not a new timing result.

A separate cost remains: C# builds a dictionary of actual paths at a call.
`ir_actual` walks validated formals and argument occurrences together from the
start for each substitution. No allocation, but mapping every parameter once
this way costs quadratic time in arity, before any repeated requirements.
The many-small-functions benchmark does not measure wide calls.

### From structured IR to C

Compare `compiler/Emission/Compilation.cs` at `1aa497c`, especially lines
390–458 and 510–588, with `emission/program.ly` and `emission/arrays.ly`.
Both declare storage before executing assignments. C# records label and value
spellings in two dictionaries, scans the parameter list for each Local or
Borrow, and records parameter nodes in a set. Lyric uses the validated symbol
kind to skip parameter declarations and follows each formal’s unique storage
link for the signature. The definition supplies the label; the operation tells
us whether the C name denotes the slot or a pointer. Keep the pointee qualifier
on read-only scalar aliases as well as parameters.

C# schedules actions in reverse order and gives each region an end label.
Lyric uses first child, next sibling and parent for the return path. Both
skip an unreachable suffix after Yield. Instead of assigning a loop test
variable and jumping to the condition’s end, Lyric branches directly to body
or exit. Both use the transfer’s actual target for break and continue.

C# emits a store and length increment per literal byte. Lyric pools exact
byte spellings and emits a copy into fresh storage, publishing length after
the copy. The C terminator is excluded. Repeated literals share immutable
input, never the descriptor or mutable contents. Pooling still costs a lookup
and spelling extraction for declarations; quoting and formatting are not free.

Once ownership and control flow belonged to IR, the last field of EmissionState
was just the output buffer. At `53d330d` the driver owns one document and lends
it directly to the selected writer. `document01` exercised both paths with the
optimized development compiler, including native C execution and discarded
results. This simplifies the interface; it is not a measured speedup.

## Publication requires the right analysis

At `1aa497c`, `compiler/Driver/Program.cs` passes the executable requirement
into `Check` before `LowerIr` and `EmitC`. In `src/main.ly` the same choice
is made by `semantic_check(analysis, !library_mode)`. Inspection can omit
`main`; C emission cannot. The latter requires an attached IR from a successful
**executable** analysis, with declarations and source still intact. In
particular, `emission_program` rechecks an edited graph, not the entry signature.
Do not send it a library analysis: `emission_translation_unit` assumes the
entry exists. The driver calls `emission_checked` without an intervening edit,
avoiding a second validation and lifetime walk.

A failed result with no numbered source diagnostic is still a failure. The
driver reports an internal error instead of treating code zero as permission
to write. Missing operation origins at required runtime sites can fail even
after declarations have been buffered. Save the result, clear labels and
discard the partial document before propagating the failure. This costs the
space for a complete output document but keeps an incomplete translation
unit off stdout; it does not guarantee atomic delivery by the operating system.
