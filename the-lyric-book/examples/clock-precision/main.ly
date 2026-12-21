package clockwork

func plot(start: u64, finish: u64) {
    let a = start as f32
    let b = finish as f32
    let seconds = finish - start
    println(f"{seconds} second job: {b - a} by subtraction")
    println(f"{(seconds as f32) / 60.0f32:.6f} minutes")
}

func main() {
    plot(16_777_215, 16_777_216)
    plot(16_777_216, 16_777_217)
    plot(16_777_217, 16_777_218)
}
