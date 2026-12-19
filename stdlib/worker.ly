package std.fibers

alias std.relations as relations

// Dispatch changes scheduling links, never ownership. A waiting fiber can
// keep the worker alive even when there is nothing runnable.
relation relations.DoublyLinkedList<Worker:fibers, Fiber:worker> owns
relation relations.TailLinked<Worker:runnable, Fiber:ready_on> refs
relation relations.OneToOne<Worker:current, Fiber:running_on> refs

// Shared immutable code descriptor, not a pointer into the spawning frame.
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

func start_worker(entry: ptr<FiberEntry>) -> Worker {
    let worker = Worker()
    Fiber(worker, entry)
    let started = worker.dispatch()
    assert(started)
    return worker
}

func enqueue(worker: Worker, entry: ptr<FiberEntry>) {
    Fiber(worker, entry)
}

// Transfer the saved stack to the scheduler before it can be freed.
// A null context means first dispatch, not completion.
func take_context(worker: Worker) -> ptr<FiberContext> {
    let fiber = worker.current.child!
    let context = fiber.context
    fiber.context = null
    return context
}

// Back on the scheduler stack. Only completion releases the native stack.
func next_entry(worker: Worker, suspended: ptr<FiberContext>) -> ptr<FiberEntry> {
    if suspended == null {
        worker.finish_current()
    } else {
        let fiber = worker.current.child!
        fiber.context = suspended
        worker.current.remove(fiber)
        worker.runnable.append(fiber)
    }
    if worker.dispatch() {
        return worker.current.child!.entry
    }
    assert(worker.finished())
    worker.destroy()
    return null
}
