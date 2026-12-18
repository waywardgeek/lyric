# Chapter 20: Ordinary Errors and Fallible Functions

![Error-library stored values and counted details](figures/ch19-errors.svg)

## The model we are building

`StatusCode` is a named enum of fixed recovery categories. `Status` is a value-like
struct containing one private nullable counted handle. Null means success. A
non-null handle refers to private `ErrorDetails`, which stores a non-OK code and
an owned diagnostic string. Copying a status shares its counted details; copying
its message through `message()` produces an independent ordinary byte array.
Callers cannot mutate the details through the public library API.

`Result<T>` is an ordinary generic enum: `Ok(value: T)` or `Err(error: Status)`.
Only its active payload exists as an observable value and participates in copying
and cleanup. The compiler does not create a second representation of these
library declarations.

On the compiler side, the existing source-module graph loads the library, package
scopes own its canonical symbols, and concrete generic specializations retain
their template relationship. Those identities distinguish the standard error
types from user enums with similar names or shapes. Propagation uses existing
function-owned IR branches, payload operations, moves, and returns. It adds no
runtime iterator, exception object, dispatch interface, or separate cleanup stack.

> Historical Edition 1 acceptance: code and chapter reviews completed, the exact
> exercise block passed after the review correction, and the walkthrough and rendered
> teaching were checked. The cumulative Debug/Release suite preceded the narrow
> payload-field-identity correction, which received focused verification. Independent
> reconstruction completed with clarification assistance, with its full matrix and
> affected rechecks recorded separately. Bill approved the original prose and
> walkthrough. These receipts do not certify this revised Lyric implementation.

## Introduction

An operation can fail without the program being incorrect. A missing file, an
unavailable service, or invalid input can be a result the caller is prepared to
handle. These failures need ordinary values and ordinary control flow, not a
second destruction mechanism.

Programming errors are different. Constructing `Result.Err` with an OK status
contradicts the meaning of that variant. We reject a proven contradiction during
checking and trap an unknown one at runtime. The runtime trap is fatal; it does
not promise exception unwinding or final-hook execution.

This chapter builds the ordinary foundations first. Fallible constructors remain
future work. A visible discard does not establish that an object was successfully
initialized or attached.

## TL;DR

- Use `Status` for success or failure without a success payload. Success needs no
  error-details allocation. Use `Result<T>` when success returns a value.
- `Result<unit>` is legal. It is not required when a `Status` is sufficient.
- Evaluate `value?` once. A successful status yields unit; `Result<T>.Ok` yields
  its payload. Failure returns the same failing status, wrapping it in the
  enclosing result's `Err` when necessary.
- Both operand forms work in either fallible return form. The caller's success
  type need not match the producer's success type.
- Bare return and fallthrough produce success only for `Status`, `Result<unit>`,
  and ordinary unit functions. Other result types still require a value.
- Handle fallible values. Ignoring an expression or never using its named local
  binding is an error. `let _ = operation()` is the explicit discard form.
- `Err(OK)` is invalid, including implicit wrapping. `Ok(status)` is valid data.
- Error codes guide recovery; messages are for people, not parsed control flow.

## Load ordinary library source

`build.sh` copies the approved bundle's `stdlib/errors.ly` (matching
`../stdlib/errors.ly`) beside the native binary under `stdlib/`. Use a clean
output directory: every library `.ly` file there is an input. Don't include
later chapters' library sources. For semantic commands resolve the physical
executable path, not the caller's working directory or an unqualified command
name. A missing adjacent directory is LYC007. Source and syntax inspections
need no library. Compilation never runs the resulting program.

Keep `load_program` independent of deployment. `load_with_library` accepts an
explicit library directory. Share one temporary directory index across both
walks. Mark each `SourceModule` with its role; imports inherit it. A repeated
directory in the same role reuses the module, but conflicting roles fail before
attachment. Start each walk at its newly admitted root in the compilation's
module list. Restarting at the head would revisit library imports relative to
the program root. Only the program sets `directory_input`. Save the diagnostic
and its path before rolling back both graphs on failure so the same compilation
can retry.

Loading the library first must not make `std` the executable's entry package.
Choose the first non-library source for single-file entry inference, retaining
both that source's syntax root and its package. Changing just the syntax root
would still search for the wrong `main`.

Expose public root-package library declarations through canonical lookup. Do not
copy symbols into each user package. Automatic library availability removes the
need for an explicit import; it does not remove privacy. Reserve the `std`
package family against user contributions and prevent public-library-name
shadowing, including bodyless declarations collected before ordinary bodies.
Other library packages are not automatically unqualified.

