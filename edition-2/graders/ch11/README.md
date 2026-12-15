# Chapter 11 retained checks

From `edition-2`, add these checks to the Chapter 10 retained sequence. Use both fully checked native builds. The command arguments name the candidate, not the bootstrap.

```sh
set -euo pipefail
for opt in 0 2; do
    for suite in generics typeof matchtype; do
        python3 "graders/ch11/$suite.py" "build/O$opt/lyric"
    done
done
```

All three runners reuse the public Chapter 10 `tuples.py` execution harness. Successful
cases require compiler exit 0 and empty stderr, generated C that builds and runs
at both `-O0` and `-O2`, exact stdout bytes, and successful execution. Rejections
require compiler exit 1, empty stdout, and the named located diagnostic. A crash,
timeout, parser rejection, or unrelated diagnostic does not pass a semantic
rejection case. Read the runner and shared harness for the complete comparison.

All named cases in all three runners are **retained**, including the visibly generated
breadth and depth fixtures. No cases are chapter-only. `generics.py` currently
checks explicit and inferred specialization, reference and value arguments,
structural binding conflicts, evaluation order, and discovery limits. The limit
is discovery depth 1,024 from a root at depth zero, not a total-function count;
existing specializations are reused before applying the limit. The retained
`generic-inferred-reference-explicit` identifier now tests a computed argument
(`LYC327`): `var target:T` needs a writable slot, not a caller marker. The
positive case passes `n` and observes the write; an immutable `n` fails separately.

`typeof.py` checks unevaluated static typing, uninitialized and expired-reference
operands, type errors, flow-state isolation, generic use, forward signature
dependencies, and cycle rejection. Its generated C must not execute the queried
operand. Development model probes are separate evidence,
not replacement public graders.

`type-syntax.json` contains retained PEG syntax checks. With the repository's
already installed Peggy dependencies, run:

```sh
export LYRIC_CANDIDATE_ROOT="$(cd .. && pwd)"
export NODE_PATH="$LYRIC_CANDIDATE_ROOT/tools/peg/node_modules"
export LYRIC_LEXER_COMMAND="$(python3 -c 'import json,os; print(json.dumps([os.path.abspath("build/O0/lyric")]))')"
node tools/peg/test.mjs graders/ch11/type-syntax.json
```

The adapter uses native lexer tokens and independently recognizes syntax with the parent PEG. Do not install missing dependencies automatically. Malformed queries also
run through the real compiler in `typeof.py`, requiring `LYC201` rather than a
crash or arbitrary failure.

`matchtype.py` checks explicit pattern binders, first-match selection, fresh
per-arm bindings, typo rejection even in later patterns, no-shadowing, binder
visibility, unevaluated subjects, selected-only effects, results, initialization,
loop transfers, cleanup ordering, and safe/unsafe lifetime distinctions. Unsafe
lifetime examples are compile-time rejections, never executed by this runner.
Malformed headers, arrows and unselected bodies require the parser diagnostic.

Chapter 10 rejects stored references at declaration time. `matchtype-live-handle-result`
replaces `matchtype-live-borrow-result`: a harmless arm-local finalizer prints
`drop;` before the caller verifies shared object identity and prints `ok`.
`matchtype-result-invalidated-by-cleanup` replaces `matchtype-borrow-local-escape`:
the local’s finalizer destroys another object of the result handle’s class.
Class-wide destruction requires `LYC330` at the outgoing transfer even without a
later read. The selected array invalidation check still requires `LYC326`.

In the same shell run the other independent PEG fixtures:

```sh
node tools/peg/test.mjs graders/ch11/matchtype-syntax.json
```

These fixtures are retained. They cover syntax recognition, not semantic checking.

The matchtype runner also invokes `--inspect-ir`: it requires exit 0, empty
stderr, and valid `lyric-ir-1` JSON. In its named fixture, `main` must contain
exactly the `selected` call, no subject or unselected call, and no runtime `If`.
Three deliberate document corruptions verify these comparisons reject defects.
Function/node IDs and formatting are not compared. This inspection check and
its controls are retained alongside the execution and rejection cases.
