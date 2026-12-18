# Chapter 26 — Transferring Local Ownership

## Introduction

This chapter checks the integration of local ownership transfer already taught
with aggregate returns and global replacement. Historically, the explicit-copy
repair left a costly boundary: returning a named array required `copy`, even when
the function was finished with it. Edition 2 teaches eligible local-owner transfer
at its construction points; do not recreate that temporary restriction.

Unlike a return, assignment into a whole global variable lets execution continue.
Chapter 19 therefore introduces source availability across branches and loop
backedges alongside global transfer. Audit that analysis together with alias
expiry, ownership selection, and cleanup here.

In Edition 1, the implementation, published focused matrix, and retained checks
passed; the single code and text reviews completed, and Bill accepted the chapter
and walkthrough. No Chapter 26 reconstruction trial was claimed. Those receipts
do not verify an Edition 2 implementation or human walkthrough.

## TL;DR

- At an owning return or whole-global replacement, an exact-type, whole named
  local aggregate owner transfers implicitly. Parentheses do not change this.
- Fresh expressions already supply owned values. `copy value` supplies an
  independent aggregate value and preserves the source.
- Borrowed parameters, local aliases, fields, indexed elements, and globals are
  not eligible sources for implicit consumption. Use explicit copy where legal.
- Transfer consumes the source unconditionally. A later use is an error, never a
  request to silently change the earlier transfer into a copy.
- Whole-local assignment can initialize the consumed name again. Reading,
  borrowing, indexing, or modifying an element cannot do so. Every reaching path
  must initialize it before use, including paths through loop backedges.
- Old aliases do not retarget to the destination or revive after reinitialization.
- Existing cleanup and contained-reference safety rules still apply.

There is no new runtime owner type, shared aggregate backing, reference count for
array identity, or `move` keyword. Audit which existing storage
operation the checked source selects.

## Owners, aliases, and owning boundaries

A fresh array, struct, or tuple local owns its aggregate storage. A default binding
to existing aggregate storage is instead a fixed-target alias, as the earlier
aggregate construction teaches and Chapter 25 audits. Scalar and object-handle value behavior is unchanged.

```lyric
var global_path: [u8]

func publish() {
    let path = [47u8, 116u8, 109u8, 112u8]
    global_path = path
    // path is consumed here. Reading or borrowing it is an error.
}
```

The global receives ownership; the local's later cleanup must not free the same
backing storage. Replacing an already populated global releases its old value in
the normal way. Globals still have no implicit shutdown sweep.

Use `global_path = copy path` when both values must remain available. That is an
explicit cost decision, not a fallback chosen from later control flow.

The eligibility rule is deliberately small. Strip grouping from the source and
require a whole name resolving to a non-reference local, with the exact boundary
type. A field inside an owning struct is not a whole local. Neither is an array
element. A local alias remains borrowed even when its spelling looks like an
ordinary variable. A global is not a consumable local owner.

Preserve normal type admission before selecting transfer. A conversion that wraps
an array into another value is not permission to treat the array's storage as the
wrapper's storage. Preserve the stronger prohibition on borrowed-reference
results before reporting an explicit-copy requirement.

## Carry one checked decision into later phases

The C# checker records `SemanticFact.TransfersOwnership` on the outer
operand. Edition 2 uses the ownership fact already on the bound symbol.
After type checking, `semantic_transferable` in `src/semantics/bodies.ly`
asks whether a name's symbol `owns_aggregate`. For other expressions it
asks `semantic_fresh_aggregate`. A grouped name must identify the same
holder. A borrowed alias has a name too, but not the ownership bit.
Reject other existing storage with the explicit-copy diagnostic.

Qualification does not change a global's identity. `state.saved` must resolve to
the same canonical global symbol used by the ordinary assignment logic. Do not
invent a second qualified-global transfer path.

## Audit continuing execution against Chapter 19

