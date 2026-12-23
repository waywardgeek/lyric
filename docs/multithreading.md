# Multithreading in Lyric: a design proposal

**Our aspiration: the programmer partitions the problem. Lyric partitions the memory.**

**Status.** Initial design, not implemented language features. The execution
model and the absence-of-suspension guarantee below are our design decisions.
The scheduling algorithm, channel protocols and storage layout are proposals.
Names such as `nosuspend` illustrate intent; this is not a grammar change.

## One worker, many fibers

A program starts with one main **Worker**. Each worker runs on one OS thread,
not necessarily one dedicated processor core. A **Fiber** is one sequence of
execution. Fibers communicate through typed FIFO **Channels**. Adding a worker
introduces parallelism; adding a fiber need not. There is no separate public
Thread class. A program waiting for many network replies should be able to use
all three operations — start work, communicate and wait — on one worker.

The initial schema:

- A Worker owns its fibers. Its current fiber and runnable queue refer to
  members of that same collection. The worker also manages private storage
  and holds exclusive access to any groups it has claimed.
- A Fiber knows its worker and execution context. Start with a fixed worker
  for the fiber's lifetime. Running, runnable, waiting and finished are
  distinct: a blocked fiber is still owned by its worker.
- A Channel stores pending messages and refers to waiting senders and
  receivers. A waiting fiber links back to its wait. Completing or cancelling
  the wait removes both ends exactly once before the fiber can run again.
  The channel does not own the fiber. A message need not be a heap object.

Keep scheduling and queues in Lyric where practical. A small native layer
could supply stackful context switches, thread startup, parking, wakeups and
OS synchronization. Stackful means an ordinary nested call can suspend and
later return through its original callers. This is not the compiler's existing
loop expansion for generators. Choice of library, stack limits and foreign
call boundaries remain open. A blocking system call alone stalls the worker;
fiber-aware I/O must arrange completion and a wakeup.

## Cooperative scheduling is a contract

Only one fiber runs on a worker at a time. It runs until it finishes or
reaches an operation allowed to suspend. Making another fiber runnable does
not switch to it. The OS may deschedule the thread; that does not let a
second fiber on this worker enter the middle of the operation. Other workers
can still be executing throughout.

Infer `may_suspend` through calls, including recursive call groups, implicit
cleanup and callbacks. Propagate from possible suspension sites until no
summary changes. An unknown callee needs a trustworthy contract or conservative
treatment. No separate async call chain is required. Let a programmer forbid
suspension for a function or a lexical block. Check every possible path,
including exits, and explain a rejection with a call path to the cause.

Suppose a fiber reads an account balance, logs a deposit and writes the new
balance. In a `nosuspend` block, a logger that just updates a private buffer
can be fine. Change it to send on a potentially full channel and the block
must fail to compile, even if that queue has always had space in tests.
Otherwise a second fiber could update the balance while the first waited.

This promise excludes interference by sibling fibers, not changes made by
synchronous calls, destruction, reentrant callbacks or other workers. It is
neither a mutex nor a promise of fast execution. A running fiber can starve
its siblings. An explicit cooperation point could return immediately if
nothing needs service. Never insert an invisible yield into a loop whose
correctness depends on uninterrupted execution.

At a possible suspension ask what another fiber can invalidate. A local
scalar can survive. A local handle to a worker-private object does not by
itself protect that object from a sibling. A counted holder can keep an
object alive without stabilizing an array element inside it. Require proof
that the needed lifetime, storage and authority survive, or end the borrow
and reacquire through a protected live source on resumption. How to prove
fiber confinement without rejecting useful programs is an open design problem.

## Messages cross between fibers; authority belongs to workers

Proposed FIFO behavior: capacity zero pairs sender and receiver directly.
Otherwise a send can fill a free slot and a receive can consume a queued
message without switching fibers. If progress is impossible, register the
wait and suspend the fiber, not the whole worker. Coordinate testing the
condition and registering the wait so a wakeup cannot be lost. Cross-worker
publication must make the sender's prior writes visible to the receiver;
only the receiving worker should resume its fiber. Close should refuse new
sends, wake waiters and allow accepted messages to drain.

Copy scalar values. For tuples and structs check every member, not just the
outer value. Queued arrays need owned backing, by copy or transfer. Do not
enqueue a borrowed stack address. Distinguish two channel contracts for
handles; the spelling and representation are open:

1. **Share identity.** Notify a display fiber which agent changed. The agent
   stays shared. An ordinary handle does not keep it alive. One option is a
   maintained nonowning link that can report absence if the agent disappears.
   Another is a protected lifetime through delivery. Neither grants permission
   to mutate the payload. Never queue an unchecked stale handle.
2. **Transfer exclusive access.** Send a netlist for routing. Its Design still
   owns it for destruction. The sender's worker gives up access, the accepted
   message holds the claim in transit, and the receiving worker acquires it.
   Nobody else, including main, may access or destroy the claimed interior.
   Return it to main or transfer it directly to another worker. A same-worker
   receive does not give one fiber exclusive rights against its siblings.

