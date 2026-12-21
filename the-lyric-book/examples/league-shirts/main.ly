package league

alias std.relations as relations

class League {
    func League(self) {}
}

class Team {
    name: [u8]
    func Team(self, owner: League, const name: [u8]) {
        self.name = copy name
        owner.teams.append(self)
    }
    func show(self) {
        for r in self.roster() {
            println(f"{self.name} {r.number}: {r.player.parent!.name}")
        }
    }
}

class Player {
    name: [u8]
    func Player(self, owner: League, const name: [u8]) {
        self.name = copy name
        owner.players.append(self)
    }
}

class Registration {
    number: i32
    func Registration(self, team: Team, player: Player, number: i32) {
        self.number = number
        team.roster.append(self)
        player.entries.append(self)
    }
    final func finish(self) { println(f"return {self.number}") }
}

relation relations.DoublyLinkedList<League:teams, Team:home> owns
relation relations.DoublyLinkedList<League:players, Player:home> owns
relation relations.DoublyLinkedList<Team:roster, Registration:team> owns
relation relations.DoublyLinkedList<Player:entries, Registration:player> owns

func main() {
    let club = League()
    let red = Team(club, "Red")
    let blue = Team(club, "Blue")
    let pam = Player(club, "Sam")
    let sam = Player(club, "Sam")
    let r = Registration(red, pam, 12)
    let b = Registration(blue, pam, 4)
    let s = Registration(blue, sam, 7)
    assert(red.roster.first == r && pam.entries.first == r)
    assert(blue.roster.first == b && pam.entries.last == b)
    assert(blue.roster.last == s && sam.entries.first == s)
    assert(b.player.previous == r && b.team.next == s)
    pam.name[0] = 'P'
    red.show()
    blue.show()

    println("fold Red")
    red.destroy()
    let remaining = pam.entries.first!
    assert(remaining.player.next == null)
    println(f"{remaining.team.parent!.name} {remaining.number}")

    println("retire Pam")
    pam.destroy()
    club.teams.first!.show()
    println("close league")
    club.destroy()
}
