package league

alias std.relations as relations

class League { func League(self) {} }
class Team {
    code: i32
    func Team(self, club: League, code: i32) {
        self.code = code
        club.teams.append(self)
    }
}
relation relations.DoublyLinkedList<League:teams, Team:home> owns

func fold(t: Team) { t.destroy() }

func main() {
    let club = League()
    let red = Team(club, 1)
    let gold = Team(club, 3)
    let blue = Team(club, 2)
    assert(red != blue)
    {
        preserve blue
        fold(red)
        if club.teams.first != null {
            println(club.teams.first!.code)
        }
        println(blue.code)
    }
    club.destroy()
}
