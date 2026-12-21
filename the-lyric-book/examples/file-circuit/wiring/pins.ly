package circuit
import "common"

func Pin.connect(self, source: Net) {
    self.net.parent!.loads.remove(self)
    source.loads.append(self)
}
