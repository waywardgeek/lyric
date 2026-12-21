package proof

func prepare(slot: [i32]) -> [i32] {
    slot[0] = 2
    return [3]
}
func main() {
    var page = [1]
    let prior = replace(page, prepare(page))
    println((prior, page))
}
