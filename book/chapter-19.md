# Chapter 19: Globals, Default Values, and Explicit Program Lifetime

## The existing model, with program-lived storage

This chapter extends existing vocabulary rather than adding a new ownership graph.
A package scope still owns each canonical `SemanticSymbol`. A global declaration
introduces a `Global` symbol with a resolved type and ordinary source visibility.
There is one binding regardless of how many functions or file-local aliases refer
to it. Packages do not become runtime objects.

An `IrKind.Global` node is a function-owned reference to that storage, not the
storage's owner. It carries the canonical semantic symbol through the existing
reciprocal symbol/IR relationship and produces an address. Returning from the
function destroys neither the global nor its current value. Ordinary reads,
copies, replacements, and explicit destruction continue to use the existing
ownership operations.

## Introduction

A public nullable logger is a reasonable shared binding. Requiring every function
to accept another parameter would not eliminate the shared state; it would merely
make its route longer. We want globals when the application genuinely has
program-lived state, without adding an invisible startup language.

That last boundary matters. A literal table often grows into validated data,
interned names, or linked objects. An ordinary initialization function can evolve
with those requirements. A declaration-time expression would instead require us
to define import execution order, initialization dependencies, and startup failure
handling. Here, the entry function makes those choices through ordinary calls.

## TL;DR

- Declare mutable global storage with `var name: Type`, optionally `pub`.
  There is no global `let`, inferred type, or initializer expression.
- Every global type must have a valid inert default. Initial state is valid storage,
  not a promise that the application is ready to use it.
- Scalars start at zero or false, nullable handles at null, and arrays empty.
  Tuples and structs default recursively. A named enum defaults to ordinal-zero
  variant only when that variant's payload is recursively defaultable.
- Nonnullable handles, storage borrows, and anonymous unions have no default.
  An empty array does not require its element type to have a default.
- Struct field-initializer expressions run during explicit construction, never
  during inert default initialization or array growth.
- Imports load declarations; ordinary calls initialize meaningful application
  state. Public globals obey the same module availability and package privacy
  rules as other declarations.
- There is no exit-time global release sweep. In-program replacement, local
  cleanup, explicit destruction, and ownership cascades still happen normally.

## Declare storage, not startup work

Keep the handwritten parser aligned with the parent PEG. Keep local declarations unchanged.
At top level, accept `var`, one name, a colon, and a type; reject an equals clause.
The resulting `Global` syntax has a name and annotation, plus visibility when
present, but no initializer child. Update tree fixtures as well as recognition
fixtures: accepting text does not prove the tree has the required shape.

Earlier parser fixtures sometimes wrapped expressions in top-level initialized
bindings. Move those expressions into function bodies. Do the same for negative
expression fixtures, or the new global restriction could reject the wrapper and
hide a broken expression parser.

During declaration collection, attach a global symbol through the existing package
scope operations and ordinary collision checks. Keep any collection worklist local;
do not create a second persistent global-name registry. A name can be visible before its type is ready.
For example, `var a: typeof(b)` can precede `var b: i32`. A type query does
not read the value of `b`, but it still needs the annotation. After checking
visibility, use `semantic_global_type` for both bare and qualified globals.
Follow the symbol to its own file and scope, not the referring file's aliases.
Reuse the signature states: resolve Pending on demand, diagnose reentry into
Active with LYC345 at the annotation, and reuse Complete. Restore Pending
before propagating a failed resolution. Provisional hints may still be absent.

Finish any pending annotations in the declaration pass. Check defaultability
only after collecting aggregate members: an incomplete struct can look empty
and wrongly pass even though it will contain a required handle. Enable nominal aggregate types at the type-reader boundary: primitive
success alone would otherwise conceal missing struct and enum admission.

## One predicate for inert defaults

Use `semantic_has_default` for both global admission and array default
growth. There must not be a special globals-only definition of a valid value.

