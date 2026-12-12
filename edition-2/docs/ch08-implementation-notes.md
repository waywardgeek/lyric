# Chapter 8 implementation notes

## Edition 2: structured IR

At `19f4aa2`, inspection and C emission consume the same validated graph.
The driver can use the checked writers immediately after semantic checking;
editing clients must recheck before publication. See the [implementation
review](ch08-implementation-review.md) for retained results and the
[compiler comparison](ch08-compiler-comparison.md) for the separate timing
experiment and design review.

The walkthrough illustrates the distinction between order and identity.
The two constants executed before the lower-numbered NewArray. Move and
FreeArray selected the same holder, but Return selected the transfer.
Following the operand links explains why the caller still owns live storage.

## Historical class-first notes (now Chapter 9 work)

The following notes predate the IR-first split. They are not evidence of
class support in the Chapter 8 compiler.

## Permanent nominal identity foundation

Bill approved reusing the permanent type identity on reanalysis of the same
surviving class declaration. `SyntaxNode.nominal_type` is independent of disposable
checked facts. The nominal `SemanticType` identifies itself in the canonical key;
its permanent `Sym` spelling supplies diagnostics and a cached hash, not equality.
Different same-named declarations remain different types even when hashes collide.
Arrays continue to key by permanent element identity.

`SemanticType.class_symbol` / `SemanticSymbol.nominal_type` is a maintained
nonowning OneToOne relationship. Analysis owns symbols through existing scopes;
destruction detaches the current symbol but does not destroy the permanent type
or retain declaration syntax. Class member checking is not implemented yet.
The C formatter has an explicit unreachable class case until class lowering exists;
this is a temporary integration boundary, not an established class ABI.

O0 production build `build/ch08/nominal03` succeeded. Existing semantic82 and
arrays112 passed, statuses zero and stderr empty. The disposable real-driver
`build/ch08/nominal-probe01` build-r2/check-r2 succeeded with empty stderr and
empty check stdout. It verifies declaration reuse, distinct same-name identity
and equal-hash collision, canonical arrays of those identities, maintained symbol
backlink, analysis destruction detachment, and same-declaration identity after new
analysis construction. It uses ordinary test symbols rather than a class checker.
No Chapter 8 public suite, O2 compiler, layouts, class lifetime or emitter support
is established by this milestone.

Failures retained: nominal01 nonexhaustive C-type match after new kind; nominal02
self escaped into its key before cached hash initialization; fixed initialization
order in nominal03. Formatter edit guard refused before writing due wrong existing
array spelling. Initial disposable probe failed member inference on untyped syntax
locals; explicit SyntaxNode locals compiled. A guessed DeclarationCollection.cs
extraction failed and produced an empty ignored reference file; no evidence came
from it. Actual original reference collection is inline in Compilation.Check at
7d01a3f, read through line260, not a separate collector function.

Next: install all top-level class identities before resolving members/signatures;
reuse SemanticSymbol and owning member scopes, not a class-definition wrapper.
Class lexical and member lookup must remain distinct so methods cannot see bare
fields as ordinary locals. Then integrate checking/emission/lifetime behavior and
full Chapter 8 contracts. Chapter 9, not Chapter 8, introduces IR; Bill is available
to question those critical data structures when that chapter begins.

## Member-scope and declaration integration in progress

The separate class-owned `member_scope` / `class_owner` OneToOne relationship
and Class/Field symbol kinds compiled in O0 `build/ch08/members01` (job7304,
exit0). Class member scope has no lexical parent; method parameter scopes point
to globals directly. This separates qualified member lookup from lexical lookup.

Declaration integration now installs top-level nominal identities before member
collection and signatures. Ordinary scope-owned symbols represent fields/methods;
methods retain existing source-function navigation, no class-definition wrapper.
Receiver parameters get the owning nominal type. This source is not yet verified:
`build/ch08/collect03` job7323 is running. Normal body checking still rejects class
declarations, so no class source support or emitted-C behavior is claimed.

Failures: guarded initial relationship edit refused before writing (omitted existing
Type enum case). The first collection draft used stale interfaces and refused its
first guard before source writes/build; it is obsolete. The current draft saved,
then collect01 failed multiline condition syntax; collect02 failed nonexistent
syntax_text_is; actual predicate is semantic_text, fixed for collect03. Required
named-type lookup initially skipped due optional anchor logic, explicitly corrected.
Lesson: required edits must fail on absent anchors, not silently become optional;
read current constructors/backlink direction rather than reconstruct from memory.

Next collect7323, verify retained semantics, integrate method-body checking while
keeping unsupported class lowering a normal LYC401 refusal. Then actual member/
constructor checking, ownership/layout/lifetime emission and full Chapter8 checks.

Collection follow-up: collect03 job7323 completed exit0, build.status0 and empty
build.stderr verified7327. Semantic/array regressions job7328 are running; no result
claimed yet. The parser source confirms Class/Field carry name text directly,
Function uses a Name child. Visibility is a child of a field, so the current
single-child field restriction still needs refinement to distinguish permitted
visibility from unsupported initializers. Class bodies remain rejected by the old
body traversal; constructor/member expression checking and all class emission are
not yet implemented. No new language/bootstrap change.

## Shared body checking and temporary emission boundary

Extracted the existing function body path into private `semantic_function_body`.
Top-level functions and class methods invoke it in source order, using their already
prepared parameter scopes. Classes no longer enter the function-only scope unwrap.
Until class lowering is integrated, emission reports located LYC401 before ordinal
preparation/runtime output; the temporary nominal formatter assertion is not exposed.

O0 bodies02 build succeeded. Three disposable probes passed: empty constructor and
scalar-returning method check; missing method return reports existing LYC309; emission
refuses with LYC401 and empty stdout. Initial probe incorrectly expected LYC310;
corrected only the probe, retaining its failure. Two draft edit guards refused before
writes; first saved build hit inferred syntax-cursor Member checking, fixed explicit
node/cursor types. No bootstrap repair.

The Chapter7 semantic selector then failed only its intentionally retired class
rejection (81/82). Correct Chapter8 selector and retained arrays are running as job
7360; do not count that earlier expected mismatch as a new language defect. Class
member access, constructor calls/initialization, runtime layout and lifetime effects
are not implemented by this body-dispatch slice. All Chapter8 changes uncommitted.

Job7360 completed successfully: Chapter8-selected semantic suite and arrays112 both
status0 with empty stderr; bodies02 build and disposable probe runner likewise0/empty
stderr. No live jobs remain. This supersedes the running wording above, not the limits
on unfinished class behavior. Public graders were unchanged.

## Constructor-call checking increment (in progress)

Constructor calls now resolve the class-owned constructor function, register the
existing call binding/dependency, check explicit arguments in order, and produce
the permanent nominal type rather than the constructor body's unit type. Discovery
recognizes class names as nominal call hints. No symbol handle enters SemanticFact.
`semantic_explicit_parameters` uses class ownership to skip implicit self; the
ordered parameter relationship remains authoritative. Class emission still refuses
before publication. Field selection/initialization and class-wide lifetime effects
remain unfinished.

All-before-write draft guards refused three times on inaccurate literal anchors;
no source writes/builds occurred for those refusals. The first saved five-file
build failed because parameter count is u32 but decrement used u64. Corrected
constructors02 O0 build passed (job7378), with empty stderr. Seven disposable
checker probes passed (job7386): nominal result/context, explicit argument,
missing constructor329, arity303, nominal mismatch304, explicit array mutation
propagation326, and safe last-use ordering. These are checker-only, not runtime
class evidence.

Source review found the second formal-to-actual search for ordered requirements
still included self. A constructor that grew an array then wrote an overlapping
reference was incorrectly accepted; original receipts are constructors02/ordered.*.
Corrected that search to share the explicit-parameter rule and added an eighth
probe. constructors03 build job7387 is running; correction not yet verified.
No public grader changes, bootstrap changes, or Chapter8 completion claim.

constructors03 correction verified: O0 build7387 and campaign7392 both terminal0;
eight checker probes, semantic82 with Chapter8 selector, and arrays112 passed.
All four saved stage statuses are zero and stderr empty. The ordered-overlap case
now reports326 while the safe last-use case remains accepted. Both directions of
ordered formal substitution must omit implicit self; no runtime class, field
initialization, O2 compiler, or full Chapter8 result follows from these checks.
Source review during the build revisited original member checking: selecting self's
field bypasses whole-self completeness only, not per-field read checks. Next slice
must preserve that distinction with actual field state and existing branch frames.

## Field visibility and constructor-state integration

The field collector now accepts the parser's type-plus-Visibility child shape,
while continuing to refuse initializers. O0 fields01 build7408 and campaign7416
completed successfully: ten declaration/constructor probes, Chapter8-selected
semantics82, and arrays112; saved statuses zero and stderr empty. This does not
establish field access control or initialized-field checking.

Constructor state integration adds a shared relationship-based constructor test
(function -> member scope -> class, matching constructor name), source-ordered
completion checks, and reset of existing field assignment facts/frames around body
checking. Branch and loop traversal detour through the constructor's member scope;
lexical lookup remains unchanged. Explicit return checks completion; fallthrough
checks at the function declaration. The body Result is captured before mandatory
reset, so errors cannot bypass cleanup. Ordinary method state is not constructor
state. Field reads/writes and whole-self exposure remain to integrate.

Initial edit7427 refused before source writes. Build7429 then failed because the
new helper used guessed `definite`/`possible` names; corrected to the existing
`definitely_assigned`/`possibly_assigned` fields. O0 field-state02 build7432 is
pending at this note; six checker-only completion probes are prepared, not run.
No claim of Chapter8 completion or class C lowering follows from this slice.

Field-state02 is now verified: build7432 and corrected campaign7440 completed0;
O0 build, six completion probes, previous ten constructor/declaration probes,
semantics82 and arrays112 all saved statuses0/empty stderr (verified7442).
Initial campaign7438 stopped at probe syntax201 (missing field/method separator);
production was unchanged, failed probe receipts preserved, separator corrected.
Negative completion probes check exit/code, not exact diagnostic text/location.
Field writes are still unsupported; positive initialized-field joins are not yet
verified. Only explanatory flow comments changed after this campaign. Documentation
guard7442 refused before writes; corrected against actual module comment.

### Field selection/assignment integration in progress

Added a shared field-selection operation over an already checked receiver. Member
expressions reuse the iterative one-child expression traversal; discovery reads
member type hints without bindings, while evaluation installs the existing
IdentifierBinding and place fact. Ordinary field assignment selects its receiver
before the RHS and records initialization only after successful RHS type checking.
The actual constructor receiver is identified through its first-parameter ownership
relationship, not a name comparison. Whole-receiver uses require completion;
transparent grouping followed directly by field selection instead checks the field.
Writes through another object do not initialize the current receiver.

This is not class lifetime or emission completion. Field reference acquisition,
method calls, class destruction effects and lowering still require integration.
Eleven disposable checker probes cover successful/failed field initialization,
branch joins, other-object writes, whole-self escape and contextual field typing.
They are prepared but have not run at this checkpoint.

Guarded draft attempts 7456/7459/7460/7462 refused before all production writes.
The draft confused Group/Expression with a nonexistent Parenthesized kind and
repeated discovery/evaluation anchors; the corrected script scopes each phase.
Saved patch7463 passed whitespace checks. Build7464 failed because the assignment
arm used nonexistent statement/RHS names and an unwrapped status return; corrected
to the actual node parameter, last child and Result.Err convention. O0 build7466
is running against fixed inputs in build/ch08/field-members02. No runtime or
checker success is claimed for these bytes yet. Approved bootstrap unchanged.

Field-members02 completion: build7466 exited0; campaign7473 passed all eleven
corrected probes, semantic82 (--chapter=8), and arrays112. All four saved statuses
are0 and stderr streams empty. Initial7472 probes used invalid `var x` field
syntax; ten parsing failures were test setup, not checker defects. Preserved
probes-first output, corrected declarations to `x: T`, reran without rebuilding.
Negative probes assert code/status, not full exact diagnostics. This establishes
constructor branch-state integration, read-before-write and whole-self completion
checks for these cases; no O2 compiler/class runtime/lifetime/fullChapter8 claim.
No production input changed after the successful build. Field references and
method receiver calls remain next integration work, followed by class lifetime
and lowering. All Chapter8 work remains uncommitted; unrelated scratch preserved.

## Field-reference acquisition (verification pending)

The reference checker now admits a checked Member place alongside Name and Index.
Expression checking still precedes acquisition, so references to uninitialized
constructor fields are refused by the same field-read rule. Writable acquisition
checks the selected fact's read_only_storage regardless of whether the place has
a named root; the existing scalar immutable-name rule remains separate. No new
facts or relationships were added. Class-storage invalidation and field-reference
C lowering are still incomplete; this is permission/admission work, not lifetime
safety evidence.

The first guarded draft refused before any source write (incorrect remembered
field spelling/diagnostic). The corrected patch preserves read_only_storage and
LYC323. O0 field-refs01 build job7485 is pending; seven disposable checker probes
are prepared but have not run. Probe creation succeeded, then a guessed prior
run.sh read failed; that command supplied no test evidence.

