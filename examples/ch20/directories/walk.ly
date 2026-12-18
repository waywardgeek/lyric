package main

// Report entries at this level even when no further descent is permitted.
func walk_directory(const path: [u8], remaining: u64) -> Status {
    let directory = std.io.open_directory(path)?
    do {
        let more = match directory.next()? {
            Entry(entry) => {
                var child = copy path
                child.reserve(len(path) + 1u64 + len(entry.name))
                child.push(47u8) // POSIX slash
                for byte in entry.name {
                    child.push(byte)
                }
                println(child)
                if entry.is_directory {
                    if remaining == 0 {
                        return Status.error(StatusCode.OutOfRange, "Directory depth exceeded")
                    }
                    walk_directory(child, remaining - 1u64)?
                }
                true
            }
            End => { false }
        }
    } while more
    return directory.close()
}
