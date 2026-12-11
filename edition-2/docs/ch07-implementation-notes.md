# Chapter 7 construction notes

## Canonical array identities — first increment

The permanent canonical table accepted in Chapter 4 remains authoritative. An
array type has a maintained element backlink and is indexed by its kind plus
permanent element identity. Its cached immutable hash avoids recursively hashing
nested elements on each lookup; complete-key equality still resolves collisions.
Factories look up before constructing a permanent object. `string` and `[u8]`
request the same canonical array-of-u8 object; there is no separate byte-string
identity. Diagnostics traverse element links to format the actual type.

This supersedes Chapter 7's older analysis-owned type prescription. Analysis
teardown cannot invalidate a type still held by counted syntax facts.

First O0 build and existing suites (`build/ch07/types01`) passed: semantics82,
control/numeric250, runtime80, all status zero and stderr empty. Runtime harnesses
compile generated C at both optimizations; this is not an O2 compiler campaign.
A subsequent scalar-spelling fast path avoids an extra buffer; verification of
that follow-up is recorded separately. General array checking/emission, storage
ownership, borrow analysis, and Chapter 7 acceptance remain unimplemented.

Read the complete chapter, grader README and 112-case runner. The README's old
candidate passes do not verify this implementation. Original C# reference is
7d01a3f0585d217b4d975325f154e43a1562a88d, combined Chapters 3–7 plus later work;
review so far covers shared types/model and checker ranges1390–1685,1795–2008,
not a complete Chapter 7 review. Do not port its borrow/path sets. Active selection
(LYC324) and stale-use analysis (LYC326) are distinct behavioral obligations.

Guarded first edit refused before writes (one-line enum declaration differed from
anchor). Reference extraction first failed from an incorrect relative directory;
corrected extraction is under ignored build/ch07/reference. Neither failure was a
compiler defect. No bootstrap or public grader change was made.

## Literal/index checking increment (in progress)

The type-formatting follow-up built successfully and passed semantic82 (types02).
General array type reading now accepts integer, bool, and nested array elements.
Literal checking uses an expected element type when available, otherwise the first
checked element; later elements use existing safe conversion checks. Empty literals
without context reject LYC320. Index checking requires an array receiver and integer
index, producing its canonical element type. This is typing only: storage acquisition,
read-only permissions, borrow invalidation, array builtins and emission remain pending.

array-check03 O0 built successfully; nine disposable checker probes (inferred,
contextual, nested, empty contextual, bool, and four rejection cases) and semantic82
passed. Probe negative assertions checked codes, not complete wording/locations.
Failed array-check01 used invented semantic_width; actual shared API is
semantic_integer_width returning u64. array-check02 used children.get_next instead
of the child endpoint parent.get_next. Both are interface mistakes, not limitations.

