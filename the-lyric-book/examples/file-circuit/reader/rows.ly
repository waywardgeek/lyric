package circuit
import "common"

class Circuit {
    private func wire(self, name: Sym) -> Net {
        let found = self.nets.get(name)
        if found != null { return found! }
        let fresh = Net(name)
        let added = self.nets.try_insert(fresh, name)
        assert(added)
        return fresh
    }
}

func Circuit.read(self, name: Sym, delay: u64, const inputs: [Sym]) -> bool {
    let output = self.wire(name)
    if output.driver.child != null { return false }
    let gate = Gate(output, delay)
    for key in inputs {
        let pin = Pin(gate, self.wire(key))
    }
    return true
}
