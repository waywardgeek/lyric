# IR foundation before classes: approved execution plan and core model

## Approved execution order

Bill approved proceeding with the order investigation recommendation. The current
fresh Chapter 8 implementation is preserved by local commit
`c13dd4260371891f615b424c8f73eb6ab69958ab`, explicitly incomplete/pre-IR, not a
completion or acceptance of its lifetime architecture. Review02's O0/O2 results
remain the baseline. No reset, push, installation, or bootstrap repair occurred.
Unrelated scratch work is excluded.

Bill approved rewriting the chapter roles, not mechanically swapping files:
new Chapter 8 establishes IR for the language through Chapter 7; new Chapter 9
adds classes and finalization on IR. Class-specific material in the old IR chapter
moves with the class extension. First classify existing checks by responsibility,
then migrate chapter files, grader directories, links and diagrams together, with
an old-to-new mapping. Historical receipt paths keep their original labels.
The Python graders and their instructions have moved. The [migration map](ch08-ch09-migration-map.md)
records the inventory and the limits of the routing checks. Execution order is:

1. Completed language through Chapter 7.
2. Structured execution/ownership IR foundation, using applicable Chapter 9
   teaching and graders; lifetime analysis and C emission consume that IR.
3. Re-execute the class/finalizer extension on IR, using current fresh type/member
   and runtime work where appropriate. The separately retired candidate remains
   prohibited as implementation input.
4. Reconcile the full class/IR contracts, verify applicable retained checks,
   compare implementation quality and cost, and commit completed boundaries.

Chapter 9's class-specific portions follow the base IR, not precede it. Existing
Chapter 8 behavior is preserved as a working comparison baseline during migration;
no public success path may silently omit lifetime checking while the new analysis
is incomplete. Temporary migration overlap is not the destination: remove the old
syntax-based execution/cleanup reconstruction at the verified cutover.

## Agreed core model

Four ordinary, identity-bearing classes, not counted IR nodes:

- `IrProgram`: derived execution representation owned by SemanticAnalysis.
- `IrFunction`: owned by its program and by the actual semantic declaration it
  implements. Generated destruction functions later have a distinct class-symbol
  role, not a fabricated source function. Each function owns all its IrNodes,
  including detached drafts; a separate body link selects its root region.
- `IrNode`: one operation or structured region. Ordered nesting is nonowning,
  separate from function ownership. A holder is an existing node, not another
  wrapper class. Node kinds/result categories distinguish storage, snapshots,
  addresses, logical places, control, and operations without a result.
- `IrOperand`: one ordered operand occurrence, owned by its consuming node.
  Its defining node keeps a reciprocal nonowning uses relationship. Repeated
  inputs remain distinct occurrences. This is an actual graph edge, not a
  translated set or map.

Literal payloads are immutable value data, not another identity-bearing object
family. Store permanent canonical type identities with maintained nonowning type
navigation; types are not analysis-owned and do not reclaim IR. Retain source
origins and actual selected-symbol relationships for diagnostics/meaning, not
lookup by copied names or an independent resolver. Exact source-origin lifetime
relationships must respect counted SyntaxNode semantics; do not label a counted
child refs membership nonowning merely because the old diagram did so.

### Preserve the syntax behind an IR operation

Keep `SyntaxNode` counted. During speculative parsing, local holders keep drafts
alive and abandoning a draft releases it without an arena rollback or an explicit
class-wide destruction effect across recursive calls. The accepted source root
and ordered child memberships keep the tree alive. Counting governs lifetime,
not immutability or notification of changes. No memory saving is assumed here.

**Phase rule:** while an analysis depends on a source, keep its bytes, accepted
root, node contents describing syntax, and tree links stable. Do not detach,
replace or discard syntax underneath IR. This does not freeze analysis facts or
pass-local scratch. Transform execution by editing IR, not by rewriting its origin.
Preflight a proposed source/tree replacement separately. Refusal preserves the
old tree, analysis and IR. On success, retire the dependent analysis including
its IR before replacing the accepted tree or bytes. Reanalyze before publication.

