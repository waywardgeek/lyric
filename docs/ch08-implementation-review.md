# Chapter 8 implementation review — structured IR

## Retained verification

Tested `19f4aa2c8847d4ff837a773367cd5c8c2f576a10` with the checked Chapter 6
lifetime-order bootstrap (SHA-256
`c178224f572c9daf8023790762605c364d59bb149ecaf8782f8743014bc4ba61`),
.NET 10.0.403, Apple Clang 21, Python 3.14.8 and Node 24.20.0. No fast
wrapper. Local `build/ch08-ir/final01` holds commands, separate streams,
statuses and hashes. All 34 stages exited zero with empty stderr. Both
compiler binaries, generated C files and headers matched their saved hashes.

For **each** `OPT=0` and `OPT=2` build, the retained results were:

- Source 82, tokens 58, Unicode 99,826 NFC vectors, all 1,112,064 scalar
  classifications and seven malformed requests.
- Recognition 165, trees 74, boundaries 7, semantics 82, runtime 80,
  control 250, unsafe 56 and arrays 112. Both selectors used `--chapter=8`.
- Scalar IR 21, ownership IR 57, IR-to-C 30, plus discarded results at
  native O0 and O2. Native optimization is separate from compiler optimization.

The comparison self-check and separate PEG run (165 fixtures, O0 lexer)
passed. The [C# comparison](ch08-compiler-comparison.md) distinguishes the
benchmark at `469c0a7` from this verification. The published Chapter 7 and 8
walkthrough blocks ran on an optimized development build (`walk01`), not as
part of the checked campaign. The previous Chapter 7 example failed parsing
at a statement-style assertion; using calls then exposed an invalid integer
main. The corrected unit main also lets the bounds example reach LYR006.

This is reference-assisted construction and automated verification, not
human acceptance, sanitizer evidence, independent reconstruction or a proof
of ownership balance. Classes still reject at this boundary.

## Historical class-first review (superseded scope)

The status below refers to the earlier class draft, **not** the IR run above.

Chapter 8 is not yet complete or committed. Public class emission was enabled in source after copied-driver runtime verification. Production O0/O2 retained verification is running in `build/ch08/final01`; do not infer its result from this record.

## Inputs and evidence boundaries

- Completed C# Chapter 8 reference: `a4118528bd8cdab6110a203e711d9f56fd9051f7`, extracted under ignored `build/ch08/reference-complete/`. The earlier mixed Chapter 3–7/8-WIP reference is not the completed behavior authority.
- Approved bootstrap remains the Chapter 6 lifetime-order repair, SHA256 `c178224f572c9daf8023790762605c364d59bb149ecaf8782f8743014bc4ba61`.
- Copied-driver class-arrays-probe02 verifies actual emitter code with only the former class refusal removed: layout 204, basic runtime 6, allocation 8 comparisons, ownership 12 comparisons, unsafe 100. Compiler O0, emitted C at both optimization levels and both layouts where applicable.
- The layout runner had inherited a Chapter 27 exception that omitted eight unsafe default-growth executions. Restoring Chapter 8's explicit contract yields 212/212 on the same copied compiler, separately saved in `build/ch08/default-growth-contract`. The earlier 204 is not evidence for those omitted cases.
- No measured performance parity, universal leak proof, human walkthrough, self-hosting or fixed-point claim.

## Review completed in this pass

Read the structured walk's release/temporary cleanup, branch/loop traversal and common completion; shared member checking; class storage/destruction/typed-array generation; member collection and declaration passes. Compared relevant completed C# assignment, temporary registration and counted-array helper routines. Broad declaration/type diffs clipped; the member/declaration section was subsequently read directly. This is not yet a complete final handwritten/integration review.

### Model and ordering

Permanent nominal identities do not retain declarations or ordinary symbols. Syntax preserves its nominal identity independently of disposable checked facts; current class-symbol navigation is nonowning. Real identifier bindings carry field/method symbol navigation; counted facts carry value-like information.

Class scopes own indexed members but are not method lexical parents. All nominal identities precede member type resolution. Constructor completeness uses declaration order rather than hash-index order.

AoS chunks keep record addresses stable. SoA uses indices and reacquires fields after finalizer calls. Destruction marks finalizing before the hook, cleans fields afterward in reverse order, and only then returns the slot to the free list. Counted release clears its actual holder before invoking destruction. Typed array drop similarly clears its descriptor before releasing leaves.

The reference copies aggregate expressions and registers their cleanup broadly. This implementation intentionally borrows named/projected arrays under the accepted Edition 2 contract; copying the reference's registration policy would create incorrect release obligations. Fresh-array classification follows ownership-bearing expression kinds, not a separate holder registry.

### Replacement review

Completed C# checks selected destination/RHS before releasing an old counted holder. Our indexed counted store releases the old slot, then writes the staged incoming handle through the saved address. Its post-release storage check therefore has a concrete safety purpose if a finalizer invalidates the containing array. Do not weaken that check merely to mirror reference ordering. Direct field stores instead preserve receiver identity and resolve field storage after RHS, with receiver-liveness validation. Full replacement/result ordering audit remains open.

### Cost and size findings

Temporary cleanup reverse-walks existing syntax regions rather than maintaining a second holder collection. It can revisit nested regions even after pending bits are cleared. This is a real repeated-traversal cost, not an allocation-free or speed-parity claim. Determine whether a simple direct improvement is justified during the remaining audit; do not introduce a registry to conceal it.

Typed class-array helpers specialize the generic recursion per class, as the reference also does. This trades generated-code size for direct typed retain/release calls and correct AoS/SoA leaf representation. Drop detaches the descriptor, copy retains initialized counted leaves, and shrink updates length before finalization.

Current selected physical sizes: members129, lifetimes407, borrow-state192, borrow-walk1286; common lifetimes156/semantics150/scopes242; emission classes292/arrays316/program522/expressions447. Their total4139 includes prior chapters and is NOT a Chapter 8 delta or fair C# ratio. Responsibility-level attribution remains unfinished.

## Pending cleanup and completion

- After active consumers finish: expand the visibly misindented counted branch in class-array helper generation; remove unreachable class-specific fallback in the top-level unsupported-declaration branch. No edits made for these findings yet.
- Complete remaining handwritten/integration and completed-reference review, including temporary obligation marking, replacement ordering and responsibility-level size/cost attribution.
- Collect every production campaign stage's terminal status and streams; correct demonstrated defects, rerun affected checks, finish teaching review and make a scoped local chapter commit.
- Chapter 9 IR model discussion with Bill remains a prerequisite to IR implementation.

## Continued audit and exact inventory

Production campaign `build/ch08/final01/run.sh` has reported all O0 stages successful, including the publicly enabled class emitter. O2 and terminal receipt verification remain pending at this update.

Additional source review covered the complete nominal factory and Common semantic declarations, scope/body/reference/flow expression integration diffs, Common and implementation lifetime-summary diffs, borrow-walk lines 1–383, branch/loop scratch changes, and emission owner/expression integration. The large emission program diff still needs a final bounded-path read; this update does not close the audit.

At this working tree, an explicit inventory gives 12,378 handwritten `.ly` lines plus 81 native C lines, excluding only `src/unicode/tables.ly` (6,163 generated lines). Completed original C# revision `a4118528bd8cdab6110a203e711d9f56fd9051f7` contains 9,045 handwritten C# lines and 6,201 generated lines (`IdentifierRules.Data.cs` and `SourceRules.Data.cs`). Thus the whole current handwritten compiler is 12,459 versus 9,045 lines, approximately 38% larger. This is a real overall size gap, not a speed measurement or a chapter-only attribution. It must not be obscured by the earlier mixed-reference caveat.

The current dedicated lifetime vocabulary/implementation is Common lifetimes 156, semantic lifetimes 407, borrow-state 192, borrow-walk 1,286: 2,041 lines, excluding integration in syntax, bodies, declarations and emission. Class emitter is 292 lines and member checker 129. Responsibility-level attribution and rewrite judgment remain open.

Source costs verified during this review include linear per-function effect deduplication, scans of enrolled syntax at mutations, per-focused-effect structured walks, and reverse syntax-region cleanup scans. Stable functions are requeued only when exported knowledge changes; this does not make each scheduled solve constant-time. No timing parity or allocation-free claim follows.

## Final01 verification and condition-boundary correction underway

Campaign8968 completed successfully. Explicit named-stage verification9022 checked all 36 final01 status files are zero and all 36 stderr streams empty: both compiler optimizations, retained suites, Chapter8 checker154/basic6/layout212/allocation/ownership/unsafe8, comparison selfcheck and PEG165. An initial expected-count38 assertion9021 failed before edits; the actual script defines 36 stages.

This successful public campaign did not establish all cleanup ordering. Source comparison of completed reference `Conditional` (Compilation.cs approximately1539–1558 and its caller) exposed an ordinary-if difference. Diagnostic9007 (`build/ch08/if-condition-review`) executed successfully but printed `final;arm;after;` in both layouts at C O0/O2; expected release order is `arm;final;after;`. All four failures are retained. Production emission_if had cleaned its first condition before the arm. Existing public layout coverage did not detect this.

After all final01 consumers terminated, correction9026 leaves the first condition's owners in the enclosing statement/value region and explicitly cleans only newly added nested else-if owners inside their else branch. No new owner structure was introduced. Initial prepared fix9022 refused before writing because it used obsolete helper names/source shape; exact function482–530 was reread and the actual emission_array_cleanup/value_mode interfaces used. Two prior audit cleanups9030 remove an unreachable duplicate Class rejection and align typed-helper source indentation (whitespace-only payload-preserving change).

Campaign9031 `build/ch08/review02/run.sh` is now running against fixed inputs: O0/O2 builds, separate four-way condition-timing diagnostic, semantic82, runtime80, control250, arrays112, checker154, basic6, layout212, allocation, ownership and unsafe Chapter8. No corrected-runtime result is claimed yet. Chapter teaching now explicitly distinguishes first-if and nested-else-if cleanup regions.

Further size comparison: original Check.cs summary/borrow-analysis region approximately239–1352 is 1,114 lines before supporting declarations; current four dedicated lifetime files are 2,041 lines before integration. Exact responsibility attribution is still incomplete, but the difference is plainly material. The approved graph-free/dependency-driven design does not by itself establish economy or justify every added line. Review and advancement judgment remain open.

## Completed tail review and remaining comparative decision

The final `borrow-walk.ly` section (1161–1286) was read after the review02
campaign started. Every focused pass enrolls actual syntax, captures its Result,
and clears scratch unconditionally. Each dequeued function performs release
discovery, then one structured walk per storage effect and per class-effect cause;
new exported facts schedule actual dependents. Final local diagnostics run after
summary convergence. This completes the previously recorded gap in walker coverage.

The completed reference's `CheckBorrows` beginning at line 371 builds event nodes
and runs a graph worklist carrying three copied sets (invalid borrows, invalid
objects, occupied counted holders). The Lyric implementation instead reuses direct
syntax histories and branch/loop value frames. This removes graph construction and
set copying, but repeats syntax traversal per cause and expresses cleanup/control
flow in considerably more handwritten code. Neither source inspection nor the
behavioral campaigns establishes speed parity. The roughly 2041 versus 1114 line
comparison is a responsibility estimate, not an exact normalized ratio: integration
and representation boundaries differ.

Cadence raised this tradeoff with Bill before chapter acceptance. Recommendation:
preserve the working implementation and discuss focused simplification rather than
silently waive the size gap, invent a benchmark campaign, or translate the rejected
C# graph/sets. Chapter completion/commit remains pending this comparative judgment
and review02's terminal results. No additional optimization or benchmark authorized
by this note. Production inputs remain frozen under job 9031.

## Final correction campaign verified; comparative acceptance pending

Job 9031 (`build/ch08/review02/run.sh`) completed exit 0. A follow-up Python receipt check
checked each of the 24 expected status files and stderr streams: all statuses 0,
all stderr empty. For EACH O0/O2 compiler: build, condition-release timing4,
semantic82, runtime80, control250, arrays112, Chapter8 checker154, basic runtime6,
layout212 (safe and unsafe default-growth refusals), allocation4+growth4,
owned-field/array balance12, and unsafe100 passed. The first-condition cleanup
correction is therefore verified on production, not only a copied driver.
The earlier final01 36-stage retained campaign remains evidence for unchanged
source/lexer/Unicode/parser paths. No source edits followed review02 admission.
Whitespace checks pass. No live jobs remain at this boundary.

The earlier pending-test paragraphs are historical; this section supersedes their
running status. Chapter8 is still uncommitted and not declared complete. Comparative
design acceptance is unresolved: the larger lifetime implementation and repeated
cause-specific traversal need discussion with Bill before advancement. No speed
parity, universal leak freedom, human walkthrough, or Chapter9 readiness is claimed.

## Approved pre-IR checkpoint, not Chapter 8 acceptance

Bill approved the investigation recommendation: preserve these tested bytes in a
scoped local incomplete/pre-IR checkpoint, implement a structured execution and
ownership IR foundation with lifetime analysis on IR, then re-execute the class
extension. This does not waive the comparative size concern or mark Chapter 8
complete. Existing fresh class identity/member/runtime work may be reused; the
syntax-based execution/cleanup reconstruction is the replacement target. No reset,
push, installation, additional worker or bootstrap repair is implied. See
`ch08-ch09-order-investigation.md` for the approved direction and evidence limits.
