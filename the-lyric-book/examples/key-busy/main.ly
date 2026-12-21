package desk

func compute(ready: bool) -> Result<i64> {
    if !ready { return Status.error(StatusCode.FailedPrecondition, "unset") }
    return 42i64
}

struct Formula {
    busy: bool = false

    func stuck(self, ready: bool) -> Result<i64> {
        if self.busy { return Status.error(StatusCode.Aborted, "cycle") }
        self.busy = true
        let n = compute(ready)?
        self.busy = false
        return n
    }

    func evaluate(self, ready: bool) -> Result<i64> {
        if self.busy { return Status.error(StatusCode.Aborted, "cycle") }
        self.busy = true
        let answer = compute(ready)
        self.busy = false
        return answer
    }
}

func show(answer: Result<i64>) {
    match answer {
        Ok(n) => { println(n) }
        Err(s) => { println(s.message()) }
    }
}

func main() {
    var a = Formula()
    show(a.stuck(false))
    show(a.stuck(true))
    var b = Formula()
    show(b.evaluate(false))
    show(b.evaluate(true))
}
