package clockwork

func report(start: u8, finish: u8) {
    let ticks = finish !- start
    let end_point = (start as u16) + ticks
    println(f"{start} to {finish}: {ticks} seconds, ending at {end_point}")
}

func main() {
    report(10, 20)
    report(250, 4)
    report(4, 4)
}
