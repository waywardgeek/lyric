package league

alias std.relations as relations

class Team {
    func Team(self) {}
}

class Player {
    name: [u8]
    func Player(self, const name: [u8]) {
        self.name = copy name
    }
}

class Registration {
    number: i32
    func Registration(self, team: Team, player: Player, number: i32) {
        self.number = number
        team.roster.append(self)
        player.entries.append(self)
    }
    final func finish(self) {
        println(f"Retiring shirt {self.number}")
    }
}

relation relations.DoublyLinkedList<Team:roster, Registration:team> owns
relation relations.DoublyLinkedList<Player:entries, Registration:player> owns

func main() {
    let team = Team()
    let player = Player("Sam")
    let entry = Registration(team, player, 12)
    assert(team.roster.first == entry)
    assert(player.entries.first == entry)
    println("Folding the team")
    team.destroy()
    println(player.name)
    println(player.entries.first == null)
    player.destroy()
}
