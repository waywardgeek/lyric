package tape

func grow(rows: [[u8]]) -> u64 { rows.push("3"); return len(rows) }
func show(const row: [u8], count: u64) { println(row); println(count) }

func main() {
    var rows = ["12"]
    show(rows[0], grow(rows))
}
