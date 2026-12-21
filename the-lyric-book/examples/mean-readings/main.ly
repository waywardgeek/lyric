func middle(a: u64, b: u64) -> u64 {
    if a < b { return a + (b - a) / 2u64 }
    return b + (a - b) / 2u64
}

func check(a: u64, b: u64) {
    let m = (a & b) + ((a ^ b) >> 1)
    assert(m == middle(a, b))
    println(m)
}

func main() {
    let top = 18446744073709551615u64
    check(0u64, top)
    check(top, top)
    check(7u64, 3u64)
}