Walk inline stored components with the `query_types` worklist marking canonical types. Scalars and nullable handles
terminate successfully. Arrays also terminate successfully: their default is an
empty descriptor, so no element is being constructed. Tuples recurse through their
components. Structs recurse through stored fields and reject storage-borrow fields.
For a named enum, inspect only the ordinal-zero variant's fields. A nondefaultable
inactive variant does not prevent that enum's default. Anonymous unions have no
selected default alternative; source ordering must not secretly choose one.

The visited mark bounds traversal of the type graph; it does not replace finite
layout validation. Likewise, defaultability does not broaden array element-storage
admission. A test can use an already admitted tuple-wrapped enum without claiming
that direct enum arrays have become supported.

A struct field with an explicit construction initializer of seven still becomes
zero in an inert default. Explicit construction omitting that field still evaluates
its initializer afresh. Test this distinction with an initializer that prints a
marker: explicit construction prints once, while growth and regrowth print nothing.

## Cleanup-empty is not a source default

Keep cleanup-empty storage and `_default()` distinct in generated C. A moved-from enum holder
can have an invalid tag that makes dropping it harmless. That holder is not a valid
observable default enum. Reusing it as one would expose invalid language state.

Emit `_default()` prototypes for defaultable aggregates. `emission_default`
selects the proper scalar, nullable, empty-array, or aggregate expression.
The generated record helper starts from cleanup-safe storage, initializes recursive
components, and publishes an enum's ordinal-zero tag after its payload is ready.
These helpers execute no user field-initializer expressions.

The native emitter uses zero for `NullHandle` and tests for zero on unwrap,
including in debug mode. Follow that representation, not the historical C#
debug sentinel. For an enum, zero is instead the cleanup-only tag. Initialize
`payload.v1` before setting `tag` to one. Even a record with no managed fields
can need a default helper: the first variant must be observable.

Array growth uses the same default expression before publishing the new length.
Only newly live elements need initialization. Reserve creates capacity, not values;
regrowth must reset dirty removed slots. Nondefaultable elements may still be
pushed explicitly or removed by shrinking; default growth retains `LYR011`.

## Select a global address, then reuse value operations

Add `Global` to the shared symbol and IR vocabulary. A global-address node has no
operands, has an address result, and names a live global symbol of exactly its type
in the same analysis. Existing relationship methods reject foreign-analysis links;
operation validation rejects missing, nonglobal, or type-mismatched symbols.

In storage selection, recognize a resolved global before local storage lookup
or member-field selection. Create an address node linked through the symbol's
relationship operation. Do not register that address as a local owning temporary.
Ordinary aggregate reads borrow the selected storage; an explicit `copy` creates
independent storage. Counted scalar value holders retain their ordinary ownership
rules. Assignment selects its destination before evaluating the right-hand side
and uses ordinary replacement cleanup. The global remains the owner of its stored
aggregate; borrowing it does not create another owner or prolong its backing storage.

### Transfer into global storage without reviving old aliases

Use the whole-local owner-transfer rule introduced with aggregate ownership: an
eligible exact-type whole-local owner may supply a consuming assignment into a
global without a deep copy. The global destination is not itself a consumable
local. A borrowed or projected source still requires an explicit copy when an
independent owned value is needed. Capture the selected value and empty the source
holder before later cleanup can release it; empty cleanup storage is not an
initialized source value.

Unlike a return, this assignment can continue executing in the same function.
Track source availability through branches and loops. A transfer consumes the
whole local, assignment can restore its availability, and a join admits a later
read only when the local is available on every incoming path. Compute loop
availability to a fixed point before reporting diagnostics, including the normal
backedge and the failed test, after any mandatory prefix. Reinitializing the local does not revive references
into its old storage. A transfer preserves existing interior references to the
moved payload, but their validity now depends on the destination owner's lifetime;
replacing that global can invalidate them. Revalidate those aliases using the
existing lifetime rules.

Consider three different uses of the same name:

```lyric
var saved: [[i32]]
func keep() {
    let path = [[4i32]]
    let view = path
    let row = path[0]
    saved = (path)
    path = [[9i32]]
    assert(row[0] == 4i32)
}
```

