# Chapter 38 — Cooperative fibers and channels

![The worker owns its fibers. Ready, running and sleeping are separate links.](figures/ch38-worker.png)

![A program lists possible fiber entries. A function keeps one call that can suspend.](figures/ch38-effects.png)

**Worker** owns every live **Fiber**, including those waiting for messages.
Read the three links between them as three different questions. Who is
still alive (`fibers`)? Whose turn is coming (`runnable`)? Who has the
processor (`current`)? Follow `worker`, `ready_on` and `running_on` back.
A fiber represents one invocation, not the function shared by many invocations.

**`Channel<T>`** is a counted object shared by the callers. Its ring holds
accepted messages. Its `pending` list retains **`Pending<T>`** operations
(backlink `channel`). Each operation holds a **`Delivery<T>`** value, either
`Message(value)` or `Closed`, and a counted **WaitQueue**. The queue can
wake a sleeper via `sleepers`; the fiber sees `waiting_on`. It takes no
ownership of the fiber. The sleeping call itself retains its operation.

In the compiler, **IrProgram** links possible sibling entry bodies through
`fiber_entries` (backlink `fiber_program`). Each **IrFunction** that can
suspend points through `suspension` at one **IrNode** that explains why
(backlink `suspending_body`). Neither link changes ownership.

## Introduction

Both calls to `send` return after the channel has closed. What do they print?

```lyric
alias std.fibers as fibers
func offer(c: fibers.Channel<i32>, n: i32) {
    println(c.send(n))
}
func main() {
    let c = fibers.Channel<i32>()
    spawn offer(c, 7)
    spawn offer(c, 8)
    cooperate()
    match c.receive() {
        Message(n) => { println(n) }
        Closed => { println("unexpected") }
    }
    c.close()
    c.close()
}
```

You should see `7`, then `true`, then `false`. Trace the runnable queue.
When main gives up its turn, the queue contains the two offers followed
by main. Both offers try to send. Neither finds a receiver, so both sleep.
Main is now the only runnable fiber.

Receiving takes 7 from the first offer and makes its sender runnable.
It does **not** give that sender a turn. Main prints 7 and closes the
channel. Only the second offer is still pending. Closing wakes that sender
without taking 8. The second close finds nothing to do. Main returns.

Now the senders get their turns. The first finds its message gone. The
second still has its message. Asking whether the channel is closed would
give both senders the same answer to the wrong question.

## TL;DR

Evaluate the arguments now. Queue the invocation. Keep its stack while it
sleeps, but check what another fiber could invalidate while it sleeps.
Settle a channel operation before waking its caller. Returning from main
finishes one fiber. The worker finishes when it owns none.

## Queue a call without making it

Start with two jobs that cannot suspend. Have main queue first and second,
then print its own name and return. Have first print its name and queue
third. Each of the other jobs just prints its name. Predict the signature
of each mistake before running `graders/ch38/completion.py`:

* `first` before `main`: you executed a call while preparing it.
* Only `main`: you let the creator's lifetime decide the child's lifetime.
* `main`, `first`, `second` and silence: you may have saved the length of
  the queue when main returned. The queue grew while you were draining it.

### Recognize the boundary

Keep `spawn` contextual. Try the statement prefix with a saved parser
cursor. Leave `spawn(f())` an ordinary call and let a newline after `spawn`
end the statement. After a successful prefix parse a whole expression and
require its outer node to be a call. Don't accept just the first call in
`spawn f() + g()`. In syntax inspection, `spawn` has text `spawn` and one
ordinary call child. Keep the labels and written order from Chapter 37.

Resolve that call before checking its captures. For this chapter the
queued target is a direct Lyric free function returning exactly `unit`.
Even `Result<unit>` carries information. Reject it at the callee rather
than silently throwing away failure. An inner call can return a value:
`spawn consume(make(items))` calls `make` now. It can borrow `items` if its
result owns the storage needed later. Check the immediate enclosing call
of each actual, looking through a named argument, not every ancestor.

