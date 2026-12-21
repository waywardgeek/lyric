alias std.fibers as fibers

func offer(q: fibers.Channel<i32>, n: i32) {
    let ok = q.send(n)
    println(f"sent {n}: {ok}")
}

func take(q: fibers.Channel<i32>) -> bool {
    match q.receive() {
        Message(n) => { println(f"got {n}"); return true }
        Closed => { println("end"); return false }
    }
}

func trial(size: u64) {
    println(f"capacity {size}")
    let q = fibers.Channel<i32>(size)
    spawn offer(q, 1)
    spawn offer(q, 2)
    spawn offer(q, 3)
    cooperate()
    take(q)
    q.close()
    while take(q) {}
    cooperate()
}

func main() {
    trial(0u64)
    trial(1u64)
}
