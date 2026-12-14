# Chapter 12 public checks

Run from `edition-2` after building the native compilers. All cases are retained. The public runners accept the compiler command, not a build directory.

```sh
set -eu
for compiler in build/O0/lyric build/O2/lyric; do
    python3 graders/ch03/recognition.py --fixtures graders/ch12/multi-class-syntax.json -- "$compiler"
    for suite in nullable_handles object_fields multi_class list_refusals; do
        python3 "graders/ch12/$suite.py" "$compiler"
    done
done
LYRIC_CANDIDATE_ROOT="$(cd .. && pwd)" LYRIC_LEXER_COMMAND='["build/O0/lyric"]' \
NODE_PATH="$(cd ../tools/peg/node_modules && pwd)" \
node tools/peg/test.mjs graders/ch12/multi-class-syntax.json
```

Use the installed Node and Peggy setup. The same 18 syntax cases exercise handwritten recognition and PEG separately. PEG uses real lexer tokens, not the handwritten parser. Recognition checks the public tree schema and located syntax refusals. Neither proves semantic admission.

## Binding and storage execution contracts

The multi-class runner checks 18 executions and 16 semantic refusals. Exercise flat and labeled placement, same-class roles, independent bindings, counted receivers, nullable participant results, constructor completion and collisions. A concrete annotation discards the inferred view. Labels select namespaces, not runtime wrapper objects.

Positive programs compile and run at C `-O0` and `-O2` with exact stdout, empty stderr and exit zero. Semantic refusals require exit one, empty stdout and the specified located diagnostic. Crashes and unrelated diagnostics fail.

## Object-field contracts

Ten executions and 19 refusals cover counted storage, alias-visible clearing, last-owner release, initialization and explicit destruction restrictions. Unmanaged ordinary object fields are rejected, even when a program would later clear them manually. The list refusal runner also checks four such compile-time refusals.

## Nullable-handle contracts

Eleven retained execution contracts and ten intended compile-time rejections cover
nullable wrapping, checked unwrap, scalar/nested counted copies, typed empty array
growth, and same-class identity equality. Both operand orders accept a contextually
typed null; different nominal classes and handle ordering are rejected. Equality
does not narrow a nullable variable or consume counted ownership. Three null-unwrap failures run only in safe mode. Under `--unsafe`, their generated
C is inspected for omitted unwrap checks but is never executed. Eight valid
nullable programs execute under unsafe mode at O0/O2. The shared harness checks the exact LYR013 message, source path and main
stack frame, a positive line and column, exit one and empty stdout—not an arbitrary
crash. It does not compare the line and column to the particular unwrap expression. All execution contracts run at both C optimization levels.

## Explicit doubly linked list

`multi_class.py` contains the readable `LIST` source, not a runtime library or a
special compiler list primitive. `P` contributes nullable `first` and `last` fields
and `append`/`remove`; `C` contributes nullable `parent`, `previous`, and `next`.
The explicit binding places these directly in `Graph.nodes` and `Node.graph`.

Append first asserts that the child has no parent. It sets the child's previous
link to the old tail, clears its next link, and sets its parent. It then updates
that tail's next link (or the empty list's first link) and publishes the new tail.
Remove first asserts that the child belongs to this parent. It reconnects the
previous neighbor or updates first, reconnects the next neighbor or updates last,
then clears all three child links. Both assertion guards precede every write.
These methods assume links have been maintained consistently; they do not repair
arbitrary field corruption by other user code.

The counted lists exercise empty and singleton states, middle/head/tail removal, reattachment and two independent memberships. The lifecycle case checks all five empty slots and one finalizer per endpoint. These ordinary counted fields can form cycles. Removal breaks the links; there is no automatic detachment. Historical unmanaged sources remain available to later chapters, but are refusals here.

Four runtime refusals cover duplicate append, append to another parent, wrong-parent removal and detached removal. Each requires exit one, empty stdout and the exact located `LYR010` diagnostic and method/main stack at both C optimization levels. A fatal diagnostic cannot show the post-failure heap. Verify guard-before-write ordering separately.
