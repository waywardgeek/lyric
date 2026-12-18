# Lyric after self-hosting: upgrades to plan together

We want to build applications like Ensemble without making their authors
implement a second lifetime system for callbacks or a second data model for
parallel execution. Start with the gaps we can demonstrate. Use working
programs to settle the harder design questions before fixing chapter boundaries.

This is a planning document, not a change to the [language specification](../lyric-language-spec.md).
The [PEG](../lyric-grammar.peg) tells us what it recognizes. The native parser,
checker and generated program answer three more questions. Keep those results
separate when updating the [book roadmap](../book/roadmap.md).

## Finish the call model

At the Chapter 36 checkpoint, Peggy accepted named arguments and parameter
defaults that the native parser rejected. The native parser accepted a
parenthesized struct construction that the checker rejected. Braced construction
worked. Treat these as one problem: which input supplies each destination?

- Bind positional arguments first, skipping the receiver. Once a name appears,
  require names for the rest. Diagnose unknown, duplicate and missing required
  inputs, including a named input that repeats a positional one.
- Evaluate explicit inputs once, left to right as written. Preserve each value
  through later effects. Then evaluate omitted defaults afresh in declaration
  order. Never default a writable `var` argument to a temporary.
  Check parameter defaults as constant initializers, also allowing `null` for
  a nullable class handle. Require all fields even in nested struct literals:
  a missing field could otherwise hide a call. Use field defaults, not
  parameter defaults, for the side-effect trace below.
- Share binding rules across functions, methods, constructors and struct
  construction without confusing a call's borrowed arguments with a record's
  owned fields. Keep the old compiler able to build its successor before
  migrating the compiler's own source or retiring old spellings.

For a struct with fields `a, b, c`, try `Row(c: supply_c(), b: supply_b())`.
Trace `c, b, default_a`, then inspect the stored fields in `a, b, c` order.
If `supply_b()` fails, the first input needs cleanup and no default should run.

## Finish or reconsider the remaining syntax

These forms reached the native parser in the initial survey but representative
programs failed semantic checking. That is not an exhaustive conformance result.

- **Transparent type aliases.** `type N = i32` should name the same type, not
  create a conversion or a second specialization. Check chains, cycles and
  visibility across modules.
- **Noncapturing function values.** Distinguish passing `square` from calling
  `square(5)`. Check parameter modes and result types through `fn` values.
  Indirect calls must account for possible targets' lifetime effects. Start
  with a callback that needs no environment.
- **Closures.** Decide which captures borrow, copy or retain, which may escape,
  and how to release captured state. A local ordinary handle cannot become a
  permanent link by being captured. Test a callback that outlives its creator.
  Decide separately what can cross a worker boundary.
- **Array slices.** Settle the view versus copy contract, bounds, mutability
  and escape rules. For a borrowed view, prevent replacement or relocation of
  its backing through the last use, even through another alias. Compare an
  empty range with an invalid one.
- **Tuple slices for recursive generators.** Keep a C pointer to the full
  tuple and fields `first` and `length` in the slice description. For a
  three-field tuple trace `(0, 3)`, `(1, 2)`, `(2, 1)`, then `unit`. The
  nonempty views share backing; specialization can bake in both bounds.
  Test mixed field types, nested bounds, write-through and independent copy.
  Reject a cycle that repeats a concrete instance. Decide how recursive
  yields reach the consumer under the single-yield rule; ordinary recursive
  `arity` proves shrinking types, not generator forwarding.
- **Two-variable iteration.** Decide whether `for i, x in items` deserves
  syntax or an enumerating generator. Specify index type, element copy versus
  alias, and what happens if the body changes the array.
- **Dictionary literals.** Decide whether `{1: 2}` earns syntax beyond `Dict`.
  If retained, settle type inference, evaluation order and duplicate keys.
  A value dictionary does not replace a maintained relationship.
- **Old relationship forms.** Compare `InterfaceField` and `CleanupTemplate`
  with participant blocks and generated teardown. Find any behavior that has
  no replacement before retiring `field P.x` or `destructor owns P`. Reconcile
  the PEG, spec examples, parser and chapter-specific tests together.

