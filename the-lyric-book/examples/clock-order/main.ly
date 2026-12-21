package clockwork

func sample(n: i32) -> i32 {
    println(f"read {n}")
    return n
}

func main() {
    let total = sample(2) + sample(3) * sample(4)
    println(total)
    let ready = total > 0 || sample(5) > 0
    let late = !ready && sample(6) > 0
    println(if late { "late" } else { "on time" })
}
