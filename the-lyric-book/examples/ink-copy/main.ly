package ink

enum Word { Text(bytes: [u8]); End }

func decline(bytes: [u8]) -> bool {
    if len(bytes) > 0 { bytes[0] = '*' }
    println(bytes)
    return false
}

func main() {
    var line = "0034"
    let word = Word.Text(line)
    line[0] = '#'
    match word {
        Text(b) if decline(b) => { println("accepted") }
        Text(b) => { println(b) }
        End => {}
    }
    println(word)
    println(line)
}
