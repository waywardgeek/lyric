# Chapter 9 implementation review

## Compiler performance at 3351a35

Compare the production path in the O2 development build (fast bootstrap,
**no bypass in the candidate**) with the original Release C# compiler
at 91de0ec using `--fast` to skip lifetime analysis. Neither uses `--unsafe`.
These are fresh CLI processes on Darwin 27 arm64, .NET SDK 10.0.403.
Measure wall time through exit with separate output files, not generated
program speed. For each size and operation, discard one pair, then take the
median of five pairs alternating which compiler goes first.

| Classes | Source bytes | Edition 2 check ms | C# check ms | Edition 2 emit C ms | C# emit C ms |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 34 | 2.46 | 432.84 | 2.72 | 548.35 |
| 128 | 62,734 | 12.56 | 526.74 | 25.08 | 892.84 |
| 256 | 126,094 | 24.72 | 628.55 | 48.67 | 1,523.18 |

Each group defines its own counted class, constructor, method, final hook
and exercise function. Store 7 in an array field. Put the object in an
array and copy that array. Add 5 through the copy and check 12 through the
original. Resize the original to zero and check 12 through the survivor.
The hook checks 12 and prints a dot. Main calls every exercise, then prints
`ok` and a newline. For each compiler and size, compile the first emission
with Apple Clang 21 at O0 and require exactly one dot per group followed by
`ok` and LF. Native work is outside the timing. The five measured emissions
were not separately executed. Edition 2 reproduced the first C byte for byte;
C# output varied, including declaration order.

At 256 classes Edition 2 checked 25.4 times and emitted C 31.3 times as fast.
The small program exaggerates the difference: startup, JIT and library work
matter. Even without classes C# wrote 1,192,744 bytes against 17,600. At 256
the first outputs were 5,666,385 and 2,667,181 bytes respectively. Adding
the second 128 groups cost 12.16 versus 101.81 ms checking and 23.59 versus
630.34 ms emitting, by differences of medians. This is a substantial win
beyond startup on many small classes, not a claim about peak memory, large
individual methods, other targets or inherent language performance.

Local evidence: `build/ch09-ir/perf01/` contains `smoke.ly`, `bench.py`,
compiler and source hashes in `bench.stdout`, and `series/raw.jsonl` with
commands and samples. All 88 subprocess statuses were zero with empty stderr.
The benchmark is separate from the fully checked bootstrap campaign.

## Qualified members and constructor exits

Compared `compiler/Semantics/ClassModel.cs` and the class and initialization
paths of `Check.cs` at `a4118528` with Common scopes and the declaration,
member, flow and body passes. The C# attachment checks make ownership explicit,
but the member scope's parent and the place a method looks for globals are easy
to confuse. In Lyric, construct a member scope with its analysis and class
owners, without a lexical parent. Look up a member by its `Sym` in that scope.
The method owns its parameter scope, whose lexical parent is global. There is
no search of all classes or implicit lookup of an unqualified field.

C# maintains reverse lists of typed symbols and facts, with `LastIndexOf` on
removal. Lyric's permanent nominal identity avoids both lists and those removal
searches. `canonical_nominal` reads the declaration's saved type directly;
two distinct declarations do not become equal because their names hash alike.
Only navigation to the live class needs detaching. This saves per-use membership
work at the price of keeping the identity even after analysis teardown.

Collect names before members, then signatures before bodies. The constructor's
incoming `self` is assigned like every other parameter. Its fields are not.
The distinction let us remove two pairs of signature writes and recognize the
`final` modifier once (`84142af`). Reuse branch assignment state on the fields;
check completeness at each exit and before allowing a method call on `self`.
The check can visit all fields per such use. A cached count would need to agree
with branch restoration and joins; we kept the direct check.

Development O2 (`signature01`): 82 semantic and 154 class checks passed. The
first private probes omitted main and only exercised entry rejection. With main,
two completing paths initializing the field passed; incomplete fallthrough,
early return, assignment to another instance and calling a method too early all
reported LYC328. The return pointed at byte zero. A bare return has no text
child, but the parser already recorded its span. `semantic_position` now copies
that start when no textual anchor exists. `anchor02` repeated both suites and
verified the early return at byte 66 against the keyword in the input. These
are development builds, not the fully checked bootstrap campaign.

## Construction pairs

The object and call checks in `compiler/IR/Validation.cs` at `1aa497c`
prompted a separate question about freshness. Matching the receiver type and
checking definition order are not enough. `ir_finish_operation` already emits
adjacent allocation and constructor siblings. `9b4848e` checks both directions
in constant additional work per pair using existing links. It also limits a
hook call to its class's generated body, whose sequence is checked separately.

`pair01` (development O2) passed 21 scalar, 154 class checking and 35 class
ownership IR cases. In `pair02` a private O0 driver redirected the second
constructor's receiver to the first allocation of the same class. Validation
refused the edit at operation checking and accepted the repair. This did not
independently inject a misplaced final hook or exercise native execution.

## An interrupted call

`1aa497c` `compiler/IR/Lowering.cs` (around 640–725) stages results in an
`IrNode[]`, transfers after evaluation, then attaches inputs. The array makes
receiver slot zero easy to see. Edition 2's `ir_transfer_inputs` walks the
actual operand occurrences alongside the formals, skipping borrowed inputs.
It redirects each owning occurrence to its Move, paying for reverse-use link
updates but avoiding a second argument buffer. Both completion loops do work
linear in arity. The compiler's owner stack is still needed: it answers a
different question, what to release if we never reach completion.

