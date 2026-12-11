# Chapter 7 implementation review

## Scope and inputs

Cadence personally implemented and reviewed this fresh chapter. This is
reference-assisted construction, not independent reconstruction. No retired
candidate code or retired verification counts as fresh evidence. Chapter 6 baseline:
`fe1615134d0ae41735a5e84f10bfad227409b550`.

The original C# reference is revision
`7d01a3f0585d217b4d975325f154e43a1562a88d`, a combined Chapters 3–7/Chapter 8 WIP
snapshot, not a recovered exact Chapter 7 boundary. Comparison covers applicable
array types, acquisition/permission checks, array expressions and methods,
`CheckBorrows`, and scalar/array emission and cleanup. Later class-object flow is
excluded. The reference's array argument-copy semantics do not override this
chapter's current borrowed-descriptor contract.

The approved bootstrap remains the external `ch06-lifetime-order/after/Lyric.dll`,
SHA256 `c178224f572c9daf8023790762605c364d59bb149ecaf8782f8743014bc4ba61`.
No bootstrap/library repair, worker, installation, or push belongs to this chapter.

## Review coverage and model

Reviewed the handwritten Chapter 7 changes in Common, semantic checking, emission,
parser acquisition support, syntax initialization and driver integration, including
new files omitted by an ordinary unstaged diff. Existing integration paths were
read where needed, rather than treating new helpers in isolation. Earlier bounded
reads and source reviews are recorded in `ch07-implementation-notes.md`; clipped
reports were not counted as complete reads.

- Canonical arrays are permanent identities keyed by kind and permanent element
  identity. Lookup precedes construction; hash collision equality compares the
  complete key. A maintained element relationship provides navigation, not
  per-analysis reclamation. Strings and `[u8]` share the same canonical type.
- Acquisition, binding mutability, descriptor ownership, writable permission, and
  borrow validity are distinct. Counted facts contain type/category/value data,
  never ordinary symbol handles. Resolved declaration and identifier relationships
  provide symbol navigation. Copy makes independent writable storage.
- Ordinary arrays borrow actual descriptors. Reference acquisitions capture
  projected addresses once, before later effects; capture alone is not proof of
  validity. Borrowed return storage needs explicit copy; eligible local owners
  transfer and are zeroed before cleanup.
- Fresh array expression owners and lexical owners use plain numeric cleanup
  records. The emitter cleans suffixes at statement/block exits and saved loop
  boundaries. Emitting cleanup does not prematurely pop bookkeeping needed by
  alternate paths. Nested copies publish only initialized elements. Replacement
  stages the source before dropping the destination; self-assignment does not
  destroy its source before copying.
- Runtime allocation and size integrity remain mandatory in unsafe mode. Bounds
  checking is emitted only in safe mode. Unsafe exceptional fixtures are checked
  and emitted, never executed.

## Lifetime algorithm and reasons

The original borrow checker constructs event graphs, copies invalidation sets at
joins, and repeats global function sweeps. Those mechanisms were not translated.
The accepted replacement walks existing syntax iteratively, with documented
resident temporary-extension fields and plain boolean branch/loop frames.

Each selection has its own invalidation history. Acquisition clears only that
selection; using a fixed alias first checks the history of its initializer borrow.
Mutation invalidates deeper storage under the same root. Scalar writes do not
invalidate backing; replacement and potentially growing operations conservatively
do. Index values do not distinguish siblings. Active targets and method receivers
receive LYC324 at the invalidating operation; stale reads/arguments receive LYC326
at use. A receiver becoming stale during ordinary index evaluation is not an
active store and therefore uses LYC326.

Branches restore the incoming state and merge continuing paths. Loop headers grow
monotonically from backedges, while acquisition can clear current-path flags;
normal exits and breaks are separate. Transfers discard abandoned active
selections. A focused summary walk associates flags with one particular exported
mutation effect, retaining cause provenance without a copied cause set.

A formal owns each storage-depth mutation effect. Directional mutation-before-use
requirements have the effect and used formal as owning prerequisites. Both depths
are bounded by canonical array nesting; duplicate insertion allocates nothing.
Calls substitute actual paths, check ordered requirements before applying mutation
effects, and include ordinary borrowed array formals, not only explicit refs.

Existing identifier bindings carry nonowning caller navigation. A TailLinked
pending membership suppresses duplicates; remove-before-analysis permits recursive
self-requeue. Only newly exported facts notify callers, so stable unrelated
functions are not rescanned. Each walk captures its Result and clears all enrolled
scratch state before returning, including failure. Cleanup membership is distinct
from flags that acquisitions may reset. Counted syntax membership temporarily
retains nodes; tree ownership remains intact.

