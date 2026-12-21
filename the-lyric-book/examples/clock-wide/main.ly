package clockwork

func main() {
    let total: u16 = 255 + 1
    let hand = 255u8
    let next: u16 = hand !+ 1
    println(total)
    println(next)
    println((hand as u16) + 1)
    println(total !as u8)
}
