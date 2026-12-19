# Chapter 23 — Typed byte-string formatting

Print a value the way you would explain it. `println([65, 66])` displays
`[65, 66]`; `println([65u8, 66u8])` writes `AB` and a newline. The argument
has the type it would have in a local. The byte sink sees only the result.

![A call fact selects a library formatter through a semantic dependency.](figures/ch22-formatter.svg)

Read the selection in both directions. A use selects one function; the
function tracks all uses that depend on it. The function **owns its uses**,
not the reverse. Removing a use preserves it. Retiring the function destroys
all uses still attached to it.

## The shared vocabulary

**`FormattingOptions`** is immutable, value-like checked metadata: alignment,
sign policy, zero padding, optional width and precision, and presentation. Omitted
options remain distinct from explicit zero precision. It has no object lifetime
or holder back-pointers.

**`SemanticFact`** holds counted value knowledge that a group can share with
its expression. A formatter choice belongs to one syntax site. Don't put it
on that shared value, or retain the value in a list on the selected symbol.
Instead construct an ordinary **`FormattingFact`** only for an interpolation,
a field, a conversion or an output call, and for their nested choices.
Each real syntax site owns at most one root; ordered `pieces` belong to their
container without a synthetic syntax site. Destroy a partial tree on failure;
the analysis owns all its formatting facts. Store the checked options here.
Keep the builtin binding on the callee identifier, separate from the call's
conversion. A field expression can itself be a call with its own conversion.

**`SemanticSymbol`** supplies the third owning relationship. After checking
the signature, attach the fact through `add_formatter_use`. Validate the
symbol's scope against the fact's analysis before changing either endpoint.
`remove_formatter_use` must check the actual parent. Generated teardown
detaches the fact from all surviving parents. Observe retirement through
those parents, never through a saved handle to the destroyed fact.

The result remains an ordinary **byte array**. There is no new runtime string
object, interpolation frame, writer interface, or formatting IR instruction.
`File`, `Directory`, and the I/O result records retain Chapter 21's lifetimes.
Moving them into `std.io` changes packaging and visibility, not resource ownership.

## Introduction

Formatting should not make output errors disappear. Nor should a file destination
change the meaning of an expression. We therefore separate two operations:
construct an independent byte string, then pass it to an output operation.

That choice costs a temporary array. It also gives us one evaluation rule, normal
value semantics, and ordinary cleanup. A later measured need for streaming would
justify an explicit streaming API, not a hidden change when an f-string happens
to appear inside a write call.

This chapter displays assignable values, including composites and handles. Floating-point
formatting is deliberately unavailable: valid float fields and `to_string` calls
receive a capability diagnostic. Chapter 22's floating-point arithmetic remains
available. Correct decimal conversion needs further foundations; plausible host
formatting is not a substitute for the specified numerical contract.

## TL;DR

- Promote the demonstrated I/O wrappers and adapters into installed `std.io`.
  Chapter 21's examples become clients, not duplicate libraries.
- Parse literal options separately from the field expression, then validate
  options against its actual type. Keep checked options in semantic metadata.
- Bind canonical library functions during checking and validate the signatures
  that lowering will call. Never search for functions by name in the emitter.
- Evaluate and capture every field once, left to right, before any outer
  conversion or assembly. Array captures are independent values.
- Convert captures using ordinary Lyric functions; join owned pieces into a
  fresh byte array. Reuse the existing call, array, transfer, and cleanup IR.
- `to_string` selects those same conversion functions with default options.
- Writing remains separate and fallible. Inspect both fields of `WriteProgress`.

## Install the I/O library before formatting

Begin from Chapter 22, including its Chapter 21 example implementations. Move the
reusable descriptor, file, and directory wrappers into library sources in package
`std.io`. Keep native result records and raw handles private. Expose the resource
classes, factories, result variants, and fields callers actually need. In
particular, a public `WriteProgress` whose fields remain private is not usable
across the package boundary.

Use `stdlib/io-files.ly`, `stdlib/io-write.ly`, and
`stdlib/io-directories.ly` for the promoted declarations, with adapters under
`stdlib/native/` named `files.c`, `write.c`, and
`directories.c`. Keep a single native-write result declaration shared by both wrappers. Adapt generated
record names in the C sources from the former `main` package to `std.io`
(`ly_native_std_2eio__...`). They still include `lyric_native.h`; do not cast
between independently declared look-alike records.