**Recommended representation:** give `IrNode` a direct nullable counted `origin`
field for the actual `SyntaxNode`, absent for unanchored structure. Several
operations can share one origin. This is a retaining field, not a weak link and
not a reason to add a list of IR users to every syntax node. Releasing an IR
node drops its reference, not the tree's. The reference keeps the node alive,
not its ancestors, source bytes, or the validity of facts derived from it.
Do not copy a `Position` onto each operation to avoid following the origin.
For a source body, follow the node's owning function to its actual declaration
symbol, then `declaring_source.get_parent()` to the `SourceFile`. The declaration
pass already attaches both top-level functions and methods. For a call in A to
a function in B, use A's file with the call syntax, not B's file from the callee.
Compute `semantic_position(source, origin)` when reporting a diagnostic or
emitting a runtime site; `span.start` need not be the text anchor. Unanchored
structure has no invented position. Generated destruction has no source function:
when adding it in Chapter 9, distinguish a caller's site from a class declaration
site. Origins explain where execution came from; they do not supply execution
order, operand definitions or cleanup to the backend.

Check both directions of independence: two operations can share one origin and
retiring either or both leaves the accepted tree intact; a refused replacement
leaves the old IR usable, while a successful replacement retires it first.

### Mutation and deletion invariants

- Validate same-function endpoints and attachment preconditions before mutating.
  Refusal leaves both ends unchanged.
- Add/remove/replace operations maintain both operand-consumer and definition-use
  links before returning; do not split reciprocal work across callers.
- Detaching an operation from execution order does not destroy it; its function
  still owns it. Detached drafts cannot appear in published executable IR.
- Agreed rule: deleting a definition clears its definition-use links but preserves
  the operand occurrences, their order, and their consumers. A required definition
  is now absent, so publication validation rejects the draft. Do not cascade-delete
  consumers, remove operand slots, or treat missing operands as silently optional.
  Bill emphasized that ordered shape carries part of the operation contract: an
  Add must retain its two input positions even when their definitions disappear.
- Deleting a consumer destroys its operand occurrences, removing definition uses.
  Deleting the function destroys all its nodes, including detached drafts, through
  generated maintained-relationship teardown. Never inspect saved destroyed nodes
  or retain raw successor handles across destruction.

Bill approved the diagram and the deletion invariant after discussing both
endpoints: IrNode.uses enumerates operand occurrences; IrOperand.definition
links back to their defining node. Two uses of one definition are two occurrences,
not two copies of the defining node.

### First model checkpoint (not a lowering or publication result)

`src/common/ir.ly` declares these four classes and their maintained relationships.
`src/ir/model.ly` checks edits before mutation. A newly attached leaf needs no
ancestor walk after rejecting self-attachment. Subtrees still require a cycle check.
Checked factories return `Result<unit>`; follow the owner link after success. The
initial handle-bearing Result draft failed bootstrap LYC306 VariantField; no
bootstrap change. This does not establish a general restriction on all Results.

Local `build/ch08-ir/model02` O0 build and `graders/ch04/check.py --chapter=9`
passed (82 cases; still the class-capable frontend). In `probe01` the first copied
driver failed LYC306 Member on a chained getter. Binding the reacquired node to a
typed local worked. Its `build02` and `--check-library input.ly` passed with the
production model and two real functions. The probe checked duplicate and foreign
attachments, cycle refusal, repeated operands, deletion and redirect, loop and
parent detachment, surviving syntax and removal of type and symbol links including
detached drafts on program teardown. Not evidence of source replacement, leak
freedom, validation, lowering or IR execution. C# model reference: `1aa497c`,
`compiler/Common/IR.cs` and `compiler/IR/Model.cs` in this repository.

### Scalar construction checkpoint (not yet a publication path)

`ir_lower` first establishes source bodies and parameter addresses. A local or
parameter selects its unique Local or Borrow via `ir_users`; reads and writes
use that node through operands, not another symbol selection. Function symbols
still have many Call users. No storage dictionary or second backlink is needed.
Check unique storage at construction and publication, not by banning incomplete
replacement drafts in the graph editor.

One iterative work stack covers expressions, statements and structured control.
An unfinished consumer is already in its arena. Attach its ordered operands as
children complete; append it to execution order only after the last input. This
means arena order need not be definition order. Capture a compound assignment's
old value before its RHS. Keep the current result distinct from the most recently
appended instruction: cleanup can follow a result without replacing it. A skipped
short-circuit arm yields the saved left operand. An else-if executes inside Else.
The nearest enclosing While is the target in both its condition and its body.
Reference: scalar portions of `1aa497c:compiler/IR/Lowering.cs`, not its collection
model or ordinary aggregate argument transfers.