Field-reference slice completed: build7485 and campaign7490 terminal0. All four
saved statuses (build/probes/semantics/arrays) zero and stderr empty. Seven probes
passed, including writable scalar/array field aliases, readonly read/write refusal,
permission upgrade refusal, uninitialized-field acquisition and explicit argument
acquisition. Negative probes check diagnostic codes, not exact messages/sites.
Unchanged Chapter8-selected semantic82 and arrays112 passed. No O2 compiler/full
Chapter8/class execution or field lifetime-safety claim. No live jobs at this point.

## Method-call integration in progress

The new call checker evaluates a member receiver once, dispatches arrays to the
existing operation checker with that fact, and resolves class methods in their
actual member scope. Constructor-as-instance-method calls are refused. Discovery
uses receiver preview for result hints; checked bindings remain authoritative.

A shared formal-to-actual operation maps method self to its receiver, constructor
self to no caller storage, and explicit parameters through the ordered parameter
relationship. Mutation and ordered-use substitution reuse this operation and the
existing overlap checker. The structured borrow walk evaluates the class receiver
before explicit arguments using a distinct completion phase, leaving the array
operation phases intact. No new persistent fields, call objects or argument map.

Several all-before-write guards refused inaccurate draft anchors; those drafts
changed no production source. The actual methods-current.py patch saved five files.
methods01 failed bootstrap member inference on the new syntax cursor; explicit
SyntaxNode cursor annotations were added in methods02. Build job7517 is pending;
eleven checker-only probes are prepared, not executed. No method-runtime, class
storage-lifetime, O2 compiler or Chapter8 completion claim follows from this slice.
Source review notes that formal-to-actual lookup scans parameters; avoid looking up
parameters with no exported effects, and retain this cost in the chapter audit.

Method methods02 build7517 and corrected campaign7524 completed successfully:
O0 build, eleven checker probes, semantics82 and arrays112 all status0/empty stderr.
The first probe run7523 used unsupported interpolation in its common method body;
all tests stopped before the intended cases. Preserved setup failure output/status,
replaced that probe-only use with an integer assertion, and reran without rebuilding.
Probes cover zero/two explicit arguments, fresh/grouped receivers, result inference,
arity, unknown/field/constructor-as-method refusal, mutation after a method call,
ordered overlapping explicit arguments, and separate-storage acceptance. Negative
checks assert diagnostic codes, not full messages/locations. Array regressions
exercise generated C O0/O2, not an O2 compiler build or class C emission.

Review correction: several drafts assumed obsolete function offsets, variable names,
and a nonexistent member branch in the borrow walker. Refused guards wrote nothing.
The applied walker uses phase3 for class receiver completion, preserves array phases
1/2, and reuses borrow_ordered rather than adding a second overlap implementation.
This slice adds no model fields. Class storage/destruction summaries and lowering
remain unfinished; receiver-aware substitution alone is not their verification.

Method follow-up methods03 build7526 and campaign7533 completed: all eleven probes,
Chapter8-selected semantics82, and arrays112 passed, all four saved statuses0 and
stderr empty. The two lifetime passes now skip actual-argument lookup for formals
with no mutation effects. This avoids needless scans; no speed measurement is claimed.

Class-wide summary increment: ordinary LifetimeClassEffect is jointly owned by the
function and class symbols, with separate monotone allocation/destruction flags.
Insertion looks up the existing pair and only new flags schedule callers. Checked
constructor calls export allocation in the caller; ordinary calls import known
callee class effects through the existing queue. No second solver, argument map,
or permanent retention of analysis symbols. Destruction events and diagnostic
consumers remain unimplemented; this is not class safety evidence.
The first edit guard7545 refused before writes (incorrect comment/call anchors).
Saved class-effects01 failed parsing because I incorrectly wrote `var` on class
fields; corrected ordinary field syntax in class-effects02. Build7551 is pending.

Class-effects02 build7551 and campaign7558 completed successfully; saved-receipt inspection
confirmed production build/method11/semantic82/arrays112 and disposable diagnostic
build/check all status0, stderr empty; diagnostic check stdout empty. The real-driver
probe establishes direct constructor allocation, forwarding, recursive convergence,
two distinct classes, no spurious self-allocation on the constructor body, and empty
pending queue. Recursive input was checked, not executed. No O2 compiler or class
invalidation/destruction safety claim. Source whitespace check passed.
Review for the next consumer found that borrow-walk skips all Member parents as call
metadata; ordinary field selections require a distinct completion/acquisition path.
Also keep allocation and destruction causes separate when exporting later-use
requirements: allocation-before-use plus destruction-after-use must not manufacture
a destruction-before-use obligation. Neither correction is implemented yet.

## Field storage identity and selection completion

The existing borrow walk treated every Member wrapper as method metadata. Checked
field selection now completes after receiver evaluation and validates that receiver;
method callees still skip the metadata wrapper. Mutation candidate filtering includes
checked fields. Provenance follows the existing field binding to its declaration,
conservatively sharing the root across instances rather than treating separate access
syntax as independent storage. No new model fields, relationship or flow graph.

O0 field-path01 build and campaign passed: six disposable field-storage checker
probes, eleven existing method probes, Chapter8-selected semantics82 and arrays112.
All five saved statuses are zero with empty stderr. Field probes establish stale
array-element rejection after direct growth, replacement and helper growth, safe
last-use ordering, ordinary reads and descriptor survival across backing growth.
Negative probes assert codes only. This does NOT establish class allocation or
destruction invalidation, class runtime behavior or O2 compiler coverage.

Several guarded drafts refused before all writes because I used remembered helper
names/anchors instead of the actual inline walk. The successful patch used literal
source regions; these were patch-preparation failures, not bootstrap limitations.
Next: class-effect consumers and cause-specific ordered requirements, preserving
allocation versus destruction and field descriptor versus array backing distinctions.

### Cause-specific class requirements (consumer not yet integrated)

Added `LifetimeClassRequirement`, jointly owned by a class effect and the used
formal parameter. One record per formal/depth carries independent monotone
allocation-before-use and destruction-before-use flags. Keeping the causes
separate prevents allocation-before-use plus destruction-after-use from being
misreported as destruction-before-use. Insertion deduplicates, and only new
knowledge schedules callers through the existing pending relationship. Both
array and class requirements share the finite formal-storage-depth check.

O0 class-requirements02 build completed successfully (7606). First guarded edit
refused before writes; first saved build failed on unsupported `private func`
spelling, corrected to module-local plain `func`. These were drafting errors,
not lifetime model refusals. Regression/mechanics campaign 7614 is still pending
at this note: semantic82 has passed, array suite and copied-driver assertions
must be collected. No production consumer or new class-safety claim yet.

Fixture review emphasizes constructor sequencing: allocation occurs after
actual argument selection but before constructor-body uses. Do not export an
allocation from the constructor body merely to simulate that call-site event.
The forthcoming consumer must check selected field arguments against the real
allocation event while preserving separately allocated array backing storage.

### Class requirement mechanics verified

The corrected production model build and Chapter-8 semantic82/arrays112 passed.
The copied real-driver requirement probe build also passed, but its first check
invocation used the wrong executable path; the earlier campaign also lacked the
bootstrap environment. Both setup failures remain in class-requirements02 receipts.
The corrected probe-r2 check used class-requirements-probe01/build/O0/lyric and
passed with empty streams. It verifies independent allocation/destruction ordering
flags, requirement identity/deduplication, depth bounds, and caller requeue mechanics.
No class requirement consumer or class-allocation rejection is established yet.

### Class allocation consumer integrated; verification pending

The shared borrow walk now carries either an array-effect focus, a class-allocation
focus, or neither for local diagnostics. Class-focused passes ignore array causes;
array-focused passes ignore class causes. They use the same selection histories,
branch/loop handling, enrollment, and unconditional cleanup, not another graph.
Depth-zero field selections are tied to their declaring class via the existing field
binding/member scope. Allocation of that class invalidates those slots, not ordinary
handles or separately allocated array backing at greater depths. Formal borrows in a
focused pass conservatively carry the cause until caller actuals resolve overlap.
Allocation-before-use requirements propagate through the existing change-driven queue.
Destruction flags are deliberately not consumed yet; no destruction safety claimed.

Constructor allocation occurs after argument evaluation/selection but before final
argument uses. It is not falsely exported by a constructor body merely because that
body initializes a new instance. Ordinary helper effects occur after final argument
uses; ordered requirements account for uses inside the helper itself.

All guarded draft failures before the single write preserved production source.
Subsequent failed consumer01–04 builds exposed my mistaken endpoint/predicate API
assumptions, not a language limitation: effect owner is object_class; requirements
really are requirements/effect (my attempted correction to ordered_requirements was
wrong); semantic_constructor returns a nullable class symbol, not bool. The initial
Member diagnostic was prematurely attributed to unwrap inference. Explicit locals
are harmless, but the actual failure was the wrong endpoint name.

consumer05 build is running; its prepared unchanged public subset contains 26 cases.
No consumer runtime success, O2 compiler, full Chapter8 pass, or speed parity is yet
established. Each allocation scans enrolled selections; this cost is explicit.

### Allocation consumer05 results and remaining field-summary gap

O0 consumer05 build completed successfully. The unchanged selected Chapter8 checker
subset passed 24/26 cases. All selected class-allocation/order cases passed, including
same/other class, field versus payload, last use, forwarding, constructor arguments,
later arguments, reacquisition and loops. Two array-field helper cases were wrongly
accepted: array-field-helper-effect and array-field-helper-order. The other-field
control passed. The failed subset status1 and complete output are preserved; no
full Chapter8 success is claimed. Separate semantic82 (--chapter=8) and arrays112
regressions both passed with zero statuses and empty stderr. No O2 compiler campaign.

The missing facts are function-specific mutations of a field declaration root:
mutating C.a must propagate without treating C.b as the same storage. Current export
accepts only formal roots, so these helper mutations vanish. Next planned change is
to reuse LifetimeEffect with a function owner in addition to its storage-root owner,
allowing formal and field roots without a duplicate effect type or global field flag.
Field-root propagation uses declaration identity rather than argument substitution.
This extension has not been implemented at this checkpoint.

### Function-owned field mutation summaries (verification pending)

The allocation consumer's two remaining selected failures showed a different gap:
array mutations rooted at a class field disappeared at helper boundaries. Class-wide
mutation would incorrectly invalidate another field; a field-global flag would lose
which function performs the mutation. `LifetimeEffect` now depends on both its
function and storage root, keyed by function/root/depth. Existing root navigation is
retained, and the function's `storage_effects` enumerates actual exported effects
without scanning effect-free parameters. Both parents own the dependent fact.

`lifetime_call_root` maps formal roots to actual arguments and field roots to their
existing declaration syntax. Mutation propagation and ordered-use substitution share
that operation. Focused walks admit field roots but exclude two different field
declarations from possible aliasing; borrowed formals remain conservative. Existing
branch/loop state and `borrow_function` cleanup are unchanged. Only new facts schedule
callers; no new flow graph, per-call mapping, or transient summary collection.

Several guarded draft attempts refused before all production writes because I used
inaccurate comments, local names, and function shapes. They are patch-preparation
errors, not compiler limitations. The eventual edit accidentally removed the shared
`lifetime_formal_path` validator between two named replacement endpoints; restored
from this fresh compiler's own diagnostic copy, not retired code. Build01 preserved
that missing-helper diagnostic. Build02/03 exposed visible-name collisions between
storage and class effect loops; named the new cursors `storage_effect`. Build04 is
running (job7703), source inputs frozen; no behavior result claimed yet. The unchanged
26-case selection and semantic82/arrays112 campaign are prepared under
`build/ch08/field-effects04`. Prior consumer05 24/26 failure remains preserved.

Field-effects04 build7703 completed successfully. Its unchanged selected checker
run7709 remained24/26: both previously missed helper cases now reject correctly,
and the different-field control passes, but two valid constructor-growth cases
newly reject. Fail-fast prevented the later regressions in that campaign.
Inspection showed fresh constructor self-field initialization being exported as
replacement of preexisting instances' field backing. Field identity is conservative
for overlap, but does not erase the constructor receiver's freshness.

The export boundary now walks the selected place through acquisition/index wrappers
and uses the existing resolved `semantic_self_constructor` identity check to exclude
fresh self-field mutations. Local lifetime checking is unchanged; mutations through
other receivers and forwarded effects remain exported. Field-effects05 build7712 is
running; the correction and prepared26/82/112 campaign are not yet verified. No
class destruction or emission coverage is implied by this increment.

Field-effects05 build7712 and campaign7715 completed successfully. The saved
build/selected26/semantic82 chapter8/arrays112 statuses were verified all zero,
with all stderr empty. Both previously missing helper rejections, the different-
field control, and both valid constructor-growth cases pass. Compiler O0 only;
the array runner exercises generated C at both C optimization levels. Only
comments changed after this campaign. No fullChapter8, destruction, class emission,
O2compiler, wholechapter audit, or completion commit claim. Unrelated scratch files
remain untouched. The earlier field-effects04 failure remains preserved.

## Finalizer declaration boundary (verification pending)

Added a nonowning class-to-finalizer role on existing SemanticSymbol objects;
member scopes remain the method owners. Signature checking records the accepted
`final` modifier, rejects constructor hooks/non-self-only or non-unit signatures/
duplicate hooks with LYC333, and attaches only after all validation. Ordinary
method dispatch rejects direct calls through the hook role. Existing top-level
modifier refusal is unchanged. No destruction events, counted cleanup, emission,
or transitive self-destruction check is established by this declaration increment.

