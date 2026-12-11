# Chapter 6 implementation review

## Scope and inputs

Cadence personally implemented and reviewed this chapter; no retired candidate code
or implementation worker was used. This is reference-assisted construction, not a
blind reconstruction. Chapter 5 baseline: `3a06e94086f27c90d743e42bc8e658f31f1aa84f`.
Partial numeric work and interleaved newline-style cleanup were checkpointed in
`003990dbd3b928641ad554b304a8d6d06f3aa17c`; that was not chapter completion.

Original C# reference: `7d01a3f0585d217b4d975325f154e43a1562a88d`, a combined
Chapters 3–7 / Chapter 8 work-in-progress snapshot, not a same-Chapter-6 snapshot.
The extracted semantic checker SHA256 is
`832136d2da449374d6aa2947d44bf93b6346fdf0e8e36a2e80d10f61512ac133`;
emitter SHA256 is
`61d1b46006b98c391a9003aebe34e104184df36514e3a8b9fd3e48a71f8f0ce0`.
Later array/class operations in those files were excluded from equivalence claims.

Approved build input is the separately authorized lifetime-order repair:
`/Users/bill/projects/lyric-selfhost-pilot/bootstrap-repairs/ch06-lifetime-order/after/Lyric.dll`,
SHA256 `c178224f572c9daf8023790762605c364d59bb149ecaf8782f8743014bc4ba61`.
See `ch06-build-profile.md` and root Chapter 34. Remaining allocation/GC optimization
is deferred at Bill's request, not a prerequisite or active chapter task.

## Personal review coverage

Read the current handwritten `common/scopes.ly`, all of the new block preparation
and preview implementation, complete body/flow/expression/arithmetic implementations,
and complete expression/program/runtime emission paths. Reviewed shared operation
and syntax declarations and the source/driver, scope-constructor, lookup and type-
resolution integration diffs against Chapter 5. The earlier semicolon-only cleanup
had its own deletion-only verification; a normalized diff was a reading aid only.
The untracked new `semantics/blocks.ly` was explicitly included, not missed by relying
on `git diff`. No public grader behavior was changed.

Compared the applicable C# CheckBlock, CheckWhile, CheckIf, CheckBinding,
CheckAssignment, preview/hint and scalar expression routines (including post-RHS
immutability, cast/shift context, short circuit and value-if joins). Compared scalar
C emission, comparison/arithmetic helper generation, expression result storage,
value blocks, conditional/loop/transfer and assignment lowering. Reference array,
field/index assignment and class/ownership lowering are later scope, not equivalent
Chapter 6 responsibilities.

## Model and algorithm conclusions

* **Real scopes, not preview dictionaries.** A block has one maintained relationship
  to its analysis-owned scope. Prepare immediate simple-name declarations once in
  that scope's owning Sym HashIndex. Allocation does not imply visibility: local
  lookup requires the occurrence to follow the whole declaration, including its
  initializer. Unknown visible types stop lookup; future locals do not hide an
  outer visible name. Duplicate declarations are diagnosed in source order.
* **Hints are not accepted facts.** Preview fills nullable types on those real
  symbols, and clears expression scratch before checking. Only checking publishes
  bindings, assignment effects and accepted facts. Inferred unsuffixed arithmetic
  defaults at declaration/tail boundaries, after ordinary hints have had a chance
  to resolve it. Two diagnostic probes caught incorrect propagation of a later u8
  context into an i32 local/conditional; both now pass at generated-C O0/O2.
* **Flow facts stay on symbols.** Branch frames are plain booleans, loops add
  fixed-size value frames for incoming/post-condition state, back-edge possible
  assignment, break definite/possible state and first immutable-write location.
  Prepared locals give stable push/pop membership, including future invisible
  locals. Parameters and globals are excluded. No flow membership objects, copied
  sets, object-handle snapshot arrays or registry graphs were introduced.
* **Loop paths are distinct.** Register before the condition; capture the normal
  exit afterward. Back edges union possible assignment; breaks intersect definite
  and union possible assignment. Writes update all existing enclosing frames on
  their resolved symbol, but loop-local declarations have no frame for that loop.
  A checking-order number selects the earliest diagnostic; it is not identity or
  lookup machinery. Finish validates before mutation; errors restore/pop all entry
  frames. Nearest loop and enclosing scope are reached through syntax relationships.
* **Arithmetic has bounded data.** Constants use existing sign/magnitude values.
  Check before multiplying/dividing/shifting; wrapping uses low u64 bits, masks
  without shifting by 64, and reconstructs sign/magnitude. Unsafe invalid constants
  become typed nonconstants before any invalid compiler-host arithmetic executes.
* **Emission uses the existing tree.** Iterative expression traversal stores only C
  temporary numbers. Compound assignment snapshots its target before RHS effects.
  Logical RHS code lives inside its C branch. Value-if result storage is outside
  branches, with stores only from continuing arms. Native while(1) reevaluates the
  condition and supports break/continue from nested condition expressions. No new
  syntax-result dictionary, loop-label registry or parallel block emitter exists.
