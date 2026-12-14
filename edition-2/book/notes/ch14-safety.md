# Chapter 14 safety audit — Edition 2

Status: local Chapter 14 audit completed at implementation commit
51c3dc00227e89bf1bf53a0c95887f7c0659c3aa. Human acceptance and self-hosting are separate and are
not claimed. This is paired, reference-assisted construction, not independent reconstruction or
a formal proof.

## Scope and inputs

Review the supported safe single-threaded subset against language specification sections 5 and
12. Correct compiler/runtime and trusted relationship algorithms are assumptions; neither
annotations nor debug checks prove arbitrary relationship algorithms correct. Unsafe execution,
foreign contracts, concurrency and leak freedom are outside this claim. Later specification
features are not silently admitted by this chapter.

Base HEAD: fbe3de537b6409cb91f82da075c50cd15872e220. The exact six-path compiler/teaching patch
is `build/ch14-ir/callbacks.SEHYST/source.diff`; input bytes and approved bootstrap bundle are
recorded in `frozen` and `inputs`. Chapter 22's separate formatting note is not part of this
patch. C# comparison endpoints: 14dd2fe..2f0df94, compiler/Emission/Compilation.cs and
compiler/Semantics/Check.cs. Current handwritten implementation comparison: fce43f4 through this
patch, five compiler files, 118 additions and 44 removals (not a complexity or parity proof).

## Enforcement map

### Initialization, persistent fields and typed storage

`src/semantics/flow.ly:9–84`, assignment_first/assignment_next/assignment_step, visits physical
constructor fields, including contributions, and intersects definite assignment only over
continuing branches. A cleanup-empty holder does not establish source initialization.
`src/semantics/declarations.ly:577–609`, semantic_layouts, checks persistent fields after
forward resolution: semantic_ordinary_handle recursively detects ordinary handles in aggregates,
while semantic_managed_handle recognizes the exact maintained field exception. Direct
class-handle arrays remain unsupported fields; tuple-nested counted arrays are not thereby
prohibited. `src/semantics/types.ly:202–274`, semantic_contents, traverses canonical component
types with maintained queue membership and drains that scratch relation on exit, including early
matches.

Evidence: retained Chapter 9 constructor/check cases, Chapter 13 object-field migration
refusals, and Chapter 14 safety_initialization (nine cases). Tests distinguish permitted
contributed value initialization from protected-link writes and partial receiver escape. They
are bounded cases, not enumeration of all constructor control flows.

### Ordinary object lifetime and storage stability

`src/ir/effects.ly:397–425`, ir_class_effect, invalidates ordinary captures at class
granularity. Class growth invalidates field storage at depth zero, while destruction invalidates
all dependent depths. Exact active teardown receiver identity is exempt from object death, not
from arbitrary stale field storage, and not by concrete class alone. `ir_object_inputs` at
439–485 checks consumers including Return after cleanup. Its value shortcut includes Nullable: a
present optional handle can still refer to a destroyed object.

`ir_storage_effects` at 633–706 checks operands before effects and establishes the result
afterward. `ir_walk_storage` at 716–815 follows execution regions, branches, transfers and loop
backedges rather than arena order. `ir_discover_storage` at 820–855 reschedules callers while
summaries change; `ir_check_storage` at 880–909 diagnoses after discovery. `ir_import_effects`
at 514–577 substitutes actual arguments for formal storage effects. Unknown overlap must not
become assumed disjointness.

Evidence: Chapter 9 lifetime tests, Chapter 10 borrowed_structs, Chapter 14 safety_calls (18
check-only controls/refusals). Private nullable-argument receipt `optional.3uNYr0` rejects the
stale ordering with LYC330 at 4:53, byte 211, in both checking modes; the opposite order passes.
`outgoing.CV9bAP` rejects late return cleanup at 9:12, byte 245. That finalizer destroys a
different instance: rejection demonstrates conservative class-wide analysis, not that this
particular return object died. Invalid examples were never executed.

### Ownership and generated destruction

`src/ir/lowering.ly`, ir_protect (259), ir_stage_copy (166) and ir_transfer_inputs (1220),
separate acquisition, aggregate copying and transfer. A borrowed counted operand must be secured
when evaluated, before later siblings; a later Move empties its owning holder. Ordinary
aggregate parameters borrow storage rather than acquire a second cleanup owner.

`ir_destruction` at 346–401 calls the final hook, detaches child endpoints from parents, runs
parent-side teardown, then releases physical owning fields in reverse order and reclaims.
Managed structural handles do not each own a count. `src/ir/validation.ly:89–167`,
ir_valid_destruction, matches the expected calls and field-specific releases, so an absent
release is detectable. ir_validate_program at 31–79 checks every body, including uncalled ones,
operation contracts and execution validity.