Two guarded drafts refused before any production write because they guessed the
signature's local names/layout. The complete function read corrected the edit to
use its existing declaration/class_owner variables. Final guarded current.py saved
three paths; O0 build finalizers01 is pending. A disposable runner selects five
unchanged public LYC333 cases, a valid hook, allocation26, semantics82 and arrays112.

Finalizers01 O0 build succeeded (7737). Initial subset setup selected nonexistent
names (3/5 found), then inspection incorrectly treated tuple cases as objects;
no cases ran from those attempts. Corrected fixture names ran all five: 0/5,
although each rejected. Actual contracts require LYC332 for direct calls and
specific "final hook" wording for LYC333 signature errors. My draft diagnostic
summary was wrong. Finalizers02 corrects only those codes/text and is building;
no valid-hook/regression stages ran after the fail-fast rejection suite. Original
failure receipts remain in finalizers01. No grader expectations changed.

Finalizers02 build7748 and campaign7754 completed the declaration increment:
five unchanged finalizer rejection cases, valid-hook check, allocation26,
semantics82 (--chapter=8), arrays112 all pass. Receipt verification7755 confirms
six statuses0/empty stderr. Production changes remain three files; no grader
edits, runtime destruction, counted cleanup or O2 compiler claim.

Located the completed ORIGINAL C# Chapter8 reference:
a4118528bd8cdab6110a203e711d9f56fd9051f7, "Complete Chapter 8 classes and independent
reconstruction". Ignored reference-complete/Check.cs preserves it separately from
7d01a3f WIP. Read signature validation240–275; exact hook diagnostics agree, and
search locates transitive self-destruction validation351–353 after propagation.
Use this actual completed reference for subsequent Chapter8 behavior/audit;
no candidate implementation reused. Earlier mixed-snapshot limitations should
not excuse failing to compare against the now-located completed reference.

### Destruction vocabulary (build pending)

Added `SemanticSymbol.counted_class`, initialized false and set when member
collection accepts the class's `value` modifier. This is declaration information,
not holder occupancy or object validity. Added `ObjectOperation.None/Destroy` to
checked facts, initialized to None; no destroy call is admitted/tagged yet.
Build receipt: `build/ch08/destroy-model01`. Regression campaign is prepared but
not yet run. The first edit guard failed before writes on a guessed `mutable`
field name; actual `mutable_binding` and the complete modifier branch were read
before the successful guarded edit. No bootstrap changes.

Completed C# reference `a4118528bd8cdab6110a203e711d9f56fd9051f7`
Check.cs450–590 confirms separate object and storage histories: allocation
invalidates depth-zero class field storage, destruction invalidates ordinary
handles and all field-storage depths, and counted handles are not killed by
another holder's release. Preserve these distinctions with direct scratch state,
not the reference's copied per-event sets. Explicit destroy admission and effect
integration remain next; this vocabulary increment is not destruction safety.

Destruction vocabulary build completed successfully (7771). Campaign7781 completed:
finalizer5, valid-hook check, allocation26, semantics82 chapter8, arrays112 all passed.
All six saved statuses zero and stderr empty. O0 compiler only; no destruction
admission/safety or Chapter8 runtime claim. No production edits during consumers.

### Explicit destruction call integration (verification pending)

The checker now recognizes `destroy()` before class member lookup, requires zero
arguments, rejects counted classes with LYC331, and returns a unit fact tagged
ObjectOperation.Destroy. A real finalizer, when present, supplies an ordinary
IdentifierBinding and caller dependency; hookless destruction creates no fake
function. The borrow walk reuses method-receiver phase 3 and bypasses the missing
binding for hookless calls. Summary export records the receiver class's destruction
before importing optional finalizer effects. This is admission and summary wiring,
not yet object-invalidity or counted-cleanup safety. Dead ordinary handles and field
payload invalidation still require the separate object state and destruction cause
consumer. The class emitter remains deliberately unsupported.

The first guarded edit refused before all production writes because it assumed
`call`/`function` locals instead of the actual borrow_call `node`/`symbol` names.
The corrected three-file patch started destroy-call01 build7792. Its inputs remain
fixed while running. Four admission probes plus prior finalizer/allocation/semantic/
array regressions are prepared but have not run at this note's creation.

Destruction-call admission milestone complete: destroy-call01 build7792 and campaign
7797 exited zero. Saved build/probes/finals/valid/allocation/semantics/arrays statuses
are all zero with empty stderr. Four new checker probes cover ordinary destruction,
a real finalizer hook, arity329, and counted refusal331 (negative messages checked
as substrings); existing finalizer5/allocation26/semantic82/arrays112 passed unchanged.
This establishes O0 checker admission and preserved behavior, not destruction safety,
O2 compiler conformance, class runtime, or direct summary-inspection proof. Summary
producer wiring is source-reviewed only until the destruction consumer is tested.

### Independent object-invalidity state (build in progress)

Added SyntaxNode.lifetime_object_invalid and matching plain branch/loop frame
values. Tracking asserts both flags clear; branch alternatives restore each
independently; joins preserve possible invalidity on continuing paths; loop
backedges grow the header if either fact grows. Normal and break exits remain
separate, and abort/cleanup restore or clear both. No object-death consumer is
connected yet, and counted-holder occupancy is not represented by this flag.

The first object-state01 guarded draft refused before all writes because it
assumed local frame copies rather than the existing indexed frame updates. The
corrected four-file change started build7803; exact saved helper read confirms
both facts participate in all transitions. Compilation and runtime state checks
remain pending at this note. Production source is frozen until the build settles.

### Independent object-history state verification

Object-state01 O0 build (7803) completed successfully. The fresh copied-driver
object-state-probe01 build/check (7811) both exited zero with empty stderr and
check stdout. Assertions exercised independent storage/object branch histories,
sole-continuing-arm joins, object-only loop header growth and stability, abort,
unfinished-frame cleanup, deduplicated enrollment and reuse. This verifies state
mechanics, not destruction diagnostics or counted-holder occupancy.

The local destruction consumer is now building in object-use02 (7837). It marks
ordinary handles and all field-storage depths on direct/imported destruction,
checks declaration history before fresh name acquisition, and distinguishes
whole-handle reassignment from reading the old destination. No class-focused
ordered destruction consumer or counted cleanup is claimed. Multiple guarded
drafts refused before any production write because they assumed a different walk
layout; after actual blocks were used, object-use01 failed multiline expression
syntax, corrected with parentheses in object-use02. The initial drafted LYC330
message differs from the public contract; correct after the active build settles.

### Local destruction consumer and effect-dispatch correction

Object-use02 built successfully (7837), then its unchanged twenty-case public
subset passed 7/20. Some failures were exact diagnostics; four unsafe programs
were accepted because the outer effect scan skipped hookless intrinsic calls.
The producer knew how to export destruction but was reached only for bound
functions. Dispatching ObjectOperation.Destroy before that binding guard fixes
the actual summary gap without inventing a hook symbol.

Object-use03 build7846 passed; subset7857 passed19/20, including direct/aliased/
conditional/transitive destruction, later-argument and field-RHS hazards, fresh
reassignment, nonrevival, field storage and separate-class controls. Remaining
failure was exact arity wording: public LYC303 is 'Destruction expects no
arguments.' Dead-handle wording is LYC330 'Object reference may have been
invalidated.' and explicit counted destruction is LYC331 'Counted value objects
cannot be explicitly destroyed.' Earlier disposable admission probes used my
own wording and therefore did not establish public diagnostic conformance.

Object-use04 run7859 is pending: corrected wording, O0 build, same20 public
cases then allocation26/semantic82chapter8/arrays112. No input edits while it
runs. This is local death checking using direct and propagated class effects;
ordered destruction-before-formal-use requirements, constructor-exit safety,
finalizer self-destruction, counted cleanup and class emission remain unfinished.
The failed subsets stopped before regressions; do not count those as performed.

Bill clarified that insights may be integrated into the book at chapter end.
Continue capturing implementation evidence here, then reconcile chapter prose
and figures during the completion audit BEFORE the chapter commit. Chapter8's
permanent-type ownership and obsolete graph teaching are identified debt; Chapter9
has not begun. A guarded teaching draft refused before all writes, so no partial
book/figure rewrite was saved. Rework its anchors from actual chapter headings,
not its unapplied assumptions. Notes alone do not discharge final teaching work.

### Local destruction consumer verified

Campaign object-use04 (job 7859) completed successfully: O0 build, unchanged destruction20 and allocation26 checking subsets, Chapter-8-selected semantics82, and arrays112. All saved stage statuses are zero and stderr files empty. This verifies local object-death history, hookless destruction export and retained behavior; ordered destruction requirements, constructor-exit/finalizer safety, counted cleanup, class emission and full Chapter8 verification remain incomplete. Teaching and figures will absorb demonstrated lessons during the chapter-end audit before the completion commit, as Bill clarified.

## Ordered destruction requirements verified (O0)

The existing class-focused walk now carries an invocation-local destruction cause.
Allocation and destruction passes export/import independent requirement flags;
allocation overlaps field descriptors at depth zero, destruction all field depths.
No new object-use summary or graph: ordinary handles are checked locally by class;
borrowed storage needs caller substitution. Cleanup runs between focused passes.

ordered-destroy01 compiled, but review found borrow_use exporting allocation
unconditionally. Corrected before behavioral verification. ordered-destroy02 job7915
passed build, destruction20, allocation26, semantics82 and arrays112. Verification7924
confirmed five zero statuses/empty stderr; six disposable direct/forwarded ordering
cases passed, distinguishing destruction-before-use from use-before-destruction and
allocation-before-use followed by destruction. No O2/full-Ch8/runtime claim.
Guard refusals preserved source; wrong remembered interfaces/comments caused them.

Next slice checks all finalizers' converged class effects before local diagnostics,
using existing role/effect links and completed-reference LYC334 text. Counted cleanup,
constructor-exit safety and class emission remain unfinished.

### Ordinary finalizer effects verified; constructor-exit check underway

`finalizer-effects02` compiled successfully. Its initial test wrapper selected three
nonexistent fixture names and stopped before testing. Corrected wrapper under
`finalizer-effects02/tests-r2` passed the unchanged `final-destroys-self`,
`final-helper-destroys-class`, and `final-cross-class-cycle` cases, destruction20,
ordering6, allocation26, semantics82 (chapter8), and arrays112. All six test statuses
are zero and stderr empty. This validates converged ordinary finalizer rejection,
not counted cleanup or hook runtime execution. Validation precedes every final local
walk, using the existing finalizer role and class effects; no new solver state.

Constructor completion must implicitly use its fresh receiver, on explicit return
and normal fallthrough. The next patch passes the owning function to the existing
walk, retains its receiver declaration locally, and checks that history at common
completion before scratch cleanup. No new model fields. `constructor-exit01` is
currently building; no result yet. Guard attempts refused before writes because of
wrong remembered caller names and a nonexistent optional comment anchor. The actual
caller is `borrow_walk(analysis, file, const ref body, ...)`; the acquisition was not
the problem. Those failures are preserved, not language limitations.

### Constructor exit validity verified (O0)

The structured walk now treats successful constructor exits as uses of the fresh
receiver: explicit Return completion and continuing root completion consult the
existing receiver declaration's object-invalid history before scratch cleanup.
No new persistent state or relationship was added. Summary passes skip this local
diagnostic. The completed C# reference's implicit receiver-use rule guided this.

Build `constructor-exit01` passed. Its first test wrapper failed before execution
because two invented fixture names selected no cases. Preserved that setup failure;
corrected only the copied wrapper under `tests-r2`, without rebuilding unchanged
compiler bytes. Actual public cases `destroy-constructor-self` and
`destroy-constructor-return` both pass. The runner labels these `finalizers`, but
they are constructor cases. Its destruction20, ordering6, allocation26, semantics82
(Chapter8 selector), and arrays112 stages also pass; all six statuses zero and
stderr empty. Separate finalizer trio passes in `finalizer-regression-r2` with zero
status/empty stderr; preceding missing-wrapper-path setup failure is retained.

This is bounded checker evidence, not class runtime, counted cleanup, O2 compiler,
full Chapter8 verification, or chapter completion. Constructor-local storage escape
remains a distinct obligation to inspect next.

Clarification for the next slice: the named constructor-local fixture concerns
stale field backing after replacement, not a separately established local-storage
escape contract. The concrete remaining constructor obligation in Chapter8 is
checking the implicit receiver use AFTER local counted cleanup. Current exit
checks establish explicit destruction behavior only; cleanup is not implemented.
Completed reference Check.cs435–575 and630–755 tracks possible holder occupancy:
full release clears it, partial shrink can release leaves while retaining it,
branches union it, and known empty construction/transfer can clear it. Its numbered
events/holder tables will not be ported. Next design uses existing holder nodes and
structured branch/loop scratch, with release effects through the existing queue.

### Counted occupancy frame foundation

Added an independent `lifetime_occupied` temporary holder fact to syntax nodes,
with incoming/arm/header/normal/break occupancy in the existing value frames.
Branch joins union continuing paths; loop occupancy growth requests iteration;
abort restores incoming state and unconditional cleanup clears occupancy. No
holder registry, separate flow graph, occupancy producers, or release consumer
has been introduced by this increment.

