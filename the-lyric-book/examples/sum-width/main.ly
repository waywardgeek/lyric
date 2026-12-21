package widths

func main() {
    let a: u16 = 255u8 !+ 1
    let b: u16 = 255 !+ 1
    let c: u16 = 65535 !+ 1
    let d = 65535 !+ 1
    println((a, b, c, d))
}
