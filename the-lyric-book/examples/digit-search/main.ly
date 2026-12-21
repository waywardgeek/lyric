package digits

func start() -> u8 {
    println("separator requested")
    return 255
}

struct Reader {
    data: [u8]
    pos: u64 = 0

    func more(const self: Reader) -> bool {
        return self.pos < len(self.data)
    }

    func read(self) -> u8 {
        let b = self.data[self.pos]
        self.pos = self.pos + 1
        return b
    }
}

func field(input: Reader, stop: u8) -> gen u8 {
    while input.more() {
        let b = input.read()
        if b == stop { return }
        yield b
        println(f"resumed after {b}")
    }
}

func bad(input: Reader) -> bool {
    for digit in field(input, start()) {
        println(f"inspect {digit}")
        if digit > 9 { return true }
    }
    println("end of field")
    return false
}

func main() {
    var wire = Reader([2u8, 1, 255, 3, 17, 4, 255])
    println(bad(wire))
    println(wire.pos)
    println(bad(wire))
    println(wire.pos)
}
