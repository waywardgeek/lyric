package wire

func main() {
    let sample = 1u8
    let delta: i8 = -1
    let code = delta !as u8
    println((sample < 300u16, delta < 0u64))
    println((delta !as u16, code as u16))
    println(f"{delta:x} {code:x} {delta !as u16:x}")
}
