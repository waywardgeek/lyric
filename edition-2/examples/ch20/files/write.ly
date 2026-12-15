func save() -> Status {
    let output = std.io.create_file("output")?
    let bytes: [u8] = [65, 0, 255]
    let progress = output.write_all(bytes)
    if !progress.status.is_ok() {
        return copy progress.status
    }
    assert(progress.written == len(bytes))
    return output.close()
}

func main() {
    let status = save()
    assert(status.is_ok())
}
