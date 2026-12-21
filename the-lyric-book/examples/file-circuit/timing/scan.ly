package circuit
import "common"

class Net {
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
}

class Circuit {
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
        target.show_path()
    }
}

func Circuit.report(self, name: Sym) {
    self.scan(self.nets.get(name)!)
    for n in self.nets() { n.clear() }
}