O0 occupancy-state01 build and existing constructors2, finalizers3, destruction20,
ordered-destruction6, allocation26, semantic82 (Chapter8), and arrays112 all
completed with status zero and empty stderr (receipt verification8012).
The fresh copied-driver occupancy-state-probe01 is still running as job8000;
no probe success is claimed yet. Its assertions cover independent state, branch
joins, occupancy-only loop growth, abort, cleanup and reuse. Source inputs are
frozen until it finishes.

Guard failures7989/7991 occurred before all production writes: the first draft
assumed a compact frame initializer and the second expected16 rather than17
occupancy references. Reviewed the ignored preview before applying the change.
Build7993 succeeded. No public grader change, bootstrap change, or chapter
completion claim.

Next integration must distinguish whole-holder replacement from nested writes:
root/depth resolution already follows fixed borrowed initializers. A depth-zero
store replaces occupancy; a nested store cannot prove all sibling elements empty.
Release effects and scope cleanup remain unimplemented. Constructor implicit
self-use must ultimately follow local cleanup, not merely explicit operations.

Occupancy-state-probe01 job8000 subsequently completed successfully: build/check
statuses zero, stderr empty, diagnostic stdout empty. The occupancy-only loop
and branch/cleanup assertions passed against the fresh current-source compiler
copy. This establishes the scratch transitions, not counted-release safety.
No live build remains at this milestone.

### Occupancy producers and class-array admission (in progress)

Added private counted-leaf recognition and value occupancy to the existing borrow
walk. Parameter declarations start possibly occupied according to their canonical
leaf type. Completed array literals union child occupancy (including recursively
empty nested literals); names/aliases read actual holder state through existing
provenance. Initializers seed declaration state; depth-zero assignment replaces it,
while indexed stores only add possibility so emptying one slot cannot clear siblings.
Fields/calls/conditional results remain conservative at this stage. No release
producer, scope cleanup, transfer clearing, or array-method occupancy update yet.

O0 occupancy-values03 built successfully; constructors2/finalizers3/destruction20/
ordering6/allocation26/semantic82 chapter8/arrays112 all passed with eight saved
statuses zero and all stderr empty. Failed values01 used nonexistent `counted`
(actual `counted_class`); values02 attempted explicit borrow of postfix initializer!
(actual supported pattern binds a typed local first). Earlier guarded patches refused
before production writes. These were implementation mistakes, not model defects.

Fresh copied-driver occupancy-values-probe01 built but its check stopped at LYC306
because the checker still excluded class handles from array element types. Assertions
were not reached. Extended the two existing annotation/literal whitelists to admit
canonical Class elements; no conversion, runtime, or emission support is implied.
Production values04 campaign job8061 and diagnostic r2 job8062 are running with
fixed inputs. Original diagnostic setup failure and build receipts remain preserved.
The diagnostic tests six real holders: empty/nested-empty, populated, whole replacement
to empty, alias replacement, and nested insertion. Results pending, not established.

Next release integration must discover possible cleanup in the structured walk,
import finalizer effects through the existing function/class dependency model, notify
release consumers when finalizer effects change, and perform cleanup before implicit
constructor receiver use. Do not introduce a second event graph or fake call binding.
The existing notification function currently follows explicit IdentifierBinding calls
only; implicit cleanup notification is not yet implemented. No measured speed claim.

Occupancy producer milestone completed: values04 job8061 and fresh diagnostic r2
job8062 both terminated zero. Explicit receipt check8071 confirmed all ten statuses
zero and all stderr empty; diagnostic check stdout empty. Production O0 passed
constructor2/finalizer3/destruction20/ordering6/allocation26/semantic82/arrays112.
The six-holder diagnostic proves nested empty literals, occupied literals, whole
replacement to empty, alias replacement of the original holder, and nested insertion.
The initial unsupported-class-array diagnostic remains preserved as check.status=1;
its assertions were not reached. Annotation/literal admission now accepts class
handles, with canonical exact-type identity unchanged. No O2 compiler, release,
counted runtime, full Chapter8, or performance claim. A misplaced traversal comment
was relocated after verification, without behavioral changes. No live jobs remain.

Lesson: a passing state-transition probe does not establish useful producers. The
real-source holder probe exposed the still-missing Chapter8 array-of-class admission
before it could test occupancy. With that admitted, the producer assertions now
exercise actual parsed declarations, aliases, and indexed stores rather than manually
setting their flags. Release integration remains the next step.

### Implicit release dependency notification

Extended `lifetime_schedule_callers` through the existing finalizer role and
`class_dependents` relationships. A changed finalizer queues functions whose
class effect has `destroys`; allocation-only dependents are not notified.
The existing pending membership suppresses duplicates. No synthetic call binding,
new dependency object, global rescan, or release producer was introduced.

O0 `release-dependencies01` build and constructor2/finalizer3/destruction20/
ordering6/allocation26/semantic82 Chapter8/arrays112 all completed with status0
and empty stderr, verified directly from eight receipt pairs. A guarded first
patch refused before source writes; its scheduler interface was guessed wrongly.
The actual implementation derives analysis in `lifetime_schedule(function)`.

Fresh copied-driver `release-dependencies-probe01` directly checks notification
of release consumers only, pending deduplication, unchanged-fact silence, and
requeue after removal. Initial injection guard refused before build. Test-only
builds failed for an unwrap on the global-scope participant and then treating
that participant as the scope; corrected access is
`analysis.global_scope.get_child()!`. The r3 diagnostic build/check is still
running as job8098; no assertion success is claimed here yet. Production build
job8086 completed. This increment establishes notification plumbing only, not
occupancy-aware cleanup or full Chapter8 conformance.

Dependency probe completed: r3 compiler build status0/empty stderr; its first
check stopped at LYC201 because adjacent same-line methods lacked a separator.
After a fixture-only newline correction, check-r4 passed status0 with empty
stdout/stderr using the same finished compiler. Assertions establish release-only
notification, duplicate suppression, known-fact silence, and requeue after removal.
No live jobs remain. This verifies the implicit-dependency mechanism, not release
discovery or cleanup effects.

### Lexical occupied-owner cleanup integration — build pending

Added a shared callee-effect applicator for calls and implicit finalizers, lexical
owner cleanup on continuing block exit and return/break/continue, and structured
release discovery on the existing pending-function queue. Discovery retains flow
and occupancy transitions but suppresses premature use diagnostics. Each queue
visit refreshes ordinary call effects before discovery; new facts use the existing
reverse notifications. This is unverified source pending build/tests, not Chapter 8
completion. Temporary, replacement, method and helper occupancy refinements remain.
Review identified a class-requirement mapping still using explicit-call substitution;
correct it after the active consumer finishes.

Receipt error: the first local-release build copied a runner with hard-coded
release-dependencies01 output paths, overwriting that earlier build's stdout/stderr
(and eventual status). Its separately saved regression receipts remain intact;
those overwritten build streams are no longer preserved prior-build evidence.
Archive the current streams under local-release01 after job8128 terminates and
use an explicit new receipt directory for the next build. Guard failures before
8127 wrote no production source; 8127 applied the three-file integration.

Local-release01 O0 build job8128 succeeded. Archived its actual build streams/status
under local-release01 after the accidental prior-path overwrite. Thirteen unchanged
lexical-cleanup/empty-holder cases ran:12/13 passed. The retained-alias fixture
returns `v.x`, not a method call (my first chat description was wrong). Its scalar
value was loaded before cleanup, but the new post-cleanup Return check incorrectly
reread that storage, producing326. Restricted the post-cleanup check to ordinary
object handles; scalar results need no surviving source slot. Also corrected the
class ordered-requirement branch of the shared applicator to use implicit-field
mapping rather than treating a cleanup site as a source call. Guard8140 refused
before writes;8142 applied corrections and started local-release02 O0 build+tests.
Current inputs frozen; no corrected behavioral result yet. No public grader edits.

### Lexical cleanup verified; full checker baseline

Local-release02 job8142 completed O0 build plus local13,constructor2,finalizer3,
objects20,ordering6,allocation26,semantic82 chapter8,arrays112. All nine saved
statuses zero and stderr empty verified8146. The scalar-return correction recovers
the retained-alias case while ordinary returned-object invalidation still rejects.
Cleanup now exports finalizer effects, uses existing reverse class notifications,
and runs before constructor receiver validity checks. Block fallthrough and
return/break/continue release occupied local owners; empty-holder cases pass.
No temporary/parameter/replacement/method occupancy completeness claim.

Unchanged full Chapter8 checker at same O0 bytes:123/154, status1, stderr empty.
Failure output saved local-release02/full-check.stdout. This is a bounded diagnostic
baseline, not full chapter completion or runtime evidence. No O2 compiler campaign,
class emission, full comparison audit, or chapter commit yet. No live build remains.

### Member contract correction — verification pending

The full checker baseline at `build/ch08/local-release02/full-check.*` was
123/154. In addition to unfinished cleanup/object-array behavior it exposed
unknown-field and constructor-as-method diagnostic mismatches, and accepted a
method call on partially initialized constructor self. `semantic_self_use`
intentionally exempts a direct Member receiver for individual field initialization;
method dispatch now separately calls `semantic_complete_constructor` before
arguments. Unknown-field and class-method errors name the resolved class/member
and use LYC329. No new state or public grader changes.

Several exact guards refused before production writes: remembered helper names,
local names, diagnostic text, and runner operation names were wrong. Literal full
`members.ly` and the method-resolution block resolved those mismatches; two identical
method diagnostics required anchoring the post-lookup one specifically. Only the
final guarded edit saved production. O0 build/regression job8168 is pending under
`build/ch08/member-contract01`; no new success claimed yet. Tests select the three
unchanged public cases then the established lexical-cleanup and retained checks.

Member-contract01 O0 build passed, but selected public cases passed only1/3:
partial-self-method now rejects correctly; the other two failed exact message
comparison. My initial assertion that the drafted wording matched fixtures was
wrong. Actual required text is `No field 'missing' exists on C.` and
`No instance method 'C' exists on C.`; this was not a location mismatch.
Only those two format strings changed for member-contract02. Job8180 is live;
source frozen. Fail-fast member-contract01 did not run later regressions.

Read-only next-slice investigation identified seven `object-array-*` public cases.
Current borrow_object_class and declaration checks recognize direct Class only,
not arrays containing ordinary handles; whole-holder replacement must remain a
valid reset without reading old contents. No object-array implementation change
has been made. Copy must not revive dead object referents. Other counted cleanup
and runtime work remain unfinished.

### Member contract verified; ordinary object-array history in progress

`member-contract02` completed with O0 build and all ten saved statuses zero,
all stderr empty: members3, local13, constructor2, finalizer3, objects20,
ordering6, allocation26, semantics82 (Chapter8), arrays112. The partial-self
method check reuses constructor completeness before evaluating arguments.
The two LYC329 messages now match the literal public fixtures; the earlier
1/3 result was a wording mismatch, not a location problem.

The next bounded change follows canonical array element links in
`borrow_object_class`, and extends declaration reads, whole-name replacement
bypass, and destination reset to class-containing arrays. Copying handles does
not copy or revive their referents. No extra history field or registry was added.
Build8197 is live; no object-array result yet. First source guard refused before
writes. The prepared wrapper mistakenly used `module.CASES` instead of `m.CASES`;
its corrected copy and separate `tests-r2` runner are ready, but not run. Preserve
the active campaign's setup failure and run corrected tests after termination.

### Ordinary handles in arrays verified

O0 build8197 and its retained campaign completed successfully; all ten statuses
zero and stderr empty. Corrected diagnostic wrapper8203 passed all seven unchanged
`object-array-*` public cases, with separate zero status/empty stderr. This covers
stale elements/copies, helper destruction, valid whole replacement, and nonrevival
on slot reuse, alongside explicit/inferred array typing.

Correction to the preceding pending note: the malformed wrapper was never invoked.
Its insertion into `test.sh` silently missed the actual stage name (`member`, not
`members3`), so the active campaign ran retained regressions only. The seven cases
were subsequently run explicitly using `check-r2.py`; no setup failure is claimed
for the unexecuted original wrapper. No public expectations changed.

The full checker baseline now passes130/154 (full/check.*, status1), up from123.
This is O0 checker evidence, not class runtime/O2/full-chapter completion. The stale
queue comment was corrected after testing: cleanup discovery adds effects as well
as requirements. No behavioral change followed the verified build.

### Owned parameter cleanup — in progress

The 130/154 checker baseline left owned parameter release unimplemented. Added a
shared possible-release helper and reverse parameter cleanup using existing
parameter-list syntax, without a holder registry. Local-owner cleanup calls the
same helper. Return and normal function fallthrough clean parameters after locals
and before ordinary-object/constructor exit validity checks. Arrays and explicit
references remain borrowed.

First O0 build `owned-parameters01` succeeded. Four selected public cases passed,
including `release-owned-parameter` and `counted-final-self-argument`; the borrowed
array diagnostic also passed. A test-only writable `ref self` control failed
LYC308 before its intended check; corrected it to `const ref self`. That fail-fast
run did not execute remaining regressions. Its original output is preserved.