Review moved Index into the existing iterative two-child discovery/evaluation states,
removing recursive receiver checking; operand contexts remain independent of the
result's element context. Receiver type is checked before index evaluation. Corrected
LYC322 wording to current fixture (without reference's leading “An”). array-check04
build is pending; prior passes do not verify this final adjustment. No array runtime
or full Chapter7 result is claimed.

## Iterative index verification and array runtime foundation

The `array-check04` O0 build passed. Nine checker probes and the 82-case
Chapter 6 semantic regression passed on these bytes. The probes assert rejection
codes, not full diagnostic wording. An initial regression invocation used
`--chapter 6 --` and failed setup; the corrected `--chapter=6` invocation passed.
Both receipts remain under `build/ch07/array-check04`.

Added plain C `ly_array` storage helpers beside the existing scalar runtime:
allocation/reserve, recursive copy/drop, resize/truncate, and index guarding.
Allocation products are checked before allocation even in unsafe mode. Reserve
preserves length; growth initializes slots before publishing length; truncation
drops initialized nested children and keeps capacity; resize-to-zero releases
backing. Generated code, not a runtime ownership registry, will own descriptors.
The old byte-string descriptor is temporarily retained until array expression and
local cleanup integration lands together. These helpers have no production array
expression callers yet.

`array-runtime01` O0 build passed. A disposable real-emitter C harness verified
scalar/nested deep-copy independence, zero initialization, bounds success,
truncation capacity, resize-to-zero, empty copy, and recursive cleanup at C O0/O2.
The unchanged Chapter 5 runtime suite passed 80/80. All three saved statuses are
zero and stderr empty. This is helper evidence, NOT Chapter 7 runtime completion,
a leak proof, or O2 compiler verification. No bootstrap or grader changes.

Next integration must preserve access to the actual descriptor for array borrows,
capacity observations and mutating methods. Binding mutability, reference access,
and storage ownership are separate facts. Do not infer ownership from `var`, or
put ordinary symbol handles into counted SemanticFact. Integrate expression
owners, local/transfer cleanup and acquisition before claiming array execution.

## Named scalar acquisition integration (in progress)

Acquisition is now a separate `Acquisition` enum on actual symbols: value,
writable reference, or read-only reference. Canonical types still describe the
selected value. Reference parameter and local checking unwraps parser acquisition
syntax; selected names must be initialized, permissions cannot be upgraded, and
reference storage cannot widen. Fixed-target alias writes are not reassignment of
the alias binding. Target-effect tracking for arrays remains unfinished.

The first lowering slice uses C pointers for named scalar aliases and reference
parameters, dereferences ordinary reads/writes, and forwards an alias's pointer.
Explicit acquisition is a leaf during emission, avoiding traversal of unchecked
marker nodes. `emission_named_address` explicitly rejects projected/array places
with LYC401 until descriptor ownership and captured selection are integrated.
No array lifetime or complete Chapter7 claim follows from these changes.

Checker build acquisition02 passed. Acquisition03 build passed; retained semantic82
passed. Its first subset wrapper failed setup (`run_suite` was not exported), then
the corrected unchanged-harness invocation ran18 selected cases:10 passed,8 failed.
Named alias/forwarding/overlap behavior worked. Four overflow cases exposed missing
acquisition preview hints; three diagnostics differed and `var` aliases were admitted.
Corrections are currently building as acquisition04; no result yet. A further known
preview gap remains: explicit reference type annotations need unwrapping before the
existing type-name hint lookup. Public grader inputs remain unchanged.

Several guarded edit scripts refused before all writes because their anchors used
obsolete or guessed layouts/names. Corrected exact-source edits landed separately.
The first checker build failed the invented `PrefixType` enum spelling; actual
parser vocabulary is `TypePrefix`. These are implementation/editing errors, not
language limitations or reasons for additional model machinery.

Acquisition04 built successfully and passed15/18 selected reference cases. Inferred
alias width now behaved correctly, and alias-declaration/immutable/acquisition
rejections matched. Two annotated-alias overflow cases still ran without the
required overflow; exact-type rejection used the selected name instead of the
acquisition anchor. Corrected preview to unwrap `ref T`/`const ref T` before its
existing type-name lookup, and restored the acquisition anchor. Acquisition05 is
running build + reference18 + semantics82 + control250 + runtime80; results pending.

### Named scalar references verified; array-return ownership checking underway

The acquisition05 campaign completed: O0 build, unchanged selected reference18,
semantics82, control250, and runtime80 all exited zero with empty stderr (job6528;
receipt inspection6540). Generated programs run at C O0/O2; this is not an O2
compiler or full Chapter7 result. Acquisition type discovery must forward both
inferred references and explicit `ref T` annotations, or intermediate arithmetic
can acquire the wrong width despite correct pointer behavior.

A subsequent, unverified checker edit adds `SemanticSymbol.owns_array` as a fixed
local storage role, separate from access permission. Fresh results and uninitialized
array local slots own; name/projection/reference initializers borrow. Parameters
remain nonowners. Shared `semantic_fresh_array` unwraps transparent grouping and
recognizes fresh array/string/call/value-if/copy results. Return checking permits
fresh results or resolved owning locals and rejects borrowed storage through the
existing unsupported-form diagnostic. This does not implement C transfer/cleanup.
Build6558 is pending; eight disposable checker probes are prepared in
`build/ch07/ownership01/check.py`, not yet run. Guard failures before this edit
wrote no source; the final four-file edit passed whitespace checking.

Next emission design: borrowed results must address the original descriptor;
fresh owners use local descriptor storage. Existing `ly_array_drop` zeros its
operand, permitting explicit descriptor transfer then zeroing before cleanup.
Conditional borrowed tails need copying before leaving their source scope.
The old `ly_bytes` interface still needs consistent migration with printing,
parameters, and local cleanup. No runtime ownership registry is proposed.

Ownership01 build6558 completed zero. Corrected checker probes6565 passed8/8,
references18 and semantics82, all saved status zero and empty aggregate stderr.
The initial probe6564 wrongly included an unsupported package declaration and
failed before ownership checking; harness-only correction removed it. Negative
probes assert LYC306 and exit1, not full diagnostic wording. C array transfer and
cleanup remain unimplemented. This supersedes the pending-build statement above.

Reference emitter review (combined7d01a3f, lines1010–1255) found that its ordinary
aggregate arguments are copied and owned by the callee. That is NOT this chapter's
current borrowing contract. Preserve transfer-before-cleanup ordering, but do not
port its argument-copy policy or owner lists. No speed parity claim follows.

### Integrated array emission under verification

Array expression temporaries now name actual descriptor pointers. Fresh strings,
literals, copies, calls and conditional results have zeroed owned C descriptor
slots; names and indices borrow descriptors. Local owners transfer fresh results,
ordinary aggregate locals borrow, and array parameters borrow pointers. Returns
transfer checked eligible storage before cleanup. Conditional borrowed tails copy
before their branch scope is released. Plain numeric owner entries track lexical
and temporary suffixes; loop entries store suffix boundaries only. Cleanup is
emitted before returns/break/continue, at block/statement boundaries and inside
short-circuit RHS scope. Alternate generated paths do not pop obligations early.

Build array-emission04 (6589) compiled the previously unconnected helpers.
Integrated02 (6618) compiled the first callers but was not runtime-tested: source
review caught mismatched calls to the actual tested C runtime. `ly_array_copy`
returns a descriptor and takes source/depth/leaf-size/site; resize also takes a
truncate policy; index takes descriptor value and a negative flag. Corrected the
callers, not the runtime contract, in integrated03 (6624, still running when this
note was written). Cleanup depth includes the outer array (minimum one), not just
nested element depth. Nested copying needs leaf scalar size, unlike reserve's
immediate element size. These corrections must precede runtime claims.

Guarded integration scripts initially refused before all writes on incorrect
extraction/formatter anchors. Integrated01 failed a multiline if-header parse;
parenthesizing the complete condition fixed it. No bootstrap/model workaround.
Public array methods, projected-place acquisition and lifetime effects remain
unfinished. Selected existing seven cases and three diagnostic lifecycle probes
are prepared, not yet successful evidence. Full Chapter 7 remains incomplete.

Integrated03 built successfully, but first C execution exposed one remaining
copy-call error: the runtime source parameter is by value, requiring `*tN`, not
`tN`. Public subset passed5/7 and retained runtime79/80; lifecycle probes also
exposed it. The borrowed-parameter probe itself executed successfully but its
harness expected Python text instead of bytes; corrected only that disposable
expectation. Integrated04 (job6633) rebuilt after the production dereference fix:
all five stages status0/empty stderr, selected public7/7, lifecycle probes3/3,
retained runtime80/80 and scalar references18/18. Generated programs run C O0/O2;
compiler O2/full chapter and comprehensive cleanup/lifetime audit remain pending.

The three diagnostic probes establish nested-copy return, copying a borrowed
conditional tail before branch cleanup, and borrowing an existing or temporary
array parameter. They are not new public acceptance requirements or leak proofs.
No model/bootstrap changes or grader weakening. Public array methods, projected
place writes/acquisition, permissions and ordered borrow effects remain unfinished.

## Array observers and indexed hints (continuation)

Added real `len`/`capacity` builtin identities with canonical u64 results and one
any-array parameter. The private builtin installer represents that intrinsic
parameter with nullable type; ordinary checked function parameters remain concrete.
Call arity and resolution precede the intrinsic check. Emission reads length or
capacity from the once-evaluated descriptor pointer, without copying metadata or
backing storage. No new ownership/borrow-effect model is implied.

Review found Index's element hint branch was unreachable behind generic binary
hint handling. Moved the existing branch before binary handling in discovery only;
checked index evaluation remains unchanged. A diagnostic nested-u8 arithmetic
probe checks that the indexed element's width reaches its parent expression.

O0 observers01 build passed. Initial public subset setup used nonexistent rejection
names and ran no public cases; corrected selection is 12 execution +2 rejection.
That run passed13/14: scalar-length code/location matched but the invented message
did not. Current contract is LYC323 `Expected an array argument.`; source corrected.
Three diagnostic generated-C O0/O2 probes passed (metadata borrow, nested indexed
width, once-only observer argument effects), as did retained semantics82/runtime80/
references18 on the first build. Many all-before-write edit guards refused obsolete
helper/variable/layout anchors; no source saved until the final current.py run.
No language limitation was involved. A mistaken public attribution to diagnostic
location was corrected by reading the fixture: message was the actual mismatch.

Corrected observers02 campaign job6668 completed successfully: O0 build, same14
public cases, three probes, semantics82; all four statuses zero and stderr empty.
No live jobs remain. No O2 compiler/full112/lifetime/audit/
chapter completion claim. Mutating methods, projected stores and borrow effects
remain unfinished. Read-only permission through ordinary borrowed locals still
needs explicit integration; do not infer it from direct reference acquisition.

## Method checking and selected permission (in progress)

Added value-only ArrayOperation on checked facts and read_only_storage on facts/symbols. Parameter acquisition initializes permission; names/indexes and ordinary aggregate bindings preserve it; copy constructs a fresh writable fact. Method checking resolves reserve/resize/truncate/push once, checks receiver before its sole argument, validates permission and canonical size/element types, and returns a unit fact carrying operation identity. This is not borrow-invalidation analysis or emitted method behavior yet.

Repeated guarded draft edits failed before any production writes because of inaccurate source anchors and obsolete names; no build ran on those refused attempts. Actual eight-file patch applied in job6730. Its first build rejected references.ly66 with LYC326 when constructing a fact using a borrowed IntegerConstant field. Both new fact constructors now copy that plain sign/magnitude payload into a local first, matching existing arithmetic practice. No ownership graph or bootstrap change. Follow-up build6736 is pending at this note; checker probes have been prepared but not run. Future notes supersede this live status.

Method checker follow-up: build6736 succeeded after explicit plain-value payload copies. Job6741 retained semantics82/observers14/references18 passed. The new probe runner first failed parsing an acquisition initializer; corrected parameter-based probes in6743 passed8/8, including readonly propagation through a plain borrow and writable copy. Existing exact signed-growth-count passed, but immutable-growth still failed LYC201 because the production prefix parser omitted expression `const ref` (canonical PEG already includes ReferencePrefix). Thus checker stages remain recorded as failures, not silently promoted to all-pass.

Integrated methods source now adds paired `const ref` parsing through the existing balanced Result-based prefix path; a bare const prefix refuses. The emitter dispatches on checked ArrayOperation, excludes methods from name-binding assertion erasure and ordinary operand traversal, evaluates receiver then argument once, stages nested push before reserve, keeps mandatory length overflow checking, and publishes length after initialization. Existing array owner/store helpers handle staging; no duplicate ownership registry. Build6763 is pending at this note. Public subset13 execution+2rejection and three diagnostic lifecycle probes are prepared but not yet run. No stale-borrow/whole-Chapter7 proof is claimed.

Methods03 verified: build6763 and campaign6769 terminal0. All nine saved statuses zero and stderr empty: O0 build, public15 (13 execution+2 exact rejection), emitted-C probes3, checker probes8 plus2 exact public refusals, recognition165, trees74, boundaries7, semantics82, runtime80. Generated programs tested C O0/O2; O2 compiler/full112/borrow invalidation remain unverified. Paired const-ref parsing now reaches the intended readonly diagnostic. No public grader changes. Lesson: type, ownership and writable permission are distinct; a plain borrow preserves readonly access, while explicit copy produces writable independent storage. Methods lower the checked operation rather than spelling and stage nested pushes before reserve.

## Projected places and acquisition capture

Ordinary indexed `=` now checks the receiver/index before RHS and applies inherited
storage permission without rebinding the container. Compound projected assignments
remain unsupported. Emission captures an element pointer once before RHS. Nested
array replacement stages a copy/transfer before dropping the selected descriptor,
then transfers the staged value, preserving self-aliasing replacement.

Explicit acquisitions emit paired names under the existing temporary number: `pN`
is the captured storage pointer, `tN` its ordinary value (or descriptor pointer).
Calls and alias initialization consume `pN`; ordinary value arguments consume `tN`.
This preserves index evaluation order across later arguments without adding a stack,
syntax field, symbol map, or runtime registry. Indexed selection and ordinary index
reads share the existing bounds formatter. Acquisition constness is preserved.

O0 places02 build and eight unchanged public projected-store cases passed, plus
semantic82 and runtime80. O0 places03 build then passed20 unchanged reference/alias
cases, two disposable once-only evaluation-order probes, the same8 stores, runtime80,
semantic82 and the existing18 acquisition cases (9 execution,5 exact refusals,4
runtime failures). Generated programs ran at C O0/O2; no O2 compiler/full112 claim.
Seven final successful statuses were checked zero and stderr empty. The first new
subset selected zero rejections due to incorrect fixture names; corrected coverage
comes from the existing acquisition03 runner. An attempted acquisition05 runner path
was absent (saved status2), not a compiler failure; final references-r2 receipts
preserve the successful rerun separately.

Several all-before-write guards refused guessed anchors before any source changes.
The first saved checker call omitted semantic_writable's checked-fact argument;
places01 build failed LYC303, corrected in places02. No bootstrap/model workaround.
These passes establish selected-address evaluation and store behavior, NOT lifetime
safety: ordered invalidation, last use, and interprocedural effects remain pending.

## Accepted lifetime-summary and scheduling model

Bill approved durable parameter storage-path mutation facts and directional
mutation-before-use requirements between formal paths. The relevant boundary is
first possible invalidation followed by a use on the same execution path, not
last mutation or mere coexistence in different branches. Parameter-pair quadratic
facts/work are acceptable for ordinary programs; adversarial 10,000-parameter
functions are not a performance target. This does not justify repeated global
sweeps or copied per-event state.

Use direct temporary fields for traversal state and nonowning touched cleanup
where useful. Do not translate the original per-expression graph and copied sets.
Current SemanticFact is a counted value-class payload, not a universal home for
ordinary symbol handles. Exported lifetime facts are ordinary dependents of their
formal parameters. Effects record a depth; requirements depend on the effect and
the used parameter and record the use depth. Look up before allocation so repeated
propagation does not allocate duplicate facts.

Bill described Rune's pending-function loop and then selected TailLinked rather
than DoublyLinkedList: append affected functions, remove first before processing,
and stop when empty. Pending membership is the duplicate-suppression bit. Only
new exported information schedules callers; recursive functions can be queued
again after removal, including through mutual recursion. Existing function-symbol
IdentifierBinding uses plus syntax ancestry already provide reverse caller
navigation, so no separate call-edge graph is needed.

First source slice adds common/lifetimes.ly and semantics/lifetimes.ly with these
facts and scheduling operations. It has no analysis consumer yet: compilation is
not proof of lifetime diagnostics, fixed-point convergence, or performance. The
initial model build is recorded under build/ch07/lifetime-model01. Propagation,
local validity, touched cleanup, and required public tests remain to implement.

Model01 failed LYC330 at lifetimes.ly48, the use-list successor read after
counted syntax ancestry traversal, NOT effect lookup (initial chat attribution
corrected after exact read). Temporary ancestor holder cleanup can destroy syntax
and bindings, invalidating the saved ordinary binding in the bootstrap's analysis.
No snapshots, counted bindings, or bootstrap changes were introduced. Model02
supersedes the ancestry-only caller plan above: each existing call IdentifierBinding
gets a nonowning caller relationship during semantic_call, using its already-known
lexical scope. Identifier and callee remain its owners. Scheduling follows callee
uses to caller directly without touching syntax or allocating call-edge objects.
The pending relationship is TailLinked as Bill recommended, not doubly linked.
Model02 build is in progress; no lifetime-behavior claim yet.

### Lifetime model and queue diagnostic completed

The model02 O0 build completed successfully; semantic82 and acquisition18 passed
with empty stderr. The first reference invocation omitted its compiler argument;
that setup failure is retained separately, not counted as a semantic failure.

Disposable real-driver probe `build/ch07/lifetime-queue01` copied current source
and the unchanged build script, adding post-check assertions only in that copy.
Job6863 completed status0: build and execution statuses0, empty stderr. It checks
effect identity/deduplication, requirement deduplication, duplicate caller suppression
with two real calls, FIFO ordering, removal/requeue, and recursive self-scheduling.
Required mutations occur outside assertions. The recursive input is checked, not
executed. Production source is unchanged by this diagnostic.

This proves queue mechanics, not summary convergence, local invalidation, or full
Chapter7 safety. Include ordinary borrowed array parameters in the next pass; the
original C# predicate covering only explicit references reflects its superseded
array-copy policy. Chapter summary teaching now describes accepted direct facts
and change-driven scheduling, not copied summary sets/global sweeps. Broader stale
canonical-type/local-flow prose still needs reconciliation with implementation.
The first documentation edit guard refused before any writes (inaccurate anchor).

## Storage-provenance resolver (in progress)

Added `lifetime_storage_root(source, node, ref depth)` to the existing lifetime
module. It returns an existing counted syntax root (owning declaration, parameter
declaration, or fresh-producing expression), follows fixed borrowed-local
initializers through resolved bindings, and accumulates index depth iteratively.
It allocates no path objects and adds no handle fields or relationships. It computes
identity only: following an initializer does not prove validity or revive a stale
borrow. Repeated alias-chain traversal remains a source-level cost to examine when
integrating propagation; no constant-time lookup or performance claim is made.

O0 production build lifetime-path05 (job6904) passed. Semantic82 and reference18
(job6917, receipt verification6918) passed with all three saved statuses zero and
stderr empty. Helper has no production analysis caller yet. Earlier path01–04
builds failed due to my unsupported `is not` spelling, omitted source arguments
on existing acquisition helpers, and conservative loop return analysis. Corrected
by using the shared acquisition-unwrapping helper and a single explicit return
following loop breaks; no bootstrap change.

Ignored diagnostic copy lifetime-path-probe01 tests actual parsed declarations,
borrowed-view and nested-reference provenance, independent copy roots, and formal
parameter roots. First driver anchor guard refused after copying sources but before
instrumentation. First instrumented build rejected implicit acquisition of a node
expression; retry binds initializer locals and passes `const ref` explicitly.
Job6916 is still running at this note; its assertions are NOT yet verified.

### Mutation-effect propagation increment

The earlier provenance diagnostic is complete: job6916 build-r2/check-r2 both
returned zero with empty stderr (verified6921). It establishes provenance, not
validity.

Added nonowning SourceFile.semantic_functions / SemanticSymbol.declaring_source
navigation during function declaration creation. Scopes remain symbol owners.
After every body checks successfully, lifetime_discover_effects seeds the existing
TailLinked queue, removes each function before processing, and iteratively walks
its checked syntax. Array-operation facts and array replacements export possible
mutations only through formal roots. Calls substitute each callee effect through
ordered actuals and provenance. Formal array types bound exported depths; fresh
copies/local owners do not export. Unsafe assertion arguments are skipped because
emission erases them. Only genuinely new effects notify callers; no flow graph,
argument map, copied summaries or queue-entry allocations were added.

Production effects01 build6945 passed O0. Corrected test6952 passed semantic82
(chapter7 mode) and references18, all successful stderr empty. Initial edit guards
refused before writes; the first non-fail-fast shell nevertheless started an
unchanged build6940, explicitly killed. Subsequent guarded edits used fail-fast
sequencing. Initial test6950 supplied an extra -- and tried to execute it: setup
failure, not semantic evidence. Failed receipts retained.

Disposable effects-probe01 job6953 is running against an isolated driver copy.
It asserts direct/forwarded/recursive/nested effect depths, private-copy isolation,
and pending-queue exhaustion. No probe result claimed yet. No O2 compiler/full112,
ordered obligations, active-selection or stale-borrow checking is established.

Next ordered traversal must distinguish branch continuation, loop back edges,
and per-borrow acquisition resets. A function-wide mutation-seen boolean alone
would falsely reject fresh reacquisitions; the reference resets the particular
borrow at acquisition. Do not conflate conservative unordered mutation export
with ordered mutation-before-use requirements.

The effects-probe01 diagnostic completed: job6953 returned zero; both build and
check statuses are zero, stderr empty, and check stdout empty. Its assertions
passed for direct, forwarded, recursive and nested summaries, copy isolation,
and queue exhaustion. Recursive source functions were checked, never executed.
This closes the bounded mutation-propagation slice, not Chapter7 safety.

## Structured borrow-state foundation (not yet a safety pass)

Added temporary SyntaxNode lifetime_invalid and plain-value LifetimeBranchFrame
buffer, with analysis-to-touched-node maintained cleanup membership. Syntax nodes
are counted, so this refs relationship retains once while enrolled; normal tree
ownership remains. Preparation enrolls nodes before branch traversal and keeps
membership fixed. Acquisition may clear one invalid flag without unenrolling it.
Branch Begin saves incoming, Else saves then/restores incoming, Finish merges only
continuing paths; neither continuing restores incoming. Cleanup detaches first,
clears flags and truncates frames even after an unfinished branch. Buffers may
allocate as nesting first grows; no allocation-free claim. No event graph, copied
sets, or ordinary model handles in value frames.

O0 borrow-state02 build job6985 passed. Regressions6993 passed semantic82 and
references18; verification6995 confirmed all three statuses zero, stderr empty,
whitespace clean. Helpers have no production traversal caller yet: no new safety
or ordered-summary behavior established. First build6982 failed LYC201 at a split
relationship participant list; single-line existing syntax corrected it. This was
an input-syntax mistake, not a model refusal. Isolated real-driver diagnostic
borrow-state-probe01 job6994 is running, testing enrollment identity, branch join
cases, acquisition-style flag reset, unfinished-frame cleanup and reuse. Its
initial unbuilt draft used source.root instead of actual source.syntax_root;
corrected before launching the diagnostic build. Final result still pending.

Borrow-state diagnostic completion: job6994 failed native compilation because the
isolated *.ly-only copy omitted required src/native.c; no assertion ran. Preserved
build.status=1 and diagnostic. Copied that unchanged required input and resumed
only native compilation/linking against already-emitted artifacts, not a second
bootstrap invocation. job6999 native-r2/check-r2 both passed; receipt verification
confirmed both statuses zero and all four streams empty. The real-driver assertions
therefore prove enrollment deduplication, flag reset without lost membership,
continuing-arm branch joins, cleanup of unfinished frames and reuse. No production
borrow traversal, loop fixed point, ordered requirement propagation or invalidation
diagnostic has yet been implemented by this foundation. No full Ch7 claim.

## Structured loop-state support (not yet a safety pass)

Added plain per-node `LifetimeLoopFrame` stacks alongside branch frames. Incoming,
header, normal-exit and break-exit invalidation are distinct. Backedges union into
the header and record change; Repeat restores that header and reports change.
Acquisition may still clear the current-path flag. Finish joins condition-false
and break exits; Abort restores entry. All final cleanup clears both frame stacks.
No event graph, map, copied flow collection or new per-expression object was added.
Initial nesting can allocate value-array capacity; this is not an allocation-free
claim. Production traversal does not call these helpers yet.

O0 borrow-loop01 build (job7010) and semantic82/reference18 regressions passed,
all saved statuses zero and stderr empty. Disposable real-driver loop diagnostic
(job7015) built and ran successfully: backedge convergence, acquisition kill,
break-only exit without backedge pollution, nested abort and unfinished cleanup.
The copy included native.c from the outset. An initial guarded edit (7007) refused
before writes/build because the enum anchor omitted an internal semicolon; the
corrected exact anchor applied without relaxing uniqueness. No public grader edits.

Integration lesson: storage provenance resolves a borrowed name through its
initializer; an alias declaration node itself is not the selected storage path.
The future traversal must check the initializer borrow before acquiring a fresh
name selection, so a stale alias cannot be revived. Loop headers accumulate
possible invalidation, but current flags remain resettable by fresh acquisition.
Still missing: actual structured traversal, ordered requirements and local active/
stale diagnostics; no full Chapter7, O2 compiler or lifetime-safety claim.

## Integrated ordered local walk (in progress)

The new `semantics/borrow-walk.ly` consumes mutation summaries using the existing
syntax tree and temporary phase/active fields. No event graph or copied sets are
created. Branches use continuing-arm joins; loops use the tested per-node boolean
frames. Selected targets/receivers stay active through RHS/argument evaluation;
call argument uses precede callee effects. Named aliases first use their original
initializer selection before acquiring a new occurrence. Cleanup runs after the
captured Result on every function exit. Ordered parameter-pair propagation is
still missing, so this is not Chapter 7 completion.

First integrated O0 build `borrow-walk12` (job7063) passed after front-end failures
01–11 (incorrect draft API/variant names, newline conditions, explicit borrow
arguments, inferred traversal types). Existing Chapter7 run7065 passed51/112;
57 failures were compiler null unwraps from treating metadata names as storage,
and four were diagnostic text mismatches. Semantic regressions were74/82.
No bootstrap defect was established. Metadata enrollment is needed for fixed
branch membership, but provenance scanning must filter checked selections.

Corrected O0 build `borrow-walk13` (job7068) and suites7071 established105/112 and
semantic82/82; saved stderr empty. The seven failures were a bare-return path
incorrectly considered continuing, four exact LYC324 wording mismatches, and two
missing ordered helper-overlap checks. Source correction14 marks bare return
noncontinuing and uses exact `Cannot modify an array while its storage is selected.`
Build7074 is running; these latest bytes are not yet verified. Inputs fixed.
All failures and streams remain under build/ch07/borrow-walkNN. No O2 compiler,
full safety, performance parity, final chapter audit or completion commit claimed.

## Local-walk refinement and ordered-summary integration (in progress)

- `borrow-walk14` O0 build7074 passed; run7083 passed106/112 Chapter7 and semantic82, saved stderr empty. Bare return now stops continuation. Four LYC324 failures were location mismatches, not wording: earlier chat attributions to text were withdrawn after inspecting actual tuples and bounded failure output.
- `borrow-walk15` build7101 passed. Run7114 established109/112 and semantic82, saved stderr empty. Direct method/assignment mutations now anchor the diagnostic at receiver/target rather than member/operator. Remaining cases: two helper-overlap rejections still accepted, and capacity-selection invalidation incorrectly reports324 instead of326.
- The capacity case exposes a distinction: an index receiver must remain valid through evaluating its index, but is not an active store/method target. The current Index phase wrongly sets active protection; remove that flag while retaining the final stale-use check. This correction is not yet applied at this entry.
- `ordered01` build7116 is live after applying a reviewed single-file extension to borrow-walk.ly. Shared traversal takes an optional focused mutation effect, exports durable cross-formal requirements, substitutes callee requirements before effects, and uses the existing change-driven TailLinked queue. No new model fields/graph/sets. One function enrollment/walk/cleanup routine serves both summary and diagnostic modes. No runtime evidence yet.
- Draft guard7111 refused before any production write (actual overlap block differed). Corrected draft used real requirement.parameter backlink, symbol parameter list, lifetime_schedule(function), and existing diagnostic Result construction rather than an imagined helper. Ignored draft/baseline retained under build/ch07. JSON extraction7094 was setup failure because grader stdout is text, not JSON; no tests ran there.
- Full current guide1–802 refreshed and retained before edits. No bootstrap changes, workers, pushes or installs. Chapter7 remains uncommitted/incomplete; full O2/retained/audit/teaching/completion commit remain.

### Ordered traversal: first runtime evidence

`ordered01` build7116 passed O0; run7122 passed111/112 unchanged Chapter7 cases and semantic82. Both helper-overlap rejections now pass, including forwarding; saved statuses record chapter7=1 and semantic=0. The sole failure is capacity-selection invalidation: expected326, actual324. This disproves the earlier call-anchor attribution; actual acquisition category was wrong.

The shared walk now takes an optional focused LifetimeEffect. Summary mode tracks invalidation caused by that formal path, exports later uses through other borrowed formals with lifetime_require, and substitutes callee requirements through ordered actuals before applying effects. Scalar value formals do not participate. Existing TailLinked pending membership schedules functions once initially and only on relevant newly exported requirements thereafter. Each effect walk independently enrolls/clears scratch. Diagnostic mode follows convergence and checks actual same-root/deeper-path overlap. No new model fields, event graph, copied sets, or global repeated sweeps.

`ordered02` build7131 is running after two guarded corrections: Index completion retains stale-use checking but no longer protects its receiver as an active store; lifetime_require validates used-depth against canonical array nesting before insertion. The scalar leaf depth remains valid. No runtime result yet for these bytes. Guard7127 refused before either write (obsolete phase/layout anchor); exact narrower read corrected the patch in7131. All prior evidence and failed setup receipts retained. Full O2 compiler, retained regressions, whole-chapter review and completion commit remain outstanding.

## Full array milestone and unsafe-source correction

- ordered02 build7131 and test7140 passed: Chapter7 arrays112 and semantic82, statuses0 and empty stderr. The Index stale-read classification correction is now behaviorally verified.
- final01 campaign7143 completed all23 original stages0/empty stderr (verified7162): O0 retained suites/control/older unsafe selector; O2 build and retained suites/semantic7/arrays112/control/older unsafe selector; comparison selfcheck and explicit PEG corpus. These are distinct from the required Chapter7 unsafe selector.
- Running `graders/ch06/unsafe.py --chapter=7 build/O0/lyric` separately failed (7145): emitted unsafe C retained the bounds diagnostic under `#if LY_SAFE`. Preprocessor removal was insufficient for the chapter's emitted-source contract. No exceptional unsafe program was executed.
- runtime.ly now emits the checked or unchecked ly_array_index body at emission time; shared allocation/size integrity checks remain unchanged. Campaign7161 under build/ch07/unsafe-fix01 is live: O0/O2 builds, unsafe7, arrays, runtime, control. No corrected-result claim yet.
- Whole-chapter audit remains incomplete. Current borrow-walk source read through EOF confirms focused per-effect state and unconditional cleanup; array runtime/owner helpers reviewed, full source/reference coverage and economic comparison still pending. Teaching still contains obsolete canonical-type/borrow-graph prose: attempted guarded replacement7158 failed before writes; use actual paragraph anchors, not remembered wording.

## Unsafe emission correction verified; teaching reconciliation

Campaign `build/ch07/unsafe-fix01/run.sh` (job 7161) completed successfully: both compiler O0 and O2 builds, required unsafe `--chapter=7`, arrays112, runtime80 and control250. All ten saved statuses are zero and all stderr files empty. Exceptional unsafe fixtures remained emission-only. The failed original unsafe receipt is preserved: C preprocessing removed bounds checks but the emitted-source contract required omitting their diagnostic text. `emission_runtime` now selects the checked or unchecked index helper at emission time; mandatory allocation checks remain shared.

Chapter teaching now describes permanent canonical types and direct syntax-based lifetime state rather than analysis-owned types and per-expression event graphs. Restored explicit scalar-write versus backing-replacement rules after reviewing the documentation diff. Grader README now labels former final03 evidence as retired, separate from fresh runs. Guard failures during documentation edits saved no files; one trailing whitespace check masked the script failure, then subsequent commands used fail-fast sequencing.

Whole-chapter review remains incomplete. This review read lifetime declarations/state helpers, lifetimes/provenance, references, emission reference/Common interfaces, canonical types, and earlier full borrow-walk/runtime/array helpers. A broad combined reference/diff report clipped; do not count it as full coverage. Original C# Check1390–1685 was revisited, but remaining applicable source/integration and reference review still required. Stale emission comments about projected support and compact unsafe C void-cast layout remain cleanup candidates; no Lyric edits in this review turn. No measured speed parity, leak proof, human walkthrough, or chapter completion claimed.

## Whole-chapter audit and final correction campaign

Reviewed remaining semantic/Common/integration and emission diffs, including all new
helpers, against applicable C#7d01a3f array/acquisition/borrow/emission responsibilities.
Review recorded in ch07-implementation-review.md with explicit cost/coverage limits.
Removed unused emission_call argument syntax cursor; expanded emitted-C transfer and
void-cast layout; corrected stale projected-place comments/fallback. Guards7200/7202
refused before all writes/builds;7204 saved actual source and started review01 campaign.
O0 build/unsafe7/arrays112/runtime80/control250 all passed. O2 still pending job7204;
inputs fixed. No new grader or bootstrap changes. Full guide1–802 refreshed/retained
before edits. Figure canonical ownership was stale, corrected DOT/relationship note;
Graphviz render7216 and whitespace passed, SVG not visually inspected. Corrected exact
table endpoint entries after declaration check. No chapter completion/commit yet.

## Final audit campaign complete

Job7204 (`build/ch07/review01/run.sh`) completed with exit zero. All ten
O0/O2 build/unsafe7/arrays112/runtime80/control250 receipts are zero with empty
stderr (verified7222). No production edits followed. Whole-chapter review is
recorded in ch07-implementation-review.md; no measured speed parity, leak proof,
visual SVG inspection or human walkthrough is claimed.
