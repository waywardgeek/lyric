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

    func show_path(self)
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
    func connect(self, source: Net)
}
relation relations.OneToOne<Net:driver, Gate:output> owns
relation relations.TailLinked<Gate:inputs, Pin:gate> owns
relation relations.DoublyLinkedList<Net:loads, Pin:net> refs

class Circuit {
    func Circuit(self) {}
    func read(self, name: Sym, delay: u64, const inputs: [Sym]) -> bool
    func report(self, name: Sym)
}
relation relations.HashIndex<Circuit:nets, Net:circuit, Sym> owns
