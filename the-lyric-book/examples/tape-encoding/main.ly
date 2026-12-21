package tape

func main() {
    let name = "é"
    println(len(name))
    for b in name { println(b) }
    var key = [65u8, 0, 66]
    println(len(key))
    println(key.equals([65u8, 0, 67]))
    println(key[2])
}
