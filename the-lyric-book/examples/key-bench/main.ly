package desk

func connect(plugged: bool) -> Status {
    if !plugged { return Status.error(StatusCode.Unavailable, "no cable") }
}

func test(plugged: bool) -> Result<Status> {
    connect(plugged)?
    let report = Status.error(StatusCode.Unavailable, "no paper")
    return Result<Status>.Ok(report)
}

func main() {
    for plugged in [false, true] {
        match test(plugged) {
            Err(s) => { println(f"bench: {s.message()}") }
            Ok(s) => { println(f"printer: {s.message()}") }
        }
    }
}
