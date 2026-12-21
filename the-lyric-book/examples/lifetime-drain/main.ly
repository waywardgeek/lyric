package league

alias std.relations as relations

class Team {
    func Team(self) {}
    func clear(self) {
        while self.roster.first != null {
            self.roster.first!.destroy()
        }
    }
}
class Registration {
    number: i32
    func Registration(self, t: Team, n: i32) {
        self.number = n
        t.roster.append(self)
    }
    final func finish(self) {
        let t = self.team.parent!
        assert(t.roster.first == self)
        println(f"return {self.number}")
    }
}
relation relations.DoublyLinkedList<Team:roster, Registration:team> owns

func main() {
    let blue = Team()
    let a = Registration(blue, 4)
    let b = Registration(blue, 7)
    blue.clear()
    blue.clear()
    println(blue.roster.first == null)
    blue.destroy()
}
