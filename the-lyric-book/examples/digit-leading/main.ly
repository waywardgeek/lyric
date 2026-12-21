package digits

func describe(number: u32) {
    var n = number
    var last: u32
    var count = 0
    do {
        last = n % 10
        n /= 10
        count += 1
    } while n > 0
    let noun = if count == 1 { "digit" } else { "digits" }
    println(f"{number}: {count} {noun}, first {last}")
}

func main() {
    describe(0)
    describe(9)
    describe(1002)
}
