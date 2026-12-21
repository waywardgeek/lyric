package circuit
import "common"

class Net {
    private func path(self) {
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

func Net.show_path(self) {
    self.path()
    println(f": {self.arrival}")
}
