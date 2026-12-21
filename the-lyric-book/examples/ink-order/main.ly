package ink

func note(n: i32) -> i32 { print(n); return n }

struct Record {
    a: i32 = note(1)
    b: i32 = note(2)
    c: i32 = note(3)
    d: i32 = note(4)
}

func main() {
    let r = Record(d: note(8), b: note(6))
    println("")
    println(r)
    var rows: [Record] = []
    rows.resize(1)
    println(rows[0])
    rows[0] = Record()
    println("")
    println(rows[0])
}
