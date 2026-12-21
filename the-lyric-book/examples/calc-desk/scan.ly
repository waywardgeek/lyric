package main

const LIMIT: i64 = 2147483647

enum Kind {
    Number(value: i64)
    Name(slot: u8)
    Mark(ch: u8)
    Large
    End
}

struct Token {
    at: u64
    kind: Kind
}

func digit(c: u8) -> bool {
    return c >= '0' && c <= '9'
}

func scan(const line: [u8]) -> [Token] {
    var tape: [Token] = []
    var i = 0u64
    while i < len(line) {
        let start = i
        let c = line[i]
        if digit(c) {
            var n = 0i64
            while i < len(line) && digit(line[i]) {
                if n <= LIMIT { n = 10 * n + (line[i] - '0') }
                i += 1
            }
            if n > LIMIT {
                tape.push(Token(start, Kind.Large))
            } else {
                tape.push(Token(start, Kind.Number(n)))
            }
        } else {
            if c >= 'a' && c <= 'z' {
                tape.push(Token(start, Kind.Name(c - 'a')))
            } else if c != ' ' {
                tape.push(Token(start, Kind.Mark(c)))
            }
            i += 1
        }
    }
    tape.push(Token(i, Kind.End))
    return tape
}
