package digits

func take(var n: u32) -> u32 {
    let digit = n % 10
    n /= 10
    return digit
}

func report(before: u32, digit: u32, after: u32) {
    println(f"{before} gives {digit}, leaving {after}")
}

func main() {
    var number = 12u32
    report(number, take(number), number)
    report(number, take(number), number)
}
