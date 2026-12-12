# Chapter 8 — Make execution explicit

Run from `edition-2` with Python 3. Supply the candidate directly without `--`.
Repeat with `build/O2/lyric`; the native C optimization levels are a separate axis.

```sh
python3 graders/ch08/ir.py build/O0/lyric
python3 graders/ch08/ownership.py build/O0/lyric
python3 graders/ch08/c_emission.py build/O0/lyric
python3 graders/ch08/discarded_result.py build/O0/lyric
```

The 108 foundation cases comprise 21 scalar checks, 57 ownership checks and
30 C cases. The discarded-result regression is separate. The shared corpora
and evaluators are in `graders/ir/`; [Chapter 9](../ch09/README.md) adds 38
class cases. Historical `ch09-` IDs below refer to the original order.
These are requirements, not results for the new compiler. Classes are not
part of this chapter. Retain earlier checks including the Chapter 7 borrow
rejections and the Chapter 4 semantic selector with `--chapter=8`.

## Scalar inspection runner

The historical `--scalar-milestone` option remains accepted, but its temporary
rejection cases are now retired; it runs the same retained scalar checks.

Success requires exit 0, empty stderr, and one complete JSON document on stdout.
Object-key order, whitespace, and the particular node ID numbers are immaterial.
Array order is significant. Failure requires exit 1, empty stdout, and the specified
single located diagnostic with the exact code/message and a self-consistent byte,
line, and column. Crash, timeout, or unrelated failure does not count as rejection.
Each compiler invocation has a 30-second timeout. All cases must pass.

## Inspection contract

`--inspect-ir [--unsafe] FILE` checks a library (main is optional), lowers it, then
writes format `lyric-ir-1`. No output is published if checking or lowering fails.
Unsafe policy is explicit in the top-level `unsafe` flag. Layout selection does not
belong to this representation; `--soa` is not an inspection option.

`functions` contains source functions. Chapter 9 adds methods and destruction bodies.
Each has `kind` (`Source` or `Destruction`), `name`, document-wide `symbolId`,
`ownerClass` (null for top-level functions),
`borrowedReceiver` (whether receiver ownership stays with the caller),
`body` (a node ID), and a flat `nodes` array. Each node has:

- `id`, `kind`, `role`, `result`, and `type` (null for no typed result).
- `symbol`: the selected declaration's name for display, never re-resolution.
- `symbolId`: selected declaration ID, `ownerClass`: that declaration's class ID,
  and `classId`: the result type's nominal class ID; null where absent.
- `operator`: lexical operator spelling, or `widen` for implicit conversion.
- `offset`: original syntax byte anchor; -1 denotes unanchored structural syntax.
- `literal`: decimal integer, `true`/`false`, or null (including unit).
- `bytes`: numeric byte payload for a literal NewArray; empty for other nodes.
- `children`: ordered structural children; `operands`: ordered definition IDs.
- `target`: actual loop ID for break/continue; otherwise null.

Node IDs have meaning only within one function. Symbol IDs are document-wide.
All IDs are output labels, not
persistent model identity. Model relationships use actual objects. Function identity
is the selected semantic declaration, not the display name or a parameter signature.
Calls select functions by symbolId, never by display name: different classes may
have identically named methods. These output IDs do not add a compiler name table.

A function body begins with parameter Local or Borrow address definitions in declaration
order. Local/Load/Store distinguish storage from value snapshots. Calls evaluate
arguments left to right. Binary operands also retain their own types: comparisons,
shifts and checked arithmetic must use the language's existing numeric contracts,
not blindly apply C's usual conversions. Implicit whole-range conversions at binding,
argument, return and branch-result boundaries are explicit Convert/widen operations.

If consumes a boolean operand, executes only its Then or Else region, and receives
that region's Yield value if it continues. A returning/transferring arm does not
yield. Short-circuit boolean operations use the same structure. While has Condition
and Body regions: Condition yields a boolean on every test, Body repeats on ordinary
completion, continue repeats the test, and break exits its actual target loop.
Function Return differs from region Yield. A for-loop vocabulary exists, but the
current semantic language subset does not yet admit for-loops; this refactor does
not add them.

The grader's small scalar interpreter tests the control-flow contract independently
of C emission. It is not a full Lyric interpreter or evidence that ownership,
numeric failure behavior, or IR-backed C emission is implemented. Structural checks
and concrete execution expectations are both required. A deliberately reordered
snapshot must fail the grader self-check.

