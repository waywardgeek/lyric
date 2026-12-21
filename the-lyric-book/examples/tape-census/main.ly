package tape

func bytes(const batch: [[u8]]) -> u64 {
    var total = 0u64
    var i = 0u64
    while i < len(batch) {
        total += len(batch[i])
        i += 1
    }
    return total
}

func main() {
    println(bytes(["0012", "", "0"]))
    println(bytes([]))
}
