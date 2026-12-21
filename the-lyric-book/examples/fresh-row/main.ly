var rows: [[i32]]

func append() { rows.push([8]) }

func main() {
    rows.push([7])
    let before = rows[0][0]
    spawn append()
    cooperate()
    let row = rows[0]
    println((before, row[0], len(rows)))
}
