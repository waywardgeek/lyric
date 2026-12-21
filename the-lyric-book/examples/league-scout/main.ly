package league

alias std.relations as relations

class League { func League(self) {} }
class Player {
    name: [u8]
    func Player(self, owner: League, const name: [u8]) {
        self.name = copy name
        owner.players.append(self)
    }
}

class Scout {
    func Scout(self) {}
    func choose(self, p: Player) -> bool {
        if p.watch.parent != self { return false }
        if self.pick.child != null || p.chosen.parent != null { return false }
        self.pick.insert(p)
        return true
    }
    func drop(self, p: Player) {
        if self.pick.child == p { self.pick.remove(p) }
        self.list.remove(p)
    }
}

relation relations.DoublyLinkedList<Scout:list, Player:watch> refs
relation relations.OneToOne<Scout:pick, Player:chosen> refs
relation relations.DoublyLinkedList<League:players, Player:home> owns

func main() {
    let desk = Scout()
    let club = League()
    let pam = Player(club, "Pam")
    let sam = Player(club, "Sam")
    desk.list.append(pam)
    println(desk.choose(sam))
    desk.list.append(sam)
    println(desk.choose(sam))
    println(desk.choose(pam))
    println(f"first {desk.list.first!.name}, pick {desk.pick.child!.name}")
    desk.drop(sam)
    assert(desk.pick.child == null && sam.chosen.parent == null)
    assert(sam.watch.parent == null)
    println(desk.choose(pam))
    desk.destroy()
    assert(pam.watch.parent == null && pam.chosen.parent == null)
    println(pam.name)
    club.destroy()
}