Source comparison with completed C# Check.cs clarified receiver ownership: ordinary
counted method receivers own a by-value holder; constructor and finalizer self
borrow. The first draft incorrectly excluded every implicit receiver. Corrected
selection in `owned-parameters02` and added an ordinary-method receiver release
control. Campaign 8234 is running; no success for those final bytes claimed yet.
Earlier guarded edit refusals wrote no source. All cleanup effects still reuse
existing summaries, caller notifications, structured scratch, and unconditional
cleanup. Class runtime/emission and full Chapter 8 remain incomplete.

Owned-parameter completion: `owned-parameters02` campaign 8234 completed, all
12 saved stages zero with empty stderr (verified 8239): O0 build, seven parameter
checks (four unchanged public plus three diagnostics), object-array7, member3,
local13, constructor2, finalizer3, destruction20, ordering6, allocation26,
semantic82 chapter8, arrays112. Ordinary counted method receivers release; constructor
and finalizer receivers borrow. Explicit const-ref and borrowed-array controls pass.
Full unchanged checker now **133/154**, status1/empty stderr, versus130/154 before.
It additionally fixes `release-temporary-method-receiver`; remaining21 failures are
saved under `build/ch08/owned-parameters02/full`. No O2 compiler/class runtime/full
Chapter8 completion claim. Shared release helper and reverse syntax parameter walk
reviewed; no new graph, holder collection, or bootstrap change.

Next: validate ordinary-object value-block tails after local cleanup and before
reset/branch join. Scalar storage already evaluated is not reread. Temporary,
replacement, and method/helper occupancy releases remain unfinished.

### Conditional-tail validity correction in progress

The owned-parameter milestone remains the latest verified regression boundary.
Added a post-local-cleanup check for ordinary-object-containing value-block tails,
using the existing object history and use diagnostic, not new scratch state.
Loaded scalar tails and counted handles are excluded, matching the return rule.
`conditional-tail01` built successfully but its wrapper used the nonexistent
`review-tail-valid` name and ran no cases. Corrected separate `01-r2` selected
`review-tail-safe` plus the three refusal cases: only the safe case passed.
`conditional-tail02` also built and passed only 1/4; its generic unwrap still
inspected an ExpressionStatement rather than the checked expression child.
Literal inspection of semantic_block established the required child access.
`conditional-tail03` now follows ExpressionStatement.children.first before
semantic_unwrap. Build/campaign job8274 is running; no corrected behavior or
retained regression result is claimed yet. Inputs remain frozen. Previous
fail-fast campaigns did not run their later regression stages.

## Conditional tail correction verified; discarded-result increment

Campaign conditional-tail03 (job8274) completed: build and all twelve test stages exit0, every stderr empty. The three unsafe tails and valid control pass4/4; retained parameters7, objectarrays7, member3, local13, constructors2, finalizers3, objects20, ordering6, allocation26, semantics82, arrays112 pass. Actual tail is ExpressionStatement.children.first, then semantic_unwrap; earlier checks inspected the wrong wrapper. No full Chapter8/O2/runtime claim.

Next unverified increment releases occupied counted results at non-tail expression-statement completion through the existing shared release helper. Value-block tails transfer; explicit acquisitions and borrowed arrays do not own discarded storage. No new state or registry. Separate discarded-result01 receipts preserve all preceding results.

### Discarded-result cleanup verified (bounded O0 checkpoint)

Job8289 built successfully. Its first selection passed3/4: counted conditional transfer, conditional discard, and discarded scalar temporary passed; nested counted-array temporary remained accepted. I had selected a fixture outside this increment's expression-statement boundary. Preserve that failure rather than treating it as a complete temporary-cleanup implementation.

Corrected separate runner discarded-result01-r2 (job8294) passed all thirteen test stages: discarded3, tails4, parameters7, objectarrays7, member3, local13, constructors2, finalizers3, objects20, ordering6, allocation26, semantics82, arrays112. Job8295 verified all saved statuses0 and empty stderr. No rebuild after test-only selection correction. Full checker on the same bytes is138/154 (expected status1, empty stderr), improving from133/154. Remaining sixteen failures concern replacement, nested/condition temporaries, array shrink/replacement and helper occupancy. No O2 compiler, class runtime, full chapter, or measured performance claim.

The implementation releases an occupied counted result at non-tail ExpressionStatement completion via the existing shared release operation. Value-block tails transfer; explicit acquisitions and borrowed arrays own no discarded storage. Occupancy is cleared before release. No extra holder registry, node fields, graph or solver was introduced. Releasing a statement result does not release every temporary used to compute that result: those remaining boundaries must be implemented explicitly.

### Replacement release milestone

`replacement01` campaign (job 8303) completed: O0 build, replacement2,
discarded3, tails4, parameters7, object_arrays7, member3, local13,
constructors2, finalizers3, objects20, ordering6, allocation26, semantics82,
and arrays112 all status zero; all saved stderr empty (verified 8312).
Full unchanged checker on those bytes: 140/154, expected status one; remaining
work is not covered by this subset. No O2/compiler class-runtime claim.

Assignment now uses the existing storage-root resolver and prior possible
occupancy to apply a counted release after RHS evaluation. Whole-holder release
clears its occupancy first; indexed replacement cannot clear other array slots.
The existing completion path then records replacement occupancy. No new state
or holder registry was added.

Review limit: completed C# reference records selected target/RHS use before
old-holder release. Our existing target validation follows the inserted release;
review the possible stricter destination-invalidation behavior before claiming
full ordering equivalence. The two replacement fixtures establish exported release
effects, not every selected-target/RHS edge case. Nested receiver temporaries are
still separate unfinished work. Source inputs remained frozen throughout 8303.

### Array-method occupancy increment (in progress)

After replacement01, inspected completed-reference temporary registration: computed
counted receivers differ from named holders, and array-result transfers remove the
source cleanup obligation. No temporary registry/ownership patch has been added.
A prerequisite independent transition is now implemented in borrow-walk completion:
push adds argument may-occupancy to the actual receiver storage root; resize/truncate
may release counted leaves when occupied; reserve does neither. Partial shrink does
not prove the remaining holder empty. Existing release/discovery/summary paths reused,
no new model fields. Helper-mediated occupancy remains unfinished.

Several guarded drafts refused before source writes/builds (8326, 8328); they used
mistaken helper names from descriptions. Exact source has inline occupancy updates,
borrow_counted_type/borrow_value_occupied, and borrow_release_class takes function.
Final inline patch saved by 8332. LIVE campaign8332 array-occupancy01 builds O0, then
three unchanged public cases (shrink, empty-then-push, empty-control), replacement2
and prior retained subsets. No behavioral result established yet; inputs frozen.

### Array-method occupancy verified; helper propagation in progress

- `build/ch08/array-occupancy01` completed all 16 stages with status zero and empty stderr (job 8332). Its unchanged public occupancy cases cover shrink, initially empty then push, and empty control; prior replacement/tail/parameter/destruction/allocation/semantic/array subsets also pass. This is O0 checker evidence, not class runtime or chapter completion.
- Helper mutation must update occupancy during structured release discovery as well as local checking. New common-completion code enumerates the callee's existing storage effects, filters counted-containing roots, maps formal/field roots through `lifetime_call_root`, and marks the actual holder possibly occupied. No new summary family or ownership registry.
- Draft 8347 refused before any write because the statement anchor omitted `&& continues`; the initial chat diagnosis of nonunique text was wrong. Exact source read corrected the anchor. Build/test campaign 8349 (`build/ch08/helper-occupancy01`) is running; no result claimed yet. It adds the unchanged empty-then-helper public case to the prior three occupancy controls.
- Temporary ownership/transfer and cleanup boundaries remain unfinished. Occupancy alone does not identify an owning temporary. Keep named receivers, borrowed arrays, transferred results, and computed owning results distinct.

### Helper occupancy verified

- Job 8349 built successfully (build status zero, empty stderr) but its original test wrapper asserted three selected cases after adding a fourth. No behavioral test ran in that original stage; its failure receipt is preserved. A corrected wrapper was prepared separately while the build ran, and only executed after the build terminated.
- Job 8353 ran `build/ch08/helper-occupancy01-corrected/test.sh` against the finished compiler: all 15 stages zero, all stderr empty, verified 8354. Occupancy4 includes the unchanged helper-mutation case; retained replacement, discarded results, tails, parameters, object arrays, members, local cleanup, constructor, finalizer, destruction, ordering, allocation, semantics82 and arrays112 all pass.
- Full unchanged checker on these bytes is 143/154 (expected status one, empty stderr). Remaining eleven: counted-assignment-receiver-cleanup; counted-else-if-cleanup; counted-short-and-cleanup; counted-short-or-cleanup; release-temporary-field-receiver; release-condition-false-exit; release-condition-back-edge; release-condition-continue; counted-array-temporary-effect; counted-array-length-temporary; counted-array-capacity-temporary.
- Lesson: may-occupancy updates from helper mutation must participate in release discovery before final local diagnostics. Existing durable storage effects suffice; no new summary family. Temporary ownership remains distinct and unimplemented for these boundaries. No O2 compiler/class runtime/full chapter claim. No live jobs at this milestone.

### Temporary-owner statement boundary (in progress)

After helper occupancy reached 143/154, added a syntax-resident
`lifetime_temporary` obligation distinct from possible counted contents. Existing
plain branch/loop frames save, restore and join it, including obligation-only loop
growth; touched cleanup clears it. No holder registry or new effect family.
The first consumer registers computed counted field receivers (not named locals)
and fresh array observer arguments. Statement completion traverses existing syntax
in reverse child order, clears each pending obligation before applying the existing
class release/finalizer operation. Short-circuit and loop-condition boundaries and
general ownership transfer are not claimed by this increment.

The first guarded transformation refused before writes because there are two
occupancy-growth blocks, not one. Corrected transformation mirrored both complete
blocks. Current O0 build job8372 is live in `build/ch08/temporary01`; production
inputs remain fixed. Prepared four unchanged public cases plus retained campaign;
no runtime/checker result yet. Guide refreshed completely1–802 before editing.

Temporary01 build8372 passed O0. Four unchanged public cases ran in8379:
3/4 passed; the computed field-receiver case rejected with326 instead of expected330.
Binding cleanup preceded its existing initializer use and thereby reread scalar
field storage after release. Moved binding temporary cleanup after initializer
validation; ExpressionStatement/Assignment boundaries unchanged. Campaign8382
`temporary02` is live, building then rerunning4+retained cases. No new result yet.
Reverse-subtree cleanup uses no registry, but nested expression boundaries can
rescan syntax; this is source-cost debt to examine, not measured speed parity.

### Temporary statement cleanup verified (temporary02)

Campaign 8382 completed successfully. Verification 8390 checked all 17 saved
stage statuses zero and all stage stderr empty: O0 build, temporary4,
occupancy4, replacement2, discarded3, tails4, parameters7, object-arrays7,
member3, lexical13, constructor2, finalizer3, destruction20, ordering6,
allocation26, semantic82 (Chapter8), and arrays112.
The binding correction validates/captures the initializer before nested temporary
release; the earlier temporary01 result was 3/4 with an erroneous stale-storage
326 caused by rereading already-loaded scalar field storage after cleanup.

The unchanged full checker now passes 150/154 (expected status1, empty stderr).
Remaining failures: counted-else-if-cleanup, release-condition-false-exit,
release-condition-back-edge, release-condition-continue. Short-circuit fixtures
pass these bytes, but precise boundary ordering still warrants source review.
No O2 compiler, class runtime/emission, full Chapter8 completion, or measured
speed claim follows. Subtree scans remain a source-cost review item. No live
job remains after collection; next implement condition cleanup with existing
pending-temporary state and preserve result-before-cleanup ordering.

## Condition temporary cleanup — build pending

Following temporary02 (150/154 checker cases), condition cleanup now preserves
the reference ordering: false loop exits release condition temporaries, while
the true path retains them through the body and releases on backedge/transfer.
Existing branch frames save the cleaned false exit and restore the true path;
no new state or ownership objects. Nested else-if and logical RHS regions clean
before their branch merge. This corrects an initial proposal to release before
entering the loop body, which the completed reference does not do.

Several guarded drafts refused before writes because remembered anchors differed
from the actual source/runner. conditions01 then compiled far enough to reject a
redundant condition local; conditions02 reuses the existing node. Job8417 builds
and tests conditions02; no result established yet. Its wrapper includes two
nonexistent control names, so conditions02-r2 contains the corrected seven-case
wrapper and retained campaign, to run only after that build terminates. Preserve
the original setup receipt. No class runtime/O2/full chapter verification claim.

## Condition cleanup verified — complete O0 checker coverage

conditions02 build (job8417) succeeded with empty stderr. Its original wrapper
failed fixture selection before running cases; those receipts remain unchanged.
The corrected conditions02-r2 campaign (job8422) passed all 17 stages, all zero
with empty stderr: conditions7, temporary4, occupancy4, replacement2, discarded3,
tails4, parameters7, objectarrays7, member3, local13, constructors2, finalizers3,
objects20, ordering6, allocation26, semantics82 (Chapter8), arrays112.
Verification8423 also ran the unchanged full checker:154/154, status0, empty stderr.

The verified implementation uses existing branch snapshots to record cleanup on
the loop's false exit while retaining condition temporaries along the true body
path. Backedges and transfer unwinding release them afterward. Nested else-if
and logical RHS cleanup occur before branch merging. No new state or summaries
were added in this increment. The initial proposed pre-body release was corrected
by reading the completed C# reference; that ordering distinction is essential.

