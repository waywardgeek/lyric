# Lyric roadmap

Lyric compiles itself. For the fixed point and how to reproduce it, see
[Chapter 35](chapter-35.md). For changing the compiler using the language
its predecessor understands, see [Chapter 36](chapter-36.md).

## Language foundations

Proposed order, not assigned chapter numbers. The [upgrade plan](../docs/lyric-upgrades.md)
collects the examples, implementation gaps and open decisions.

1. **Finish calls and construction.** Bind positional and named arguments,
   evaluate explicit inputs in written order, then fill omitted defaults.
2. **Type aliases and compact storage.** Separate SoA index widths from tag
   and array count widths. AoS ignores reference width.
3. **Heterogeneous tuples and recursive generics.** Specialize on the head
   and recurse on a borrowed, shorter tail until reaching `unit`.
4. **Function values and indirect calls.** Account for the lifetime effects
   of possible callees before adding callbacks that capture state.
5. **Runtime capabilities and observers.** Let one stream notify different
   implementations. Use subscriptions to represent the many-to-many connections.

## Multithreading

Test the [memory segregation proposal](../docs/multithreading.md) early.
Compare intermingled data, prearranged partitions and on-demand placement;
include the cost of moving objects. Check how worker bits affect narrow indices
before fixing a storage scheme.

Build from thread creation and joining to private allocation, safe shared
access, work distribution and message delivery. Try the model on the Lyric
compiler itself. Verify the same answers at different worker counts before
comparing performance.

## Winning the Benchmarks — immediately after multithreading is solid

Our goal is to win on real applications written in maintainable Lyric. Take
on tuned public entries under their own rules, then ask a different question:
how well do ordinary implementations scale on complete jobs? Choose inputs
before tuning, check the answers, and report losses alongside wins. Teach how
to turn a bottleneck into a compiler improvement that benefits other programs.
See the [experiment plan](../docs/lyric-upgrades.md#winning-the-benchmarks).

## Further work

- **Language:** revisit closures and array slices with lifetime and worker
  boundaries in mind. Decide whether indexed iteration and dictionary literals
  earn syntax, and retire obsolete relationship forms once replacements are clear.
- **Layout:** explore grouping hot fields and dynamic class extensions.
  For field-specific array heaps, track borrows across owners: compaction can
  move another object’s payload. Moving storage must not trigger finalization.
  Keep the [specification](../lyric-language-spec.md) authoritative for capacity
  and lifetime rules.
- **Applications:** explore fibers and asynchronous I/O with an eventual
  Ensemble port in mind.
- **Ecosystem:** build lyriclang.org in a dedicated chapter using knowledge
  patches. Establish contribution, release and maintenance practices, then
  expand the libraries immediately afterward. Priorities and funding determine
  the scope, including cryptography, HTTP, WebSockets and JSON.

## Future version: mandatory relationships

Outside this book: a mandatory parent exists throughout the child's live lifetime.
The intended child constructor receives the parent and calls its attachment
function before returning, establishing both sides rather than assigning a
backlink alone. Removal and parent-teardown policy still need design; no policy
restriction or implementation is implied by this plan. Chapter 14 retains
protected-write and definite-initialization rejection for unsupported construction.

Bill's motivation includes speed: a genuine mandatory-parent guarantee can avoid
null checks when accessing that parent. This is a design opportunity, not a
measured performance result; the lifetime guarantee must justify removing checks.
