package tape

func main() {
    var line = "0012"
    line.reserve(80)
    var rows: [[u8]] = []
    rows.push(line)
    rows.push(replace(line, []))
    line.push('7')
    println(f"{rows[0]} {capacity(rows[0])}")
    println(f"{rows[1]} {capacity(rows[1]) >= 80}")
    println(line)
}
