package tape

func display(const wire: [u8]) {
    var line: [u8] = []
    for b in wire {
        if b == 255 {
            var i = len(line)
            while i > 0 {
                i -= 1
                print(line[i])
            }
            println("")
            line.truncate(0)
        } else {
            line.push(b)
        }
    }
}

func main() {
    display([2u8, 1, 0, 0, 255, 255, 0, 255])
}
