# Chapter 38 relationship inventory

Each row names one forward edge. The reverse role is part of that same relationship, not a second edge.

## ch38-worker.dot

- `relation relations.DoublyLinkedList<Worker:fibers, Fiber:worker> owns`
- `relation relations.TailLinked<Worker:runnable, Fiber:ready_on> refs`
- `relation relations.OneToOne<Worker:current, Fiber:running_on> refs`
- `relation relations.TailLinked<WaitQueue:sleepers, Fiber:waiting_on> refs`
- `relation<T> relations.TailLinked<Channel<T>:pending, Pending<T>:channel> refs`
- Stored field on `Pending`: `wait: WaitQueue`.
- Stored field on `Pending`: `slot: Delivery<T>`.
- Stored field on `Channel`: `buffer: [Delivery<T>]`.

## ch38-effects.dot

- `relation relations.LinkedList<IrProgram:fiber_entries, IrFunction:fiber_program> refs`
- `relation relations.OneToOne<IrFunction:suspension, IrNode:suspending_body> refs`

The worker owns the ordinary fibers. Neither ready, current nor sleeping membership retains one. Pending operations are counted: the channel membership and the sleeping caller each keep the operation alive. Its wait field holds a counted queue. Delivery slots contain values, not links back to their holders.

The program borrows possible entry functions; each function borrows one suspension witness from its own instructions. Native entry and context pointers are runtime resources, not Lyric object memberships.
