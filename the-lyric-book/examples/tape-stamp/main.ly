package tape

const MASTER: [u8] = "0012"

func stamp(card: [u8]) {
    card[0] = '*'
}

func main() {
    let card = copy MASTER
    let first = card[0]
    let view = card
    let audit = copy card
    stamp(view)
    println(first)
    println(card)
    println(view)
    println(audit)
    println(MASTER)
}