The [global transfer lesson](chapter-19.md#transfer-into-global-storage-without-reviving-old-aliases)
already established availability at joins and loop backedges. Preserve that
analysis as you review returns. A cleanup holder, a readable source and a
valid previously selected address answer three different questions. A move
empties the holder without running the transferred value's finalizers. A new
whole store restores the source, not an expired descriptor alias. An interior
row follows the moved backing and can expire when the new owner replaces it.
Retain the relocated checks in `graders/ch18` rather than creating another
transfer suite here.

## Select the owner before emitting the existing transfer

The old lowering path read a named aggregate as an owned value, recursively
copying it, and then moved that copy into the return result. Seeing an IR move was
therefore not evidence of copy elimination.

In `src/ir/lowering.ly`, `ir_return_value` wraps and protects the result,
then moves owned contents **before** `ir_cleanup` and `ir_end`. A field
default supplied by address instead needs a staged copy. At a global store,
skip the usual staged address copy only for a `Local` whose symbol owns the
aggregate. Other address sources still need independent storage; even a
self-assignment must secure the incoming contents before release. An explicit
`copy` has already produced its own value. Plain inline values with no owned
contents have no backing allocation to eliminate.

The existing transfer empties the source before later cleanup can release it
again. `Store` transfers the incoming value before releasing the destination's
old contents. Preserve that ordering and preserve old-value finalizer effects.
Do not add a parallel move emitter or bypass ordinary typed cleanup.

### A fresh address is not an empty destination

In `src/ir/effects.ly`, `ir_occupancy` must treat `Global` as potentially
occupied even though it produces an address rather than a field place. A
previous call may have left the last counted reference in that slot. Moving
the incoming owner empties the source, not the old destination. Include the
old value's possible release effects when checking the store: a finalizer can
destroy an object whose handle the caller plans to use next. Missing this
case made `global-replacement-cleanup` compile instead of reporting `LYC330`.
Do not execute the invalid client.

## Keep unrelated storage contracts intact

Native indexed aggregate reads remain detached values, not managed borrowing
sources. Package qualification is not a runtime receiver. In particular,
`ObserveArray` must establish an actual receiver fact before following the inline
struct or tuple projection branch. A package-qualified global has no such receiver;
let it reach canonical-symbol selection instead. The qualified-global regression
exposed a null assumption here; fixing the guard preserved the language contract
rather than changing the fixture's expected value.

## Verification and exercises

Audit admission, graph consumption/reset checks, alias expiry, and lowering
as separate checked steps. Preserve the purpose of the original negative baseline:
an obsolete explicit-copy refusal must not mask a missing use-after-transfer
check. Test successful reinitialization as well as refusals so an implementation
which rejects every loop cannot pass.

Use the public commands and comparison contracts in
[`graders/ch25/README.md`](../graders/ch25/README.md). These checks are retained:
return and global behavior, source restrictions, consumption through branches and
loops, finalizer hazards, and differential allocation. The allocation checks
instrument real generated-C allocator calls at both optimization levels. They are
not timing, process-memory, or universal leak-freedom measurements.

Cleanup hazards are compile-only. Require the intended located lifetime diagnostic;
a parser failure, crash, unrelated rejection, or arbitrary nonzero exit is not a
pass. Successful counted-leaf tests separately verify that transferring the source
does not finalize its leaves early, while replacing the destination does release
its former leaves.

Run retained earlier checks as well. Historically, Chapter 26 replaced exactly
two Chapter 25 ownership-boundary expectations: returning a local owner and
assigning a local owner into a global became successful cases. Edition 2 teaches
those rules earlier; reconcile the copied fixtures at their chapter entry, retaining
their purposes. Borrowed and projected source refusals remain. Do not broadly
weaken the old grader to accommodate the migration.

## Take it for a Spin

Use a built native compiler with its adjacent library, Bash and the local C
compiler. Substitute the absolute executable path. The program clears its global.

```bash
set -euo pipefail
compiler=/absolute/path/to/lyric
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.ly" <<'LYRIC'
var saved: [u8]

func make_path() -> [u8] {
    let path = [47u8, 116u8, 109u8, 112u8]
    return path
}

func main() {
    let path = make_path()
    let snapshot = copy path
    saved = path
    // path is consumed. Only whole-local initialization may restore its use.
    path = [9u8]
    let current = path
    current[0] = 8u8
    assert(path[0] == 8u8)
    assert(saved[0] == 47u8)
    assert(snapshot[0] == 47u8)
    saved[0] = 33u8
    assert(snapshot[0] == 47u8)
    saved = []
    println("transfer, copy, and reinitialization passed")
}
LYRIC
"$compiler" "$work/main.ly" -o "$work/demo"
"$work/demo" > "$work/actual.txt"
printf 'transfer, copy, and reinitialization passed\n' > "$work/expected.txt"
cmp "$work/expected.txt" "$work/actual.txt"
cat "$work/actual.txt"
```

The exact one-line comparison and assertions must succeed. This walkthrough is
separate from the graders and from human acceptance. It demonstrates behavior,
not allocation counts or speed.
