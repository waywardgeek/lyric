# Chapter 9 class graders

Six retained initial cases exercise ordinary constructors, scalar fields, shared
identity, methods, explicit destruction/final, and counted local/alias cleanup.
They are required behavior under development, not implemented-feature claims.
Counted cases use the initial backend's immediate-release cleanup boundary;
they do not mandate a total ordering of unrelated finalizers for all Lyric backends.

From `edition-2`, repeat with `build/O2/lyric`:

```sh
python3 graders/ch09/run.py build/O0/lyric
```

The Chapter 5 execution harness requires successful C emission and compilation,
then exact stdout, empty stderr and exit0 at both O0 and O2. Each process is bounded
by its existing timeout. All fixtures are readable and student-read-only. The additional checks below cover lifetime
rejections, slot reuse, and AoS/SoA equivalence. Full cumulative verification and
Chapter 9 completion remain separate obligations.

## Initial layout execution checks

From `edition-2` with a built candidate:

```sh
python3 graders/ch09/layout.py build/O0/lyric
```

Requires
an installed C compiler (`CC`, default `cc`). Forty-nine retained successful cases each run in AoS
and SoA at `-O0` and `-O2`: 196 successful executions. Two default-growth failure
cases also run in both safe and unsafe modes, both layouts and both optimization
levels: 16 expected failures, giving 212 executions in total. Compiler success requires exit 0 and
empty stderr; generated executables require exit 0, stdout exactly `ok`, and empty
stderr. Temporary sources and executables are removed automatically. These cases
check construction, shared identity, growth, field selection after RHS growth,
explicit destruction, reconstruction, helper destruction, and final hooks
(including other-class destruction and same-class growth during the hook). Counted cases also check alias mutation, owned method receivers, returns,
conditional transfers, empty holders, self-assignment/replacement, loop exits,
and computed receiver cleanup. Allocation balance is checked separately below.
Cleanup-order cases exercise this immediate-release backend; they do not impose
a universal total order on unrelated finalizers.
The layout option is `--emit-c --soa FILE`; ordinary `--emit-c FILE` selects AoS.

### Class-wide destruction checks

`check.py` now also checks ordinary `object.destroy()` and its class-wide lifetime effects. A subsequent use of a potentially invalidated object reports `LYC330: Object reference may have been invalidated.` This includes aliases, saved call arguments and field destinations, conditional destruction, transitive helpers, and construction's implicit receiver result. Fresh construction may establish a new usable handle but cannot revive an old alias. Allocation without destruction preserves indexed handles. Explicit destruction of a counted value object reports LYC331; destruction takes no arguments.

These are retained static checks. Separate layout tests now exercise scalar ordinary-class destruction and reconstruction in both AoS and SoA. Ordinary final hooks now run before reclamation. Array and string field reads borrow the descriptor; explicit `copy` creates independent recursive storage. Owned fields release after the hook. Counted scalar holders now retain on copy, transfer on moves, and release on cleanup; scalar and array-field borrows are supported. Ordinary and counted class-handle arrays are supported in locals, parameters, returns and nested arrays; object-to-object fields remain outside this chapter. These checks are bounded evidence, not a proof of the complete lifetime system.

## Free-slot allocation check

```sh
python3 graders/ch09/allocation.py build/O0/lyric
```

This retained check wraps real generated-C `malloc` and `realloc` calls. One
create/destroy cycle and 257 cycles must perform the same positive number of
allocation calls, separately for AoS/SoA and O0/O2. Successful executions require
exit 0, empty stdout, and only the wrapper's decimal count on stderr. This checks
free-slot reuse without depending on private generated names or exposing indices
in Lyric. It does not establish leak freedom or shutdown storage reclamation.
Temporary files are removed; `CC` and the prerequisites above apply.

### Retained class-doubling policy check

`allocation.py` also runs 257 simultaneously live one-scalar-field objects, without
source-level array allocations, in both layouts at O0/O2. The generated program
must exit 0, write no stdout, and report exactly `9\n` allocation calls for AoS
or `18\n` for SoA on stderr. AoS allocates five 64-record chunks and grows its
pointer directory through capacities 1, 2, 4, and 8; it has no index metadata.
SoA reserves slot zero, so the first request is two slots. Its metadata and field
buffers each grow through capacities 2 to 512, nine allocations apiece.
Stable check identifier: `class-doubling-growth` (retained).
This deliberately checks the documented bootstrap allocator policy, not private
helper names, peak resident memory, demand paging, or benchmark performance.
An intentional allocator-policy change requires updating this contract explicitly.