Consider a full work queue. Fiber A waits to send a netlist. Fiber B on the
same worker has an outstanding borrow of a pin. Suspending A does not retire
B's borrow. Before accepting the send, exclude new conflicting uses and prove
that all outstanding uses have ended, including those on suspended stacks.
Do not wait for B while holding a lock B needs. A conservative implementation
could refuse an unprovable transfer. A pending send must itself protect its
input or revalidate it safely; never resume by following a saved raw pointer.

Proposed rule: acceptance is the single point of transfer. Failure before
acceptance leaves authority with the sender's worker; cancellation afterward
cannot give it back a second time. Specify recovery of undelivered claims
before supporting channel destruction. On orderly worker termination stop
admitting work, finish or cancel and unwind fibers, remove waits, and publish
all remaining live private groups back to main before join reports completion.
Already transferred groups do not return twice. This does not resurrect
objects destroyed by normal cleanup. Forced termination is not covered.

## Shared lifetime is not shared mutation

Keep the shared class protocol in [the language specification](../lyric-language-spec.md),
section 15. Acquire lifetime protection before obtaining an existing reference.
Creation, destruction and slot reuse require exclusive access from the start;
no shared-to-exclusive upgrade. Unlock ends affected borrows. Protect conflicting
payload accesses separately, including relationship endpoints, array backing,
mutable globals and counts. Account for transitive releases and finalizers.
A starting restriction worth testing is to forbid suspension while holding
these locks. A sibling blocking on the same OS lock could freeze the very
worker needed to resume its holder.

Suppose two compiler workers each need to walk every piece of the same
formatting expression. If they share one bookmark, the first worker takes
piece one and the second takes piece two. A mutex around each advance
prevents a race, but neither worker gets the whole expression. Give each
walk its own bookmark.

## Partition the data, not just the work queue

Bill Cox’s place-and-route example starts with a hierarchical netlist. Flatten
it, then group the instances by rectangle on the die. Fix the crossing
points of nets at the boundaries and give each rectangle ports at those
points. Now each rectangle has a netlist that can be placed and routed
independently. The hierarchy that matters is the one the programmer just
built for this algorithm, not the one the reader found in the input file.

We want Lyric to follow that choice without asking the programmer to
write a second description of the partition for the allocator. Here is
one possible design, not a language rule or an implemented feature.

### Storage is not authority

A Design determines whether a netlist lives. A worker claim determines who
can use it. The allocator determines where it resides. Handing back a claim
need not move a byte of application data.

For an indexed layout, try a sparse virtual range per class array, with
high index bits selecting a storage partition and low bits selecting a slot.
Reserve the whole index zero for null. Prefix zero could name the original
shared pool. With SoA the full index addresses each property directly. A
partition need not identify its current worker: after handback the bits may
be unchanged. Changing authority for a whole partition works only if all
its live contents can change hands together. Never infer permission from a
nonzero prefix.

Bill's experience with rapidly changing data motivates separating hot writes
by pages, not just cache lines. Try worker-local pages for columns, backing
buffers, allocation cursors, free lists and counts. Avoid a page per fiber or
per small job. Measure against cache-line separation on each target; no
universal page penalty or speedup is assumed. Check sparse address space,
compact index limits and memory waste. Aim for plain loads, stores and counts
inside proven private work, checking isolation at boundaries instead of on
every field access. This requires genuinely independent allocator state too.

### What we measured on an Apple M5 Pro

**Keep hot data local. Synchronize at handoff, not on every access.**
Claim a netlist once, then walk its private pins without taking a lock per
pin. Check both ends of each relationship: removing a pin might also update
a shared net’s pin list. That update still needs coordination. The goal is
to keep such shared work out of the inner loop.

**Placement mattered even without atomic array operations.** At 16 MiB with
16 threads, the same disjoint walks took 29.78 ms in separate bands of each
page and 9.77 ms in contiguous private slices. But at 1 GiB even unrestricted
atomic updates scaled to 13.58 times single-thread throughput. Neither result
alone is a good rule for the allocator.

These are standalone C experiments, not Lyric timings. We used Apple Clang
21 (`-O3 -mcpu=native`), 15 cores, 16 KiB pages and 128-byte cache lines.
The 16-thread case oversubscribes the machine. Fill a page-aligned array of
pseudorandom unsigned 64-bit words before timing. Divide a fixed total update
count equally among threads. Start each at logical location zero, step one.
Read the current word once, add it to step modulo 2^64, mask the sum of that
word and the new step by the logical word count minus one, then XOR the word
at this new location with step. Time from releasing the start gate through
the last worker's finish, excluding initialization and thread creation.

- **Global:** every thread indexes the whole array. Writes can overlap, so
  use relaxed atomic loads and atomic XORs, never racing ordinary C accesses.
