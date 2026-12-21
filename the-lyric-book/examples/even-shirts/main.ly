alias std.relations as relations

class Team {
    func Team(self) {}
    func cancel_even(self) {
        for r in self.roster() {
            if r.number % 2 == 0 { self.pending.append(r) }
        }
        while self.pending.first != null {
            let r = self.pending.first!
            println(f"cancel {r.number}")
            r.destroy()
        }
    }
}
class Registration {
    number: i32
    func Registration(self, team: Team, n: i32) {
        self.number = n
        team.roster.append(self)
    }
}
relation relations.DoublyLinkedList<Team:roster, Registration:team> owns
relation relations.DoublyLinkedList<Team:pending, Registration:job> refs

func main() {
    let t = Team()
    for n in [7, 4, 9, 2, 5] { let entry = Registration(t, n) }
    t.cancel_even()
    t.cancel_even()
    for r in t.roster() { println(f"keep {r.number}") }
    t.destroy()
}