## Inventory

Stable retained IDs (prefixed `ch09-ir-`): constant, snapshot, call-order, short-and,
short-or, value-if, else-if, loop, compound, widen, cast, unit, branch-return,
recursive, skipped-call, assert, deep, semantic-first, condition-break,
condition-continue, condition-return. `deep` lowers 1,500 nonconstant
operations; constant folding cannot disguise recursive traversal.

## Array ownership

The same inspection stream and timeout contract applies. The foundation cases
exclude `class-` and `counted-` names. See the shared ownership corpus for the
complete list; historical IDs use `ch09-ownership-`.
The evaluator counts simulated live allocations, recursively copies nested
arrays, and rejects leaks, double releases and replacement without prior release.
Self-checks must reject a shared read substituted for Copy and removed cleanup.
This is independent IR evidence, not evidence about the C allocator.

Owning array locals start empty. NewArray, explicit Copy, array-valued Call and
computed If results produce owners; ordinary array parameters and selected-storage
reads borrow instead. Borrowed parameters do not receive caller ownership or own
its cleanup. Copy recursively duplicates live contents into independent storage.
Move empties an owning holder and produces an actual transfer value, for example
for an owning Store, an array element, Return or Yield. Ordinary aggregate call
arguments borrow; caller-owned temporaries remain live through result capture.
Replacement acquires the incoming value before freeing old storage and storing the
replacement, including when source and destination alias. FreeArray recursively
releases an owner and empties it; empty is harmless. ArrayLength observes its
operand without consuming it.

Ordinary region exits transfer their yielded result before releasing region-owned holders
in reverse acquisition order. Return additionally releases enclosing region holders.
A conditional result becomes owned by its enclosing region only after the
selected branch yields. This preserves early returns from inside a branch.
Ordinary array reads borrow selected storage; explicit Copy produces an independent
owner. Output builtins borrow evaluated values.
Caller-owned aggregate temporaries remain in the enclosing region through result
capture and explicit cleanup. Reference arguments forward selected addresses.
No optimization removes empty-holder cleanup yet.

A true while condition keeps its holders through the selected body. Explicit cleanup
follows the body on a normal backedge and precedes break/continue. The false-condition
path releases its holders before yielding false. Cleanup is not unconditional after
the loop: a condition break may bypass later holder definitions entirely. An empty
holder can be cleaned harmlessly; a nonexistent holder cannot. Return releases all
enclosing body and condition scopes. Nested-loop transfers clean only exited scopes.
The grader has a 10,000-node execution budget and rejects overwriting a live holder
on another iteration. Structural checks prevent premature true-path cleanup.

SelectIndex takes an array holder or descriptor address and an evaluated index.
It checks initialized-length bounds in safe mode and captures the actual element
address, without owning or copying the array. Load reads a scalar; Copy reads an
array element independently. Writable nested selection traverses original storage,
not copied values, and captures each intermediate address before the next index.
Assignment selects its destination before evaluating its RHS. The index-order
structural check and deliberately reordered self-check enforce that ordering even
when a particular test's numeric result would not expose it. Indexed compound
assignment remains outside the current semantic subset, not an IR extension.

### Non-owning references

Six retained reference cases are: `ref-local`,
`ref-forward`, `ref-array`, `ref-copy`, `ref-return`, and `ref-index-order`.
`Borrow` has an Address result. At function entry a parameter Borrow receives
an address from the caller; otherwise its single operand is an already selected
address, which it aliases. It does not own, move, or release the referent.
Scalar reads use Load; arrays borrow unless explicitly copied. Assignment through
it releases an old array value before installing the replacement, without
changing which storage the reference denotes. Reference arguments forward
addresses, unlike owning value arguments. An ordinary array parameter receives
an Address too. Forward existing descriptor addresses directly. For an owning
array Value (NewArray, Copy, Call or If), AddressOf takes that one operand and
returns the exact-type Address of its descriptor. Neither a transfer (Move) nor
a scalar qualifies. Reads and writes access the original holder. Its caller
still cleans it up. Chapter 9 also permits AddressOf on a field Place, capturing
its current generation. The checked parameter symbol is the
authority for this distinction. Ref/Unref remain counted-object operations.

