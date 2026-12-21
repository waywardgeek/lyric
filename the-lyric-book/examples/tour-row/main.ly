package game

func main() {
    var games = [[-1, 1, 1], [1, -1]]
    let goal = games[0][0]
    let row = games[0]
    let record = copy games[0]

    row[0] = 1
    println(goal)
    println(row)
    println(record)
    println(games)
}
