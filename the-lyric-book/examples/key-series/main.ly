package desk

func legal(d: i64) -> Status {
    if d == 0 {
        return Status.error(StatusCode.InvalidArgument, "division by zero")
    }
}

func quotient(n: i64, d: i64) -> Result<i64> {
    legal(d)?
    return n / d
}

func apply(var acc: i64, const divisors: [i64]) -> Status {
    var n = acc
    for d in divisors { n = quotient(n, d)? }
    acc = n
}

func key(var acc: i64, const divisors: [i64]) -> Status {
    apply(acc, divisors)?
    println("stored")
}

func main() {
    var acc = 24i64
    for row in [[2i64, 0], [2i64, 3]] {
        let s = key(acc, row)
        if !s.is_ok() { println(s.message()) }
        println(acc)
    }
}
