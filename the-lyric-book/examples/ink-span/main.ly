package ink

struct Span {
    at: u64
    past: u64

    func width(const self: Span) -> u64 {
        return self.past - self.at
    }

    func underline(const self: Span, const line: [u8]) {
        println(line)
        var i = 0u64
        while i < self.at { print(" "); i += 1 }
        while i < self.past { print("^"); i += 1 }
        println("")
    }
}

func next(const line: [u8], var i: u64) -> Span {
    while i < len(line) && line[i] == ' ' { i += 1 }
    let start = i
    while i < len(line) && line[i] != ' ' { i += 1 }
    return Span(start, i)
}

func main() {
    let line = "12  0034   5"
    var i = 0u64
    let first = next(line, i)
    let second = next(line, i)
    let third = next(line, i)
    println(f"{first.width()} {second.width()} {third.at - second.at}")
    second.underline(line)
    println(next(line, i).width())
}