## Size, execution cost, and readability

The seven new standalone helper files contain 1,366 physical lines at this review:
`common/lifetimes.ly`, semantic `lifetimes`, `borrow-state`, `borrow-walk`,
`references`, and emission `arrays` and `references`. This is an inventory, not the
whole chapter's added size and not a fair C# ratio. Existing files also changed;
comments, explicit Common declarations, formatting, and the reference's later
features prevent a defensible total-to-total parity claim.

Source-cost comparison:

- Array parameters pass descriptor addresses instead of copying whole arrays.
  Mutation metadata remains visible to borrowers. Explicit copy remains recursive
  in initialized elements; it is not optimized away or confused with borrowing.
- Expression lowering retains iterative numeric temporary IDs, with no node/result
  dictionary. Existing checked operation tags drive methods; emission does not
  repeat semantic name resolution. Selected addresses are evaluated once.
- Summary propagation allocates only genuinely new durable facts; it does not
  allocate a new graph or copied sets per function iteration. Plain frame buffers
  may grow with nesting and are reused, so traversal is not claimed allocation-free.
- Mutation and control-flow steps scan enrolled syntax nodes. With N enrolled
  nodes and M mutation events, a walk can perform O(N*M) candidate checks, plus
  provenance work; a branch/loop transition also scans N. A focused walk repeats
  per exported effect, and loop fixed points may repeat bodies. These are real
  costs, not a linear-time claim.
- Provenance follows alias initializer chains rather than maintaining a second
  root cache. Call substitution rescans ordered actuals for requirements. Summary
  deduplication scans the owning parameter's facts. Bill accepted ordinary-code
  quadratic parameter-pair work; no malicious-parameter-count performance gate
  or unapproved auxiliary index was added.

The audit considered replacing those scans with extra registries/caches or flow
objects and retained the direct model: no demonstrated need justifies additional
mutable authorities, and the approved design specifically avoids per-expression
flow graphs/copied sets. This is a reasoned source-level choice, not evidence of
measured speed parity. No compiler throughput benchmark or leak measurement was
performed. Remaining C# bootstrap allocation optimization stays deferred.

The stale canonical-type figure and relationship note were reconciled with the
permanent table and element links. Graphviz rendering passed; the SVG was not
visually inspected.

The audit removed an unused argument-syntax cursor from `emission_call`; actual
arguments already come from the numeric temporary stack and ordered parameters.
It also corrected stale projected-reference comments/fallback text and expanded
packed emitted-C transfer/unused-argument statements. These are small clarity and
unnecessary-work corrections, not an algorithmic performance claim.

## Verification and failures

Existing public graders were not weakened or rewritten. The new paired `const ref`
parser support implements the already-published grammar. The grader README now
labels retired-candidate receipts as historical, not current verification.

- `ordered02` O0 build and following run: arrays112 and semantic82 passed.
- `final01`: all 23 original retained stages returned zero with empty stderr,
  covering O0 retained suites, O2 build/retained suites, arrays112, semantic82,
  control250, older unsafe selection, comparisons, and explicit PEG165.
- A separate required `unsafe.py --chapter=7` run failed: unchecked output still
  contained bounds-diagnostic text behind `#if LY_SAFE`. C preprocessing was not
  enough for the explicit emitted-source contract. The failure is preserved.
- `unsafe-fix01` job7161: both compiler builds and each unsafe7/arrays112/runtime80/
  control250 stage passed; all ten saved statuses zero and stderr empty. The fix
  chooses the index helper at emission time; allocation checks remain shared.
- Final audit campaign `review01` job7204 completed with exit zero. Both compiler
  builds and each unsafe7/arrays112/runtime80/control250 stage passed after the
  narrow emission/comment audit changes. All ten saved statuses were independently
  verified zero with empty stderr (job7222). No production edits followed.

Initial lifetime integration exposed compiler null unwraps from treating metadata
names as checked selections. Restricting provenance resolution to actual checked
storage selections removed those crashes. Other retained failures exposed a bare
return incorrectly marked continuing, exact diagnostic anchors, and overbroad
active-selection classification of index reads. Ordered helper cases first failed,
then passed after focused requirement propagation. Setup errors, rejected patch
anchors, and diagnostic harness failures remain separately documented; none is
reported as a language limitation or successful test.

There is no human walkthrough acceptance, self-host/fixed-point evidence, measured
C# speed parity, arbitrary-depth cleanup proof, or leak-proof claim. Counted syntax
cleanup retains the previously documented native-recursion limitation. The final
campaign is verified; the scoped commit records this reviewed chapter boundary.