`src/ir/effects.ly:579–591` and 672–691 import destructor effects for membership release,
counted holders, records, arrays and shrink. The hook own-class check at 887–900 covers
transitive destruction before reporting secondary stale uses. The exact active receiver
exception must not protect a destroyed same-class child.

Evidence: retained Chapter 8/9 ownership interpreters and emitted-C tests; Chapter 13
participant IR, membership and relationships, debug identity; Chapter 14 aggregate runner (19
executions/two refusals in each mode). Chapter 13 damaged-IR receipt order.Qe9iAe rejected eight
misplaced/missing/duplicate membership charges and restored the serialized graph. These do not
prove arbitrary trusted link manipulation correct.

### Cleanup reentrancy and callback-free optimization

An accepted finalizer can reserve the very array whose removed elements are being released.
Reservation need not destroy its class, so the own-class prohibition does not reject this case.
A saved descriptor does not pin its allocation. `src/emission/classes.ly:217–285`,
emission_managed_arrays, transfers a removed suffix to checked private storage before any
callback; length is published before releasing those owners in reverse order. This is ownership
transfer, not a retained copy. Full disposal detaches the original allocation and needs no
scratch. No live descriptor is touched after callbacks begin.

`src/semantics/types.ly:231–251,285–287`, semantic_drop_calls_user, selects scratch only where
release can invoke a final hook, a selected relationship teardown fragment, or owning-field
destruction that reaches either. Ordinary handles terminate this traversal. Callback-free arrays
retain the in-place reverse-drop loop and free backing only for full disposal. The existing
canonical-type queue prevents cycles; no runtime object fields or duplicate effect graph are
added. Presence of a fragment is conservative: no attempt is made to prove its body
callback-free.

Evidence: old candidate check-only receipt nopkg.eKAzqO admitted the counterexample; it was not
run. Patched observe.r60ead exercised truncate-to-zero and shrink-to-prefix. Narrowing receipt
selection.SJLAXp inspected 24 emitted C files before execution, then compiled/executed all at C
O0/O2 (48 runs). Plain ownership generated no scratch; direct final, nested owned final and
fragment-only teardown generated scratch. Exact outputs A, FAF, RDA or RDAD and length/capacity
assertions passed. These executions do not prove realloc moved; the storage argument rests on
detached ownership before callbacks.

### Runtime bounds and allocation

`src/emission/runtime.ly:76–117` checks stride and SIZE_MAX division before multiplication,
keeps the old allocation until realloc succeeds, then publishes the new pointer/capacity.
`ly_array_resize` at 163–195 initializes new live storage before publishing length; nested
descriptors get typed empty values. `emission_runtime` at 348–364 emits signed-negative and
index-versus-length checks in safe mode, never capacity checks as a substitute. Null unwrap is
emitted by `src/emission/program.ly` near line 236 before exposing the handle. Layout-specific
nominal types and strides remain distinct from array lengths and reference counts.

Evidence: Chapter 7 arrays and oversized-reserve diagnostic, Chapter 10 array defaults, Chapter
12 nullable cases, Chapter 14 safety_access (regrowth and three located failures). Chapter 14
handles verifies production AoS pointers/SoA u32 columns, free-slot reuse before exhaustion and
exact LYR007; allocation verifies ordinary growth strategy. Debug identity and destruction-hold
checks are diagnostic evidence, not replacement for static lifetime checking. Allocation-failure
injection and maximum physically allocatable populations were not tested.

### Unsupported boundaries

`src/semantics/declarations.ly` explicitly rejects stored references (LYC343) and FunctionType
(LYC306). Chapter 14 safety_boundaries checks known-body success and missing/indirect-body
rejection. The nested-alias cases use records owned by an object, not unsupported stored
references. A refusal for unrelated syntax is not a passing lifetime test. No callback/FFI
safety support is inferred from later specification sections.

## Handwritten responsibility review against C#

The original C# delta removes RequireAggregateElementView and six invocation sites; Edition 2
already constructs ordinary owning participant containers in Chapter 13. No duplicate admission
mechanism was added here. Its layout changes correspond to Edition 2's separate SoA next-free,
count and debug-state columns, direct AoS record metadata and layout-specific lvalues.
Re-reading those lvalues after callbacks avoids cached addresses into relocated columns. Debug
identity remains distinct from physical slot identity.

