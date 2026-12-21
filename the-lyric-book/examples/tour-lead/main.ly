package game

func biggest_lead(const goals: [i32]) -> i32 {
    var lead = 0
    var best = 0
    for goal in goals {
        lead += goal
        if lead > best {
            best = lead
        }
    }
    return best
}

func main() {
    let goals = [-1, 1, 1, 1, -1, -1, -1]
    println(f"Biggest home lead: {biggest_lead(goals)}")
}