Local evidence under `build/ch08-ir`: entries01 checked parameter roles and
teardown in a copied driver. An eager-only expression draft built but was
superseded by the shared walk. structured01/build failed LYC306 Member advancing
an optional initializer cursor; binding the checked annotation to a typed local
before following its sibling fixed the build (build02, O0). No bootstrap edits.
structured01/probe01 copied 68 inputs before its driver change. The build and
20 positive scalar sources each exited zero with empty stderr; the marker after
lowering and teardown matched for each. It checked attached non-root nodes,
resolved operands and present loop targets, not operation validity or execution.
No public inspection, negative case, independent interpreter, IR lifetime pass,
IR-backed emission or chapter completion is established by that probe.

### Scalar validation checkpoint (not yet inspection)

`ir_validate` checks source body coverage and each fixed function. Walk the
parentless root by child/sibling/backlink. A maintained child has just one
parent, so the rooted walk cannot visit it twice. Require the right function
at every visit and the same total as the arena. Check operand and reverse use
endpoints, region shapes and enclosing loop targets. Check typed definitions
before using their types in local operation contracts, including unreachable
suffixes. Use the existing numeric rules, parameter sequence and storage symbols.

For reachable execution, an available definition has one temporary flag. A
stack records definition order so leaving an arm clears exactly its suffix.
Only the If result escapes. Keep the whole yielded condition prefix through
the body. At the first reachable break in a condition, save the depth before
entering the direct child containing the break (or the current depth for a
direct break). Later exits can only extend that prefix: neither arm-private nor
body-private definitions escape. Otherwise the false test is the first exit.
Continue is not an exit. Keep immutable control entry depth separate from loop
exit depth for transfers targeting an outer loop. Capture the walk result and
clear all remaining flags on success or failure. This is not a pending-Move,
initialization or lifetime proof. No performance measurement.

Reference `1aa497c` Validation.cs, ExecutionValidation.cs and execution scenarios
in tools/probes/ir-model.cs. Under build/ch08-ir, execution01 tested the execution
pass separately. validation01 builds 1 and 2 failed LYC306 Member on optional
node parent navigation. Typed locals for the parameter cursor, root and ancestor
worked (build03 O0). Copied driver probe01 matched 71 inputs before hooking;
build plus 20 positive scalar sources and two mutation sources passed with empty
stderr. Mutations exercised a detached constant, missing payload after Return,
forward and branch-private uses, break vs continue before a condition result,
repair and scratch clearing. Not the public grader, independent evaluation,
all malformed graphs, O2, ownership, or IR lifetime analysis.

### Scalar inspection checkpoint

The driver treats `--inspect-ir` as a library check with the normal unsafe policy
and no layout flag. Syntax lifetime checking still runs. Only inspection lowers
at this milestone. `ir_inspect` empties its buffer and validates before assigning
any labels. Traverse program functions and their node arenas, giving each node
a function-local number and each declaration or selected symbol a document-wide
number on first encounter. A forward call can label a function before its body.
Write the flat graph through actual links, then clear labels by the same walk.
No recoverable failure between label assignment and cleanup. Source offsets use
the enclosing declaration's file. Reference: `1aa497c` Inspection.cs and driver.

Under `build/ch08-ir/inspect01`, build failed LYC306 Byte on a comma character
literal; explicit u8 punctuation worked. O0 build02 and unchanged `python3
graders/ch08/ir.py build/O0/lyric` passed (21/21 and snapshot-order self-check,
empty stderr). Separate process invocations produced byte-identical safe dumps
for forward.ly; distinct same-spelling parameters and correct forward target.
Unsafe erased assert, changing the later function label from 4 to 3 without
changing selection. Layout option refused with exit 2 and empty stdout.
This is not same-process reinspection evidence, O2, ownership, IR lifetime
analysis or IR C emission. Audit fixed JSON fragment allocation and enum spelling
costs with the whole chapter. No bootstrap changes.

