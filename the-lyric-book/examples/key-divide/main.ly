package desk

enum Cell { Unset; Set(value: i64) }

func fetch(b: Cell) -> Result<i64> {
    match b {
        Unset => {
            return Status.error(StatusCode.FailedPrecondition, "unset")
        }
        Set(n) => { return Result<i64>.Ok(n) }
    }
}

func divide(a: i64, b: Cell) -> Result<i64> {
    let d = fetch(b)?
    if d == 0 {
        let s = Status.error(StatusCode.InvalidArgument, "division by zero")
        return Result<i64>.Err(s)
    }
    return a / d
}

func main() {
    for b in [Cell.Set(3), Cell.Set(0), Cell.Unset] {
        match divide(0, b) {
            Ok(n) => { println(n) }
            Err(s) => { println(f"{s.code()}: {s.message()}") }
        }
    }
}
