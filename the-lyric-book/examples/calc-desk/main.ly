package main

func run(const line: [u8], var memory: [i64]) {
    var reader = Reader(scan(line))
    match reader.calculate(memory) {
        Ok(n) => { println(f"{line} -> {n}") }
        Err(problem) => { println(f"{line} -> {problem.message()}") }
    }
}

func main() {
    var memory: [i64] = []
    memory.resize(26)
    run("12  0034", memory)
    run("12 +", memory)
    run("12 + 3 * 4", memory)
    run("(12 + 3) * 4", memory)
    run("20 / 5 / 2", memory)
    run("(0-7)/3", memory)
    run("a = 12", memory)
    run("z = a * 4", memory)
    run("a = a + 1", memory)
    run("a = 2$", memory)
    run("a = 12 / (3-3)", memory)
    run("a + z", memory)
    run("(1 + 2", memory)
    run("2147483647 + 1", memory)
    run("999999999999999999999", memory)
}
