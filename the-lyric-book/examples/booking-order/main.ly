package league

alias std.relations as relations

class Session { func Session(self) {} }
class Booking {
    code: i32
    func Booking(self, s: Session, code: i32) {
        self.code = code
        s.dense.append(self)
        s.arrivals.append(self)
    }
}
relation relations.ArrayList<Session:dense, Booking:slot> refs
relation relations.DoublyLinkedList<Session:arrivals, Booking:session> owns

func main() {
    let s = Session()
    let cancel = Booking(s, 9)
    let a = Booking(s, 17)
    let b = Booking(s, 42)
    let c = Booking(s, 42)
    let d = Booking(s, 17)
    cancel.destroy()
    var dense: [i32] = []
    var arrivals: [i32] = []
    for r in s.dense() { dense.push(r.code) }
    for r in s.arrivals() { arrivals.push(r.code) }
    println(dense)
    println(arrivals)
    assert(s.dense.get_at(0u64) == s.arrivals.last!)
    s.destroy()
}
