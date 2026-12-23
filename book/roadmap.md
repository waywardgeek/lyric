# Lyric roadmap

Lyric compiles itself. For the fixed point and how to reproduce it, see
[Chapter 35](chapter-35.md). For changing the compiler using the language
its predecessor understands, see [Chapter 36](chapter-36.md).

## [Chapter 37: Calls and construction](chapter-37.md)

Bind positional and named arguments, evaluate explicit inputs in written
order, then fill omitted defaults. The [upgrade plan](../docs/lyric-upgrades.md)
collects examples, implementation gaps and open decisions.

## Chapter 38: Multithreading

Tackle the biggest uncertainty next: can the programmer partition the work
and leave memory placement to Lyric? Bring other features forward only when
a concrete threading experiment needs them.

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

## Later language work

- **Type aliases and compact storage.** Separate SoA index widths from tag
  and array count widths. AoS ignores reference width.
- **Heterogeneous tuples and recursive generics.** Specialize on the head
  and recurse on a borrowed, shorter tail until reaching `unit`.
- **Function values and indirect calls.** Account for the lifetime effects
  of possible callees before adding callbacks that capture state.
- **Runtime capabilities and observers.** Let one stream notify different
  implementations. Use subscriptions to represent the many-to-many connections.
- **Dynamic class extensions.**
- **Shared libraries:** C interfaces and Lyric-to-Lyric use.
- **Inline assembly.** Follow the target C compiler’s extended assembly syntax
  for instructions, input and output constraints, clobbers and `volatile`.
  Bind operands to Lyric values and let the C compiler allocate registers.

### Optional contracts

Investigate contracts as executable interface documentation, not a requirement
for formal proofs. Start with [What Lyric can learn from Rattle](../docs/rattle-study.md)
and study Eiffel’s experience with runtime checks. Could a caller use a Common
declaration correctly without reading the implementation?

- Try preconditions, return guarantees and failure guarantees. Keep malformed
  input an ordinary error when validation is the function’s job.
- Explore what `old` must capture through writable aliases. Avoid hidden copies,
  extra retains and side effects. Disabling checks must not change correct behavior.
- Try an `ArrayList` removal that forgets to repair the moved child’s index.
  Can a relationship invariant catch it after the links settle but before release
  can destroy a participant? Compare with ordinary assertions before adding syntax.

Measure time and tokens spent reading, diagnosing and maintaining code, as well
as runtime cost. Adopt only checks that earn their keep.

## Further work

- **Language:** revisit closures and array slices with lifetime and worker
  boundaries in mind. Decide whether indexed iteration and dictionary literals
  earn syntax, and retire obsolete relationship forms once replacements are clear.
- **Layout:** explore grouping hot fields.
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
