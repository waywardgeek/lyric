package tape

func text(const digits: [u8]) -> [u8] {
    var line: [u8] = []
    var i = len(digits)
    line.resize(i)
    for digit in digits {
        i -= 1
        line[i] = '0' + digit
    }
    return line
}

func main() {
    let label = text([2u8, 1, 0, 0])
    println(label)
    println(label[0])
    println(label.equals("0012"))
    println(label.equals("12"))
    println(len(text([])))
}