## Final-hook contract

A class has at most one final hook, taking only `self` and returning unit. Source
calls to the hook are rejected (LYC332); only generated destruction invokes it.
Use an ordinary method for application-controlled close operations. Invalid hook
signatures, duplicate hooks, and final constructors report LYC333. Transitive
destruction of the hook's own class reports LYC334, including cycles through
other classes' hooks. Permitted other-class destruction effects also invalidate
caller handles; generated invocation is not invisible to analysis.

`counted-final-self-copy` and `counted-final-self-argument` require acceptance.
The destruction hold survives the local copy's cleanup and the helper call.
Neither use publishes `self`. In contrast, `release-final-same-class` must
report LYC334: the fresh object can lose its last owner inside the hook.

Runtime layout cases verify that fields remain usable during the hook, bare return
continues teardown, and allocation during a hook does not leave stale backing or
metadata pointers. Slots become reusable only after generated cleanup completes.
Mark the slot unavailable before invoking user code. Reacquire field storage
from the handle afterward: the hook can relocate SoA columns. Clean fields in
reverse declaration order, then reclaim. A runtime guard cannot replace checking.

## Owned-field cleanup check

```sh
python3 graders/ch09/ownership.py build/O0/lyric
```

This retained check wraps real `malloc`, `realloc`, and `free`, counting outstanding
blocks after one and 257 construct/replace/finalize/destroy cycles. Each workload (ordinary explicit destruction, counted scope cleanup, and counted arrays),
in each layout at O0/O2, must leave the same positive count: class backing is retained, but nested
array and string payloads must not accumulate. It checks self-assignment,
replacement, and copies read inside final hooks. Each executable must exit zero,
write empty stdout, and write only the decimal count on stderr. The C compiler,
timeouts, temporary cleanup, and compiler invocation follow `allocation.py`.
This bounded balance check is not a claim of universal leak freedom or class
backing reclamation at shutdown.

## Counted checking boundaries

```sh
python3 graders/ch09/check.py build/O0/lyric
```

The 154 retained cases require exit 0 and empty output for accepted programs, or
exit 1, empty stdout, and the listed diagnostic code and message for rejected
programs. They include implicit release effects at replacement, return, block and
loop exits, short-circuit right operands, and else-if condition cleanup. Empty
holders have no finalization effects. A retained counted alias remains usable;
ordinary objects affected by a possible final hook do not. Conservative effects
can reject programs whose exact alias counts would prevent finalization.

Optional bounded sanitizer check (requires a C compiler with these sanitizers):

```sh
CC='cc -fsanitize=address,undefined -fno-sanitize-recover=all' python3 graders/ch09/layout.py build/O0/lyric
```

This uses the same public cases and exact result contract. It is not a leak-freedom
proof or a substitute for the required graders.

## Scalar field references

`ref object.field` selects the actual initialized scalar storage, not a copied
value. A `let` object handle does not make its fields immutable. A still-needed
field reference cannot cross allocation of its class, including allocation in a
helper, constructor, or final hook. This conservative rule is identical for AoS
and SoA, even though AoS chunks do not move. Object references survive growth (stable record pointers in AoS, indices in SoA);
plain field assignment preserves object identity and resolves its destination after the RHS.
Destruction invalidates owner-dependent field references. Rejections use LYC326.

The checks retain last-use acceptance, fresh acquisition, unrelated-class growth,
reference forwarding, ordered use-before-growth helpers, later-argument effects,
constructor allocation, and loop backedges. A helper receiving `ref i32` does not
know whether its caller supplied a local or a class field; ordered obligations
are checked against the actual storage at the call. Array-field descriptor and payload dependencies are specified below.

## Array-field storage dependencies

The 154 retained checking cases include array-field references and mutations.
A field descriptor is class-backed storage; an element or nested descriptor is
in separately allocated array payload. Class growth invalidates descriptor
borrows in both layouts, but not independently allocated payload borrows.
Replacement or growth of that payload invalidates its interior references;
class destruction invalidates all owner-dependent depths. Descriptor aliases
survive payload replacement. Last-use and unrelated-field controls must pass.

