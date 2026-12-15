func show() -> Status {
    let input = std.io.open_file("input")?
    var bytes: [u8] = []
    do {
        bytes.resize(2u64)
        let count = input.read(bytes)?
    } while count != 0 {
        bytes.truncate(count)
        print(bytes)
    }
    return input.close()
}

func main() {
    let status = show()
    assert(status.is_ok())
}
