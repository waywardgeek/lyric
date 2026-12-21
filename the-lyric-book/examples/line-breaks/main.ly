package sample

func smaller<T>(a: T, b: T) -> T where T: Comparable {
    return if a.less(b) { a } else { b }
}

func main() {
    println(smaller(
        10 +
        2,
        if true {
            let limit = 9
            limit
        } else { 20 }
    ) +
    1)
}
