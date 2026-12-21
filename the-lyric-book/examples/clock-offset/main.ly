package clockwork

func adjust(ticks: u32, correction: i32) {
    println(correction < ticks)
    println(ticks + (correction as i64))
}

func main() {
    adjust(0, -1)
    adjust(4_294_967_295, 1)
}
