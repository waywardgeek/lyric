alias std.io as io

func trial() -> Status {
    let f = io.create_file("stamp")?
    let other = f
    let sent = f.write_all("X")
    let closed = other.close()
    sent.status?
    closed?
    assert(sent.written == 1u64)
    f.close()?
    let late = f.write_all("Y")
    assert(late.written == 0u64)
    assert(late.status.code() is StatusCode.FailedPrecondition)
    match io.create_file("stamp") {
        Ok(unexpected) => { assert(false) }
        Err(s) => { assert(s.code() is StatusCode.AlreadyExists) }
    }
    let input = io.open_file("stamp")?
    var b = [0u8]
    let n = input.read(b)?
    assert(n == 1u64)
    assert(b[0] == 'X')
    let tail = input.read(b)?
    assert(tail == 0u64)
    input.close()?
    println(f"closed twice; stamp still contains {b}")
}

func main() {
    let result = trial()
    assert(result.is_ok())
}
