package ink

enum Cell { Unset; Set(value: i64) }

func show(cell: Cell) {
    match cell {
        Unset => { println("unset") }
        Set(n) if n >= 0 => { println(n) }
    }
}

func main() { show(Cell.Set(0)) }
