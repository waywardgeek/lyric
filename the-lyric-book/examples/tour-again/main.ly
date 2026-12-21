package game

func main() {
    var games = [[-1, 1, 1]]
    let row = games[0]
    println(row)
    games.push([1, -1])
    games[0][0] = 1
    let current = games[0]
    println(current)
}
