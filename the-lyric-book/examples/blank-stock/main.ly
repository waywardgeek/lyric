package inventory

struct Bin {
    reorder: i32 = 12
}

var spare: Bin

func main() {
    var shelf: [Bin] = []
    shelf.resize(1)
    shelf.push(Bin())
    println((spare.reorder, shelf[0].reorder, shelf[1].reorder))
}