`semantic_transferable` looks through the parentheses. It finds a whole
local owner, not a borrow. In `FinishStore` select that holder directly for
the move. Staging a copy first would also produce a move in the IR, but
would allocate another backing. `saved = copy path` explicitly requests that
expense and leaves `path` readable.

1. Before the second assignment, reading `path` would be LYC307. A whole
   store may select an unavailable destination but must check its right side
   normally: `path = copy path` cannot restore it. Check arguments, indexed
   places and a second transfer too. A declaration inside a loop starts fresh
   each time it executes; an outer declaration does not.
2. `view` borrowed the local descriptor. Invalidate that depth-zero selection
   at Move, even if a later store restores `path`. Using `view` then is LYC326.
   Ordinary replacement alone does not end the descriptor's lifetime.
3. `row` crossed into backing storage. Its address hasn't changed. Replacing
   `path` after transfer leaves it alone. Replacing `saved` before the assertion
   would make the use stale, even if the replacement happens inside a helper.

Keep the original operand path for depth. For an evaluated selection also
track whether the local or the global under examination may own the backing.
Start at the first index or traversal range; derived addresses inherit those
facts. Transfer local dependence at Store **after** invalidating the old global
contents, or that invalidation will kill the incoming row. Join possibilities
with OR in the existing storage frames and converge on backedges. Check deferred
call obligations against the current owner before applying the call's effects.

`ir_local_storage` runs one walk per distinct transfer destination when the
function can select interior storage. This trades repeated walks for two flags
per selection rather than copying target lists at each join. Mark the active
and completed destinations separately on their symbols; clear both on every
exit, including errors. Without a transfer or interior selection, one walk
suffices. Arena order can establish that an operation exists, never when it
executes. Only the structured walk supplies that order.

## Qualification and output

Package qualification is syntax, not a runtime receiver. Resolve `package.name`
through Chapter 18's access resolver before ordinary field checking. A recognized
but inaccessible package member must report denial, not fall back to object access.
Apply that distinction consistently in checking, provisional type hints, lowering,
and lifetime storage selection. Bare-name support alone misses qualified writes
and nullable comparisons whose expected type comes from a global field.

Use `emission_globals` to walk source declarations in order,
including unused globals. Include their types in aggregate layout/helper discovery.
Emit one private C storage variable per binding and initialize it with
`emission_default` before invoking the Lyric entry function. This is inert setup,
not an ordering contract for user initialization expressions.

The emitter distinguishes a raw pointer name from its dereferenced storage
expression. Assign the global address to the pointer name; loads and stores then
use the existing address-result convention. Assigning through the dereferenced
expression at this point would write a pointer into the value instead.

## Calls must preserve global lifetime effects

A stable global binding does not make the storage reachable through its value
stable. A helper can replace a global array or destroy an object held by a global,
invalidating a caller's outstanding element or field borrow.

Reuse canonical symbol roots in lifetime analysis. Export global mutations into
function summaries alongside existing formal and field effects. Call substitution
keeps an unmapped global root unchanged; it must not reconstruct it from a name or
map it to an unrelated argument. The existing fixed-point process propagates these
effects through forwarded and recursive calls.

A symbol can have several address nodes even in one function. Follow its
`ir_users` within that function rather than invalidating only one address.

Mutation summaries alone are insufficient. A helper may accept a reference parameter,
replace a global, and then use the parameter. Within that helper, the two roots may
or may not alias. Preserve a deferred alias obligation for formal/global pairs at
both obligation creation and summary export. At the caller, substitute the actual
argument and check the existing target/depth rules. Passing a reference into that
global must reject a stale use; passing unrelated local storage must remain valid.

For example, this helper replaces the global before using its reference parameter:

```lyric
var values:[i32]
func inspect(var element:i32) {
    values = [9i32]
    assert(element == 4i32)
}
```