Arrange the Lyric compiler's packaged assets so both `.ly` files and
`stdlib/native/**/*.c` retain their relative paths beside the compiler executable.
The original C# project used `Content` copy rules; that build-system mechanism is
historical, not a requirement on the Lyric implementation. Within the executable
driver's existing filesystem/link-error boundary, resolve the compiler-adjacent
library and enumerate its `native/*.c` files. Sort them ordinally and supply them
before explicit user C inputs and ordered libraries. Preserve the generated-header
include path, argument-list invocation, error reporting, and publish-after-success
behavior. A missing native directory contributes no adapters and remains valid
for a minimal alternate library.

Do not add a manifest, global registry, working-directory fallback, or semantic
adapter state. The driver owns executable construction. Plain `--emit-c` remains
C emission; external harnesses explicitly choose their native sources. This also
lets tests replace one boundary operation without linking a second real adapter.

Convert the four practical examples to `std.io` clients and delete their duplicate
wrappers and adapters. Preserve recursive walking as application policy. Preserve
all existing close, partial-write, error-versus-EOF, and symlink behavior. Test a
copied compiler installation from an unrelated working directory: a normal build
in the source checkout cannot prove relocation or candidate isolation.

Check the IR inspector after promoting the library. Even a scalar program now
sees several `Result` specializations. A declaration without a destruction
body may never receive a label during the function walk. Follow each type's
actual declaration link, assign a label if missing, and clear it on the same
path at cleanup. Otherwise distinct nominal types can all report ID zero.

## Parse options without breaking expressions

An interpolation field retains its original expression child. Store the suffix
as a source region, not another owned options string. Literal segments remain
`StringText`, with the lexer's decoded byte payload.

The lexer tracks nested delimiters. A colon at the field's outer level starts the
literal options; a colon inside a nested record expression does not. Publish one
options token and retain the existing field-end token. Extend both the handwritten
parser and PEG adapter rather than replacing the interpolation expression grammar.

Lexical shape and semantic meaning are different checks. An empty suffix is not
an option. Precision permits `0` or a nonzero-leading decimal, not `.00` or `.03`.
Bounds and applicability are semantic: a syntactically valid width may exceed
`u32`, and a valid presentation letter may be wrong for the field's type.

Read an optional source region only when it is present. An omitted suffix has a
sentinel offset; treating that as an ordinary empty readable span caused a real
checker failure during development.

## Check types, then select a real function

Check field expressions in source order. Reject explicit `ref` and `const ref`
acquisition as formatted values, including grouped acquisitions. For a located
semantic diagnostic, recover a whole marker only when checking a field or a
possible bare conversion argument. Save the cursor before skipping opening
parentheses, restore it if there is no marker, and require matching closes
if there is one. Do not extend the general expression grammar. Name resolution,
not the parser's spelling test, identifies the builtin. Reading through
an existing alias is different: it reads a value and is permitted.

Check one argument without an expected byte type for `print`, `println` and
`to_string`. Untyped `[]` still lacks an element type. Keep the output callee
binding separate: borrow the converted bytes through the write, then release
them. A byte array at the top is already suitable for writing. Only bytes
accept `:s`; a composite may align as text without becoming a byte array.

Width is a minimum number of bytes. Text and bool default left; numbers default
right. Text may align but cannot truncate. Integers support decimal, hexadecimal
in either letter case, octal, and binary; no integer precision. A requested sign
is inserted only when no minus sign already exists. Zero padding requires a width,
cannot combine with explicit alignment, and goes after the numeric sign.

Preserve specific option diagnostics before reporting unavailable float conversion.
Do not admit a float and silently supply placeholder text.

Select the appropriate private function in `std.format`: bytes, bool, signed
integer, unsigned integer or a composite helper below. Bind `join_fields` on the enclosing interpolation.
For `to_string`, retain a canonical builtin with one specially checked argument;
its selected formatter is the separate tracked dependency described above.

Lookup is not enough. Resolve each selected signature and check its exact canonical
result and ordered parameter types, argument modes, and byte-borrow permission.
The result is bytes. Bytes take a read-only reference; bool and integer inputs are
values. Integers use signed or unsigned 64-bit input plus radix and presentation
options. Reject foreign substitutions and incompatible helpers with a controlled
semantic diagnostic before lowering. Parameter names are not part of this internal
calling contract. A well-typed helper body still needs behavioral tests.

The formatter-use parent methods validate same-analysis membership and absence of
an existing link before mutation. Add updates the collection and fact pointer;
remove clears both. Analysis removal must refuse a still-linked fact. Teardown
uses those operations rather than clearing one endpoint independently.

## Build formatting in ordinary Lyric

Unsigned digit generation needs no native conversion routine. Repeatedly take
remainder and quotient by the selected radix, append the corresponding ASCII byte,
then reverse the collected bytes. Zero must execute one iteration. Validate the
supported radices; uppercase changes only hexadecimal letter selection.

