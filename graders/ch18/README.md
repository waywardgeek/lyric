# Chapter 19 graders (directory ch18)

## Retained syntax checks

`syntax.json` contains 15 retained recognition cases. They require typed mutable
`var name: Type` globals, optional `pub`, and reject initializer expressions,
immutable globals, missing types, and patterns. Local initialized bindings remain
valid. Recognition is not proof that global storage or defaultability checking
works; the focused storage/default graders below test those separate increments.

From Edition 2, set `compiler` to the absolute native executable and `OPT`
to its build level (0 or 2). Repeat with both builds. Export the same pinned
bootstrap settings used by `build.sh` for the disposable IR observer.

```sh
set -eu
export OPT
export LYRIC_CANDIDATE_ROOT="$(cd .. && pwd)"
export NODE_PATH="$PWD/../tools/peg/node_modules"
export LYRIC_LEXER_COMMAND="$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$compiler")"
python3 graders/ch03/recognition.py --fixtures graders/ch18/syntax.json -- "$compiler"
python3 graders/ch03/trees.py "$compiler"
python3 graders/ch03/recognition.py -- "$compiler"
node tools/peg/test.mjs graders/ch18/syntax.json
node tools/peg/test.mjs graders/ch03/cases.json
node tools/peg/test.mjs
```

Peggy uses the candidate lexer and installed local dependencies;
it is independent parsing, not
independent lexing. No download is part of these commands. The existing public
recognition harness defines the exact acceptance and located LYC201 rejection
protocol; crashes and unrelated errors are not expected rejections. The tree
suite checks the public global's name, annotation, visibility, and absent initializer.

All listed checks must pass. Also run the storage checks below. Existing expression fixtures formerly wrapped in top-level `let` now run
inside functions, preserving their positive and negative expression requirements.

## Inert defaults through array growth (retained)

Run from the repository root, supplying the candidate compiler command:

```sh
python3 graders/ch18/defaults.py "$compiler"
python3 graders/ch18/defaults.py --soa "$compiler"
python3 graders/ch18/defaults.py --debug "$compiler"
python3 graders/ch18/defaults.py --soa --debug "$compiler"
```

Prerequisite: an existing C compiler (`cc`). This reuses the public Chapter 10
emitted-C harness at both `-O0` and `-O2`. Six successful cases require exit zero,
exact stdout and empty stderr. Two runtime rejection cases require exit one,
empty stdout and a located `LYR011: array element has no default value` with the
expected main call trace. A crash or arbitrary nonzero exit does not pass.

Stable case identifiers are in `defaults.py`; all eight are retained. They cover
recursive nullable/array field defaults, plain/empty/tuple-contained structs,
construction defaults versus inert struct defaults (an effectful initializer runs
only during explicit construction), dirty-slot regrowth, a defaultable first enum variant with a
nondefaultable inactive variant, anonymous-union nondefaultability, and a
nondefaultable first enum payload. Enum cases use the supported tuple-aggregate
array path. They do not certify direct enum/anonymous-union array admission or
global storage execution. Runtime-debug handles retain their existing identity
representation; the observable default is null, not a requirement to zero debug
identity bytes.

The positive struct cases replace four historical Chapter-10-only rejection
checks, with Bill's approval of the Chapter 18 contract transition. Chapter 10's
`array_defaults.py --chapter-only` retains those original milestone expectations;
its default cumulative mode runs only the eight permanent checks. Do not run the
historical struct rejections as acceptance requirements for a Chapter 19 compiler.

## Global storage and effects (retained)

Run `globals.py` in the same four modes as `defaults.py`:

```sh
python3 graders/ch18/global_declarations.py "$compiler"
python3 graders/ch18/globals.py "$compiler"
python3 graders/ch18/global_modules.py "$compiler"
python3 graders/ch18/global_native.py .
```

All named cases are retained. Declaration checking has ten cases: scalar, array, tuple, nullable handle,
empty array of nondefaultable elements, both enum-first-payload boundaries, and
rejections for anonymous unions, nonnullable handles, and inline structs holding
them. Global storage
has six execution cases, each checked at C -O0 and -O2 with exact stdout, empty
stderr and exit zero; four unsafe borrow cases request emission only and require
exit 1, empty stdout and a located LYC326 diagnostic. No rejected case is executed.
The module grader checks shared public storage/alias access and private denial.
The IR observer checks six real validation/relationship outcomes, using an offline
build and Python-owned expectations. These focused checks do not replace retained
cross-call safety checks or the cumulative suite. No implicit exit-finalizer test
is a general leak-freedom claim.

## Global object and qualified lifetime (retained)

```sh
python3 graders/ch18/global_safety.py "$compiler"
```

Ten check-only cases cover direct/forwarded global-held object destruction,
reference-parameter aliasing, and local/helper counted-final-hook destruction,
with last-use controls. The reused Chapter 14 runner retains its historical
chapter label in the summary; the ten named fixtures are Chapter 19 checks. Rejections require the exact
located LYC326 diagnostic; no unsafe program executes. `global_modules.py` also
checks qualified array replacement before/after borrow use. Repeat with both builds.
These bounded checks do not claim arbitrary destructor-cascade coverage.

## Continuing after a transfer (Edition 2 Chapter 19)

Run `python3 graders/ch18/global_rejections.py "$compiler"` with each native
compiler. The sixteen check-only cases distinguish unavailable owners (LYC307),
stale aliases (LYC326) and borrowed sources requiring explicit copy (LYC306).
The writable alias now uses ordinary binding; the read-only selection passes the
source to a `const` parameter. Neither needs a reference marker.

Run `python3 graders/ch18/transfers.py "$compiler"` and
`python3 graders/ch18/global_allocations.py "$compiler"` in all four runtime
modes (before the compiler path supply neither flag, `--soa`, `--debug`, or both). The twelve execution
cases compare exact output at both C optimization levels. The five allocation
inputs compare real generated allocator calls, not RSS: transferring a named or
grouped owner must cost no more than the fresh control under the observer's
exact comparison. Explicit copy needs independent storage. The programs clear
the global explicitly to check balance without assuming a shutdown sweep.