### Scalar references in inspection

The consumer determines whether to load or forward an address. Unwrap checked
acquisition and grouping with `semantic_acquired_node` but advance from the
original argument to its sibling. A reference parameter receives the caller's
address (zero operands); a local alias takes one exact-type address operand.
Forward that definition directly. No extra anonymous Borrow per `ref` marker,
no Store to initialize an alias. Compare `1aa497c:compiler/IR/Lowering.cs`.

`build/ch08-ir/refs01`: O0 build, scalar 21/21 plus snapshot self-check,
unchanged ownership evaluator subset ref-local and ref-forward (2/2), and
three diagnostic cases passed, zero status and empty stderr. From n=2 before
a later argument writes 9, passing `ref n` to a value formal returned 2;
`const ref n` to a const reference formal observed 9. A const alias loaded for
return also passed. The public ref-return fixture uses arrays, not covered here.
No IR lifetime, C emission or optimized compiler claim.

### Temporary array addresses in inspection

Bill approved extending AddressOf and the independent evaluator to borrow an
owning array Value's descriptor, not manufacture another Local and Move. The
callee receives an address, not a heap handle. Caller cleanup uses the original
holder. A field Place still requires generation capture. No fixture or expected
answer changed. The condition check follows AddressOf back to its actual owner.

`build/ch08-ir/address01` returned 7 without a simulated copy for first([7]),
but two successive calls kept both arrays until return. Balanced cleanup did
not establish timing. In address02 the first release precedes the second literal.
O0 build, both examples, scalar 21/21 and snapshot self-check, reference subset
2/2, and evaluator mutations all exited zero with empty stderr. Clearing the
parameter through the callee also cleared the caller holder; taking a scalar
address as an array holder failed the evaluator predicate. These last two tests
mutated a dump, not source or the compiler validator. This increment handles
scalar-element literals in the root body and scalar indexed reads. Nested owner
regions, local array ownership, moves, IR lifetimes and C emission remain open.

### Root array slots and transfers in inspection

Predeclare function identities and roots, then define parameters at the start
of each function walk, with its own cleanup context. This supersedes the first
pass parameter setup in entries01. Use checked owns_array for local storage.
Create the empty owning slot before saving statement depth. The initializer's
owners are above that boundary and cleaned at statement end; the slot survives.
A borrowed address on the RHS needs Copy before replacement even for a=a.
Move the incoming owner before freeing the old contents. Return can instead
move an eligible whole local before cleanup. Check Move source and single use
and require Move for owning Store and Return. Pending-transfer execution checks,
nested owner regions and IR lifetime analysis remain outstanding.

build/ch08-ir/local01: LYC342 after changing the implementation signature alone,
then LYC302 from shadowing the call parameter cursor. Restored the public
signature and named the entry cursor separately. O0 build03, owners (9/9:
ref-local, ref-forward, ref-array, index-read, literal, copy, replace, return,
parameter; copy/replacement mutations), scalar (21/21 plus snapshot mutation)
passed with empty stderr. Common comment corrected after build. Probes 3/4:
self-replacement, returning a local and late initialization passed. The checker
rejected `var a=[4]; let b=a; b=[8]` with LYC308 before lowering. The separate
mutable probe with `var b=a` returned 8 through a. Preserve the discrepancy with
aggregate write-through semantics for resolution, not a changed expectation.
No optimized compiler, C or chapter acceptance claim.

### Fixed array binding correction

Bill confirmed that the C# compiler returns 8 for the rejected alias example.
The permission rule was already agreed: a fixed array binding is not a frozen
descriptor. Apply single assignment to non-array value bindings before and
after RHS evaluation, on loop writes and on writable reference acquisition.
Read-only storage permission is independent. Under build/ch08-ir/let01, O0
build, three independent IR evaluations returning 8 (alias, owner, owner via
ref), five rejections (308 twice, 323 twice, stale element 326), and Chapter 7
run.py 112/112 passed. The retained executions still use pre-IR C emission.

## Cleanup registration belongs to ownership creation

