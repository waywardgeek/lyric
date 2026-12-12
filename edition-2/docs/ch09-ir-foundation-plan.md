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
No renumbering has occurred at this checkpoint. Execution order is:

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
not two copies of the defining node. No IR code has been implemented yet. Exact
source-origin lifetime and later operation details still need normal design review;
the core-model approval is no longer a blocker.

## Cleanup registration belongs to ownership creation

When lowering establishes an owning IR holder, that operation must also register
its cleanup obligation in the correct execution extent before returning. A caller
must not remember a second unrelated registration operation. Ordered cleanup
membership refers to the holder IrNode itself, not a copied type/symbol or a
CleanupEntry wrapper. Removal/destruction maintains both ends.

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
existing Chapter 9 scalar cases (12). Predeclare function bodies for recursive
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
- Resolve generated field cleanup order explicitly (Chapter 9 says declaration
  order; current class implementation uses reverse order).
- Lifetime validation is not just structural graph validation. Run effect/lifetime
  analysis before --check success, inspection publication, or C publication.
- Existing source and IR graders remain external checks; align contracts without
  weakening diagnostic or ownership sensitivity.

No measured performance or code-size reduction is promised. The purpose of this
reordering is to remove duplicate accounts of execution, and then measure/review
what was actually simplified.
