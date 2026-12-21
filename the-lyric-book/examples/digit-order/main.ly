package digits

func mark(n: i32) -> i32 {
    println(n)
    return n
}

func pair(tens: i32, units: i32) -> i32 {
    return 10 * tens + units
}

func main() {
    println(pair(units: mark(2), tens: mark(1)))
}
