# Chapter 10 graders — under development

The retained suite covers canonical types, tuples, structs, array-growth defaults,
and the storage boundary while preserving earlier chapters. Chapter 10 teaching,
independent review, reconstruction, and human acceptance remain unfinished; passing
these graders alone does not complete the chapter.

From `edition-2`, using Python 3 and an already built compiler:

```sh
python3 graders/ch10/canonical.py build/O2/lyric
python3 graders/ch10/canonical.py --selfcheck
```

The first command accepts an independently supplied compiler command as its
remaining arguments. Each invocation adds `--inspect-ir FILE`. No compiler source
or private diagnostic probe is imported. The implementation must retain earlier
inspection modes and all applicable retained checks through Chapter 9.

## Additive canonical inspection contract

`lyric-ir-1` retains existing fields and readable node `type` strings. Every node
also supplies `typeId`, null exactly when `type` is null. A top-level `types` array
contains exactly the referenced canonical types and their transitive components.
IDs are document-local integers, not persistent model state; order and numeric
values are unrestricted. Serialize actual canonical identities, not types rebuilt
or deduplicated by display name for inspection.

Every type record has `id`, `kind`, `name`, `scalar`, `elementTypeId`, and `classId`.
Records also have `componentTypeIds`, an ordered list (empty for non-tuples).
For the current slice:

- `Scalar`: `scalar` is its ScalarKind spelling (for example `I32`), with null
  element and class links.
- `Array`: `elementTypeId` names the canonical element; scalar/class are null.
- `Nominal`: `classId` is the actual declaration's document-local symbol ID,
  using the same identity mapping as functions/nodes; scalar/element are null.

- `Tuple`: `componentTypeIds` contains the ordered canonical component IDs,
  including repeated occurrences; scalar/element/class are null. Tuple identity
  is the complete ordered sequence, not its display name or an unordered set.

Later retained runs also admit `Nullable` and `NativePointer` records with a
canonical `elementTypeId`, null scalar/class links, and no tuple components.
Native pointers are identified by kind and pointee identity, not their display
name; following their pointee contributes to the reachable type graph.

Complete keys are unique. Two different nominal declarations remain distinct;
array and native-pointer identity use element identity. A nominal type record's
`classId` identifies its declaration, including value and opaque declarations.
A node's `classId`, however, identifies only an actual class (including through
arrays), not every nominal declaration. The observer derives class identities
from emitted `Destruction` functions' `ownerClass` IDs rather than whitelisting
standard-library type names. Type records' `classId` remains nonnull only for the
nominal record itself.

## Comparison and inventory

All five cases below are **retained**. Positive cases require exit 0, empty stderr,
and one JSON document on stdout satisfying the structural/link assertions and
fixture-specific expected types. JSON formatting and record ordering are ignored;
no type-name normalization is permitted. Python text capture uses universal-newline
translation. Each process has a 60-second limit; timeout/crash is failure.

- `canonical-scalars`: reuse across functions and distinct integer types.
- `canonical-arrays`: nested element links and reuse of scalar/array components.
- `canonical-nominal-growth`: 100 distinct nominal declarations, retaining their
  distinct identities across table growth in this implementation.
- `canonical-tuples`: repeated component identities, nested tuples, and distinct
  identities for different component orders.
- `canonical-invalid-source`: unknown call must exit 1 with a located LYC301
  diagnostic on stderr and empty stdout. Arbitrary rejection does not pass.

The selfcheck must reject 24 synthetic corrupt documents covering identity/link
defects, missing or null component lists, invalid ID representations, and nominal
class/value distinctions. Three pointer-specific controls reject a dangling
pointee, duplicate canonical pointer identity, and an illegal component list.
The valid pointer fixture must pass first. The selfcheck is not a compiler case. Public output exposes identity relationships but cannot prove the internal
lookup algorithm, pointer equality, collision handling, or lifecycle invariants.
Those remain implementation review obligations; development-only model probes
provide additional evidence and are not retained reconstruction graders.


## Tuple execution slice

```sh
python3 graders/ch10/tuples.py build/O2/lyric
```