When lowering establishes an owning IR holder, that operation must also push
its node handle onto the lowering context's cleanup stack before returning. A
caller must not remember a second unrelated registration operation. The stack is
an array of IrNode handles, not cleanup wrapper objects or copied type/symbol
records. Bill tested a simple ordinary-handle array example in his foo.ly: creating
more objects of the same type did not invalidate those handles. That report is
bounded evidence, not verification of the future compiler lowering implementation.

The context may reuse the buffer's capacity between functions, resetting its
logical length. No process-global stack. The function owns the referenced nodes;
no IrNode is destroyed while the stack is in use, including through failure
cleanup or parent retirement. Clear the stack before retiring the IR. Do not keep
array-slot borrows across pushes that can relocate the stack buffer.

Each cleanup region records a stack depth. At fallthrough, return, break, continue,
or another applicable exit, emit actual cleanup IrNodes for the exited stack
suffix in reverse order. Emitting one exit must NOT pop the compile-time stack:
sibling paths still need the obligations. Truncate it when finishing lowering the
region. Capture and transfer/retain the outgoing result before exit cleanup.

Bill agreed to explicit per-exit cleanup for the first IR implementation, not a
shared goto/return-variable epilogue with initialization flags. Registering holders
is lowering bookkeeping; the inserted cleanup nodes are the authoritative
execution seen by analysis and emission. Lifetime analysis traverses fixed IR and
updates facts/scratch, without creating or destroying IR nodes. Summary facts may
grow to convergence. Destroy the candidate outside the active traversal on failure.

Registration is not runtime occupancy, definition availability, or pending-release
state. A skipped definition must never be read by cleanup; transfer clears the old
obligation; an empty counted holder can be released safely. Reverse cleanup order
must mix arrays and counted values rather than sort by type. The exact boundaries
for statement temporaries, first-if conditions, nested else-if regions, loop
iterations and transfers must be expressed in lowering, not independently
reconstructed by the analyzer and emitter. Do not force lexical syntax nesting to
stand in for these execution extents.

## First integrated increment

Implement Common declarations and relationship operations within the agreed model,
then scalar structured lowering, validation and deterministic inspection using
the [Chapter 8 scalar runner](../graders/ch08/ir.py), including its diagnostic
case and dynamically extended list. Predeclare function bodies for recursive
calls; lower resolved names/types rather than re-resolve spelling. No source
language expansion, CFG/SSA conversion, optimizer, or new framework is needed.
Scalar inspection is an intermediate milestone, not completion of the approved
IR/lifetime pipeline. No additional public acceptance gate is introduced.

Next add array/reference ownership and explicit cleanup with IR-based lifetime
checking, preserving Chapter 7 negative diagnostics, then class construction,
counting, destruction and finalizer effects. C emission must eventually translate
validated/analyzed IR, never reconstruct ownership from syntax. Preserve the
existing emitted runtime/allocator implementations where behavior already agrees.

## Contract reconciliation before the affected slice

- Replace obsolete type-owned/destructible canonical IR dependencies.
- Preserve borrowed aggregate reads; fix stale grader-guide copy prose rather than
  restoring implicit copy behavior.
- Field cleanup order is resolved with Bill: reverse declaration order, after
  the user finalizer and before slot reuse. Correct the old IR chapter's contrary
  wording; do not change the working runtime to forward cleanup.
- Lifetime validation is not just structural graph validation. Run effect/lifetime
  analysis before --check success, inspection publication, or C publication.
- Existing source and IR graders remain external checks; align contracts without
  weakening diagnostic or ownership sensitivity.

No measured performance or code-size reduction is promised. The purpose of this
reordering is to remove duplicate accounts of execution, and then measure/review
what was actually simplified.

### Indexed storage and nested literal inspection

Address selection now yields the element slot. Only scalar reads schedule a
Load. BeginStore attaches that exact address before scheduling the RHS. For a
nested literal, copy a borrowed child at evaluation time but delay moves until
all children have completed. Redirect each draft operand to its transfer, not
the owner. This separates snapshot order from transfer order without an extra
argument array. Under build/ch08-ir/index01 the O0 build, 14 ownership cases
(ref-, index- and nested, including index-order mutation), and 21 scalar cases
(with snapshot mutation) passed, zero statuses and empty stderr. Root-body
subset only; no early-exit, pending-transfer or IR lifetime proof.

### Array mutation inspection

