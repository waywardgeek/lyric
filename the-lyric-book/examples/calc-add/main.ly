package adding

enum Token {
    Number(value: i64)
    Mark(ch: u8)
    End
}

func digit(c: u8) -> bool {
    return c >= '0' && c <= '9'
}

func scan(const line: [u8], var i: u64) -> Token {
    while i < len(line) && line[i] == ' ' { i += 1 }
    if i == len(line) { return Token.End }
    if !digit(line[i]) {
        let ch = line[i]
        i += 1
        return Token.Mark(ch)
    }
    var n = 0i64
    while i < len(line) && digit(line[i]) {
        n = 10 * n + (line[i] - '0')
        i += 1
    }
    return Token.Number(n)
}

func add(const line: [u8]) {
    var i = 0u64
    var sum = 0i64
    var need_number = true
    while true {
        match scan(line, i) {
            Number(n) if need_number => {
                sum += n
                need_number = false
            }
            Mark(ch) if !need_number && ch == '+' => {
                need_number = true
            }
            End if !need_number => {
                println(sum)
                return
            }
            _ => {
                println(f"error at byte {i}")
                return
            }
        }
    }
}

func main() {
    add("12 + 0034")
    add("12  0034")
    add("12 +")
}
