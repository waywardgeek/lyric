package league

alias std.relations as relations

class Player { func Player(self) {} }
class Scout { func Scout(self) {} }
relation relations.DoublyLinkedList<Scout:list, Player:watch> refs
relation relations.OneToOne<Scout:pick, Player:chosen> refs

func main() {
    let desk = Scout()
    let p = Player()
    desk.list.append(p)
    desk.pick.insert(p)
    assert(desk.list.first == p && desk.pick.child == p)
    p.destroy()
    println(desk.list.first == null)
    println(desk.pick.child == null)
    desk.destroy()
}
