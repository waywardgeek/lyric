package ink

struct Span { at: u64; past: u64 }

enum Kind {
    Number(value: i64)
    Name(slot: u8)
    Mark(ch: u8)
    Large
    End
}

struct Token {
    where_seen: Span
    kind: Kind

    func report(const self: Token, const line: [u8]) {
        let s = self.where_seen
        print(f"{s.at}: ")
        match self.kind {
            Number(n) => { println(f"number {n}") }
            Name(k) => { println(f"slot {k}") }
            Mark(c) if c == '+' => { println("plus") }
            Mark(c) => { println(f"mark {c}") }
            Large => {
                print("too big: ")
                var i = s.at
                while i < s.past { print([line[i]]); i += 1 }
                println("")
            }
            End => { println("end") }
        }
    }
}

func main() {
    let line = "a+0034$9999999999"
    let tape = [Token(Span(0, 1), Kind.Name(0)),
                Token(Span(1, 2), Kind.Mark('+')),
                Token(Span(2, 6), Kind.Number(34)),
                Token(Span(6, 7), Kind.Mark('$')),
                Token(Span(7, 17), Kind.Large),
                Token(Span(17, 17), Kind.End)]
    for t in tape { t.report(line) }
    println(tape[5].kind is End)
}
