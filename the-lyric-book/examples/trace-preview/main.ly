func preview<T>(const value: T) {
    matchtype<U> value {
        [u8] => { println(value) }
        [U] => { println(f"{len(value)} entries") }
        _ => { println(value) }
    }
}

func sample() -> i32 {
    println("sampled")
    return 17
}

func main() {
    preview("ready")
    preview([65u8, 66u8])
    preview([65, 66])
    preview(sample())
}
