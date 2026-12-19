# Chapter 34 public graders (retained directory ch33)

Run from `edition-2` with each native build and its adjacent standard library, Python 3, a C11 compiler and Node with the existing offline PEG dependency. All cases are retained. Python judges behavior and emission; Node compares PEG recognition with the candidate lexer.

```sh
set -eu
: "${COMPILER:?Set COMPILER to the absolute path of the native lyric executable}"
export LYRIC_CANDIDATE_ROOT="$(cd .. && pwd)"
export NODE_PATH="$LYRIC_CANDIDATE_ROOT/tools/peg/node_modules"
LYRIC_LEXER_COMMAND=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$COMPILER")
export LYRIC_LEXER_COMMAND
python3 graders/ch33/create_only.py /usr/bin/env "$COMPILER"
python3 graders/ch33/interning.py /usr/bin/env "$COMPILER"
python3 graders/ch33/create_only_emission.py /usr/bin/env "$COMPILER"
python3 graders/ch33/symbol_layouts.py /usr/bin/env "$COMPILER"
node tools/peg/test.mjs graders/ch33/syntax.json
```

The older harness takes two launcher arguments. `/usr/bin/env` runs the supplied executable. `symbols.py /usr/bin/env "$COMPILER"` is the default-layout subset.

## Inventory and comparison contract

- `create_only.py`: five execution cases and eight refusal cases. Stable IDs are
  the names in CASES/NEGATIVE_CASES. Tests permanent storage, generic policy,
  counted-field replacement, maintained refs/owns behavior, policy refusals and
  retained interior-borrow invalidation.
- `interning.py`: two foundation executions using fixture-defined permanent types and the real `std.relations.HashIndex`. Tests lazy global initialization, exact bytes including embedded zero, copied names, and identity through growth. This is not a second implementation of HashIndex and does not replace the shipped Sym API checks.
- `symbols.py`: four execution cases and four refusals. Tests canonical runtime
  and literal identity, exact-byte names, copy independence, empty spelling,
  growth, Dict use, Result and nullable enum payloads, constructor/field privacy
  and prepare effects.
- `symbol_layouts.py`: reuses every Symbol case unchanged in default, debug, SoA,
  and SoA-debug configurations. Layout name plus fixture name is the case ID.
  In both layout matrices the historical default and debug IDs explicitly
  select AoS. Omitting the layout flag now selects SoA.
- Both program suites use `graders/ch10/tuples.py`: compile with `--emit-c`, require
  exit 0 and empty compiler stderr; compile generated C at O0 and O2, require
  native compiler exit 0; execute with exit 0, byte-exact fixture stdout and empty
  stderr. Each subprocess has a 30-second bound. Native compiler stderr is not
  required to be empty. Refusals require compiler exit 1, empty stdout and a
  located `:line:column: error CODE:` diagnostic with the specified code. Arbitrary
  failures, crashes, and timeouts do not count as intended refusals.
- `create_only_emission.py`: eight policy/layout combinations (create_only/value
  times four representations), each with O0/O2 execution. Requires empty compiler
  stderr and a unique fixture allocator stem. The destruction body, retain and release helpers must be absent for permanent classes and present for counted controls. Only counted debug builds use a separate destroy wrapper. Executables require exit 0, exact stdout `7`, empty stderr. Subprocess
  bound is 30 seconds. This is generated-code evidence, not an OS reclamation test.
- `syntax.json`: five named PEG cases. The shared public runner checks agreement
  with the supplied compiler lexer and retains its grammar negative controls.
  Accept/reject fixtures include create-only declarations, raw symbols and mixed
  policy rejection. This does not establish semantic support by itself.

All commands must exit zero and every case must pass. These new checks do not
replace the applicable earlier retained suite. No cumulative Chapter 34 pass,
student reconstruction, concurrency proof, or performance claim is implied.
