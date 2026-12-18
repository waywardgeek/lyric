# Chapter 20 retained graders (directory ch19)

Follow the [native matrix](../../book/chapter-20.md#exercises) from Edition 2.
Set `candidate` to the absolute executable path for each build. The CLI uses
adjacent `stdlib/errors.ly`. The two native observers build against candidate
sources with `OPT` exported. Original C# observer entry points and historical
receipts are separate; they do not certify the Lyric candidate.

## Library loading and visibility (retained)

`python3 graders/ch19/library_loading.py "$candidate"` copies the binary into
a disposable deployment with synthetic library sources.

`library_loading.py` currently checks 13 outcomes: missing-library exact LYC007;
syntax inspection without library; cwd-independent adjacent discovery; unchanged
program import root; library import root and deduplication; public unqualified and
qualified lookup; private denial; reserved std denial; ordinary and bodyless name
collision denial; real emitted-C public calls at -O0 and -O2. CLI successes require
exit zero and empty streams unless stated; failures require exact located text and
exit one. Syntax output must parse as JSON. C executions require exact
`library\n`, empty stderr, and exit zero. Stable check labels appear in the runner.

## Library lifecycle (retained)

`python3 graders/ch19/library_native.py .` checks rollback after malformed
syntax, missing import and a directory role conflict. Compare codes and paths,
empty graph after failure, then exact membership and roles on retry in the same
compilation. Inspect live endpoints only.

## Unit enum payloads (retained)

`python3 graders/ch19/unit_payloads.py "$candidate"`

Two positive cases construct, return, and match ordinary and generic enums with
unit payloads. The shared emitted-C harness checks exit zero, exact stdout, and
empty stderr at `-O0` and `-O2`. Optional leading `--soa` and `--debug` select
emission modes. The inherited caption says "tuple"; these are enum cases.
Default-layout Debug and Release runs pass in the later integration campaign.
This receipt does not certify every layout. This is not a `?` or canonical Result test.

### Ordinary error-library values and production Status layout

`status_values.py` retains four execution cases: immutable field queries,
package-qualified factories, copied Status values with independent returned
diagnostic strings, and ordinary Result<i32>/Result<unit> construction and matching.
Queries use unmarked calls on `const self`, including immutable match bindings.

It accepts leading `--soa`
and `--debug` options and
uses the shared C -O0/-O2 harness. It does not certify propagation, mandatory
handling, or Err(OK) enforcement.

`status_layout.py "$candidate"` emits real production-SoA code, locates the
Status factory's return type via source-frame metadata, and compiles a C11
`sizeof(Status) == 4` assertion at -O0/-O2. Requires `cc`. No function body is
replaced. This is a size check, not a performance benchmark or debug-size promise.

Canonical fallible type identity (retained):

```sh
python3 graders/ch19/identity_native.py .
```

This native observer checks five outcomes using actual semantic
identities, including unrelated generic enum controls and analysis retirement.
It does not test propagation or certify broad lifecycle behavior.

## Propagation, returns, handling, and error construction (retained)

Use the chapter matrix for both builds. Run the four mode combinations for
`status_values`, `propagation`, `fallible_returns` and `error_construction`.
Only safe mode executes invalid Err inputs. Inspect emitted C in both layouts
with and without unsafe via `python3 graders/ch27/precondition_guards.py
--chapter=20 "$candidate"`. LYR015 must disappear in unsafe; static rejection
remains. Generated programs are checked at C -O0 and -O2.

- `propagation_admission.py`: ten compile-only controls/rejections for operand
  identity, fallible return context, final hooks, and nonunit return obligations.
- `propagation_safety.py`: two compile-only stale-borrow/last-use controls involving
  final-hook cleanup and propagation. These do not isolate the failure-only graph
  edge from normal-exit cleanup and are not proof of arbitrary cascade safety.
- `mandatory_handling.py`: twelve compile-only checks for ignored expressions,
  never-read local bindings, write-only bindings, real reads, and explicit discard.
  This is syntactic use, not proof that a program has inspected the success case.
- `error_static.py`: six compile-only checks. Explicit/implicit, qualified/grouped
  direct known-OK construction must produce LYC304; real errors and Ok(Status)
  remain valid. A checked direct null-backed record, or a zero-argument function
  whose sole statement returns that record, supplies the shallow static proof.
  Unknown helper computations remain guarded dynamically, not interpreted.
- `library_contract.py`: six real CLI cases using disposable compiler/library
  copies. Valid sources pass; malformed Status fields and concrete Result payload
  contracts require the exact located LYC304 diagnostic. This is not validation
  of every semantic promise or unused generic template. Two separate positive
  controls rename the private Status field and both Result payload fields. They
  emit and execute bare success, value extraction, and failure forwarding at
  C -O0/-O2, requiring exact `ok\n` and `missing\nok\n` stdout respectively,
  exit 0, and empty stderr. Lowering uses validated field identities, not spelling.
- `propagation.py`: six executions covering all four operand/enclosing fallible
  type combinations, once-only evaluation, short-circuiting, local cleanup, and
  counted success-payload survival.
- `fallible_returns.py`: one execution covering Status/Result<unit> bare return
  and fallthrough with local counted cleanup.
- `error_construction.py`: two successful executions and two specified runtime
  failures, exercising explicit and implicit Err construction. Failures require
  exit 1, empty stdout, exact located LYR015 and the expected main-only stack.
  They are runtime failures, not compile-time rejections; the inherited summary's
  separate rejection count therefore remains zero.

Compile-only runners reuse the Chapter 14 harness, whose inherited caption may
say Chapter 14. They require exit 0/empty streams for valid sources, or exit 1,
empty stdout and the exact intended located diagnostic for rejected sources.
A crash or unrelated diagnostic is not a pass. Execution positives require exact
stdout, empty stderr, and exit zero. No stale-borrow negative is executed.

These are focused tests, not a substitute for the retained cumulative suite,
construction chapter, independent reconstruction, or human acceptance. Dated
verification scope and unsuccessful setup attempts are recorded in the chapter's
development notes, not inferred from this command inventory.
