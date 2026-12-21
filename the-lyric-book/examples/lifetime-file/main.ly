package press

func report() -> Status {
    let file = std.io.create_file("score.txt")?
    {
        let writer = file
        let a = writer.write_all("A")
        assert(a.status.is_ok() && a.written == 1u64)
    }
    let b = file.write_all("B")
    assert(b.status.is_ok() && b.written == 1u64)
    let other = file
    let closed = other.close()
    if !closed.is_ok() { return closed }
    let late = file.write_all("C")
    assert(late.status.code() is FailedPrecondition)
    println(f"late bytes: {late.written}")

    let reader = std.io.open_file("score.txt")?
    var byte = [0u8]
    var text: [u8] = []
    while reader.read(byte)? != 0u64 { text.push(byte[0]) }
    assert(text.equals("AB"))
    println(text)
    return reader.close()
}

func main() {
    let status = report()
    if !status.is_ok() { println(status.message()) }
}
