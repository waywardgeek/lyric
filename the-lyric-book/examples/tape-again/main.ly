package tape

func main() {
    var rows = ["12"]
    let pos = 0u64
    let digit = rows[pos][0]
    let old = copy rows[pos]
    rows.push("3")
    let first = rows[pos]
    first[0] = '9'
    println(digit)
    println(old)
    println(first)
    println(rows)
}
