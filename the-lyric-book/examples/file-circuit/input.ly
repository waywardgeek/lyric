package circuit
import "common"

func word(const line: [u8], var i: u64) -> [u8] {
    while i < len(line) && line[i] == ' ' { i += 1 }
    var token: [u8] = []
    while i < len(line) && line[i] != ' ' {
        token.push(line[i])
        i += 1
    }
    return copy token
}

func row(c: Circuit, const line: [u8]) -> bool {
    var i = 0u64
    let name = word(line, i)
    let digits = word(line, i)
    if len(name) == 0 || len(digits) == 0 || len(digits) > 9 { return false }
    var delay = 0u64
    for d in digits {
        if d < '0' || d > '9' { return false }
        delay = delay * 10u64 + ((d - '0') as u64)
    }
    var inputs: [Sym] = []
    do {
        let key = word(line, i)
    } while len(key) != 0 {
        inputs.push(std.sym(key))
    }
    return c.read(std.sym(name), delay, inputs)
}

func load(c: Circuit, file: std.io.File) -> bool {
    var buffer: [u8] = []
    buffer.resize(256)
    var line: [u8] = []
    var number = 1u64
    while true {
        match file.read(buffer) {
            Err(e) => { println(f"read: {e.message()}"); return false }
            Ok(count) => {
                if count == 0 && len(line) == 0 { return true }
                var i = 0u64
                while i < count || count == 0 {
                    if count == 0 || buffer[i] == 10u8 {
                        if number > 1024 || !row(c, line) {
                            println(f"bad row {number}")
                            return false
                        }
                        if count == 0 { return true }
                        line.truncate(0)
                        number += 1
                    } else {
                        let b = buffer[i]
                        if b < 32u8 || b > 126u8 || len(line) == 1024 {
                            println(f"bad byte on row {number}")
                            return false
                        }
                        line.push(b)
                    }
                    i += 1
                }
            }
        }
    }
    return false
}
