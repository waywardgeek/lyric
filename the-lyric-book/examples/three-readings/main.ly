package proof

func revise(var x: i32) -> i32 {
    x = 9
    return 4
}
func see(n: i32, const row: [i32], var cell: i32, delta: i32) {
    println((n, row[0], cell))
    cell += delta
    println((n, row[0], cell))
}
func main() {
    var a = [3]
    see(a[0], a, a[0], revise(a[0]))
}
