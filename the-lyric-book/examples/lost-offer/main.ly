alias std.fibers as fibers

func main() {
    let q = fibers.Channel<[u8]>()
    q.close()
    var block = "again"
    let a = q.send(copy block)
    println((a, block))
    let b = q.send(replace(block, []))
    println((b, block))
}
