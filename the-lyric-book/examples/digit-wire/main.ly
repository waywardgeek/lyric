package digits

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

    func field_sum(self) -> u64 {
        var total = 0u64
        do {
            let b = self.read()
        } while b != 255 {
            total += b
        }
        return total
    }
}

func main() {
    var input = Reader([2u8, 1, 255, 255, 9, 255])
    while input.more() {
        let sum = input.field_sum()
        println(f"sum {sum}, next byte at {input.pos}")
    }
}