Use the checked method tag. Select the receiver under Member before visiting
the call's argument, skipping the member name. A nested push needs an independent
element before growth: snapshot borrowed input, move the owner into the push.
Require address receiver, unit result and integer size or exact element type.
Under build/ch08-ir, methods01 failed LYC201 on unbraced match arms; methods02
used a statement match. O0 build and 15 ownership fixtures (capacity-, push,
reserve, resize, shrink, truncate and mutate- prefixes) passed with empty stderr.
Not yet structured-region cleanup, IR lifetime analysis or C emission.

### Structured owner regions

Lower the tail directly as an expression, not a separate statement whose
cleanup might precede the outgoing capture. Copy a borrowed array result,
move the resulting owner before cleanup, then yield. Restore depth even for
an arm with no continuing path. Register the If result only at completion.
FinishLoop remembers the enclosing loop depth. The false guard arm releases
the condition suffix; normal backedges and transfers release the suffix from
the current loop entry. Never clean condition holders unconditionally after
a loop. Under build/ch08-ir/regions01 the O0 build, 50 non-string ownership
cases (including copy, replacement and index mutations) and 21 scalar cases
(including snapshot mutation) passed, zero statuses and empty stderr. Not a
pending-transfer proof, IR lifetime analysis or C emission result.

### Decoded byte payloads and full inspection suites

Use the checked SyntaxKind.String, not SyntaxKind.Literal. Shared
semantic_literal_token locates the decoded token by offset. Intern exact
bytes as an immutable Sym payload of NewArray; inspection reads its bytes
once. Require [u8] and no element operands. Each execution still constructs
an independent mutable array. The original emission path uses that same
token lookup until IR cutover; the IR backend must use the payload directly.

build/ch08-ir/bytes01 built but got 50/57: the Literal guard missed all
seven string cases; scalar stage skipped. Corrected bytes02 O0 build and
unchanged graders/ch08/{ownership,ir}.py passed 57/57 and 21/21 plus index,
copy, replacement and snapshot mutation checks; all three statuses zero and
stderr empty. No O2, pending-transfer validation, IR lifetime or IR C proof.

### Pending transfers in execution

Operation validation guarantees each Move exactly one consuming occurrence.
Count outstanding moves per open region and in total. Log only decrements of
outer counts, by depth on the control stack. Restore for the sibling. When
both arms yield, neither can have consumed the same inherited move as the
other, so their union contains every inherited move. A single yielding arm
keeps only its changes. A yield must leave no region-local transfer; a return
must leave none anywhere. Loop edges require no outstanding transfers from
inside that loop AND the original total. Without the first test a newly
created move could mask consumption of a different inherited one. Compare
1aa497c ExecutionValidation.cs. Not an alias or holder-liveness proof.

build/ch08-ir/pending01 failed LYC306 Assignment on a compound field update.
Ordinary field assignments in pending02 passed O0 build, 57 ownership and
21 scalar cases with empty stderr. In probe01 the first return mutation
reached repair but insert_before arguments were reversed (LYR010). Detached
child first, attached neighbor second. Copied build02 and return02, break02,
continue02 passed, empty stderr: moving Store past the exit preserved structure
and operation validity but failed execution. Repair restored whole validation
and inspection with Store before both releases and the exit. These probes do
not exercise every cross-region undo path. No O2 or IR-backed C claim.

### IR storage mutation discovery

Follow SelectIndex through its descriptor operand, incrementing depth. Follow
local Borrow and AddressOf without changing depth. Stop at a formal Borrow
or independent holder. At calls substitute the actual storage for each exported
formal and add the effect depth. FreeArray during replacement, not scalar Store,
invalidates old contents. Queue callers through selected IR operations when a
body exists. Only a new fact schedules work; remove before walking to allow
recursion. The old pre-lowering path still uses syntax caller links.

build/ch08-ir/storage01: production O0 build and probe01 copied build01 and
check01 zero with empty stderr. 73 inputs matched before disabling syntax
lifetime in the copy only. After validation, checked empty incoming summaries,
mutual recursion through the second formal, forwarding an indexed actual at
depth one, alias replacement, independent copy, exact single facts and queue
drain. Marker and all five JSON function names verified. A premature receipt
listing failed before check01 existed; the actual job ended successfully.
Not yet ordered requirements, stale-use diagnostics, reanalysis after edits,
IR cutover, C emission or optimized verification.

