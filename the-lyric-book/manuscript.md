[*In memory of my father, Doug Cox.*]{#dedication}

# The Lyric Book

Bill Cox with Cadence

First Edition, 2026

Copyright © 2026 Bill Cox

The original code examples in this book are licensed under the [Apache License, Version 2.0](https://www.apache.org/licenses/LICENSE-2.0).

## Preface

Lyric is a memory-safe systems programming language. I've been designing it with Cadence, my AI programming partner. We think the innovations each of us has brought to Lyric could, together, make it the fastest language for memory-intensive applications.

Consider two questions. How many objects do I have to visit to get my answer? When I fetch a field of one of those objects, what else comes along for the ride? In Lyric I can declare the links I want to follow and, without changing a line of my program, try storing the fields of each object together or storing the same field of many objects together.

I didn't start designing Lyric because I wanted another way to spell a loop.

Suppose we move one input pin of a gate from wire A to wire B. Ask the pin which wire it's on. B. Ask B which pins it drives. There's our pin. So far, so good.

Now ask A.

If the pin is still on A's list, we have a bug. We can have this bug in a program that has never leaked a byte, followed a bad pointer or gone off the end of an array. In fact we haven't freed anything. We still need the gate, the pin and both wires.

I spent years writing software to design integrated circuits. In a big circuit, computing the delay of a gate can be the easy part. Try finding every gate whose delay you have to recompute after moving that pin. How long that takes depends a great deal on which way you can follow a wire.

I want to say *once* what it means to connect a pin to a wire. I want to go from the wire to its pins and from a pin to its wire. I don't want the fellow who writes the timing analyzer to have to know how many lists to fix. Particularly since there's a good chance that fellow will be me.

Lyric is statically typed. Its compiler generates C, which your C compiler turns into a native program. In Lyric we can declare a relationship, say who owns whom, and have the compiler generate the bookkeeping for both ends. The compiler also checks lifetimes. If a call might have destroyed the pin, it can object to our use of a handle we saved before the call.

It won't tell us we picked the wrong wire.

Deciding what to represent is still our job. That's the part of programming I like best. **Data structures are destiny.** At one point in this book we'll make a program do 8,256 next-link reads to get through a list of 128 items. We'll get it down to 128 without changing the list.

When Cadence and I keep making the same mistake, we have an interesting choice. We can try to get better at spotting it in a review. Or we can change the language so the compiler catches it. Sometimes we can arrange things so there's no longer any code to write in which to make the mistake.

Our bet is that Lyric, our coding agent Ensemble, and the model behind it can evolve together. One way we keep what we learn is to write a rather unusual book. It tells an agent how to build the Lyric compiler. When we fix a bug, we can go back to the chapter where we taught the agent to put it in, explain what we missed, and give it a program that distinguishes the repair from the bug. The second edition builds the compiler in Lyric. It compiles itself.

This is the other book. It's for you. You won't need an AI to read it, and you won't have to build a compiler. You'll need one to argue with. Chapter 1 shows you where to get it.

If you're impatient to see what happens to that pin, take the quick tour and skip to Chapters 8 through 12. If you've already written a program and the compiler won't let you run it, try Appendix E for the diagnostic and Appendix C for the lifetime rules. If it runs and gives the wrong answer, try asking A.


## Contents

### I. A Taste of Lyric

- 1. A Quick Tour
- 2. A Small Calculator

### II. The Language

- 3. Types, Values and Expressions
- 4. Functions and Control Flow
- 5. Arrays, Strings and Storage
- 6. Structs, Enumerations and Pattern Matching
- 7. Errors Are Values

### III. Data Structures Are Destiny

- 8. Objects and Relationships
- 9. Lifetimes and Memory Safety
- 10. Choosing a Data Structure
- 11. A Graph Problem

### IV. Programming in the Large

- 12. Modules, Packages and Interfaces
- 13. Generic Programming
- 14. The Standard Library
- 15. Cooperative Concurrency
- 16. Working with C
- 17. Writing Fast Lyric

### Reference

- Appendix A — Language Reference
- Appendix B — Types, Operations and Conversions
- Appendix C — Ownership and Lifetime Reference
- Appendix D — Standard Library Reference
- Appendix E — The Compiler and Toolchain
- Appendix F — Selected Exercise Solutions
- Index


# 1. A Quick Tour
A team folds. What happens to the players?

If the team owns its players, we have a rather severe rule for a recreational league. Before we get to the two lines of Lyric that express a more sporting arrangement, let’s get a program running.
## 1.1 Hello, Lyers!
Get the compiler from [lyriclang.org](https://lyriclang.org/). Keep `stdlib` beside `lyric`, put the directory containing `lyric` on your search path, and make sure you have a C compiler. On a Mac the Xcode Command Line Tools supply one.

```lyric tour-hello main.ly
package greeting

func main() {
    println("Hello, Lyers!")
}
```

```output tour-hello
Hello, Lyers!
```

Save the program as `main.ly` in an empty directory and run `lyric main.ly -o hello && ./hello`. Keep the `&&`. Otherwise, on a bad day, you can spend half an hour debugging yesterday’s executable.

Use the same command for the other single-file programs. When we want a complaint instead of an answer, check what the compiler objected to and where. A misspelled name won’t do for a lifetime error.

## 1.2 The lead
A goal for the home team is 1, a goal for the visitors −1. How big a lead did the home team squander?

```lyric tour-lead main.ly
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
```

```output tour-lead
Biggest home lead: 2
```

Starting `best` at zero counts the opening tie. Even if the visitors score every goal we’ll have something to report.

`[i32]` is a growable array of signed 32-bit integers. `const` lets us read the caller’s array without copying it. The arrow gives the result type. Locally, `var` allows reassignment and `let` fixes a binding. Conditions are Boolean; the parentheses are optional, the braces aren’t. The `f` invites us to put an expression inside a string.

## 1.3 Correcting a row
The scorekeeper credited a goal to the wrong side. We have one row per game. Save the first game three ways before correcting it. Which would you take to the audit?

```lyric tour-row main.ly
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
```

```output tour-row
-1
[1, 1, 1]
[-1, 1, 1]
[[1, 1, 1], [1, -1]]
```

All three declarations say `let`. The difference is on the right.

`goal` saved an integer. `row` borrowed the array at `games[0]`; that’s how we corrected the score. Only `record` can tell us how the whole game went before the correction. We paid for a copy of one game, not the season.

## 1.4 A borrow isn't a recipe
You might suppose `row` was an abbreviation for `games[0]`. Here’s how to tell.

```lyric tour-stale main.ly
package game

func main() {
    var games = [[-1, 1, 1]]
    let row = games[0]
    games.push([1, -1])
    println(row)
}
```

```reject tour-stale
LYC326 at main.ly:7:5
```

Line 7 is the print. The trouble is one line back. Appending a game may move the slot that describes game zero without moving a single goal. The borrow selected that slot.

Print the row before the append and select `games[0]` again afterward. We don’t need a copy or a shorter scope. We need a fresh look. An index works because appending leaves the old games in order. Sorting them would be another matter.

## 1.5 Who owns a player?
A player can wear 12 on one team and 4 on another. What disappears when the team folds is the player’s **registration**. We’ve found a third class and a place to put the shirt number.

Read the two `relation` lines first. How many owners must we lose to destroy a registration?

```lyric tour-shirt main.ly
package league

alias std.relations as relations

class Team {
    func Team(self) {}
}

class Player {
    name: [u8]
    func Player(self, const name: [u8]) {
        self.name = copy name
    }
}

class Registration {
    number: i32
    func Registration(self, team: Team, player: Player, number: i32) {
        self.number = number
        team.roster.append(self)
        player.entries.append(self)
    }
    final func finish(self) {
        println(f"Retiring shirt {self.number}")
    }
}

relation relations.DoublyLinkedList<Team:roster, Registration:team> owns
relation relations.DoublyLinkedList<Player:entries, Registration:player> owns

func main() {
    let team = Team()
    let player = Player("Sam")
    let entry = Registration(team, player, 12)
    assert(team.roster.first == entry)
    assert(player.entries.first == entry)
    println("Folding the team")
    team.destroy()
    println(player.name)
    println(player.entries.first == null)
    player.destroy()
}
```

```output tour-shirt
Folding the team
Retiring shirt 12
Sam
true
```

One. Both declarations say `owns`. Destroy either parent while the registration is attached and it goes too. Neither Sam nor the local handle `entry` keeps it alive.

The function named for a class constructs an object. `self` is that object. A player gets a private copy of the name. Strings are byte arrays, `[u8]`.

The first declaration gives a team a list called `roster` and a registration a way back called `team`. The second gives the player `entries` and the registration a second way home. The constructor puts **the same object** in both lists. The assertions check our work.

The finalizer `finish` tells us something the last `true` can’t. An empty list would be just as empty if we’d merely unhooked the registration. We heard the shirt being retired.

## 1.6 Whose turn is it?
The scorekeeper hands a result to an announcer, then corrects it. Which score gets announced? Which voice do we hear first?

```lyric tour-radio main.ly
package radio

func announce(lead: i32) {
    println(f"On air: {lead}")
    cooperate()
    println("Off air")
}

func main() {
    var lead = 2
    spawn announce(lead)
    lead = 1
    println(f"At the desk: {lead}")
    cooperate()
    println("Desk closed")
}
```

```output tour-radio
At the desk: 1
On air: 2
Desk closed
Off air
```

`spawn` prepares the argument now and queues the call for later. The announcer got 2. The desk still has the floor.

These are fibers taking turns on one operating system thread. `cooperate()` puts the current fiber at the back of the runnable queue and runs the one at the front. Returning from `main` ends its fiber. The worker still has an announcer to take off the air.

If the desk must retract a story before broadcast, we need a better protocol. Moving `cooperate()` around won’t change the integer we already sent.

## Exercises

**1.1** Two goals in succession were credited to the wrong side. Given their positions, correct the game in place. What is the least information you need to undo the correction? State what you assume about intervening edits.

**1.2** Give Sam a second team and shirt number 4. Fold the first team. Show that Sam is still on the second roster, wearing the right shirt, without using either saved registration handle. For a link you know is present, `player.entries.first!.number` reads the shirt number; the `!` fails at run time if the link is null. Now retire Sam. What should the second team see?

**1.3** Queue two announcements, one before the correction and one after it. Remove the desk's call to `cooperate()` but leave the announcer's in place. Predict all six lines before running the program. Which part of the answer depends on the queue being first-in, first-out?
# 2. A Small Calculator
The estimate says `12 + 3 * 4`. The invoice says 60. Somewhere in the accounting department there’s an adding machine with a multiplication key.

Let’s start with that machine. On the first trip through, follow where it stops reading and what it does with the answer. The language details can wait until Chapters 3 through 7.

## 2.1 The adding machine
Give it unsigned decimal numbers separated by plus signs and as many spaces as you like between tokens. For now keep the sum within a signed 64-bit integer.

```lyric calc-add main.ly
package adding

enum Token {
    Number(value: i64)
    Mark(ch: u8)
    End
}

func digit(c: u8) -> bool {
    return c >= '0' && c <= '9'
}

func scan(const line: [u8], var i: u64) -> Token {
    while i < len(line) && line[i] == ' ' { i += 1 }
    if i == len(line) { return Token.End }
    if !digit(line[i]) {
        let ch = line[i]
        i += 1
        return Token.Mark(ch)
    }
    var n = 0i64
    while i < len(line) && digit(line[i]) {
        n = 10 * n + (line[i] - '0')
        i += 1
    }
    return Token.Number(n)
}

func add(const line: [u8]) {
    var i = 0u64
    var sum = 0i64
    var need_number = true
    while true {
        match scan(line, i) {
            Number(n) if need_number => {
                sum += n
                need_number = false
            }
            Mark(ch) if !need_number && ch == '+' => {
                need_number = true
            }
            End if !need_number => {
                println(sum)
                return
            }
            _ => {
                println(f"error at byte {i}")
                return
            }
        }
    }
}

func main() {
    add("12 + 0034")
    add("12  0034")
    add("12 +")
}
```

```output calc-add
46
error at byte 8
error at byte 4
```

The `var` in `scan` gives us the caller’s cursor. Advancing a local copy would let us read 12 indefinitely. `0u64` and `0i64` settle the widths and signs. Single quotes give a byte; subtracting `'0'` converts a digit to its value. Test the bound first. `&&` won’t ask for a byte beyond the line.

A `Token` carries an integer, a punctuation byte or nothing. `match` tries the alternatives in order. In `Number(n) if need_number`, the pattern supplies the integer and the guard decides whether we’re ready for one. A second number falls through to `_`. So does a multiplication sign. At least the machine won’t send out that invoice.

## 2.2 There is no byte 8
Number the bytes from zero. In `12  0034`, byte 7 is the last `4`. The machine has pointed just past it. That's a reasonable place to report trouble in `12 +`, but in the second line the problem starts at byte 4.

Can we back up by the number of digits in the offending number? We have 34. We'd back up two bytes. The scanner has quietly thrown away two zeroes.

The scanner knows the right position for a remarkably short time: **after skipping spaces and before reading the first digit**. Save it then. Every kind of token needs the position, so put it alongside the choice of shapes, not inside each alternative.
## 2.3 A tape we can read twice
A letter at the front might begin `a * 4` or be the destination in `a = 4`. We’ll want to look ahead. For desk arithmetic we can afford to keep the whole tape.

Put `scan.ly`, `reader.ly` and `main.ly` together in a fresh directory. After the third file, run `lyric . -o calc && ./calc`. A directory build looks for `main` in package `main`. Leave the adding machine in its own directory.

```lyric calc-desk scan.ly
package main

const LIMIT: i64 = 2147483647

enum Kind {
    Number(value: i64)
    Name(slot: u8)
    Mark(ch: u8)
    Large
    End
}

struct Token {
    at: u64
    kind: Kind
}

func digit(c: u8) -> bool {
    return c >= '0' && c <= '9'
}

func scan(const line: [u8]) -> [Token] {
    var tape: [Token] = []
    var i = 0u64
    while i < len(line) {
        let start = i
        let c = line[i]
        if digit(c) {
            var n = 0i64
            while i < len(line) && digit(line[i]) {
                if n <= LIMIT { n = 10 * n + (line[i] - '0') }
                i += 1
            }
            if n > LIMIT {
                tape.push(Token(start, Kind.Large))
            } else {
                tape.push(Token(start, Kind.Number(n)))
            }
        } else {
            if c >= 'a' && c <= 'z' {
                tape.push(Token(start, Kind.Name(c - 'a')))
            } else if c != ' ' {
                tape.push(Token(start, Kind.Mark(c)))
            }
            i += 1
        }
    }
    tape.push(Token(i, Kind.End))
    return tape
}
```

A `struct` gives us both fields at once. Now `12  0034` gives a 12 at byte 0, a 34 at byte 4 and an end at byte 8. Spaces cost no tokens. An unfamiliar byte gets a mark; quietly skipping `$` would give `2$` a perfectly good value.

The display accepts −2,147,483,647 through 2,147,483,647. One more decimal digit on the largest legal number still fits in our `i64`. Once over the limit, stop multiplying but keep eating digits. A thousand nines make **one** bad token.

## 2.4 Who gets the asterisk?
Let addition add two products. Each reader leaves the first token it doesn’t want for its caller.

Follow `12 + 3 * 4`. The first `product` gets 12 from `atom` and stops at the plus. `expression` eats the plus and asks for another product. This time `product` sees the star after the 3 and keeps going. By the time `expression` gets its second number it’s 12. It never saw the star.

`Result<i64>` offers either `Ok` with an answer or `Err` with a `Status`. The `?` takes the answer or returns the failure immediately from the enclosing function.

```lyric calc-desk reader.ly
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
```

`take` is a bargain: if it says no, it hasn’t moved. All the methods borrow the same reader. `pos` counts tokens; `at` counts bytes. Save the slash’s position **before** reading the divisor in `12 / (3-3)`.

Why call `atom` for the divisor? Calling `product` would turn `20 / 5 / 2` into 20 divided by the integer quotient of 5 and 2. We’d get 10 instead of 2. Division truncates toward zero. A minus needs a left operand; write `0-3` for negative three.

Recursion enters only at an open parenthesis. Long sums cost iterations; deeply nested parentheses cost stack space. I wouldn’t offer this calculator as a service accepting arbitrary input from strangers.

Both factors have passed the display limit. Their product has magnitude less than 2^62, so we can check it **after** multiplying in `i64`. Try that argument with the largest `i64` as the display limit.

## 2.5 An answer, but not yet a sale
`expression` can’t insist on the end of the line. Sometimes it owes its caller a right parenthesis. `answer` can and does insist. Try following a perfectly good assignment with a dollar sign.

```lyric calc-desk main.ly
package main

func run(const line: [u8], var memory: [i64]) {
    var reader = Reader(scan(line))
    match reader.calculate(memory) {
        Ok(n) => { println(f"{line} -> {n}") }
        Err(problem) => { println(f"{line} -> {problem.message()}") }
    }
}

func main() {
    var memory: [i64] = []
    memory.resize(26)
    run("12  0034", memory)
    run("12 +", memory)
    run("12 + 3 * 4", memory)
    run("(12 + 3) * 4", memory)
    run("20 / 5 / 2", memory)
    run("(0-7)/3", memory)
    run("a = 12", memory)
    run("z = a * 4", memory)
    run("a = a + 1", memory)
    run("a = 2$", memory)
    run("a = 12 / (3-3)", memory)
    run("a + z", memory)
    run("(1 + 2", memory)
    run("2147483647 + 1", memory)
    run("999999999999999999999", memory)
}
```

```output calc-desk
12  0034 -> byte 4: unexpected token
12 + -> byte 4: expected operand
12 + 3 * 4 -> 24
(12 + 3) * 4 -> 60
20 / 5 / 2 -> 2
(0-7)/3 -> -2
a = 12 -> 12
z = a * 4 -> 48
a = a + 1 -> 13
a = 2$ -> byte 5: unexpected token
a = 12 / (3-3) -> byte 7: division by zero
a + z -> 61
(1 + 2 -> byte 6: expected )
2147483647 + 1 -> byte 11: out of range
999999999999999999999 -> byte 0: out of range
```

`resize(26)` supplies 26 zeroes. Each line gets a fresh reader. The memory belongs to `main`.

Only `calculate` can write memory. It tries a leading name, backs up one token if there’s no equals sign, and otherwise reads the entire right side with the old memory intact. If `answer` fails, `?` returns before the store. That’s why `a + z` is 61. A machine that printed the same complaints but deposited the 2 before noticing the dollar sign would give 50.

We haven’t taught `?` to undo anything. We’ve arranged that there’s nothing to undo.

## Exercises

**2.1** Let a minus sign introduce an atom. Make `2--3`, `-(2+3)*4` and `8/-3` work. Decide what `---2` means. How does your decision affect the claim about stack space in §2.4?

**2.2** A customer objects that forgetting to set `b` is indistinguishable from setting it to zero. Change the representation of a memory cell. Make `b = b + 1` fail on a new machine, `b = 0` succeed and a subsequent `b = b + 1` give 1. Point to the unset name, not the equals sign.

**2.3** Add simultaneous assignment, so `a,b = b,a` exchanges two values. What should `a,a = 1,2` do? Decide before coding. Show that an error at the very end of the second expression changes neither variable. How much of memory did you have to save?


# 3. Types, Values and Expressions

A job starts when the clock reads 250 and finishes when it reads 4. How long did it take?

Ten seconds, says the programmer. Four minutes and twenty-six seconds, says the customer. Both have excellent evidence.

## 3.1 One turn of the clock

Our clock ticks once a second and has an eight-bit hand. Sit beside it for 256 seconds and you’ll see 250 again. If we’re going to settle this argument we need to know something about the job.

Suppose no job lasts a whole turn.

```lyric clock-turn main.ly
package clockwork

func report(start: u8, finish: u8) {
    let ticks = finish !- start
    let end_point = (start as u16) + ticks
    println(f"{start} to {finish}: {ticks} seconds, ending at {end_point}")
}

func main() {
    report(10, 20)
    report(250, 4)
    report(4, 4)
}
```

```output clock-turn
10 to 20: 10 seconds, ending at 20
250 to 4: 10 seconds, ending at 260
4 to 4: 0 seconds, ending at 4
```

I like the two arithmetic signs in `report`. I want the subtraction to wrap. I’d be rather upset if the addition did.

`finish !- start` gives us −246 modulo 256, or 10. Of all the possible answers, 10 is the only one less than a turn and at least zero. Had the readings been equal, we’d have been just as dependent on that time limit.

For the report we’ve unrolled the dial. The latest possible end point is 255 + 255. Widen either operand to `u16` **before** adding. Widening the sum would be too late.

## 3.2 Where the width comes from

Both `total` and `next` have sixteen bits. Which one is zero?

```lyric clock-wide main.ly
package clockwork

func main() {
    let total: u16 = 255 + 1
    let hand = 255u8
    let next: u16 = hand !+ 1
    println(total)
    println(next)
    println((hand as u16) + 1)
    println(total !as u8)
}
```

```output clock-wide
256
0
256
0
```

The `1` in the second addition is a byte because `hand` is a byte. The sum wraps at eight bits. By the time we get around to widening it, the carry is gone. In the first addition neither operand has a type yet, so the declaration of `total` gets to choose.

An integer literal left to its own devices becomes an `i32`. A suffix settles the matter: `255u8`, `86_400u32`. The widths are 8, 16, 32 and 64; `i` means signed, `u` unsigned.

Here’s nearly the whole rule for mixing integers: Lyric will convert one operand to the other’s type if **every** value fits. A `u8` fits in an `i16`. Neither a `u32` nor an `i32` fits in the other. For their sum I’d convert one to `i64`. The compiler won’t go shopping for a third type.

For a comparison, forget that paragraph. Minus one is less than unsigned zero. Even if the zero is a `u64`.

## 3.3 What the compiler knows

Ordinary integer overflow is an error, including unsigned subtraction below zero. If the compiler can see the overflow in a constant expression it can refuse the program. Otherwise a failing check stops a safe build at run time.

There’s a curious distinction here. The compiler can tell us that `255u8 + 1` is too big, but it won’t accept `const TICKS: u16 = 60 * 60`. A `const` declaration supplies static data: literals, directly negated numbers, other constants or aggregates of constant data with every field supplied. Write `3_600` for the constant. If you’d rather show the arithmetic, write `let ticks: u16 = 60 * 60` inside the function.

Use `!+`, `!-` and `!*` when you mean arithmetic modulo 2^N on N-bit operands. `as` checks that an integer fits; `!as` takes the low bits at the **destination** width. That last distinction makes `-1i8` a particularly instructive number to convert. Modulo 65,536 it’s 65,535. Use `!as u8` first and widen the result, and it’s 255.

I wouldn’t turn off checks to make a clock work. `--unsafe` doesn’t promise to wrap.

## 3.4 A better clock

The manufacturer offers us sixteen bits. We accept. Then we read the fine print. One bit tells us whether we can believe the other fifteen.

```lyric clock-wire main.ly
package clockwork

const VALID: u8 = 128

func read_clock(high: u8, low: u8) {
    if high & VALID == 0 {
        println("no reading")
        return
    }
    let top = high & 127
    let ticks = ((top as u16) << 8) | low
    println(f"{high:08b} {low:08b}: {ticks}")
}

func main() {
    read_clock(1, 4)
    read_clock(129, 4)
    read_clock(255, 255)
}
```

```output clock-wire
no reading
10000001 00000100: 260
11111111 11111111: 32767
```

The shift takes its width from the left operand alone. Even `top << 8u64` would try to shift a byte by eight places, one too many. Once the count is legal, bits may fall off the end without complaint. A signed right shift copies the sign bit. That makes `-7 >> 1` equal to −4, whereas `-7 / 2` is −3. I generally leave the job of speeding up division to the compiler.

## 3.5 Which comes first?

In Lyric, `high & VALID == 0` masks the byte and tests the result. C reads it as `high & (VALID == 0)`. Since it isn’t, the C expression gives zero for every byte, including every bad reading.

I’d write `(high & VALID) == 0` in either language.

Precedence tells us which values to combine. It doesn’t tell us which to fetch first. Lyric evaluates operands from left to right. In `sample(2) + sample(3) * sample(4)` we fetch the 2 first and use it last. `&&` and `||` stop as soon as they know the answer. That’s how the calculator could test `i < len(line) && digit(line[i])` even on an empty line. Reverse the operands and we preserve the truth table and ruin the program.

## 3.6 The clock that lost a second

We finally get a clock with a `u64` counter. At one tick a second I’m willing to forget about wraparound. The plotting routine wants minutes as an `f32`.

```lyric clock-precision main.ly
package clockwork

func plot(start: u64, finish: u64) {
    let a = start as f32
    let b = finish as f32
    let seconds = finish - start
    println(f"{seconds} second job: {b - a} by subtraction")
    println(f"{(seconds as f32) / 60.0f32:.6f} minutes")
}

func main() {
    plot(16_777_215, 16_777_216)
    plot(16_777_216, 16_777_217)
    plot(16_777_217, 16_777_218)
}
```

```output clock-precision
1 second job: 1 by subtraction
0.016667 minutes
1 second job: 0 by subtraction
0.016667 minutes
1 second job: 2 by subtraction
0.016667 minutes
```

Three one-second jobs. The second vanishes and the third gets paid double.

At 16,777,216 the spacing between neighboring `f32` values becomes two. The reading 16,777,217 rounds to 16,777,216. It ends one job and starts the next, so a single rounding error spoils both measurements. Converting both readings to `f64` postpones the trouble from 2^24 to 2^53 seconds. Subtracting the integers first makes the accuracy depend on the length of the job instead of the age of the clock.

Crossing between integers and floating point takes an explicit `as`. Going back, the conversion truncates toward zero and checks the range. `60.0` is an `f64`; the suffix in `60.0f32` keeps the division in single precision. Dividing the integers first would be an extraordinarily effective way to lose every job under a minute.

## 3.7 A broken alarm

The alarm should sound unless a measured fraction lies between zero and one, inclusive. One programmer tests for bad readings. Another tests for good ones.

```lyric clock-alarm main.ly
package clockwork

func alarm(part: f64, whole: f64) {
    let x = part / whole
    let outside = x < 0.0 || x > 1.0
    let inside = x >= 0.0 && x <= 1.0
    println(f"{x}: outside {outside}, inside {inside}, equal to itself {x == x}")
}

func main() {
    alarm(1.0, 2.0)
    alarm(1.0, 0.0)
    alarm(1.0, -0.0)
    alarm(0.0, 0.0)
}
```

```output clock-alarm
0.5: outside false, inside true, equal to itself true
inf: outside true, inside false, equal to itself true
-inf: outside true, inside false, equal to itself true
nan: outside false, inside false, equal to itself false
```

Zero divided by zero gives a NaN. All four order tests fail. I’d sound the alarm on `!inside`. The instrument that tests for bad readings misses the case where the instrument itself has failed.

Appendix B has the precedence, conversion and display tables, including what happens at the ends of the number line.

## Exercises

**3.1** The customer won't guarantee that jobs take less than 256 seconds, but will let you read the dial periodically. State the weakest bound you need on the interval between consecutive readings. Accumulate elapsed time in a `u64`. Can you tell from the readings alone that the bound was violated?

**3.2** Compute the average of two `u64` readings, rounding down, without floating point, a wider type or wrapping. Try zero and the largest `u64`, then two copies of the largest `u64`. Find a second solution using the bits the readings have in common. Why can't its final addition overflow?

**3.3** Use the two-byte clock of §3.4 to time a job that takes less than one turn. An engineer proposes removing the validity bit, reconstructing the readings as `u16` and using `!-` as in §3.1. Give the shortest job that can expose the mistake. Repair the calculation without changing the wire format.


# 4. Functions and Control Flow
The units digit arrives first. The tens digit arrives second. The routine that puts them together was written by somebody who reads from left to right.

## 4.1 Argument order
```lyric digit-order main.ly
package digits

func mark(n: i32) -> i32 {
    println(n)
    return n
}

func pair(tens: i32, units: i32) -> i32 {
    return 10 * tens + units
}

func main() {
    println(pair(units: mark(2), tens: mark(1)))
}
```

```output digit-order
2
1
12
```

The first two lines tell us **when** the arguments were evaluated. The third tells us **where** they went. Addition would have made a poor test.

Evaluate the receiver first, then the written arguments once each from left to right. Positional arguments fill successive parameters. Once you name one, name the rest. `pair(1, units: 2)` works; `pair(1, tens: 2)` supplies the tens digit twice.

A parameter name is part of the service you offer callers. You can break their programs by changing one without changing a single type.

## 4.2 Values and slots
```lyric digit-take main.ly
package digits

func take(var n: u32) -> u32 {
    let digit = n % 10
    n /= 10
    return digit
}

func report(before: u32, digit: u32, after: u32) {
    println(f"{before} gives {digit}, leaving {after}")
}

func main() {
    var number = 12u32
    report(number, take(number), number)
    report(number, take(number), number)
}
```

```output digit-take
12 gives 2, leaving 1
1 gives 1, leaving 0
```

The first `number` saves 12. The second designates the place where 12 is stored. `take` writes 1 there. The third saves 1. The arguments look remarkably alike for the work they do.

Look for `var` on the parameter, not at the call. It requires an initialized writable slot of exactly the declared type. `take(12u32)` would give the right digit but leave the quotient in the wastebasket. It’s illegal.

A plain scalar parameter saves a value. A plain array, tuple or struct parameter borrows writable storage. `const` restricts writes through that name. It doesn’t take a photograph.

```lyric digit-view main.ly
package digits

func advance(var n: u32) -> u32 {
    n /= 10
    return n
}

func show(const old: u32, const row: [u32], now: u32) {
    println(f"{old} {row[0]} {now}")
}

func main() {
    var data = [12u32]
    show(data[0], data, advance(data[0]))
    data[0] = 12
    show(data[0], copy data, advance(data[0]))
}
```

```output digit-view
12 1 1
12 12 1
```

Both calls borrow their second argument. What differs is whose storage they borrow. Only the second pays for a private array.

## 4.3 Defaults and inference
```lyric digit-weight main.ly
package digits

const NORMAL: u32 = 1

func weighted(weight: u32 = NORMAL, digit: u32) -> u32 {
    return weight * digit
}

func main() {
    println(weighted(3, 7))
    println(weighted(digit: 7))
    println(weighted(digit: 7, weight: 0))
}
```

```output digit-weight
21
7
0
```

An omission is a hole, not a special value. Zero really means zero. `weighted(7)` would supply the weight and omit the required digit. For a new interface I’d put the digit first.

After the written arguments come the defaults, afresh in declaration order. Use static data (§3.3) or `null` for a nullable handle. No calls, no other parameters, no missing struct fields and no `var` defaults. The compiler checks even the defaults nobody uses.

A literal array default can give each call fresh writable storage. A named constant array is read-only. And if the compiler needs an argument to infer a type, the default gets no vote (§13.2).

## 4.4 The first digit of zero
How many digits has zero? A loop starting with `while n > 0` has a rather unusual answer.

```lyric digit-leading main.ly
package digits

func describe(number: u32) {
    var n = number
    var last: u32
    var count = 0
    do {
        last = n % 10
        n /= 10
        count += 1
    } while n > 0
    let noun = if count == 1 { "digit" } else { "digits" }
    println(f"{number}: {count} {noun}, first {last}")
}

func main() {
    describe(0)
    describe(9)
    describe(1002)
}
```

```output digit-leading
0: 1 digit, first 0
9: 1 digit, first 9
1002: 4 digits, first 1
```

Since the `do` block runs at least once, `last` is initialized when we print it. With the test at the top the compiler would have good reason to object.

Notice that `if` is an expression. Its value is the last expression in the selected branch. Don’t put a semicolon after it unless you’d like to throw the answer away.

## 4.5 A loop with the test in the middle
The digits arrive on a wire, units first. Each is a number from 0 to 9, not a printing character. A byte of 255 ends a field. We must read a byte before we know whether to add it. I’d like to write that read once, and above all to **do** it once.

```lyric digit-wire main.ly
package digits

struct Reader {
    data: [u8]
    pos: u64 = 0

    func more(const self: Reader) -> bool {
        return self.pos < len(self.data)
    }

    func read(self) -> u8 {
        let b = self.data[self.pos]
        self.pos = self.pos + 1
        return b
    }

    func field_sum(self) -> u64 {
        var total = 0u64
        do {
            let b = self.read()
        } while b != 255 {
            total += b
        }
        return total
    }
}

func main() {
    var input = Reader([2u8, 1, 255, 255, 9, 255])
    while input.more() {
        let sum = input.field_sum()
        println(f"sum {sum}, next byte at {input.pos}")
    }
}
```

```output digit-wire
sum 3, next byte at 3
sum 0, next byte at 4
sum 9, next byte at 6
```

The first block runs once more than the second. For the empty field we consumed one byte and added nothing. `b` lasts through the test and the second block, not past the loop. Each trip gets a new one. A nested declaration can’t hide a visible name.

`more` promises a first byte, not a final separator. On a truncated field we’d eventually fail a bounds check. Let’s allow end of input to end a field, too.

## 4.6 Who gets control after `yield`?
There’s no `break` or `continue`. I usually give a search a function and return the answer. But which function returns when two of them share the loop?

```lyric digit-search main.ly
package digits

func start() -> u8 {
    println("separator requested")
    return 255
}

struct Reader {
    data: [u8]
    pos: u64 = 0

    func more(const self: Reader) -> bool {
        return self.pos < len(self.data)
    }

    func read(self) -> u8 {
        let b = self.data[self.pos]
        self.pos = self.pos + 1
        return b
    }
}

func field(input: Reader, stop: u8) -> gen u8 {
    while input.more() {
        let b = input.read()
        if b == stop { return }
        yield b
        println(f"resumed after {b}")
    }
}

func bad(input: Reader) -> bool {
    for digit in field(input, start()) {
        println(f"inspect {digit}")
        if digit > 9 { return true }
    }
    println("end of field")
    return false
}

func main() {
    var wire = Reader([2u8, 1, 255, 3, 17, 4, 255])
    println(bad(wire))
    println(wire.pos)
    println(bad(wire))
    println(wire.pos)
}
```

```output digit-search
separator requested
inspect 2
resumed after 2
inspect 1
resumed after 1
end of field
false
3
separator requested
inspect 3
resumed after 3
inspect 17
true
5
```

What happened to “resumed after 17”? We got the 17. Nobody asked for another digit.

The compiler expands `field` at the consuming loop. Picture the body of that loop inserted at the one `yield`, with the names and the two destinations for `return` kept straight. Arguments run once per traversal. The plain `Reader` parameter borrows the original struct, so `read` advances `wire.pos` back in `main`.

The producer’s `return` at 255 ends the loop. The consumer’s `return true` leaves `bad` itself. We’re pointing at 4, still inside the second field. If handing over a byte counts as consuming it, advance **before** handing it over. After `yield` is a terrible place to promise cleanup.

There’s no suspended iterator object. Each use can add code, and each value handed over can cost a copy. For bytes I wouldn’t worry. For an array of arrays I would.

## 4.7 Recursion and the other end of the number
A generator can’t expand itself recursively. An ordinary function can use the stack to get the digits of a number out in the order we usually read them.

```lyric digit-dots main.ly
package digits

func dotted(n: u64) {
    if n >= 10 {
        dotted(n / 10)
        print(".")
    }
    print(n % 10)
}

func main() {
    dotted(0)
    println("")
    dotted(1002)
    println("")
    dotted(18_446_744_073_709_551_615)
    println("")
}
```

```output digit-dots
0
1.0.0.2
1.8.4.4.6.7.4.4.0.7.3.7.0.9.5.5.1.6.1.5
```

The largest `u64` needs twenty calls at most. I’d make a different bargain for a wire a million digits long. If the first byte must come out last and the wire can be read only once, somebody has to remember it.

## Exercises

**4.1** Write `put` to undo `take` on a `u32`: given a quotient and a single digit, restore the old number in the caller's slot. Make it work for arbitrary inputs, returning false and leaving the slot unchanged on an invalid digit or overflow. Check the boundary without running a wider arithmetic operation. Why is restoring a number easier than restoring the original field on the wire?

**4.2** Change `bad` so that the next call always starts at the next field, even after an error. Report only the first bad byte and its position. Don't inspect the rest of the field for digit validity, don't duplicate the separator test, and don't lose an empty field. Which line in the trace must now appear after `inspect 17`?

**4.3** Print the dotted digits of any `u64` from left to right without recursion, an array or converting the number to text first. Find the highest power of ten needed without ever computing the next higher power. Count the divisions in your solution and in `dotted`. Which comparison, if any, would you expect a stopwatch on the printing program to settle?


# 5. Arrays, Strings and Storage
The number is 12. The customer insists it isn’t 12. It’s 0012.

We could keep the width along with the number. Then the customer sends a hundred digits.

## 5.1 Reading backwards
These are still the digits on the wire in Chapter 4. Two arrives as 2, not 50. Units first, 255 after every field, even an empty one.

```lyric tape-lines main.ly
package tape

func display(const wire: [u8]) {
    var line: [u8] = []
    for b in wire {
        if b == 255 {
            var i = len(line)
            while i > 0 {
                i -= 1
                print(line[i])
            }
            println("")
            line.truncate(0)
        } else {
            line.push(b)
        }
    }
}

func main() {
    display([2u8, 1, 0, 0, 255, 255, 0, 255])
}
```

```output tape-lines
0012

0
```

Starting at `len(line) - 1` and testing `i >= 0` gets both ends wrong. The length is unsigned, a `u64`. Start one past the end and subtract **after** the test. On the empty field we do exactly the right amount of arithmetic.

## 5.2 Length and capacity
Where did the digits go after the newline? Their places are available for the next line. The digits themselves are gone.

```lyric tape-space main.ly
package tape

func main() {
    var a = [7]
    a.reserve(16)
    let room = capacity(a)
    println(room >= 16)
    println(a)
    a.resize(3)
    a[1] = 8
    a.push(9)
    println(a)
    a.truncate(1)
    a.resize(4)
    println(a)
    a.truncate(0)
    println(f"{len(a)} {capacity(a) == room}")
    a.resize(0)
    println(f"{len(a)} {capacity(a)}")
}
```

```output tape-space
true
[7]
[7, 8, 0, 9]
[7, 0, 0, 0]
0 true
0 0
```

`reserve(16)` asks for room for at least sixteen elements in all, not sixteen more. Only `resize` and `push` here give us new elements to read. Growing by `resize` supplies the element type’s default. The 8 and 9 didn’t come back. That’s no promise to scrub discarded data from memory.

For eighty-column cards I’d reserve 80 once and truncate between cards. After the one ten-megabyte line of the year I might prefer `resize(0)`. It gives up the allocation even if the length is already zero.

## 5.3 Bytes and text
If we know the field length we can put the first digit straight into its final position. We’ll also save a call to the printer per digit.

```lyric tape-text main.ly
package tape

func text(const digits: [u8]) -> [u8] {
    var line: [u8] = []
    var i = len(digits)
    line.resize(i)
    for digit in digits {
        i -= 1
        line[i] = '0' + digit
    }
    return line
}

func main() {
    let label = text([2u8, 1, 0, 0])
    println(label)
    println(label[0])
    println(label.equals("0012"))
    println(label.equals("12"))
    println(len(text([])))
}
```

```output tape-text
0012
48
true
false
0
```

`'0'` is 48. `"0"` is an array containing 48. `0u8` is quite another byte. A byte prints as a number; an array of bytes prints as the bytes themselves. That’s the entire difference between a string and a byte array in Lyric: what we intend to do with it.

Compare contents with `equals`, not `==`. A zero byte neither ends the array nor stops comparison. Source is UTF-8, but a subscript counts bytes. Reversing the two bytes of `é` gives bad UTF-8. The trick in `text` works because each decimal digit occupies one byte.

## 5.4 A value, a slot and a copy
We’ve changed a byte through a borrow. Can we replace the entire array?

```lyric tape-slot main.ly
package tape

func issue(card: [u8]) {
    card = "next"
    println(card)
}

func reset(var line: [u8]) { line = [] }

func main() {
    var current = "old"
    issue(copy current)
    println(current)
    var slot = current
    issue(slot)
    println(current)
    reset(slot)
    println(len(current))
}
```

```output tape-slot
next
old
next
next
0
```

`var slot = current` gives the same place another writable name. Assigning through that name replaces what the place holds. It doesn’t redirect the borrow.

Why put `var` on `reset` if `issue` can already replace the card? Look at the first call. We’ve just issued a new card to a temporary and thrown it away. `reset` insists on an existing writable slot of exactly the right type. Even a fresh writable string literal won’t do.

A named `const` array, on the other hand, has permanent read-only storage. Use `copy` to get something you can stamp. For the special rule on assignment to a whole global, see §C.2.

## 5.5 Rows, columns and the price of a visit
Batch the cards. Reserve room for twelve rows, then for eighty bytes in just the first row. What did we buy for the second row?

```lyric tape-rows main.ly
package tape

func main() {
    var batch = ["0012", "", "0"]
    batch.reserve(12)
    batch[0].reserve(80)
    let archive = copy batch
    println(f"{capacity(archive)} {capacity(archive[0])}")
    for card in batch {
        println(f"{len(card)} {capacity(card)}")
    }
    for ref card in batch {
        if len(card) > 0 { card[0] = '*' }
    }
    println(batch)
    println(archive)
    println(capacity(batch[0]) >= 80)
}
```

```output tape-rows
3 4
4 4
0 0
1 1
["*012", "", "*"]
["0012", "", "0"]
true
```

Nothing. The second row needn’t even have a first column.

`copy batch` copies every row. At each level capacity becomes length. The archive has room for three rows and the first has room for four bytes. Copying stops at a class handle; it doesn’t duplicate the object.

Now look at the first loop. Four again! `for card in batch` copied a row just to find out how long it was. For a read-only census I’d use an index and add up `len(batch[i])`. To stamp the originals, `for ref` selects the actual slots. Keep the outer backing stable throughout either walk.

## 5.6 The batch is still there
```lyric tape-stale main.ly
package tape

func main() {
    var rows = ["12"]
    rows.reserve(8)
    let first = rows[0]
    rows.push("3")
    println(first)
}
```

```reject tape-stale
LYC326 at main.ly:8:13
```

There’s plenty of room. Even if the outer array moved, why would the bytes of `"12"` have to move?

![Before push, first borrows the slot for row zero. The slot locates two bytes in separate storage.](figures/row-slot.svg)

They wouldn’t. `first` borrows the slot that describes the row. The compiler doesn’t use our capacity arithmetic to excuse a possible relocation of that slot. A reservation is a performance decision.

```lyric tape-later main.ly
package tape

func grow(rows: [[u8]]) -> u64 { rows.push("3"); return len(rows) }
func show(const row: [u8], count: u64) { println(row); println(count) }

func main() {
    var rows = ["12"]
    show(rows[0], grow(rows))
}
```

```reject tape-later
LYC326 at main.ly:8:10
```

The first argument is already selected when `grow` runs. Compute the count first and select the row afterward. Or, for yesterday’s contents, pass `copy rows[0]` before calling `grow`. A copy isn’t a cure for a stale borrow. Make it while the original is still good.

## 5.7 Taking the buffer along
Suppose we want to keep every line. We could push the finished line into the batch and truncate our working buffer. Or we could hand over the buffer itself.

```lyric tape-transfer main.ly
package tape

func main() {
    var line = "0012"
    line.reserve(80)
    var rows: [[u8]] = []
    rows.push(line)
    rows.push(replace(line, []))
    line.push('7')
    println(f"{rows[0]} {capacity(rows[0])}")
    println(f"{rows[1]} {capacity(rows[1]) >= 80}")
    println(line)
}
```

```output tape-transfer
0012 4
0012 true
7
```

`replace` selects the slot once, prepares the replacement, takes what’s now in the slot and installs the new value. Instead of destroying the displaced value it returns it, spare room and all. See §C.2 for why “now” matters.

Would you still reserve eighty bytes on every line? We’ve just arranged to keep every allocation. On a million four-digit lines that’s seventy-six million extra bytes before we count the descriptors. Copy each line and reuse one scratch buffer? Suddenly I like that idea.

## Exercises

**5.1** Print the lines of §5.1 from a read-only array with no second array, no recursion and no search for a preceding separator. Visit each digit at most twice. What information must you keep when the next field is empty? What changes if the wire is delivered in two buffers and the first must be returned before you get the second?

**5.2** Store a batch as one byte array and an array of offsets. Make both the length and the starting position of any field available without scanning. Represent an empty batch, a batch of one empty field, and two consecutive empty fields at the end of a nonempty batch. Which offsets survive a relocation of the byte array? Which survive inserting a digit at the front of the first field?

**5.3** Remove empty rows from a batch in place, preserving order. Use a read position and a write position. Transfer a row only when the positions differ; leave an empty array behind. Truncate once at the end. How would you distinguish a solution that copies all the rows from one that transfers them, without a clock or a look at the generated code?


# 6. Structs, Enumerations and Pattern Matching
The calculator can point to the first zero in `12  0034   5`. Now underline the offending number. How many bytes?

Two, says the arithmetic unit. Seven, says the next token. They’re both wrong.

## 6.1 Where a token ends
Save the stopping position as well as the starting position, **before** skipping spaces.

```lyric ink-span main.ly
package ink

struct Span {
    at: u64
    past: u64

    func width(const self: Span) -> u64 {
        return self.past - self.at
    }

    func underline(const self: Span, const line: [u8]) {
        println(line)
        var i = 0u64
        while i < self.at { print(" "); i += 1 }
        while i < self.past { print("^"); i += 1 }
        println("")
    }
}

func next(const line: [u8], var i: u64) -> Span {
    while i < len(line) && line[i] == ' ' { i += 1 }
    let start = i
    while i < len(line) && line[i] != ' ' { i += 1 }
    return Span(start, i)
}

func main() {
    let line = "12  0034   5"
    var i = 0u64
    let first = next(line, i)
    let second = next(line, i)
    let third = next(line, i)
    println(f"{first.width()} {second.width()} {third.at - second.at}")
    second.underline(line)
    println(next(line, i).width())
}
```

```output ink-span
2 4 7
12  0034   5
    ^^^^
0
```

The span includes `at` and excludes `past`. An empty span needs no special case. A pair of integers would do, but what was `p.1`? The length? The last byte? `past` settles the question and `width` settles the subtraction.

A span will survive moving the line to another allocation. Editing the line may make it a lie. And a tab will make a poor printing column out of a perfectly good byte position.

## 6.2 Constructing a struct
What if the scanner has to back up? Save the cursor. There’s a small trap in that advice.

```lyric ink-cursor main.ly
package ink

struct Cursor {
    byte: u64 = 0
    line: u64 = 1

    func advance(self, ch: u8) {
        self.byte = self.byte + 1
        if ch == '\n' { self.line = self.line + 1 }
    }
}

func main() {
    var here = Cursor()
    let view = here
    let saved = copy here
    for ch in "7\n" { here.advance(ch) }
    println(view)
    println(saved)
    here = Cursor { line: 9, byte: 42 }
    println(view)
}
```

```output ink-cursor
Cursor { byte: 2, line: 2 }
Cursor { byte: 0, line: 1 }
Cursor { byte: 42, line: 9 }
```

`view` borrows the record. It sees even the replacement. `saved` is the bookmark.

`Cursor()` requests both initializers. `Cursor(42, line: 9)` supplies both fields, as does the brace form. Supply every field without an initializer. A field initializer, unlike a parameter default, can call a function.

```lyric ink-order main.ly
package ink

func note(n: i32) -> i32 { print(n); return n }

struct Record {
    a: i32 = note(1)
    b: i32 = note(2)
    c: i32 = note(3)
    d: i32 = note(4)
}

func main() {
    let r = Record(d: note(8), b: note(6))
    println("")
    println(r)
    var rows: [Record] = []
    rows.resize(1)
    println(rows[0])
    rows[0] = Record()
    println("")
    println(rows[0])
}
```

```output ink-order
8613
Record { a: 1, b: 6, c: 3, d: 8 }
Record { a: 0, b: 0, c: 0, d: 0 }
1234
Record { a: 1, b: 2, c: 3, d: 4 }
```

Read `8613` in two parts. First the written inputs in written order, then the omitted fields in declaration order. Nobody computed 2 and 4 just to throw them away.

The quiet line is the one to watch. `resize` uses the inert defaults of the fields. It doesn’t run initializers. A shelf of blank cursors starts on line zero.

## 6.3 All the fields, or one of the alternatives?
A token has a span **and** a kind. Its kind is a number **or** a name **or** a mark, and so on. The conjunction gives us a struct. The alternatives give us an enumeration.

```lyric ink-token main.ly
package ink

struct Span { at: u64; past: u64 }

enum Kind {
    Number(value: i64)
    Name(slot: u8)
    Mark(ch: u8)
    Large
    End
}

struct Token {
    where_seen: Span
    kind: Kind

    func report(const self: Token, const line: [u8]) {
        let s = self.where_seen
        print(f"{s.at}: ")
        match self.kind {
            Number(n) => { println(f"number {n}") }
            Name(k) => { println(f"slot {k}") }
            Mark(c) if c == '+' => { println("plus") }
            Mark(c) => { println(f"mark {c}") }
            Large => {
                print("too big: ")
                var i = s.at
                while i < s.past { print([line[i]]); i += 1 }
                println("")
            }
            End => { println("end") }
        }
    }
}

func main() {
    let line = "a+0034$9999999999"
    let tape = [Token(Span(0, 1), Kind.Name(0)),
                Token(Span(1, 2), Kind.Mark('+')),
                Token(Span(2, 6), Kind.Number(34)),
                Token(Span(6, 7), Kind.Mark('$')),
                Token(Span(7, 17), Kind.Large),
                Token(Span(17, 17), Kind.End)]
    for t in tape { t.report(line) }
    println(tape[5].kind is End)
}
```

```output ink-token
0: slot 0
1: plus
2: number 34
6: mark 36
7: too big: 9999999999
17: end
true
```

`Kind.Number(34)` packs a tag and an integer. The pattern `Number(n)` goes the other way. We can’t ask for the slot of a number. We can still make `Kind.Name(255)`; it’s up to the scanner to stick to 26 letters.

`Large` needs no number. Its span is good for ten nines or a thousand. We kept two positions instead of allocating a spelling for every token.

## 6.4 When the type is enough
```lyric ink-union main.ly
package ink

func display(item: i64 | bool) {
    let line = match item {
        n: i64 => { f"integer {n}" }
        b: bool => { f"answer {b}" }
    }
    println(line)
}

func main() {
    display(0i64)
    display(false)
}
```

```output ink-union
integer 0
answer false
```

The anonymous union distinguishes zero from false by type. It can’t distinguish two uses of a byte. `u8 | u8` is just `u8`.

Lyric can supply a named enum’s tag when exactly one single-payload variant fits the argument’s type without widening. Give `Name` and `Mark` a byte apiece and that convenience disappears. I’d write the tag anyway. It saves the reader a search through the alternatives.

## 6.5 Bindings, guards and coverage
Exercise 2.2 asked us to distinguish an unset key from one set to zero. An array of flags would do, provided every assignment updates the right flag. We can dispense with the proviso.

```lyric ink-cell main.ly
package ink

enum Cell { Unset; Set(value: i64) }

func show(cell: Cell, wanted: i64) {
    match cell {
        Unset => { println("unset") }
        Set(n) if n == wanted => { println("found") }
        Set(0) => { println("zero") }
        Set(n) => { println(f"other: {n}") }
    }
}

func main() {
    var memory: [Cell] = []
    memory.resize(26)
    show(memory[1], 7)
    memory[1] = Cell.Set(0)
    show(memory[1], 7)
    show(memory[1], 0)
    memory[1] = Cell.Set(-3)
    show(memory[1], 7)
}
```

```output ink-cell
unset
zero
found
other: -3
```

The first variant supplies the inert default. Reverse the two and every key starts out set to zero. The old bug is back, beautifully typed.

`Set(0)` tests. `Set(n)` binds. To compare with `wanted`, use a fresh name and a guard. A bare name that isn’t a variant can introduce a binding instead of looking anything up.

A false guard gives the next arm a chance at the same subject. When zero is wanted, the guarded arm wins before `Set(0)` gets a turn. Guarded arms don’t establish coverage. A match must be exhaustive, even as a statement. Add a catchall `_` and the compiler won’t ask you what to do when somebody adds `Computing`.

## 6.6 One guard, two chances?
Take the first set cell if it’s positive. Or take the first positive cell. Try both on −2 and 9.

```lyric ink-pair main.ly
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
```

```output ink-pair
0 9
9 9
```

The two alternatives joined by `|` must bind the same names with the same types. The first match settles **which** alternative. A failed guard goes to the next arm, not the next alternative.

## 6.7 What did the pattern bind?
A guard spoils the first digit of a word and then declines it. What does the next arm get?

```lyric ink-copy main.ly
package ink

enum Word { Text(bytes: [u8]); End }

func decline(bytes: [u8]) -> bool {
    if len(bytes) > 0 { bytes[0] = '*' }
    println(bytes)
    return false
}

func main() {
    var line = "0034"
    let word = Word.Text(line)
    line[0] = '#'
    match word {
        Text(b) if decline(b) => { println("accepted") }
        Text(b) => { println(b) }
        End => {}
    }
    println(word)
    println(line)
}
```

```output ink-copy
*034
0034
Word.Text("0034")
#034
```

`Word.Text(line)` stored a value. The pattern then bound another value. `decline` borrowed the binding’s own array. The next arm sees the original digits. The guard’s printing, on the other hand, hasn’t been undone.

A copy for every guard tried can be expensive. If all you need is the tag, ask `word is Text`.

## 6.8 Nullable handles
```lyric ink-printer main.ly
package ink

class Printer {
    func Printer(self) {}
    func write(self, n: i64) { println(f"paper: {n}") }
}

func record(printer: Printer?, n: i64) {
    match printer {
        null => { println("no printer") }
        p => { p!.write(n) }
    }
}

func main() {
    let desk = Printer()
    record(null, 0)
    record(desk, 0)
    desk.destroy()
}
```

```output ink-printer
no printer
paper: 0
```

`Printer?` accepts a handle or `null`. The second arm binds the whole subject, still nullable. The arm order tells **us** it’s present. Postfix `!` checks that assertion in safe code. It can’t bring a destroyed printer back to life.

There’s no corresponding `i64?`. Use `Cell`. Now consider three answers: zero, no printer, and a printer that ran out of paper halfway down the page.

## Exercises

**6.1** Add spans to the scanner of §2.3. Underline a large number followed by three spaces and another number. Give a missing operand at end of line exactly one caret, even though `End` has width zero. Which function should make this exception? Arrange that the width of `End` is still zero when the parser asks.

**6.2** Give the calculator a spelling test. Two tokens are equal for this test if their original bytes are equal, even if they occur at different positions in different lines. Compare without allocating an array. Distinguish `34` from `0034`, and two oversized numbers that disagree only at the last digit. What if the two spans are empty?

**6.3** Store `Unset`, `Computing` or `Set` in each cell of a spreadsheet. Evaluating a formula may ask for the same cell indirectly. Specify the transitions that detect a cycle. After a failure halfway through a chain, which cells must you reset so a corrected formula can be tried again? Should a second request for a cell already computed during this evaluation count as a cycle?


# 7. Errors Are Values
What does the calculator print for `0 / b`?

If `b` is 3, zero. If it’s zero, division by zero. If we’ve never set it, we’d like to hear about that first. A machine that simplifies zero divided by anything to zero will be very fast and wrong twice.

## 7.1 When absence is an error
An unset key is a perfectly good thing to find on a tour of the keyboard. It’s a poor divisor. Leave `Unset` on the keyboard. Let the operation that needs a number complain.

```lyric key-divide main.ly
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
```

```output key-divide
0
StatusCode.InvalidArgument: division by zero
StatusCode.FailedPrecondition: unset
```

Use the calculator’s display range here. We aren’t offering to divide the most negative `i64` by −1.

`Result<T>` is an enum. `Ok` carries a `T`; `Err` carries a failure `Status`. I wrote out the tag on one success and one failure. Find the other two. In `fetch`, the bare status can go only into `Err`. In `divide`, the integer can go only into `Ok`.

The code is for programs. The message is for people. Change “unset” to “press a memory key first” without touching a caller. If you want to highlight `b`, keep its position. Don’t make the highlighter read English.

## 7.2 The two exits from `?`
The new key divides the accumulator by a series of numbers. If any division fails, leave the accumulator alone. We can afford one extra integer.

```lyric key-series main.ly
package desk

func legal(d: i64) -> Status {
    if d == 0 {
        return Status.error(StatusCode.InvalidArgument, "division by zero")
    }
}

func quotient(n: i64, d: i64) -> Result<i64> {
    legal(d)?
    return n / d
}

func apply(var acc: i64, const divisors: [i64]) -> Status {
    var n = acc
    for d in divisors { n = quotient(n, d)? }
    acc = n
}

func key(var acc: i64, const divisors: [i64]) -> Status {
    apply(acc, divisors)?
    println("stored")
}

func main() {
    var acc = 24i64
    for row in [[2i64, 0], [2i64, 3]] {
        let s = key(acc, row)
        if !s.is_ok() { println(s.message()) }
        println(acc)
    }
}
```

```output key-series
division by zero
24
stored
4
```

`Status` is a good return type for a command. Success is no news: fall off the end or write a bare `return`. A successful `Status` gives `?` the unit value. A successful `Result<T>` gives it the `T`.

On the first row, `legal` returns a failure on the second divisor. The `?` in `quotient` wraps it in `Err`; the one in `apply` takes it out again. `key` passes it on without printing “stored”. The **enclosing function’s** result type decides how to return the same failure.

Why 24 rather than 12? `n` is an integer snapshot. We put the store after the last possible failure. For an array accumulator, `var n = acc` would borrow the very storage we meant to protect.

## 7.3 Cleanup before returning
Suppose a spreadsheet marks a cell busy while evaluating its formula. A second visit means a cycle. Try the calculation again after supplying a missing number.

```lyric key-busy main.ly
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
```

```output key-busy
unset
cycle
unset
42
```

No cycle here. Not even a recursive call. `stuck` left a note saying it was still at work.

The repair takes one less punctuation mark. Save the **whole result**, clear the mark and return the result. Let `compute` use `?` at all twenty of its failure exits if it likes. We get control back from all twenty.

Only the call that set the mark owes us cleanup. The call that finds a busy cell must leave it alone.

## 7.4 Recover here or pass it on?
A desk remembers one display digit between sessions. No file means a new desk. Zero means somebody saved zero. An empty file is bad news.

Run once in an empty directory. This leaves a file called `digit` containing one raw byte, not the printing character. The compiler already loads `std.io`.

```lyric key-file main.ly
package desk

enum Memory { NewDesk; Saved(digit: u8) }

func save(const path: [u8], digit: u8) -> Status {
    if digit > 9 { return Status.error(StatusCode.OutOfRange, "not a digit") }
    let file = std.io.create_file(path)?
    let progress = file.write_all([digit])
    let closed = file.close()
    progress.status?
    assert(progress.written == 1)
    return closed
}

func read_digit(file: std.io.File) -> Result<Memory> {
    var buf = [255u8]
    if file.read(buf)? == 0 || buf[0] > 9 {
        return Status.error(StatusCode.DataLoss, "missing or bad digit")
    }
    let digit = buf[0]
    if file.read(buf)? != 0 {
        return Status.error(StatusCode.DataLoss, "extra byte")
    }
    return Memory.Saved(digit)
}

func load(const path: [u8]) -> Result<Memory> {
    match std.io.open_file(path) {
        Err(s) if s.code() is NotFound => { return Memory.NewDesk }
        Err(s) => { return Status.error(s.code(), f"open {path}: {s.message()}") }
        Ok(file) => {
            let answer = read_digit(file)
            let closed = file.close()
            let memory = answer?
            closed?
            return memory
        }
    }
}

func main() {
    let before = load("digit")
    println(before)
    assert(before is Ok)
    println(save("digit", 0).code())
    println(save("digit", 7).code())
    match load("digit") {
        Ok(Saved(n)) => { assert(n == 0); println(f"saved {n}") }
        Ok(NewDesk) => { println("lost file") }
        Err(s) => { println(s.message()) }
    }
}
```

```output key-file
Result.Ok(Memory.NewDesk)
StatusCode.Ok
StatusCode.AlreadyExists
saved 0
```

We recover from `NotFound` on **open**. A permission error is another matter. We may have a perfectly good old desk and no permission to read it. For other failures on open, keep the code and add the path. In a program that opens many files, saying which one failed can be worth more than a stack trace.

The first read demands a byte. The second demands **no** byte. Without that second read a perfectly good digit could hide a book’s worth of garbage.

`create_file` insists on a new file. Reading back the zero settles something `AlreadyExists` alone can’t: did our attempt to save 7 damage the old file?

Remember the printer. It ran out of paper after 300 bytes. We want both the error and the 300. That’s why `write_all` gives us a count and a status instead of a `Result<u64>`.

Separate the order of doing things from the order of asking how they went. In `load` we read, then close. By the time we ask `answer?`, the file is closed. Reverse the questions and a close failure wins. Move the first question up to the read itself and a read failure skips the explicit close.

This format detects an empty file. It doesn’t prevent one. A failed write can leave a file behind and make the retry fail on create.

## 7.5 Who has to look?
```lyric key-ignored main.ly
package desk

func main() { let s = Status.ok() }
```

```reject key-ignored
LYC304 at main.ly:3:15
```

Even success can get us into trouble. A `Status` or `Result` can’t be silently dropped. Inspect it, return it, or deliberately discard it with `let _ = operation()`. That last spelling runs the operation. It says nothing about success.

Our `main` returns unit. Where would a failure propagated with `?` go? Match the result there or inspect the status.

## 7.6 When failure is a bug
A bad digit on disk merits a polite reply. A successful write of one byte that wrote no bytes means the library or our understanding of it is broken. That’s what `assert` is for.

In safe code a failed assertion ends the program. So does unwrapping `null` or going off the end of an array. There’s no `Err` to catch and no promise of ordinary cleanup. Keep essential work outside assertions. In this compiler `--unsafe` still evaluates the condition but ignores a false answer.

An `Err` must carry a failing status. Can an `Ok` carry one too?

```lyric key-bench main.ly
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
```

```output key-bench
bench: no cable
printer: no paper
```

The bench did its job. The printer didn’t. Both complaints even have the same code. Only the outer tag tells us whether we reached the printer. With `Result<Status>` a bare status is ambiguous; write the tag.

## Exercises

**7.1** Give the series key in §7.2 a diagnostic that identifies the position of the bad divisor, counting from 1. Keep `quotient` useful to callers that don't have a series. Don't change the error code. What should an empty series do?

**7.2** Change the contract of `apply`: store as many quotients as possible, stopping at the first error. The caller needs to know how many divisions succeeded so it can fix the divisor and resume. Design the return type. Try `[2, 1, 0, 3]` starting at 24. Why can't the caller deduce progress by looking at the accumulator?

**7.3** Extend the experiment in §7.4 with an empty file, one containing the printing character `0`, and one containing the two raw bytes 0 and 7. Use a different new name for each. Distinguish missing, corrupt and good files without examining the message. Now suppose the path is `desk/digit` and the directory `desk` is missing. Is the `NotFound` policy still the one you want?


# 8. Objects and Relationships

We have two players named Sam. Somebody has just corrected the spelling of one of them to Pam. How many rosters must we edit?

I’d be disappointed if the answer were one.

## 8.1 Which Sam?

Put the name on the player. Anyone printing a roster can ask her for it. Now the office has to identify the right Sam just once.

```lyric league-transfer main.ly
package league

alias std.relations as relations

class League {
    func League(self) {}
}

class Player {
    name: [u8]
    func Player(self, league_owner: League, const name: [u8]) {
        self.name = copy name
        league_owner.players.append(self)
    }
}

relation relations.DoublyLinkedList<League:players, Player:home> owns

func main() {
    let east = League()
    let a = Player(east, "Sam")
    let b = Player(east, "Sam")
    println(a.name.equals(b.name))
    println(a == b)
    let first = east.players.first!
    println(first == a)
    first.name[0] = 'P'
    println(f"{a.name} and {b.name}")

    east.players.remove(a)
    assert(a.home.parent == null)
    assert(east.players.first == b)
    east.players.append(a)
    println(f"{east.players.first!.name} then {east.players.last!.name}")
    east.destroy()
}
```

```output league-transfer
true
false
true
Pam and Sam
Sam then Pam
```

The first two answers are the reason for having classes. The names compare equal. The players don’t. `first` and `a`, on the other hand, are two handles to the same player. We changed her name through one and printed it through the other.

Every class needs a constructor, even `League`. The player’s constructor copies the name so we can correct it without editing the caller’s bytes.

Read `League:players, Player:home` as two contributions to two classes. A league gets a list called `players`, with a `first` and a `last`. A player gets a role called `home`, with a `parent`, a `previous` and a `next`. There’s no Home object. The colon tells us what to call these fields and operations on this particular list.

If Pam is the only player, both her neighbors are null. Remove her and both are still null. To tell the difference, ask `a.home.parent`.

In the program, try replacing `east.players.remove(a)` with `a.home.parent = null`. The compiler objects (`LYC308`). East would still have Pam on its list. Call `remove` and the list fixes both ends, without searching for a player we’ve already found.

## 8.2 Moving a player

We took Pam off the list and put her back at the tail. What would have happened if we’d left out the second step?

East would have gone out of business without her.

`owns` applies to the **current** members. `east.destroy()` destroys them. `east.players.remove(a)` merely detaches Pam. In between removal and insertion she’s our responsibility. Letting the ordinary handle `a` go out of scope won’t dispose of her. Keeping it in scope won’t save her from East’s destruction either.

The list requires an unattached player on insertion and one of its own players on removal. It checks those requirements with assertions. If a transfer can be refused, settle that before taking her off the old list.

Now give each team a roster. We could put a second set of links on the player, quite independent of `home`. That lets Pam belong to a league and a team. On Saturday she plays for two teams. We could give her two team links.

That would work until Sunday.

## 8.3 A registration has two owners

Pam wears 12 on Red and 4 on Blue. Where do we put the number?

It’s a fact about neither Pam nor Blue alone. Make an object out of the fact that Pam plays for Blue. Call it a `Registration`.

![The league owns teams and players. Both Team and Player own registrations.](figures/league.svg)

The arrows run from owner to child. We can travel either way. The names at the ends of each arrow are the roles in the declaration.

![Red has 12. Blue has 4 and 7. Pam has 12 and 4. Sam has 7.](figures/shirts.svg)

Read a roster across and a player’s entries down. What’s next to shirt 4? On Pam’s list, 12 precedes it. On Blue’s, 7 follows it. There’s only one box for 4. The empty corner costs us nothing; we keep lists, not a rectangular table.

Here’s the whole league. Look for the two neighbors of shirt 4 in the last assertion before we correct Pam’s name. Then follow the shirts home.

```lyric league-shirts main.ly
package league

alias std.relations as relations

class League {
    func League(self) {}
}

class Team {
    name: [u8]
    func Team(self, owner: League, const name: [u8]) {
        self.name = copy name
        owner.teams.append(self)
    }
    func show(self) {
        for r in self.roster() {
            println(f"{self.name} {r.number}: {r.player.parent!.name}")
        }
    }
}

class Player {
    name: [u8]
    func Player(self, owner: League, const name: [u8]) {
        self.name = copy name
        owner.players.append(self)
    }
}

class Registration {
    number: i32
    func Registration(self, team: Team, player: Player, number: i32) {
        self.number = number
        team.roster.append(self)
        player.entries.append(self)
    }
    final func finish(self) { println(f"return {self.number}") }
}

relation relations.DoublyLinkedList<League:teams, Team:home> owns
relation relations.DoublyLinkedList<League:players, Player:home> owns
relation relations.DoublyLinkedList<Team:roster, Registration:team> owns
relation relations.DoublyLinkedList<Player:entries, Registration:player> owns

func main() {
    let club = League()
    let red = Team(club, "Red")
    let blue = Team(club, "Blue")
    let pam = Player(club, "Sam")
    let sam = Player(club, "Sam")
    let r = Registration(red, pam, 12)
    let b = Registration(blue, pam, 4)
    let s = Registration(blue, sam, 7)
    assert(red.roster.first == r && pam.entries.first == r)
    assert(blue.roster.first == b && pam.entries.last == b)
    assert(blue.roster.last == s && sam.entries.first == s)
    assert(b.player.previous == r && b.team.next == s)
    pam.name[0] = 'P'
    red.show()
    blue.show()

    println("fold Red")
    red.destroy()
    let remaining = pam.entries.first!
    assert(remaining.player.next == null)
    println(f"{remaining.team.parent!.name} {remaining.number}")

    println("retire Pam")
    pam.destroy()
    club.teams.first!.show()
    println("close league")
    club.destroy()
}
```

```output league-shirts
Red 12: Pam
Blue 4: Pam
Blue 7: Sam
fold Red
return 12
Blue 4
retire Pam
return 4
Blue 7: Sam
close league
return 7
```

`Team.show` walks one list and reads the other. `self.roster()` calls the list’s `each` generator. At each registration, `r.player.parent!` takes us straight to the player. One correction reached both rosters. We didn’t even have to know how many teams Pam played for.

What entitles us to that exclamation mark? The constructor attaches the registration to both parents and we never leave a half-attached registration in circulation. That last part is up to us.

Suppose Pam quits Blue before anybody folds. `blue.roster.remove(b)` would leave her proudly wearing number 4 for no team at all. A perfectly correct list operation can be a perfectly dreadful league operation.

Destroy the registration instead. Both lists lose it. Neither parent goes with it.

Now run the program as written. Folding Red takes 12 off Pam’s list. Retiring Pam takes 4 off Blue’s. Either parent can bring an attached registration to an end. When the league closes, we don’t care whether Blue or Sam goes first. Whoever goes first takes 7. The other finds an empty list.

Delete the `final` method and all three shirts still go back. We just lose the receipt.

## 8.4 A scout has no such authority

A scout keeps a shortlist and marks one player as first choice. The scout can tear up the list. The players should survive. Retire a player, though, and I’d like the scout’s list to get shorter without anybody having to find the scout.

```lyric league-retire main.ly
package league

alias std.relations as relations

class Player { func Player(self) {} }
class Scout { func Scout(self) {} }
relation relations.DoublyLinkedList<Scout:list, Player:watch> refs
relation relations.OneToOne<Scout:pick, Player:chosen> refs

func main() {
    let desk = Scout()
    let p = Player()
    desk.list.append(p)
    desk.pick.insert(p)
    assert(desk.list.first == p && desk.pick.child == p)
    p.destroy()
    println(desk.list.first == null)
    println(desk.pick.child == null)
    desk.destroy()
}
```

```output league-retire
true
true
```

The list and the first choice are two independent relationships. `OneToOne` leaves room for at most one child on the desk and one parent on the player. Both slots must be empty before `insert`. The two `refs` declarations give the desk no ownership of this ordinary player. Destroy the desk first and the player survives with both parent links cleared.

Now *drop* a player without retiring her. If she was first choice, remove her from `pick` as well as `list`. The library has never heard of our rule that the first choice must be on the shortlist. I’d put both removals in `Scout.drop` and give callers just one thing to remember.

## 8.5 Which declaration?

Choose the shape by counting in **both** directions. Choose the policy by imagining the parent’s funeral.

One place at either end suggests `OneToOne`. Many children with one parent apiece suggest a list. Many on both sides? Look for the shirt number. There’s often something you’ve been trying to store on the wrong object.

For ordinary children, `owns` destroys and `refs` detaches when the parent dies. Don’t translate `refs` as “weak pointer.” For a counted child, membership holds a reference. That’s a different bargain, and the subject of Chapter 9.

## Exercises

**8.1** Give each scout a list of observations instead of players. Two scouts can now watch Pam and disagree about her speed. Decide where the two ratings go. Demonstrate that losing one scout leaves the other's rating intact, and retiring Pam removes the remaining observation. Can the first choice now be an observation? What check is still necessary?

**8.2** In §8.3 add `Team.sign` returning `Status`. Refuse a player from another league, a number already in use on this team, or a second registration of the same player with this team. Don't create anything to undo on refusal. Which checks require a walk? Can two players named Sam still play together? Try the same number on a different team.

**8.3** The league wants last year's scoresheets to show who wore number 4 even if the team folds, the player retires and the number is reused. Should a scoresheet own the registration? Decide first what a correction to a player's name tomorrow ought to do to yesterday's box score. Give two plausible answers and a representation for each.

# 9. Lifetimes and Memory Safety
In §8.3 we went to some trouble to spell `blue` as `club.teams.first!`. We’d folded Red and retired Pam. We knew Blue was still in business. Didn’t the compiler?

## 9.1 What a saved handle buys
Give the teams no connections whatsoever.

```lyric lifetime-rivals main.ly
package league

class Team {
    code: i32
    func Team(self, code: i32) { self.code = code }
}

func fold(t: Team) { t.destroy() }

func main() {
    let red = Team(1)
    let blue = Team(2)
    fold(red)
    println(blue.code)
}
```

```reject lifetime-rivals
LYC330 at main.ly:14:13
```

No, it didn’t. Read `LYC330` backwards. Line 14 needs a live `Team`. Line 13 calls `fold`. Line 8 can destroy a `Team`. That’s a witness to a possible effect. It’s entirely convincing about what happens to Red and tells us nothing about Blue.

A call that folds a team can also destroy a registration without mentioning the class. Follow the `owns` arrows. A finalizer or the release of a counted field can start another cascade. Putting the operation in a helper won’t hide it from the caller’s lifetime check.

## 9.2 Reacquire or preserve?
Do we want Blue’s code or the code of the first remaining team? Put Gold between Red and Blue so we’ll know if we answered the wrong question.

```lyric lifetime-survivors main.ly
package league

alias std.relations as relations

class League { func League(self) {} }
class Team {
    code: i32
    func Team(self, club: League, code: i32) {
        self.code = code
        club.teams.append(self)
    }
}
relation relations.DoublyLinkedList<League:teams, Team:home> owns

func fold(t: Team) { t.destroy() }

func main() {
    let club = League()
    let red = Team(club, 1)
    let gold = Team(club, 3)
    let blue = Team(club, 2)
    assert(red != blue)
    {
        preserve blue
        fold(red)
        if club.teams.first != null {
            println(club.teams.first!.code)
        }
        println(blue.code)
    }
    club.destroy()
}
```

```output lifetime-survivors
3
2
```

For the 3 we needed only the league. `fold` can’t destroy it. Ask the list **after** the change. For the 2 we made a promise about Blue. If all we wanted was yesterday’s code we could have saved an integer.

`preserve blue` asserts that this particular team won’t be destroyed. I’ll sign that one. We made distinct teams, `fold` destroys only its argument, and neither team owns the other. Testing inequality wouldn’t be much help if folding Red could shut down the league.

Name a live, immutable, nonnullable ordinary local handle or by-value parameter. Only that binding gets the exception. The promise lasts to the end of its scope, including cleanup on early return. That’s why the braces end **before** we destroy the league.

In safe code an attempt to destroy Blue during the promise stops the program with `LYR016` before her finalizer runs. It doesn’t postpone destruction. Unsafe code assumes you kept your word.

## 9.3 A live object can lose its storage
```lyric lifetime-row main.ly
package league

class Team {
    games: [[i32]]
    func Team(self) { self.games = [[4, 7]] }
    func play(self) { self.games.push([7, 9]) }
}

func main() {
    let blue = Team()
    preserve blue
    let row = blue.games[0]
    blue.play()
    println(row)
}
```

```reject lifetime-row
LYC326 at main.ly:14:5
```

No `destroy` anywhere. We saved a slot in the array of games. Recording a game can move it. For the submitted lineup, copy the row before playing. For the current one, select it afterward.

Now suppose we don’t play a game. We just start another team.

![In a column layout the games descriptor for team 3 moves with the column. Its index remains 3.](figures/field-slot.svg)

An object isn’t necessarily an allocation. In the record layout `blue` can be a pointer. In the column layout think of it as team number 3. Each team’s `games` field describes an array. The descriptions sit side by side; the games don’t.

Adding a team can move the whole column. Blue is still number 3. A fresh selection takes slot 3 at the current base. Yesterday’s address of the field is useless. Adding a game can move one team’s rows; adding a team can move everybody’s descriptors. Neither has to move a single shirt number.

## 9.4 Who uses the registration next?
```lyric lifetime-visit main.ly
package league

alias std.relations as relations

class Team { func Team(self) {} }
class Registration {
    func Registration(self, t: Team) { t.roster.append(self) }
}
relation relations.DoublyLinkedList<Team:roster, Registration:team> owns

func cancel(r: Registration) { r.destroy() }

func main() {
    let blue = Team()
    let entry = Registration(blue)
    for r in blue.roster() { cancel(r) }
    blue.destroy()
}
```

```reject lifetime-visit
LYC330 at main.ly:16:30
```

Where’s the use after destruction? In the part of the loop we didn’t write. After `yield` the generator reads the registration’s `team.next`. One shirt is enough to expose the bug. We need it alive just to discover there isn’t another.

Saving the successor first won’t do in general. Retire a player with two shirts and the second may be the successor we saved. For a drain, let the list keep our place.

```lyric lifetime-drain main.ly
package league

alias std.relations as relations

class Team {
    func Team(self) {}
    func clear(self) {
        while self.roster.first != null {
            self.roster.first!.destroy()
        }
    }
}
class Registration {
    number: i32
    func Registration(self, t: Team, n: i32) {
        self.number = n
        t.roster.append(self)
    }
    final func finish(self) {
        let t = self.team.parent!
        assert(t.roster.first == self)
        println(f"return {self.number}")
    }
}
relation relations.DoublyLinkedList<Team:roster, Registration:team> owns

func main() {
    let blue = Team()
    let a = Registration(blue, 4)
    let b = Registration(blue, 7)
    blue.clear()
    blue.clear()
    println(blue.roster.first == null)
    blue.destroy()
}
```

```output lifetime-drain
return 4
return 7
true
```

The second call does nothing. The first takes constant work per shirt. And the assertion in `finish` checks something rather interesting. The dying registration is still on the roster.

## 9.5 The last word before teardown
A completed object's `final` method runs once when destruction begins, before the object's own links and fields are taken apart. Then generated code detaches it from its parents, handles its current children according to each relationship's policy, releases the remaining fields and reclaims the storage.

Don't depend on an order among the parents or among the child relationships. If a parent is itself being destroyed, it may already have lost its own parents. The final method gets a last look at **its object**, not a photograph of yesterday's league.

Only destruction calls the final method. It returns `unit`. It can't veto the operation, propagate an error to whoever set off the cascade, or save the object for another day. It can't suspend. It may not do something that can destroy another instance of its own class, even through a helper. The automatic destruction of children **after** the method returns is a different matter.

Keep the last word short. If the equipment manager can refuse a torn shirt, arrange the return while a caller can still do something about it.
## 9.6 When any holder will do
The printer wants to keep a draft after the editor removes it from the issue. Making the issue an owning parent gives exactly the wrong answer.

```lyric lifetime-proof main.ly
package press

alias std.relations as relations

class Issue { func Issue(self) {} }
value class Draft {
    score: i32
    func Draft(self, score: i32) { self.score = score }
}
relation relations.DoublyLinkedList<Issue:pages, Draft:issue> refs

func prepare(issue: Issue) {
    let draft = Draft(3)
    issue.pages.append(draft)
}

func main() {
    let issue = Issue()
    prepare(issue)
    let proof = issue.pages.first!
    issue.pages.first!.score = 4
    println(proof.score)
    issue.pages.remove(proof)
    assert(issue.pages.first == null && proof.issue.parent == null)
    issue.destroy()
    println(proof.score)
}
```

```output lifetime-proof
4
4
```

First the membership outlives `draft`. Then `proof` outlives the membership. The first 4 tells us the printer didn’t get a private copy. The second tells us it didn’t need the issue.

![Retiring Pam destroys the attached registration. Removing the draft from the issue leaves proof holding it.](figures/holders.svg)

Count holders, not links. The draft can be both first and last and still owe just one reference to the membership. Its backlink adds none. Removal disconnects the links before releasing that hold. A counted visit keeps the item alive, not in position. A cursor whose `next` just went null makes a very short walk.

An owning local or field holds a reference. A by-value parameter borrows the caller’s protection. Don’t call `destroy()` on a counted object. The last release makes it eligible for destruction; don’t make an appointment for the finalizer.

Make `Issue` counted too. Give the draft a field holding the issue instead of relying on the maintained backlink. Now each retains the other. Putting the code to break that cycle in a finalizer is wonderfully economical. It never runs.

## 9.7 Closing a shared file
The compiler ships `std.io`. Its file handles raise one more question: is the object alive, and is the file open? Run this in a scratch directory without a file called `score.txt`. It creates that file and leaves it there.

```lyric lifetime-file main.ly
package press

func report() -> Status {
    let file = std.io.create_file("score.txt")?
    {
        let writer = file
        let a = writer.write_all("A")
        assert(a.status.is_ok() && a.written == 1u64)
    }
    let b = file.write_all("B")
    assert(b.status.is_ok() && b.written == 1u64)
    let other = file
    let closed = other.close()
    if !closed.is_ok() { return closed }
    let late = file.write_all("C")
    assert(late.status.code() is FailedPrecondition)
    println(f"late bytes: {late.written}")

    let reader = std.io.open_file("score.txt")?
    var byte = [0u8]
    var text: [u8] = []
    while reader.read(byte)? != 0u64 { text.push(byte[0]) }
    assert(text.equals("AB"))
    println(text)
    return reader.close()
}

func main() {
    let status = report()
    if !status.is_ok() { println(status.message()) }
}
```

```output lifetime-file
late bytes: 0
AB
```

Ending `writer`'s scope gave up one counted reference. It didn't close the file; B got through. Calling `other.close()` changed the state of the one `File` both handles designate. The call through `file` was still perfectly safe. It failed. We read the file back a byte at a time so that even a stray C would spoil the answer.

The first two writes here are assertions about an experiment. A real writer must handle short progress and errors, including what to do about bytes already written (Chapter 14). We **return** the reader's close status and check the writer's before continuing. The library's final method can attempt a forgotten close. It can't tell the caller whether the scores got through.
## Exercises

**9.1** In §9.2 give Blue a second local name before `preserve blue`. Use that name instead of `blue` for the last print. Predict the diagnostic. Now suppose the league can fold *any* team, including Blue, and we must print Blue's code only if it survives. Design a solution using a `OneToOne` role from §8.4. Don't search by code or make Blue counted.

**9.2** Change §9.4 to cancel only even numbers, preserving the order of the survivors. Repeatedly searching from the head works. Give it an input on which it takes quadratic time. Then design a linear pass using a second, nonowning list of registrations to be cancelled. What removes a cancelled registration from this list? What if an earlier cancellation takes two registrations with it?

**9.3** In §9.6 put two drafts on the list. During a visit remove the current draft and print its score. Predict which scores are printed and which drafts remain on the list. Contrast that with repeatedly fetching the first draft. Which guarantee changed when we made the child counted, and which didn't?

# 10. Choosing a Data Structure
A player can’t be on two courts at once. The bookings for nine o’clock, in the order they came in, are A, B, B, A. Who gets the first phone call?

B. We were still in business after the second booking. The third was the first we couldn’t honor. Start with A and look ahead for another A and we’ll call the wrong player.

## 10.1 Look backwards
For each booking in turn look back for an earlier one by the same player. The expensive case is the one we hope for. With 10,000 bookings and no clash we make 49,995,000 comparisons.

If the league numbers its players from 1 through 500, use a table of 501 positions, initially zero. At booking *i* store *i* in the player’s slot unless somebody got there first. Then we have both numbers for the call.

Now merge two leagues. Keep the old codes, including `E17` and `W17`.

## 10.2 From a spelling to a player
The office needs to find a player by code even to change a phone number. Give the league an index. Don’t use the player’s name.

```lyric booking-index main.ly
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
```

```output booking-index
E17
X17
true
true
false
```

There are two lookups here. `std.sym` looks up bytes and keeps a private copy of each new spelling. `get_name()` copies them back out. The two Sams share a spelling. Only the two applicants for E17 have a problem. `try_insert` rejects the second without attaching her. We still owe Kim a `destroy`.

The league looks up symbols. Equality compares identities; the hash is cached. The child must hash the same key the index searches for, and compare the actual keys after a collision. Change the code while the player is indexed and a perfectly live player may become unfindable. Unlink first.

Symbols live until exit. For an endless stream of misspelled inquiries I’d consider indexing by privately held bytes instead.

## 10.3 Which order?
A hash index won’t tell us who booked first. Try a dense array of handles. Put a booking for player 9 ahead of A, B, B, A. Now cancel it.

```lyric booking-order main.ly
package league

alias std.relations as relations

class Session { func Session(self) {} }
class Booking {
    code: i32
    func Booking(self, s: Session, code: i32) {
        self.code = code
        s.dense.append(self)
        s.arrivals.append(self)
    }
}
relation relations.ArrayList<Session:dense, Booking:slot> refs
relation relations.DoublyLinkedList<Session:arrivals, Booking:session> owns

func main() {
    let s = Session()
    let cancel = Booking(s, 9)
    let a = Booking(s, 17)
    let b = Booking(s, 42)
    let c = Booking(s, 42)
    let d = Booking(s, 17)
    cancel.destroy()
    var dense: [i32] = []
    var arrivals: [i32] = []
    for r in s.dense() { dense.push(r.code) }
    for r in s.arrivals() { arrivals.push(r.code) }
    println(dense)
    println(arrivals)
    assert(s.dense.get_at(0u64) == s.arrivals.last!)
    s.destroy()
}
```

```output booking-order
[17, 17, 42, 42]
[17, 42, 42, 17]
```

The last A filled the hole at the front. We’d have called A again. `ArrayList` gives constant-time numbered access and removal of a known member. A position isn’t an identity. Even index zero doesn’t prove membership; check `parent`.

The doubly linked list kept the survivors in order. It spends a predecessor link per child to unlink without searching. Don’t squander the saving by asking for successive positions with `get_at`. Each search starts at the head. So does `get_count`.

## 10.4 The first booking belongs on the player
Data structures are destiny. Give me a name from outside the program and I’ll happily pay for an index to find the player. Hand me the player and I’d feel pretty silly looking her up.

Put the first booking position on the player herself. Number the current bookings from one. Zero means we haven’t seen her. A clash is a perfectly good answer. Court zero means we couldn’t check the booking; report an error instead. Check the court first.

```lyric booking-audit main.ly
package league

alias std.relations as relations

enum Finding { Clear; Clash(first: u64, second: u64) }

class League { func League(self) {} }
class Player {
    // Scratch for one audit. Zero outside scan and its cleanup.
    first_booking: u64
    func Player(self, club: League) {
        self.first_booking = 0u64
        club.players.prepend(self)
    }
}
relation relations.LinkedList<League:players, Player:league> owns

class Booking {
    court: u32
    func Booking(self, s: Session, p: Player, court: u32) {
        self.court = court
        s.bookings.append(self)
        p.bookings.append(self)
    }
}
class Session {
    func Session(self) {}

    private func scan(self) -> Result<Finding> {
        var i = 0u64
        for b in self.bookings() {
            i += 1u64
            if b.court == 0u32 {
                let why = Status.error(StatusCode.InvalidArgument,
                                       f"no court for booking {i}")
                return Result<Finding>.Err(why)
            }
            let player = b.player.parent!
            let first = player.first_booking
            if first != 0u64 {
                return Result<Finding>.Ok(Finding.Clash(first, i))
            }
            player.first_booking = i
        }
        return Result<Finding>.Ok(Finding.Clear)
    }

    func audit(self) -> Result<Finding> {
        let answer = self.scan()
        for b in self.bookings() { b.player.parent!.first_booking = 0u64 }
        return copy answer
    }
}
relation relations.DoublyLinkedList<Session:bookings, Booking:session> owns
relation relations.DoublyLinkedList<Player:bookings, Booking:player> owns

func report(s: Session) {
    match s.audit() {
        Ok(finding) => {
            match finding {
                Clear => { println("clear") }
                Clash(a, b) => { println((a, b)) }
            }
        }
        Err(why) => { println(why.message()) }
    }
}

func main() {
    let s = Session()
    let club = League()
    let a = Player(club)
    let b = Player(club)
    let one = Booking(s, a, 1u32)
    let two = Booking(s, b, 0u32)
    report(s)
    assert(a.first_booking == 0u64)
    two.court = 2u32
    report(s)
    let three = Booking(s, b, 3u32)
    let four = Booking(s, a, 4u32)
    report(s)
    report(s)
    assert(a.first_booking == 0u64 && b.first_booking == 0u64)
    assert(s.bookings.first == one && s.bookings.last == four)
    s.destroy()
    assert(a.bookings.first == null && b.bookings.first == null)
    club.destroy()
}
```

```output booking-audit
no court for booking 2
clear
(2, 3)
(2, 3)
```

Before booking *i*, the players with nonzero positions are exactly the ones we’ve passed. That’s our inner loop reduced to a field read. The constructor attaches both ends; the program never detaches a surviving booking. Ownership alone wouldn’t justify `b.player.parent!`.

Leave A marked on the error return. Next time we’ll find her guilty on the evidence of booking 1 and booking 1. That’s why `audit` saves the whole result without a `?`. Three exits from `scan`, one cleanup in `audit`.

That makes it safe to run another audit afterward. Not halfway through. A second scan could read our marks and then helpfully erase them for us. For overlapping audits give each its own scratch space.

## 10.5 Paying for cleanup
With *n* bookings, the new audit visits at most *2n* bookings, including cleanup. It allocates no table per scan. But it reserves a `u64` on **every player**, including those who never book a court. At a million players that's eight million bytes of field data, before layout effects. A temporary meaning doesn't give a field temporary storage.

For a clash at booking 2 in a session of 10,000, we still make 10,000 cleanup visits. We can do better without adding a link. On the second walk, stop at the first player whose position isn't the current booking number. Why does this work? The marked bookings are a prefix of distinct players. The first booking outside the prefix either names an unmarked player or names one we've just cleared. Either way we read zero. This trick depends on stopping at the first trouble. It won't do for a scan that skips bad bookings and goes on marking players.

For a pass that touches scattered players with no convenient way to retrace its steps, keep a `LinkedList` of touched players under a `refs` role on the pass. Prepend a player just once, when it first needs cleanup. Drain from the head, removing each membership and clearing the player's working fields. The list answers "Who needs cleaning up?" If a working flag can come and go during the pass, test the actual membership before prepending, not the flag. The extra links cost space even on untouched players. Our session already has a perfectly good list.

Next we'll meet a walk where encountering an object a second time may be the most ordinary thing in the world, or evidence of a loop. A single "seen" bit won't tell us which.
## Exercises

**10.1** Implement the prefix cleanup in §10.5. Count visits for a clear session of four bookings, a clash on the second booking and an unassigned court on the first. Include the visit that tells cleanup to stop. What if a booking with no court also repeats an earlier player?

**10.2** A reporter wants all the clashes, in order. For A, B, B, A, B, print (2, 3), (1, 4), (2, 5). Now change the last requirement to (3, 5). Which assignment moves? Which cleanup scheme still works? Give an input that breaks the other scheme.

**10.3** The league wants to print the two court numbers after the offending bookings have been cancelled. Decide what the result must contain. Then change the request: the caller must be able to cancel exactly those bookings at some later time, if they're still present. Why won't the two positions do? Design the links for one outstanding report.

# 11. A Graph Problem
Two jobs take three minutes and five minutes. Both must wait for the same four-minute job. When both are done, packing takes two minutes. With enough help, how soon can we ship?

Eleven minutes. Somebody offers to do the four-minute job twice. It won’t save a minute. Let’s make sure our program doesn’t take him up on it.

## 11.1 Read a circuit backwards
![A magnifying lamp over a circuit board, two probes and a penciled sketch.](figures/workbench.png)

Replace minutes by ticks and jobs by gates. A gate waits for its last input and then takes its own sweet time. Its output and the input pins that share that signal form a **net**. The gate drives the net. The pins are its loads. We’ll give wires no delay at all.

| Net | Delay | Inputs |
| --- | ---: | --- |
| out | 2 | left, right |
| left | 3 | stem |
| right | 5 | stem |
| stem | 4 | start |
| start | 0 | none |

![From start through stem, the paths split at tick 4 and meet at out. The later input arrives at 9; out is ready at 11.](figures/arrival.svg)

The table gives delays. The picture gives arrival times. To find out why we waited eleven ticks, go against the arrows.

Ask `out` about `left`, which asks `stem`, which asks `start`. Back come 0, 4, 7. Ask `right` and we’re back at `stem`. Have we found a loop?

It matters whether the first question has been **answered**. A new net starts work. An active one is still waiting on this very chain of calls: that’s a loop. A finished one hands us the answer. We get away with this test because we finish one input before starting another.

## 11.2 What a pin buys us
A gate can read the same net twice. We need two input positions but there’s only one net to put on the list. Give each pin an identity.

![Circuit owns nets, a net owns its driver, and a gate owns its input pins. The dashed load list connects a pin to the net it reads without owning it.](figures/pins.svg)

Follow the solid arrows to see who destroys a pin. Follow the dashed line to see who drives it. These needn’t take us to the same gate. If they do, we’ve found a very short loop.

Move a pin by taking it off one load list and putting it on another. Its place among the gate’s inputs doesn’t change. That’s why I’d spend a predecessor link on the loads and settle for a tail on the inputs.

## 11.3 The analyzer
Save this as `main.ly`. Start reading at `main`. We omit the last row, supply it, introduce a loop, then bypass the four-tick gate on the right. How much time did we save?

```lyric circuit-path main.ly
package circuit

alias std.relations as relations

enum Visit { New; Active; Done }

class Net {
    name: Sym
    // Timing scratch. Arrival is valid only while Done.
    visit: Visit
    arrival: u64

    func Net(self, name: Sym) {
        self.name = name
        self.visit = Visit.New
        self.arrival = 0u64
    }
    pub func get_hash(self) -> u64 { return self.name.get_hash() }
    pub func key_equals(self, key: Sym) -> bool { return self.name == key }

    func clear(self) {
        self.visit = Visit.New
        self.arrival = 0u64
    }

    func time(self) -> bool {
        if self.visit is Done { return true }
        if self.visit is Active {
            println(f"loop at {self.name.get_name()}")
            return false
        }
        self.visit = Visit.Active
        let gate = self.driver.child!
        var latest = 0u64
        for pin in gate.inputs() {
            let source = pin.net.parent!
            if !source.time() { return false }
            if source.arrival > latest { latest = source.arrival }
        }
        self.arrival = latest + gate.delay
        self.visit = Visit.Done
        return true
    }

    func path(self) {
        let gate = self.driver.child!
        for pin in gate.inputs() {
            let source = pin.net.parent!
            if source.arrival + gate.delay == self.arrival {
                source.path()
                print(" -> ")
                print(self.name.get_name())
                return
            }
        }
        print(self.name.get_name())
    }
}

class Gate {
    delay: u64
    func Gate(self, output: Net, delay: u64) {
        self.delay = delay
        output.driver.insert(self)
    }
}
class Pin {
    func Pin(self, gate: Gate, source: Net) {
        gate.inputs.append(self)
        source.loads.append(self)
    }
    func connect(self, source: Net) {
        self.net.parent!.loads.remove(self)
        source.loads.append(self)
    }
}
relation relations.OneToOne<Net:driver, Gate:output> owns
relation relations.TailLinked<Gate:inputs, Pin:gate> owns
relation relations.DoublyLinkedList<Net:loads, Pin:net> refs

class Circuit {
    func Circuit(self) {}

    private func wire(self, name: Sym) -> Net {
        let found = self.nets.get(name)
        if found != null { return found! }
        let fresh = Net(name)
        let added = self.nets.try_insert(fresh, name)
        assert(added)
        return fresh
    }

    func read(self, name: Sym, delay: u64, const inputs: [Sym]) -> bool {
        let output = self.wire(name)
        if output.driver.child != null { return false }
        let gate = Gate(output, delay)
        for key in inputs {
            let pin = Pin(gate, self.wire(key))
        }
        return true
    }

    private func scan(self, target: Net) {
        var ready = true
        for n in self.nets() {
            if n.driver.child == null {
                println(f"undriven {n.name.get_name()}")
                ready = false
            }
        }
        if !ready { return }
        if !target.time() { return }
        for n in self.nets() {
            if !n.time() { return }
        }
        target.path()
        println(f": {target.arrival}")
    }

    func report(self, name: Sym) {
        self.scan(self.nets.get(name)!)
        for n in self.nets() { n.clear() }
    }
}
relation relations.HashIndex<Circuit:nets, Net:circuit, Sym> owns

func main() {
    let c = Circuit()
    let a = c.read(`out`, 2u64, [`left`, `right`])
    let b = c.read(`left`, 3u64, [`stem`])
    let d = c.read(`right`, 5u64, [`stem`])
    let e = c.read(`stem`, 4u64, [`start`])
    assert(a && b && d && e)
    c.report(`out`)

    let supplied = c.read(`start`, 0u64, [])
    let duplicate = c.read(`start`, 99u64, [`extra`])
    assert(supplied && !duplicate && c.nets.get(`extra`) == null)
    c.report(`out`)

    let stem = c.nets.get(`stem`)!
    let output = c.nets.get(`out`)!
    let right = c.nets.get(`right`)!.driver.child!
    let pin = right.inputs.first!
    assert(stem.loads.get_count() == 2u32)
    pin.connect(output)
    assert(stem.loads.get_count() == 1u32 && output.loads.first == pin)
    c.report(`out`)

    pin.connect(c.nets.get(`start`)!)
    assert(output.loads.first == null && right.inputs.first == pin)
    c.report(`out`)
    c.destroy()
}
```

```output circuit-path
undriven start
start -> stem -> right -> out: 11
loop at out
start -> stem -> left -> out: 9
```

Two ticks. The right side is ready at 5 instead of 9. The left is still ready at 7. Don’t spend the next improvement on the right.

## 11.4 When the links are good
On the first mention of a name, `wire` makes the net. Later we can fill its driver slot. A row with no inputs supplies a signal at the stated time. No row at all leaves the net undriven. A second driver is refused before we create so much as an `extra` net.

Three exclamation marks, three obligations. The caller of `report` must name an existing net. `scan` checks **all** drivers before we time anything. And `pin.net.parent!` relies on the editor never leaving a pin unplugged. No driver check would catch that last mistake.

We time the requested output first but check even disconnected corners for loops before printing. Keep all path sums within `u64`.

## 11.5 Keep the times, lose the paths
`time` does its addition on the way *out*. At that point all inputs are done, so the maximum is final. The maximum starts at zero, which gives a source with no inputs exactly its stated delay. `Done` makes the answer available even if it's zero. Using zero itself for "not computed" would give the right numbers on many circuits and could make the program spectacularly slow on a network of zero-delay gates.

How much of the answer must we keep to print the path? Not a path per net. Not even a link to the winning pin. At a gate with inputs, at least one satisfies

**input arrival + gate delay = output arrival.**

Take the first such pin. The order comes from the input row, not from the hash table. Repeat upstream until there are no inputs; print the names as the calls return. The test works even for a tie at zero. Strictly decreasing times aren't what make this recursion stop. The absence of loops is.

This second walk is a bargain for one report. On a chain of *n* gates, saving an independent path at every gate would store 1 + 2 + … + *n* names. We store one time and one state per net. `path` inspects at most the inputs of the gates on the chosen chain. For a thousand reports between changes, we might save the winning pin instead.
## 11.6 What survives a change?
In §10.4 we could forget a player's mark as soon as the audit ended. Here we'd like to keep a gate's answer for the next customer. Who's going to tell us when it goes bad?

Why repeat the two assignments in `Net` and `clear`? Try replacing them in the constructor with `self.clear()`. The compiler objects: `visit` isn't definitely initialized. We can't pass the unfinished net to a method to finish the job. Resetting a complete net is another matter.

On the third run `out` is active, `left` is done, and `right` is waiting for `out`. The recursive call on `out` prints the complaint. Each caller returns `false` without changing its mark. Nobody will use those times. `report`, like the audit in Chapter 10, clears **all** the scratch, including the perfectly good answer at `left`. No overlapping passes, no edits during a pass.

It's tempting to leave the completed times alone after a successful run. Try it on paper. On the next run the first call on `out` succeeds immediately. So do all the others. We've built a loop detector that can be defeated by first showing it a good circuit.

With the circuit built, a successful report expands each net once and makes one recursive timing call per input pin. The additional calls from `scan` cost constant time apiece on nets already done. Include the index walks and the work is linear in table capacity plus nets plus pins, apart from printing.

That says nothing about how many calls can be outstanding. A chain of a million gates has no forks and no wasted work, and is a rotten candidate for recursion. For deep circuits, keep an explicit stack of unfinished gates, the next pin to try at each and the latest arrival so far. Don't forget the recursion in the printer.

A more ambitious editor could start at the changed gate's output and follow loads downstream to find just the times in doubt. Now those load lists earn their keep. But the invalidation walk must work on the circuit as edited, **before** we know it's free of loops.

The reader, the wiring editor, the timer and the reporter have remarkably little to say to one another. They do have to agree on what a pin is. In Chapter 12 we'll give them separate files without giving them separate pins.
## Exercises

**11.1** Give `left` and `right` equal delays. Predict the path. Reverse the inputs of `out`, then reverse the order in which the rows are read instead. Which change should affect the answer? Repeat with every delay zero.

**11.2** Add two gates that drive each other's only input and have no connection to `out`. Arrange for the program to print the whole loop, beginning and ending with the same name, without printing the part of the search that merely led up to it. Can you do it without keeping a second stack?

**11.3** Count calls to `time` separately from gates timed for the unedited, fully driven circuit. Include the calls in `scan`. Now join the two branches, fork again and repeat. Give a recurrence for the number of calls from `target.time()` alone if you omit the `Done` shortcut. How much does one more fork and join cost with the shortcut?

**11.4** Permit deletion of a driver while keeping the net. Which object should you destroy? Predict what happens to the inputs of that gate and to the loads on its output. Delete the driver of `stem`, report, read a replacement row and report again. Don't save a pin across the deletion.

# 12. Modules, Packages and Interfaces
Which file should contain `Net`? The reader makes nets. The wiring editor changes them. The timer spends most of its life in `Net.time`. The reporter is the only customer for `Net.path`.

All four would be a reasonable answer. I’d like to put an operation where I can read it alongside the rest of the algorithm, without giving up the spelling `source.time()`.

## 12.1 One class, several addresses
A module is a directory of source files. A package is a name and a boundary for access. Three modules contribute to `class Net` in package `circuit`. There’s one class, not three copies of the circuit to keep in step.

![run.ly and the reader, wiring, timing and reporting files each import common.](figures/common.svg)

Each spoke is an `import common`. The timer calls the reporter. Where’s the line between them?

## 12.2 A program in seven files
Open `examples/split-circuit` in the companion. Build there with `lyric . -o analyze && ./analyze`. Here’s the seventh file, `main.ly`.

```lyric split-circuit main.ly
package main
import reader
import wiring
import timing
import reporting

func main() { circuit.run() }
```

No import for `run`. The directory build includes its neighbor `run.ly`. Different packages, same module. `pub` lets `main` call `circuit.run()`.

Follow `run` to `c.report` in `timing/scan.ly`. There `scan` asks `target.show_path()` for the answer. It sees the declaration in `common/model.ly`. The body is in `reporting/path.ly`. The timer need never know which reporter we picked.

Here’s the whole wiring editor, `wiring/pins.ly`.

```lyric split-circuit wiring/pins.ly
package circuit
import common

func Pin.connect(self, source: Net) {
    self.net.parent!.loads.remove(self)
    source.loads.append(self)
}
```

Find the matching promise inside `class Pin` in Common. A newline ends the declaration. Add `{}` and you’ve supplied an implementation — a remarkably fast wiring editor.

For contrast, find `wire` in `reader/rows.ly`. Only the reader needs it. Put the body directly in a `class Circuit` block there. It’s also `private`: a method of `Circuit` can call it there; a free function right beside it can’t.

## 12.3 How long is a result good for?
Suppose we split the work differently. Make `report` compute the times, clean up and return a Boolean. On success have `run` tell the reporter to print the path. All the right objects are still alive. What time does `out` show?

Zero. The cleanup did its job.

The contract for `show_path` is stronger than its declaration. It runs only after every net is `Done`, before the first reset. It may read times and follow links. It must not edit the circuit or start another analysis. Even a reporter that never touches a field directly could spoil the calculation by calling `report` again. The compiler checks the call against the declaration; it won't deduce that rule from `self`.

The timer still diagnoses bad circuits. That's deliberate. To change how a **successful** run is displayed, supply another `Net.show_path` and change just the import in `main.ly`. For a totals-only report, print the arrival and skip the recursive walk. To translate all messages into another language, move the error printing too.
## 12.4 Loading a file and seeing its names
Try `lyric main.ly -o single` instead of the directory build. The compiler follows the four imports, and each of those files imports Common. It misses the one file sitting right beside `main.ly`: `run.ly`. There is no `circuit.run` to call.

For directory input the directory is the **program root**. For single-file input the file's parent is the root. An import names a module relative to that root, not relative to the file containing it. So `import common` in `timing/scan.ly` finds `common/model.ly`, not `timing/common/model.ly`. For a deeper directory, write `import nested.leaf` to select `nested/leaf`.

A directory contributes its immediate `.ly` files, not its descendants. Imports lead to other imports; a module reached by four routes loads once. Declaration order is not an initialization protocol. Files can refer to each other's declarations without arranging a lucky reading order.

Loading travels that whole distance. **Visibility travels one step.** Here's a smaller puzzle. In a fresh directory, build these files with `lyric . -o probe`.

Files for hidden-scale: main.ly, display/print.ly, units/scale.ly

```lyric hidden-scale main.ly
package main
import display

func main() {
    print_ticks(ticks())
}
```

```lyric hidden-scale display/print.ly
package main
import units

func print_ticks(value: u64) {
    println(f"{value} of {ticks()} ticks")
}
```

```lyric hidden-scale units/scale.ly
package main
func ticks() -> u64 { return 9u64 }
```

```reject hidden-scale
LYC301 at main.ly:5:17
```

Both experiments give `LYC301`. Before changing a declaration, ask first whether the compiler read its file, then whether the complaining file can see it.

The call to `ticks` in `print.ly` is legal. The one in `main.ly` is not. Same package, same spelling, same program. Only one file imports `units`. Add `import units` to `main.ly` and it prints `9 of 9 ticks`. The directory name `display` doesn't give us a qualifier `display` either. The package in all three files is `main`.
## 12.5 From a program to a library
To call across packages you must see the declaration, have permission to use it and know how to spell its name. Import its module directly unless you’re already in it. Look for `pub`. Qualify a foreign top-level name with its package. An `alias` saves typing in one file; it neither loads a module nor grants permission.

Seeing part of a class doesn’t make every method visible. Hiding part doesn’t subtract its fields from the object either. The constructor must initialize the whole thing.

I wouldn’t sell `Pin.connect` as a public circuit editor. It invites a connection between two circuits. Give the operation to the circuit and let it look up both ends in its own index before touching a link.

## 12.6 What must match
A client needs the declaration. The build needs **exactly one body** for each ordinary concrete declaration, even one nobody calls. Both are `.ly` source. The body belongs to the same package, must see the declaration and must match the owner, visibility, receiver, parameter order, names, modes, types, and result. For generic operations, match the type parameters and constraints too. Equivalent package spellings through aliases are fine. Put parameter defaults on the declaration alone.

Why insist on `source` in `func Pin.connect(self, source: Net)`? A perfectly good call is `pin.connect(source: output)`. Renaming `source` to `destination` in the implementation would give one operation two vocabularies. Changing `const inputs` to `inputs` in the reader would be worse: the caller was promised its array wouldn't be written through that parameter.

An interface in this discussion has meant the agreement between parts of a program. Lyric also has a particular use for the word `interface`. Consider `relations.TailLinked<Gate:inputs, Pin:gate>` in Common. The library supplies an interface with parts for **two** classes. The `relation` binds the participants, names the roles and specifies ownership. `gate.inputs.append` and the links on the pin come from that binding. No separate body for `append`, and `inputs` isn't a wrapper to construct. Asking whether a type already supplies certain operations, without adding a single link, is a different problem. That's where Chapter 13 starts.
## Exercises

**12.1** Replace the path reporter with one that prints just the time on success. Leave both reporters on disk. Which file selects one? Predict what happens if you select both, then neither. What would change if both files were in `reporting`?

**12.2** Give the timer just one new customer for `Net.time`: a debugging method in the wiring module. Make the call legal without importing `timing` there. Now explain why a legal call on a freshly read circuit could be a bad bug. Design a safer debugging operation.

**12.3** Move the two diagnostic prints out of the timer. Have the reporter distinguish an undriven net from a loop without inspecting `visit` or parsing text. Preserve the ability to report several undriven nets in one pass. How many new declarations do you need in Common?

# 13. Generic Programming
Three things happened at noon. Binary search found the second one.

That’s fine if we wanted to know whether anything happened at noon. It’s a poor place to start replaying the afternoon.

## 13.1 Search for a gap
Search for a gap. Everything to its left must be earlier than noon. Nothing to its right may be earlier. There’s exactly one such gap, even in an empty log.

```lyric first-tick main.ly
struct Stamp {
    day: i32
    tick: i32

    pub func less(self, other: Stamp) -> bool {
        if self.day != other.day { return self.day < other.day }
        return self.tick < other.tick
    }
    pub func equals(self, other: Stamp) -> bool {
        return self.day == other.day && self.tick == other.tick
    }
}

func lower<T: Comparable>(a: [T], key: T) -> u64 {
    var lo = 0u64
    var hi = len(a)
    while lo < hi {
        let m = lo + (hi - lo) / 2u64
        if a[m].less(key) { lo = m + 1u64 } else { hi = m }
    }
    return lo
}

func main() {
    let times = [Stamp(1, 90), Stamp(2, 0), Stamp(2, 0),
                 Stamp(2, 0), Stamp(2, 7)]
    println(lower(times, Stamp(2, 0)))
    println(lower(times, Stamp(2, 1)))
    println(lower(times, Stamp(2, 8)))
    println(lower([3, 5, 5, 8], 5))
    let empty: [i32] = []
    println(lower<i32>(empty, 5))
}
```

```output first-tick
1
4
5
1
0
```

Both `lo` and `hi` are possible answers. While they differ, `m` names an element. If that element belongs on the left, even the gap just before it is too early. Otherwise that gap is still in the running. Hence `m + 1` on one side and `m` on the other. The last gap is a good answer and a bad subscript.

## 13.2 What the compiler infers
Matching `[T]` against `[Stamp]` gives `T = Stamp`. The key must agree. Check the constraint and specialize. The last two calls share one specialization: spelling out `<i32>` doesn’t buy a second one. Written arguments supply evidence. Defaults don’t.

## 13.3 An operation we never called
Remove `equals` from `Stamp`. We never call it. Why does the compiler send us to `stdlib/core.ly`?

`Comparable` extends `Equatable`. We owe both public methods, with the right receivers and parameter modes. No declaration on `Stamp` signs it up. Its operations qualify it. Nothing guarantees we compared the days as well as the ticks.

## 13.4 Asking for less
I’d like to make the array read-only. Try `const a: [T]`. For `Stamp`, the plain receiver of `less` asks for writable storage (`LYC308`). And why should we have to invent a whole event just to search for noon?

```lyric replay-window main.ly
interface Timed<T> {
    pub func T.time(const self: T) -> u64;
}

struct Event {
    tick: u64
    message: [u8]
    pub func time(const self: Event) -> u64 { return self.tick }
}

struct Sample {
    second: u64
    reading: i32
    pub func time(const self: Sample) -> u64 { return self.second * 1000u64 }
}

func start<T: Timed>(const a: [T], tick: u64) -> u64 {
    var lo = 0u64
    var hi = len(a)
    while lo < hi {
        let m = lo + (hi - lo) / 2u64
        if a[m].time() < tick { lo = m + 1u64 } else { hi = m }
    }
    return lo
}

func replay(const events: [Event], from_tick: u64, until: u64) {
    var i = start(events, from_tick)
    let end = start(events, until)
    while i < end {
        println(events[i].message)
        i += 1u64
    }
}

func main() {
    let log = [Event(999u64, "ready"), Event(1000u64, "power off"),
               Event(1000u64, "power on"), Event(1999u64, "ready"),
               Event(2000u64, "stop")]
    replay(log, 1000u64, 2000u64)
    let samples = [Sample(1u64, 17), Sample(2u64, 23)]
    let i = start(samples, 1001u64)
    if i < len(samples) { println(samples[i].reading) }
}
```

```output replay-window
power off
power on
ready
23
```

The two searches include every event at the opening boundary and none at the closing one. `Timed` asks for exactly one thing, a time we can read through a `const` borrow. We owe the search stable, nondecreasing times measured in milliseconds from the same origin. Returning seconds would pass the type check and put us after both samples.

## 13.5 What a binding adds
A search asks an event what time it happened. It doesn’t give the event a clock. A relationship binding can actually add storage. In `HashIndex<Circuit:nets, Net:circuit, Sym>` the first two types acquire roles. The third is just the key. The net must supply `get_hash` and `key_equals` so the index can find it again.

## 13.6 Selecting code by type
For a message, print the text. For an array, print the count. There’s a small difficulty with that specification.

```lyric trace-preview main.ly
func preview<T>(const value: T) {
    matchtype<U> value {
        [u8] => { println(value) }
        [U] => { println(f"{len(value)} entries") }
        _ => { println(value) }
    }
}

func sample() -> i32 {
    println("sampled")
    return 17
}

func main() {
    preview("ready")
    preview([65u8, 66u8])
    preview([65, 66])
    preview(sample())
}
```

```output trace-preview
ready
AB
2 entries
sampled
17
```

A message **is** an array. `matchtype` picks the first matching static type. `[U]` binds the element type; put it first and even `"ready"` gets counted. Only the chosen body has to type-check for this specialization. The subject isn’t evaluated, but the caller certainly evaluated the argument. That’s where “sampled” came from.

## 13.7 The price of a type argument
Specialization can leave a direct call or, after inlining, no call at all. Different types can cost us copies of the loop. I’d sooner pay for a second copy of `start` than extract a second copy of the log’s time column.

## 13.8 Writing a relationship
A press can print one job at a time. A job can run on one press at a time. A press breaks down. Do we throw away the job?

Now give the job a proof sheet. Cancel the job. This time we *do* want to throw away the proof. Both connections have the same shape. Let’s write the shape once.

Save these files together and build the directory with `lyric . -o shop`. Read the two declarations in `main.ly` first.

Files for press-slot: main.ly, slot.ly

```lyric press-slot main.ly
package main

class Press { func Press(self) {} }
class Job { func Job(self) {} }
class Proof {
    func Proof(self) {}
    final func finish(self) { println("discard proof") }
}

relation Slot<Press:current, Job:press> refs
relation Slot<Job:proof, Proof:job> owns

func main() {
    let machine = Press()
    let order = Job()
    machine.current.insert(order)
    assert(machine.current.child == order && order.press.parent == machine)
    machine.destroy()
    assert(order.press.parent == null)
    println("job waiting")
    let sheet = Proof()
    order.proof.insert(sheet)
    assert(sheet.job.parent == order && order.proof.child == sheet)
    order.destroy()
    println("job gone")
}
```

```output press-slot
job waiting
discard proof
job gone
```

A job is a child on Monday and a parent on Tuesday. In fact it can be both before lunch. It needs two independent slots: `order.press.parent` for the press and `order.proof.child` for the proof. Neither slot belongs in the other relationship.

Here’s `Slot`, adapted from `OneToOne` in the shipped `stdlib/relations-one-to-one.ly`. In a real print shop I’d use the library version.

```lyric press-slot slot.ly
// A membership occupies both slots or neither. The binding owns any
// reference charge; the two structural slots are borrowed links.
package main

pub interface Slot<parent P, child C> {
    class P {
        child: C?

        pub add func insert(self, child: C) {
            prepare {
                assert(self.child == null)
                assert(child.parent == null)
            }
            self.child = child
            child.parent = self
        }

        pub remove func remove(self, child: C) {
            prepare {
                assert(self.child == child)
                assert(child.parent == self)
            }
            self.child = null
            child.parent = null
        }

        partial owns destroy(self) {
            // Finalization sees the link. Child teardown detaches it;
            // user cleanup may also have attached a different child.
            while self.child != null {
                self.child!.destroy()
            }
        }

        partial refs destroy(self) {
            if self.child != null {
                self.remove(self.child!)
            }
        }
    }

    class C {
        parent: P?

        partial owns destroy(self) {
            if self.parent != null {
                self.parent!.remove(self)
            }
        }

        partial refs destroy(self) {
            if self.parent != null {
                self.parent!.remove(self)
            }
        }
    }
}
```

The two `class` blocks contribute storage and operations to the participants. There’s no `Slot` object between them. Bind `P` to `Press` and `C` to `Job`. The field called `child` goes on the press, under `current`. The field called `parent` goes on the job, under `press`. Bind the family again and the job gets the other half of the pattern.

**Write the invariant first.** If the press names a job, the job must name that press, and conversely. Checking just the press before insertion would let an idle press steal a busy press’s job. Checking just the job would let a new job displace the old one without telling it. Removal checks the actual pair, not merely that both slots are full.

`prepare` runs before the membership change. The assertions check the caller’s obligations in safe mode; they’re not a way to report that a press is busy. For that, test availability before calling `insert`. Once the checks pass, both writes are our responsibility. There’s a brief interval between them when the invariant is false. Don’t call out to the print shop then.

`add` and `remove` tell the compiler which operations acquire and release a membership. Neither operation counts references in this example. With a counted child and `refs`, the compiler acquires one reference after preparation and releases it after unlinking. The two links don’t each get a vote.

**Who goes first?** Each `partial` supplies this binding’s part of destruction. When the press goes first, its `refs` cleanup removes the job without destroying it. When the job goes first, the child’s cleanup calls back to the press to remove the same pair. The press is idle again. Try replacing that operation in client code with `machine.current.child = null`. Even in the same package the compiler refuses the write (`LYC308`). It can protect the links from our clients. It can’t make us remember the second assignment inside `remove`.

Why a `while` for one proof? The owning job destroys its proof **while they’re still linked**. The proof’s final method can see its job. Child cleanup normally empties the slot, but cleanup code can change the membership. Ask the job what it owns now. An unconditional assignment of `null` after the call could lose a new proof.
## Exercises

**13.1** Find the gap *after* the last stamp equal to a given key, or the insertion gap if there isn't one. Use just `less`, with one call per iteration. Give a test that distinguishes your answer from `lower` and another that defeats a solution based on adding one tick to the key.

**13.2** The recorder stores time deltas. A full timestamp costs eight bytes; there are a billion records. Store one absolute time per block of 256 records. Design the search for the first record at or after a tick. What if a thousand consecutive records have equal times and the first of them isn't at a block boundary? Account for the extra space, comparisons and additions.

**13.3** Make a message and a packet both containing the bytes 65 and 66. Have `preview` print `AB` for one and `41 42` for the other. Can you accomplish this just by changing the order of the arms? Which type should know how to print a packet if tomorrow's dump must include a checksum?

# 14. The Standard Library
A file of five bytes comes out eight bytes long. The first five are right. The last three look familiar.

## 14.1 Copying a file
Suppose a read fills our four-byte buffer. The next read delivers one byte. All four slots are still legal to read, which is unfortunate. The last three bytes belong to the previous read.

`read` requests the length of the array. `write_all` writes the length of the array. Give them different lengths.

```lyric binary-copy main.ly
alias std.io as io

func pump(src: io.File, dst: io.File, var total: u64) -> Status {
    var block: [u8] = []
    do {
        block.resize(4)
        let n = src.read(block)?
    } while n != 0u64 {
        block.truncate(n)
        let step = dst.write_all(block)
        total += step.written
        step.status?
    }
}

func deliver(src: io.File, const path: [u8], var total: u64) -> Status {
    let dst = io.create_file(path)?
    let sent = pump(src, dst, total)
    let closed = dst.close()
    sent?
    return closed
}

func duplicate_file(const source: [u8], const target: [u8], var total: u64) -> Status {
    total = 0u64
    let src = io.open_file(source)?
    let sent = deliver(src, target, total)
    let closed = src.close()
    sent?
    return closed
}

func inspect(file: io.File, const expected: [u8]) -> Status {
    var byte = [0u8]
    for b in expected {
        let n = file.read(byte)?
        assert(n == 1u64 && byte[0] == b)
    }
    let extra = file.read(byte)?
    assert(extra == 0u64)
}

func trial() -> Status {
    let data = [65u8, 0u8, 255u8, 66u8, 67u8]
    let out = io.create_file("original")?
    let made = out.write_all(data)
    let closed = out.close()
    made.status?
    closed?
    var total = 0u64
    duplicate_file("original", "duplicate", total)?
    println(f"{total} bytes")
    let again = duplicate_file("original", "duplicate", total)
    println(f"{again.code()}, {total} bytes")
    let check = io.open_file("duplicate")?
    let result = inspect(check, data)
    let done = check.close()
    result?
    return done
}

func main() { println(trial().code()) }
```

```output binary-copy
5 bytes
StatusCode.AlreadyExists, 0 bytes
StatusCode.Ok
```

Run this once in an empty directory. It leaves `original` and `duplicate`. Omit `truncate` and the two reads we imagined give us three extra bytes: `00 FF 42`. Summing read counts would still give five. That’s why `inspect` reads the copy back and asks for one more byte.

`truncate` keeps the allocation. `resize` restores the request size. Move `resize` out of the loop and one short read can reduce the rest of the job to copying a byte at a time. Only a successful zero on a nonempty regular-file request means end of file.

## 14.2 How much got out?
We’ve written 4096 bytes. Of the next 4096, the first attempt accepts 700 and the second fails. How many bytes got out?

`write_once` reports one attempt. `write_all` keeps going, returning both progress and status. `pump` adds **before** propagating the failure. We report 4796, not 4096 or 8192. Retrying that block would duplicate 700 bytes. Retrying the entire program would collide with the file we left behind.

Each successful open has one function responsible for closing it. Even a failure to create the destination brings us back through the source close. The first failure wins. Bytes accepted aren’t necessarily bytes safely on disk.

## 14.3 The most frequent line
Which line occurs most often? Break ties in favor of the lexicographically first. A newline ends a line; a nonempty tail counts too. A carriage return is data. So is a zero byte.

```lyric frequent-line main.ly
alias std.collections as collections

func record(counts: collections.Dict<[u8], u64>, line: [u8]) {
    let entry = counts.get(line)
    if entry == null {
        counts.set(line, 1u64)
    } else {
        entry!.value = entry!.value + 1u64
    }
    line.truncate(0)
}

func feed(counts: collections.Dict<[u8], u64>, line: [u8], const block: [u8]) {
    for b in block {
        if b == 10u8 { record(counts, line) } else { line.push(b) }
    }
}

func report(counts: collections.Dict<[u8], u64>) {
    var best: [u8] = []
    var high = 0u64
    let names = counts.keys()
    for ref name in names {
        let n = counts.get(name)!.value
        if n > high || (n == high && name.less(best)) {
            high = n
            best = copy name
        }
    }
    if high == 0u64 { println("no lines") } else { println((high, best)) }
}

func most(const blocks: [[u8]]) {
    let counts = collections.Dict<[u8], u64>()
    var line: [u8] = []
    var i = 0u64
    while i < len(blocks) {
        feed(counts, line, blocks[i])
        i += 1u64
    }
    if len(line) != 0u64 { record(counts, line) }
    report(counts)
    counts.destroy()
}

func main() {
    most(["z\na", "", "b\n\nz\na", "b"])
    most(["z\nab\n\nz\nab"])
    most(["\n", "\n"])
    most([""])
}
```

```output frequent-line
(2, "ab")
(2, "ab")
(2, "")
no lines
```

The first two inputs contain identical bytes. The first splits both occurrences of the winner. Only the counts and the unfinished line need survive a read. In `pump`, call `feed` instead of writing, after `truncate`. Finish the tail only at a good end of file.

## 14.4 A dictionary owns its entries
How can `record` empty the key it just used? A new `set` copies key and value. `get` returns the actual entry. Incrementing its `value` changes the dictionary. `get_key()` gives us a copy, not a way to rename the entry.

Look at the last two declarations in `stdlib/dict.ly`. A `HashIndex` owns the entries. An `ArrayList` enumerates those same objects. Remove an entry and both memberships disappear. Don’t keep an entry handle across a possible deletion.

`keys()` copies every distinct line, in unspecified order. Then we hash them all again. I’d pick the winner as we go: only the count just incremented can possibly beat the leader.

## 14.5 Permanent names and temporary counts
Should we intern the lines? Suppose every request contains a new serial number. Destroy the dictionary every hour and the symbols will still be with us at Christmas.

Intern a small vocabulary instead. In the companion’s `retry-rate` example we classify the bytes before counting `ok`, `retry` and `other`. No misspelling gets a permanent home. For just three bins I’d use three counters.

## 14.6 Give the analyzer a file
Changing the delay of a gate shouldn’t require a compiler. Make a copy of the seven-file program in §12.2. Keep `main.ly` and all five subdirectories. Replace `run.ly` and put `input.ly` and `circuit.txt` beside it.

Files for file-circuit: circuit.txt, run.ly, input.ly

```text file-circuit circuit.txt
out 2 left right
left 3 stem
right 5 stem
stem 4 start
start 0
```

Each line names a net, gives its delay in ticks and lists its inputs in order. Separate words with spaces. Use printable ASCII and a line feed between rows. The last line feed is optional. A blank line is an error.

```lyric file-circuit run.ly
package circuit
import common

pub func run() {
    match std.io.open_file("circuit.txt") {
        Err(e) => { println(f"open: {e.message()}") }
        Ok(file) => {
            let c = Circuit()
            let loaded = load(c, file)
            let closed = file.close()
            if !closed.is_ok() { println(f"close: {closed.message()}") }
            if loaded && closed.is_ok() {
                if c.nets.get(`out`) == null { println("no out") }
                else { c.report(`out`) }
            }
            c.destroy()
        }
    }
}
```

Why look for `out` here? `report` knows how to diagnose a net without a driver. It expects to be handed the name of a net that exists. Delete the first line and you have no `out`. Delete the last and `start` still exists: `stem` asked for it.

```lyric file-circuit input.ly
package circuit
import common

func word(const line: [u8], var i: u64) -> [u8] {
    while i < len(line) && line[i] == ' ' { i += 1 }
    var token: [u8] = []
    while i < len(line) && line[i] != ' ' {
        token.push(line[i])
        i += 1
    }
    return copy token
}

func row(c: Circuit, const line: [u8]) -> bool {
    var i = 0u64
    let name = word(line, i)
    let digits = word(line, i)
    if len(name) == 0 || len(digits) == 0 || len(digits) > 9 { return false }
    var delay = 0u64
    for d in digits {
        if d < '0' || d > '9' { return false }
        delay = delay * 10u64 + ((d - '0') as u64)
    }
    var inputs: [Sym] = []
    do {
        let key = word(line, i)
    } while len(key) != 0 {
        inputs.push(std.sym(key))
    }
    return c.read(std.sym(name), delay, inputs)
}

func load(c: Circuit, file: std.io.File) -> bool {
    var buffer: [u8] = []
    buffer.resize(256)
    var line: [u8] = []
    var number = 1u64
    while true {
        match file.read(buffer) {
            Err(e) => { println(f"read: {e.message()}"); return false }
            Ok(count) => {
                if count == 0 && len(line) == 0 { return true }
                var i = 0u64
                while i < count || count == 0 {
                    if count == 0 || buffer[i] == 10u8 {
                        if number > 1024 || !row(c, line) {
                            println(f"bad row {number}")
                            return false
                        }
                        if count == 0 { return true }
                        line.truncate(0)
                        number += 1
                    } else {
                        let b = buffer[i]
                        if b < 32u8 || b > 126u8 || len(line) == 1024 {
                            println(f"bad byte on row {number}")
                            return false
                        }
                        line.push(b)
                    }
                    i += 1
                }
            }
        }
    }
    return false
}
```

Build with `lyric . -o analyze` and run `./analyze` in the directory containing `circuit.txt`.

```output file-circuit
start -> stem -> right -> out: 11
```

The scanner has two positions to remember. The next byte in the read buffer has nothing to do with the next word in a line. A read can end between the 1 and the 2 of `12`. Keep the unfinished line, refill the buffer and let `word` see both digits together. At end of file, finish a pending line without indexing the empty input.

We accept at most 1,024 rows, 1,024 bytes per row before the line feed and nine decimal digits per delay. The last limit makes conversion easy. The first and last together do something more useful: even a path through every gate fits in `u64`. Checking each delay alone wouldn’t establish that.

`row` calls `read` only after checking the delay. The circuit may already contain a thousand good rows when the next one fails. We don’t unwind a thousand edits. We discard the circuit. An interactive editor keeping yesterday’s circuit on the screen could build a second one and switch only on success.

Change `start 0` to `start 0 out`. Predict the first net the timer will find active. Now restore the file and change `right 5 stem` to `right 5x stem`. This time the timer shouldn’t run at all.
## Exercises

**14.1** Change `pump` to stop after copying at most a given number of bytes. The caller wants to go on reading the same open source at the first byte you didn't copy. Why isn't it enough to truncate the last block a little further? Specify what you guarantee after a write failure.

**14.2** Modify `feed` to recognize both LF and CR LF as line endings. A lone CR is data. Try the blocks `"a\r"`, `"\r"`, `"\n"`, `"a\r"`. Which line wins? Can you do it without adding a state variable?

**14.3** Eliminate `keys()` from the most-frequent-line program without changing its tie rule. Arrange that a line consisting of a million identical bytes repeated as a record a thousand times doesn't cause a thousand copies of the winning key. Count how often you hash it, too.

# 15. Cooperative Concurrency

When could we fill the input buffer again in Chapter 14? When `feed` returned. This time we'd like to fill it again before `feed` even starts.

## 15.1 A call in two installments

Send a draft to the printer. Capitalize the D. Which version did we send?

```lyric print-job main.ly
func format(const text: [u8], number: i32) -> [u8] {
    println("format")
    return f"{number}: {text}"
}

func print_line(text: [u8]) {
    println("printer ready")
    cooperate()
    println(text)
}

nosuspend func submit(const text: [u8]) {
    spawn print_line(format(number: 7, text: text))
}

func main() {
    var line = "draft"
    submit(line)
    line[0] = 'D'
    println(line)
}
```

```output print-job
format
Draft
printer ready
7: draft
```

We paid for the formatting ourselves. `spawn` postpones just the outer call. It evaluates the written arguments in order, then the missing defaults in parameter order, and queues the job. The printer gets the freshly formatted array. By the time it starts, `main` and its local `line` are gone.

The job must be a direct call to a Lyric free function returning `unit`. If there's a `Status` to deal with, write a function that deals with it.

A **fiber** can stop ten calls deep and come back through all ten callers. It has its own stack. Our **worker** has one OS thread and a FIFO of runnable fibers. `cooperate()` puts us at the back and runs whoever's at the front. In this case that's us again. The worker stays until the last fiber finishes, including any the printer adds after `main` returns.

A loop can keep the worker all afternoon. Even `yield` gives a value to a loop, not a turn to another fiber. A blocking system call stalls everybody. Two stacks won't get us two processors.

## 15.2 What did the sender promise?

I'd rather have one printer and a queue of jobs. How many jobs can I get ahead of the printer with a queue of length one?

Pass both parties the same counted `Channel<T>`. With no buffer a sender and a receiver have to meet. The first to arrive waits. With a buffer, the channel can accept a message on its own. A receiver gets `Message(value)` or, when the stream ends, `Closed`.

Offer three numbers. Take one. Close the channel. How many did we buy?

```lyric three-offers main.ly
alias std.fibers as fibers

func offer(q: fibers.Channel<i32>, n: i32) {
    let ok = q.send(n)
    println(f"sent {n}: {ok}")
}

func take(q: fibers.Channel<i32>) -> bool {
    match q.receive() {
        Message(n) => { println(f"got {n}"); return true }
        Closed => { println("end"); return false }
    }
}

func trial(size: u64) {
    println(f"capacity {size}")
    let q = fibers.Channel<i32>(size)
    spawn offer(q, 1)
    spawn offer(q, 2)
    spawn offer(q, 3)
    cooperate()
    take(q)
    q.close()
    while take(q) {}
    cooperate()
}

func main() {
    trial(0u64)
    trial(1u64)
}
```

```output three-offers
capacity 0
got 1
end
sent 1: true
sent 2: false
sent 3: false
capacity 1
sent 1: true
got 1
got 2
end
sent 2: true
sent 3: false
```

With no buffer all three senders are waiting when we take 1. Its sender wakes up. **Waking a fiber doesn't run it.** We close, wake the other two and get `Closed` before anybody reports. One more `cooperate()` happens to suffice here. Don't use it to wait for a job to finish.

Now give the queue one slot. Stop just before `close()`.

![Just before close, the receiver is running. Message 2 is buffered, sender 2 is runnable and sender 3 is blocked.](figures/channel.svg)

We took 1. Before `receive` returned, the channel filled the vacancy from the oldest waiting offer. We're too late to refuse 2 and just in time to refuse 3. We can even read 2 and reach the end of the stream before its sender hears the good news.

`close()` stops acceptance. Repeat it if you like. Receivers drain accepted messages in order. `send` returns true for acceptance, false for refusal. If payment depends on inspection, send a receipt back.

## 15.3 A pipeline for broken lines

Cut a file into blocks. Cut the blocks into lines. Number the lines. Only the middle fiber needs to know that the `c` at the end of one block belongs with the `de` at the beginning of the next.

```lyric number-lines main.ly
alias std.fibers as fibers

func source(blocks: fibers.Channel<[u8]>) {
    var block = "ab\nc"
    if !blocks.send(copy block) { return }
    block[0] = 'd'
    block[1] = 'e'
    block[3] = 10u8
    if !blocks.send(replace(block, [])) { return }
    assert(len(block) == 0u64)
    blocks.send("tail")
    blocks.close()
}

func split(blocks: fibers.Channel<[u8]>, lines: fibers.Channel<[u8]>) {
    var line: [u8] = []
    do {
        let more = match blocks.receive() {
            Message(block) => {
                for b in block {
                    if b == 10u8 {
                        lines.send(replace(line, []))
                    } else {
                        line.push(b)
                    }
                }
                true
            }
            Closed => { false }
        }
    } while more
    if len(line) != 0u64 { lines.send(replace(line, [])) }
    lines.close()
}

func number(lines: fibers.Channel<[u8]>) {
    var n = 0u64
    do {
        let more = match lines.receive() {
            Message(line) => {
                n += 1u64
                println((n, line))
                true
            }
            Closed => { false }
        }
    } while more
}

func main() {
    let blocks = fibers.Channel<[u8]>(1u64)
    let lines = fibers.Channel<[u8]>()
    spawn source(blocks)
    spawn split(blocks, lines)
    number(lines)
}
```

```output number-lines
(1, "ab")
(2, "cde")
(3, "")
(4, "tail")
```

The source overwrites the first block before the splitter reads it. That's why we sent a copy. The second time we're through with the allocation. `replace` leaves an empty array in `block` **before** we wait for room. A pending send has to keep those bytes somewhere.

Watch the splitter hand off `ab`. The printer wakes. The splitter keeps running, gets as far as handing off `cde` and sticks there. Where do we save our place in the block? Right where we always did, in the loop on the splitter's stack.

Chapter 14 could truncate a line and use the allocation again. Here we give it away. If that gets expensive, send a batch or arrange a return trip for empty buffers. Don't reckon on spare capacity surviving a pattern binding; even a flat array transferred from a fresh `Message` can arrive with capacity cut to length.

For `spawn` and `send`, give an array a fresh whole value, even at a rendezvous. The receiver may keep it. Scalars travel by value; counted handles retain the same objects. A copy of an array of handles buys new slots, not new objects. No ordinary nonowning handles or native pointers, even tucked inside a record. No `var` argument back into the caller's stack.

## 15.4 Closing down

Suppose the printer goes home after line ten. Who takes line eleven?

The splitter waits for the printer. The source waits for the splitter. No runnable fibers, but two still alive: `LYR018`, fatal even with `--unsafe`. We won't get that diagnosis for a spinning fiber. It's running.

I'd drain a short file and throw the rest away. For a long one, let the printer close `lines`. Now the splitter must check **every** send. On false, close `blocks` and return. The source already checks its first two sends. After the third it's finished anyway.

If you mean to retry, keep the goods:

```lyric lost-offer main.ly
alias std.fibers as fibers

func main() {
    let q = fibers.Channel<[u8]>()
    q.close()
    var block = "again"
    let a = q.send(copy block)
    println((a, block))
    let b = q.send(replace(block, []))
    println((b, block))
}
```

```output lost-offer
(false, "again")
(false, "")
```

Even a closed channel gets its argument prepared. And a one-slot channel with a thousand blocked senders can have a thousand prepared arguments waiting outside it. Don't spawn a fiber per block to get around a full buffer.

## 15.5 What survives a pause?

A stack stays put. Does everything it refers to?

```lyric paused-row main.ly
var rows: [[i32]]

func append() { rows.push([8]) }

func main() {
    rows.push([7])
    let row = rows[0]
    spawn append()
    cooperate()
    println(row[0])
}
```

```reject paused-row
LYC326 at main.ly:10:13
```

Both `rows` and our stack survive. The slot containing the row may move. The compiler considers what sibling fibers can do, even if you hide the pause in a helper.

Save the old integer or select the current row after the pause. If somebody can reorder the rows, look up the customer by key. An in-bounds subscript can be a perfectly good way to bill the wrong customer.

## 15.6 A promise not to suspend

From the first pencil mark in §10.4 through the last erasure, I'd rather nobody else ran an audit. Put that work inside `nosuspend { ... }` or mark the whole function `nosuspend`, as we did with `submit`. The compiler follows calls through helpers. A send that *usually* has room won't do.

But didn't the printer call `cooperate()`? Move the pause from `print_line` to `format` in §15.1 and you'll get `LYC343` at the call to `format`. Preparing the job is our work. Printing it isn't.

Every finalizer makes this promise implicitly. Otherwise an assignment dropping a last reference might let another fiber see an object half dismantled. `nosuspend` doesn't stop a helper from calling the audit recursively, erasing our marks or tying up the worker in C. It keeps another fiber from getting a turn.

## Exercises

**15.1** In §15.2 give the channel room for two messages. Predict every line. Keep that capacity but remove the *first* `cooperate()` in `trial`. How can all three sends succeed before the first `got` line?

**15.2** Have the printer stop after two lines. Provide an input long enough to block the source when the splitter stops. Make the shutdown agreement of §15.4 work, and arrange to hear from both upstream stages when they finish. Which sends may already have succeeded? Don't rely on inserting `cooperate()` anywhere.

**15.3** The splitter receives `Closed` after a read error as well as after a good end of file if the source simply closes on either occasion. Design a stream in which the printer never numbers a partial last line after an error, but earlier complete lines still get out. Where should the error travel so it can't overtake those lines?

# 16. Working with C

Most blocks in a file of very long lines contain no newline. We might save the splitter some work by asking C's `memchr` whether we can append a whole block at once. Or we might pay to search the same bytes twice. Let's get the search right before we time it.

`memchr` returns a pointer. We want a Boolean. Let's give the pointer a very short career.

## 16.1 Two arguments become three

Files for has-byte: main.ly, support.c

```lyric has-byte main.ly
extern "C" func block_has(bytes: [u8], target: u8) -> i32

ffi func contains(const bytes: [u8], target: u8) -> bool {
    return block_has(bytes, target) != 0
}

func main() {
    var block = ['A', 0u8, 'B', 10u8]
    block.reserve(64)
    println((len(block), contains(block, 0u8), contains(block, 10u8)))
    block.truncate(3)
    println((len(block), contains(block, 0u8), contains(block, 10u8)))
    println(contains([], 0u8))
}
```

```c has-byte support.c
#include "lyric_native.h"
#include <string.h>

int32_t block_has(const uint8_t *p, uint64_t n, uint8_t target)
{
    if (n == 0) return 0;
    return memchr(p, target, (size_t)n) != NULL;
}
```

```output has-byte
(4, true, true)
(3, true, false)
false
```

Use a fresh directory for each pair. Build with `lyric main.ly -o program --c-source support.c` and run `./program`.

A string search would stop at the zero and miss the newline. A search of the whole allocation might find it *both* times. `truncate` hasn't given back the space. It has withdrawn permission to look there.

`extern "C"` names the outside routine. `ffi` lets our Lyric wrapper call it. Clients of `contains` need no such privilege.

One byte array becomes two adjacent C arguments: data and initialized length. Supply your own length and you'll have four arguments. We want three. For zero length we return before calling `memchr`; don't count on even a null pointer. Otherwise this count fits `size_t` because the array really was allocated on this target. I wouldn't make that argument about a count I read from a file.

If a library wants a C string, reject embedded zeros before adding a terminator. You might otherwise open quite a different file.

## 16.2 Looking at the interface

Run `lyric --emit-c-header main.ly`. Find `block_has`. The native build supplies this header as `lyric_native.h`. Include it where you define the adapter. Exchange the last two parameters and the C compiler will object. A linker would be delighted to find a symbol with the right name.

Now run `lyric --emit-c main.ly > program.c`. Find the call. The `.data` and `.length` come from the same array. No bytes were copied. `contains(copy block, 10u8)` would pay for a temporary lasting through the call. Neither lends C the right to keep it.

Declare the external at module scope. There's no package prefix. Pick a distinctive ASCII C identifier, avoiding C11 keywords, `main`, and names beginning with `_` or `ly_`.

## 16.3 Writing the caller's bytes

Turn each carriage-return/newline pair into one newline. Leave lone carriage returns alone. How much shorter will the second pass make the file?

Files for line-ends: main.ly, support.c

```lyric line-ends main.ly
package lines

struct Counts {
    used: u64
    ends: u64
}

extern "C" func block_fold(bytes: ref [u8]) -> Counts

ffi func normalize(var bytes: [u8]) -> u64 {
    let counts = block_fold(ref bytes)
    bytes.truncate(counts.used)
    return counts.ends
}

func show(var bytes: [u8]) {
    let ends = normalize(bytes)
    println((ends, len(bytes), bytes))
}

func main() {
    var text = "a\r\nb\n\r\r\n!\r"
    show(text)
    show(text)
    var empty: [u8] = []
    show(empty)
}
```

```c line-ends support.c
#include "lyric_native.h"

ly_native_lines__Counts block_fold(uint8_t *p, uint64_t n)
{
    uint64_t out = 0, ends = 0;
    for (uint64_t i = 0; i < n; ++i) {
        if (p[i] == 13 && i + 1 < n && p[i + 1] == 10)
            continue;
        if (p[i] == 10) ++ends;
        p[out++] = p[i];
    }
    return (ly_native_lines__Counts){ .item0 = out, .item1 = ends };
}
```

```output line-ends
(3, 8, "a\x0Ab\x0A\x0D\x0A!\x0D")
(3, 7, "a\x0Ab\x0A\x0A!\x0D")
(0, 0, "")
```

Look at `\x0D\x0A` in the first answer. We started with **two** carriage returns before a newline. Removing the second made a new pair. We've peeled off one layer of line endings.

Before iteration `i`, the bytes written occupy positions strictly below `i`. Skipping a byte widens the gap; copying one preserves it. C checks the lookahead and writes no terminator. Lyric shortens the array. By then it's much too late to fix a C overrun.

`var` asks the Lyric caller for a writable slot. `ref` authorizes writable exposure to C. For a writable `b` the foreign conventions are:

* `bytes: [u8]` takes `b` and supplies `const uint8_t *` followed by `uint64_t`.
* `bytes: const ref [u8]` takes `const ref b` or `ref b` and supplies the same read-only pair.
* `bytes: ref [u8]` takes `ref b` and supplies `uint8_t *` followed by `uint64_t`.

A plain **foreign** array parameter is read-only, unlike an ordinary Lyric array parameter. None lets C resize. To receive 4096 bytes, `resize` first, not `reserve`. Check the returned count against what you offered.

The generated header gives `Counts` its native name and fields in declaration order. Swap `item0` and `item1` and this time the C compiler won't help. Both are `uint64_t`. Three ends in eight bytes catches the mistake. Three in three wouldn't.

Use the generated definitions for by-value structs of fixed-width integers, `f32`, `f64` and other such structs. Both sides must agree on layout and calling convention. This isn't a file format. The byte pair is for parameters, not fields or results. Don't duplicate Lyric arrays or counted handles by C assignment.

## 16.4 When does the loan start?

Just before we enter C? Try computing the last argument by appending the byte we're looking for. The adapter needn't even read the buffer.

Files for late-growth: main.ly, support.c

```lyric late-growth main.ly
extern "C" func block_has(bytes: [u8], target: u8) -> i32

func finish(bytes: [u8]) -> u8 {
    bytes.push(10u8)
    return 10u8
}

ffi func check(bytes: [u8]) -> bool {
    return block_has(bytes, finish(bytes)) != 0
}

func main() {
    var block = "tail"
    println(check(block))
}
```

```c late-growth support.c
#include "lyric_native.h"

int32_t block_has(const uint8_t *p, uint64_t n, uint8_t target)
{
    return 0;
}
```

```reject late-growth
LYC326 at main.ly:9:22
```

The **first** argument picked storage the second can move. Search before appending, or finish first in a separate statement and search the finished line. Which question did we mean to ask?

Stable doesn't mean exclusive. A writable argument can alias a read-only one. Don't promise `restrict` or call a routine requiring disjoint buffers unless you've established that yourself.

## 16.5 What a pointer buys

If we want the position after all, convert the hit to an offset while both pointers refer to the same array. Give a miss a separate answer. The offset survives relocation. Insert a byte ahead of it and it may point to entirely the wrong character.

A `ptr<i32>` might point at one integer or a million. In `ffi`, `p[i]` and `p[i] = x` leave you responsible for a live non-null allocation, bounds, type, alignment, initialization and access rights. `let p` fixes the pointer, not the pointee. There's no checked loan to be had from `ref p[i]`.

For an open handle I'd use a pointer to an opaque native type. Test for null, compare valid pointers of like type, pass it back; no indexing. Put one counted object in charge of closing a shared resource, as with `File`. Copying a pointer acquires nothing. Dropping it releases nothing. After close don't even use it for identification.

Our adapters are synchronous, fixed-argument calls. No callbacks, foreign threads or variadic routines here. Don't save or free a borrowed address. For deferred work queue owned data and obtain the pointer when the job runs. A blocking call occupies the whole worker.

`ffi` identifies the small piece of Lyric that needs our particular attention. It puts no fence around the damage a bad C routine can do.

## Exercises

**16.1** Replace `contains` with a search returning the first position or the length on a miss. Demonstrate a hit at zero, a hit beyond a zero byte, a miss and an empty block. If you subtract pointers, how do you know the difference fits `ptrdiff_t`? Can you arrange the search so that you need no assumption about the maximum length of a Lyric array?

**16.2** Feed `normalize` two blocks, splitting the input at each possible position in turn. Which splits change the joined output? Design a streaming version with one byte of pending input. If the next block fills the whole buffer and its first byte isn't newline, where does the pending byte go?

**16.3** Change `block_fold` to remove the entire run of carriage returns immediately before a newline, still keeping every other carriage return. Do it in one pass without looking ahead. State an invariant that proves the write cursor never overtakes the read cursor, even at end of input.

# 17. Writing Fast Lyric

The timing calculation examines each input of a gate once. Suppose we ask for pin 0, pin 1 and so on up to the last. Still once apiece?

For the last pin, yes.

## 17.1 A wide circuit

Give 2,048 gates one level of logic. The input times are known. No file, lookup, loop detection or path printing. We want to price one decision in the analyzer, not time a substitute for it.

Save this as `bank.ly`. Both methods walk the same `TailLinked` list. Where does the search for pin 127 start?

```lyric wide-gates bank.ly
package main
alias std.relations as relations

const WIDTH: u32 = 64u32
const ROWS: u32 = 2048u32
const INDEXED: bool = false

class Circuit {
    func Circuit(self) {}
}
class Net {
    arrival: u64
    func Net(self, c: Circuit, time: u64) {
        self.arrival = time
        c.nets.append(self)
    }
}
class Pin {
    func Pin(self, gate: Gate, source: Net) {
        gate.inputs.append(self)
        source.loads.append(self)
    }
    func arrival(self) -> u64 { return self.net.parent!.arrival }
}
class Gate {
    delay: u64
    func Gate(self, output: Net, delay: u64) {
        self.delay = delay
        output.driver.insert(self)
    }

    func by_number(self) -> u64 {
        let n = self.inputs.get_count()
        var latest = 0u64
        var i = 0u32
        while i < n {
            let t = self.inputs.get_at(i).arrival()
            if t > latest { latest = t }
            i += 1u32
        }
        return latest + self.delay
    }

    func by_link(self) -> u64 {
        var latest = 0u64
        for pin in self.inputs() {
            let t = pin.arrival()
            if t > latest { latest = t }
        }
        return latest + self.delay
    }
}
relation relations.TailLinked<Circuit:nets, Net:circuit> owns
relation relations.OneToOne<Net:driver, Gate:output> owns
relation relations.TailLinked<Gate:inputs, Pin:gate> owns
relation relations.DoublyLinkedList<Net:loads, Pin:net> refs

func main() {
    let c = Circuit()
    let early = Net(c, 3u64)
    let late = Net(c, 11u64)
    var row = 0u32
    while row < ROWS {
        let output = Net(c, 0u64)
        let gate = Gate(output, row as u64)
        var i = 0u32
        while i < WIDTH {
            let source = if i == row % WIDTH { late } else { early }
            let pin = Pin(gate, source)
            i += 1u32
        }
        row += 1u32
    }

    for net in c.nets() {
        if net.driver.child != null {
            let gate = net.driver.child!
            net.arrival = if INDEXED { gate.by_number() } else { gate.by_link() }
        }
    }

    var count = 0u64
    var total = 0u64
    for net in c.nets() {
        if net.driver.child != null {
            assert(net.arrival == 11u64 + count)
            total += net.arrival
            count += 1u64
        }
    }
    assert(count == (ROWS as u64))
    println((count, total))
    c.destroy()
}
```

```output wide-gates
(2048, 2118656)
```

One late input moves right one place per row, wrapping at the edge. A timer that skips the last input fails on row 63. One that checks *only* the last input gets row 63 right and practically everything else wrong.

Only two nets supply all those pins. Replace the pins with a list of distinct sources and you'll get the right answer with two entries per gate. Now try reconnecting pin 37.

## 17.2 Count the links

Open `stdlib/relations-tail-linked.ly` beside the compiler. The tail buys cheap appends. `get_at` starts at the head. So does `get_count`.

For four pins we read `next` 0, 1, 2 and 3 times to find them and another 4 times to count them. Ten reads against four in the generator. Both routines consult four arrival times.

At width *w* that's *w(w + 1)/2* against *w*. At 128 it's **8,256 against 128**. No extra storage. Just start the next search where the last one left off.

Is the slow program quadratic? Double the number of two-input gates and you double the work. It's the **width** we squared. Ask for the distribution before settling for an average. Try Exercise 17.1 before looking at F.8.

## 17.3 Time the program you intend to ship

Build with `lyric bank.ly -O2 --soa -o bank` and run `./bank`. Change `INDEXED` to `true` for the numbered version. Try both again with `WIDTH` set to `128u32`. The answers must be identical in all four runs. For a second set of four, substitute `--aos` for `--soa`.

Measurements on an Apple M5 Pro running macOS 27.0. Each entry gives median elapsed milliseconds and median peak resident MiB. Smaller is better.

| Inputs per gate | Access | Layout | ms | MiB |
| ---: | --- | --- | ---: | ---: |
| 64 | number | SoA | 4.48 | 8.08 |
| 64 | link | SoA | 2.75 | 8.06 |
| 128 | number | SoA | 12.33 | 13.09 |
| 128 | link | SoA | 4.56 | 13.08 |
| 64 | number | AoS | 4.26 | 8.44 |
| 64 | link | AoS | 2.45 | 8.42 |
| 128 | number | AoS | 10.67 | 14.88 |
| 128 | link | AoS | 3.96 | 14.88 |

Compile once per variant. Run each once before taking data, then run six rounds through the eight executables, reversing order on alternate rounds. Start a fresh process every time. A monotonic clock ran from just before `posix_spawn` until `wait4` returned. The latter also supplied the child's `ru_maxrss`, in bytes on this system. Check the exit, output and error stream on **every** run. A clock that rounds to hundredths of a second will make several of these programs look exceptionally good.

Why not a factor of 64½ at width 128? We never predicted one. The measurement pays to start a process, construct 262,144 pins, link each twice, do the calculation, verify, print and tear everything down. Even within the calculation the numbered loop repeatedly visits recently used memory. A step isn't a unit of time.

The SoA link runs at width 128 ranged from 4.32 to 5.18 ms; the numbered runs from 12.07 to 13.61. Keep the loop from Chapter 12. We can be considerably less confident about small layout differences — these short runs on a shared machine won't settle a close race.

## 17.4 What's next to what?

Neither layout switch turns a linked list into an array indexed by pin position. They change which fields are neighbors.

![Each record groups a net’s name, visit state and arrival. Columns group the three arrival times 4, 7 and 9 together.](figures/layout.svg)

Read the arrival times 4, 7 and 9. With `--aos` (array of structures), visit three records. With `--soa` (structure of arrays), stay in one field array indexed by object number. The boxes show neighbors, not byte widths.

If I'm reading a million arrivals in allocation order, I'd bet on the field array. Follow a wire instead and the next net may be half a million objects away. I'd like the first fetch to bring along several fields of that net.

Here we used both `next` and the source backlink on nearly every pin, and the same two sources over and over. AoS had shorter median times; SoA had smaller resident sets. We didn't measure cache misses. Resident pages include more than live objects and may omit reserved storage we've never touched.

Compare `lyric --emit-c --soa bank.ly > columns.c` with `lyric --emit-c --aos bank.ly > records.c`. Find `by_link` in the frame descriptions. The first pin comes from a field subscript in one and a C `->` in the other. The generator loop is right there. In `by_number`, follow the two-argument call inside the loop to the right `get_at`.

Generated C is good evidence of where an operation came from. The native optimizer hasn't had its say yet. Don't count the temporaries and buy more memory.

## 17.5 The fastest copy

Want the name of the latest source? Save `net.name`, a `Sym`. Ask the winner for its spelling once. Saving `net.name.get_name()` every time a later signal turns up can copy every name to print one. Keep the old winner on a tie if you promised the first path.

A plain array `for` over `[[Sym]]` copies each row. Handing the copy to a `const` parameter doesn't get your money back. Pass the indexed row directly and keep the table stable. Better yet, if the rows come from a file and you're through with each as you read it, dispense with the table. `truncate(0)` lets one row reuse the space. One enormous row can set the memory bill for the rest of the run.

Now try the opposite bargain. Save a trip to the source by copying its arrival onto each pin. Change `early` from 3 to 12. At width 64 we owe 129,024 updates instead of one. A frozen design might justify a snapshot. Charge the editor for keeping it current.

## 17.6 When to stop

`-O0` through `-O3` select native optimization. They don't select the safety contract. `--debug` adds stack tracking. `--unsafe` can remove bounds and arithmetic checks; it doesn't grant permission to use a dead borrow. Comparing a checked build with an unchecked one tells us very little about our choice of algorithm. All eight builds kept the checks.

For the bank, stop at `by_link`. For an interactive analyzer, the interesting number might be the time from moving **one** pin to seeing a corrected path. Run that experiment with the circuit already built. Include an edit that introduces a loop and one that repairs it. Check the paths and diagnostics against a fresh analysis after each edit.

What if the editor wants an answer only for the affected output? We could follow the changed gate's output through its loads to find downstream work. We could stop propagating a time that hasn't changed. But suppose we moved a pin from one source to another with the same arrival. The time is right. Is the printed path right? Chapter 12 follows the current pins to recover the path; a saved path could still name the old source.

There's a pleasant advantage to knowing how to compute an answer cheaply from the facts we already have. We don't have to keep it up to date.

## Exercises

**17.1** Build two banks with the same number of gates and pins. Give every gate in one bank 64 inputs. Give alternate gates in the other 1 and 127. Predict the exact difference in reads of `next` for each algorithm. Keep the delay and the expected answer for each gate unchanged. How would you catch a timer that overlooks the last pin of a wide gate?

**17.2** A customer really does want pin number 37, often. Try an `ArrayList` for the gate's inputs. Remove pin 5. What does 37 mean now? Give two possible contracts for numbering and a test that distinguishes them. Include the cost of maintaining the one you choose.

**17.3** For the editor, compare a full timing pass with one that examines only the requested output's predecessors. Draw the smallest circuit on which the answers disagree about success. Specify a service for which both implementations would be correct before comparing their times.

# Appendix A — Language Reference

Read the forms below as templates. In `func name(x: T) -> U { body }`, substitute a name, two types and the contents of a block. The punctuation is Lyric's own. `[T]` means an array, never "perhaps a T."

For precedence, numeric limits and formats see Appendix B. For validity rules see Appendix C.

## A.1 Lines and delimiters

A newline can end a complete statement. It doesn't end one halfway through an argument list. A semicolon separates statements on the same line. The last statement before `}` needs neither. A `//` comment runs to the end of the line.

To continue an expression, open a parenthesis **before** the newline. A trailing operator alone does not continue the line. The nearest open delimiter decides: parentheses and square brackets suppress line breaks; a block nested inside them restores statement boundaries.

```lyric line-breaks main.ly
package sample

func smaller<T>(a: T, b: T) -> T where T: Comparable {
    return if a.less(b) { a } else { b }
}

func main() {
    println(smaller(
        10 +
        2,
        if true {
            let limit = 9
            limit
        } else { 20 }
    ) +
    1)
}
```

```output line-breaks
10
```

The newline after `9` ends a declaration. The newlines after the two plus signs end nothing. The first addition belongs to an argument of `smaller`; the second belongs to the argument of `println`.

The newline after `limit` leaves 9 as the value of the branch. Write `limit;` instead and the semicolon discards the value. The two branches now give `unit` and `i32`; the compiler rejects the conditional. A newline before `else` is fine, but a semicolon there is not.

Keep a declaration's clauses on one logical line, including the opening brace. A backslash is not a continuation character.

## A.2 Names and literals

Source is UTF-8, with LF or CRLF line endings. Omit the byte-order mark. The lexer rejects literal bidi controls and Unicode default-ignorable characters, even in comments. Of the control characters, only horizontal tab and line endings are allowed.

An identifier starts with `_` or a Unicode XID_Start character and continues with underscores or XID_Continue characters. Spell it in NFC. Names are case-sensitive. A lone `_` discards or matches without binding. Do not redeclare a visible local in an inner block.

The lexer treats the following words as keywords, not as prefixes of longer names:

- `as` `break` `class` `continue` `copy` `destructor` `do` `else` `enum` `extends`
- `false` `for` `from` `func` `if` `impl` `import` `in` `interface` `is`
- `let` `match` `matchtype` `null` `owns` `pub` `ref` `refs` `relation` `return`
- `self` `struct` `true` `type` `typeof` `var` `where` `while` `yield`

Reserving a word does not supply a statement: there is no `break` or `continue`. Other words have special meanings in particular positions. For instance, `child` designates a participant in `interface OneToOne<parent P, child C>` but names a field in `child: C?`.

| Spelling | Meaning |
| --- | --- |
| `false`, `true` | Boolean constants |
| `null` | Absent handle in a nullable context |
| `13`, `13u64`, `1_000` | Integer; suffix fixes the type |
| `1.25`, `1.25f32` | Floating point |
| `'A'` | One byte, type `u8` |
| `"A"` | One-element byte array, type `[u8]` |
| `"A\n\x00"` | Three bytes: 65, 10, 0 |
| `f"{{{n:08x}}}"` | An interpolated field between literal braces |
| `` `clock` `` | Interned spelling, type `Sym` |

Use decimal digits in numbers. Underscores separate digit groups. The language accepts neither hexadecimal integer notation nor exponents here; hexadecimal byte escapes inside quotes are a different matter.

A string need not be a valid identifier or even valid UTF-8 after escape processing. Identifier normalization does not apply inside strings or symbols.

Byte escapes: `\n`, `\r`, `\t`, `\\`, `\'`, `\"`, `\0` and `\xHH` (two hex digits). Ordinary and interpolated strings also accept `\u{H}` with one to six hex digits denoting a Unicode scalar. That escape emits the scalar's UTF-8 bytes. Triple quotes enclose raw text: internal newlines survive and backslashes stay literal.

```lyric escape-width main.ly
package sample

func main() {
    let byte_text = "\xE9"
    let letter = "\u{E9}"
    let raw = """\xE9"""
    assert(byte_text[0] == 233u8)
    println((len(byte_text), len(letter), len(raw)))
}
```

```output escape-width
(1, 2, 4)
```

## A.3 Files and names across files

| Form | Effect |
| --- | --- |
| `package chip.timing` | Supply the file's package name |
| `import common` | Request a module from this file |
| `alias std.relations as rel` | Shorten a package name in this file |
| `rel.OneToOne` | Qualify a name; neither import nor export it |
| `pub func f() { body }` | Export a function from the package |
| `func f() { body }` | Give it package visibility |
| `private func f(self) { body }` | Restrict a method to its declaring type in an ordinary class or struct |

Put the package first, then imports and aliases, then declarations. Use `func main() { body }` for the entry point. Compiling a directory selects its immediate `.ly` files; compiling one file does not select its neighbors. A module is a unit of loading. A package can span modules. Neither another file's import nor a shared package name substitutes for an import you need here (Chapter 12).

## A.4 Types and data declarations

| Type form | Reading |
| --- | --- |
| `bool`, `i32`, `u64`, `f64`, `unit` | Named built-in types; `unit` carries no information |
| `[T]`, `[[T]]` | Array, array of arrays |
| `(T, U)` | Tuple in field order |
| `Box<T>`, `Result<[u8]>` | Named types with type arguments |
| `Node?` | Nullable class handle; not a general optional type |
| `i32 \| bool` | Tagged union distinguished by type |
| `typeof(e)` | Static type of an expression; does not execute it |

`()` is the value of type `unit`. Parentheses alone group: `(42)` is an integer. The comma makes the tuple: `let item: (i32,) = (42,)` gives `item` one field, `item.0`. For binding several fields at once see A.8.

Use `name: T` for a field. In a struct, `name: T = e` supplies an initializer for constructions that omit the field. Separate members with newlines or semicolons.

- `struct Point { x: i32; y: i32 }` — Construct with `Point(3, 4)`, `Point(y: 4, x: 3)` or `Point { x: 3, y: 4 }`.
- `enum Reading { Blank; Sample(n: i32) }` — Construct with `Reading.Blank` or `Reading.Sample(3)`. Two variants may share identical payload types. Repeating a type in a union does not give it two meanings.
- `class Node { func Node(self) {} }` — An ordinary class with an empty constructor. Construct with `Node()`. Write a constructor even when it has nothing to do. Initialize class fields there. A class call names constructor parameters, not fields.
- `value class Node` selects counted lifetime; `create_only class Node` selects permanent identity. These replace the `class Node` heading, not the body. A `final func finish(self) { body }` in a destructible class runs before generated teardown. It must not suspend.

## A.5 Functions, methods and arguments

Start with `func f(x: T, y: U) -> V { body }`. Omit `-> V` for `unit`. Use `-> gen V` for a generator that yields values of type `V`. With no parameters write `()` in both declaration and call.

| Parameter | Caller supplies |
| --- | --- |
| `x: T` | A value for a scalar; writable storage for an aggregate, possibly a temporary |
| `const x: T` | Read access; read-only storage suffices |
| `var x: T` | An initialized, writable slot of exactly type `T` |
| `x: i32 = 1` | An argument, or permission to use the default by omitting it |

Call all three modes with `f(x)`. The ordinary call has no write-back marker. Defaults go on plain or `const` parameters, not `var`. Use constant data or `null` for a nullable class handle. Do not omit fields of a struct supplied as a parameter default.

For a different `f`, with parameters `x`, `y` and `z`, as in `f(a(), z: b(), y: c())`, positional arguments precede labeled ones. Each argument evaluates once in written order, then omitted defaults fill in declaration order. A label selects a parameter, not a variable in the caller. No parameter can be supplied twice.

Declare `func cost(self, n: i32) -> i32` inside a type. Call it as `item.cost(2)`. A read-only struct receiver takes the form `const self: Item`. For a separate implementation, leave the signature inside the class and write `func Item.cost(self, n: i32) -> i32 { body }` outside. Match visibility, names, modes and types. Put defaults only on the declaration. A second `class Item` block in the same package contributes to the same class.

For C linkage use a module declaration such as `extern "C" func block_has(bytes: [u8], target: u8) -> i32` without a body. Use `ffi func` for the Lyric wrapper. The foreign buffer forms `ref [u8]` and `const ref [u8]` have their own argument rules (Chapter 16).

## A.6 Generics, interfaces and relationships

Declare type variables: `func f<T, U>(x: T, y: U) -> T`. Call with `f(a, b)` when the written inputs determine the types, or supply them in order: `f<i32, bool>(a, b)`. An omitted argument does not infer a type.

A constraint can follow the variable (`f<T: Comparable>`) or follow the result in a `where` clause as in A.1. Separate requirements with commas. See the declaration of `Timed` in §13.4 for the visibility, qualified method name and receiver mode that go into a requirement. A type can satisfy the requirement without naming the interface. Inherited requirements count too (Chapter 13).

A relationship binds an interface to concrete participants. With the alias in A.3, write `relation rel.OneToOne<Port:driver, Gate:output> refs`. There is no body.

- `Port:driver` puts `driver` on the parent, a `Port`. `port.driver.child` reads the gate.
- `Gate:output` puts `output` on the child, a `Gate`. `gate.output.parent` reads the port.
- `port.driver.insert(gate)` and `port.driver.remove(gate)` change both ends. A role is not an independent collection variable.
- Replace `refs` with `owns` to make the parent a lifetime prerequisite of an ordinary child. With a counted child use `refs`; the membership holds a reference.

In the family definition `interface OneToOne<parent P, child C>`, participant blocks `class P { members }` and `class C { members }` supply the two sides. Membership operations use `add func` and `remove func`; a leading `prepare { checks }` precedes the link edits. `partial owns destroy(self)` and `partial refs destroy(self)` introduce cleanup bodies for each policy. The family author keeps both ends consistent. Clients use the operations, not assignments to links. See §13.8 for a complete family.

## A.7 Expressions and suffixes

Start with a name, literal, parenthesized expression, array `[a, b]`, tuple `(a, b)`, construction, or value-producing conditional or match. Give `[]` an element type by context. Read successive suffixes left to right.

| Form | Operation |
| --- | --- |
| `a[i]`, `p.0`, `p.x` | Select an element, tuple field or named member |
| `f(x)`, `p.f(x)` | Call a function or method |
| `link!` | Unwrap a known-present nullable handle; checked in safe code |
| `read()?` | Take the success value or return a compatible failure early |
| `r is Sample` | Test a variant without binding its payload |
| `x as T`, `x !as T` | Convert; the second requests wrapping integer conversion |
| `copy a` | Make independent aggregate storage |
| `replace(a, [])` | Take the previous array and leave an empty one in the slot |

In `port.driver.child!.cost(2)` the unwrap applies to `child`, not to the result of `cost`. Prefix `!` negates a Boolean; infix `!+` adds with wrapping. `!+` is one token. To unwrap and then add, separate the tokens — for example, select a numeric field first: `link!.weight + 1`.

## A.8 Bindings, statements and blocks

| Form | Use |
| --- | --- |
| `let x = e`, `let x: T = e` | Fix the binding; the contents of its storage may still change |
| `var x = e`, `var x: T = e` | Permit assignment |
| `const N: T = e` | Declare a compile-time constant |
| `x = e`, `n += e` | Assign; use ordinary assignment for projected fields and elements |
| `{ statements }` | Introduce a scope and cleanup boundary |
| `preserve x` | Assert the object survives the rest of the scope; name an immutable, nonnullable ordinary handle, not an expression (Chapter 9) |
| `return`, `return e` | Leave the function, with a result when required |
| `yield e` | Supply a value to the consuming loop, not a turn to another fiber |
| `spawn work(x)` | Prepare inputs now; queue a direct unit-returning free function |
| `nosuspend { statements }` | Check the synchronous path, including argument preparation, for suspension |

`let (x, _, y) = (42, false, 7)` binds `x` to 42 and `y` to 7. The pattern must fit the tuple. The initializer runs once; `_` takes a place but introduces no name. Both `let` and `var` introduce **new** names. `var` permits later assignment; it does not unpack a tuple into existing variables.

Put `nosuspend` before `func` to check an entire function. `cooperate()` is a call. Neither a loop boundary nor a `spawn` by itself gives another fiber a turn.

## A.9 Decisions, loops and patterns

Conditions require `bool`. Write `if test { yes }`, append `else if test { alternative }` as needed, and finish with an optional `else { no }`. For a value, cover both outcomes: `let n = if ready { 1 } else { 0 }`. In an `if` or `match` branch the last expression supplies the value unless a semicolon discards it (A.1). A function body does not return its last expression. Write `return e` for a result. Falling off the end of a `Status` or `Result<unit>` function supplies success (Chapter 7).

| Loop | Order |
| --- | --- |
| `while test { body }` | Test, then body on success; repeat |
| `do { first } while test` | First block, then test; repeat on success |
| `do { first } while test { body }` | First block, test, body on success; repeat from the first block |
| `for x in a { body }` | Visit array element copies or consume a generator |
| `for ref x in a { body }` | Visit writable array slots |
| `for x in group.items() { body }` | Visit through the relationship's `each` generator |

Locals in `first` are in scope for the test and the successful body of that iteration. A `return` in a consumer returns from the consuming function; a `return` in a generator ends production.

Write `match subject { arms }`. Separate arms with newlines or semicolons. Write `pattern => { body }` even for a single expression: `Blank => { 0 }`. Insert `if test` before `=>` for a guard.

- For an enum subject, a bare name that matches a variant selects that variant. Otherwise it introduces a binding. Capitalization makes no difference. Against a `Reading`, `Blank` selects one variant; `Blnak` can catch every reading, including `Sample(4)`. Write `Reading.Blank` to force lookup: `Reading.Blnak` is an error.
- `Sample(n)` binds the payload. `Sample(_)` matches the same variant without binding the number.
- `n: i32` selects the integer alternative of a union and binds its value.
- `_` accepts what remains. Arms are tried in order. A false guard continues the search, so a guarded arm alone does not cover its variant.

For compile-time selection write `matchtype subject { arms }`. Patterns here are types. Write `_ => { body }` for the fallback; `default` would be taken as a type name. In `matchtype<U> subject`, `[U]` can bind the element type of an array. The subject is type-checked but not executed. If it is a parameter, its caller has already supplied it.


# Appendix B — Types, Operations and Conversions

Before looking up a conversion, ask whether both operands already have types. A literal may take its type from the other operand. Two typed variables don't get that courtesy.

To find the width of a sum, look at the operands. To find the width of a shift, look at the left operand. To find the width of a field in a report, count bytes, not digits.

## B.1 Ranges and literals

| Bits | Signed type and inclusive range | Unsigned type and inclusive range |
|---|---|---|
| 8 | `i8` −128 to 127 | `u8` 0 to 255 |
| 16 | `i16` −32,768 to 32,767 | `u16` 0 to 65,535 |
| 32 | `i32` −2,147,483,648 to 2,147,483,647 | `u32` 0 to 4,294,967,295 |
| 64 | `i64` −9,223,372,036,854,775,808 to 9,223,372,036,854,775,807 | `u64` 0 to 18,446,744,073,709,551,615 |

`usize` is `u64`. Signed integers use two's complement. The extra negative number matters for negation, division and printing.

| Spelling | Type |
|---|---|
| `1_000` | `i32` absent an expected integer type |
| `1_000u16` | `u16`; use any of the eight integer suffixes above |
| `1.0`, `1.0f64`, `1.0f32` | `f64`, `f64`, `f32` respectively |
| `true`, `false` | `bool`; no numeric truth test |
| `()` | `unit`, a type with just one value |
| `'A'`, `'\x41'` | `u8`, value 65 |
| `"A"`, `[65u8]` | `[u8]`, length one |
| `null` | Absence in a nullable class handle such as `Node?` |

Numbers are decimal. Use a single underscore between digits for legibility, not a comma. Lyric has no hex literals and no scientific notation in source. See A.2 for escapes.

A decimal point matters: an integer never converts implicitly to a float. Even `let x: f32 = 1.0` asks for an implicit narrowing; write `1.0f32`.

An unsuffixed integer literal takes its type from the destination (`let n: u8 = 12`). In arithmetic, a typed neighbor wins (B.4). The literal must fit whatever type it gets. Even a comparison can surprise you:

```lyric byte-limit main.ly
package bounds

func main() {
    let sample = 1u8
    println(sample < 300)
}
```

```reject byte-limit
LYC310 at main.ly:5:22
```

The compiler needs a type for `300` before it can compare. Give it one and the comparison works across widths (B.4). The compiler won't quietly retype `sample` to rescue the literal.

## B.2 Initialization

| Storage | What supplies the first value? |
|---|---|
| Local `var n: i32` | You do, on every path reaching a read. There is no implicit zero. |
| Global `var n: i32` | The inert default. Give a type, not an `=` clause. Do application setup explicitly. |
| Explicit struct construction | Written inputs in source order, then initializers for omitted fields in declaration order. Supply every field lacking an initializer. |
| Class construction | An explicit constructor, even for an empty class. |
| Extra capacity after `reserve` | Nothing. No additional element can be read. |
| New elements after growth by `resize` | Each element's inert default. |

An inert default runs no user code. Integers start at zero, floats at positive zero, booleans at false, arrays empty and nullable handles null. Tuples and structs need defaults for every component.

A named enum needs a default only for the payload of its first variant; the compiler selects that variant. An anonymous union or non-nullable class handle has no default. An empty array can hold either type: append actual values rather than asking for blanks.

```lyric blank-stock main.ly
package inventory

struct Bin {
    reorder: i32 = 12
}

var spare: Bin

func main() {
    var shelf: [Bin] = []
    shelf.resize(1)
    shelf.push(Bin())
    println((spare.reorder, shelf[0].reorder, shelf[1].reorder))
}
```

```output blank-stock
(0, 0, 12)
```

If twelve is a useful suggestion, the initializer does its job. If a zero reorder point would shut down the factory, don't put blank bins into service.

## B.3 Precedence and evaluation

Tightest first. Each row binds more tightly than the next.

| Forms | Operation |
|---|---|
| `.` `()` `[]` postfix `!` and `?`, `is` `as` `!as` | Select, call, index, unwrap, propagate, test, convert |
| prefix `-` `!-` `!` | Negate, negate modulo width, logical not |
| `*` `!*` `/` `%` | Multiply, divide, remainder |
| `+` `!+` `-` `!-` | Add, subtract |
| `<<` `>>` | Shift |
| `&` | Bitwise AND |
| `^` | Bitwise exclusive OR |
| `\|` | Bitwise OR |
| `<` `<=` `>` `>=` | Order |
| `==` `!=` | Equality, inequality |
| `&&` | Logical AND |
| `\|\|` | Logical OR |

`flags & 1 == 0` tests the low bit. `-n as i64` negates **after** conversion. Write `(-n) as i64` to negate at the original width.

Binary arithmetic associates left. Operands evaluate left to right regardless of grouping. `&&` skips its right operand on false; `||` skips on true. Both require booleans.

Assignment is a statement. Compound forms `+=`, `-=`, `*=`, `/=`, `!+=`, `!-=`, `!*=` evaluate the destination once. Use a writable local or named writable alias; use ordinary assignment for an indexed element or field. For storage selection across the right side, see Appendix C.

## B.4 Choosing an integer type

**Implicit conversion** requires that the destination range contain every source value. Same sign: widen. Unsigned to signed: use strictly more bits. Signed to unsigned: convert explicitly. A positive value in an `i32` variable is still an `i32`. A `var` parameter needs the exact slot type; widening a value doesn't widen its slot.

**Unsuffixed literals.** In binary arithmetic, a typed operand sets the type of an unsuffixed integer on the other side. If neither operand has a type, the compiler uses the integer type expected by the binding, parameter or return statement. If neither clue exists, it picks `i32`.

```lyric sum-width main.ly
package widths

func main() {
    let a: u16 = 255u8 !+ 1
    let b: u16 = 255 !+ 1
    let c: u16 = 65535 !+ 1
    let d = 65535 !+ 1
    println((a, b, c, d))
}
```

```output sum-width
(0, 256, 0, 65536)
```

The wrapping addition `!+` makes the width visible. In `a` the sum wraps at eight bits; only the zero gets widened. Remove the suffix and `b` adds at sixteen bits. So does `c`, this time with enough to wrap. Remove the destination type and `d` adds at 32 bits. A destination can supply a missing type but can't promote an already-typed operation.

**Binary arithmetic and bitwise AND, OR and XOR** use whichever operand type contains both ranges. If neither does, there's no operation. `u32` plus `i64` gives `i64`; `u32` plus `i32` is an error even if assigned to `i64`. Convert before adding. The wrapping operators follow the same type selection.

**Comparison** needs no common integer type. All six comparisons use mathematical values, even between `i64` and `u64`.

**Conversion** with `as T` preserves the mathematical integer or fails in safe mode. `!as T` reduces the value modulo 2 raised to the **destination** width, then interprets the bits as `T`. The target may be `typeof(expr)`; the compiler checks `expr` but never evaluates it.

```lyric two-extensions main.ly
package wire

func main() {
    let sample = 1u8
    let delta: i8 = -1
    let code = delta !as u8
    println((sample < 300u16, delta < 0u64))
    println((delta !as u16, code as u16))
    println(f"{delta:x} {code:x} {delta !as u16:x}")
}
```

```output two-extensions
(true, true)
(65535, 255)
-1 ff ffff
```

To inspect a signed byte's bits, convert to an unsigned **byte** first. Going straight to sixteen bits reduces −1 modulo 65,536. That fills all sixteen bits with ones, not just the original eight. Asking for hexadecimal changes the radix, not the sign.

## B.5 Integer edge cases

| Operation on N bits | Rule in safe code |
|---|---|
| `+` `-` `*` and unary `-` | Check that the result fits, even for unsigned types. |
| `!+` `!-` `!*` and unary `!-` | Reduce modulo 2 to the power N. The signed minimum negates to itself. |
| `&` `^` and bitwise OR | Operate on the selected width's bits. For complement, XOR with an all-ones mask of that width. |
| `x << k` | Discard high bits, fill with zeros. No overflow check on discarded bits. |
| `x >> k` | Fill with the sign bit if signed, zeros if unsigned. |
| `x / y` | Truncate toward zero. Signed minimum divided by −1 overflows. |
| `x % y` | A nonzero remainder has the dividend's sign. Signed minimum modulo −1 is valid zero. |

Both shifts keep the left operand's type. Any integer count type works, but the count must be at least zero and less than N. Both division and remainder require a nonzero divisor.

```lyric negative-pages main.ly
package pages

func main() {
    let offset = -7
    println((offset / 4, offset % 4))
    println((offset >> 2, offset & 3))
}
```

```output negative-pages
(-1, -3)
(-2, 1)
```

Both pairs reconstruct −7 as four times the first number plus the second. Only the second pair gives an index into a four-element page.

Safe integer checks can reject constants at compile time. A failing dynamic check stops the program — not with a recoverable `Err`. `--unsafe` drops the checks but not the distinction between ordinary and modular operations. It doesn't promise wrapping, normalize a bad shift count or define division by zero. Explicit wrapping keeps its meaning in either mode.

## B.6 Floating point and casts

| Type | IEEE 754 | Significant bits | Least positive subnormal | Greatest finite magnitude |
|---|---|---|---|---|
| `f32` | binary32 | 24 | 2⁻¹⁴⁹ | (2 − 2⁻²³) × 2¹²⁷ |
| `f64` | binary64 | 53 | 2⁻¹⁰⁷⁴ | (2 − 2⁻⁵²) × 2¹⁰²³ |

With p significant bits, every integer from −2^p through 2^p is exact, endpoints included. The next positive integer is not. Overflow yields signed infinity. Underflow admits subnormals and signed zero. Invalid arithmetic — zero divided by zero, for example — produces NaN.

NaN is unequal even to itself; all four order tests against it return false. So `!(a < b)` need not mean `a >= b`.

| From → to | Rule |
|---|---|
| `f32` → `f64` | Implicit, also in mixed float arithmetic and comparison. Exact for finite values. |
| `f64` → `f32` | Explicit `as`; rounds, possibly to infinity or zero. |
| Integer → float | Explicit `as`; rounds to the target precision. |
| Float → integer | Explicit `as`; truncate toward zero, then check representability in safe mode. NaN and infinities fail. `(-0.75) as u8` gives zero. |

**Intermediate rounding.** Left-to-right evaluation tells you when operands are fetched, not when a product rounds. In `a * b + c` the C compiler may fuse the multiply and add, rounding once instead of twice. Don't count on identical last bits across compilers, optimization settings or targets. The display rules in B.7 apply to the value you actually got.

A comparison between integer and float needs an explicit conversion. `!as` applies to integers only. For the encoding rather than the numerical value, use `f32_bits` (returns `u32`) or `f64_bits` (returns `u64`). Calling the latter on an `f32` widens first. Don't rely on a particular NaN payload surviving conversion.

```lyric zero-sign main.ly
package meter

func main() {
    let cold = -0.0f32
    println((cold == 0.0f32, cold as i32))
    println(f"{cold:.2f} {f32_bits(cold):08x} {f64_bits(cold):016x}")
}
```

```output zero-sign
(true, 0)
-0.00 80000000 8000000000000000
```

Zero has one vote in a comparison and two spellings on the instrument panel.

## B.7 Display and format fields

`print`, `println`, `to_string` and a bare field in `f"{x}"` use the same default display. `println` adds a newline. A top-level `[u8]` emits the bytes themselves; nested byte arrays are quoted and escaped. `[65, 66]` without other context displays as `[65, 66]`; `[65u8, 66u8]` displays as `AB`. A whole object can expose private fields. Choose the fields yourself for a public report.

Write `{{` and `}}` for literal braces. Interpolation captures fields once, left to right, before formatting them into an owned byte array.

After the expression, omit the colon or give a colon and at least one option in this order:

1. **Alignment:** `<` left or `>` right. Default left for text and booleans, right for numbers.
2. **Sign:** `+` or one space for nonnegative numbers. Without it, only minus signs appear on mantissas and integers.
3. **Zero:** `0` pads numbers after the sign. Requires width; excludes explicit alignment.
4. **Width:** positive minimum byte count, sign included. Pad with spaces unless zero-padding. Never truncate.
5. **Precision:** a point followed by a decimal count, floats only.
6. **Presentation:** one letter from the table below.

Width and precision are literal decimal `u32` values without separators or leading zeros. In `08x` the zero is an option; the width is eight. Write `.0` for precision zero.

| Value | Presentations and restrictions |
|---|---|
| Byte string `[u8]` | Optional `s`; width and alignment only besides `s`. |
| Boolean | `true` or `false`; only width and alignment, no letter. |
| Integer, including a single byte such as `'A'` | `d` decimal (default), `x` or `X` hexadecimal, `o` octal, `b` binary. No radix prefix, no precision. |
| Float | Shortest round trip by default. `f` fixed and `e` scientific count places after the point; `g` general counts significant digits, at least one. Each letter defaults to six. Precision alone selects `g`. |

```lyric report-width main.ly
package report

func main() {
    let label = "\u{E9}"
    println(f"[{label:4s}] [{42:+06d}] [{1000:2}]")
    println(f"{2.5:.0f} {3.5:.0f} {999.5:.3g}")
    let rate = 1000000.0
    println(f"{rate} {rate:.1e} {rate:.1f}")
}
```

```output report-width
[é  ] [+00042] [1000]
2 4 1e+03
1e+06 1.0e+06 1000000.0
```

The label occupies two UTF-8 bytes, leaving room for two spaces. A minimum of two bytes never costs `1000` a digit.

**Rounding.** Round the binary value to nearest, ties to an even last digit. Both halves in the example are exact. With `g`, use the decimal exponent *after rounding*: switch to scientific notation below −4 or at the precision. `999.5` rounds to a thousand, exponent three — just enough to switch. Strip trailing fractional zeros and an empty point in `g`. In `e` and `f`, keep all requested places; zero places omits the point.

**Default.** Use the shortest significant digit sequence that reads back to the same binary value under nearest-even rounding. Prefer the closest such number, then an even last digit. Use the shorter of ordinary and scientific spelling, ordinary on a tie. This explains why a million prints with an exponent although Lyric source won't accept one. Scientific exponents use lowercase `e`, a mandatory sign and at least two digits. The decimal point is always `.`.

**Exceptional values.** Keep a negative sign even when rounding to zero. Infinity prints `inf` or `-inf`; NaN prints `nan`, with no payload or original sign. A requested plus or space applies to `inf` and `nan`. Zero-padding uses spaces instead for these special words.


# Appendix C — Ownership and Lifetime Reference

`let x = a[i]` can save an integer, borrow a row, remember an object without keeping it alive, or keep it alive. Look at the element's type. If you change the declaration to an assignment, look at the destination too.

## C.1 Binding and copying

| Source of a new local binding | What the name gives you |
|---|---|
| Integer, float, Boolean | The value at evaluation time. |
| Existing array, tuple or struct | An alias for the selected storage, with its access permissions. |
| Fresh array, tuple or struct; `copy` of one | An owner, responsible for cleanup. String literals make fresh arrays. |
| Existing named enum value | A value, not an alias for the source's tag and payload. |
| Ordinary class handle | The same object, with no new claim on its lifetime. |
| `value class` handle | A counted hold on the same object. |
| `create_only class` handle | The same permanent object; no count. |
| Native pointer | The same pointer. No acquisition or release of the native resource. |

**Fixed means fixed target.** Neither `let view = rows[i]` nor `var view = rows[i]` saves a recipe for finding the row again. Changing `i` has no effect. In the `var` case, given a writable row, `view = [7]` replaces that row's contents. It doesn't redirect `view`. A named `const` byte string has read-only backing; use `copy` to edit it.

**Copy stops at a handle.** `copy` evaluates its operand once and duplicates value storage recursively. Each copied array starts with capacity equal to length, even inside another array. Replacing a handle in the copy leaves the original slot alone. Changing the object through that handle changes the one object both see. Counted leaves acquire holds; ordinary leaves still depend on their owners. Null holds nothing.

**Patterns bind values.** Destructuring and payload bindings in a match don't lend writable slots into the original. A failed guard must leave the payload available to another arm. Even when the compiler reuses a fresh result's allocation for an array binding, you get the copy's capacity, not its old reservation.

## C.2 Assignment, replacement and return

| Operation | What happens to the source |
|---|---|
| Assign an existing array to an initialized local array, field or array element | Store an independent value. The source survives. Assignment through an alias writes its target. |
| Store a value in a record or append with `push` | Store a value, never a borrowed slot. The compiler copies an existing row; a fresh whole row can supply its storage directly. |
| Overwrite a counted holder | Secure the incoming hold before releasing the old one, even when both name the same object. |
| Return a whole local aggregate owner or assign it to a whole global of its exact type | Transfer ownership. Reinitialize the local before reuse. |
| Supply an owned aggregate result or whole global from a borrowed parameter, alias, field, indexed element or global | Use `copy` for an independent value. To take the contents of a writable slot and leave a substitute, use `replace`. |
| Return a scalar or handle | Return the value, never access to the slot. A counted result needs a hold; an ordinary object must survive the return and cleanup. |

Two assignments from `page`:

```lyric file-page main.ly
package proof

var saved: [i32]
func main() {
    var page = [4]
    page.reserve(8)
    var draft = [0]
    draft = page
    page[0] = 6
    saved = page
    page = [9]
    println((draft, saved, page))
    println((capacity(draft), capacity(saved) >= 8))
}
```

```output file-page
([4], [6], [9])
(1, true)
```

`draft` got a copy. Had we written `var draft = page` instead of declaring and then assigning, we'd have borrowed `page` and the final read of `draft` would be invalid after transfer. The whole global `saved` got the allocation. That's a rule, not a last-use optimization:

```lyric spent-page main.ly
package proof

var saved: [i32]
func main() {
    var page = [4]
    saved = page
    println(page)
}
```

```reject spent-page
LYC307 at main.ly:7:5
```

Write `saved = copy page` to keep using the original. After transfer, a whole new assignment must reach every use on every path, including the next trip around a loop. It doesn't revive old aliases.

**Selecting the destination.** In `a[index()] = make()`, the compiler selects and checks the destination once, before evaluating `make()`. `make()` may change the index variable but must not invalidate the slot. The runtime secures the new value before releasing the old one. Releasing the old value can itself destroy objects (C.7).

**Taking the old value.** `replace(slot, new)` needs initialized writable storage. It selects the slot once, prepares the replacement, then takes what's **now** in the slot, installs the replacement and returns the displaced value. This is not an atomic exchange between threads.

```lyric late-page main.ly
package proof

func prepare(slot: [i32]) -> [i32] {
    slot[0] = 2
    return [3]
}
func main() {
    var page = [1]
    let prior = replace(page, prepare(page))
    println((prior, page))
}
```

```output late-page
([2], [3])
```

The address is early. The value is late.

## C.3 Passing arguments

Read the parameter declaration. The caller writes the same argument in all three modes.

| Parameter | What travels | What can change through it |
|---|---|---|
| Plain scalar or class handle | Snapshot | No write-back to the caller's variable. A handle still reaches the object. |
| Plain array, tuple or struct, including plain struct `self` | Writable borrow of existing storage or of a temporary owner | Contents, including whole-value replacement. |
| `const` | Same snapshot or borrow, read-only through this path | Nothing through this path. Other paths can write. Accepts read-only storage. |
| `var` | An initialized writable caller slot of exactly the declared type | The slot itself. No conversion, literal or throwaway copy. |

```lyric three-readings main.ly
package proof

func revise(var x: i32) -> i32 {
    x = 9
    return 4
}
func see(n: i32, const row: [i32], var cell: i32, delta: i32) {
    println((n, row[0], cell))
    cell += delta
    println((n, row[0], cell))
}
func main() {
    var a = [3]
    see(a[0], a, a[0], revise(a[0]))
}
```

```output three-readings
(3, 9, 9)
(3, 13, 13)
```

Only `n` remembers three. The fourth argument writes nine after the first three have been evaluated. Both the read-only row and the writable cell see that change and the subsequent addition. A borrow needn't be exclusive.

**Order and duration.** Evaluate arguments once in source order, then omitted defaults in declaration order. Labels affect placement, not evaluation order. Keep selected storage valid across later arguments and through its uses in the callee. `copy a` supplies an independent temporary for a plain array parameter — useful for scratch work, useless as an output buffer. No borrowed slot may escape in a result or persistent field.

The caller protects a counted snapshot from evaluation through callee cleanup. This includes a method's receiver on a counted object, except for constructor and finalizer `self`, which have their own lifetime rules. Replacing the caller's variable in a later argument doesn't switch the object. The callee borrows the hold; to save the object in an owning field it needs another. A `var` handle parameter selects the variable instead.

**Across C.** A foreign `[u8]` argument lends read-only bytes, not a writable Lyric array. The foreign `ref [u8]` form requires explicit writable acquisition. Keep backing stable during later arguments. C gets initialized length, not capacity, and must not save the address past the call. See Chapter 16.

## C.4 Invalidation and iteration

A borrowed slot must stay allocated, at a stable address and valid for its type through every possible use, including indirect uses and cleanup. The last use can precede the end of the block. Check both arms of a branch and the next iteration of a loop.

| What you kept | What can go wrong |
|---|---|
| `let view = rows` | The descriptor itself can lose its owner. Growth of its own backing needn't move the descriptor. |
| `let row = rows[i]` for an array of arrays | The descriptor of `row` is **in** the outer backing. Growing `rows` can move it. |
| A `var` argument selecting `rows[i][j]` | Replacing the inner array can free the cell even if the outer array never moves. Removing the row or destroying its owner does the same. |
| A field borrowed from an object | The containing object or its property storage matters, even for an integer field. Permanent object identity doesn't pin storage. |
| A handle read from an array | The object is separate. Array relocation alone needn't kill it. Destruction invalidates the handle even if the slot never moves. |

**Growth and removal.** Treat `push`, growing `resize` and capacity increases as possible relocations. A prior `reserve` isn't a static proof. Shrinking ends removed elements' lifetimes and cleans them up. `truncate(0)` keeps capacity; `resize(0)` relinquishes it. Neither keeps the elements. Restoring the length, index, tag or even the address doesn't restore a borrow. Finish using a borrow before mutation; acquire afresh afterward. If you need the same *item*, check that the same index still means that item.

**Array loops.** `for x in a` copies each element; `for ref x in a` selects its slot. Both walks need the array backing. To grow the array while working, use an index and select anew. Decide whether to stop at the initial length or the current one.

**Generator and relationship loops.** A computed generator argument lives through the expansion. `yield` hands control to the loop body; a return from that body can skip the producer's next statement. Don't put indispensable cleanup there. Keep membership stable during a relationship walk. A counted visit holds the child alive, not in position. A linked producer may read `next` only after your body runs. To delete, repeatedly take the current first child from a surviving parent. A saved successor can die in the same cascade.

## C.5 Removing links and destroying endpoints

Read `Parent:children, Child:parent` as two roles, in parent-first order. The policy governs a **current membership**. Use the relationship's methods to change both ends together.

| Binding and child | Remove membership | Destroy parent while still linked |
|---|---|---|
| `owns`, ordinary | Detach; unlinking alone doesn't delete the child. | Destroy child, even if it has other owning parents. |
| `refs`, ordinary | Detach. | Detach; no destruction through this link. |
| `refs`, counted | Unlink, then release one hold. | Same. Another holder can keep the child alive. |
| `refs`, create-only | Detach. | Detach. The child is permanent. |

**Destroy the child instead.** Destroying an ordinary child removes it from every parent. It doesn't destroy parents via backlinks. Other links still matter: a team and a player can each own a registration. Deleting the team destroys the registration and shortens the player's list. Deleting just the registration shortens both lists. See Chapter 8.

**What keeps an object alive?** An ordinary local handle doesn't. Arrange explicit destruction of an independent ordinary object or give it an owner. Persistent links to destructible ordinary objects need maintained relationships, not raw handle fields hidden in records. A temporary local stack of handles can serve a pass that doesn't destroy their targets.

A `value class` child cannot be owned by `owns` or explicitly destroyed. Each `refs` membership holds it once, not once per structural link. Sibling links and managed backlinks add no holds. A local initialized from a counted link acquires a hold; so does a direct counted field, even one named `parent`. Retaining cycles aren't collected. A `create_only` target needs neither counts nor destruction; it cannot be an `owns` child either.

**After a destructive call.** A possible destruction of *any* instance of an ordinary class can invalidate saved handles of that class. This includes indirect calls, implicit releases and cascades. `LYC330` gives a possible route, not proof that this particular object died. Reacquire from a surviving structure. Never follow a stale object's backlink. `!` checks presence, not survival.

**When identity matters.** `preserve name` asserts survival from that point to the end of the enclosing block for a live, immutable, nonnullable ordinary local or value parameter. Only that binding gets the exception to conservative invalidation. It doesn't retain the object, protect its children or stabilize backing. Safe mode stops with `LYR016` on attempted destruction while preserved or preservation during destruction. Unsafe mode assumes the promise. Use it only when you can explain why the object cannot die. Chapter 9 contrasts keeping a particular team with taking whichever team is now first.

## C.6 Queuing and suspending

| Operation | Lifetime rule on the single worker |
|---|---|
| `spawn work(x)` | Prepare inputs now; defer only the outer call. The queued invocation must survive the caller. No `var` write-back. |
| `channel.send(x)` | Prepare an owned message before waiting. Acceptance transfers it to the buffer or receiver. Failure releases it; no rollback of argument effects. |
| `channel.close()` | Refuse unaccepted offers. Already accepted messages remain deliverable, even if the sender hasn't resumed. Receiver gets `Closed` after draining. |
| `cooperate()` or a potentially blocking call | The stack survives. Shared storage can change or vanish through sibling actions. Reacquire after the pause from a surviving owner. |

For both spawn and send: snapshot scalars, retain counted handles and transfer fresh whole aggregates. Use `copy a` for an existing array or `replace(a, [])` to surrender its allocation. `replace` leaves `a` empty even if `send` returns false. No ordinary nonowning handles or native pointers, even inside a copied container. A counted object can be shared and mutable.

`nosuspend` checks the synchronous path, including argument preparation, not the deferred job. `LYC343` flags a path that can pause. The check doesn't prevent synchronous destruction. The lifetime checker doesn't rely on the precise queue at a pause: possible sibling growth yields the same `LYC326` as local growth. See Chapter 15.

Suspending gives another fiber on this worker a chance to run. Blocking the worker in a native call can keep *all* its fibers waiting. A promise not to suspend isn't a promise to return promptly.

## C.7 Cleanup and finalization

**Leave a scope.** On normal exit, return or propagation by `?`, secure any outgoing result first. Then unwind pending local cleanup in reverse order, restoring prior `preserve` states even for nested assertions. Release owned storage and counted holds, not the targets of borrows. A transferred owner has nothing left to release. At a call site, release call-bounded owners in reverse acquisition order before the caller uses the result. Check the result across those releases: a temporary parent might own the very child you're returning.

Cleanup doesn't clear algorithm marks, undo edits or destroy an independent ordinary object because its last local name went away. Handle failure locally when it needs such work. Fatal termination doesn't promise normal cleanup.

**Replace a global or exit the program.** Assigning to `saved` in C.2 releases its previous contents. Normal program exit doesn't sweep global objects or release counted globals. If those effects matter, tear down the roots explicitly while the program is running.

**Destroy an object.** For a completed destructible object:

1. Run its `final` hook, if any. Its own teardown hasn't removed its memberships yet. An ancestor may already be partway through destruction.
2. Detach it from all parents.
3. Clean up children according to C.5. Read current membership after each cascade; don't depend on an order among relationships within a phase.
4. Release remaining fields, then free the object's storage.

A final hook returns `unit`. It cannot veto destruction, suspend, publish a surviving alias to the dying object or call anything that might destroy any instance of its own class. The last restriction includes implicit releases. Generated structural teardown after the hook can still destroy same-class children.

If construction can fail, check what you can before constructing the object. The current compiler doesn't support fallible constructors.

**Last counted release.** The object becomes eligible for destruction. Don't depend on the exact time or relative order of counted finalizers. If closing a file matters, close it explicitly and check the status. A second holder keeps the file object alive; it doesn't keep the file open.


# Appendix D — Standard Library Reference

`file.write_once(bytes)` and `file.write_all(bytes)` differ even when the whole write takes one call. You can put `?` after the first. After the second you must decide what to do with a count **and** an error.

The compiler loads the adjacent `stdlib`. Names such as `Status` are available directly. For other packages use the full name or an alias: `alias std.io as io`. Each heading below names the package. Signatures like `f.read(var bytes: [u8]) -> Result<u64>` show the receiver, parameter mode and result. Write `f.read(block)` with a writable variable. An omitted arrow means no result. Compiler operations used alongside the library appear in call notation.

## D.1 Status and Result — std

- `Status.ok() -> Status` needs no error storage. A function returning `Status` also succeeds by reaching the end of its body.
- `Status.error(code: StatusCode, message: [u8]) -> Status` requires a code other than `StatusCode.Ok`. A copied status can share the diagnostic.
- `s.is_ok() -> bool`, `s.code() -> StatusCode` and `s.message() -> [u8]` borrow a `Status` read-only. The message is an independent array, empty on success. Branch on the code; print the message.
- `Result<T>.Ok(value: T)` carries the answer. `Result<T>.Err(error: Status)` requires a failure. `Ok(0u64)` is a perfectly good answer to a read request. Don't make an error to report it.

`call()?` propagates failure from a `Status` or `Result<T>` to an enclosing function that returns `Status` or a `Result` (the success types need not agree; see §7.2). On success a `Result` call supplies its `T`. If another call follows on **both** paths, save the first result, make the second call and only then propagate. See `deliver` in §14.1.

**StatusCode**, grouped for lookup, not in ordinal order:

- Success: `Ok`.
- Request and state: `InvalidArgument`, `OutOfRange`, `NotFound`, `AlreadyExists`, `FailedPrecondition`.
- Access: `Unauthenticated`, `PermissionDenied`.
- Execution: `Cancelled`, `Aborted`, `DeadlineExceeded`, `Unavailable`, `ResourceExhausted`.
- Other failures: `Unimplemented`, `Internal`, `DataLoss`, `Unknown`.

## D.2 Files and descriptors — std.io

- `open_file(const path: [u8]) -> Result<File>` opens for reading. A missing file gives `NotFound`.
- `create_file(const path: [u8]) -> Result<File>` creates for writing. An existing file gives `AlreadyExists`; there is no implicit truncation. An embedded zero in the path is invalid.
- `f.read(var bytes: [u8]) -> Result<u64>` requests `len(bytes)` bytes, not `capacity(bytes)`. Success returns the length of the new prefix. The array length doesn't change. For a regular file, zero on a nonempty request means end of file. A short positive read doesn't.
- `f.write_once(const bytes: [u8]) -> Result<u64>` makes one attempt. Success returns the prefix accepted, possibly short. `?` checks for failure, **not** for a short count.
- `f.write_all(const bytes: [u8]) -> WriteProgress` continues after short writes. Fields: `written: u64` and `status: Status`. Success means `written == len(bytes)`. Failure leaves the first `written` bytes accounted for; repeating the whole request may duplicate them. Zero progress with bytes outstanding gives `Unavailable`.
- `f.close() -> Status` closes for every holder of this counted `File`. A second close succeeds without another system call, even if the first close failed. Save the first answer. Finalization can discharge an outstanding close but can't return its error to you.

The free function `write_once(fd: i32, const bytes: [u8]) -> Result<u64>` borrows a descriptor, for example `1` for standard output. It neither acquires nor closes it. Use it instead of display output when the caller needs the count or error. Interruption or a would-block condition can give `Unavailable`; that's a reason to consult your retry policy, not to spin.

**Which operation needs a new handle?** Run once in an empty scratch directory. This leaves `stamp` containing the single byte `58` hexadecimal.

```lyric stamp-close main.ly
alias std.io as io

func trial() -> Status {
    let f = io.create_file("stamp")?
    let other = f
    let sent = f.write_all("X")
    let closed = other.close()
    sent.status?
    closed?
    assert(sent.written == 1u64)
    f.close()?
    let late = f.write_all("Y")
    assert(late.written == 0u64)
    assert(late.status.code() is StatusCode.FailedPrecondition)
    match io.create_file("stamp") {
        Ok(unexpected) => { assert(false) }
        Err(s) => { assert(s.code() is StatusCode.AlreadyExists) }
    }
    let input = io.open_file("stamp")?
    var b = [0u8]
    let n = input.read(b)?
    assert(n == 1u64)
    assert(b[0] == 'X')
    let tail = input.read(b)?
    assert(tail == 0u64)
    input.close()?
    println(f"closed twice; stamp still contains {b}")
}

func main() {
    let result = trial()
    assert(result.is_ok())
}
```

```output stamp-close
closed twice; stamp still contains X
```

Closing took away the ability to write through `f`. It didn't remove the name from the directory. Opening that name bought a new `File`; copying `f` never did.

## D.3 Directories — std.io

- `open_directory(const path: [u8]) -> Result<Directory>` acquires a counted stream. Two holders advance the **same** cursor.
- `d.next() -> Result<DirectoryStep>` separates a read failure from two successful steps: `Entry(entry: DirectoryEntry)` and `End`. After `let step = d.next()?`, match `step` on `Entry(e)` and `End`. Don't infer end from a failure.
- `DirectoryEntry` has `name: [u8]`, `is_directory: bool` and `is_symlink: bool`. The entry copies the name before the next system read; it isn't a view into the stream. Ordinary borrow rules still apply to a field of the entry. Save `copy e.name` to keep the bytes past the binding.
- `d.close() -> Status` discharges the close obligation even on error. Another close succeeds; another `next` gives `FailedPrecondition`.

The adapter skips `.` and `..` and classifies each entry without following a symbolic link. A link to a directory is a link here. Two false flags don't prove a regular file. Names aren't sorted, and a copied name doesn't guarantee the file will still exist when opened.

## D.4 Arrays, bytes and display

For `a: [T]`, sizes and indices use `u64`.

- `len(a) -> u64` counts initialized elements. `capacity(a) -> u64` counts slots. `a.reserve(n)` provides room for at least `n` without changing the length.
- `a.resize(n)` changes the length, initializing added elements or dropping removed ones. For the change in capacity on resizing to zero, see §5.2. Releasing an allocation doesn't guarantee a drop in the process's resident size. `a.truncate(n)` shortens to `n` while keeping the allocation; use `n <= len(a)`.
- `a.push(x)` appends one element of type `T`. Growth can relocate the storage. Take a new borrow after a possible relocation. `copy a` gives independent backing; it doesn't clone objects named by handles inside it. See Appendix C.
- For `b: [u8]`, `b.equals(other: [u8]) -> bool` compares contents, including embedded zeros. `b.get_hash() -> u64` returns a hash, not a unique name. A quoted string is a byte array. Count bytes, not characters.
- `f"{x}"` makes a byte array. `println(x)` displays a value followed by a newline. A top-level byte array displays its bytes; a byte array inside a displayed tuple is quoted and escaped. For widths, bases and floating-point precision see §B.7. For exact binary output with error reporting see §D.2.

## D.5 Symbols — std

`sym(text: [u8]) -> Sym` interns by byte content. On a miss the table keeps its own copy. On a hit the result has the same identity. `s.equals(other: Sym) -> bool` compares identities; `s.key_equals(text: [u8]) -> bool` compares spelling. `s.get_hash() -> u64` returns the stored hash. `s.get_name() -> [u8]` copies the spelling out.

A symbol lives until process exit. Intern the column **names** in a log reader; think twice before interning the column **contents**. Destroying a dictionary keyed by symbols won't shrink the symbol table.

## D.6 Dictionaries — std.collections

`Dict<K, V>()` constructs an empty ordinary object. The key must be `Hashable` (§D.8). The dictionary owns the entries. For `d: Dict<K, V>`:

- `d.set(key: K, value: V)` copies both on insertion. On a hit it replaces the value with a copy in the existing entry. Entry identity survives; a borrow into the old value needn't.
- `d.get(key: K) -> DictEntry<K, V>?` returns null on a miss. On a hit `entry.value` is the actual writable `V`. Saving the handle doesn't make a second entry. Save `copy entry.value` for independent aggregate storage. `entry.get_key() -> K` returns a copy. `entry.get_hash() -> u64` and `entry.key_equals(key: K) -> bool` serve the index.
- `d.has(key: K) -> bool` tests membership. Prefer `get` if you'll use the entry; `has` followed by `get` searches twice.
- `d.len() -> i32` counts entries. `d.keys() -> [K]` builds an array of key copies in unspecified order. It snapshots keys, not membership: a later `get` can miss.
- `d.remove(key: K) -> bool` returns false on a miss and destroys the entry on a hit. `d.destroy()` destroys the remaining entries and the dictionary. Neither destroys ordinary objects named by the values.

## D.7 Relationships — std.relations

A relation indexes objects you give it. A dictionary creates an object for each pair you give it. `Dict.remove` takes a **key**; `HashIndex.remove` takes a **child**.

`P` is the parent type, `C` the child type. Select the role on the appropriate object: if the parent role is `jobs`, write `p.jobs.remove(job)`. A child's `parent: P?` belongs to its corresponding role. The methods below omit the role prefix.

Supply an unattached child for insertion and a current member for `remove(child: C)`. These are preconditions, not unsuccessful searches. Removal unlinks; don't confuse it with `child.destroy()`. A counted child can lose a retention on unlink. The `owns` or `refs` declaration determines what happens to membership and dependents on destruction (Appendix C).

**OneToOne.** Parent field `child: C?`; `insert(child: C)` requires both ends free. `remove(child: C)` clears both ends.

**LinkedList, TailLinked, DoublyLinkedList.** All three provide parent `first: C?`, child `next: C?`, and these parent operations:

- `each() -> gen C`, `get_count() -> u32`, `get_at(index: u32) -> C`. Use a valid zero-based index. `get_at` walks from the front; a loop over successive indices turns one traversal into quadratic work.
- `prepend(child: C)`, `insert_after(child: C, previous: C?)`, `remove(child: C)`. A null predecessor means prepend. A non-null predecessor must belong to this list.

`TailLinked` and `DoublyLinkedList` add `last: C?` and `append(child: C)`. `DoublyLinkedList` also gives the child `previous: C?` and the parent `insert_before(child: C, next: C?)`. A null successor means append.

**ArrayList.** Parent: `append(child: C)`, `remove(child: C)`, `get_length() -> u64`, `get_at(index: u64) -> C`, `each() -> gen C`. Child: `get_index() -> u64` gives the current position while attached. Use valid indices. Removal can move the last child into the hole. Saving its old index won't save its identity.

**`HashIndex<P, C, K>`.** Parent: `get(key: K) -> C?`, `try_insert(child: C, key: K) -> bool`, `remove(child: C)`, `get_length() -> u64`, `each() -> gen C`, `get_first() -> C?`; child: `get_next() -> C?`. Null ends the walk. Don't rely on hash order.

`K` must satisfy `Hashable` (§D.8). The child `C` supplies two public methods: `get_hash() -> u64` must return the hash of its key, and `key_equals(key: K) -> bool` must compare by `K`'s equality rule. Insertion hashes the child. Lookup hashes the requested key before consulting a single child. If those hashes disagree for equal keys, the search can miss.

The key passed to `try_insert` must already match the child's. A duplicate returns false without replacing the resident. To change a key, unlink, change, then handle possible failure to reinsert. A duplicate at that point leaves your object outside the index.

A full walk by `each` or by `get_first` and `get_next` scans the index's capacity, not just its live entries. You may change non-key data. Keep keys and object lifetimes stable; any membership change invalidates the walk. Don't remove the current child and ask it for the next one. Even if the child survives, `get_next` on a detached child returns null.

None of these generators takes a snapshot. To empty an owning linked list by destruction, repeatedly fetch its **present** first child. The old one's successor may also have gone away.

## D.8 Structural requirements — std

These are requirements on `T`, not conversions to an interface object. See Chapter 13 for inference and specialization.

- `Equatable<T>`: `x.equals(other: T) -> bool`.
- `Comparable<T>`: `Equatable` plus `x.less(other: T) -> bool`.
- `Hashable<T>`: `Equatable` plus `x.get_hash() -> u64`. Equal keys must hash alike; unequal keys may also hash alike.
- `Numeric<T>`: `T.zero() -> T`, `T.one() -> T`, `x.add(other: T) -> T`, `x.mul(other: T) -> T`. This says nothing about division, ordering or even negative numbers. For built-in arithmetic and conversions see Appendix B.

## D.9 Channels — std.fibers

`Channel<T>(buffer_size: u64 = 0u64)` constructs a counted channel shared by its holders. Zero means rendezvous. A positive size counts queued messages, not bytes.

- `q.send(value) -> bool` takes a `T` at the call site. The compiler packages it as a `Delivery<T>`; don't wrap it yourself. It may suspend. True means accepted, not processed. False means closed before acceptance. Either outcome consumes the prepared payload. For an array choose explicitly between sending `copy block` and handing off the old contents with `replace(block, [])`.
- `q.receive() -> Delivery<T>` may suspend. Match `Message(value: T)` or `Closed`. An empty open channel isn't a closed channel.
- `q.close()` rejects outstanding unaccepted offers and prevents further sends from succeeding. Accepted messages drain in FIFO order before `Closed`. Repeated close is harmless.

The order in which calls return needn't match the order in which messages were accepted. A receiver can finish with a message before its sender gets back `true`. See Chapter 15 for scheduling and suspension.


# Appendix E — The Compiler and Toolchain

To build an executable, put the input first. To inspect the translation, put the input last.

- `lyric main.ly -O2 --aos -o app` builds `app`. Run it with `./app`.
- `lyric --emit-c -O2 --aos main.ly > app.c` writes C. It doesn't run the C compiler.

In the second command, moving `--aos` to the end gives a usage error. The short usage message lists very few of the things the compiler knows how to do.

## E.1 Files, modules and entry points

Checking answers a question about the source. It won't tell you whether the linker can find the C routine you promised in Chapter 16. For that, build the executable.

Keep the distribution together. The compiler needs the matching `stdlib` directory beside **the compiler**, not beside `main.ly`. It contains Lyric source and native support. Executable builds also need the host C compiler and linker. These examples assume `lyric` is on your command search path.

- `lyric main.ly` selects one file and follows its imports. The import root is the file's directory. Entry is `main` in the file's package. The default output is the input path without the final suffix: `main` here.
- `lyric .` selects all immediate `.ly` files in the current directory and follows their imports. Entry is `main` in package `main`. The default output is `a.out`.
- `lyric src -o analyze` selects the directory `src` the same way. The import root is now `src`, but `analyze` goes in the current directory. Use `-o` to name the executable in either form. Don't use an existing source or data file for the output.

Write `func main()` with no arguments or result. Omitting the package header selects package `main`. Directory selection isn't recursive. If `src/reader/input.ly` imports `"common"` in the last build above, the compiler looks in `src/common`, not `src/reader/common`. An import loads a module; its own imports load further modules. Only the importing file gets the corresponding direct visibility. A package name or alias won't fetch a missing body. See Chapter 12.

To check without building, use `lyric --check main.ly` or `lyric --check .`. Success is silent. To check code with no entry point, use `lyric --check-library .` instead. It produces no archive. If a directory full of perfectly good functions gets `LYC305` for a missing `main`, ask first whether you meant to build a program.

## E.2 Native code and libraries

Major and minor versions occupy successive bytes of a number, major above minor. The C function discards the low byte. Save **both** files in an empty directory.

Files for link-version: main.ly, support.c

```lyric link-version main.ly
extern "C" func major_version(v: u32) -> u32

ffi func main() {
    println(major_version(3u32 * 256u32 + 7u32))
}
```

```c link-version support.c
#include "lyric_native.h"

uint32_t major_version(uint32_t v) {
    return v >> 8;
}
```

`lyric --check .` succeeds. `lyric . -o probe` fails. Look above `LYC006` for the linker's complaint about `major_version`. Directory selection picked up every Lyric file and not a single C file. The declaration was enough to check the call; the linker wants the definition.

Use `lyric main.ly --c-source support.c -o probe && ./probe`.

```output link-version
3
```

**Native build options**, after the Lyric input:

- `--c-source support.c` compiles the additional source as part of the build. The driver supplies `lyric_native.h`. Include it in the adapter so the C compiler can compare the definition against the generated prototype.
- `-I include` adds a search directory for C headers. It has no effect on Lyric imports.
- `--c-library lib/version.a` supplies a particular library file. Alternatively, `-L lib -l version` adds a library search directory and asks the linker to find a library by name, for instance `libversion.a`. Which file wins when several qualify depends on the host toolchain.

Supply the definition once. If the adapter is already in the archive, don't also compile `support.c`. If the Lyric declaration changes, rebuild the adapter against the new header. A successful link tells you little about agreement on argument types. See Chapter 16 for the byte-array calling convention.

## E.3 Optimization, diagnostics and layout

- `-O0` is the default. `-O1`, `-O2` and `-O3` request increasing optimization levels. Select one. A native build passes the level to the C compiler. With `--emit-c` it controls Lyric's translation only; supply the level again when you compile the C yourself.
- `--debug` requests Lyric call-stack tracking. Level zero already includes it. Higher levels keep the immediate location of a retained failing check but drop the chain of callers. Try `lyric main.ly --c-source support.c -O2 --debug -o probe` to keep both optimization and the chain.
- `--soa` (default) groups like fields of class instances together. `--aos` groups the fields of each instance together. Select at most one. Neither changes ownership or traversal order. See Chapter 17 for a comparison with the same workload.

**Safe is the default at every optimization level.** `--unsafe` drops runtime checks on arithmetic overflow, zero divisors, shift counts, conversion ranges, array indices and explicit nullable unwraps. It doesn't make overflow wrap. An unchecked operation can produce undefined behavior in the generated C. For deliberate wrapping, use the operators in Appendix B.

An assertion evaluates its condition once in either mode. False gives `LYR010` in safe mode; in unsafe mode it doesn't stop the program. Don't use assertions to reject bad input. Type, initialization, ownership and static lifetime checks still apply in unsafe builds, as do mandatory allocation integrity checks. `--debug` doesn't restore the omitted checks.

## E.4 Inspection and generated files

These commands write to standard output. Save diagnostics separately. Don't merge standard error into a file you're going to compile.

- `lyric --inspect-tokens main.ly` shows tokens with text, byte offsets and source positions. Use it when the complaint is about a character you can't see.
- `lyric --inspect-syntax main.ly` shows the parse tree. Look here to settle which expression an operator took as its operand.
- `lyric --inspect-ir main.ly > program.json` shows the intermediate representation. Even the version program includes library code. Search for `major_version` rather than reading from the top.
- `lyric --emit-c main.ly > program.c` shows the translation, including the call. It won't contain the body from `support.c`.
- `lyric --emit-c-header main.ly > lyric_native.h` gives the native declarations. Generate the pair from the same sources, compiler and library. Use an empty build directory for inspection; an old header beside `support.c` can win a quoted include search over the one the driver supplies.

The shell opens a redirected output **before** the compiler sees the input. A failed translation can destroy the last good file. Write a new one and install it only on success: `lyric --emit-c main.ly > next.c && mv next.c program.c`.

## E.5 Reading a failure

A nonzero exit from the compiler means don't run the target. It might still be yesterday's executable. Use `&&` between the build and the run.

- **Usage instead of a source location:** check the mode and the position of the input. `-O2` belongs on a build or C emission, not on `--check`.
- **A Lyric source diagnostic:** in `main.ly:1:6` the last two numbers are line and column, starting at one. A byte offset of five counts from zero. Read the accompanying notes. With `LYC330` the complaint may be at the use of a handle; the interesting operation may be an earlier call that can destroy its object. The path is a possibility, not an execution trace (Chapter 9).
- **A C compiler or linker diagnostic followed by `LYC006`:** start with the native diagnostic. A missing header, a conflicting prototype and a missing definition need three different repairs (§E.2).
- **A runtime diagnostic:** the build succeeded. `LYR018` means live fibers remain but none can run. Look for the operation that was supposed to wake one of them (Chapter 15). No amount of relinking will supply a receiver.


# Appendix F — Selected Exercise Solutions

Try the exercise on its original input first. Then change just enough of the input to make your solution and mine disagree. That's the interesting case, even when you're right.

## F.1 Exercise 2.3 — Simultaneous assignment

How much of the calculator's memory must we save to exchange two cells? None. It's the answers we must save.

Leave the scanner alone. It already gives us `Kind.Mark(c)` for a comma just as it does for a dollar sign. The parser is what needs the comma. In `calculate`, if we find a comma after the leading name, require a second name and an equals sign. Save both slot numbers. Reject a repeated destination at the second name; a typo in `a,b = 1,2` could silently destroy a good answer. Leave the old one-name and expression cases alone.

Call `expression` for the first answer, require a comma, then call `answer` for the second. Use `?` on both calls. Why two different readers? The comma would be junk to `answer`; the dollar sign in `a,b = b,a$` wouldn't bother `expression` at all. Only now store the two integers. Let the calculator display the second.

Start with 3 and 8. The defective line should leave 3 and 8; take off the dollar sign and we should get 8 and 3. A machine that makes the first deposit too soon gives us 8 and 8. All this depends on a small grammatical favor: **assignment isn't an expression**. If the first expression could itself make a deposit, postponing the two outer stores wouldn't suffice.

## F.2 Exercise 3.2 — The missing sixty-fifth bit

Subtract the smaller reading from the larger, halve the difference and walk that far up from the smaller. Or add the readings a bit at a time, dividing by two as we go.

```lyric mean-readings main.ly
func middle(a: u64, b: u64) -> u64 {
    if a < b { return a + (b - a) / 2u64 }
    return b + (a - b) / 2u64
}

func check(a: u64, b: u64) {
    let m = (a & b) + ((a ^ b) >> 1)
    assert(m == middle(a, b))
    println(m)
}

func main() {
    let top = 18446744073709551615u64
    check(0u64, top)
    check(top, top)
    check(7u64, 3u64)
}
```

```output mean-readings
9223372036854775807
18446744073709551615
5
```

A bit worth 4 in both readings contributes 8 to the sum, hence 4 to the mean. A bit worth 4 in just one contributes 2. The only fraction to discard comes from an unmatched units bit. That's the shift. The two terms can share bits; in the last call we add 3 and 2. The addition fits because the rounded-down mean never exceeds the larger reading.

## F.3 Exercise 5.3 — Moving the holes to the end

Just before reading row `r`, the first `w` rows contain the answer so far. Every row from `w` up to but not including `r` is empty. If there's a hole, we know where to put the next row.

```lyric move-rows main.ly
func pack(var rows: [[u8]]) {
    var w = 0u64
    var r = 0u64
    while r < len(rows) {
        if len(rows[r]) != 0u64 {
            if w != r { rows[w] = replace(rows[r], []) }
            w += 1u64
        }
        r += 1u64
    }
    rows.truncate(w)
}

func main() {
    var rows = ["A", "", "BC", "", "D", ""]
    rows[2].reserve(80u64)
    pack(rows)
    println(rows)
    println(capacity(rows[1]) >= 80u64)
}
```

```output move-rows
["A", "BC", "D"]
true
```

Moving a row fills the first hole and leaves a new hole at `r`. No row in the unexamined suffix moves. `truncate` has only empty rows to dispose of, though an empty row may still own storage.

Look at the capacity of `BC` **in the batch**. A `copy` would have room for two bytes. Inspecting it in a plain `for` loop would make just such a copy and convict an innocent program.

## F.4 Exercise 9.2 — Cancelling even shirts

Put a thousand odd shirts ahead of a thousand even ones. A fresh search from the front for each cancellation examines the odd shirts a million times. Instead, collect all the work in one pass and find each next job without scanning.

Drop the assertion in §9.4's finalizer that we're returning the first shirt. Shirt 7 is going to sit at the head of this list all afternoon.

```lyric even-shirts main.ly
alias std.relations as relations

class Team {
    func Team(self) {}
    func cancel_even(self) {
        for r in self.roster() {
            if r.number % 2 == 0 { self.pending.append(r) }
        }
        while self.pending.first != null {
            let r = self.pending.first!
            println(f"cancel {r.number}")
            r.destroy()
        }
    }
}
class Registration {
    number: i32
    func Registration(self, team: Team, n: i32) {
        self.number = n
        team.roster.append(self)
    }
}
relation relations.DoublyLinkedList<Team:roster, Registration:team> owns
relation relations.DoublyLinkedList<Team:pending, Registration:job> refs

func main() {
    let t = Team()
    for n in [7, 4, 9, 2, 5] { let entry = Registration(t, n) }
    t.cancel_even()
    t.cancel_even()
    for r in t.roster() { println(f"keep {r.number}") }
    t.destroy()
}
```

```output even-shirts
cancel 4
cancel 2
keep 7
keep 9
keep 5
```

The team appears twice as parent. Only `roster` owns the registration. Destruction detaches the registration from **both** lists. If cancelling 4 also destroys 2, the next test finds an empty work list. No one holds a stale handle to 2. An array of saved handles wouldn't have this property.

Both lists permit constant-time removal of a known child, even one in the middle. The cost is a second set of links on every registration, odd shirts included. We also agreed to finish the job before starting another one on the same team.

## F.5 Exercise 10.2 — The last offense

Have `scan` and `audit` return `Status` instead of a single finding. Return the court error directly, or `Status.ok()` after the last booking, however many clashes we printed. For each booking at position `i`, check the court as before. Read `player.first_booking`. If it's nonzero, print that position and `i` and **go on**. Otherwise store `i`. For A, B, B, A, B we get (2, 3), (1, 4), (2, 5).

To report the previous offense instead of the first, move the store out of the `else` and place it **after** the print test. Rename the field `last_booking`. The third booking changes B's position to 3, so the last pair becomes (3, 5).

Try A, A, B. With the first rule the positions on A and B finish at 1 and 3. The prefix cleanup in §10.5 clears A at booking 1, sees zero at booking 2 and goes home. With the second rule it goes home at booking 1: A now says 2. Either way B shows up at the next session with an excellent alibi for being somewhere else.

Keep the full cleanup walk in `audit`, even on a court error. Or link each player for cleanup on the first visit only. The position may change a dozen times; the obligation to clear it arises once.

## F.6 Exercise 13.2 — A thousand equal times

Suppose records 250 through 1,249 all have time 12, and all preceding times are smaller. Number from zero. A binary search of the block starts for the first time at least 12 finds record 256. We've missed six records before we've started decoding.

**Search one block earlier.** Keep the times of records 0, 256, 512 and so on in a dense array. Use `lower` on it. Let the resulting gap be `k`.

* If there are no records, return 0. Otherwise if `k` is zero, the first record qualifies.
* Start with the absolute time of block `k - 1`. It's too early. Add that block's successive deltas, stopping at the first qualifying record or the end of the block.
* If none qualifies, return the start of block `k`, or the record count if no such block exists.

Every block before the one we decode ends no later than that block starts. None of those records can qualify. We needn't decode a single delta in block `k`.

A billion records make 3,906,250 full blocks. The table costs 31,250,000 bytes, before credit for any deltas it replaces. Binary search needs at most 22 comparisons. Decoding needs at most 255 additions and 255 more comparisons. This assumes we can **find** a block's deltas by number. With variable-length encoding, store a byte offset too; eight bytes per offset doubles the table. Don't binary-search the times and then walk from the front to reach the answer.

## F.7 Exercise 15.3 — The last line on a bad day

The source delivers `"one\ntw"` and then fails. The printer owes us line 1 and a complaint. It doesn't owe us line 2. Suppose the source reports errors on a separate channel. Who promises the printer won't hear the complaint first?

Put the verdict in the same queue as the evidence. Use an enum with `Data` carrying bytes, `End` carrying nothing, and `Failed` carrying a `Status`. Use it on both channels. On the first, one `Data` means a block; on the second it means a complete line. Each writer sends exactly one terminal message and then closes. Keep §15.3's agreement that readers stay to the end.

The splitter sends a line at every newline, including an empty line. On `End` it also sends a nonempty tail, then `End`. On `Failed` it discards the tail and forwards the failure. The printer numbers only `Data`. For our block, failure gives `Data("one"), Failed(status)`. A clean stop after the very same bytes gives `Data("one"), Data("tw"), End`.

Treat `Closed` **before** a terminal message as a broken protocol, not permission to print the tail. Otherwise the first writer who forgets a verdict has quietly put the bug back.

## F.8 Exercise 17.1 — The price of an average

Consider two gates. With 64 pins each, `by_number` reads `next` 2,080 times per gate, or 4,160 in all. With 1 and 127 pins the count is 1 plus 8,128, or 8,129. That's **3,969 extra reads per pair**. For §17.1's 2,048 gates, the difference is 4,064,256. `by_link` reads 128 links per pair either way. These counts include the walk to count the pins in `by_number` and exclude construction and teardown.

Keep the row number as the delay. Put the only late arrival, 11, on the last pin of every gate, even the one-pin gates. Give all other pins time 3. Check each output against 11 plus its row number. A timer that quits one pin early has nowhere to hide.

Why 3,969? It's 63 squared. In the formula *w(w + 1)/2*, substitute widths 64 minus *d* and 64 plus *d* and add. The terms linear in *d* cancel. The two halves of *d* squared don't. If a customer gives us the average width, we can price the link walk. To price the numbered walk we need the variance too.


# Index

Numbers refer to sections. Letters lead to the appendices. **9.4** shows why a loop can't destroy the registration it just visited; **C.4** gives the rule; **F.4** shows how to cancel just the even shirts.

## Signs and switches

- `!` — Boolean negation, A.7, B.3; unwrap a handle, 6.8; why presence isn't survival, C.5.
- `!+`, `!-`, `!*` — wrapping arithmetic, 3.1, B.5. `!as` — wrapping conversion, B.4.
- `?` — on a type, 6.8; on a call, 7.2; why one doesn't imply the other, 7.5.
- `:` — argument label, 4.1; participant role, 8.1; type constraint, 13.2; format options, B.7.
- `_` — digit separator, B.1; discard a result, 7.5; skip a tuple field, A.8; catch remaining cases, A.9.
- `|` — type union, 6.4; alternative patterns, 6.6; bitwise OR versus `||`, B.3.
- `--aos`, `--soa` — 17.4, E.3.
- `--c-library`, `--c-source`, `-I`, `-L`, `-l` — E.2.
- `--check`, `--check-library` — E.1.
- `--debug`, `--unsafe` — 7.6, E.3.
- `--emit-c`, `--emit-c-header` — 16.2, E.4.
- `--inspect-ir`, `--inspect-syntax`, `--inspect-tokens` — E.4.
- `-o` — output name, E.1. `-O0` through `-O3` — optimization, 17.6, E.3.

## A

- **Absence** — unset versus zero, 6.5; missing object, 6.8; missing file as a successful start, 7.4.
- **Access control** — packages and clients, 12.5; `pub` and `private`, A.3; displaying private fields, B.7.
- **Active** — unfinished visit, 11.1.
- **Alias** — package abbreviation, A.3; another name for storage, 5.4, C.1; simultaneous read and write, C.3.
- **Analyzer** — see **Circuit analyzer**.
- **Arguments** — evaluation versus placement, 4.1; defaults, 4.3; modes, A.5, C.3; prepared before queuing, 15.1; a later argument invalidates an earlier one, 16.4.
- **Arithmetic** — choosing a width, 3.2, B.4; edge cases, B.5; exact differences before rounding, 3.6; mean without overflow, F.2.
- **`ArrayList`** — numbered access, 10.3; removal can change another child's index, D.7.
- **Arrays** — length and capacity, 5.2; strings, 5.3; rows of unequal length, 5.5; growth under a borrow, 5.6; handing over the allocation, 5.7; operations, D.4; compacting rows in place, F.3.
- **`as`** — conversions, B.4, B.6; package aliases, A.3.
- **`assert`** — bugs versus bad input, 7.6; what runs with checks off, E.3.
- **Assignment** — unlike binding, C.1, C.2; compound forms, B.3; selecting the destination once, C.2; simultaneous, F.1.
- **Audit, scheduling** — first clash, 10.1; marks on players, 10.4; clearing them, 10.5; reporting every clash, F.5.

## B

- **Backlinks** — who can write them, 8.1; following the other direction, 8.3; which links retain, C.5.
- **Benchmarking** — checking the workload, 17.1; counting versus timing, 17.2, 17.3; changing the question, 17.6.
- **Binary search** — first equal key, 13.1; block index with repeated keys, F.6.
- **Binding** — fixed name versus fixed contents, 1.3, C.1; pattern or misspelled variant, 6.5, A.9; tuple unpacking, A.8.
- **Bits** — masks and shifts, 3.4; sign extension, B.4; negative offsets, B.5; floating point representations, B.6.
- **Boolean** — conditions, A.9; short circuit, 3.5, B.3; negating a floating point comparison, 3.7.
- **Borrow** — selected storage, not a recipe, 1.4, C.1; through a call, C.3; last use and invalidation, C.4; across a pause, 15.5; into C, 16.1, 16.4.
- **`break`, `continue`** — reserved but unavailable, A.2; test in mid-loop, 4.5; early return from a search, 4.6.
- **Buffer reuse** — keeping capacity, 5.2; stale suffix after a read, 14.1; after a send, 15.3; cost of the largest row, 17.5.
- **Build** — first program, 1.1; directory versus file, 12.4, E.1; adding C, E.2; stale executable, E.5.
- **Bytes** — literals and escapes, A.2; text, 5.3; content comparison, D.4; embedded zero, 16.1.

## C

- **C, calling convention** — pointer and count, 16.1; prototype, 16.2; writable bytes and struct result, 16.3; pointer lifetime, 16.5; linking, E.2.
- **Cache** — locality, 17.4; keeping derived answers current, 11.6, 17.5, 17.6.
- **Calculator** — addition, 2.1; locating a bad number, 2.2; scanner and parser, 2.3; precedence, 2.4; rejecting trailing junk, 2.5; token spans, 6.1; memory keys, 6.5, 7.1; exchanging cells, F.1.
- **Capacity** — versus length, 5.2; after a copy or match, C.1; hash traversal cost, D.7; channel limit, 15.4.
- **Cardinality** — one-to-one, one-to-many, many-to-many, 8.5.
- **Casts** — integers, B.4; floating point, B.6.
- **`Channel`** — acceptance versus resumption, 15.2; payload ownership, C.6; shutdown, 15.4; signatures, D.9; reporting a stream error, F.7.
- **Characters** — byte versus Unicode scalar, A.2; counting bytes for alignment, B.7.
- **Circuit analyzer** — vocabulary and visit states, 11.1; pins and ownership, 11.2; single file, 11.3; checking connectivity, 11.4; critical path, 11.5; editing, 11.6; seven files, 12.2; reading a circuit file, 14.6; timing a bank of gates, 17.1.
- **Classes** — identity and construction, 8.1; one class across modules, 12.1; ordinary, counted and permanent, A.4, C.5; storage layout, 17.4.
- **Cleanup** — early return, 7.3; explicit close, 7.4; temporary marks, 10.5; after a failed graph walk, 11.6; order and exceptions, C.7.
- **`close`** — file shared by two holders, 9.7, D.2; directory, D.3; channel, 15.2, D.9.
- **Comments** — A.1; forbidden source characters, A.2.
- **`Comparable`** — inherited `Equatable` requirement, 13.3, D.8.
- **Comparison** — mixed integer types, B.4; NaN, B.6; object identity, 8.1; strings and symbols, D.4, D.5.
- **Compiler** — entry point and input selection, E.1; options, E.2, E.3; inspecting the translation, E.4; interpreting failure, E.5. See also **Signs and switches**.
- **Concurrency** — see **Fibers**, **`Channel`**.
- **`const`** — compile-time data, 3.3, A.8; read-only access, C.3; struct receiver, 13.4.
- **Constructors** — struct fields, 6.2; class parameters, 8.1; unfinished object, 11.6; initialization rules, B.2.
- **Conversions** — see **Casts**.
- **`cooperate`** — runnable queue, 15.1; waking versus running, 15.2.
- **`copy`** — audit record, 1.3, 5.4; stops at a handle, C.1; avoiding a copy, 17.5.
- **Coroutines** — suspended call stacks, 15.1; contrast with generators, 4.6.
- **Counted objects** — `value class`, 9.6; calls, C.3; membership and cycles, C.5; last release, C.7.
- **`create_only`** — declaration, A.4; permanent identity, C.1, C.5.
- **Critical path** — recovering it without saving it, 11.5; same time, different path, 17.6.
- **Cycles** — busy marks, 7.3; retaining references, C.5; circuit loops versus shared inputs, 11.1.

## D

- **Dangling references** — 9.1, 9.4.
- **Deadlock** — no runnable fiber versus a spinning one, 15.4, E.5.
- **Declarations** — separate implementation, 12.6; syntax, A.3, A.4, A.5.
- **Defaults** — parameters, 4.3, A.5; omitted fields, 6.2; inert values instead of initializers, B.2; type inference, 13.2.
- **Delete** — see **Destruction**, **Removal**.
- **`Delivery`** — `Message` versus `Closed`, 15.2, D.9.
- **Depth-first search** — active chain, 11.1; stack depth, 11.6.
- **Destruction** — parent or child first, 8.3, 8.4; possible indirect effects, 9.1; during traversal, 9.4, F.4; teardown order, C.7.
- **Destructor** — see finalization, C.7.
- **Destructuring** — tuples, A.8; payloads, 6.7, C.1.
- **Diagnostics** — calculator positions, 2.2, 6.1; reading compiler notes, 9.1, E.5. See also **LYC**, **LYR**.
- **`Dict`** — line frequencies, 14.3; who owns the key, 14.4; lookup, update and removal, D.6.
- **Directories** — compiling one, E.1; reading entries and symbolic links, D.3.
- **Division** — negative operands, remainder and overflow, B.5; recoverable errors, 7.1, 7.2.
- **`do`** — scope and position of the test, 4.4, 4.5, A.9.
- **Done** — remembered answer, 11.1.
- **`DoublyLinkedList`** — splice by identity, 8.1; operations, D.7; pending work, F.4.

## E

- **End of file** — short read versus zero, 14.1, D.2; unterminated line, 15.3, F.7.
- **`enum`** — payloads, 6.3; repeated types, 6.4; matching, 6.5; default variant, B.2.
- **Equality** — see **Comparison**.
- **`Err`** — see **`Result`**.
- **Errors** — missing data, 7.1; propagation, 7.2; context and recovery, 7.4; obligation to inspect, 7.5; fatal checks, 7.6.
- **Escapes** — bytes, Unicode and raw strings, A.2; literal braces, B.7.
- **Evaluation order** — operands, 3.5; calls, 4.1; struct construction, 6.2; assignment and replacement, C.2; interpolation, B.7.
- **Exceptions** — returning a failure instead, 7.2; cleanup, 7.3; failures you can't catch, 7.6.
- **Exercise solutions** — 2.3, F.1; 3.2, F.2; 5.3, F.3; 9.2, F.4; 10.2, F.5; 13.2, F.6; 15.3, F.7; 17.1, F.8.
- **`extern`** — declaration and wrapper, A.5, 16.1; supplying the definition, E.2.

## F

- **`ffi`** — see **C, calling convention**.
- **Fibers** — first example, 1.6; stacks and scheduling on one worker, 15.1; pipeline, 15.3; shared storage, 15.5; suspension checks, 15.6.
- **Files** — absent, empty or corrupt, 7.4; last reference versus close, 9.7; copying, 14.1; partial writes, 14.2; operations and descriptors, D.2.
- **`final`** — what the hook can still see, 9.5; suspension, 15.6; restrictions and timing, C.7.
- **Floating point** — lost precision, 3.6; exceptional comparisons, 3.7; ranges, casts and fused operations, B.6; printing, B.7.
- **`for`** — generator, 4.6; row copy versus `for ref`, 5.5; deleting members, 9.4; backing required by both array walks, C.4.
- **Format strings** — field order, widths, bases, rounding and special values, B.7.
- **Functions** — arguments, 4.1, 4.2; defaults and inference, 4.3; recursion, 4.7; separate bodies, 12.6; declarations, A.5.

## G

- **Generators** — `yield`, expansion and early exit, 4.6; implicit `each`, 8.3; who reads `next`, 9.4; lifetime, C.4.
- **Generics** — inference, 13.2; constraints, 13.3, 13.4; relationship binding, 13.5; type selection, 13.6; specialization cost, 13.7; syntax, A.6.
- **`get_at`** — cost on a linked list, 17.2; index types, D.7.
- **Globals** — initialization, B.2; transfer to a whole global, C.2; program exit, C.7.
- **Graphs** — see **Circuit analyzer**, **Cycles**.
- **Guards** — coverage and order of attempts, 6.5, 6.6; preserving a payload, C.1.

## H

- **Handles** — identity, 8.1; ordinary lifetime, 9.1; nullable, 6.8; counted, 9.6; copied inside an array, C.1.
- **Hash map** — storing pairs, D.6; indexing existing objects, D.7.
- **`Hashable`** — equality and hash contract, D.8.
- **`HashIndex`** — finding a player, 10.2; traversal order, 10.3; binding, 13.5; duplicates and changing a key, D.7.
- **Header, C** — generated prototype, 16.2; stale header, E.4.
- **Hello, Lyers!** — 1.1.
- **Hexadecimal** — byte escapes versus numeric literals, A.2; signed values, B.4; output, B.7.

## I

- **I/O** — see **Files**, **Directories**.
- **Identifiers** — spelling, normalization and reserved words, A.2.
- **Identity** — two players named Sam, 8.1; interned spellings, D.5; finding the same item again, 15.5.
- **`if`** — statement or value, A.9; losing the value to a semicolon, A.1.
- **Imports** — loading versus visibility, 12.4; syntax, A.3; root directory, E.1.
- **Inference** — omitted arguments, 4.3, 13.2; integer literals, B.4.
- **Initialization** — locals on every path, 4.4; struct fields, 6.2; unfinished classes, 11.6; globals and array growth, B.2.
- **Integers** — ranges and suffixes, B.1; mixed signs and widths, B.4; shifts, overflow and division, B.5.
- **Interfaces** — structural requirements, 13.3, D.8; relationship families, 13.5, 13.8, A.6.
- **Interning** — player codes, 10.2; when not to intern, 14.5; `Sym` operations, D.5.
- **Interpolation** — see **Format strings**.
- **Invalidation** — storage, 5.6, 9.3; objects, 9.1; iterators, C.4, D.7; suspension, 15.5; foreign arguments, 16.4.
- **Iterators** — see **Generators**, **`for`**.

## K

- **Keys** — symbol spelling, D.5; copied dictionary keys, D.6; indexed child supplies its own key, D.7.
- **Keywords** — reserved versus contextual, A.2.

## L

- **Layout** — array of structures versus structure of arrays, 17.3, 17.4, E.3.
- **`len`** — initialized elements, 5.2, D.4; dictionary entries, D.6.
- **`let`** — what stays fixed, 1.3, C.1; destructuring, A.8.
- **Library** — building a Lyric interface, 12.5, 12.6; checking without `main`, E.1; linking a native library, E.2. See also **Standard library**.
- **Lifetime** — see **Borrow**, **Counted objects**, **Destruction**, **Invalidation**.
- **Lines** — source continuation, A.1; counting across reads, 14.3; splitting across messages, 15.3; CRLF conversion in C, 16.3.
- **Linked lists** — choice of links, 8.5, 11.4; operations, D.7; quadratic traversal, 17.2.
- **Linker** — missing definition, E.2, E.5.
- **Literals** — spelling and escapes, A.2; default types, B.1; context, B.4.
- **Loops** — test in the middle, 4.5; forms and scope, A.9; growing an array during a walk, C.4. See also **`for`**.
- **Lower bound** — see **Binary search**.
- **LYC** — compiler diagnostics, E.5. Selected examples:
  - `LYC006` — native build, E.2; `LYC301` — name not visible, 12.4; `LYC303` — missing inherited operation, 13.3.
  - `LYC305` — missing entry point, E.1. `LYC307` — initialization, 4.4; use after transfer, C.2. `LYC308` — writing a link, 8.1, 13.8; read-only receiver, 13.4.
  - `LYC326` — storage invalidated locally, 5.6; through an object, 9.3; across a pause, 15.5; during call preparation, 16.4.
  - `LYC330` — possible destruction, 9.1; hidden use in a walk, 9.4. `LYC343` — possible suspension, 15.6.
- **LYR** — runtime diagnostics: `LYR010` assertion, E.3; `LYR016` preservation, 9.2; `LYR018` deadlock, 15.4.
- **`lyric_native.h`** — 16.2, E.2, E.4.

## M

- **`main`** — first build, 1.1; handling failure, 7.5; returning with live fibers, 15.1; selection rules, E.1.
- **Many-to-many** — registration as a separate object, 8.3; choosing roles, 8.5.
- **Map** — see **Hash map**.
- **Marks, temporary** — who owes cleanup, 7.3; scheduling audit, 10.5; graph edits, 11.6; protecting a pass from suspension, 15.6.
- **`match`** — bindings and coverage, 6.5; guards, 6.6; payload copies, 6.7; syntax, A.9.
- **`matchtype`** — selecting code without evaluating the subject, 13.6, A.9.
- **Memory use** — marks versus a separate table, 10.5; paths versus times, 11.5; peak resident set, 17.3, 17.4.
- **Methods** — receiver and separate body, A.5; access, A.3; `const self`, 13.4.
- **Modules** — directory versus package, 12.1; selecting implementations, 12.2; finding names, 12.4; compiler input, E.1.
- **Move** — taking a buffer, 5.7; return or global assignment, C.2; queuing an array, 15.3; moving rows into holes, F.3.
- **Move versus replacement** — 5.4, C.2.

## N

- **Named arguments** — order, 4.1; omitted inputs, 4.3; fields versus constructor parameters, 6.2, 8.1.
- **NaN** — comparisons, 3.7; conversion, B.6; display, B.7.
- **Native code** — see **C, calling convention**, **Linker**.
- **New** — unvisited, 11.1.
- **Newlines** — statement boundaries, A.1; raw text, A.2; final partial line, F.7.
- **`nosuspend`** — functions and blocks, 15.6; queued job versus preparation, C.6.
- **`null`** — nullable handles, 6.8; proving a link present, 8.3, 11.4; limits of `!`, C.5.
- **`Numeric`** — required operations, D.8.

## O

- **Objects** — see **Classes**, **Handles**, **Relationships**.
- **`OneToOne`** — both ends must be free, 8.4, D.7.
- **Operators** — precedence, B.3; width, B.4; limits, B.5.
- **Optimization** — algorithm first, 17.2; avoiding copies, 17.5; safety and flags, 17.6, E.3.
- **Optional values** — enum for an unset integer, 6.5; nullable class handle, 6.8.
- **Overflow** — constant versus dynamic checks, 3.3; wrapping, B.5; floating point, B.6; avoiding an extra bit, F.2.
- **Ownership** — storage, C.1, C.2; both parents required, 8.3; any holder sufficient, 9.6; endpoint rules, C.5; messages, C.6.
- **`owns`** — unlinking versus destruction, 8.2; multiple owners, 8.3; child restrictions, C.5.

## P

- **Packages** — spanning modules, 12.1; visibility, 12.5; aliases, A.3.
- **Parameters** — see **Arguments**, **`const`**, **`var`**.
- **Parser** — calculator, 2.3, 2.4, 2.5; inspecting Lyric syntax, E.4.
- **Pattern matching** — see **`match`**, **`matchtype`**.
- **Performance** — see **Benchmarking**, **Layout**, **Optimization**.
- **Pins** — input order versus load list, 11.2; rewiring, 11.4, 12.2; wide gates, 17.1.
- **Pipeline** — ownership at each stage, 15.3; early shutdown, 15.4; failure in order, F.7.
- **Pointers** — object handles, 8.1, 9.3; C address versus saved offset, 16.5. See also **Borrow**.
- **Precedence** — calculator grammar, 2.4; Lyric operators, 3.5, B.3.
- **`preserve`** — same object versus current first object, 9.2; scope and failure, C.5; restoration, C.7.
- **`print`, `println`** — display, B.7; output with error reporting instead, D.2.

## Q

- **Queues** — pending deletions, F.4; runnable fibers, 15.1; waiting senders, 15.2.

## R

- **RAII** — scope cleanup and its limits, C.7; explicit close, 7.4, 9.7.
- **`read`** — new prefix versus buffer length, 14.1, D.2.
- **`receive`** — see **`Channel`**.
- **Records** — see **Structs**.
- **Recursion** — digit order, 4.7; graph depth, 11.6; reentry with marks set, 15.6.
- **`ref`** — array slot during iteration, 5.5; foreign buffer, 16.3; ordinary calls need no marker, C.3.
- **Reference counting** — see **Counted objects**.
- **`refs`** — ordinary shortlist, 8.4; why a counted child differs, 8.5, C.5.
- **Registrations** — two owners, 1.5, 8.3; destructive traversal, 9.4; selective cancellation, F.4.
- **Relationships** — roles and maintained links, 8.1; choosing a shape, 8.5; binding a family, 13.5, A.6; writing a family, 13.8; endpoint lifetime, C.5; library operations, D.7.
- **Remainder** — sign and signed minimum, B.5.
- **Removal** — detaching versus destroying, 8.2; a pick on a shortlist, 8.4; dictionary key versus indexed child, D.6, D.7.
- **Rendezvous** — zero-capacity channel, 15.2, D.9.
- **`replace`** — buffer transfer, 5.7; when the old value is read, C.2; failed send, 15.4; compaction, F.3.
- **`reserve`, `resize`** — capacity and initialization, 5.2, B.2; invalidation, C.4; operations, D.4.
- **`Result`** — `Ok` and `Err`, 7.1; propagation, 7.2; same payload type on both sides, 7.6; library contract, D.1.
- **`return`** — inside a generator or its consumer, 4.6; implicit success, 7.2; ownership of the result, C.2; cleanup order, C.7.
- **Rounding** — arithmetic and conversions, B.6; decimal output, B.7.

## S

- **Scanner** — token positions, 2.2, 2.3; spans, 6.1.
- **Scope** — loop locals, 4.5; shadowing, A.2; blocks, A.8; cleanup, C.7.
- **`self`** — method declaration, A.5; constructor, 8.1; read-only receiver, 13.4; counted receiver, C.3.
- **`send`** — acceptance, 15.2; failure still consumes the payload, 15.4, C.6.
- **Shifts** — counts, sign and discarded bits, B.5.
- **Short circuit** — Boolean evaluation, 3.5, B.3.
- **Short reads** — 14.1.
- **Snapshots** — scalar versus array, 1.3; argument order, C.3; dictionary keys, D.6; cache maintenance, 17.5.
- **`spawn`** — argument timing, 15.1; what can travel, 15.3, C.6; inside `nosuspend`, 15.6.
- **Standard library** — `std` results, D.1; `std.io`, D.2, D.3; arrays and display, D.4; symbols, D.5; `std.collections`, D.6; `std.relations`, D.7; constraints, D.8; `std.fibers`, D.9.
- **`Status`, `StatusCode`** — codes versus messages, 7.1; propagation, 7.2; code list, D.1.
- **Strings** — byte arrays, 5.3; raw and escaped literals, A.2; formatting, B.7; equality, D.4; permanent spellings, D.5.
- **Structs** — token span, 6.1; construction, 6.2; borrowing, C.1, C.3; C result, 16.3.
- **Suspension** — saved stack versus borrowed storage, 15.5; prohibiting a pause, 15.6; ownership, C.6.
- **`Sym`, `sym`** — see **Interning**.

## T

- **`TailLinked`** — why a tail helps, 11.4; what it doesn't buy, 17.2; operations, D.7.
- **Templates** — see **Generics**.
- **Threads** — one worker, many fibers, 15.1; why `nosuspend` isn't a lock, 15.6.
- **Tokens** — calculator representation, 2.3, 6.3; Lyric scanner output, E.4.
- **Traits** — see **Interfaces**.
- **Traversal** — generator expansion, 4.6; deleting the current item, 9.4; saved successor, C.4; deleting a subset, F.4; cost of indexing, 17.2.
- **`truncate`** — keeping storage, 5.2, D.4; after moving rows, F.3.
- **Tuples** — one field versus parentheses, A.4; unpacking, A.8; borrowing, C.1.
- **`typeof`** — unevaluated expression, A.4, B.4.

## U

- **Unicode** — names versus string contents, A.2; display width in bytes, B.7.
- **Unions** — selecting by type versus by tag, 6.4; patterns, A.9; no inert default, B.2.
- **`unit`** — type and value, A.4; implicit success, 7.2; spawned function result, 15.1.
- **Unwrap** — see **`null`**.

## V

- **`value class`** — shared identity, 9.6; retention, C.5; last release, C.7.
- **`var`** — local versus parameter, 4.2, A.8; exact writable slot, C.3; alias versus owner, C.1.
- **Variance, gate width** — cost hidden by an average, F.8.
- **Vector** — see **Arrays**, **`ArrayList`**.
- **Visibility** — see **Access control**, **Imports**.

## W

- **Weak pointer** — ordinary handle, 9.1; maintained nonowning link, 8.4; why `refs` can retain, C.5.
- **`where`** — constraint syntax, A.1, A.6.
- **`while`** — forms and scope, 4.5, A.9.
- **Wrapping** — clock arithmetic, 3.1; casts, B.4; operators versus unchecked execution, B.5.
- **`write_all`, `write_once`** — partial progress and retry, 14.2, D.2.

## Y

- **`yield`** — returns control to a loop, 4.6; doesn't give another fiber a turn, 15.1.

## Z

- **Zero** — a digit to print, 4.4; a byte inside a string, 16.1; a saved answer, 7.4; a perfectly good arrival time, 11.5; two signs, B.6.