Start execution with targets having **no formals**. No written arguments
is a weaker test: an omitted default still needs storage. Refuse unsupported
forms until their lowering works. Give Spawn its own resultless IR instruction,
link its resolved target with `ir_select` and append it in execution order.
Do not lower the outer call as an expression statement. Validate the target
and operands independently of the source check.

### Drain one live queue

Build `std.fibers` in Lyric. A worker owns a doubly linked list because
completion can remove any live fiber. Use a tail-linked FIFO for runnable
fibers: append at the tail and remove only the head. Neither operation
needs a search. Set the entry before publishing the new fiber. Dispatch
unlinks the head from `runnable` and attaches it to `current` without
removing it from `fibers`. When the invocation finishes, detach current,
destroy the finished fiber and dispatch again. Generated teardown removes
its owning membership. Now third goes behind second, even though main is gone.

Keep that policy in one place. The emitted C entry drives the loop but
asks Lyric which entry to run. Resolve the installed package's helpers by
identity, not a user's spelling or the number assigned to an emitted function.
Keep `active_worker` private to the library; this one-worker implementation
is not a design for sharing a global slot between OS threads. Sequential
clients still call their entry directly. Discover the need for a worker in
lowered code, including a call to `cooperate` with no spawn. Merely loading
the library must not make every client a fiber program.

## Give an invocation a stack

Queue the same function twice. Both entries can name the same code. Now
let each invocation pause halfway through a nested call. Which return
address, local variables and debug trace should the second invocation see?
Certainly not the first one's. Share an immutable entry descriptor for a
zero-argument job, never the saved execution context.

Keep the scheduler on the OS stack. In a fiber program give the initial
invocation of main an 8 MiB reservation and spawned invocations 1 MiB each.
Choose by invocation, not function identity. Adding a spawn to a recursive
program shouldn't immediately cut main's stack down to a child stack.
Allocate on first dispatch, not when publishing a job.

Use the bundled minicoro header for context switching. Ship it with its
license and deploy the private runtime header beside the compiler's library.
Give the native compiler the installed include directory as one argument,
even if its name contains a space. Include the runtime only for fiber clients.

On a downward-growing virtual-memory stack, protect the first full page
**inside** the low end of the stack. Reserve two extra pages to cover
alignment and protection. Guarding below the entire allocation would let
the stack overwrite the context first. Set protection once at creation;
if it fails, destroy the unused context and report failure. An untouched
writable page is not a guard. A sufficiently large frame can skip one
protected page, so don't promise detection of every overflow.

### Hand the context back

1. Take the context from the current fiber, clearing its saved pointer.
   On the way **in**, null means the job hasn't started. Create the stack
   and enter the trampoline; otherwise resume the suspended invocation.
2. Save the scheduler's debug frame head locally and clear it before
   resuming. Around a yield save the fiber's own head in a local on its
   stack and restore it when the yield returns. Restore the scheduler's
   head on return from resume. A trace must never follow another fiber's
   callers or point into a stack that has been freed.
3. Back on the scheduler stack, return a suspended context to Lyric. Only
   a completed context may be destroyed. On the way **out**, null means
   the invocation has finished and there is no stack left to save.
4. In `next_entry`, detach current. Save a suspended context on its fiber.
   If `waiting_on` is absent, append the fiber to the runnable tail. If
   present, leave it parked. Destroy only the completed fiber. Dispatch
   again, even if the sole runnable job is the one that just yielded.

A generator's `yield` supplies a value to a loop during expanded execution.
`cooperate()` instead returns control to the scheduler, even several ordinary
calls deep. It takes no arguments and produces `unit`. No implicit yield
belongs at a loop back edge.

## What can happen while you sleep?

Imagine taking a reference to a row of a shared array and calling a helper
before reading the row. Yesterday the helper just incremented a counter.
Today it sends a message. A sibling can now grow the array while you wait.
The stack comes back exactly as you left it, including the address of a row
that might no longer be there. No two instructions had to run in parallel.

### Find the calls that can pause