## Keep the representation in the library

Implement `Status.ok()` and `Status.error(code, message)` as static methods.
The queries declare `const self: Status`. Write `status.is_ok()`, `status.code()`
and `status.message()` even on an immutable `Err(status)` binding. Read-only
permission belongs to the declaration; callers need no marker.

The error factory accepts a fixed non-OK `StatusCode` and a message. It rejects
`StatusCode.Ok` rather than manufacture an error that means success. Store an
independent message copy and have `message()` return an explicit independent copy,
so a caller changing that result cannot mutate stored diagnostics. Ordinary
aggregate borrowing is not a snapshot. Keep package-qualified factories such as
`std.Status.ok()` working through ordinary package visibility and static-method
lookup.

The production SoA representation of `Status` is one 32-bit handle. The grader
checks its actual generated C size with `_Static_assert`, not a guessed backend
type name. Use `NullHandle` in IR. Native null is zero even with debug checks;
the historical debug sentinel is not a portable literal. The size check says
nothing about other modes or about `Result<T>`.

The ordinary `is_ok()` method uses the normal call and receiver-lifetime machinery. Do not
turn the compact layout result into a zero-overhead claim. Lower `?` to direct
handle or tag tests, without calling that method or dereferencing error details
to determine success.

General enum payload validation must admit canonical unit. This is an ordinary
language capability, tested with unrelated concrete and generic enums; it is not
a special exemption for `Result<unit>`.

## Recognize identities, then validate assumptions

Use the live canonical `std.Status` symbol to recognize statuses. Recognize a
concrete result through its specialization's `Template` relationship to the live
public `std.Result` declaration, then obtain its success type from the ordered
binding. An unrelated `Box<T>` with `Ok` and `Err` variants is not a result for
propagation. Recognition uses the current analysis's live canonical declarations. Retirement must remove their relationships; never
query a destroyed object to determine whether it is still canonical.

Identity alone does not establish layout. Before lowering relies on field zero,
validate that canonical `Status` is a nongeneric struct with exactly one
non-reference nullable counted-class field. When a concrete `Result<T>` is
resolved, validate ordered `Ok` and `Err` variants with one payload each, exactly
`T` and canonical `Status`. Malformed admitted library source must produce a
compiler diagnostic, not an indexing crash.

Payload field spelling is not part of that contract. Select the sole validated
field by its actual semantic symbol when constructing or testing Status, and
when extracting either Result variant's payload. Hardcoded `details`, `value`,
or `error` lookups would admit a valid renamed library during checking and then
fail in lowering. The contract grader renames the Status field and both Result
payload fields in separate controls. It executes bare success, successful value
extraction, and failure forwarding to verify those paths.

In Lyric the concrete symbol publishes `semantic_type`; follow its
specialization to the template and ordered argument, not the unspecialized
header's type. Validate the bound physical fields after member collection.
Check public `std.Status` in the common declaration pass: a substituted enum
never enters the struct binder, even though it must be rejected when unused.
Walk variant declarations in order, skipping metadata. Test with a disposable
library with reversed variants. A loader fixture need not define either type.

## Propagation is a conditional return

Check the operand before checking the postfix node, as with existing postfix
operations. Give the operand no expected success type: it is still a fallible
value until propagation selects its success branch. Require a canonical fallible
operand and an enclosing function returning canonical `Status` or `Result<U>`.
Field initializers and final hooks do not acquire an implicit propagation target.

Lower the operand once into an ordinary temporary. For a status, select the
nullable details handle and compare against the mode's existing null value. For
a result, test the `Ok` tag. The success branch yields unit or extracts the
payload with the ordinary typed copy operation. The failure branch copies the
status, wraps it in the enclosing `Err` if necessary, and invokes the existing
return-ending operation.

Preserve IR definition-before-use and ownership rules: emit a transfer before
the aggregate that consumes it. Register conditional results for cleanup only
when their types own resources. A null counted handle still has an owning type;
its current null value does not waive the explicit transfer contract.

The existing return path transfers the outgoing value before cleaning enclosing
scopes. Reuse that order. Do not invent a propagation-specific cleanup stack or
move the entire source result when only its error is being copied out.