For negative signed input, do not negate the minimum signed integer. Compute
`-(value + 1)` in signed arithmetic, convert that representable value to `u64`,
then add one. Prefix the resulting magnitude with a minus. The same unsigned
routine therefore covers every signed endpoint without unsafe arithmetic.

Keep sign policy separate from digit production. Preserve a minus already present;
otherwise add the requested plus or space. Padding receives bytes, a minimum width,
an alignment choice, and a zero-padding choice. Allocate the final length once.
For numeric zeros, copy a leading sign first, fill zeros next, then copy the digits.
For ordinary padding, fill spaces and place bytes at the selected edge. Even when
no padding is needed, the result is independent storage.

Bool conversion chooses the literal bytes `true` or `false`, then uses the same
text padding routine. These are byte operations, not Unicode column calculations
or NUL-terminated C string operations.

`join_fields` borrows the caller-owned array of byte-array pieces. First count
all lengths with checked arithmetic; then resize one owned result and copy each
piece into it. Ordinary aggregate aliases in these loops borrow existing storage;
they do not create independent payload owners. The caller keeps every captured
piece alive through the join, registers the returned owner, and then cleans up
its temporary pieces. The join does not destroy its borrowed input. Its result
owns independent bytes, so it survives that cleanup.

Use `let piece = parts[index]` in an index-controlled loop. It borrows a row
from `const parts: [[u8]]`; selecting an individual byte reads a scalar value.
Plain `for` would copy each row and `for ref` demands writable slots. Neither
is the read-only traversal needed here. No acquisition marker belongs on an
ordinary call or local binding.

### Grader-facing private helper contracts

The public library-core grader calls the following private helpers through a
disposable standard-library forwarding adapter. Keep these signatures so it can
test the actual digit and padding algorithms independently of compiler lowering:

```lyric
func integer_digits(value: u64, radix: u64, upper: bool) -> [u8]
func signed_digits(value: i64, radix: u64, upper: bool) -> [u8]
func pad_field(const value: [u8], width: u32,
    left: bool, zero: bool) -> [u8]
```

These are body-required interface sketches, not additional public APIs or
compiler-selected symbols. Parameter names are descriptive rather than a matching
requirement. All three return fresh owned bytes. The digit helpers and padding
policy are the algorithms described above; the adapter must not implement an
alternative formatter.

### The compiler-selected library contract

Keep the following functions private in `std.format`. Their signatures are an
internal contract between semantic checking, lowering, and the shipped library;
they are not new public application APIs. All return a fresh owned `[u8]`:

```lyric
func format_bytes(const value: [u8], width: u32,
    left: bool) -> [u8]
func format_bool(value: bool, width: u32, left: bool) -> [u8]
func format_signed(value: i64, radix: u64, uppercase: bool,
    sign: u8, width: u32, left: bool, zero: bool) -> [u8]
func format_unsigned(value: u64, radix: u64, uppercase: bool,
    sign: u8, width: u32, left: bool, zero: bool) -> [u8]
func join_fields(const parts: [[u8]]) -> [u8]
func format_element<T>(const value: T) -> [u8]
func format_array<T>(const values: [T], width: u32, left: bool) -> [u8]
func format_record(const parts: [[u8]], width: u32, left: bool) -> [u8]
func format_link(absent: bool, const name: [u8], width: u32, left: bool) -> [u8]
```

These are interface sketches; implement their bodies rather than add separate
bodyless declarations. `width == 0` means no minimum width. `left` selects left
alignment; text and bool default left, numbers default right. Integer presentation
selects radix 2, 8, 10, or 16, and only `X` selects uppercase digits. `sign` is zero
when omitted, otherwise the byte for `+` or space. `zero` requests numeric zero
padding after the sign. The checker has already rejected incompatible options.
`to_string` supplies these same defaults; it does not own another conversion
algorithm. Narrow signed and unsigned integers widen to `i64` and `u64`
respectively without changing their values.

Resolve the admitted library function and check its signature before storing its
selection on a fact. Require the exact parameter count and canonical types, an
owned byte-array result, and an ordinary nonforeign function. Both `format_bytes` and `join_fields` borrow their first input read-only.
Check that permission as well as the type: a plain array parameter would
permit mutation. Neither input is a foreign `const ref`. Keep the selected
entry points independent: share digit generation below them, so removing one
helper doesn't first break another helper's body. Missing
helpers and incompatible signatures are located semantic errors, not deferred C
compiler failures. A function with the correct name alone is insufficient.