Start a worklist with the resolved builtin `cooperate`, not every symbol
with that spelling. Walk each target's `ir_users` backwards. A synchronous
Call or CallInitializer leads to its containing function. Spawn does not:
its target runs later. Calls needed to evaluate the arguments are separate
instructions in the caller, so they already take the right path.

On first discovery link the caller to the instruction that led you there
and enqueue its declaration. Each link leads toward an earlier discovery,
so even mutually recursive helpers give a finite explanation. For a finalizer
follow those links and report `LYC343` at the hook. Otherwise releasing a
last reference during assignment could suspend halfway through destruction.
A finalizer may queue work that suspends later.

Now try `cooperate()` followed by `nosuspend { pause() }` in main, where
`pause` calls `cooperate`. The first call is legal. The second violates the
promise. If you skip every caller already on the worklist you miss that
second call. **Check the site before deduplicating the caller.** Start the
explanation at the offending instruction, then follow the target's witness:
`main -> pause -> cooperate`. For `nosuspend func` the whole body is
restricted, so any witness in that function suffices.

Recognize the modifier both at file scope and in member lookahead. Preserve
the block marker through specialization. Count nesting while lowering:
push the leave task before scheduling the block's work and cleanup. Record
whether a synchronous call is restricted when selecting its target. This
also covers work expanded from another source location, such as an omitted
field initializer. Don't mark the whole enclosing IR region: an inline block
can share it with the legal call before it. No runtime lock is involved.

### Import effects, not stacks

Use the resolved initial entry and each distinct spawn target as possible
sibling bodies. With no spawn leave the list empty. A backlink tells you
whether a body has already joined it. At `cooperate` import each body's
shared effects through the ordinary storage analysis. Include relationship
writes as well as array growth, field changes and possible destruction.
Revisit suspension sites as these summaries grow. A helper declared after
main must be just as visible as one declared before it.

Do not map a sibling's private formals onto `cooperate`: it has no arguments.
Even a shared mutation may cite a private prerequisite. Preserve the shared
effect without trying to look up that nonexistent actual. A private row
can survive suspension. For a threatened shared row expect `LYC326` at the
later use. Finish using it before the pause and select it again afterward
from a surviving owner. Considering possible entries rather than the exact
queue can reject programs safe under one particular schedule.

## Give the job its arguments

Follow the second client in `graders/ch38/parameters.py`. Main starts with
an array containing 7 and a counted ticket numbered 42. It queues work
with `copy items` and the ticket, changes its own element to 9, prints it
and returns. The job pauses once, then prints 7 and 42. Only then should
`released` appear, exactly once. Why do the two arguments need different
preparation? The array needs independent backing. The ticket needs another
reference to the **same** object.

Keep Chapter 37's two orders. Evaluate written inputs once from left to
right, then omitted defaults in declaration order. Arrange the prepared
operands by formal. Until preparation succeeds, keep cleanup with the
caller. If a later input propagates an error with `?`, there is no job to
cancel and the caller still knows how to release the earlier inputs.

* Snapshot scalars. Secure counted handles before later inputs can drop
  the last owner. A counted handle gives shared lifetime, not privacy.
* Reject `var` write-back slots, ordinary nonowning handles and native
  pointers. Check inside records and arrays and check omitted arguments.
  Finding a counted leaf does not prove every other leaf is safe.
* Require a fresh **whole** aggregate or explicit `copy`. A projection into
  a temporary is not the owner of that temporary. The last use of a named
  array is not permission to take it away from the spawning caller.

Avoid taking a caller address both when scheduling the actual and when
forming the final operand. At successful completion transfer the owned
inputs as in aggregate construction, clearing moved sources so statement
cleanup is harmless. Validate the operands and formals together through
simultaneous exhaustion. Recognize Spawn as a consumer of these moves;
don't make ordinary calls accept them.

