package league

alias std.relations as relations

class League { func League(self) {} }
class Player {
    code: Sym
    name: Sym
    func Player(self, code: Sym, name: Sym) {
        self.code = code
        self.name = name
    }
    pub func get_hash(self) -> u64 { return self.code.get_hash() }
    pub func key_equals(self, key: Sym) -> bool { return self.code == key }
}
relation relations.HashIndex<League:players, Player:league, Sym> owns

func main() {
    let club = League()
    var text = "E17"
    let east = Player(std.sym(text), `Sam`)
    text[0] = 'W'
    let west = Player(std.sym(text), `Sam`)
    let a = club.players.try_insert(east, east.code)
    let b = club.players.try_insert(west, west.code)
    assert(a && b)
    let spelling = east.code.get_name()
    spelling[0] = 'X'
    let p = club.players.get(`E17`)!
    let q = club.players.get(`W17`)!
    assert(p == east && q == west && p != q)
    println(p.code.get_name())
    println(spelling)
    println(p.name == q.name)
    println(club.players.get(`X17`) == null)

    let extra = Player(`E17`, `Kim`)
    let added = club.players.try_insert(extra, extra.code)
    println(added)
    assert(extra.league.parent == null)
    assert(club.players.get(`E17`) == east)
    extra.destroy()
    club.destroy()
}
