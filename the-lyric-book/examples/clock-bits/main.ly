package clockwork

func main() {
    var hand = 255u8
    hand !+= 1
    println(hand)
    let least = -128i8
    println(!-least)
    let back = -1i8
    println(back !as u16)
    println((back !as u8) as u16)
}
