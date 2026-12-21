alias std.collections as collections

func kind(text: [u8]) -> Sym {
    if text.equals("ok") { return `ok` }
    if text.equals("retry") { return `retry` }
    return `other`
}

func report(events: [[u8]]) {
    let counts = collections.Dict<Sym, u64>()
    for key in [`ok`, `retry`, `other`] { counts.set(key, 0u64) }
    for ref event in events {
        let entry = counts.get(kind(event))!
        entry.value = entry.value + 1u64
    }
    let retries = counts.get(`retry`)!.value
    let unknown = counts.get(`other`)!.value
    let n = len(events)
    if n == 0u64 {
        println("no events")
    } else {
        let percent = 100.0f64 * (retries as f64) / (n as f64)
        let row = f"{retries}/{n} retries ({percent:.2f}%), other={unknown}"
        println(row)
    }
    counts.destroy()
}

func main() {
    var word = "retry"
    let tag = std.sym(word)
    word[0] = 'R'
    assert(tag == `retry`)
    report(["ok", "retry", word, "ok", "lost", "ok"])
    report(["ok"])
    report([])
}
