package league

alias std.relations as relations

class League {
    func League(self) {}
}

class Player {
    name: [u8]
    func Player(self, league_owner: League, const name: [u8]) {
        self.name = copy name
        league_owner.players.append(self)
    }
}

relation relations.DoublyLinkedList<League:players, Player:home> owns

func main() {
    let east = League()
    let a = Player(east, "Sam")
    let b = Player(east, "Sam")
    println(a.name.equals(b.name))
    println(a == b)
    let first = east.players.first!
    println(first == a)
    first.name[0] = 'P'
    println(f"{a.name} and {b.name}")

    east.players.remove(a)
    assert(a.home.parent == null)
    assert(east.players.first == b)
    east.players.append(a)
    println(f"{east.players.first!.name} then {east.players.last!.name}")
    east.destroy()
}
