func pack(var rows: [[u8]]) {
    var w = 0u64
    var r = 0u64
    while r < len(rows) {
        if len(rows[r]) != 0u64 {
            if w != r { rows[w] = replace(rows[r], []) }
            w += 1u64
        }
        r += 1u64
    }
    rows.truncate(w)
}

func main() {
    var rows = ["A", "", "BC", "", "D", ""]
    rows[2].reserve(80u64)
    pack(rows)
    println(rows)
    println(capacity(rows[1]) >= 80u64)
}
