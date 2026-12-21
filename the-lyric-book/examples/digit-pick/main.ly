package digits

func pick<T>(digit: T = 0) -> T { return digit }

func main() {
    println(pick(7u8))
    println(pick<u64>())
}