## Display a value without chasing a graph

Use the ordinary specialization cache for `format_array<T>` and
`format_element<T>`. Key the former by the element, but check its first
formal against the **array**. Check `const` even when `T` is scalar. Index
borrowed rows rather than copying them in a loop. `format_element` quotes
nested bytes and otherwise uses default conversion. Recognize the installed
template by its declaration, not the spelling of a caller's function.
That's where `to_string` on a class must stop at a link.

Walk the displayed types before instantiating helpers. `DisplayFloat` visits
distinct types, expanding a class only at the root. Reject even an inactive
float payload at the client's use, not inside the library. A link to an object
with a float field needs no float converter. Chapter 29 lifts this restriction.

Select conversions for tuple positions, record fields in declaration order,
enum payloads in variant declaration order and union alternatives in canonical
order. Walk variant syntax to the declared symbol and then its fields; a name
index isn't an ordering. At assembly interleave literal labels and punctuation
with converted parts. Preserve `(1,)`, `Empty {}` and `Choice.Pair("hi", true)`.
Use ordinary tag tests and project **only the active payload**. Each arm yields
an owned array of pieces. As in union widening, descend through failed tests,
use the last exhaustive arm directly and join back through the parents. One
variant needs no conditional. A union displays its active value without a tag
number. Apply alignment once to the whole result.

The root `FormattingFact` already owns its ordered `pieces`. During assembly
it also needs to know **which piece comes next**. In `src/common/scopes.ly`
add `OneToOne<FormattingFact:pending_piece, FormattingFact:walking> refs` from
root to piece. This temporary lowering extension remembers an object without
owning it. Only one walk may use a root at a time. The checked selections
must stay intact during lowering; automatic detachment cannot repair a lost
selection.

