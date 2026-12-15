# Chapter 23 graders (historical directory ch22)

Run the [native matrix](../../book/chapter-23.md#exercises) with both builds.
On POSIX `stdlib_io.py` copies the executable and adjacent `stdlib` into a
relocated installation. The grader runs all four layouts, rejects accidental execution during compilation,
and checks exact binary file contents after execution from an unrelated directory.
A misleading working-directory library must not override installed sources.
Success requires exit zero and all assertions, not merely a built executable.

The retained Chapter 4 argument-type and Chapter 6 unsafe checks deliberately
pass a Boolean to a function with a declared string parameter. Boolean output
is legal now, so using an output builtin as the callee would no longer test
LYC304. Keep the offending argument at the original byte offset and the
refusal in both safe and unsafe compilation.

The five retained Chapter 21 I/O graders remain required. Supply candidate root
then compiler command; their promoted branch uses candidate-owned `stdlib`
wrappers/adapters. Historical Chapter 21 candidates retain the example-based
branch. Fault-injection tests explicitly compile emitted C with candidate adapters
and narrow fakes; production needs no adapter-disable switch.

Chapter 23 covers nonfloat display, cleanup and real output. Use
`--chapter=23` on semantics and formatting until Chapter 29 integrates float
formatting. Then omit the selector to run the complete later contract.

## Literal format-option syntax (retained)

Each run requires 25/25. Accepted expressions require exit 0, nonempty syntax
output and empty stderr. Malformed literal options require exit 1, empty stdout,
and the exact located LYC104 diagnostic. Missing expressions require a parser
LYC201 rejection, not a crash. These are syntax checks, not formatting execution.

For the independent PEG parser, use the parent grammar and candidate lexer.
Require 25/25, plus inherited grammar obligations. The two parsers share the
production lexer: this does not independently prove lexical spelling validation.
Type applicability, u32 bounds, padding constraints and execution belong to
subsequent Chapter 23 graders and are not established here.

## Typed formatting admission (retained except capability milestones)

Build both configurations first. All 37 cases must pass in each. Positive
library admissions require exit zero and empty streams; rejections require exit
one, empty stdout, and a located LYC306 with the specified message (LYC303 for
the two wrong-arity cases). This checks
field types and literal options, not formatting output or evaluation order.
Maximum u32 width is admission-only, not a large-allocation test.
The four original array and record refusals now require admission with the
same source inputs: general display supersedes the scalar-only rule. This
is not execution evidence for composite punctuation or graph snapshots.

`float-options`, `maximum-precision`, `all-widths`, and `to-string-float` were
Chapter 23 capability milestones. Chapter 29 replaces their temporary
unavailable diagnostics with successful admission. The execution suite now also
checks original-width float spelling, precision and padding, nonfinite values,
and once-only capture ordering through exact stdout.
Other semantic checks are retained, including invalid float-option diagnostics.
`integer-widths` preserves successful admission across all eight integer widths.


## Conversion and interpolation execution (retained)

Require 7/7 library cases and 9/9 interpolation/conversion cases per invocation here (13/13 with floats).
These reuse the Chapter 5 C runner: each successful case must compile and execute
at both `-O0` and `-O2`, exit zero, and produce exactly the expected stdout bytes.
There is no text or Unicode normalization. A native C compiler is required.
The library grader copies the installed candidate tree and adds only a test
forwarder to exercise private helpers; it does not supply their implementations.

Checks cover binary bytes, digit radices, signed minima, unsigned maxima, every
integer width, signs and padding, independent value copies, single left-to-right
field evaluation, snapshot capture before later mutation, and later-field `?`
propagation. The propagation case checks failure and absence of partial assembled
output; it is not an allocation/leak measurement.

## Formatter relationship model (retained)

Require all six exact JSON observations in each configuration. The grader builds
candidate Lyric sources with `formatter_probe.ly` as the entry; Python owns the comparisons.
It tests both ends of formatter selection, refused cross-analysis and duplicate
attachments, explicit removal, fact destruction, and formatter-driven fact
invalidation. Compilation failure or observer crash is not a passing rejection.

## Real formatted-file output (retained)

Each invocation requires 4/4 layouts on the supported POSIX host. It copies the
candidate installation into disposable storage, compiles from an unrelated cwd,
checks that compilation did not run the client, then explicitly executes it.
The client formats binary bytes, bool and integers eagerly, calls public
`File.write_all`, checks count/status, and closes the file. Python compares the
entire file byte-for-byte and requires exact stdout, empty stderr, and exit zero.
Temporary compiler copies, executables and data files are removed on completion.
This is separate from `stdlib_io.py`'s retained packaging/relocation checks and
from Chapter 21's partial-write and error-policy checks.

### Installed formatting-helper contract (retained)

This grader copies the
candidate's built output, modifies only that disposable installed library, and
checks ten cases: missing and incompatible declarations for each of the five original
compiler-selected formatting helpers. These mutations do not cover the newer
array, element, record and link helpers. Every case requires exit 1, empty stdout,
and the exact located LYC306 message (including the compiler's byte-offset
suffix); a crash or backend failure does not pass. The incompatible fixtures are
valid Lyric functions with the wrong arity, not syntax errors. The original
candidate installation is unchanged. Passing these cases does not certify
arbitrary replacement helper implementations or every possible signature defect.
