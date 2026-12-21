package main
alias std.relations as relations

const WIDTH: u32 = 64u32
const ROWS: u32 = 2048u32
const INDEXED: bool = false

class Circuit {
    func Circuit(self) {}
}
class Net {
    arrival: u64
    func Net(self, c: Circuit, time: u64) {
        self.arrival = time
        c.nets.append(self)
    }
}
class Pin {
    func Pin(self, gate: Gate, source: Net) {
        gate.inputs.append(self)
        source.loads.append(self)
    }
    func arrival(self) -> u64 { return self.net.parent!.arrival }
}
class Gate {
    delay: u64
    func Gate(self, output: Net, delay: u64) {
        self.delay = delay
        output.driver.insert(self)
    }

    func by_number(self) -> u64 {
        let n = self.inputs.get_count()
        var latest = 0u64
        var i = 0u32
        while i < n {
            let t = self.inputs.get_at(i).arrival()
            if t > latest { latest = t }
            i += 1u32
        }
        return latest + self.delay
    }

    func by_link(self) -> u64 {
        var latest = 0u64
        for pin in self.inputs() {
            let t = pin.arrival()
            if t > latest { latest = t }
        }
        return latest + self.delay
    }
}
relation relations.TailLinked<Circuit:nets, Net:circuit> owns
relation relations.OneToOne<Net:driver, Gate:output> owns
relation relations.TailLinked<Gate:inputs, Pin:gate> owns
relation relations.DoublyLinkedList<Net:loads, Pin:net> refs

func main() {
    let c = Circuit()
    let early = Net(c, 3u64)
    let late = Net(c, 11u64)
    var row = 0u32
    while row < ROWS {
        let output = Net(c, 0u64)
        let gate = Gate(output, row as u64)
        var i = 0u32
        while i < WIDTH {
            let source = if i == row % WIDTH { late } else { early }
            let pin = Pin(gate, source)
            i += 1u32
        }
        row += 1u32
    }

    for net in c.nets() {
        if net.driver.child != null {
            let gate = net.driver.child!
            net.arrival = if INDEXED { gate.by_number() } else { gate.by_link() }
        }
    }

    var count = 0u64
    var total = 0u64
    for net in c.nets() {
        if net.driver.child != null {
            assert(net.arrival == 11u64 + count)
            total += net.arrival
            count += 1u64
        }
    }
    assert(count == (ROWS as u64))
    println((count, total))
    c.destroy()
}
