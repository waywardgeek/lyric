# Investigation: execution/ownership IR before class lifetime analysis

Status: Bill approved proceeding with the recommended sequence: preserve the
current work in an incomplete pre-IR checkpoint, establish the structured IR
foundation with IR-based lifetime analysis, then re-execute classes on IR.
This approval does not accept the old lifetime architecture as chapter completion.
The investigation below records the evidence and original proposal. At approval,
no IR implementation, chapter renumbering, or workspace rollback had occurred.
Critical IR ownership/use-definition/deletion design remains to be worked through
with Bill before implementation; no push, installation, worker, or bootstrap repair
authority is added. Current fresh Chapter 8 work may be reused where appropriate;
the separately retired candidate remains excluded.

## Question and finding

Bill asked whether Chapters 8 and 9 are in the wrong order and prefers re-executing
the current chapter after IR if it significantly simplifies the implementation.

Recommendation: introduce a structured execution/ownership IR foundation for the
completed Chapter 7 language, migrate execution-sensitive lifetime analysis and
C emission onto it, then re-execute the class/finalizer extension on that foundation.
This is not a literal swap of the current chapter texts. The existing Chapter 9
assumes fully checked Chapter 8 input and removes emitter reconstruction, but does
not explicitly replace the syntax-based lifetime checker.

The expected simplification is architectural and substantial: define evaluation,
address capture, ownership acquisition, transfer and cleanup once in IR; analyze
and emit those same operations. There is no measured speed or line-reduction
estimate. Branch joins, loop convergence, alias reasoning, occupancy, finalizer
effects and dependency-driven interprocedural summaries remain necessary.

## Evidence inspected

- Complete current book/chapter-09.md and graders/ch09/README.md, including
  structured execution, ownership, validation, C emission and completion contracts.
- book/figures/ch09-relationships.md, ch09-ownership.dot, ch09-meaning.dot.
  Initial guessed ch09-common.dot path did not exist; actual files read afterward.
- Actual current semantic_check and main driver handoff: source checks complete,
  then lifetime_discover_effects and lifetime_check_borrows run before successful
  check result and emission. This provides a potential seam for typed lowering.
- Representative actual IR and ownership fixtures and targeted C-emission fixture
  reads. Source-only AST inventory: ir.py CASES12, ownership.py CASES92,
  c_emission.py CASES33. This is not execution evidence or a full review of every
  fixture/evaluator path. discarded_result.py is a separate regression runner.
- Current Chapter 8 cleanup prose and preserved review02 results. Its diagnosed
  first-if temporary-release defect demonstrated a disagreement between checker
  and emitter reconstruction despite the earlier public layout passes.

## What Chapter 9 already provides

Structured regions and If/While operations, not a basic-block CFG/SSA rewrite;
explicit value/address/place distinctions; actual operand use/definition links;
explicit retain/release, copy/move/clear, array and object operations; source origins;
structural/availability validation; independent evaluators; C emission from IR.
The chapter requires removing the permanent syntax-to-C ownership fallback.

Scalar IR fixtures need no classes. Array ownership can be introduced on Chapter 7
semantics. Class construction, destruction bodies, finalizers, counted class handles,
class fields and layout cases require the class extension and can follow the base
IR rather than serving as prerequisites for it.

## The important missing step

Current Chapter 9 describes lowering already checked source. Its validators and
evaluators do not claim full alias-sensitive liveness checking. Merely adding IR
there would leave the large syntax-based lifetime walker intact.

Proposed pipeline:

    parse -> name/type/source-rule checking -> lower explicit execution/ownership
          -> validate IR -> infer effects/check lifetimes on IR -> emit C from IR

Keep ordinary source type/name rules in the frontend. Move execution-sensitive
storage/object validity and release-effect reasoning to explicit IR operations.
The frontend must not publish --check success merely because type checking passed.
Invalid-lifetime programs may be represented internally, but must be diagnosed
before C output; retain source origins and existing diagnostics. Lowering must not
assume that an input has already passed the analysis it is intended to enable.

Register cleanup when creating an owning IR holder, through one operation that
establishes the complete relationship. Lower cleanup boundaries once. Analysis
and emission must not independently classify syntax to reconstruct them. Values,
logical places and captured addresses must remain distinct: already-loaded scalars
survive cleanup, a saved object handle may support post-allocation field lookup,
and a captured reference address does not gain that protection.

Explicit release is not equivalent to unconditional finalization: possible holder
occupancy and finalizer effects still need correct conservative reasoning. Array
operations and generated destruction functions must expose relevant effects too.

## Reconciliation needed before execution

1. Permanent canonical types: Chapter 9's prose/meaning diagram still gives types
   ownership of IR and describes type destruction invalidating nodes. Current types
   are permanent identities. Do not port those reclamation assumptions. Keep actual
   analysis/function/symbol dependencies and agree node ownership/deletion rules.
2. Field teardown order: Chapter 9 says declaration order in its destruction text;
   current Chapter 8 implements reverse declaration order. Resolve the intended
   contract and retain ordering tests; do not silently change runtime behavior.
3. Aggregate reads: Chapter 9's main text correctly preserves borrowed aggregate
   reads, but its grader README has stale recursive-copy wording for field reads.
   The inspected explicit-copy fixture uses `copy c.a`, consistent with current
   semantics. Audit remaining contracts just in time; do not infer grader changes
   are necessary from prose alone or restore the retired implicit-copy policy.
4. Lifetime placement: explicitly make IR the execution authority for safety, not
   only an emitter input or inspection artifact. Existing negative Chapter 7/8
   cases remain binding; independent positive IR evaluators do not replace them.
5. Critical model discussion: agree ordinary/counted/value roles of IR objects,
   authoritative body/region ownership, operand use/definition relationships,
   holder registration/order, and complete mutation/deletion invariants before code.
   The existing diagram is an input to that discussion, not automatic approval.

## Proposed recoverable sequence

1. With Bill's approval, preserve the current Chapter 8 implementation/evidence in
   an explicit incomplete/pre-IR checkpoint, not a completion commit. No reset or
   reuse of the separately retired candidate. Current fresh work is the baseline.
2. Agree and teach the IR model and new pipeline. Establish the scalar execution
   path with existing structured control, evaluation order, source origins and
   structural validation. No optimization campaign at this stage.
3. Add Chapter 7 arrays/references, explicit cleanup/transfer and IR-based lifetime
   checking, preserving current borrowed-array contracts and negative diagnostics.
   The destination is one authoritative execution path, not permanent dual walkers.
4. Re-execute the class extension: keep demonstrated nominal identities, type/member
   rules and allocator/runtime behavior as reusable work; replace syntax-specific
   lifetime/cleanup reconstruction with class operations and destruction bodies in IR.
   Use the current working compiler as behavior/comparison evidence, not as an
   excuse to carry its duplicated execution machinery into the new architecture.
5. Verify existing retained checks and applicable IR evaluators/emission checks,
   compare responsibilities/quality/cost again, and commit completed revised
   boundaries locally. No promised size/speed ratio and no weakening of tests.

If rewriting book order, a base IR chapter followed by classes-on-IR is clearer
than 'all classes and finalizers first, explicit execution later.' Numbering and
commit/workspace packaging remain Bill's decisions; this investigation does not
change them. In a future from-scratch teaching order the foundation might fit
before arrays as well, but revisiting Chapters 1–7 is not required or proposed
as additional work here.