* **Runtime conversions are deliberate.** Exact-width overflow builtins avoid C
  promotions changing the overflow width; unsigned operations and explicit signed
  reconstruction avoid implementation-defined oversized casts. MIN % -1 returns
  zero before C remainder. Unsafe assertions are checked but not traversed/emitted;
  exceptional unsafe fixtures are never executed. Output failures remain checked.

## Size, speed and readability audit

A reproducible current inventory of 14 selected Common/semantic/emission files is
3,205 physical lines: Common scopes186/semantics116/emission69/syntax170;
semantic blocks143/bodies419/flow193/expressions425/arithmetic252/scopes155/
declarations195; emission expressions347/program248/runtime287. These files also
contain earlier chapters' code. This is **not** a Chapter-6-only total or a fair
ratio against the larger combined C# snapshot. No after-Chapter-6 C# snapshot was
available; deleting later features to invent one would not establish a historical
comparison. Earlier semicolon cleanup is not algorithmic growth.

Matched costs and design choices:

* Scope lookup is indexed by permanent Sym rather than the reference's lexical
  linear symbol lists. Preview avoids copied local dictionaries and per-node hint
  dictionaries, but still repeats nested discovery during later checking, as the
  reference does. No measured speedup is claimed. Identifier spelling interning
  and accepted counted facts still have costs; they have not been hidden by totals.
* Branch/loop operations scan enclosing HashIndex capacity, not just assigned
  locals. They include prepared future locals, which costs extra work but guarantees
  balanced frames. Each symbol's frame storage is proportional to active nesting;
  frames contain no object handles and create no model objects. C# clones sets and
  retains separate break/continue snapshots. Neither representation makes flow free.
* Loop completion performs a validation scan before its merge/pop scan. This keeps
  refusal atomic and avoids a second saved exit-state structure. It is a deliberate
  simple linear cost, not a missing optimization or a measured performance win.
* Bounded sign/magnitude folding requires more explicit cases than C# BigInteger,
  but avoids general large-number allocation and keeps width semantics visible.
  Rewriting it as a container or depending on overflow in the compiler would be
  inferior. Shared low-bit reconstruction and numeric lowering avoid duplication.
* Direct symbol C ordinals and the numeric temporary stack replace C# name/result
  dictionaries. Shared runtime shift/conversion helpers avoid repeated per-width
  bodies; checked +,-,* still require exact-width result pointers. Native C control
  flow is simpler than adding loop metadata for this chapter's ownership-free values.
* Statements/preview follow parser-bounded nesting; arithmetic chains and their
  emission remain iterative. Whole-output buffering and resident temporary fields
  remain explicit costs. Counted syntax cleanup is still recursive as documented
  in Chapter 3; no unlimited-depth or stack-independent teardown claim is made.

Considered rewrites: no alternative preview registry, copied flow sets, synthetic
compound syntax, duplicate arithmetic emitter, loop-label model or speculative cache
is justified. Existing shared block/conditional operations and actual relationships
are the simpler model. Source review corrected stale scope/operation comments and
expanded two dense runtime helper selections. Their whitespace-stripped tokens
match the prior runtime source, but builds and affected suites are rerun because
newlines matter in Lyric. No numeric line-count target was used to compress code.

I am satisfied with the model and source-based ordinary-execution costs for this
chapter. This is not measured C# speed parity, nor a claim that every line is shorter.
The comparison found a real inference defect during construction and corrected it;
green public cases alone were not the review criterion.

## Verification and failures

* `loops04`: compiler O0 build, Chapter 6 control250, semantics82 and unsafe53 all
  exit0 with empty stderr. Each runtime harness tests generated C at O0/O2.
* `final01`: all 20 saved stages exit0 with empty stderr. Remaining O0 source82,
  tokens58, Unicode (99,826 NFC vectors / 1,112,064 scalars / 7 malformed), parser
  recognition165 / trees74 / boundaries7 and Chapter5 runtime80; O2 build and all
  those suites plus Chapter6 semantics82/control250/unsafe53; comparison selfcheck
  and explicit PEG165. O0 Chapter6 evidence is the unchanged loops04 executable.
* `final02`: all 10 follow-up stages exit0 with empty stderr after comment/layout
  cleanup: O0/O2 builds and semantics82/control250/unsafe53/runtime80 per compiler.
  No lexer/parser/Unicode implementation changed after final01, so their passing
  receipts were retained rather than rerun for comments and helper formatting.

Earlier failures are retained in `ch06-implementation-notes.md` and ignored build
receipts: wrong helper/API assumptions, diagnostic codes/wording/anchors, and the
preview-width defects were implementation issues, not grounds to weaken graders.
Loop build failures were newline placement and a mistaken target variable name.
Review cleanup guards refused before all writes until exact source anchors were
used; no unchanged build was misreported as verification of those refused edits.

The printed walkthrough recipe was executed mechanically with the O0 compiler and
generated C at O2: its five output lines matched exactly, and its loop rejection
returned exit1 with LYC314. This does not claim human walkthrough acceptance.
The human walkthrough remains unperformed. No self-compilation, fixed point,
installation, publication, push or measured runtime speed parity is claimed.