In `args01` the development compiler's `attempt` dump showed early Unref 10,
Move 15 and trailing Unref 16 all naming allocation 5. Call 3 consumes 15,
not 5. In `take`, Unref releases the incoming parameter. These labels describe
one dump, not the interface. `spin01` ran the chapter shell block with the
same O2 development binary and native `cc -O2`: each layout printed
`drop;|call;drop;`. Output alone cannot identify the releasing instruction.

### Destruction bodies and receiver roles

At `1aa497c`, `compiler/IR/Lowering.cs` loads the incoming handle for the
optional hook and separately for each array field, in forward declaration
order. `ir_destruction` instead emits one load, even for a class with neither
hook nor arrays. That costs one unused instruction and operand in the empty
case but keeps one body shape. With a hook and two arrays it takes one load
instead of three. This counts IR operations, not native loads or elapsed time.
The surviving handle is safe to share; a resolved field address would not be.
Edition 2 selects fields **after** the hook and in reverse declaration order.

The class itself owns the generated body alongside the program. The receiver
slot has no source symbol. `ir_valid_destruction` checks the ordered body
against the actual declaration, including each selection-to-release edge.
The earlier `destruction06` edit redirected the second release to the first
selection of identical type: validation refused it and accepted the repair.
That was an isolated validator probe, not an execution or leak test.

`d65d3af` shares `ir_borrowed_receiver` between inspection and ownership.
Destruction, construction and final hooks borrow the receiver. Only the first
formal of a source method can take that exception; an explicit counted value
argument to a constructor still transfers. `receiver01` used the development
bootstrap and O2 candidate: scalar inspection 21/21, class checking 154/154,
class ownership inspection 35/35. This is not the fully checked campaign.

## Propagating cleanup effects

At `a4118528`, `compiler/Semantics/Check.cs` initializes per-function sets
of effects, ordered obligations and class effects, then repeats `CheckBorrows`
over **all** functions while any changed. The small loop is easier to read;
checking final hooks against the completed summaries before stale uses also
makes the diagnostic priority clear. But an unrelated function participates
in every round. Edition 2 pays for reverse memberships and queue maintenance
instead. `lifetime_schedule_callers` follows IR users for calls and filters
the affected class’s reverse effects for destruction. That can still visit
many growth facts. Lookup scans the formal’s facts or, for shared fields and
classes, the exporting body’s facts. Unlike a hash lookup this can make
inserting many distinct effects in one body quadratic.

`d39ef65` removes another repeated cost. `ir_require_path` can only export a
use rooted at a borrowed formal. In a body with no such formal, one parameter
scan replaces a full structured walk per effect per visit. No extra resident
flag. This does not remove discovery, local diagnostics or duplicate searches.
`formal-focus01` used the development bootstrap and O2 candidate: 21/21 scalar,
154/154 class checks, 35/35 class ownership and 112/112 arrays. No new timing
claim; the earlier benchmark predates this change.

## Native storage and teardown

The class increment from `d23e9a1` through `01e439f` changes 19 handwritten
source files (+1,481 / −207, including comments and formatting). This is a
patch size, not a ratio: `a4118528` has class checking and direct emission,
`1aa497c` adds IR, and later C# has a different runtime scope. Adding those
files together would count parts of the same job twice.

In `compiler/Emission/Compilation.cs` at `a4118528`, a counted holder uses a
64-bit index with `UINT64_MAX` empty. Release decrements to zero and enters
destruction. Compare `b947fee` lines 2052–2088: restore one only on zero and
never reuse the count pointer after dispatch. `emission_class_lifetime` uses
that later rule. Reclaim checks destroying state and the single hold before
putting the slot on the free list. `emission_place` resolves a field from the
saved receiver at use. No hook or field loop is hidden in the wrapper.

AoS gets metadata directly from a record, paying a pointer per handle and
up to 63 unused records in the last chunk. SoA uses four-byte handles but
growth can relocate metadata and every column. `emission_columns` generates
one reservation per field for a new index; reuse bypasses reservation, not
initialization. `ly_class_reserve` asks the existing checked array allocator
for a doubled target. Neither layout writes a free chain through spare slots.
The high-water cost persists even after every slot is returned.

C# calls `CountedArrays` for every counted declaration. Its multiline C
makes the loops easier to scan than repeated Lyric output calls. In Lyric
we separated `emission_counted_arrays` from scalar dispatch, shared shrink
and drop, and used the existing canonical element backlink to skip impossible
cases. This is not reachability analysis. `helpers01` (development O2) found
neither recursive definition for scalar Ticket and exactly one copy and one
resize definition for nested Ticket. Class IR-to-C, basic execution, 12 balance
comparisons and 212 layout executions passed. No measured speed or resident
memory claim follows from removing unused text.

## Fully checked campaign

`build/ch09-ir/final01/run.sh` tested `bd45a3ea4a8df2773a9502a82ba040d80550437d`
with .NET 10.0.403, pinned Chapter 6 lifetime-order bootstrap SHA-256
`c178224f572c9daf8023790762605c364d59bb149ecaf8782f8743014bc4ba61`
(no fast wrapper), Apple Clang 21 ARM64. The local runner and command, stream,
status and artifact receipts are build evidence, not tracked compiler inputs.
Both O0 and O2 builds and all retained stages passed: 23 stages per compiler,
plus comparison self-check and 165 PEG cases. All 48 statuses zero, stderr
empty; both triples of compiler executable, generated C and header hashes
verified. Chapter 9 selectors: 82 semantic and 100 unsafe checks per compiler.
Each also passed 154 class checks, 35 ownership IR, 3 IR-to-C, 6 basic cases,
212 layout executions, 4 reuse and 4 growth comparisons and 12 balance checks.
Native optimizations within graders are distinct from compiler optimization.
This is automated conformance through classes, not a self-hosting fixed point.
