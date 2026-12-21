alias std.io as io

func pump(src: io.File, dst: io.File, var total: u64) -> Status {
    var block: [u8] = []
    do {
        block.resize(4)
        let n = src.read(block)?
    } while n != 0u64 {
        block.truncate(n)
        let step = dst.write_all(block)
        total += step.written
        step.status?
    }
}

func deliver(src: io.File, const path: [u8], var total: u64) -> Status {
    let dst = io.create_file(path)?
    let sent = pump(src, dst, total)
    let closed = dst.close()
    sent?
    return closed
}

func duplicate_file(const source: [u8], const target: [u8], var total: u64) -> Status {
    total = 0u64
    let src = io.open_file(source)?
    let sent = deliver(src, target, total)
    let closed = src.close()
    sent?
    return closed
}

func inspect(file: io.File, const expected: [u8]) -> Status {
    var byte = [0u8]
    for b in expected {
        let n = file.read(byte)?
        assert(n == 1u64 && byte[0] == b)
    }
    let extra = file.read(byte)?
    assert(extra == 0u64)
}

func trial() -> Status {
    let data = [65u8, 0u8, 255u8, 66u8, 67u8]
    let out = io.create_file("original")?
    let made = out.write_all(data)
    let closed = out.close()
    made.status?
    closed?
    var total = 0u64
    duplicate_file("original", "duplicate", total)?
    println(f"{total} bytes")
    let again = duplicate_file("original", "duplicate", total)
    println(f"{again.code()}, {total} bytes")
    let check = io.open_file("duplicate")?
    let result = inspect(check, data)
    let done = check.close()
    result?
    return done
}

func main() { println(trial().code()) }
