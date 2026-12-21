package clockwork

func alarm(part: f64, whole: f64) {
    let x = part / whole
    let outside = x < 0.0 || x > 1.0
    let inside = x >= 0.0 && x <= 1.0
    println(f"{x}: outside {outside}, inside {inside}, equal to itself {x == x}")
}

func main() {
    alarm(1.0, 2.0)
    alarm(1.0, 0.0)
    alarm(1.0, -0.0)
    alarm(0.0, 0.0)
}
