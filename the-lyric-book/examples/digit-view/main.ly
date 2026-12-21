package digits

func advance(var n: u32) -> u32 {
    n /= 10
    return n
}

func show(const old: u32, const row: [u32], now: u32) {
    println(f"{old} {row[0]} {now}")
}

func main() {
    var data = [12u32]
    show(data[0], data, advance(data[0]))
    data[0] = 12
    show(data[0], copy data, advance(data[0]))
}
