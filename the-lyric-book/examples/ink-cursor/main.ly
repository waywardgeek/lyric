package ink

struct Cursor {
    byte: u64 = 0
    line: u64 = 1

    func advance(self, ch: u8) {
        self.byte = self.byte + 1
        if ch == '\n' { self.line = self.line + 1 }
    }
}

func main() {
    var here = Cursor()
    let view = here
    let saved = copy here
    for ch in "7\n" { here.advance(ch) }
    println(view)
    println(saved)
    here = Cursor { line: 9, byte: 42 }
    println(view)
}
