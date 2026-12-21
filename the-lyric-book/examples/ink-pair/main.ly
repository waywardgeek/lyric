package ink

enum Cell { Unset; Set(value: i64) }

func try_first(pair: (Cell, Cell)) -> i64 {
    return match pair {
        (Set(n), _) | (_, Set(n)) if n > 0 => { n }
        _ => { 0i64 }
    }
}

func try_both(pair: (Cell, Cell)) -> i64 {
    return match pair {
        (Set(n), _) if n > 0 => { n }
        (_, Set(n)) if n > 0 => { n }
        _ => { 0i64 }
    }
}

func main() {
    let a = (Cell.Set(-2), Cell.Set(9))
    let b = (Cell.Unset, Cell.Set(9))
    println(f"{try_first(a)} {try_both(a)}")
    println(f"{try_first(b)} {try_both(b)}")
}