This is O0 checker coverage, not Chapter8 completion. Class emission/runtime, both
layouts and slot reuse/payload balance, O2/compiler retained campaigns, complete
source/reference efficiency/quality audit and teaching reconciliation remain.
Temporary subtree rescanning cost and replacement selection-order comparison
remain audit topics. No public grader changes, bootstrap changes, or runtime
conformance claims. No live jobs at this verified milestone.

### Class emission entry: layout policy foundation (not runtime completion)

Read current Chapter 8 and all four runtime/allocation/layout/ownership runners.
Extracted completed C# emitter at a4118528bd8cdab6110a203e711d9f56fd9051f7 into
ignored reference-complete/Compilation.cs (1810 lines); class runtime350–660
reviewed, not whole-emitter audit. That implementation uses integer handles for
both layouts; follow this chapter's stable AoS record-pointer / SoA index contract.
Required AoS64-slot chunks, SoA reserved zero/doubling, freed-slot reuse and bounded
payload balance are existing graders, not added performance gates. Existing source
ordinal preparation already visits class/field declarations; no naming registry.
Class-aware cleanup will extend the existing owner records; not yet implemented.

Added immutable ClassLayout compilation policy and emit-only CLI option scanning
alongside independent unsafe policy. Repeated/unknown/misplaced policies reject.
Class LYC401 guard remains until lowering integrated. Two guard failures before
writes corrected literal self/qualified constructor signatures. Build8442 live
at this note, receipts layout-policy01; CLI diagnostic prepared but not executed.
No class-output, runtime or O2 evidence from this foundation yet.

### Layout policy verified; class lowering remains pending

The layout-policy01 O0 build and its CLI, checker, semantic and array stages all
completed with status zero and empty stderr. The CLI diagnostic compiled and ran
scalar emitted C under five flag combinations (default/AoS/SoA and both unsafe flag
orders), and checked four malformed or misplaced option refusals. Public checker
154, Chapter-8 semantics82 and arrays112 passed without grader changes. Classes still
explicitly fail emission with LYC401: this is policy wiring, not class runtime proof.

Runtime integration inspection found that the current owner record stores only
array depth, the C formatter accepts only ScalarKind, and program emission assumes
all top-level declarations are functions. Class support needs actual permanent type
information for type-directed cleanup/array leaf retention, nominal formatting, and
method prototype/body traversal. Existing source-order declaration ordinals suffice
for names; no extra naming or holder registry is needed. Numeric kind formatting can
remain separate from nominal storage formatting. The completed C# runtime uses slot
indices even for AoS; this chapter instead requires stable AoS record pointers and
SoA indices, so responsibility-level comparison must not become mechanical copying.

### Type-aware emission storage foundation (in progress)

After the verified layout-policy milestone, six production paths now preserve
SemanticType identity at storage-formatting sites. `emission_storage_type` names
classes with the existing emission ordinal (`ly_cN`); numeric helper generation
retains the kind-only formatter. The program's class-emission refusal remains in
place pending actual generated typedefs, storage, and cleanup integration.
EmissionOwner now stores the permanent semantic type rather than array depth;
existing cleanup derives depth with emission_array_depth. This is not yet
class-aware retain/release implementation or runtime evidence.

Guarded drafts repeatedly refused incorrect comments, field layout, local names,
and occurrence counts before all production writes. Corrected guarded script
build/ch08/type-storage01/current.py saved six paths; O0 build job8477 is running.
Inputs remain frozen. Prepared test.sh will run unchanged arrays112, runtime80,
and checker154 only after terminal successful build. No tests yet on these bytes.
A subsequent read omitted the intended working directory and encountered root
later-chapter grader material; it changed no files and is not Edition2 evidence.
Explicit Edition2 reads restored the class-layout/64-record allocation contract.

### Type-aware storage foundation verified

O0 build `build/ch08/type-storage01` (job 8477) and campaign 8485 completed successfully. Receipt verification 8488 confirmed build, arrays112, runtime80, and checker154 statuses zero, all stderr empty, and whitespace check clean. EmissionOwner now retains the permanent SemanticType; existing array cleanup derives its depth through emission_array_depth. Storage formatting preserves nominal identity through ly_cN spelling. The class emission guard remains: no class typedef/storage/retain/release execution is established by this milestone.

Runtime integration inspection found an ordering issue to resolve before enabling class output: emission_while currently releases condition temporaries before the true-path body, whereas the completed checker/reference keeps them alive through that body and releases at false exit/backedge/transfer. The if/else-if temporary region also needs explicit comparison. Array-only tests do not establish finalizer timing. Extending cleanup dispatch is not sufficient without aligning cleanup boundaries. Existing two-pass function prototype/body emission can be reused for methods by extending source-order declaration traversal, without a separate function registry.

### Correcting the layout CLI contract

Fresh explicit Edition 2 chapter/grader inspection established that the actual contract is default AoS plus `--soa`, including combinations with `--unsafe`. The previous `--class-layout=aos|soa` policy slice and custom diagnostic used the wrong interface. Earlier chat incorrectly dismissed the `--soa` result as a root-grader-only interface; current tracked Edition 2 chapter and all runtime graders agree on `--soa`, with no local changes to those files. No public grader was modified. Custom diagnostics agreeing with a mistaken implementation are not contract verification.

Corrected src/main.ly to accept one emission-only `--soa` flag, retain default AoS, and reject the obsolete spelling. Initial guard8500 refused before any writes from invented driver identifiers; exact source read corrected same_bytes(policy, ...), ClassLayout.Soa, and the separate old branches. Actual patch8502 saved and started O0 build in `build/ch08/layout-contract01`; result pending. New diagnostic checks four emitted/executed scalar flag combinations and four refusals. Existing receipts remain preserved. Type-storage build/array/runtime/checker evidence above remains valid for its stated behavior, not class runtime.

Layout contract correction verified: O0 build8502 and campaign8506 terminal zero. Saved build/cli/checker/arrays statuses all zero and stderr empty. Four scalar emission/execution option combinations plus four refusals passed; checker154 and arrays112 passed unchanged. No live consumer remains for this slice. Class emission guard remains, and no class-runtime result is claimed.

## Class storage allocator increment (verification pending)

Added `emission_class_storage` in Common and new `emission/classes.ly`, directly
using class declaration children and existing symbol ordinals. No class/field
registry or second owner collection. The public class-emission guard remains.
AoS emits stable record pointers, 64-record chunks retained in a directory, and a
free-record chain. SoA emits u32 handles (the CURRENT chapter contract; earlier
checkpoint u64 was wrong), reserves slot zero, doubles parallel metadata/field
columns, and has a free-index chain. Reused slots reset fields before publication.
Allocation/size checks use existing mandatory runtime helpers, not safe-only guards.
The generic array reserve growth is 1.5x, so SoA column growth explicitly doubles.

First production build class-storage01 failed because I passed output to the
formatter, whose actual interface returns bytes. Corrected both sites to append
that result. Production class-storage02 build job8517 and fresh copied real-driver
class-storage-probe01 build8519 are running against separate frozen inputs. The
probe emits real runtime/storage from parsed/checked source, bypassing only the
unimplemented function emitter in its COPY. Prepared C checks exercise 200 live
allocations, field preservation across growth, and manual free-slot reinsertion
at C O0/O2 for both layouts. Manual reinsertion is NOT implemented destruction
or finalizer evidence. No runtime result established yet. No grader changes.

class-storage02 build8517 and regression8524 finished zero: checker154 and
arrays112 passed, all production stderr empty. Isolated probe build8519 also
passed, but check8526 failed compiling generated C: my emitter used nonexistent
`ly_allocate` / `ly_size`. NO allocator execution succeeded. The actual runtime
helper is `ly_array_new(count, stride, site)`, which validates size and allocation.
Corrected emitted chunks/columns to use its `.data`; subsequent memset/memcpy sizes
are bounded by the successfully checked new allocation. Expanded metadata C layout.
No new runtime allocator/helper. Old failed receipts retained in probe01.
Fresh production class-storage03 build8528 and isolated probe02 build8529 live;
inputs fixed, collect before tests. Probe02 preserves the same real-source test
and manual free-list reinsertion limitation. Public class guard remains intact.

Corrected-helper builds8528/8529 completed zero. Probe02 check8535 passed AoS/SoA
at C O0/O2: 200 live allocations, field preservation, manual slot reinsertion and
zeroed reused fields. This establishes mechanics only, not destruction. Source
review of allocation.py65–107 found an additional actual contract mismatch:
SoA must begin at capacity2 (draft16), and AoS chunk directory must double from1
(draft reused generic array reserve starting8/1.5x). Public grader expects nine
allocations for257 live AoS objects and18 for SoA with ONE field plus metadata.
My earlier chapter reading did not capture these exact bounds before coding.
The independent diagnostic previously would not detect that wrong growth policy.

Applied explicit directory doubling and SoA initial2. New probe03 checks257 objects,
five chunks/nine allocations AoS, capacity512/27 allocations SoA (TWO field buffers
plus metadata), preservation/reuse/reset at C O0/O2. Its allocation interception
wraps actual malloc; no public grader amendment. Production class-storage04
build8536 and isolated probe03 build8537 LIVE; collect both before testing or
editing. Run class-storage04/test.sh and probe03/check.py after successful builds,
verify individual statuses/stderr. Production03 regressions deliberately not rerun
before this known correction; earlier production02 checker154/arrays112 passed.
No class language execution, destruction/finalization, counted-array cleanup, O2
compiler, or chapter completion claim. Public class guard still LYC401.

### Corrected class storage growth verified

Production class-storage04 build8536 and independent class-storage-probe03 build8537 completed with exit0. Production test8543 passed checker154 and arrays112. Probe8544 passed both AoS/SoA at generated-C O0/O2, including 257 allocations, preserved fields, manual free-slot reuse/reset and exact allocation counts (AoS9; two-field SoA27, capacity512). Verification8545 found all14 saved statuses zero and every stderr empty.

This verifies the corrected initial/doubling policies, not destructor execution: probe free-list reinsertion is manual and public class emission remains LYC401-guarded. Class lowering, finalization/counting, typed array cleanup, cleanup timing, full O0/O2 runtime campaigns and chapter audit/teaching/commit remain incomplete. No live jobs remain from this increment. Lesson: successful growth mechanics alone did not establish the grader's allocation-count contract; the strengthened assertions now cover that distinction.

### Field-read emission foundation (not public class lowering)

Added Common `emission_field_place`: checked field ordinal plus already evaluated
receiver selects AoS `tN->fK` or SoA `ly_fK[tN]`. Scalar Member reads use the existing
one-child postorder traversal; array Member reads return a pointer to the actual
field descriptor. No class registry, result map, or new runtime owner state.
`field-reads01` failed from my incorrect `AoS` enum spelling; fixed actual `Aos`.
Review also corrected the array branch to emit its full pointer declaration.
`field-reads02` O0 build/checker154/arrays112 all passed with empty stderr.
Independent real-checker copied-driver `field-probe01` initially failed my four-
argument call to the three-argument expression API; build-r2 succeeded. Its generated
accessors passed AoS/SoA at C O0/O2: scalar field preservation through growth and
array descriptor-address identity, alongside existing exact allocator count/reuse
assertions. Probe manually reinserts free slots; it does not prove destruction.
Public class emission remains guarded by LYC401.

Added explicit Member acquisition after that probe snapshot: evaluate receiver once
before declaring captured pointer, then take address via shared field formatter.
`field-reads03` build job8600 is pending at this record; no reference-path runtime
claim. Inputs fixed while it runs. Completed-reference emitter sections505–595,
680–795,1485–1545 reviewed for field/release/call order. Its aggregate argument
consumption is not adopted: current arrays borrow. Clear holders before finalizers;
reacquire SoA storage after finalizer calls. Complete runtime integration/audit remain.

### Field-reference capture and condition cleanup continuation

- `field-reads03` production O0 build (job8600) completed successfully; checker154
  and arrays112 (8622) passed. All three saved statuses are zero and stderr empty.
  This compiles explicit Member acquisition but does not itself execute that path.
- Independent `field-reference-probe01` builds current sources with a copied
  driver that emits checked `ref self.x` / `ref self.values` expressions through
  `emission_acquired_address`. Its pointer-write/address-identity assertions are
  pending job8621. Public class emission remains refused with LYC401.
- Probe preparation failures8617/8619 were wrong textual anchors (`pub func`
  versus `func`, then a guessed C assertion). The second left copied Lyric
  instrumentation but launched no build; corrected remaining files before8621.
  The old field-probe preparation script also retains its originally wrong
  expression signature despite the later corrected copied source: do not replay it.
- Reviewed actual loop emission: condition temporaries were released before the
  body, contrary to Chapter8's observable-finalizer lifetime. Changed only the
  existing While branch: false-exit cleanup inside the condition branch; true-path
  owners survive body emission, then back-edge cleanup and bookkeeping truncation.
  Existing transfer cleanup boundaries include these owners. No new cleanup list.
  `condition-cleanup01` O0 build job8631 is pending; prepared test.sh runs checker,
  arrays, control, runtime and unsafe7 only after successful build.
