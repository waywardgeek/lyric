package tape

func main() {
    var batch = ["0012", "", "0"]
    batch.reserve(12)
    batch[0].reserve(80)
    let archive = copy batch
    println(f"{capacity(archive)} {capacity(archive[0])}")
    for card in batch {
        println(f"{len(card)} {capacity(card)}")
    }
    for ref card in batch {
        if len(card) > 0 { card[0] = '*' }
    }
    println(batch)
    println(archive)
    println(capacity(batch[0]) >= 80)
}
