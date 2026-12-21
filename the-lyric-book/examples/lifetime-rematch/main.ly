package league

class Team {
    games: [[i32]]
    func Team(self) { self.games = [[4, 7]] }
    func play(self) { self.games.push([7, 9]) }
}

func main() {
    let blue = Team()
    let submitted = copy blue.games[0]
    blue.play()
    blue.games[0][0] = 12
    let corrected = blue.games[0]
    println(submitted)
    println(corrected)
    blue.destroy()
}
