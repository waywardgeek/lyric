package league

alias std.relations as relations

class Team { func Team(self) {} }
class Registration {
    func Registration(self, t: Team) { t.roster.append(self) }
}
relation relations.DoublyLinkedList<Team:roster, Registration:team> owns

func cancel(r: Registration) { r.destroy() }

func main() {
    let blue = Team()
    let entry = Registration(blue)
    for r in blue.roster() { cancel(r) }
    blue.destroy()
}