Emit one allocation per parameterized invocation: an entry descriptor
first, followed by typed fields. Populate it completely before enqueueing.
Putting arguments on the child's stack would force us to allocate that
stack before its first turn. Use a typed runner that accepts the descriptor,
recovers the containing record and calls the target in formal order. For a
borrowed formal pass the address **inside the record**. Keep it alive across
every suspension. After return, release the fields in reverse order and free
the record. Drop their current contents: a writable array formal could have
replaced its backing. The scheduler must not read a freed entry afterward.

## Take a message without copying it

Suppose `items` holds a megabyte of samples. You can send `copy items` and
keep the original. What if you want to give the receiver that allocation
and start filling a new array? Try `messages.send(replace(items, []))`.
The empty array goes into `items` **before** `send` starts. Even if the
channel is already closed, the old array is no longer yours. The failed
send releases its prepared input. There is no rollback of argument effects.

### Exchange an initialized slot

Teach `replace` as a general operation. Select an initialized writable
slot exactly once, using the same place check as a `var` argument. Use
its type to check the incoming value and type the result. In particular,
`[]` gets its element type here. Don't change the shared builtin signature
for the next call.

Follow ordinary assignment through destination selection and preparation.
If the replacement fails, no exchange has occurred. If it succeeds, take
what is in the selected slot **now**, install the prepared value and return
the old one. Don't read the old value before evaluating the replacement:
that evaluation can itself write the slot. It must not invalidate the
selection. For example, `replace(items[i], grow(items))` cannot proceed
if `grow` reallocates the backing behind the selected element (`LYC324`).

Use a value-producing Store. Record old occupancy on the result before
updating the slot's occupancy. Register the result as an owner where its
type requires it. Keep ordinary assignment resultless. Emit a transfer
instead of the usual release of the displaced value. An array taken this
way keeps its spare capacity. This is not an atomic operation between threads.

When adding a built-in, check earlier fixtures for declarations that now
shadow it. Keep the `reset_array` and `reset_counter` helpers in the ownership
tests: their assignments release the old value. Calling `replace` instead
would test a transfer, not the original operation.

### Prepare a private envelope

Check the public argument of `Channel<T>.send` as `T` with the same capture
rules as spawn. Identify the installed channel template through the resolved
specialization. A user's method called `send` must keep its ordinary rules.
Convert the payload to `T`, construct a fresh `Delivery<T>.Message` and
lend the library a writable address of that temporary. Don't take the
address of the caller's array or let callers offer `Closed` as a message.
The library can now take the envelope with `replace`, leaving `Closed` for
caller cleanup. The IR validator must recognize the address of this fresh
enum value without relaxing source rules for `var` arguments.

There is another potential copy at the receiver. Matching normally copies a
payload. A guard can mutate its binding and fail, so moving on the first
pattern test would corrupt the next arm. Mark a transfer only for a direct
flat array binding with unmanaged elements from an owned enum call result
in a committed, unguarded, single-pattern arm. Clear the source field and
set the binding's visible capacity to length, just as a copy would. Unlike
`replace`, this optimization must preserve **copy** semantics. Keep copying
named subjects and tentative guard bindings.

## Settle the offer before waking the caller

Why does one FIFO of pending operations suffice? An arrival takes the
oldest opposite operation immediately. If none exists it can wait behind
others of its own kind. Waiting senders and waiting receivers can never
coexist on this channel.

Start with capacity zero. A waiting sender stores `Message`; a waiting
receiver starts with `Closed`. Link the operation, put the current fiber
on its wait queue, then cooperate. The worker sees `waiting_on` and knows
not to requeue it. To match, hold the oldest operation locally, unlink it,
transfer the message and only then wake its sleeper. Waking removes the
sleep link before appending to the worker's runnable tail.

* Receiver arrived first: install `Message` in its slot. On resumption
  it takes the delivery with `replace`, leaving `Closed`.
* Sender arrived first: take its `Message`, leaving `Closed`. The sender
  knows it succeeded because its slot is empty. No acceptance flag is needed.

Close once. Repeatedly unlink the first pending operation and wake its
sleeper **without changing the slot**. Unmatched receivers see `Closed`;
unmatched senders still have a message and return false. Already matched
operations have left the list. Now explain the opening example again.

