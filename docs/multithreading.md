# Multithreading in Lyric: a design proposal

**Our aspiration: the programmer partitions the problem. Lyric partitions the memory.**

Bill Cox’s place-and-route example starts with a hierarchical netlist. Flatten
it, then group the instances by rectangle on the die. Fix the crossing
points of nets at the boundaries and give each rectangle ports at those
points. Now each rectangle has a netlist that can be placed and routed
independently. The hierarchy that matters is the one the programmer just
built for this algorithm, not the one the reader found in the input file.

We want Lyric to follow that choice without asking the programmer to
write a second description of the partition for the allocator. Here is
one possible design, not a language rule or an implemented feature.

## Zero is shared. Workers get numbers starting at one.

Imagine an indexed array of records for each class. Reserve a large sparse
virtual address range with one common base. Use the high bits of an index
for the worker number and the low bits for a local slot. Reserve the whole
index zero for null. With SoA, use the same full index in each property
array. Neither layout needs a worker lookup to address a field. Give each
worker separate pages, allocation cursors and free lists. The bit budget,
address space and cost of sparsely populated pages need investigation.

During parallel execution, treat the main thread’s range, prefix zero, as
shared. Everyone, including the main thread, must lock shared mutable data
before obtaining a reference and through its last use. Protect the whole
operation, including lifetime and conflicting updates. A lifetime lock
alone does not do both.

Suppose two compiler workers each need to walk every piece of the same
formatting expression. If they share one bookmark, the first worker takes
piece one and the second takes piece two. A mutex around each advance
prevents a race, but neither worker gets the whole expression. Give each
walk its own bookmark.

Worker seven alone may use its private range. Aim for ordinary single-threaded
loads, stores, allocation and reclamation there, without locks or atomic
counts. No other worker may follow a handle into that range. Check isolation
at the work boundary where possible, not on every field access. The prefix
locates storage; it cannot prove that a call, a backlink update or a finalizer
will touch only private data.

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
   next job. Keep private results inaccessible to other threads until the
   workers join. After the join the main thread can use all ranges directly.
   Leave the data in place. Prefer the same worker next time; assigning the
   job to another worker requires a safe transfer, not just a queue change.

The hard question is whether we can establish that boundary cheaply. An
outside users list pointing to one instance, a live local handle or a native
pointer can defeat relocation. Even reading a shared cell definition may
involve a hidden reference-count update. Account for every such effect or
refuse the private path. A whole-design scan or a stop of all workers for
each small netlist would defeat the idea. We want to pay for segregation
one job at a time, only where the work that follows justifies it.