Requires Python 3 and a C11 compiler (`CC`, default `clang`). Each of the twenty-two
retained positive fixtures must emit C with exit 0 and empty stderr; the generated
C must compile at both `-O0` and `-O2` and execute with exit 0, exact expected stdout
bytes, and empty stderr. No newline normalization is allowed. Each subprocess has
a 30-second timeout. Twenty-six retained negative fixtures require exit 1, empty stdout,
and the fixture-specified located diagnostic (`LYC301`, `LYC302`, `LYC304`, `LYC308`, `LYC326`, `LYC330`, or `LYC334`) on stderr; a crash or unrelated rejection fails.
The fixture identifiers and complete inputs are public in `tuples.py`.

These checks run in both native compiler builds (see [Section 8](../../book/chapter-10.md#8-exercises-and-completion-checks)). The current
source slice supports scalars, nested tuples, owned array contents, ordinary and
counted class handles, and writable component borrows. Checks cover independent
array copies, counted finalization, saved object identities across later arguments
and cleanup, and rejection of self-finalization hidden inside a tuple. Destructuring checks
cover nested and singleton patterns, one initializer evaluation, mutable versus
immutable bindings, independent array copies, immediate discard cleanup, retained
counted leaves, cleanup invalidation of named leaves, and duplicate/hidden names.

Struct and storage checks are described below. Tuple array-growth
defaults exist exactly when every component has a default; structs never have
implicit array-growth defaults, even when their fields declare defaults.
Cleanup-safe internal empty holders do not imply public defaults.

## Struct declarations and finite layout

Run `python3 graders/ch10/structs.py COMPILER [ARG ...]` from `edition-2` (for example, supply `build/O2/lyric`).
All 20 named cases in that file are retained and run with both native builds.
They invoke `--check-library`: success requires exit 0 and empty stdout/stderr;
failure requires exit 1, empty stdout, and one correctly located diagnostic
with the expected code. `LYC341` rejects infinite inline struct layouts;
`LYC302` rejects duplicate declarations. Crashes are failures, not rejections.

Names are registered before field resolution, and all fields are resolved
before layout validation. Inline struct/tuple cycles are invalid; array
backing storage and class handles do not contribute recursively to inline size.
Every struct is checked, including one reached only through an array.
This declaration suite also checks inline method signatures and bodies. It does
not by itself establish execution or the storage restriction; the value suite
below exercises construction, defaults, and method execution.

## Struct values and explicit field defaults

```sh
python3 graders/ch10/struct_values.py build/O2/lyric
```

All named cases in `struct_values.py` are retained and run with both native builds.
The runner shares the tuple suite's process harness, not its fixtures. It requires
Python 3 and a C11 compiler (`CC`, default `clang`). Positive cases require successful
C emission with empty stderr, then successful C compilation and execution at both
`-O0` and `-O2`, with exact expected stdout bytes and empty stderr. Negative cases
require checker exit 1, empty stdout, and the specified located diagnostic; a crash,
timeout, or unrelated error is not an intended rejection. Each subprocess has a
30-second limit. Fixture names, inputs, expected bytes, and diagnostic codes are
public in that file.

Coverage includes nominal field matching, written-order snapshots, independent
owned copies, mutable versus immutable field storage, parameters and returned
values, references to caller storage, counted finalization, and stale-handle or
borrow rejection across replacement and cleanup. Named construction supplies every
field unless that field declares an explicit default. Supplied expressions execute
left-to-right as written; omitted defaults then execute in declaration order.
Each omitted default is evaluated afresh, while a supplied field skips its default.
Defaults resolve in declaration scope, without sibling fields, partial self, or
caller locals. Every declared default is type-checked even when overridden.
Default calls participate in transitive destruction and borrow-invalidation checks;
conditional defaults also preserve returned ownership through local cleanup.

Method checks cover borrowed receivers and explicit copies, `var self`, static
calls, receiver snapshots, and later-argument borrow invalidation. The stable
`struct-method-no-autoborrow` case now refuses `(copy p).set(2)` with `LYC327`:
a temporary cannot stand in for the existing writable slot required by `var self`.
The former missing-marker refusal (`LYC325`) no longer applies: `p.set(2)` is
the correct way to update the caller’s `p`. Separate
qualified bodies match the original member by canonical parameter/result types,
reference modes, and receiver status. Parameter names must match exactly.
Both declarations and bodies obey no-shadowing.
All signatures must match exactly; there is one callable, not a wrapper or a new
overload. `LYC342` rejects missing, duplicate, undeclared, or mismatched bodies.
These fixtures place declarations and bodies in one input file; they do not
establish configured multi-file package support.

Array-growth defaults and stored-reference refusals have separate retained
suites below; the struct-value suite alone does not establish those behaviors.


## Aggregate array-growth defaults

From `edition-2`, after building the supplied implementation:

```sh
python3 graders/ch10/array_defaults.py build/O2/lyric
```

Requires Python 3 and a C11 compiler (`CC`, default `clang`); no downloads. The
eight permanent fixture identifiers in `array_defaults.py` are **retained**;
run these for O0 and O2. The default command above runs
only these retained cases: six successful executions and two runtime rejections.

Four identifiers are **chapter-only**: `default-struct-forbidden`,
`default-declared-initializers-forbidden`, `default-empty-struct-forbidden`, and
`default-tuple-struct-forbidden`. They verify Chapter 10's temporary restriction
on struct growth. Chapter 18 deliberately replaces that restriction with recursive
inert defaults and positive counterparts in `graders/ch18/defaults.py`; it does
not run these four historical rejections against the later compiler. To complete
Chapter 10, include both retained and chapter-only cases:

```sh
python3 graders/ch10/array_defaults.py --chapter-only build/O2/lyric
```

Each selected fixture is emitted in safe and unsafe mode, compiled at both `-O0`
and `-O2`, and run with a 30-second limit per subprocess. Emission requires exit 0
and empty stderr; C compilation requires exit 0. Successful fixtures require
exit 0, exact stdout bytes, and empty stderr. Runtime rejection fixtures require
exit 1, empty stdout, and exactly the JSON-quoted source pathname, positive line
and column, `runtime error LYR011: array element has no default value`, and the sole
`main` frame. No normalization, crash, arbitrary failure, or unrelated diagnostic
passes. The shared runner reports both kinds as execution cases.

At this chapter's milestone, tuples default recursively, array components default
to empty, and structs do not default for array growth. Chapter 18 admits recursively
defaultable structs, including empty structs, without running field-initializer
expressions. Nonnullable handles continue to prevent a containing tuple from
defaulting. Unsafe mode does not waive initialization requirements.

The cases cover nested scalar tuples, shrink/regrowth over dirty slots, owned
array components, the empty-array boundary, reserve/push/no-growth/shrink controls,
and rejection of structs and handle-bearing tuples. The effectful-default fixture
is chapter-only and ensures a refused growth does not invoke a struct field initializer.
Chapter 18 instead checks that admitted inert growth does not invoke it. These
checks are not an allocation-leak or sanitizer proof.


## Struct storage and parameter borrowing

Run `python3 graders/ch10/borrowed_structs.py COMPILER [ARG ...]` using the tuple runner's invocation and comparison rules. The filename stays stable. The former 20 execution and 23 rejection fixtures described a superseded language that permitted stored aliases. They are retired, not passing evidence for this revision.

`borrow-struct-parameter` requires a helper to update both a nested point and an array in caller storage without changing a prior copy. Require exact `ok` output at native O0 and O2. Seven `stored-ref-` cases (scalar, readonly, array, recursive, tuple, element and default) require a located `LYC343`, exit 1 and empty stdout even though no holder is constructed. A later lifetime error or a parser failure is not a substitute.

## Class-stored aggregate bootstrap regression

`class_struct_fields.py` protects struct-valued class storage: nested selection,
explicit-copy independence, recursive array/counted payload cleanup, and preserved
unmanaged-storage and definite-initialization refusals. It uses the tuple harness:
exact stdout, empty stderr, exit zero at native `-O0` and `-O2`; refusals require
the intended diagnostic and no emitted C. Run from `edition-2`:

```sh
python3 graders/ch10/class_struct_fields.py "$DOTNET" "$LYRIC_BOOTSTRAP"
```

This is retained bootstrap repair coverage, not a new Chapter 2 student gate.
Its counted-value and relationship cases require later capabilities; do not impose
the complete script on a Chapter 10-only candidate. The contributed-field case
checks required initialization refusal, not successful contributed-field execution.