Use the same `If` regions for lifetime checking and emission. Save the
owner depth after evaluating the operand. `ir_yield` transfers the successful
value and restores depth. In the failure arm select `Err` explicitly: in
`Result<Status>` both payloads accept Status, so ordinary implicit injection
would be ambiguous. `ir_return_value` emits cleanup without popping the shared
owner list. Truncate branch temporaries before registering the joined result.
An operand with no continuation must not acquire one. Scalar output alone
cannot demonstrate the cleanup edge.

## Construct successful empty returns

Permit an empty return or function fallthrough for canonical `Status` and
`Result<unit>`. Keep ordinary nonunit return requirements unchanged. Nested
value-producing blocks do not become function returns.

In lowering, share one local success-construction helper between bare return and
root fallthrough. Construct a null-backed status with the existing null-handle
operation, or `Ok(())` with the ordinary enum constructor. Then use the same
return-ending operation as an explicit value return. A synthetic record has no source initializer to reorder. Transfer the
null input once and call `ir_complete` directly, not the source-record field
arrangement path.

## Make discards visible

Reject a discarded expression whose checked type is canonical `Status` or
`Result<T>`. Preserve the final value expression of a value-producing block: it
is a value, not a discarded statement.

After the whole body (including a generator clone) has been checked,
walk its checked bindings in source order. A `do` prefix local may be used
later by its test. Follow each fallible symbol's `uses`: the left child of
plain assignment has a binding and a place fact but is only a write. Skip
unchecked syntax. No usage counter or second registry is needed. Lower an
explicit discard as evaluation followed by ordinary statement cleanup.

This rule establishes visible use, not a proof that every caller inspected
success. Passing or returning a value counts as use. `let _ = operation()` is a
visible discard. Neither form proves a future constructor's initialization or
relationship obligations.

## Protect `Err` at both boundaries

Both explicit variant calls and implicit expected-type wrapping eventually emit
`EnumValue`. At that common construction point in safe mode, test canonical
`Result.Err`'s status handle before publishing payload and tag. An OK handle causes
located fatal diagnostic `LYR015: Result.Err requires a non-OK status`. Unknown
helper results require this safe-mode guard. Unsafe mode trusts the non-OK
precondition and omits the dynamic guard; static rejection remains in every mode.

This is the accepted Chapter 28 mode policy taught at its first construction
point, rather than an obsolete guard followed by a later reversal. Run invalid
error-construction programs only in safe mode. Inspect unsafe guard absence without
executing invalid unsafe inputs. This precondition guard is distinct from mandatory
allocation-size, capacity, and allocation-failure integrity checks, which remain
fatal even in unsafe mode; allocation failure is not a recoverable `Result` here.

For static rejection, collect explicit and implicit error-construction sites in
the source file's temporary `pending_errors` relationship. Link the checked
argument once at variant selection. Drain by repeatedly removing the head,
even after failure; saved offsets belong to that file. Inspect them after function bodies have facts,
before lifetime-effect analysis. This avoids declaration-order dependence.
The demonstrated proof is deliberately shallow: a checked canonical status
record with its single field explicitly null is known OK, as is a zero-argument
call whose body is exactly a return of that record. Grouping does not hide the
proof. Reject proven construction with the corresponding `LYC304` diagnostic.

Do not recognize success from a familiar function name or recursively interpret
arbitrary helpers. A wrapper that calls `Status.ok()` is unknown to this shallow
proof and remains dynamically checked. `Ok(status)` is valid data and must not
enter the error-construction worklist. Ambiguous implicit wrapping, such as the
relevant `Result<Status>` cases, retains the ordinary exactly-one-compatible-
alternative rule.

## Verification boundary

The library changes both the source namespace and the emitted program. Give
unrelated example enums their own names (`TaggedCopy`, not `Result`). When
checking a generated class, identify it by the fixture's allocation sites,
not by counting all class definitions. Scope deliberate mutations to that same
class: removing a destruction hold from `ErrorDetails` as well as the fixture
could make a negative control fail for the wrong reason.

The focused graders cover ordinary library loading and rollback, canonical
identity, malformed concrete library contracts, all four propagation directions,
once-only evaluation, counted cleanup and payload survival, empty success
returns, mandatory handling, and static/dynamic invalid-error construction.
Dynamic execution checks run generated C at both optimization levels. Unsafe
borrow probes remain compile-only and require the intended located diagnostic.

The retained cleanup probe checks a stale/control pair but does not isolate only
the new failure edge: normal return also cleans its guard. Do not describe it as
mutation evidence for that edge. Compact-layout assertions are not performance
benchmarks, and final-hook markers are not a general leak or destructor-cascade
proof. The historical Edition 1 cumulative Debug/Release suite passed before the narrow review
correction; the full Chapter 20 exercise block passed after it.

