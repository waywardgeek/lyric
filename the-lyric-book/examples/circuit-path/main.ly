package circuit

alias std.relations as relations

enum Visit { New; Active; Done }

class Net {
    name: Sym
    // Timing scratch. Arrival is valid only while Done.
    visit: Visit
    arrival: u64

    func Net(self, name: Sym) {
        self.name = name
        self.visit = Visit.New
        self.arrival = 0u64
    }
    pub func get_hash(self) -> u64 { return self.name.get_hash() }
    pub func key_equals(self, key: Sym) -> bool { return self.name == key }

    func clear(self) {
        self.visit = Visit.New
        self.arrival = 0u64
    }

    func time(self) -> bool {
        if self.visit is Done { return true }
        if self.visit is Active {
            println(f"loop at {self.name.get_name()}")
            return false
        }
        self.visit = Visit.Active
        let gate = self.driver.child!
        var latest = 0u64
        for pin in gate.inputs() {
            let source = pin.net.parent!
            if !source.time() { return false }
            if source.arrival > latest { latest = source.arrival }
        }
        self.arrival = latest + gate.delay
        self.visit = Visit.Done
        return true
    }

    func path(self) {
        let gate = self.driver.child!
        for pin in gate.inputs() {
            let source = pin.net.parent!
            if source.arrival + gate.delay == self.arrival {
                source.path()
                print(" -> ")
                print(self.name.get_name())
                return
            }
        }
        print(self.name.get_name())
    }
}

class Gate {
    delay: u64
    func Gate(self, output: Net, delay: u64) {
        self.delay = delay
        output.driver.insert(self)
    }
}
class Pin {
    func Pin(self, gate: Gate, source: Net) {
        gate.inputs.append(self)
        source.loads.append(self)
    }
    func connect(self, source: Net) {
        self.net.parent!.loads.remove(self)
        source.loads.append(self)
    }
}
relation relations.OneToOne<Net:driver, Gate:output> owns
relation relations.TailLinked<Gate:inputs, Pin:gate> owns
relation relations.DoublyLinkedList<Net:loads, Pin:net> refs

class Circuit {
    func Circuit(self) {}

    private func wire(self, name: Sym) -> Net {
        let found = self.nets.get(name)
        if found != null { return found! }
        let fresh = Net(name)
        let added = self.nets.try_insert(fresh, name)
        assert(added)
        return fresh
    }

    func read(self, name: Sym, delay: u64, const inputs: [Sym]) -> bool {
        let output = self.wire(name)
        if output.driver.child != null { return false }
        let gate = Gate(output, delay)
        for key in inputs {
            let pin = Pin(gate, self.wire(key))
        }
        return true
    }

    private func scan(self, target: Net) {
        var ready = true
        for n in self.nets() {
            if n.driver.child == null {
                println(f"undriven {n.name.get_name()}")
                ready = false
            }
        }
        if !ready { return }
        if !target.time() { return }
        for n in self.nets() {
            if !n.time() { return }
        }
        target.path()
        println(f": {target.arrival}")
    }

    func report(self, name: Sym) {
        self.scan(self.nets.get(name)!)
        for n in self.nets() { n.clear() }
    }
}
relation relations.HashIndex<Circuit:nets, Net:circuit, Sym> owns

func main() {
    let c = Circuit()
    let a = c.read(`out`, 2u64, [`left`, `right`])
    let b = c.read(`left`, 3u64, [`stem`])
    let d = c.read(`right`, 5u64, [`stem`])
    let e = c.read(`stem`, 4u64, [`start`])
    assert(a && b && d && e)
    c.report(`out`)

    let supplied = c.read(`start`, 0u64, [])
    let duplicate = c.read(`start`, 99u64, [`extra`])
    assert(supplied && !duplicate && c.nets.get(`extra`) == null)
    c.report(`out`)

    let stem = c.nets.get(`stem`)!
    let output = c.nets.get(`out`)!
    let right = c.nets.get(`right`)!.driver.child!
    let pin = right.inputs.first!
    assert(stem.loads.get_count() == 2u32)
    pin.connect(output)
    assert(stem.loads.get_count() == 1u32 && output.loads.first == pin)
    c.report(`out`)

    pin.connect(c.nets.get(`start`)!)
    assert(output.loads.first == null && right.inputs.first == pin)
    c.report(`out`)
    c.destroy()
}