The evaluator passes mutable addresses between independent call frames. The
index-order case captures an element reference before a later argument changes
the index variable; the original element must still be updated. The grader also
rejects Move consuming Borrow directly. FreeArray through a Borrow is valid
when replacing its owned referent, but never as reference-scope cleanup. These checks exercise checked
programs, not a replacement lifetime checker or evidence about the C emitter.

### Array mutation and metadata

ArrayReserve, ArrayResize, ArrayTruncate and ArrayPush consume a descriptor
address selected before their second operand is evaluated. Their result is unit.
Push receives a supplied element, transferring ownership for array elements.
Reserve changes neither length nor live values. Resize initializes newly live
scalar/nested values with typed defaults; shrink releases removed owned values.
Resize(0) releases backing storage even after reserve on an empty array. Truncate
only shrinks, retains capacity, and is a no-op above current length.

ArrayCapacity reads selected names/indexed descriptors without Copy; grouped
expressions preserve that selection. Computed expressions are evaluated once and
retain ordinary temporary ownership. Explicit copies retain live contents
and length, not spare reservation. ArrayLength still observes its normally
evaluated operand without transferring it.

The evaluator models reservation separately from live values. It does not model
real allocation growth, OOM, numeric overflow, or C invalidation. Those remain
existing runtime/checker obligations exercised separately by C execution graders.

### Byte-array literals

A string literal lowers to NewArray with an immutable Bytes payload and no
element operands. The payload contains already-decoded source bytes, not source
spelling or Unicode text. Each execution creates a fresh owning [u8] with exactly
those bytes and no trailing sentinel. JSON exposes numeric bytes, preserving NUL
and invalid UTF-8 without encoding ambiguity. Empty payloads create empty arrays.
The immutable IR payload is not shared mutable runtime storage. Copies, moves,
indexing, mutation and cleanup use the ordinary array operations. The loop fixture
checks repeated execution; the copy fixture checks independent mutable storage.


## Validation before publication

Validate structure, operation contracts and reachable execution order first.
A consumer owns each ordered operand occurrence. Removing its producer leaves
an unresolved slot, not a shorter argument list. Reject unresolved uses even
when a shorter variadic call would be legal. Check both ends of every link.
Structure checks require complete arena/tree membership, live operand definitions,
implemented region shapes, and enclosing-loop transfer targets. Operation checks
require arity, result categories, typed results, and appropriate storage operands.
Exact types are required across Load, AddressOf, Copy, Move and alias Borrow;
Store requires a value of the selected storage's exact type. NewArray requires
matching value elements (or a byte payload for `[u8]`); SelectIndex requires an
array, integer value index, and the exact type one array layer below its parent.
Semantic type equality includes nominal declaration identity, not class spelling.
Conversions must be explicit operations, not hidden effects of these operations.
Array mutations require selected array storage and return unit. Push receives an
exactly typed element value; reserve, resize, and truncate receive integer values.
Length and capacity require arrays and return u64. Length consumes an evaluated
value, while capacity may observe selected storage or a computed array owner;
copying the descriptor's contents first would incorrectly discard reservation.
Call validation uses the selected function's actual parameter scope: exact arity,
result type and argument types. Explicit reference parameters receive selected
addresses; ordinary aggregate parameters borrow storage; ordinary scalar parameters
receive evaluated values.

Copy and FreeArray require arrays. Move requires an owning array holder,
not Borrow, selected storage, a non-owning Load or another Move. Each transfer
has exactly one consuming use: an owning Store, Push, array element, Return
or Yield. Conversely each owning operand requires an explicit Move. Cleanup may
intervene between the Move and its consumer; adjacency is not required. These local checks do not prove the
holder is live or that ownership is balanced on every path. Releasing old storage
through a reference during replacement is legal, so a borrowed address is not by
itself evidence of an invalid release.

Unary operators require value operands: logical negation is bool-to-bool;
ordinary and wrapping negation preserve the integer operand type. Conversion
operators distinguish `widen` (the shared whole-range inclusion rule) from `as`
and `!as` (integer-to-integer). Unknown tags are refused; wrapping semantics
must not be silently replaced by checked arithmetic.

Binary operations require typed values. Integer arithmetic selects the shared
ArithmeticType; shifts preserve the left integer type. Integer comparisons allow
mixed ranges and return bool; boolean operands allow only equality/inequality.
Unknown tags and eager short-circuit operators are refused: `&&` and `||` use
structured If regions. Checked and wrapping tags remain distinct.