## Exercises

Extend the accepted Chapter 19 compiler; do not replace it with a separate
error interpreter. Implement these pieces together:

1. Load adjacent ordinary library sources through the existing module graph,
   preserving rollback, privacy, canonical declarations, and user import roots.
2. Supply the ordinary error library, admit unit enum payloads, recognize its
   canonical types, and validate the concrete layouts the compiler consumes.
   Expose `Status.ok()` and `Status.error(code, message)` as static factories,
   with explicit `const self: Status` receivers for `is_ok()`, `code()`,
   and `message()`. Preserve package-qualified factories such as `std.Status.ok()`.
   Bind a factory result to a local before querying it with `status.is_ok()`.
   Static type namespaces have no runtime receiver, but
   their method result types must remain available to enclosing expressions.
3. Check and lower all four propagation combinations. Evaluate the operand once,
   preserve copied payload ownership, and use ordinary return cleanup on failure.
   Include that failure edge in lifetime analysis, not only in emitted C.
4. Produce successful bare returns and fallthrough only for `Status` and
   `Result<unit>`, without relaxing ordinary nonunit returns.
5. Reject implicit discards and never-used fallible locals. Preserve explicit
   `let _ = ...` discard and genuine value uses.
6. Reject proven `Err(OK)` during checking in every mode. Guard unknown error
   construction before payload/tag publication in safe mode, including implicit
   wrapping; inspect omission in unsafe mode without executing invalid inputs.

From Edition 2 use the approved fast bootstrap environment from Chapter 19.
Build both candidates in clean output directories. The two source observers
build disposable programs at the selected optimization level; Python compares
real loader and identity observations, not the CLI's output.

```sh
set -eu
for OPT in 0 2; do
  export OPT
  sh build.sh
  candidate="$PWD/build/O$OPT/lyric"
  for check in library identity; do
    python3 "graders/ch19/${check}_native.py" .
  done
  for check in library_loading unit_payloads status_layout propagation_admission \
    propagation_safety mandatory_handling error_static library_contract; do
    python3 "graders/ch19/$check.py" "$candidate"
  done
  python3 graders/ch27/precondition_guards.py --chapter=20 "$candidate"
  for mode in default soa debug both; do
    case "$mode" in
      default) set -- ;;
      soa) set -- --soa ;;
      debug) set -- --debug ;;
      both) set -- --soa --debug ;;
    esac
    for check in status_values propagation fallible_returns error_construction; do
      python3 "graders/ch19/$check.py" "$@" "$candidate"
    done
  done
done
```

All Chapter 20 checks are retained. Every command must exit zero. Execution
runners compare exact stdout, stderr, and exit status at C `-O0` and `-O2`;
`error_construction.py` includes two intended fatal runtime failures, not four
successful program executions. Compile-only rejection cases must report their
specified located diagnostics; a crash or unrelated rejection is not a pass.
The README beside these graders documents each case group and inherited harness
captions. Do not alter fixtures or expected answers to make your candidate pass.

Run the retained checks through Chapter 19 against both builds as well.
The walkthrough is separate from those regressions and human acceptance.

## Take it for a Spin

Use the native compiler built above with its adjacent library. Compile first.

```sh
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/errors.ly" <<'LYRIC'
func require_present(present:bool) -> Status {
    if !present {
        return Status.error(
            StatusCode.NotFound,
            "item is missing")
    }
}
func read_item(present:bool) -> Result<i32> {
    require_present(present)?
    println("reading item")
    return Result<i32>.Ok(7)
}
func main() {
    match read_item(true) {
        Ok(value) => { assert(value == 7) }
        Err(error) => { assert(false) }
    }
    match read_item(false) {
        Ok(value) => { assert(false) }
        Err(error) => { println(error.message()) }
    }
}
LYRIC
build/O2/lyric \
    "$work/errors.ly" -o "$work/errors"
```

Now run it explicitly:

```sh
"$work/errors"
rm -rf "$work"
trap - EXIT
```

Expected output, with no stderr and exit code zero:

```text
reading item
item is missing
```

The first call reaches the successful return. In the second, `?` tests the failed
Status and returns `Result<i32>.Err` before the print. The caller matches that
ordinary value and obtains an independent message copy. `require_present`'s
fallthrough is successful Status; it does not allocate error details. Nothing
here schedules a hidden shutdown sweep.