- Next integration still needs constructor fresh-self allocation after explicit
  arguments, method receiver traversal before arguments, shared source-order method
  signatures/bodies, class-aware destruction/counting and typed array cleanup.
  The existing ordered parameter relationship includes self; no copied signature
  is needed. Neither this source correction nor internal field probes establish
  integrated class-language execution or finalizer timing at runtime.

- Field-reference probe8621 build completed0. First execution8635 stopped at
  probe-only `var` field syntax (LYC201); preserved input and aos.emit receipts
  in `field-reference-probe01/parse-failure`. Preservation command8637 guessed
  receipt names and refused before fixture edit. Corrected actual direct field
  syntax and receipt paths;8639 passed both layouts at C O0/O2. Verification8640
  checked all11 successful statuses0/empty stderr and actual emitted pointer
  returns (`&t0->f1` / `&ly_f1[t0]`), scalar writes and descriptor address identity.
  Probe's inherited summary understates these added assertions. No production
  compiler rebuild was needed for fixture correction. No destructor evidence.
- Condition-cleanup01 build8631 remains live at this checkpoint; prepared test
  runner has not run. No production input changes while this consumer runs.

### Loop condition cleanup verified; ordinary class integration in progress

The condition-cleanup01 O0 build (job8631) and campaign8647 completed successfully.
Build/checker154/arrays112/control250/runtime80/unsafe7 each saved status0 and empty
stderr. This verifies existing behavior after moving condition-owner cleanup to
false exit/backedge/transfer boundaries; class finalizer execution remains untested.

The next uncommitted slice splits nominal handle declarations from class storage,
so all class names are available before cross-class field definitions. Program
lowering now visits class methods through the existing signature/body passes;
method call traversal evaluates receivers before explicit arguments, and constructor
formatting allocates self after arguments and keeps that handle as the result of
a unit-returning constructor body. Ordinary field stores resolve storage after RHS
evaluation; explicit references retain their earlier address-capture semantics.
The public class-emission guard remains unchanged. No destruction/counting claim.

Several draft integration anchors were obsolete and refused before source saves.
The first shell masked a refused draft with a successful trailing diff check;
subsequent commands used fail-fast. The obsolete ordinary-integration01/edit.py
must not be replayed. Applied handles.py and current.py use inspected interfaces;
the later field-store edit is separate. Actual allocator name is ly_cN_new, not
ly_alloc_cN from an earlier checkpoint. Summaries are not source patch anchors.

Production ordinary-integration01 build8665 and independent ordinary-probe01
build8667 are running with fixed inputs. The copied probe removes only the public
guard and exercises real program emission, not a replacement C main. It covers
forward class fields, constructors/methods, scalar/array fields and a field store
whose RHS allocates enough objects to relocate SoA columns. Expected AoS/SoA C
O0/O2 checks have NOT run yet. Ordinary objects deliberately remain live at exit;
this will not prove reclamation, counted ownership, or complete class support.

## Ordinary class execution integration (in progress)

Production ordinary-integration01 build8665 and retained runner8674 completed
with six zero statuses/empty stderr: build, checker154, arrays112, control250,
runtime80, unsafe7. Public class emission remains guarded. Copied ordinary-probe01
removes only that guard; real constructors, methods, class parameters, scalar and
array field reads/stores pass generated C in AoS/SoA at O0/O2 (8693). Objects remain
live at process exit: this is not destruction/counting/reclamation evidence.

Probe failures preserved: nominal object fields are explicitly outside Chapter8;
my initial forward-field fixture correctly failed LYC306. Replaced it with a class
parameter. The RHS-allocation store then exposed a real checker/contract mismatch:
a direct field store was treated as an active captured address. Chapter8 permits
reacquiring field storage after RHS evaluation while preserving receiver liveness.
The correction skips active-address/old-storage checks for direct Member targets,
retains the post-RHS receiver check, and leaves indexed/explicit-ref protection.
Production build8689 and copied stronger probe8690 are still running; no corrected
checker claim yet. The earlier emitter probe uses constant RHS40 instead. An initial
constant37 substitution retained expected47 and failed the assertion; corrected
fixture passes, original evidence preserved. No public grader changes.

Class handles precede storage declarations; existing source-order signature/body
walk descends class methods. Constructor arguments evaluate before allocation,
constructor body returns unit, expression returns allocated handle. Method receiver
uses the existing temporary stack, evaluated once before arguments. Field stores
resolve address after RHS; explicit ref captures before later effects. No new
ownership graph or call registry. Destructor/counting/type-aware array cleanup
remain unfinished.

Correction verified: ordinary-integration02 build8689/test8699 completed all six
statuses0/empty stderr (checker154,arrays112,control250,runtime80,unsafe7).
Independent ordinary-probe02 build8690/test8700 passed11statuses0/empty stderr:
real constructor/method/field lowering including same-class allocation during
field-store RHS, AoS/SoA at C O0/O2. No public emission guard removal; no destructor,
counted ownership, class-array cleanup or full Chapter8 runtime claim. The earlier
forward-field comment was corrected: nominal fields are outside Chapter8, and
handle declarations support class-bearing signatures.

### Ordinary destruction integration — build in progress

Added a generated per-class destroy helper after callable prototypes and before
function bodies. It validates live state, marks finalization before the hook,
reacquires SoA field storage afterward, clears and drops owned array fields in
reverse declaration order, then returns the slot to the existing free list.
Intrinsic destruction dispatch bypasses ordinary function binding lookup, including
unsafe assertion detection. Public class emission remains guarded.

The initial guarded script refused an outdated unsafe condition before any writes.
After saving, destruction01 failed because the new traversal treated syntax_root
as a relationship rather than its actual direct counted field. destruction02
corrected that interface and is building. An independent fresh copied driver
(destruction-probe01) removes only the public guard; its checked fixture exercises
hookless destruction, hook array reads, same-class allocation during finalization,
and repeated reuse in both layouts. Neither build nor runtime result is yet claimed.
Source review found ascent still needs to skip hookless destroy Member metadata:
it has a checked operation tag but no function binding. A guarded correction is
prepared under destruction02/ascent-fix.py, not yet applied while builds consume
fixed inputs. Counted cleanup and class-array leaf cleanup remain unfinished.

Destruction02 built successfully and all five guarded-production regressions passed:
checker154, arrays112, control250, runtime80, unsafe7 (six saved statuses including
build zero; stderr empty). Initial copied probe exposed the reviewed hookless
metadata bug as located LYC401, preserved under hookless-failure. A hooked-only
fixture then passed AoS/SoA at C O0/O2: finalizer reads owned arrays, allocates its
own class during the hook (SoA relocation), and repeated destruction/reuse. A probe
edit initially omitted a newline between functions and failed parsing; that setup
failure is preserved separately. No counted/runtime-completion claim follows.

Applied the narrow metadata-ascent correction using the parent call's checked
Destroy tag. Destruction03 failed my multiline Boolean expression syntax; corrected
without changing design in destruction04. Production and fresh copied probe02
builds are running. Prepared unchanged 31 non-counted layout cases, full allocation
grader, and ordinary-only ownership policy; counted/default-object-growth checks
remain explicitly excluded and unverified. The production class refusal remains.

Destruction04 and copied probe02 both failed LYC330 at the saved ordinary binding:
the new counted parent-call navigation occurred after fetching IdentifierBinding.
The corrected order computes the operation tag first, then reacquires the binding
through the live member node immediately before use. No counted symbols, snapshots,
or new relationships were added. The general lesson is to reacquire ordinary
navigation after potentially destructive counted temporary cleanup, even when the
syntax traversal itself appears read-only. Production destruction05 and copied
probe02 build-r2 are running; failed build receipts remain separate. No corrected
hookless execution result is claimed yet.

### Ordinary destruction verified behind the public guard

Destruction05 production build and all five retained suites completed with zero
statuses/empty stderr: checker154, arrays112, control250, runtime80, unsafe7.
Copied destruction-probe02 build-r2 and campaign also completed successfully.
The custom real-program fixture now includes hookless destruction as well as hook
array reads, same-class growth during finalization and repeated reuse; AoS/SoA at
C O0/O2 pass. The unchanged non-counted layout subset passes 124/124 executions
(31 cases across layouts/optimizations). Full public allocation grader passes its
four free-slot and four growth-count comparisons. The ordinary-only policy from
the public ownership grader passes four payload-balance comparisons. Expectations
were unchanged; the public grader files were not edited. Counted policies and
object-array default-growth failure cases were explicitly not run in this slice.

Source review confirms live -> finalizing -> free ordering, final hook before
reverse owned-field cleanup, clear-before-drop descriptors, fresh SoA indexing
after hook calls, and hookless intrinsic dispatch/ascent without a function binding.
Class fields remain Chapter8's numeric/bool/array subset: no nominal-field feature
was added. No runtime registry or separate cleanup list was introduced. Pool chunks
and capacity are intentionally retained for reuse; payload balance is bounded
public evidence, not a universal leak proof. Public class emission still returns
LYC401. Counted owners/parameters, class-array leaf cleanup, full Chapter8 runtime
and O2 compiler campaigns, economic audit/teaching/commit remain unfinished.

### Counted helper foundation (verification pending)

Added generated per-counted-class retain/release helpers beside the verified
ordinary destroy helper, using existing metadata counts. Retain creates one
holder; release saves and clears the holder before decrement/finalization, and
zero-holder release is harmless. The final release calls the same finalizer,
field cleanup and free-list path. No additional owner list or runtime registry.
The class-emission guard remains; automatic counted lifetime is NOT integrated.

The initial exact-anchor draft refused before any write/build because the
shared destructor closing brace differed from the assumed branch-local ending.
Corrected source saved only `src/emission/classes.ly`. Production build8765
(counted-helpers01) and independent copied-driver build8771
(counted-helper-probe01) are running; inputs frozen. Production retained campaign
8775 and direct-helper C probe8776 wait on their respective successful build
status. No runtime result claimed. The copied driver removes only the existing
class guard. Probe fixture checks successfully with prior production compiler;
runner tests retain/non-final release/final release/cleared-holder repeat/reuse,
AoS/SoA C O0/O2. It deliberately does not claim automatic locals/params/returns,
constructor initialization or typed-array cleanup.

Next integration must reuse existing owner lists carrying permanent types.
Current scalar returns clean owners before returning a temporary; counted return
must preserve/transfer its result before cleanup. Constructor/finalizer self
borrow, while ordinary counted by-value parameters (including method receivers)
own. Arrays remain borrowed parameters. Typed counted array-leaf operations and
conditional temporary release regions remain unfinished.

### Counted helper mechanics verified

Production counted-helpers01 build8765 and campaign8775 completed successfully:
checker154, arrays112, control250, runtime80 and unsafe chapter7; all six saved
statuses zero and stderr empty (verified8780). Copied driver build8771 succeeded.
Initial helper probe8776 reached final output assertion but expected `finalfinal`
instead of the actual `final\nfinal\n`; this was a harness expectation error.
Original receipts and script preserved in expected-output-failure, with original
check.status1/check.stderr retained. Corrected probe8779 passes AoS/SoA at C O0/O2:
retain increments, first release preserves object, last release finalizes once,
holders are cleared before release, repeated cleared release is harmless, freed
slot is reused. All fresh successful probe statuses zero/stderr empty (8780).
No automatic counted-local/parameter/return ownership or typed class-array cleanup
is established by these direct helper tests. Public class refusal remains intact.
All four prior live jobs are terminal; no replacement build was needed for the
expectation correction. Generated-C helper mechanics and language-level ownership
remain separate verification claims.

### Counted temporary ownership integration — verification pending

New Common EmissionStorage tag identifies actual C owning slots (descriptor dN,
expression tN, binding vN) in the existing EmissionOwner records. Shared cleanup
emits the unchanged array drop for descriptors or counted release for scalar
holders. emission_counted_owner records an already-owned slot without retaining or
copying it and emits a value-only C diagnostic site beside it. No model-handle
registry or parallel owner list. Current production caller registers counted Call
results only, after their C declaration. Local/parameter registration and retained
or transferred return handling remain unfinished; public class guard unchanged.

Draft8790 refused before writes due wrong initializer anchor. Corrected8794 saved
three paths then build failed nonexistent append_unsigned (my API error); rewritten
using established interpolated output, array-drop spelling preserved. Production
build8796 uses counted-temporaries02; campaign8806 queued behind its build.status.
Full guide1–802 refreshed and retained before these edits.

Independent copied-driver counted-temporary-probe01 removes only public guard.
Preparation8801 refused runner output anchor;8803 checker rejected unsupported
explicit self annotation before build. Original fixture saved unsupported-receiver.ly;
narrowed fixture accepted, build8805 started. Tests discarded constructor and loaded
scalar field from fresh counted receiver; no parameter/local counted ownership claim.
Probe campaign8807 queued. Public subset8812 selects four UNCHANGED layout cases:
counted-assignment-receiver, counted-computed-field, counted-short-cleanup-order,
counted-else-if-cleanup-order; no invalid/default-growth cases in this subset.
All source inputs frozen; runtime results pending. No bootstrap changes.

### Counted temporary ownership verified

