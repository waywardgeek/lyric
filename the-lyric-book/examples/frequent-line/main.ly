alias std.collections as collections

func record(counts: collections.Dict<[u8], u64>, line: [u8]) {
    let entry = counts.get(line)
    if entry == null {
        counts.set(line, 1u64)
    } else {
        entry!.value = entry!.value + 1u64
    }
    line.truncate(0)
}

func feed(counts: collections.Dict<[u8], u64>, line: [u8], const block: [u8]) {
    for b in block {
        if b == 10u8 { record(counts, line) } else { line.push(b) }
    }
}

func report(counts: collections.Dict<[u8], u64>) {
    var best: [u8] = []
    var high = 0u64
    let names = counts.keys()
    for ref name in names {
        let n = counts.get(name)!.value
        if n > high || (n == high && name.less(best)) {
            high = n
            best = copy name
        }
    }
    if high == 0u64 { println("no lines") } else { println((high, best)) }
}

func most(const blocks: [[u8]]) {
    let counts = collections.Dict<[u8], u64>()
    var line: [u8] = []
    var i = 0u64
    while i < len(blocks) {
        feed(counts, line, blocks[i])
        i += 1u64
    }
    if len(line) != 0u64 { record(counts, line) }
    report(counts)
    counts.destroy()
}

func main() {
    most(["z\na", "", "b\n\nz\na", "b"])
    most(["z\nab\n\nz\nab"])
    most(["\n", "\n"])
    most([""])
}