A caller with `var local = 4i32` can call `inspect(local)`: replacing `values`
does not invalidate `local`. But after `values = [4i32]`, a call to
`inspect(values[0u64])` must be rejected. The reference selects the old array's
actual element before the call; replacing the global drops that backing storage.
The helper's later read cannot be repaired by finding a new element at the same
index. Its deferred obligation becomes a concrete conflict when the argument is
substituted. The public graders retain both the unrelated-storage control and the
aliasing rejection, so a blanket prohibition cannot pass as the solution.

Do not turn these rules into a ban on mutation while any reference exists. Last
possible use remains the boundary. A borrow consumed before replacement or destruction
can be valid. Use the operand's origin for the location, falling back to the operation's
origin. Pair it with `semantic_site_source` using the implementation file
as fallback. A separate contract can be in a different file; its path with
the body's line number may not even name an existing line.

Negative safety graders compile only and require the intended located
`LYC326`; a crash, parser error, or unrelated rejection proves nothing about lifetime.

## Program lifetime is explicit

Ordinary calls establish useful application state in entry-controlled order. A
nullable global may remain null until initialization succeeds. Cross-package callers
need both declaration availability and public access; an alias grants neither.

Replacing a counted global releases its previous value normally. If that was its
last owner, its final hook runs during the replacement. A second object left in the
global at return is not released by a generated exit sweep. Test those two events
separately with exact output: observing replacement cleanup must not be mistaken for
proof of shutdown cleanup, and deliberately absent shutdown cleanup is not a leak
freedom claim.

Applications may explicitly destroy roots when they need those effects. They are
not required to run a compiler-invented shutdown phase. Operating-system reclamation
at process exit does not promise application-level buffered-output flushing.

## Exercises and verification boundary

The Chapter 19 grader inventory is `graders/ch18/README.md`; it records commands,
mode options, comparison contracts, and retained cases. The implementation must pass
those checks and the applicable retained checks from earlier chapters.

Chapter 10's four historical blanket struct-default rejections are chapter-only.
Its `array_defaults.py --chapter-only` command preserves that earlier milestone;
the default runner retains the eight permanent checks. Do not require those four
historical restrictions of a Chapter 19 implementation. Chapter 19 instead retains
positive plain, empty, nested, and construction-initializer struct cases.

Implement the parser, canonical declaration/type admission, recursive defaults,
global address lowering/emission, and lifetime propagation described above. Keep
the same canonical symbol through unqualified and qualified access. Include the
validator contract, not just a working C example.

Follow the [native grader commands](../graders/ch18/README.md) for each
compiler build. In the disposable IR observer, validate a real program, then
remove the global link, substitute a function symbol and mismatch the type
in separate trials. Detach before trying a foreign symbol: an occupied
endpoint could otherwise mask the missing analysis check. Use two analyses
sharing canonical types, check both endpoints after refusal, restore the
original link and validate again. Python compares the six observations.

The transfer checks now live with this chapter. Distinguish execution from
allocation evidence: compare named and grouped transfers to fresh storage,
then check the extra allocation for explicit copy. Compile lifetime negatives
only. The two default-growth traps instead execute initialized programs and
require the specified LYR011. Neither kind of test passes on an arbitrary crash.

## Take it for a Spin

From Edition 2, use an absolute path to your built native candidate and
an available `cc`. Do not substitute an installed compiler.

```sh
set -eu
candidate=${compiler:?set compiler to the absolute candidate path}
work=$(mktemp -d)
cat > "$work/state.ly" <<'LYRIC'
var total:i32
func initialize() { total = 3i32 }
func add(amount:i32) { total = total + amount }
func main() {
    assert(total == 0i32)
    print("inert zero\n")
    initialize()
    add(4i32)
    assert(total == 7i32)
    print("initialized seven\n")
}
LYRIC
"$candidate" "$work/state.ly" -o "$work/state"
```

Compilation should exit successfully without output. It has not run the program.
Now execute it separately:

```sh
"$work/state"
```

Expect exactly these lines and exit zero:

```text
inert zero
initialized seven
```

The first assertion runs before application initialization. The second proves
that two ordinary functions update the same global binding. Neither import order
nor a declaration initializer determines the application's meaningful state.

Clean up only the directory created above:

```sh
rm -rf "$work"
```
