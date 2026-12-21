package ink

class Printer {
    func Printer(self) {}
    func write(self, n: i64) { println(f"paper: {n}") }
}

func record(printer: Printer?, n: i64) {
    match printer {
        null => { println("no printer") }
        p => { p!.write(n) }
    }
}

func main() {
    let desk = Printer()
    record(null, 0)
    record(desk, 0)
    desk.destroy()
}