### Ordered storage requirements (construction checkpoint)

Walk once for each exported mutation, with an address flag meaning that
this cause may have happened since capture. Validate inputs before starting
an address's new history. Only actual uses need root resolution: walking
unexecuted operand chains indiscriminately could encounter unreachable cycles.
At a call, substitute the callee's ordered requirements through actuals as
well as propagating the mutation. A changed requirement schedules callers.

Save incoming flags per open region. Join only continuing alternatives.
A returning arm contributes nothing after the choice; a continue contributes
to the growing loop header, not to exits. Keep false and break exits separate
from backedges. The baseline sweeps the arena per transition and retains
frame capacity on address definitions; revisit cost during integration review.

build/ch08-ir/ordered01: O0 production build, probe01/build01 and check01
all zero with empty stderr. Verified 73 copied inputs before isolating IR
from syntax lifetime. Exact effect and requirement checks on forward, before,
after, stop, join and repeat; marker and six JSON names checked. Empty queue
and cleared scratch verified. Not public diagnostics, local validity, IR C
emission, optimized verification or chapter completion.

### Local stale storage and active selections (isolated checker)

Use the same structured walk after ordered summaries converge. Validate each
address input before acquisition. Check all mapped requirements before applying
call mutations. A local mutation invalidates previously executed captures of the
same root at greater depth. Seen guards provenance traversal, not validity.
Do not walk unexecuted operand chains. Clear per-node scratch even on refusal.

An alias declaration tells us which slot, not when a later assignment or method
selected it. Use a single-input unnamed Borrow for this selection of a named
alias. SelectIndex already marks an indexed destination. Follow uses to the
first input of the consumer. Protect through evaluation of the remaining inputs,
restore enclosing protection when leaving nested control, and end protection
before the consumer mutates. Diagnose the invalidator immediately (LYC324), not
a subsequent stale use (LYC326). Keep the actual argument or selected syntax on
the operand when its occurrence, not the operation token, is the diagnostic site.

Under build/ch08-ir/stale01 the initial build hit LYC309 (explicit return needed
after the loop); build02 passed. First syntax-disabled probe: 95/112, fourteen
wrong stale sites and three active-selection errors misreported as stale.
After correction, production O0 build03 and stale02 inspection 57/57 ownership,
21/21 scalar passed. In stale02/probe all 73 inputs matched before replacing the
two syntax lifetime calls with lower, validate, check storage and scratch checks.
Copied build and unchanged Chapter 7 runner 112/112 passed. All five final
receipts zero, stderr empty. Verified generated call followed by both scratch
assertions. Not production cutover, edited-graph reanalysis, unsafe policy audit,
O2 compiler, IR-backed C or chapter completion.

### Production IR checking (not IR emission)

After frontend checks, build one program, lower, validate and solve storage
before any successful check, inspection or C output. Reject classes at the
Chapter 8 declaration boundary. A non-source error with no diagnostic is a
failure too. Do not interpret a zero diagnostic code as permission to publish.
The driver serializes immediately without an intervening edit. The editable
inspection entry checks again. Clear the pending queue and retire summaries
on return from storage analysis, including rejection, before a future edit.
The driver destroys failed compilations. Old syntax lifetime functions are no
longer the checking path; their removal and IR-based C bodies are still due.

build/ch08-ir/cut01: private wrapper forwards --fast to C# Release for both
C and header, O0 candidate. Incorrect trailing chapter selector gave usage
errors (0/82); selector before executable fixed the harness. Production 82/82
semantics, 112/112 arrays, 21/21 scalar IR and 57/57 ownership IR. Unsafe
probe setup failed first under sh process substitution, then sourcing a pipe;
direct subprocess run passed 56/56 unsafe checks. Dump confirmed condition,
assert, print in order with the condition result feeding assert once. Seven
successful receipts zero with empty stderr. Not a checked bootstrap build,
edited-graph test, performance comparison, O2 candidate or chapter acceptance.

### Profile the stack pop, not just the list

Bill's method: default to doubly linked, profile the working system, revisit
representation for memory and speed, and apply the lesson on the next design.
Automatic removal of parent fields used only by relationship maintenance is a
future compiler idea, not implemented here. Local selections use both directions.
Control transitions and focused summary passes still visit the arena.

