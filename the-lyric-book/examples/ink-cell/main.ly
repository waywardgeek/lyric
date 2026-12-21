package ink

enum Cell { Unset; Set(value: i64) }

func show(cell: Cell, wanted: i64) {
    match cell {
        Unset => { println("unset") }
        Set(n) if n == wanted => { println("found") }
        Set(0) => { println("zero") }
        Set(n) => { println(f"other: {n}") }
    }
}

func main() {
    var memory: [Cell] = []
    memory.resize(26)
    show(memory[1], 7)
    memory[1] = Cell.Set(0)
    show(memory[1], 7)
    show(memory[1], 0)
    memory[1] = Cell.Set(-3)
    show(memory[1], 7)
}
