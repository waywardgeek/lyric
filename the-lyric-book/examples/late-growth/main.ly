extern "C" func block_has(bytes: [u8], target: u8) -> i32

func finish(bytes: [u8]) -> u8 {
    bytes.push(10u8)
    return 10u8
}

ffi func check(bytes: [u8]) -> bool {
    return block_has(bytes, finish(bytes)) != 0
}

func main() {
    var block = "tail"
    println(check(block))
}
