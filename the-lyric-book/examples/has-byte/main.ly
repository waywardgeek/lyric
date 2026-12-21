extern "C" func block_has(bytes: [u8], target: u8) -> i32

ffi func contains(const bytes: [u8], target: u8) -> bool {
    return block_has(bytes, target) != 0
}

func main() {
    var block = ['A', 0u8, 'B', 10u8]
    block.reserve(64)
    println((len(block), contains(block, 0u8), contains(block, 10u8)))
    block.truncate(3)
    println((len(block), contains(block, 0u8), contains(block, 10u8)))
    println(contains([], 0u8))
}