Do not put generic structs, singleton tuples or standalone lexical blocks on
this missing-feature list: the corresponding controls passed native checking.
Likewise, lexer trivia outside the PEG parser roots is not dead user syntax.

## Runtime capabilities: one contract, many receivers

A generic operation constrained by a capability can select a method at compile
time. A stream with a GUI and a logger needs to select one at runtime. Let
both use the same structural method requirements if possible. Keep the existing
multi-class interface machinery for composing participants distinct from
runtime dispatch. These examples describe a proposal, not accepted syntax.

Imagine `Observer` requires `on_start`, `on_text` and `on_complete`. A class
with the right accessible methods satisfies the contract without inheriting a
base class. One receiver supplies the whole set. Common defines the contract;
GUI and logging spokes supply implementations. The driver brings them together.
Adding a statistics observer should not require Common to import statistics.

For a persistent endpoint, consider generating an ordinary `Observer` class.
The whole-program compiler knows the concrete implementations converted to it.
One tag selects the receiver for every method. A generated switch can call the
concrete methods directly; a shared method table is another representation.
Compare those choices without putting a pointer per callback in every object.
A borrowed call need not allocate a persistent endpoint.

- **Ordinary implementation:** a GUI owns its Observer through a maintained
  one-to-one relationship. Dispatch follows the backlink. Destroy the GUI and
  the endpoint disappears. Do not hide a raw ordinary handle in a union.
- **Value-class implementation:** the active variant can hold a counted
  reference. Destroying the endpoint releases that reference, not necessarily
  the implementation. Decide who owns this ordinary endpoint and how to avoid
  a retaining cycle before allowing persistent registration.

Check visibility, signature mismatches, repeated conversion and identity.
Combine the possible effects of indirect targets, including implicit teardown.
A callback that can destroy the caller's next object matters even if the other
implementations only print text.

## A candidate chapter: Ensemble observers and subscriptions

The GUI watches chat, actions and progress. Chat also feeds a logger and a
statistics observer. That makes five subscriptions, three streams and three
observer endpoints. The GUI needs **one** endpoint, not three copies of its
callback state. An **observation** is an event; a **subscription** is the
connection over which events travel.

```text
GUI owns Observer ──owns──► Subscription ◄──owns── Chat stream
                  ├─owns──► Subscription ◄──owns── Actions stream
                  └─owns──► Subscription ◄──owns── Progress stream
```

Use two ordinary owning one-to-many relationships. Construct a Subscription
with both parents, validating before publication and establishing both
backlinks. Filters or pause state belong to the connection. The stream visits
its subscriptions; each follows its observer link and dispatches the event.
Pub/sub itself needs no keyword.

Try three separate experiments starting from the five connections. Unsubscribe
the GUI from chat: four remain. Destroy chat instead: two remain. Destroy the
GUI instead: two remain, both on chat. In each case generated teardown removes
the connection from the surviving endpoint without destroying that endpoint.

Start with synchronous delivery and stable membership during a walk. Then ask:
can a callback unsubscribe itself, remove the next subscriber, publish again or
destroy the stream? A saved successor can die too. Choose explicit rejection,
deferred edits or another safe protocol and define when changes take effect.
Don't assume that automatic detachment makes interrupted iteration safe.

Asynchronous delivery is a separate decision. A queued event needs storage
that survives the publisher's call. Define ordering, overflow, cancellation,
drain versus discard and shutdown. A delivered notification is not proof that
an agent operation completed. Test completion independently of the event feed.

## Compact storage: three independent choices

| Choice | What it limits | Where it applies |
| --- | --- | --- |
| Class reference width | Representable object indices for the target class | SoA only. **AoS ignores the reference-size setting.** |
| Tag width | Distinguishable alternatives of a tagged value | Independent of class layout; consider both AoS and SoA |
| Array count width | Length and capacity of one array | Separate deferred storage choice, not the element width |

**Custom references.** In SoA, follow the target class's selected width through
fields, arrays of handles, relationship links and generated accessors. Reserve
zero for null and account for any other sentinels. With eight bits and no other
reservations, indices 1 through 255 are available. Exhaustion must never wrap
onto a live object. Test removal and slot reuse. With the same source in AoS,
keep ordinary pointers and allow a 256th live object: the annotation imposes
neither pointer truncation nor an artificial population limit.

