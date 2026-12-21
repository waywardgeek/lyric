package main

func trouble(at: u64, const why: [u8]) -> Result<i64> {
    let text = f"byte {at}: {why}"
    return Result<i64>.Err(Status.error(StatusCode.InvalidArgument, text))
}

func bounded(n: i64, at: u64) -> Result<i64> {
    if n < -LIMIT || n > LIMIT { return trouble(at, "out of range") }
    return Result<i64>.Ok(n)
}

struct Reader {
    tape: [Token]
    pos: u64 = 0

    func take(self, wanted: u8) -> bool {
        match self.tape[self.pos].kind {
            Mark(c) if c == wanted => {
                self.pos = self.pos + 1
                return true
            }
            _ => { return false }
        }
    }

    func atom(self, const memory: [i64]) -> Result<i64> {
        let at = self.tape[self.pos].at
        if self.take('(') {
            let n = self.expression(memory)?
            if !self.take(')') {
                return trouble(self.tape[self.pos].at, "expected )")
            }
            return Result<i64>.Ok(n)
        }
        match self.tape[self.pos].kind {
            Number(n) => {
                self.pos = self.pos + 1
                return Result<i64>.Ok(n)
            }
            Name(slot) => {
                self.pos = self.pos + 1
                return Result<i64>.Ok(memory[slot])
            }
            Large => { return trouble(at, "out of range") }
            _ => { return trouble(at, "expected operand") }
        }
    }

    func product(self, const memory: [i64]) -> Result<i64> {
        var n = self.atom(memory)?
        var more = true
        while more {
            let at = self.tape[self.pos].at
            if self.take('*') {
                let right = self.atom(memory)?
                n = bounded(n * right, at)?
            } else if self.take('/') {
                let right = self.atom(memory)?
                if right == 0 { return trouble(at, "division by zero") }
                n = n / right
            } else {
                more = false
            }
        }
        return Result<i64>.Ok(n)
    }

    func expression(self, const memory: [i64]) -> Result<i64> {
        var n = self.product(memory)?
        var more = true
        while more {
            let at = self.tape[self.pos].at
            if self.take('+') {
                let right = self.product(memory)?
                n = bounded(n + right, at)?
            } else if self.take('-') {
                let right = self.product(memory)?
                n = bounded(n - right, at)?
            } else {
                more = false
            }
        }
        return Result<i64>.Ok(n)
    }

    func answer(self, const memory: [i64]) -> Result<i64> {
        let n = self.expression(memory)?
        match self.tape[self.pos].kind {
            End => { return Result<i64>.Ok(n) }
            _ => { return trouble(self.tape[self.pos].at, "unexpected token") }
        }
    }

    func calculate(self, var memory: [i64]) -> Result<i64> {
        match self.tape[self.pos].kind {
            Name(slot) => {
                self.pos = self.pos + 1
                if self.take('=') {
                    let n = self.answer(memory)?
                    memory[slot] = n
                    return Result<i64>.Ok(n)
                }
                self.pos = self.pos - 1
            }
            _ => {}
        }
        return self.answer(memory)
    }
}
