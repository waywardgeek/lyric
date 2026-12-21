package tape

func main() {
    var a = [7]
    a.reserve(16)
    let room = capacity(a)
    println(room >= 16)
    println(a)
    a.resize(3)
    a[1] = 8
    a.push(9)
    println(a)
    a.truncate(1)
    a.resize(4)
    println(a)
    a.truncate(0)
    println(f"{len(a)} {capacity(a) == room}")
    a.resize(0)
    println(f"{len(a)} {capacity(a)}")
}
