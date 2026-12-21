package desk

enum Memory { NewDesk; Saved(digit: u8) }

func save(const path: [u8], digit: u8) -> Status {
    if digit > 9 { return Status.error(StatusCode.OutOfRange, "not a digit") }
    let file = std.io.create_file(path)?
    let progress = file.write_all([digit])
    let closed = file.close()
    progress.status?
    assert(progress.written == 1)
    return closed
}

func read_digit(file: std.io.File) -> Result<Memory> {
    var buf = [255u8]
    if file.read(buf)? == 0 || buf[0] > 9 {
        return Status.error(StatusCode.DataLoss, "missing or bad digit")
    }
    let digit = buf[0]
    if file.read(buf)? != 0 {
        return Status.error(StatusCode.DataLoss, "extra byte")
    }
    return Memory.Saved(digit)
}

func load(const path: [u8]) -> Result<Memory> {
    match std.io.open_file(path) {
        Err(s) if s.code() is NotFound => { return Memory.NewDesk }
        Err(s) => { return Status.error(s.code(), f"open {path}: {s.message()}") }
        Ok(file) => {
            let answer = read_digit(file)
            let closed = file.close()
            let memory = answer?
            closed?
            return memory
        }
    }
}

func main() {
    let before = load("digit")
    println(before)
    assert(before is Ok)
    println(save("digit", 0).code())
    println(save("digit", 7).code())
    match load("digit") {
        Ok(Saved(n)) => { assert(n == 0); println(f"saved {n}") }
        Ok(NewDesk) => { println("lost file") }
        Err(s) => { println(s.message()) }
    }
}
