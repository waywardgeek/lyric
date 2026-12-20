package std.fibers

alias std.relations as relations

// Dispatch changes scheduling links, never ownership. A waiting fiber can
// keep the worker alive even when there is nothing runnable.
relation relations.DoublyLinkedList<Worker:fibers, Fiber:worker> owns
relation relations.TailLinked<Worker:runnable, Fiber:ready_on> refs
relation relations.OneToOne<Worker:current, Fiber:running_on> refs

// A fiber waits on at most one operation. The worker remains its owner.
relation relations.TailLinked<WaitQueue:sleepers, Fiber:waiting_on> refs

value class WaitQueue {
    func WaitQueue(self) {}

    // Match or close the oldest pending operation before waking its fiber.
    func wake_first(self) {
        let fiber = self.sleepers.first!
        self.sleepers.remove(fiber)
        fiber.worker.parent!.runnable.append(fiber)
    }
}

// Static entry or invocation record, never a pointer into the spawning frame.
extern "C" opaque FiberEntry
extern "C" opaque FiberContext

class Fiber {
    entry: ptr<FiberEntry>
    // Only a suspended fiber holds a saved stack.
    context: ptr<FiberContext>

    func Fiber(self, owner: Worker, entry: ptr<FiberEntry>) {
        self.entry = entry
        self.context = null
        owner.fibers.append(self)
        owner.runnable.append(self)
    }
}

class Worker {
    func Worker(self) {}

    // Select from the live queue, including work added since main returned.
    func dispatch(self) -> bool {
        assert(self.current.child == null)
        let next = self.runnable.first
        if next == null {
            return false
        }
        self.runnable.remove(next!)
        self.current.insert(next!)
        return true
    }

    // Only after returning to the scheduler stack. Generated teardown
    // detaches the fiber from both current and the owning list.
    func finish_current(self) {
        self.current.child!.destroy()
    }

    func finished(self) -> bool {
        return self.fibers.first == null
    }
}

// Single worker only. This binding must become thread-local before parallel dispatch.
var active_worker: Worker?

func start_worker(entry: ptr<FiberEntry>) {
    let worker = Worker()
    active_worker = worker
    Fiber(worker, entry)
    let started = worker.dispatch()
    assert(started)
}

func enqueue(entry: ptr<FiberEntry>) {
    Fiber(active_worker!, entry)
}

// Transfer the saved stack to the scheduler before it can be freed.
// A null context means first dispatch, not completion.
func take_context() -> ptr<FiberContext> {
    let fiber = active_worker!.current.child!
    let context = fiber.context
    fiber.context = null
    return context
}

// Back on the scheduler stack. Only completion releases the native stack.
func next_entry(suspended: ptr<FiberContext>) -> ptr<FiberEntry> {
    let worker = active_worker!
    if suspended == null {
        worker.finish_current()
    } else {
        let fiber = worker.current.child!
        fiber.context = suspended
        worker.current.remove(fiber)
        // A voluntary yield rejoins the FIFO. A channel wait does not.
        if fiber.waiting_on.parent == null {
            worker.runnable.append(fiber)
        }
    }
    if worker.dispatch() {
        return worker.current.child!.entry
    }
    return null
}

// No runnable fiber remains. Only a worker with no live fibers may exit.
func finish_worker() -> bool {
    let worker = active_worker!
    if !worker.finished() {
        return false
    }
    active_worker = null
    worker.destroy()
    return true
}


pub enum Delivery<T> { Closed; Message(value: T) }

// A parked call and its channel membership each retain the operation.
// A sender offers Message; a receiver waits with an empty (Closed) slot.
value class Pending<T> {
    slot: Delivery<T>
    wait: WaitQueue

    func Pending(self) {
        self.slot = Delivery<T>.Closed
        self.wait = WaitQueue()
    }

    func park(self) {
        self.wait.sleepers.append(active_worker!.current.child!)
        cooperate()
    }
}

// Opposites match immediately, so every waiter in this FIFO is on the same side.
relation<T> relations.TailLinked<Channel<T>:pending, Pending<T>:channel> refs

pub value class Channel<T> {
    closed: bool

    // Accepted messages belong to the channel. Pending offers do not.
    buffer: [Delivery<T>]
    head: u64
    used: u64

    pub func Channel(self, buffer_size: u64 = 0u64) {
        self.closed = false
        self.buffer = []
        self.head = 0u64
        self.used = 0u64
        self.buffer.reserve(buffer_size)
        while len(self.buffer) < buffer_size {
            self.buffer.push(Delivery<T>.Closed)
        }
    }

    // The compiler prepares a fresh Message for send(value: T). Only the
    // private delivery slot is writable, never the caller's original variable.
    pub func send(self, var message: Delivery<T>) -> bool {
        if self.closed {
            return false
        }
        let first = self.pending.first
        if first != null && first!.slot is Closed {
            let receiver = first!
            self.pending.remove(receiver)
            receiver.slot = replace(message, Delivery<T>.Closed)
            receiver.wait.wake_first()
            return true
        }
        if self.used < len(self.buffer) {
            let tail = (self.head + self.used) % len(self.buffer)
            self.buffer[tail] = replace(message, Delivery<T>.Closed)
            self.used = self.used + 1u64
            return true
        }
        let sender = Pending<T>()
        sender.slot = replace(message, Delivery<T>.Closed)
        self.pending.append(sender)
        sender.park()
        // A match emptied the slot. Closure alone leaves the offer intact.
        return sender.slot is Closed
    }

    pub func receive(self) -> Delivery<T> {
        // Drain accepted messages even after close. A waiting sender implies
        // a full ring, so the vacated head is exactly the new tail.
        if self.used != 0u64 {
            let index = self.head
            let delivery = replace(self.buffer[index], Delivery<T>.Closed)
            self.head = (index + 1u64) % len(self.buffer)
            if self.pending.first != null {
                let offer = self.pending.first!
                self.pending.remove(offer)
                self.buffer[index] = replace(offer.slot, Delivery<T>.Closed)
                offer.wait.wake_first()
            } else {
                self.used = self.used - 1u64
            }
            return delivery
        }
        if self.closed {
            return Delivery<T>.Closed
        }
        let first = self.pending.first
        if first != null && first!.slot is Message {
            let sender = first!
            self.pending.remove(sender)
            let result = replace(sender.slot, Delivery<T>.Closed)
            sender.wait.wake_first()
            return result
        }
        let receiver = Pending<T>()
        self.pending.append(receiver)
        receiver.park()
        return replace(receiver.slot, Delivery<T>.Closed)
    }

    pub func close(self) {
        self.closed = true
        while self.pending.first != null {
            let op = self.pending.first!
            self.pending.remove(op)
            op.wait.wake_first()
        }
    }
}
