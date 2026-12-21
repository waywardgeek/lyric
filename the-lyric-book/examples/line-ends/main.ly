package lines

struct Counts {
    used: u64
    ends: u64
}

extern "C" func block_fold(bytes: ref [u8]) -> Counts

ffi func normalize(var bytes: [u8]) -> u64 {
    let counts = block_fold(ref bytes)
    bytes.truncate(counts.used)
    return counts.ends
}

func show(var bytes: [u8]) {
    let ends = normalize(bytes)
    println((ends, len(bytes), bytes))
}

func main() {
    var text = "a\r\nb\n\r\r\n!\r"
    show(text)
    show(text)
    var empty: [u8] = []
    show(empty)
}