- **Slice:** divide the array into contiguous, page-aligned private ranges.
- **Band:** divide each page into equal cache-line-aligned bands. Thread k
  gets band k on every page. In both disjoint layouts each thread indexes
  the same number of words with the same initial logical values. Only their
  placement changes.

**Scaling with relaxed atomics in all layouts.** In a single run per case
with 2^30 updates over 1 GiB, one thread took 122.87 s. At 16 threads global,
band and slice took 9.05, 9.07 and 8.70 s respectively. A separate exploratory
sweep of 2^24 updates gave these global speedups against one thread at each
size (one sample per case):

| Total MiB | 2 threads | 4 threads | 8 threads | 16 threads |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 0.83× | 0.64× | 0.46× | 0.60× |
| 16 | 1.94× | 2.96× | 2.97× | 2.94× |
| 128 | 2.08× | 4.09× | 8.01× | 13.28× |
| 1024 | 2.05× | 4.00× | 7.93× | 12.97× |

**Removing atomics versus changing placement.** We paired relaxed atomic
and ordinary array operations for 2^24 updates, alternating binary order over
four rounds with matched seeds. All 324 pairs matched checksums across nine
sizes, one single-thread baseline and two disjoint layouts at 2, 4, 8 and 16
threads. Start and join coordination remained. The second column is the median
of paired atomic time divided by plain time on **eight threads**, same slices.
The last two columns are median elapsed milliseconds on **sixteen threads**,
ordinary operations in both layouts.

| Total MiB | Removing atomics (8 threads) | Band ms (16) | Slice ms (16) |
| ---: | ---: | ---: | ---: |
| 1 | 1.538× | 10.324 | 5.639 |
| 2 | 1.323× | 13.724 | 6.639 |
| 4 | 1.289× | 16.133 | 8.179 |
| 8 | 1.267× | 16.702 | 8.281 |
| 16 | 1.262× | 29.781 | 9.773 |
| 32 | 1.060× | 56.280 | 15.063 |
| 64 | 1.029× | 94.532 | 44.462 |
| 128 | 1.018× | 118.829 | 93.204 |
| 1024 | 1.010× | 152.359 | 141.751 |

The largest plain layout ratio here was 3.74× at 32 MiB. Bands avoid sharing
cache lines but touch more pages per thread than slices. Translation pressure,
cache locality and address calculation can differ. This does not establish
page-granularity coherence or a universal crossover size. Nor does an atomic
XOR measure the cost of a Lyric reference count. Prove exclusive access before
removing synchronization. Then measure placement separately, charging the
cost of moving data to the netlist workload that would benefit.

## Claim one netlist at a time

1. Under shared protection, take the next available netlist and reserve it
   exclusively. Keep a stable root in shared storage. Prevent new access to
   its interior and drain outstanding uses before moving anything. Release
   the queue lock before doing expensive work. A claim must exclude even the
   main thread from using or destroying that interior until handback.
2. Build new private objects directly in the worker’s range. For an existing
   scattered netlist, use current ownership to propose the group to move.
   One possibility is to detach the entire closed interior under protection,
   granting the worker exclusive use of those old slots even though their
   prefix is still zero. That exception needs proof. Otherwise keep the
   source protected during migration. Repair internal handles and root links
   using old and new indices. Coordinate reclamation of shared slots; moving
   an object must not run its finalizer.
3. Route locally. Publish completion under shared protection and claim the
   next job. Either send the result back explicitly or keep the claim until
   orderly worker termination. Join makes that handback visible to main.
   Leave the data in place. Prefer the same worker next time; assigning the
   job to another worker requires a safe transfer, not just a queue change.

The hard question is whether we can establish that boundary cheaply. An
outside users list pointing to one instance, a live local handle or a native
pointer can defeat relocation. Even reading a shared cell definition may
involve a hidden reference-count update. Account for every such effect or
refuse the private path. A whole-design scan or a stop of all workers for
each small netlist would defeat the idea. We want to pay for segregation
one job at a time, only where the work that follows justifies it.

## What to try first

1. One worker: exercise FIFO ordering, a blocked sender, wakeup and close.
   Check direct and indirect suspension refusals, including a logger changed
   after its callers were written. Check a sibling invalidating a saved borrow.
2. Multiple workers: repeat the same channel examples. Check publication,
   cancellation on either side of acceptance, an outstanding sibling borrow,
   and handback at join. Resolve lifetime and reclamation before optimizing.
3. Compare sequential, interleaved and page-separated netlists with identical
   results. Measure migration cost separately and in total time. Also try a
   shared array split into disjoint writable ranges: keep backing stable until
   join and exclude conflicting accesses. Disjoint slots do not imply disjoint
   objects behind the handles they contain.

These are experiments to guide the design, not implementation claims or
acceptance gates. The first useful result needs neither parallel threads nor
object relocation: two fibers on one worker should be able to exchange a
message, and the compiler should explain why that exchange cannot be hidden
inside a non-suspending update.
