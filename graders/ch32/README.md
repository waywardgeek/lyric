# Chapter 33 public grader contract (retained ch32 directory)

All cases in these five Python files are **retained**. Their literal case names
are stable identifiers; there are no chapter-only checks. Python is outside the
C# compiler and Lyric implementation languages. Cases and expected results are
public. Do not modify graders to accommodate an implementation defect.

- `relationship_parameters.py`: ordinary arguments separated from participants,
  argument positions, concrete generic endpoints, labels, arity and duplicate
  declaration refusals.
- `generic_implementations.py`: inference from either endpoint, separate canonical
  instances, destruction, same-name substitutions, child key calls, capability
  annotations, underdetermined patterns and malformed declarations.
- `array_defaults.py`: empty relationship ordinary arrays and independent copying;
  unrelated class arrays still require initialization (`LYC328`).
- `hash_index.py`: growth/removal, actual constant-hash collisions, byte keys,
  duplicate refusal with complete cleanup, private implementation methods and
  private unchecked attachment refusal.
- `dict.py`: entry identity, public value writes, independent key/value storage,
  copied key enumeration, constant-hash keys, normal finalizer effects, private
  key and private capability method refusals, unsupported float keys.

From Edition 2 set `COMPILER` to the absolute native executable with its
adjacent library. The two positional arguments are launcher and executable:

```sh
set -eu
: "${COMPILER:?provide the native compiler path}"
for grader in relationship_parameters generic_implementations array_defaults hash_index dict; do
    python3 "graders/ch32/$grader.py" /usr/bin/env "$COMPILER"
done
```

The shared `graders/ch10/tuples.py` harness writes each supplied source unchanged
into isolated temporary paths; it does not inject a package declaration. For each
positive case it invokes the Lyric compiler with `--emit-c`, requiring exit zero
and empty stderr. It compiles the emitted C at native O0 and O2 using `CC` when
set, otherwise `clang`, requiring native compiler exit zero (native compiler
stderr is not asserted empty). Each executable must exit zero with exact expected
stdout bytes and empty stderr. There is no output normalization.

A refusal also uses `--emit-c`: exit exactly one, empty stdout, and stderr matching
`:<digits>:<digits>: error <specified LYC code>:`. The full diagnostic sentence is
not compared. Crashes, timeouts, unrelated codes or arbitrary nonzero exits do not
satisfy that contract. Every subprocess—Lyric compilation, native compilation,
and execution—has a 30-second timeout. No paid services, credentials or network
calls are used.

## Earlier regressions and evidence limits

The cross-module inheritance privacy correction also extends retained
`graders/ch31/visibility.py`; run it with the same launcher and executable. During
construction, selected Chapter 30 ArrayList/OneToOne/list executions and Chapter
31 structural/inherited/annotation executions were replayed. These selections
are bounded evidence, not a replacement for the full retained suite.

Construction used focused checks under the then-current no-long-tests boundary.
The subsequently authorized full regression campaign is separate evidence: its
launch does not establish a cumulative pass. Neither focused checks nor a full
regression pass establish student reconstruction, leak freedom or human walkthrough
acceptance. Performance certification requires its own published gate. Do not
reinterpret a focused pass as whole-language completion. [book/notes/ch32-development.md](https://github.com/waywardgeek/lyric-next/blob/6205fa92d7bf4ff41c538a6b7290fdb8afd81ccd/book/notes/ch32-development.md)
records the actual runs and failures separately from this public contract.

## Retained argument-dependency model check

From Edition 2, with `DOTNET` set to the operation-first fast launcher and
`LYRIC_BOOTSTRAP` to the pinned bootstrap DLL, run for each compiler build:

```sh
for OPT in 0 2; do OPT=$OPT python3 graders/ch32/argument_model.py .; done
```

The argument is a candidate source root. The Chapter 16 builder substitutes
`argument_probe.ly` for the entry point, builds the real compiler model (180 s),
and runs it (60 s). Both require exit zero and empty stderr. Python checks the
exact two named JSON Booleans, independently of the 24 executions and 20 refusals.
The first checks refusal of live type-side detach without mutation. In place of
Edition 1's destruction of a canonical type, two analyses share permanent `i32`.
Retiring the older one must leave only the newer application's argument linked;
retiring both must leave none. This is not a construction rollback or leak test.