Helper summaries carry field identity and nesting depth, including ordered
mutation-before-use obligations when a formal reference could alias a field.
Constructor stores into fresh self remain locally checked but do not imply
replacement of older instances' payloads. The constructor-local negative case
ensures this distinction does not suppress local borrow checks.

The layout cases execute writes through field aliases, payload references across
repeated class growth, descriptor aliases across replacement, nested descriptors,
and field capacity/reset operations, in both layouts and optimization levels.

## Object arrays and non-defaultable growth

An array copy creates independent slots and nested array values, not new objects.
Ordinary handles do not retain objects; later element reads/copies must respect
class-wide destruction, including helper calls and slot reuse. Whole-array
replacement can establish a fresh value without reading stale old handles.
Counted elements retain on copy and release on removal or recursive cleanup.
Element reads produce their own counted holder before a temporary parent array
is cleaned up. Transfers into literals, bindings, calls, returns and value tails
empty the moved temporary. Inline `len` keeps its evaluated array temporary in
the caller's scope; `capacity` observes selected storage without copying it.

Non-nullable object handles have no default value. `reserve` changes capacity
without constructing objects; `push` supplies a valid handle. `resize` may shrink
but must fail before increasing length. Nested array elements default to empty
arrays, so `[[C]]` can grow its outer length without constructing a `C`.
The runtime failures require exit 1, empty stdout, and exactly the located
`LYR011: array element has no default value` diagnostic followed by the sole
`main` frame. Source line and column must be positive; no arbitrary failure,
crash or extra diagnostic is accepted. This guard remains in `--unsafe` mode.

The static fixtures test release effects from shrink, replacement, scope exit
and temporary cleanup, including short-circuit branches and builtin calls.
Known-empty literal arrays have no counted leaves to finalize, but later pushes,
nested stores and helper mutations may populate them. The analysis remains
conservative about unknown lengths, aliases and class-wide destruction; these
cases are not a proof of all lifetime behavior.

## Class extension to the Chapter 8 IR checks

Retain [the foundation checks](../ch08/README.md) and use `--chapter=9` for
the semantic and unsafe selectors. The shared evaluators add 35 ownership and
three C cases, including the named mutation checks. `ownership.py` above tests
native payload balance; `ir_ownership.py` interprets inspected operations.

```sh
python3 graders/ch09/ir_ownership.py build/O0/lyric
python3 graders/ch09/ir_c_emission.py build/O0/lyric
```

### Ordinary classes and selected fields

Retained cases: `class-constructor`, `class-alias`, `class-method`, `class-return`,
`class-field-ref`, `class-growth-store`, `class-growth-snapshot`,
`class-receiver-snapshot`, `class-method-identities`, `class-branch`,
`class-method-receiver`, `class-constructor-argument`, `class-method-array`.

NewObject allocates an ordinary class identity after explicit constructor arguments
have evaluated. Its class symbol and nominal result type must agree. A subsequent
Call invokes the selected constructor with that handle as its first argument;
the body returns unit, while the source constructor expression yields the handle.
Method calls snapshot their receiver before explicit arguments, then pass it as
self. Ordinary copies share identity and do not retain or implicitly destroy it.
DestroyObject invokes the generated Destruction body selected by the actual class
symbol. Its sole parameter is an unnamed Local containing the incoming handle.
ReclaimObject releases that class slot at the end of this body; it does not invoke
destruction recursively. The body returns an explicit unit constant like any other
unit-returning function. Generated functions use their class identity as symbolId
and ownerClass, never a fabricated source declaration. Source calls and destruction
requests dispatch through their distinct function kinds. Owned array fields are
released explicitly after the final hook and before reclamation. Final hooks execute
as explicit Calls to the checked hook symbol before ReclaimObject, receiving a
loaded value handle rather than a reference to the generated parameter slot.
Tests require exactly one hook invocation and live field access across allocation;
defect checks omit, duplicate, or move the hook after reclamation.
The evaluator also removes generated reclamation in a self-check and must detect
the surviving object; merely emitting an unused generated body is not sufficient.