Control value contracts require a boolean Value condition for If. Return carries
an exact Value of the declared function result type (unit for generated destruction).
Yield carries the owning If result type from a Then/Else region, or bool from a
While Condition region. Other yield destinations are refused. These checks do not
establish whether all required paths yield or return.

The execution pass requires definitions before reachable uses. Branch-local definitions
remain private; the explicit If result becomes available on continuing paths. Loop
condition definitions remain available to the body and after the loop only when
all relevant exits execute them. Lowering releases condition holders in the false
condition arm, not unconditionally after the loop: a condition break can bypass
later holder definitions. True conditions retain holders through the body. Break exits intersect with the false-condition
exit; continue paths do not exit the loop. Body-only definitions do not escape. Reachable function exits require Return, and branch/condition
exits require Yield unless control transfers elsewhere. Loop bodies may fall through.
Unreachable suffixes still receive structure/type checks, but not execution-order checks.
The iterative walk and queued completions do not recurse through nested regions.

The execution pass separately tracks pending Move results. Consumption follows
an operand's ownership role, not an incomplete opcode whitelist. Owning array
construction elements and owning region Yield operands consume explicit Move
results, as do owning stores, pushes, returns and, in Chapter 9, counted-scalar call arguments.
Ordinary aggregate call arguments borrow; primitive scalar elements and Boolean loop
condition yields do not consume ownership transfers. No additional opcode is
needed to express these rules. A consuming operand removes its pending transfer.
For an owning Yield, consume its result before checking the region's remaining
pending transfers. Return must leave none; Yield cannot abandon a
transfer created within that region, although inherited transfers may remain
pending for a later enclosing-region consumer. Continuing branches merge pending
obligations; terminated branches do not. Loop conditions, backedges, break and
continue preserve the transfers pending at loop entry. Transfers created during
an iteration must therefore be consumed before leaving or repeating it. These are
structured-IR contracts, not constant-condition reasoning or general ownership
proofs. Ordinary calls evaluate arguments before generating their transfers.

### Lifetime analysis is also required

An address can be defined before its use and still point into an array that
has since grown. Analyze the same execution IR, including cleanup and transfers,
before `--check` success, inspection output or C emission. Follow actual roots
and selection depths. Distinguish mutation during active selection (LYC324)
from a later stale use (LYC326). Propagate ordered parameter effects through
calls to convergence. Preserve last-use acceptance, continuing branch joins,
loop backedges and the distinction between a descriptor and its payload.
The positive interpreter and structural validator cannot establish these rules.

## C-emission migration checks

Requires Python 3 and supported Clang (`CC`, default `clang`). The grader invokes
the supplied compiler, compiles temporary emitted C at `-O0` and `-O2`, runs it,
and removes temporary files. No dependencies are downloaded. Each subprocess has
a 30-second timeout.

The shared C corpus uses stable `ir-c/` names. Chapter 8 covers scalar operations,
failures, structured control, arrays and references; Chapter 9 adds three cases.
Successful compilation requires exit zero and empty stderr; C compilation must exit
zero. Positive programs require exit zero and exact stdout (empty except explicitly
specified output cases), with empty stderr. `assertion` requires exit one, empty
stdout, LYR010 assertion-failure text and both fail/main trace names. `index-bounds`
requires exit one, empty stdout, LYR006 bounds text and both fail/main trace names.
Subprocess streams are captured with Python text mode: decoding uses the host default
text encoding and universal-newline translation maps CRLF and CR to LF. Comparisons
then require exact strings; no additional stripping or whitespace normalization is
applied. These are not raw-byte comparisons. A crash or unrelated nonzero exit is
not a pass.

The grader counts `/* Body emitted from validated structured IR. */` exactly
once per expected body, including generated destruction in Chapter 9. It adds
the library body count from inspecting an empty main, excluding main itself.
This migration check is not a public C ABI. Review the implementation too:
C emission must consume validated IR without a syntax fallback. Marker counts
and runtime answers alone cannot prove that or establish leak freedom.

### Discarded statement results (retained)

`discarded_result.py` checks that unterminated final expressions in unit-valued
branches still execute, without attempting an invalid IR widening. Semicolon-terminated
calls take a different lowering path and did not expose the original defect. It runs emitted C at native
O0/O2 and requires exit zero, exact stdout `called\ncalled\nafter\n`, and empty stderr.
