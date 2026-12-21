package tape

func reverse(line: [u8]) {
    var left = 0u64
    var right = len(line)
    while left < right {
        right -= 1
        let saved = line[left]
        line[left] = line[right]
        line[right] = saved
        left += 1
    }
}

func collect(const wire: [u8]) -> [[u8]] {
    var rows: [[u8]] = []
    var line: [u8] = []
    for b in wire {
        if b == 255 {
            reverse(line)
            rows.push(replace(line, []))
        } else {
            line.push('0' + b)
        }
    }
    return rows
}

func main() {
    println(collect([2u8, 1, 0, 0, 255, 255, 0, 255, 3, 2, 1, 255]))
}