SelectField consumes a saved handle and the actual field symbol, yielding a Place.
A Place identifies logical storage, not an interior pointer. Load and Store resolve
it when they execute. Direct assignment can therefore survive class-buffer growth
during RHS evaluation while still targeting the original receiver. Reading a field
before a later call takes a value snapshot; resolving the destination later must
not reread the old value. AddressOf resolves a Place once to a fixed Address, which
Borrow can forward. A borrowed field must never turn back into a resolving path.
Existing SelectIndex addresses remain fixed too.

The independent evaluator relocates each class on every allocation, more often
than the production allocator. It checks fixed field-address generations, object
identity and field ownership, and expected explicit destruction counts. Some
fixtures intentionally leave ordinary objects alive; ordinary classes have no
implicit scope cleanup. This is not a C allocator or layout performance test.
Self-checks capture a destination address too early, misbind identically named
methods, and remove explicit destruction; each defect must fail. Field compound
assignment is not supported by existing semantics: the snapshot case uses the
accepted `b.n = b.n + grow()` form instead.

### Owned array fields

Generated destruction calls the final hook, then selects and frees owned array
fields in reverse declaration order, then reclaims the slot. Each selection uses the
stable receiver handle after the hook. Constructor stores replace initially empty
array holders; subsequent stores release the old array. Ordinary reads borrow; explicit
`copy` duplicates live storage recursively. Four retained cases cover independent copies, nested
replacement, multiple fields, and final-hook access/replacement. A deliberately
removed generated release must be detected as a leak by the independent evaluator.

### Counted scalar holders

The eight `counted-` cases cover alias identity, replacement, returned holders,
method receivers, branch transfer, loop cleanup, reference replacement, and owned
array fields. They require no remaining objects and the specified final-hook
count. Deliberate missing-retain and missing-release graphs must be rejected.

A node's `counted` inspection flag exposes its nominal type's checked class role.
`Ref` reads a live handle and increments its count, producing an owning holder.
`Move` empties the source holder without a count update. `Unref` empties its operand
before decrementing; an empty holder is harmless. On zero, restore one destruction
hold before entering the generated body. The hook and field cleanup may balance
temporary retains against that hold. Reclamation requires exactly one remaining
reference and discards it directly. Recursive destruction and explicit counted
destruction are invalid. Ordinary slots have no count.
`Ref` is not a storage borrow; `Borrow` remains the non-owning address operation.

Counted value arguments and ordinary method receivers are caller-held snapshots.
After securing the result, release temporary inputs in reverse acquisition order.
Aggregate parameters borrow. Constructor and final-hook `self` are borrowed handles. Named field
receivers snapshot a handle without retaining, while computed receivers keep
their ordinary temporary ownership. This prevents field access in a final hook
from resurrecting its object. Array elements use the leaf ownership rules below.

### Object-array holders

Eight retained cases cover ordinary-object survival after removal, counted copies,
nested copies, removal, returns, push after reservation, element replacement, and
resize-to-zero. Arrays keep independent element storage; copying a counted leaf
retains its object, whereas copying an ordinary handle does not prolong lifetime.
Recursive release drops counted leaves through the same generated destruction
body. Element replacement releases the old holder before transferring the new one.

Non-nullable objects have no implicit default. Reserve adds no live elements;
push supplies one. Resize may shrink a direct object array, but growth must fail
with LYR011 before mutation. Nested-array growth may add empty subarrays. The
independent evaluator models this rule; the current positive inspection cases do
not themselves certify the IR-backed C diagnostic path; retained runtime graders
exercise that failure separately.

### Additional validation

Class operations preserve actual nominal identities. SelectField requires a value
handle of the field's owning class and the field's exact declared type. NewObject
must produce the selected class's instance type. DestroyObject receives that
class's value handle and returns unit. ReclaimObject receives receiver storage and
is permitted only inside the matching generated destruction function.

Constructor calls return unit. Ref and Unref require counted scalars. Extend
Move and its single consuming use to counted scalar transfers, not call
arguments. Constructor and finalizer self and generated destruction parameters
are borrowed. Ordinary aggregate arguments still borrow descriptors. Include
implicit releases and generated destruction in lifetime/effect analysis before
publishing any result. A first if-condition holder survives the selected arm;
a nested else-if condition holder is cleaned within its alternative. Capture
outgoing ownership before reverse acquisition-order cleanup at each exit.
