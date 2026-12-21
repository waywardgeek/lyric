package clockwork

const VALID: u8 = 128

func read_clock(high: u8, low: u8) {
    if high & VALID == 0 {
        println("no reading")
        return
    }
    let top = high & 127
    let ticks = ((top as u16) << 8) | low
    println(f"{high:08b} {low:08b}: {ticks}")
}

func main() {
    read_clock(1, 4)
    read_clock(129, 4)
    read_clock(255, 255)
}