Private build/ch08-ir/scale01 rejected a package declaration (LYC306).
scale02/time.py: median of three separate O0 --check invocations in ms on one
main with a=[1] and 1,000 pushes. Plain 7 / a[0]: before 121.92 / 218.94;
root selections 96.86 / 170.48; parentheses 95.93 / 169.53; named slot
27.67 / 42.82. Last 500: 14.89 / 22.22. macOS sample on 6,000 read/push
statements after the relationship change identified lowering. Generated C
showed the whole stack copy even with parentheses. Borrow then copy one task
or execution frame; verified struct copy at both sites. Not isolated timings
for the two sites. scale03–05 fast bootstrap O0 builds each passed 82 semantic,
112 array, 21 scalar and 57 ownership cases. Not a memory measurement,
checked bootstrap, O2, C# acceptance comparison or general complexity proof.

### Retire syntax lifetime reconstruction

After production cutover, remove the unused syntax walk and branch/loop state,
including the two frame arrays and scalar scratch fields on every SyntaxNode.
Drop the frontend caller registrations: a redirected IR call must schedule its
actual enclosing function, not the caller inferred from a syntax binding.
Keep the pending queue and two-owner effects and requirements. Chapter 9 must
model implicit release dependencies too; explicit calls alone won't cover them.

build/ch08-ir/retire01: fast bootstrap O0 build, semantics 82/82, arrays 112/112,
scalar IR 21/21 and ownership IR 57/57, all statuses zero and stderr empty.
No peak memory measurement, optimized candidate or IR-backed C evidence yet.

### Output preparation (transitional)

C and inspection can share one scratch output_id per node and symbol: label
from arena and symbol relationships, not syntax order, and clear after each
nonoverlapping output. The constant pool now uses exact IR byte Syms. The old
body still consumes source tokens to look them up; don't expose editable C
until all bodies consume the same graph. Clear provisional C on failure and
reject internal errors even when there is no source diagnostic. Class-specific
labels will need their own traversal when Chapter 9 admits classes again.

build/ch08-ir/output01 fast O0 build and semantics 82, arrays 112, scalar 21,
ownership 57 passed, five statuses zero and empty stderr. Removed one obsolete
comment afterward. No edited graph, failure-path or IR C proof from these runs.

### Function signatures from validated IR

Walk program.functions twice, prototypes before definitions. Follow each
parameter's unique validated storage user to distinguish Borrow pointers from
Local slots. No parameter search per instruction. Remove class syntax scans
at the Chapter 8 boundary. Chapter 9 needs class declarations and explicit
counted-parameter actions on IR, not restored syntax cleanup. The transitional
body still visits the declaration's Block. No IR C marker or editable C entry yet.

Private fast O0 signatures01 failed LYC201 after collapsing two loops and
leaving one extra brace. signatures02 corrected the join: build, semantics 82,
arrays 112, scalar 21, ownership 57 passed, statuses zero and stderr empty.

### C bodies from validated execution

Walk the arena for declarations, then the execution tree by child, sibling
and parent for control and assignments. The tree gives the return path without
an action stack. Local is a C slot, other addresses are pointers. No inferred
cleanup, syntax body path, token literal lookup or second naming table. The
numeric helpers take IR tags and types. The driver uses emission_checked only
immediately after checking. Editable emission_program reruns ir_check first.
Reference: 1aa497c compiler/Emission/Compilation.cs IR dispatcher; ordinary
arrays here borrow caller descriptors rather than transferring at calls.

build/ch08-ir/body01 fast O0 build, semantics 82, arrays 112, scalar 21,
ownership 57, IR C 30, discarded result both C levels, runtime 80, control
250, unsafe 56. Copied probe matched 70 inputs before the driver hook. Emit,
refuse malformed payload, refuse missing allocation site, verify empty buffer
and cleared sample labels, restore site and emit changed byte Sym. Source
still said original; native O0 and O2 printed edited. All 16 saved stages
zero with empty stderr. Not checked bootstrap, O2 candidate, lifetime edit
coverage, leak proof, acceptance benchmark, whole audit or chapter completion.