### Add bounded storage

Reserve `buffer_size` slots once and push `Closed` until the length equals
that size. Admit enum array elements; no default value of `T` is needed.
Use the length, not the allocator's capacity, as the promised bound.
Start `head` and `used` at zero.

Reject a send after close. Otherwise serve a waiting receiver first. With
room left, put the message at `(head + used) % length` and increment `used`.
Only a full channel makes the sender wait. A receive drains accepted values
before testing for closure. Take the head and advance it modulo length.
If a sender is waiting, the ring was full: the old head is exactly the new
tail. Fill that slot from the oldest offer, leave `used` unchanged and wake
the sender. Otherwise decrement `used`. Neither modulo runs at zero capacity.
With an empty buffer fall back to rendezvous, closure or waiting.

Finally, when dispatch finds no runnable fiber, ask whether the worker
still owns any. If not, clear `active_worker`, destroy the worker and finish.
Otherwise report fatal deadlock `LYR018` from the entry site. An assertion
would silently lose this check under `--unsafe`. This conclusion depends on
one worker and no external event source capable of waking a sleeper.

## Exercises

From the repository root, set `compiler` to the absolute path of your
rebuilt native compiler. Keep the matching `stdlib` beside it. Use Python 3
and a local C toolchain. Run these retained checks as you build each part:

```sh
compiler=/absolute/path/to/lyric
python3 graders/ch38/spawn.py "$compiler"
python3 graders/ch38/completion.py "$compiler"
python3 graders/ch38/cooperate.py "$compiler"
python3 graders/ch38/parameters.py "$compiler"
python3 graders/ch38/channels.py "$compiler"
```

1. Preserve the call tree and reject unsupported captures and result types
   at their source sites. A blanket refusal at `spawn` does not count.
2. Drain the live FIFO. Require `main`, `first`, `second`, `third`, in order.
3. Alternate the counters. Explain why a private row survives but a shared
   row threatened by a sibling does not. Trace a rejected finalizer through
   its helpers. A queued call must not inherit this restriction on its body.
4. Keep the named and defaulted inputs and the ticket alive independently
   of main. Check both output order and the single final release.
5. Exercise both rendezvous orders, a full ring, closing before resumption,
   managed enum cleanup and the lone blocked receiver. A crash or hang is
   not the required deadlock diagnostic.

Each script must exit zero. Read the public fixtures for exact streams,
diagnostic positions and artifact checks. These five checks supplement,
not replace, the earlier retained checks. `cooperate.py` also checks
`nosuspend` on a function and a block. Reject a protected call even after
a legal pause. Allow a queued child to pause, but reject a suspending
argument evaluated now. Compare `Reading()` with `Reading(7)`: only the
first runs the suspending field initializer. Require `LYC343` at the marked
site with the specified call path, exit 1 and no C for each refusal.

## Take it for a Spin

Use the same shell and compiler setting. From the repository root, run the
opening example twice. This creates only local temporary files and runs
two short programs. No network or credentials are needed.

```sh
(
  set -eu
  d=$(mktemp -d)
  trap 'rm -rf "$d"' EXIT
  chapter=book/chapter-38.md
  awk '/^```lyric$/{p=1;next} /^```$/{if(p)exit} p' \
    "$chapter" > "$d/offer.ly"
  "$compiler" "$d/offer.ly" -o "$d/offer"
  "$d/offer"
  sed 's/Channel<i32>()/Channel<i32>(1u64)/' \
    "$d/offer.ly" > "$d/one.ly"
  "$compiler" "$d/one.ly" -o "$d/one"
  "$d/one"
)
```

The first run prints `7`, `true`, `false` on separate lines. Now one slot
changes **both** senders' stories. The first leaves 7 in the slot and prints
`true` immediately. The second waits. Main takes 7, refills the slot with 8
and prints `7`. Closing cannot undo that refill. The second sender prints
`true`, even though nobody ever reads 8. Acceptance promises that the
channel took responsibility for the value, not that a consumer processed it.