At reference Compilation.cs lines 2010–2028, shrink decrements the live array length before each
Drop and rereads live data. Edition 2 publishes the final shorter length before releasing a
private suffix when callbacks are possible. The specification defines live length and release
obligations but no intermediate callback length. This is a deliberate behavioral choice, taught
in Chapters 9 and 14, not a claim of byte-for-byte reference equivalence.

Size: the new type query reuses canonical type relationships and the existing temporary queue,
adding no object wrappers, stored effect graph or per-instance fields. Runtime work:
callback-free shrink remains linear in removed elements without scratch allocation; full
disposal detaches the existing allocation; callback-capable partial shrink adds one checked
allocation and a byte transfer proportional to the removed suffix. The query visits reachable
canonical types and their fields/roles once per helper, with queue membership preventing cycles.
It stops on the first callback source. It does not inspect arbitrary function bodies or cache
another mutable truth. Readability: one query names the reason for the branch and one generated
reverse-drop loop handles both paths. This is not a workaround for missing sets or maps.

Additional reviewed execution anchors: members.ly semantic_reset_fields and
semantic_complete_constructor at lines 14–52 separate detached nullable link initialization from
general definite assignment; lowering.ly lines 1074–1150 protect and copy inputs before
scheduling the next sibling; program.ly lines 232–240 emits null-unwrap rejection in safe mode.
The older bootstrap's unsafe nullable behavior is not claimed for this emitter.

## Verified results and limits

Cumulative receipt `build/ch14-ir/callbacks.SEHYST`, job 1429, completed with 111 successful
stage records and two known semantic self-check failures. Its stage inventory exactly matched
`tail.GfnuIe`; no suite disappeared. Independent verification checked all 354
frozen-input/artifact hash entries and the tested patch. Both candidates parsed all 72 compiler
sources. Both entry checks stopped at `src/main.ly:1:9`, byte 8, with LYC306 Unsupported
top-level semantic construct. This is not semantic self-exercise, self-hosting or a fixed point.

The cumulative run includes the four-mode Chapter 14 aggregate suite, safety
calls/initialization/access/boundaries, production handles, allocation, debug mode, Chapter 13
identity/participant/relationship checks, earlier retained suites, grammar/comparison checks and
`tools/spin14.py`. The walkthrough produced the six specified lines in all four modes and
checked, but did not execute, the invalid borrow example. The implementation commit was compared
byte for byte with the tested and staged six-file patch.

Performance receipt `build/ch14-ir/perf-narrow.tK2CCO`, job 1506, reused the prior harness and
workload unchanged with the verified O2 compiler. All 88 timing/verification commands exited
zero. Separate processes alternate order; one warm-up is excluded and five runs determine each
median. Native Lyric checks lifetimes; the approved Release C# host uses --fast. Startup is
included. At 128 independent relationship bindings, checking medians were 52.630 versus 719.168
ms (13.66x), and C emission 73.919 versus 2295.913 ms (31.06x). The empty-input medians were
about 2.5 versus 438 ms checking and 2.5 versus 560 ms emission, so startup is a substantial
part of the comparison. Both compilers' emitted programs were compiled and their exact output
checked independently. This does not measure generated-program throughput, peak memory or every
relationship shape.

Remaining limits: no formal proof, exhaustive alias or trusted-algorithm verification,
allocation-failure injection, general callback/FFI/concurrency guarantee, leak-freedom claim, or
successful semantic check of the compiler entry. Callback classification is conservative for any
selected teardown fragment. The narrower scratch implementation is justified by inspected
destruction edges and focused plain/direct/nested/fragment controls, not by assuming finalizers
cannot mutate storage.

Receipt directories are local ignored engineering evidence, not published portable artifacts.
Commands and public behavioral contracts remain in the chapter and grader guides. These hashes
identify the tested binaries, generated compiler C and headers:

```text
980b236a19e0bbd610526bcc728103747cfe5583b3dc427313e646791471e33f  build/O0/lyric
06502ce00720f2f321bfb0140691b7c4a3b9c12ac02ae9354946008c0db3266f  build/O0/compiler.c
355b1e857eb82b42c8c8f3858db23799460914714eb5c37b5cf85dc7ecf599f1  build/O0/lyric_native.h
9ff87d9c9fb3d3c89e0fd45d2d1dda79160f2d276e701a7f5a84a537dbfab8c0  build/O2/lyric
d08022317bbc73e7aa37f57a5dddfa01e7f0857263216ad85f49550f76db7326  build/O2/compiler.c
0a6efc6d799cd0acee845ee6868a4ffdc16eea24ef213ea3ec8b3bcfeace1bb6  build/O2/lyric_native.h
```
