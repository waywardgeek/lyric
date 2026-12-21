package league

func audit(const codes: [i32]) {
    var later = 0u64
    while later < len(codes) {
        var earlier = 0u64
        while earlier < later {
            if codes[earlier] == codes[later] {
                println((earlier + 1u64, later + 1u64))
                return
            }
            earlier += 1u64
        }
        later += 1u64
    }
    println("clear")
}

func main() {
    audit([17, 42, 42, 17])
    audit([17, 42, 16, 31])
}
