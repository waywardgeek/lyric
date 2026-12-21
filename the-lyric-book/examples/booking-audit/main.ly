package league

alias std.relations as relations

enum Finding { Clear; Clash(first: u64, second: u64) }

class League { func League(self) {} }
class Player {
    // Scratch for one audit. Zero outside scan and its cleanup.
    first_booking: u64
    func Player(self, club: League) {
        self.first_booking = 0u64
        club.players.prepend(self)
    }
}
relation relations.LinkedList<League:players, Player:league> owns

class Booking {
    court: u32
    func Booking(self, s: Session, p: Player, court: u32) {
        self.court = court
        s.bookings.append(self)
        p.bookings.append(self)
    }
}
class Session {
    func Session(self) {}

    private func scan(self) -> Result<Finding> {
        var i = 0u64
        for b in self.bookings() {
            i += 1u64
            if b.court == 0u32 {
                let why = Status.error(StatusCode.InvalidArgument,
                                       f"no court for booking {i}")
                return Result<Finding>.Err(why)
            }
            let player = b.player.parent!
            let first = player.first_booking
            if first != 0u64 {
                return Result<Finding>.Ok(Finding.Clash(first, i))
            }
            player.first_booking = i
        }
        return Result<Finding>.Ok(Finding.Clear)
    }

    func audit(self) -> Result<Finding> {
        let answer = self.scan()
        for b in self.bookings() { b.player.parent!.first_booking = 0u64 }
        return copy answer
    }
}
relation relations.DoublyLinkedList<Session:bookings, Booking:session> owns
relation relations.DoublyLinkedList<Player:bookings, Booking:player> owns

func report(s: Session) {
    match s.audit() {
        Ok(finding) => {
            match finding {
                Clear => { println("clear") }
                Clash(a, b) => { println((a, b)) }
            }
        }
        Err(why) => { println(why.message()) }
    }
}

func main() {
    let s = Session()
    let club = League()
    let a = Player(club)
    let b = Player(club)
    let one = Booking(s, a, 1u32)
    let two = Booking(s, b, 0u32)
    report(s)
    assert(a.first_booking == 0u64)
    two.court = 2u32
    report(s)
    let three = Booking(s, b, 3u32)
    let four = Booking(s, a, 4u32)
    report(s)
    report(s)
    assert(a.first_booking == 0u64 && b.first_booking == 0u64)
    assert(s.bookings.first == one && s.bookings.last == four)
    s.destroy()
    assert(a.bookings.first == null && b.bookings.first == null)
    club.destroy()
}