In `ir_format_captured`, start an empty bookmark at the first piece if any.
In `ir_take_piece` remove just that bookmark, install the piece's `container.next`
if present, and return the piece. Read the root anew through the site's
`formatting.child!` just before taking each field or payload. An empty enum
variant consumes nothing. Advance while generating the arms, not when the
client runs. Save the assembly result, clear any remaining bookmark, **then**
propagate errors. This works because a failure ends the walk rather than
retrying a piece. See [the crossover](chapter-35.md#remember-the-object-not-its-position)
for the lifetime problem this solves.

For a class, capture its declared fields while live. Include logical fields
such as `first`, `next` and backlinks even when private. Runtime allocator,
debug and reference-count metadata aren't declared fields. Never filter by
spelling. Save a scalar or an independent aggregate, not a field address.
Save just absence for a link; a nonnullable link needs no load. Its display
is the target type or `null`, never an address. A later field may destroy
the graph before assembly. A native pointer likewise needs only a typed null
test and its static name such as `ptr<i32>`. Evaluate a unit expression for
its effects before supplying `()` to the byte formatter.

For a nullable receiver, branch before reading anything through it. Save
absence or a tuple of captured fields in a canonical union; a singleton tuple
keeps a Boolean field distinct from absence. With no fields the bit suffices.
Move an owned counted temporary into the present unwrap so its cleanup has
one owner. At assembly inspect the saved tag, not the original handle.

## Capture first, assemble second

Use the existing expression work stack. Lower a field, save its resulting IR
value, and schedule the next field. Do not call a formatter as soon as its field
finishes. After every field succeeds, walk the original segment order and produce
literal or formatted pieces.

Schedule `Assemble` with the current capture count. Schedule expression and
`Capture` pairs in reverse segment order so the stack executes them left to
right. Captures and assembly agree on field order, so no lookup table is
needed. A nested interpolation uses just the suffix above its saved count.
Skip literal segments when indexing captures. Truncate the scratch stack
back to that count after consuming the fields. Its handles refer to live IR
nodes during lowering; they do not own any runtime values.

A scalar is already a snapshot. Copy borrowed bytes at capture time, before
the next field can mutate them. Keep a fresh owned result directly. A later
`?` can return before assembly: the ordinary temporary-owner stack must already
know about those captures. Don't invent a second cleanup path.

`ir_format_captured` follows the checked selection, widens scalars through
ordinary conversion and emits option literals at the formals' types. Borrow
a stable byte owner directly for the synchronous call. `to_string` has no
later field to evaluate and can even borrow its original input: the library
returns independent bytes. Each result enters normal owner tracking.

Transfer all pieces before constructing the nested array that consumes them.
Keep that array in a caller-owned temporary and borrow it for the join call.
Register the returned array owner before cleaning up the input temporary and its
pieces. Preserve producer-before-consumer execution order: creating a consumer
first and adding its ownership-transfer operands afterward is invalid even if
the ownership intent is correct. Validation caught this ordering mistake before
C execution during the original development.

No new emitter formatting algorithm is necessary. Calls retain canonical targets,
literal segments reuse byte-payload array construction, and normal ownership
operations release or transfer values. `to_string` invokes the same lowering helper
with omitted/default options after evaluating its one argument.

## Exercises

Start from the accepted Chapter 22 compiler and the Chapter 21 example
implementations, not a finished library. Keep the public graders independent.
Run the following Bash block from Edition 2 for each native build. Set
`COMPILER` to its absolute executable path and export the corresponding `OPT`
(`0` or `2`). Use the existing verified bootstrap environment for the
source observer (`DOTNET` fast launcher, `LYRIC_BOOTSTRAP`, `CC`). Supply Python
3, C11, Node and the already provisioned Peggy dependencies. No downloads.

```sh
set -euo pipefail
: "${COMPILER:?}" "${OPT:?}"
export OPT
export LYRIC_CANDIDATE_ROOT="$(cd .. && pwd)"
export NODE_PATH="$LYRIC_CANDIDATE_ROOT/tools/peg/node_modules"
LYRIC_LEXER_COMMAND=$(python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "$COMPILER")
export LYRIC_LEXER_COMMAND
node tools/peg/test.mjs graders/ch22/syntax.json
for test in stdlib_io syntax library_boundary formatted_file; do
    python3 "graders/ch22/$test.py" "$COMPILER"
done
python3 graders/ch22/semantics.py --chapter=23 "$COMPILER"
for layout in '--aos' '--soa' '--aos --debug' '--soa --debug'; do
    python3 graders/ch22/integer_digits.py "$COMPILER" $layout
    python3 graders/ch22/formatting.py --chapter=23 "$COMPILER" $layout
done
python3 graders/ch22/formatter_model.py .
```

Run sequentially. The model observer builds a disposable entry from candidate
source. The relocation and file graders cover all four layouts internally.
The execution graders check exact bytes at both generated C optimization levels.
Require the [named comparisons](../graders/ch22/README.md), not just a process
exit. Continue running the complete retained Chapter 22 matrix in both builds,
including inherited PEG fixtures, native observers, safe lifetime checks,
float target and unsafe emission checks, and both compiler-source checks.
Never execute invalid unsafe inputs. Run all five retained I/O suites with
the candidate root and compiler so they exercise the promoted library.

All applicable checks must pass. The four valid-float capability rejections in
this chapter are explicitly chapter-only; the later float-formatting integration
chapter replaces them with real conversion successes. Chapter 24 supplies static
data and bit extraction, not float formatting. Invalid-option, capture, ownership, packaging, binary
output, and I/O checks remain retained. Automated checks do not establish
exhaustive allocation reclamation, all platforms, or human acceptance. Complete
the practical walkthrough below and report any human-only check still pending.

## Take it for a Spin

Set `COMPILER` to the absolute native executable with its adjacent `stdlib`.
Use Python 3 and a native C compiler on the supported POSIX host. This
creates a temporary directory and one binary file, then removes both, including
on failure. It uses no network or credentials. Compilation does not run the client.

```sh
(
  set -eu
  compiler=${COMPILER:?set the absolute native compiler path}
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cat > "$work/main.ly" <<'LYRIC'
func write_report() -> Status {
    let path = "report.bin"
    let file = std.io.create_file(path)?
    let b = [65u8, 0u8, 255u8]
    let n = 42
    let report = f"bytes={b}; count={n:05d}; ready={true}\n"
    let progress = file.write_all(report)
    progress.status?
    assert(progress.written == len(report))
    file.close()?
    println("report written")
}
func main() {
    let status = write_report()
    assert(status.is_ok())
}
LYRIC
  (cd "$work" && "$compiler" main.ly -o report)
  test ! -e "$work/report.bin"
  (cd "$work" && ./report)
  python3 - "$work/report.bin" <<'PYTHON'
import pathlib
import sys
actual = pathlib.Path(sys.argv[1]).read_bytes()
expected = b"bytes=A\x00\xff; count=00042; ready=true\n"
assert actual == expected, (actual, expected)
print("exact binary report verified")
PYTHON
)
```

Expect `report written` followed by `exact binary report verified`. The bytes after
`bytes=` include NUL and `0xFF`: this is neither a C string nor validated UTF-8.
Formatting constructs an independent byte array first. The subsequent write can
fail or make partial progress; checking its status is essential.

Automated comparison and human walkthrough acceptance are separate.