**Custom tags.** The current C emitter uses `uint64_t` tags for enums and
unions. Consider selectable widths for both. Reject a choice that cannot encode
all tags, including reserved values. With dense numbering from zero and no
reserved value, 256 alternatives fit in eight bits; 257 do not. Check matching,
payload selection, copying and cleanup, not just construction. Keep generated
headers consistent with C. Decide separately whether generated dispatch tags
should use this policy. A smaller tag may save space in AoS even though the
reference setting does nothing there. Measure record size and array stride:
alignment may turn all the saved bytes into padding.

**Custom counts.** A ten-element array might refer to ten objects from a class
of a million. A small length says nothing about the width of those references
or the heap offset. Check reserve and growth as well as initialized length.
Choose syntax and defaults separately from the representation experiments.

## Parallelism and layout research

See [Multithreading in Lyric](multithreading.md) for the placement proposal.
Keep lightweight concurrency for waiting on I/O distinct from parallel work
for speed. Bill's routing example flattens the logical design, groups instances
by physical rectangle and fixes net crossings at ports. The programmer makes
the work independent. Lyric should exploit the resulting ownership graph.

- Give a worker one netlist at a time. A proposed `localize` block could
  establish exclusive access, move scattered interiors only when useful and
  leave well-placed data in place. Prove or check that live borrows, outside
  references, backlinks and native pointers cannot be stranded by relocation.
- Aim for ordinary accesses to proven local instances. Protect shared crossing
  nets, including indirect writes on pin removal. For mixed nets, testing a
  zero prefix only suffices after excluding foreign private handles and securing
  lifetime. Main obeys shared protection too. Unsafe cannot replace synchronization.
- A worker prefix consumes index bits. Revisit capacity before combining it
  with narrow SoA indices. The sparse indexed AoS sketch is a research idea,
  not a change to today's rule that AoS ignores reference width.
- Profile fields used together. Compare pure SoA and AoS with small groups of
  hot fields, cold storage and traversal-aware placement. Preserve logical
  identity and measure the cost of moving data as well as time and peak memory.
  Dynamic class extensions address a different question: when an algorithm's
  extra fields should exist, and how to retire them safely as a group.

## Winning the Benchmarks

Make this the first chapter after multithreading is solid. Pick the workloads
before looking at Lyric’s scores. Run two comparisons and keep their answers
separate:

1. **Beat the published entry.** Find maintained cross-language suites with
   reproducible inputs and strong parallel implementations. Follow the rules,
   rebuild competitors locally and credit hand tuning, SIMD, assembly and
   native libraries. A win here is a win on that task, under those rules.
2. **Win the whole job.** Invite experienced programmers to review idiomatic
   implementations in each language. Try a public graph workload from file
   input through construction, analysis and verified output, or a netlist job
   with uneven partitions. Include setup, data movement, joining and cleanup.
   Compare equivalent results and quality of service. Label changes of algorithm
   separately from experiments holding the algorithm fixed.

Start with one worker, then give every implementation the same core budget at
each step. Compare absolute times as well as speedup over each program’s own
single-worker run. A slow baseline can make scaling look spectacular. Keep
safe Lyric as the headline; identify safety settings for every competitor.
Check answers outside the timer. Alternate execution order, report individual
runs and medians, elapsed time, CPU time and peak resident memory. Publish
inputs, versions, flags, hardware, scripts and failures so readers can rerun it.

For each loss, profile before changing code. If scattering related objects
costs time, try a general layout improvement. Freeze it and rerun the suite,
including an input and an application held back from tuning. Did an unchanged
program get faster simply by recompiling? That is the win we most want.

## When we group these into chapters

The call model has one shared evaluation-order problem. Runtime dispatch and
pub/sub have different proofs: selecting a method versus keeping its receiver
and connections valid. Compact sizes can be tested independently of either.
Keep the language choices open until we agree on those boundaries. For each
upgrade, teach it in the preceding compiler's language, exercise positive and
negative clients, and verify self-hosting before relying on the new feature.
