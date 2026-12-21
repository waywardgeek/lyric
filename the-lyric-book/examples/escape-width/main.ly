package sample

func main() {
    let byte_text = "\xE9"
    let letter = "\u{E9}"
    let raw = """\xE9"""
    assert(byte_text[0] == 233u8)
    println((len(byte_text), len(letter), len(raw)))
}
