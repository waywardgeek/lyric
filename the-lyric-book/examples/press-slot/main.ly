package main

class Press { func Press(self) {} }
class Job { func Job(self) {} }
class Proof {
    func Proof(self) {}
    final func finish(self) { println("discard proof") }
}

relation Slot<Press:current, Job:press> refs
relation Slot<Job:proof, Proof:job> owns

func main() {
    let machine = Press()
    let order = Job()
    machine.current.insert(order)
    assert(machine.current.child == order && order.press.parent == machine)
    machine.destroy()
    assert(order.press.parent == null)
    println("job waiting")
    let sheet = Proof()
    order.proof.insert(sheet)
    assert(sheet.job.parent == order && order.proof.child == sheet)
    order.destroy()
    println("job gone")
}