Production8796 and campaign8806 completed successfully; copied build8805 and
custom execution8807 completed successfully. Verified8817: production build plus
checker154/arrays112/control250/runtime80/unsafe7 all status0/empty stderr; copied
emission/compilation/execution for both layouts at C O0/O2 and custom finalizer
ordering all status0/empty stderr. Public subset8812 initially executed all16
selected cases successfully but then unexpectedly ran default-growth failures:
wrapper set nonexistent INVALID rather than actual FAILURES. Original failed
public.status1/streams and public-initial.py preserved. Corrected wrapper8816
passes16/16 unchanged selected executions; public-r2 streams/status verified8817.
Public graders unchanged. Default-growth behavior is still unfinished, not waived.

Actual generated cleanup references tN directly; registration adds no retain or
owning duplicate. Array descriptors still use dN and unchanged depth-based drop.
Fresh counted constructor discards, assignment receivers, loaded field receivers,
short-circuit and else-if temporary cleanup now have runtime evidence. This does
not establish counted local/parameter ownership, return transfer, class-containing
array cleanup or full class support. Public LYC401 guard remains. No live jobs from
this slice; next implement binding/parameter/return ownership using existing lists.

### Counted bindings and returns: integration in progress

The existing Binding owner tag now registers actual counted local `vN` storage.
Initialized locals retain the evaluated handle before statement temporaries release;
uninitialized locals start at zero. Named replacement first retains the RHS into
a plain C holder, then releases the destination, then stores the preserved handle.
Explicit aliases replace their pointed-to storage without gaining a local cleanup
obligation. Counted returns retain into a distinct outgoing holder before cleanup:
cleanup can zero the original `tN`, so returning that original slot is unsound.
This uniform retain/release approach deliberately does not optimize fresh-value
transfer yet; its balanced extra pair is an explicit review cost, not a speed claim.
Parameter ownership, conditional counted tails and typed class-array cleanup remain
unfinished. Public class emission still refuses before output.

The first all-before-write draft refused a mismatched return anchor; no production
write/build occurred. Corrected current source build8829 and independent copied
probe build8831 are running. Queued production regressions8833, custom binding/
return probe8834, and seven unchanged public layout cases8836 await fixed binaries.
The probe fixture passes checking. No new runtime success is claimed yet.

Counted local/return milestone completed: builds8829/8831 terminal0; production
campaign8833 checker154/arrays112/control250/runtime80/unsafe7 all0. Custom8834
passes both layouts at C O0/O2, and unchanged seven-case public subset8836 passes
28/28 executions including empty holder, self-assignment, replacement, aliases,
return and loop exits. Individual saved statuses and stderr verified: all0/empty.
The distinct outgoing holder survives cleanup that clears original temporaries;
retain-before-release preserves self-assignment. This does not verify parameters,
conditional result ownership or counted array elements. All work uncommitted.

### Counted parameter entry ownership (verification pending)

Function entry now retains/registers by-value counted parameters in the existing
local-owner list. Ordinary method self owns; constructor/finalizer self is excluded
using the same semantic predicate as lifetime checking. Parameters remain registered
across the body's lexical cleanup; explicit returns clean all owners, and continuing
fallthrough releases remaining parameters before clearing generation bookkeeping.
No caller-side argument registry or copied signatures. This adds a balanced retain/
release even for fresh arguments, a deliberate current efficiency cost to review.
First build8843 failed forbidden shadowing of the signature loop's `parameter` local;
renamed the new local `owned_symbol`. Original failed receipts preserved.
Current build8845 (counted-parameters02), independent probe build8846, queued production
regressions8847 and copied runtime campaign8848 are LIVE; inputs fixed. Custom fixture
checks semantically; no parameter runtime result yet. Public subset has13 unchanged
cases (locals, temporaries, returns, parameters/method receivers), not full chapter.

### Counted parameters verified; conditional holder integration

Production counted-parameters02 and copied counted-parameter-probe01 builds completed successfully. Production checker154/arrays112/control250/runtime80/unsafe7 all passed, with selected statuses zero and stderr empty. Custom parameter execution passed AoS/SoA at C O0/O2. The public wrapper initially failed before execution because two fixture names were invented; the actual `counted-method-holder` replaces those names. Corrected subset has 12 unchanged cases, 48/48 executions passing. Original setup failure remains in public.*, successful rerun in public-r2.*. Verification job8863 checked the nine selected statuses/streams. Constructor/finalizer self borrows; ordinary counted method self owns. No counted-array or full Chapter8 claim.

Next conditional ownership uses one zero-initialized result holder registered in the enclosing expression region. A continuing selected arm retains its result before branch-local cleanup. This preserves the result without a second registry and follows the verified return-preservation rule. Conditional changes are not yet tested.

Conditional01 patch first refused before source writes because its declaration anchor came from an incorrect remembered function shape; exact `emission_value_if` read corrected it. Current program.ly retains chosen counted block tails and zero-initializes/registers the enclosing conditional holder before branch emission. Production build8867 and copied probe8869 are live; queued production8870 and unchanged13-case public runtime8871 await those builds. No conditional runtime result yet.

Array integration investigation: completed C# emitter CountedArrays (reference-complete/Compilation.cs597–649) specializes copy/drop by class, directly retaining/releasing leaf handles; nested arrays recurse. Current runtime has generic byte-copy/free leaf behavior and resize zero initialization, so counted leaves and prohibited object default growth still need integration. Prefer type-directed generated helpers without a runtime class registry, preserving direct calls and actual AoS/SoA handle sizes. This is next work, not implemented behavior. Element initialization/replacement/push must be included with cleanup, not postponed after enabling array owners.

### Counted conditional holder verified
Production build8867 and copied build8869 completed successfully. Campaign8870
passed checker154, arrays112, control250, runtime80 and unsafe chapter7. Copied
campaign8871 passed all52 executions of13 unchanged counted cases including the
conditional-holder fixture, AoS/SoA at C O0/O2. Receipt inspection8881 found all8
saved statuses zero and all stderr empty. The outer result is initialized to zero
and registered before branch generation; the selected tail is retained before
branch cleanup. This verifies the conditional slice, not counted-array leaves,
full Chapter8/O2 compiler, or public class emission (guard remains). No live jobs
remain from this slice. Full current guide1–802 refreshed and retained beforehand.

### Typed class-array slice under verification
Four paths changed: Common emission declarations, arrays.ly, classes.ly, program.ly.
Canonical leaf dispatch selects per-class copy/drop/resize; counted leaves retain
on copy/literal/push and release on removal/cleanup, ordinary leaves stay nonowning.
Both reject default leaf growth with LYR011; nested growth creates empty arrays.
Drop detaches descriptor before finalizers; indexed replacement stages retained
incoming handle before old-slot release. Cleanup site uses class declaration.
Existing owner lists/store staging retained, public class-emission refusal retained.
Draft guards8889/8893/8895/8896 refused before production writes. Actual save8897
then build failed malformed multiline helper-call insertion;8899 failed invented
semantic_type local. Corrected exact call and symbol.semantic_type; live production
build8901 class-arrays03, copied build8905 class-arrays-probe01. Queued campaigns
8906 production five suites,8907 full unchanged layout grader (including default
growth failures). Inputs frozen. No class-array runtime success yet. Split the
long escaped helper text into readable source lines after consumers finish;
compile/runtime evidence remains pending. Previous conditional52+five suites
verified independently; no O2 compiler/fullChapter8 completion claim.

### Typed class arrays: integrated copied-driver verification

Production class-arrays03 build8901 and copied class-arrays-probe01 build8905
completed successfully. Campaign8906 passed checker154, arrays112, control250,
runtime80 and unsafe Chapter7. Copied campaign8907 passed the full unchanged layout
suite204/204, including both default-growth failures. Additional campaign8919 passed
basic runtime6/6, allocation8 comparisons, ownership12 payload-balance comparisons,
and unsafe Chapter8 100/100. Saved status files are zero and stderr files empty.
These are O0 compiler results with generated C tested at both optimization levels
and both layouts. The production class-emission refusal remains in place; this is
not public enablement, O2 compiler verification, leak freedom or chapter completion.

Class-leaf arrays now select generated copy/drop/resize helpers directly through
permanent canonical leaf types. Counted copies/literal slots/push retain; drops clear
descriptors before release; shrinking publishes reduced initialized length before
finalizers; indexed replacement retains incoming before releasing outgoing. Ordinary
class leaves remain nonowning. Neither class kind permits default-created leaf
handles; nested-array growth creates empty subarrays. No runtime leaf registry or
additional owner list was introduced.

Review found counted Index results still loaded raw handles. Although full layout
passed with statement-region container lifetimes, the chapter explicitly requires
an independently retained evaluated result. Added that retain and existing temporary
owner registration. Also expanded six dense helper-emission strings, verifying each
concatenated literal payload unchanged. Guards8921/8923 refused before writes due
incorrect source/API anchors; corrected8925 saved both paths and started the build.
The initial retain draft omitted its site argument; exact helper inspection corrected
it before any production write. Earlier claim that append_text omitted ref was wrong:
the string-matching difference was whitespace before the closing parenthesis.

Current follow-up inputs are frozen: production build8925 class-arrays04; copied
build8928 class-arrays-probe02 (only public refusal removed); queued campaigns8929
and8930. Their terminal results remain pending. The copied campaign includes full
layout, basic, allocation, ownership and unsafe8. Full Chapter8 audit/teaching,
public enablement, O2 compiler and retained completion campaign remain unfinished.

## Public integration and contract reconciliation in progress

Counted index-result followup completed: production class-arrays04 build and five
retained suites, and copied class-arrays-probe02 build plus layout/basic/allocation/
ownership/unsafe8 all status0 with empty stderr (jobs8925/8928/8929/8930 collected).
The index result now retains its own temporary holder; six dense helper strings
were expanded with concatenated generated payload checked unchanged. This is O0
compiler evidence, with generated programs at both layouts/C optimization levels.

The full layout runner initially reported204 rather than Chapter8's stated212.
Inspection found an inherited Chapter27 exception that omitted unsafe default-growth
cases. Restored both policies without changing expected outcomes; the corrected
unchanged compiler passed212/212, status0/empty stderr, saved separately under
build/ch08/default-growth-contract (job8957). Earlier204 evidence remains preserved.
A full runner pass establishes only the cases actually executed.

Reconciled nominal-type and lifetime-introduction teaching to permanent identity,
nonowning live symbol navigation, existing bindings, direct syntax scratch, durable
owned effects and TailLinked change-driven scheduling. Preserved detailed safety
examples and occupancy teaching. Updated relationship DOT/note and rendered SVG;
not visually inspected. Several obsolete prose anchors refused before any writes.
An old inherited book commit753f4b7 was initially misread as concurrent completion;
fresh HEAD/path/history inspection corrected this. It is not completion evidence
for this fresh compiler, and no concurrent change was established.

Public emission_program class refusal removed after copied-driver runtime passes;
nearby unsupported forward-field comment corrected. This is source enablement,
not yet rebuilt production verification. LIVE job8968 runs build/ch08/final01/run.sh:
O0/O2 build, all retained suites, checker154, basic/layout212/allocation/ownership/
unsafe8, comparison selfcheck and explicitPEG165. Inputs fixed until consumers end.
No bootstrap change/push/install/worker/reuse. Whole-chapter audit and scoped commit
remain pending, as does Chapter9's human IR-design discussion.

Replacement-order review: our indexed counted store releases old slot then writes
through the saved address, so post-release destination storage validation has a
concrete safety purpose. Do not weaken it just to copy reference CheckAssignment's
earlier validation order. Direct field assignment instead preserves receiver
identity and checks liveness; evaluate address-capture and value-capture separately.

### Whole-chapter audit: first-if-condition release defect

The public O0 final01 campaign passed all retained and Chapter8 suites. Source/reference review nevertheless found that emission_if released condition temporaries before the selected arm, whereas the completed C# Conditional leaves the first condition in the enclosing statement/value region and gives only nested else-if conditions their own region. Diagnostic `build/ch08/if-condition-review/input.ly` uses a counted condition with a printing finalizer. Job9007 compiled/executed both AoS/SoA at C O0/O2; every program exited0 but printed `final;arm;after;` instead of `arm;final;after;`. The assertion failure and results.json preserve this real ordering defect; existing 212-case layout success did not cover it.

Prepared fix.py is NOT applied while campaign8968 consumes current source. Planned correction leaves first-condition owners in the enclosing region, and cleans/truncates only nested else-if owners inside their generated C branch. Existing owner lists/transfer cleanup suffice; no new registry or cleanup stack. Full current guide1–802 reread and both halves retained before the pending edit. Final01 O2 runtime stages remain active at this note.

### Review02 complete; comparative design discussion pending

Production campaign9031 completed exit0. Exact named-receipt check verified24
statuses0 and24 empty stderr streams: both O0/O2 build+timing4+semantic82+
runtime80+control250+arrays112+checker154+basic6+layout212+allocation4/growth4+
ownership12+unsafe100. The first-condition finalizer-order defect is corrected
in production; original four failing outputs and final01 full retained evidence
remain preserved. No source edits after campaign admission; whitespace clean.
Whole walker tail review finished. Review document records direct-state versus
reference event-graph/copy-set tradeoff, repeated per-cause walks/touched scans,
and actual size gap. Raised comparative judgment with Bill before chapter
acceptance: recommend focused simplification discussion, not silently accepting
expansion or reverting to rejected containers. AllCh8 remains uncommitted;
no live jobs, no Chapter9 work, unrelated scratch preserved. Reminders paused
pending this decision; no benchmark/optimization campaign newly authorized.
