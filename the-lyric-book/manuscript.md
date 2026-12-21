# The Lyric Book

Bill Cox with Cadence

## Preface

I didn't start designing Lyric because I wanted another way to spell a loop.

Suppose we move one input pin of a gate from wire A to wire B. Ask the pin which wire it's on. B. Ask B which pins it drives. There's our pin. So far, so good.

Now ask A.

If the pin is still on A's list, we have a bug. We can have this bug in a program that has never leaked a byte, followed a bad pointer or gone off the end of an array. In fact we haven't freed anything. We still need the gate, the pin and both wires.

I want to say *once* what it means to connect a pin to a wire. I want to go from the wire to its pins and from a pin to its wire. I don't want the fellow who writes the timing analyzer to have to know how many lists to fix. Particularly since there's a good chance that fellow will be me.

Lyric is a statically typed programming language. Its compiler generates C, which your C compiler turns into a native program. In Lyric we can declare a relationship, say who owns whom, and have the compiler generate the bookkeeping for both ends. The compiler also checks lifetimes. If a call might have destroyed the pin, it can object to our use of a handle we saved before the call.

It won't tell us we picked the wrong wire.

Deciding what to represent is still our job. That's the part of programming I like best. **Data structures are destiny.** At one point in this book we'll make a program do 8,256 next-link reads to get through a list of 128 items. We'll get it down to 128 without changing the list.

I've been designing Lyric with Cadence, my AI programming partner. When the two of us keep making the same mistake, we have an interesting choice. We can try to get better at spotting it in a review. Or we can change the language so the compiler catches it. Sometimes we can arrange things so there's no longer any code to write in which to make the mistake.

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

If the team owns its players, we have a rather severe rule for a recreational league. Before we get to the two lines of Lyric that express a more sporting arrangement, let's get a program running.

## 1.1 Hello, Lyers!

Get the compiler and its accompanying library from [lyriclang.org](https://lyriclang.org/). Keep them together. We'll use `lyric` for the path to the compiler. Give each program a fresh directory. Occasionally the result we want is a complaint. In that case check what the compiler objected to, and where. A misspelled name won't do for a lifetime error.

Save this as `main.ly`:

```lyric tour-hello main.ly
package greeting

func main() {
    println("Hello, Lyers!")
}
```

Get the compiler distribution from [lyriclang.org](https://lyriclang.org/). Keep `stdlib` beside the `lyric` executable. You'll also need a C compiler; Lyric generates C and calls the native toolchain. On a Mac, the Xcode Command Line Tools supply it.

With the directory containing `lyric` on your search path, run `lyric main.ly -o hello && ./hello` in the directory containing `main.ly`. The `&&` is worth keeping. Otherwise, on a bad day, you can spend half an hour debugging yesterday's executable.

```output tour-hello
Hello, Lyers!
```

The package names a home for declarations. Execution starts in `main`. `println` supplies the newline. For each program below, replace the contents of `main.ly` and use the same command.

## 1.2 The lead

The scorekeeper has a wonderfully economical notation. A goal for the home team is `1`, a goal for the visitors is `-1`. How big a lead did the home team squander?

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

The running lead ends at minus one. Starting `best` at zero counts the opening tie, so we get a sensible answer even if the visitors score every goal. We needn't put the whole history of the lead in a second array.

`[i32]` is a growable array of signed 32-bit integers. `const` on the parameter gives the function read-only access to the caller's array, without copying it. The arrow introduces the result type.

The compiler infers the local types. `var` allows reassignment; `let` fixes a binding. A newline usually ends a statement.

Conditions must be Boolean; the parentheses are optional, the braces aren't. The `f` on the string lets us put an expression between braces and print its value.

Now the scorekeeper discovers that a goal went to the wrong team.

## 1.3 Correcting a row

We have one row per game. Before changing the first goal, save it three ways. Which of the three will make a good audit record?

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

`goal` saves an integer. `row` **borrows** the existing array at `games[0]`—we can write through that name, and that's how we corrected the score. `record` owns an independent copy of the row.

If we need the old goal, saving one integer is enough. If we need to reconstruct the entire original game after many corrections, copying the row may be worth the cost. It copies every goal in that game, none in the others.

There is a tempting fourth interpretation of `row`: every time we use it, evaluate `games[0]` again. Here's how to tell.

## 1.4 A borrow isn't a recipe

```lyric tour-stale main.ly
package game

func main() {
    var games = [[-1, 1, 1]]
    let row = games[0]
    games.push([1, -1])
    println(row)
}
```

The compiler refuses this program. Here's the diagnostic number and position, omitting the path and explanatory text:

```reject tour-stale
LYC326 at main.ly:7:5
```

Line 7 is the `println`. The trouble is one line back. Game zero still exists, but appending another game may move the outer array's elements, even if not a single goal moves in memory. The borrow selected a particular slot. It can't follow the move.

If we want the current score, we can afford to subscript the array twice:

```lyric tour-again main.ly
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
```

```output tour-again
[-1, 1, 1]
[1, 1, 1]
```

`row` is still in scope at the end of `main`, but its last use precedes the `push`. We didn't need a shorter scope or a copy. We needed a fresh look. An index works here because appending a game leaves the others in order. Sorting the games would be another matter.

## 1.5 Who owns a player?

Read the two relationship declarations first. Then look for the message printed by the finalizer. An empty list would tell us the registration was gone from the list. It wouldn't tell us the registration was dead.

A player can play for several teams. A team can have several players. What we lose when the team folds is the player's **registration** with that team. That gives us a third class, and a use for it right away: a player can wear number 12 on one team and 4 on another.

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

A function named for its class constructs an object. `self` is that object. The team needs no initialization of our own; the player gets a private copy of the name. A string in Lyric is an array of bytes, `[u8]`.

Read the first `relation` from left to right. `relations` abbreviates `std.relations`. The list lives on a `Team` under the name `roster`; on a `Registration` the link back is called `team`. The second declaration gives the player a list called `entries` and the registration a second way home. The constructor puts **the same object** in both lists. The assertions check that it's there. `first` can be `null`, meaning the list is empty.

Now read the last word on each line. Both say `owns`. How many owners must we lose to destroy the registration? **One.** Destroy either parent while the registration is attached and the registration goes too. Unhook it first and you've changed the bargain (§8.2). Neither the surviving player nor the local handle `entry` keeps it alive.

`finish` is a finalizer: it runs just before teardown and announces the registration's destruction. We could omit it and the registration would still be destroyed and removed from Sam's list. Conversely, if we had only printed the last `true`, we'd know the list was empty, but not whether the registration had been destroyed or merely unlinked.

Notice the code we didn't write in `Team`: no search for Sam, no special treatment of players who still play elsewhere. And we didn't put a list of old scores on the team. The league may well insist on keeping the evidence.

## 1.6 Whose turn is it?

The scorekeeper hands a result to an announcer, then corrects it. Which score gets announced? And which voice do we hear first?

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

`spawn` prepares the argument now and queues the call for later. The announcer got the integer 2. The desk still has the floor.

These are *fibers*: separate threads of control taking turns on one operating system thread. `cooperate()` puts the current fiber at the back of the runnable queue and runs the one at the front. At the desk's first pause the announcer goes on air. At the announcer's pause the desk closes. Returning from `main` ends its fiber; the worker still has an announcer to take off the air.

If the desk must retract a story before broadcast, it needs a better protocol. No amount of fiddling with the placement of `cooperate()` will change the integer we already sent. We'll build a pipeline with channels in Chapter 15.

## Exercises

**1.1** Two goals in succession were credited to the wrong side. Given their positions, correct the game in place. What is the least information you need to undo the correction? State what you assume about intervening edits.

**1.2** Give Sam a second team and shirt number 4. Fold the first team. Show that Sam is still on the second roster, wearing the right shirt, without using either saved registration handle. For a link you know is present, `player.entries.first!.number` reads the shirt number; the `!` fails at run time if the link is null. Now retire Sam. What should the second team see?

**1.3** Queue two announcements, one before the correction and one after it. Remove the desk's call to `cooperate()` but leave the announcer's in place. Predict all six lines before running the program. Which part of the answer depends on the queue being first-in, first-out?


# 2. A Small Calculator

The estimate says `12 + 3 * 4`. The invoice says 60. Somewhere in the accounting department there's an adding machine with a multiplication key.

Start with the adding machine. Then give multiplication its proper standing, put parentheses on the keyboard and add a row of memory keys. The interesting part turns out to be what the machine does **after** it has an answer.

## 2.1 The adding machine

Our first machine accepts a sum of unsigned decimal numbers separated by plus signs. Spaces are optional. Supply the tape as a string in `main.ly`, and run `lyric main.ly -o add && ./add`. Keep the numbers and their sum small enough to fit in a signed 64-bit integer.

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

`scan` takes two arguments and changes just one. The `var` in its declaration makes `i` the caller's writable slot — no decoration needed at the call site. If the scanner advanced only a local copy, the adding machine would see 12 twice. The suffixes on `0u64` and `0i64` make the index unsigned and the sum signed, both 64 bits wide.

Single quotes in `'0'` give a byte, not a one-element array. The digits run consecutively from `'0'` to `'9'`, so subtracting `'0'` gives a value from 0 through 9. We test the bound first: `&&` skips its right operand when the left is false. A number can end right at the end of the line; no spare byte needed.

An `enum` gives a choice of shapes. A `Token` is a number carrying an integer, a mark carrying the byte we saw, or an end carrying nothing. `match` tries the arms in order. In `Number(n) if need_number`, the pattern supplies a local name for the integer and the guard decides whether we can use it here. A second number in succession falls through to `_`, which accepts anything left over. So does a multiplication sign. At least the machine won't send out that invoice.

## 2.2 There is no byte 8

Number the bytes from zero. In `12  0034`, byte 7 is the last `4`. The machine has pointed just past it. That's a reasonable place to report trouble in `12 +`, but in the second line the problem starts at byte 4.

Can we back up by the number of digits in the offending number? We have 34. We'd back up two bytes. The scanner has quietly thrown away two zeroes.

The scanner knows the right position for a remarkably short time: **after skipping spaces and before reading the first digit**. Save it then. Every kind of token needs the position, so put it alongside the choice of shapes, not inside each alternative.

## 2.3 A tape we can read twice

Put the next three files together in a new directory. Run `lyric . -o calc && ./calc` there. The dot asks for the directory's Lyric files. For a directory build, use `package main`; unlike the single-file build, the compiler looks for the entry point in that package. Don't include the adding machine; it has a `main` of its own.

Files for calc-desk: scan.ly, reader.ly, main.ly

One-letter variables, `a` through `z`. A letter at the front of a line might begin `a * 4` or be the destination in `a = 4`. Looking one token ahead will help. For short lines, keep the whole tape.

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

A `struct` gives both fields at once. `Token(start, Kind.Number(n))` supplies them in declaration order. Each space gets a turn around the loop but no token. Every other non-digit byte outside `a` through `z` becomes a mark, whether or not we know what to do with it. Silently skipping `$` would give `2$` a perfectly good value.

The machine has a ten-digit display with a rather cheap leading digit. More precisely, it accepts values from −2,147,483,647 through 2,147,483,647. The work happens in `i64`. Even one more decimal digit on the largest legal number is safe. Once we go over, we stop doing arithmetic but keep eating digits. A thousand nines make **one** bad token, and the error points to the first nine.

For `12  0034` the tape now holds a 12 at byte 0, a 34 at byte 4 and an end at byte 8. We can throw the original spelling away and still point to it in the caller's line.

## 2.4 Who gets the asterisk?

Suppose we've read `12 + 3` and the next mark is `*`. Add now and you get the accounting department's answer. Instead, let the addition routine ask for a **product** on each side of a plus. The routine that reads the 3 sees the asterisk and takes the 4 as well. By the time addition gets its second operand, it's 12.

Three readers. Each starts at the first token it wants and leaves the first token it doesn't want for its caller.

* `atom` reads a number, a variable or an expression in parentheses.
* `product` reads an atom and as many `*` or `/` continuations as it can.
* `expression` does the same for products joined by `+` or `-`.

A minus sign here needs a left operand. Write `0-3` for negative three. Division truncates toward zero.

Follow `12 + 3 * 4`. The first `product` gets 12 from `atom` and stops at the plus. It leaves the plus for `expression`, which eats it and asks for another product. This time `product` sees the star after the 3 and keeps going. By the time `expression` gets its second number it's 12. It never saw the star.

The readers return `Result<i64>`. Think of it as another enum: `Ok` carries the answer, `Err` carries a `Status`. The `?` on `self.atom(memory)?` unwraps the answer or returns the failure immediately from the enclosing function. We'll use that early return to protect the memory keys.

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

`Reader` owns the tape. Its methods borrow the same record as `self`, so advancing `self.pos` in a deeply nested call advances it for everybody. `take` is a bargain: if it says no, it hasn't moved. No reader steps over `End`. Even a line ending with an open parenthesis has a token there to examine.

Don't use `pos` to point into the original line. In `12  0034` the second number is at token 1 and byte 4. Put a space in front of the line. Only one of those numbers changes.

Two different sorts of position here. `pos` counts tokens. `at` counts bytes. A local `let at` saves the operator's byte position **before** we read the right operand. In `12 / (3-3)` we want the complaint on the slash, not somewhere after the closing parenthesis.

The loops give equal-ranking operators their turn from left to right. `20 / 5 / 2` divides 4 by 2. Calling `product` instead of `atom` to get the divisor would divide 20 by the integer quotient of 5 and 2, giving 10. Recursion enters only at an open parenthesis. Then `atom` calls `expression` and gets control back with the closing parenthesis still on the tape. Long sums cost iterations; deeply nested parentheses cost stack space. Use this machine for desk arithmetic, not as a service accepting arbitrary nesting from strangers.

Why is it safe to test the product **after** multiplying? Both factors have already passed the display limit. Their product has magnitude less than 2 raised to the 62nd power. A signed 64-bit temporary will do. The same argument won't save us if we change `LIMIT` to the largest `i64`. Nor can a wide temporary cure division by zero; we ask about that before dividing.

## 2.5 An answer, but not yet a sale

`expression` can't demand the end of the line. Sometimes it owes its caller a right parenthesis. `answer` can and does demand the end. Try to catch it out by following a perfectly good assignment with a dollar sign.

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

`resize(26)` gives 26 initialized integers, all zero. `a` names slot zero, `z` slot 25. No search. Each line gets a fresh reader, but the memory belongs to `main` and outlives every reader. `Reader(scan(line))` puts the new tape straight into the record and uses the field default of zero for `pos`.

Only `calculate` can write memory. It tries a leading name, backs up one token if there's no equals sign, and otherwise reads the entire right side with the old memory intact. If `answer` fails, `?` returns before the store. That's why `a + z` is 61. A machine that printed exactly the same two complaints but deposited the 2 before noticing the dollar sign would give 50.

We haven't taught `?` to undo anything. We've arranged that there's nothing to undo.

## Exercises

**2.1** Let a minus sign introduce an atom. Make `2--3`, `-(2+3)*4` and `8/-3` work. Decide what `---2` means. How does your decision affect the claim about stack space in §2.4?

**2.2** A customer objects that forgetting to set `b` is indistinguishable from setting it to zero. Change the representation of a memory cell. Make `b = b + 1` fail on a new machine, `b = 0` succeed and a subsequent `b = b + 1` give 1. Point to the unset name, not the equals sign.

**2.3** Add simultaneous assignment, so `a,b = b,a` exchanges two values. What should `a,a = 1,2` do? Decide before coding. Show that an error at the very end of the second expression changes neither variable. How much of memory did you have to save?


# 3. Types, Values and Expressions

A clock ticks once a second. It has an eight-bit hand. Jobs start and finish on ticks. At the start of a job the hand reads 250. At the end it reads 4. How long did the job take?

Ten seconds, says the programmer. Four minutes and twenty-six seconds, says the customer. Both have excellent evidence.

## 3.1 One turn of the clock

We can settle the argument cheaply if we know that no job takes as long as 256 seconds.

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

The subtraction wraps. The addition doesn't. `!-` computes the difference modulo the number of values in the operand type, here 256. Add one turn to −246 and we get 10. Add another and we get 266. All three move the hand to the same place. Of all these answers, exactly one is in the interval from 0 through 255. The time limit buys us that last sentence. Even a perfectly accurate clock needs it: a whole turn looks just like standing still.

For the report we'd like to lay the dial out straight, starting at the original reading. The greatest possible end point is 255 + 255. Converting `start` to `u16` gives the addition room. Converting `ticks` instead would do just as well. Converting the sum would be too late.

Each program in this chapter stands alone. Save one at a time as `main.ly` and run `lyric main.ly -o demo && ./demo`. A diagnostic in place of output means the program is meant to be refused.

## 3.2 Where the width comes from

Here's a rather generous destination for a rather small sum.

```lyric clock-late main.ly
package clockwork

func main() {
    let total: u16 = 255u8 + 1
    println(total)
}
```

```reject clock-late
LYC311 at main.ly:4:28
```

The compiler complains at the plus sign. `255u8` fixes the left operand's type; the bare `1` takes its cue from its neighbor. Adding two bytes gives a byte. There isn't one with the value 256.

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

With neither operand committed, the annotation on `total` chooses `u16` for the literals. With `hand` already a byte, the annotation on `next` receives a perfectly good zero, widened to sixteen bits. No carry ever gets there. The last two lines put the width decision where we want it: widen before adding, or take just the low byte of the full answer.

### Integer types and literals

There are four widths: 8, 16, 32 and 64 bits. Prefix the width with `u` for unsigned or `i` for signed. An unsigned N-bit integer runs from zero through 2^N − 1. A signed integer uses two's complement: `i8` runs from −128 through 127, `i16` from −32,768 through 32,767, and so on. There's one more negative value than positive. The calculator's symmetric display range deliberately left out the most negative `i32`.

Decimal digits, with single underscores between digits if helpful: `86_400`, `86_400u32`. The suffix touches the last digit. The minus in `-128i8` is an operator; the compiler allows that spelling even though positive `128i8` would be out of range. A byte literal such as `'0'` is already a `u8`, with value 48. `"0"` is an array containing that byte.

Without other guidance an integer literal takes `i32`. A declaration, parameter or return type can supply context for uncommitted literals. Don't confuse a literal with a variable whose value you happen to know. `let n = 7` commits `n` to `i32`; passing `n` where a byte is wanted requires a conversion, although passing `7` does not.

### Two different integer types

An implicit integer conversion must work for every value of the source type. `u8` fits in `i16`. `i8` doesn't fit in `u16` — there's no place for −1.

Arithmetic uses the wider range if one operand type contains the other. The compiler won't go shopping for a third type.

```lyric clock-mixed main.ly
package clockwork

func main() {
    let total: i64 = 3u32 + 1i32
    println(total)
}
```

```reject clock-mixed
LYC312 at main.ly:4:27
```

Neither operand type contains the other. The destination would, but we must enlist it in the arithmetic. A comparison, on the other hand, has no sum to accommodate.

```lyric clock-offset main.ly
package clockwork

func adjust(ticks: u32, correction: i32) {
    println(correction < ticks)
    println(ticks + (correction as i64))
}

func main() {
    adjust(0, -1)
    adjust(4_294_967_295, 1)
}
```

```output clock-offset
true
-1
true
4294967296
```

All six integer comparisons compare mathematical values, even across `i64` and `u64`. A negative number is less than unsigned zero. No cast is necessary; a cast to unsigned here could do considerable damage.

## 3.3 Constants, checks and deliberate overflow

The compiler worked out that `255u8 + 1` was too large. Surely it can work out how many seconds there are in an hour.

```lyric clock-constant main.ly
package clockwork

const TICKS: u16 = 60 * 60
func main() { println(TICKS) }
```

```reject clock-constant
LYC306 at main.ly:3:20
```

The compiler can check arithmetic without offering an evaluator for `const` declarations. A named constant supplies static data. Use `const TICKS: u16 = 3_600` or, if the derivation matters, write `let ticks: u16 = 60 * 60` inside the function.

A `let` fixes a binding when execution reaches it; its initializer may call a function. A `const` initializer admits literals, including directly negated numbers, other constants and aggregates of constant data. It won't run a function or fill in missing struct fields. On a parameter, `const` means read-only access, not a demand that the caller know the value at compile time.

Ordinary integer addition, subtraction, multiplication and negation are checked in a normal build. That includes unsigned subtraction. A known overflow like the one in §3.2 is a compile-time error. An overflow at run time stops the program — the operation doesn't return a `Result` for us to inspect. To reject a backwards reading and go on, compare the readings **before** subtracting. The calculator could afford to check its product afterward only because the multiplication itself was wide enough.

`!+`, `!-` and `!*` do arithmetic modulo 2^N, where N is the operand width. Prefix `!-` negates the same way. The assignment forms are `!+=`, `!-=` and `!*=`. On integers, `as` preserves the value and checks that it fits; `!as` takes the residue at the destination width, interpreted with the destination's signedness.

```lyric clock-bits main.ly
package clockwork

func main() {
    var hand = 255u8
    hand !+= 1
    println(hand)
    let least = -128i8
    println(!-least)
    let back = -1i8
    println(back !as u16)
    println((back !as u8) as u16)
}
```

```output clock-bits
0
-128
65535
255
```

The opposite of the least signed byte would be 128. Wrapping brings us right back to −128. More subtly, widening −1 by modular conversion gives −1 modulo 65,536. To widen the **byte pattern** instead, first take −1 modulo 256. The intermediate conversion changes the answer.

Turning checks off with `--unsafe` is no substitute for the exclamation mark. Ordinary overflow then needn't wrap at all.

## 3.4 Shifts, masks and division

The next clock sends two bytes. Bit 7 of the first byte says the reading is valid. The other seven bits are the high end of a fifteen-bit counter. The second byte holds the low end. Number bits from zero at the right.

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

`&` keeps the bits set in both operands. `|` keeps those set in either. `^` keeps those set in exactly one. They choose a common width like addition.

A shift takes its width from the left operand alone. Even `top << 8u64` would try to shift a byte by eight places. The count must be nonnegative and strictly less than the width. That's why the cast precedes the shift. The `08b` format shows eight binary digits; the source literals are decimal.

Left shift fills with zeroes and throws away the bits that fall off the top. Losing a one is legal. Right shift fills with zeroes for unsigned values and copies the sign bit for signed values. Beware of improving division by replacing it with a shift.

```lyric clock-round main.ly
package clockwork

func main() {
    let error = -7
    println(error / 2)
    println(error % 2)
    println(error >> 1)
    println(129u8 << 1)
}
```

```output clock-round
-3
-1
-4
2
```

Integer division truncates toward zero. The remainder, if nonzero, has the dividend's sign: twice −3 plus −1 puts us back at −7. The shift rounded down. Division and remainder both require a nonzero divisor. For the least signed value divided by −1, the quotient overflows, but the remainder alone is legitimate — it's zero.

## 3.5 Grouping and evaluation order

In Lyric, `high & VALID == 0` asks whether the masked bits are clear. In C it asks for `high & (VALID == 0)`. With a nonzero mask the C expression is always zero, even when `high` is zero. I'd write `(high & VALID) == 0` in either language. Appendix B.3 has the table.

Binary arithmetic of equal rank groups from the left. Parentheses change grouping. Use them freely around casts and shifts — your readers may have several other precedence tables in their heads. Assignment is a statement. An `if` with an `else` can supply a value.

Precedence says which values to combine. It doesn't say which to fetch first.

```lyric clock-order main.ly
package clockwork

func sample(n: i32) -> i32 {
    println(f"read {n}")
    return n
}

func main() {
    let total = sample(2) + sample(3) * sample(4)
    println(total)
    let ready = total > 0 || sample(5) > 0
    let late = !ready && sample(6) > 0
    println(if late { "late" } else { "on time" })
}
```

```output clock-order
read 2
read 3
read 4
14
on time
```

Operands evaluate left to right. We fetch the 2 first, although we use it last. `||` skips the right operand when the left is true; `&&` skips it when the left is false. There are no readings of 5 or 6. Both operators take Boolean operands, as does logical negation `!`. Neither a clock reading nor a bit mask is a `bool`. Test explicitly for zero, or for whatever value actually answers the question.

This is why the scanner could use `i < len(line) && digit(line[i])` even on an empty line. Reversing the operands preserves the truth table and ruins the program.

## 3.6 The clock that lost a second

We've bought a better clock. It counts seconds in a `u64`. A plotting routine wants the interval in minutes as an `f32`.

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

All six readings are within the range of `f32`. The difficulty is the distance between neighbors. IEEE binary32 has 24 significant binary digits, including the leading one in a normal number. At 2^24, or 16,777,216, the spacing between representable values becomes two. The odd reading rounds to its lower neighbor. The second job vanishes and the third gets paid double.

`f64` (IEEE binary64) has 53 significant bits. Using `f64` postpones the problem. Subtracting the ordered integer readings first makes the accuracy depend on the duration of the job, not the age of the clock. We still need floating division: `seconds / 60` would discard the fraction before we ever plotted it.

An unsuffixed floating literal such as `60.0` defaults to `f64`. `60.0f32` selects the smaller type. A finite `f32` widens exactly to `f64`; mixing the two selects `f64`. Widening a rounded reading won't bring the missing second back. Narrowing with `as f32` rounds and may turn a large finite value into infinity.

Crossing between integers and floats requires `as` in either direction, even for comparison. An integer converted to float may round, as we've seen. In the other direction `as` truncates toward zero, then checks that the integer fits. Neither infinity nor a NaN converts to an integer. There is no floating `!as`.

The six decimal places above are for the customer. Default float display gives enough digits to recover the stored value at its original precision. Neither format records the arithmetic that produced it. Don't count on identical last bits across targets; a multiply followed by an add may be fused, with one rounding instead of two.

## 3.7 A broken alarm

An alarm should sound unless a measured fraction is between zero and one, inclusive. One programmer writes two tests for bad readings. A colleague writes two tests for good ones. They disagree.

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

Floating division doesn't stop at a zero divisor. Positive and negative zero compare equal, but their reciprocals have opposite signs. Floating overflow also gives a signed infinity. At the small end there are subnormal numbers with diminishing precision before rounding to zero.

Zero divided by zero gives a NaN — *not a number*. Every ordered comparison with a NaN is false. Even equality with itself is false; inequality is true. Negating `x >= 0.0` is not the same as asking `x < 0.0`.

Sound the alarm on `!inside`. That's exactly what the customer asked for. The first programmer built an instrument that can fail to raise the alarm when the instrument itself fails.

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

The first two lines tell us **when** the arguments were evaluated. The third tells us **where** they went. If Lyric rearranged the expressions before evaluating them, we'd see 1, 2, 12. If it ignored the names, we'd see 2, 1, 21. Addition alone would have made a poor test.

A call evaluates its receiver, if any, then its written arguments once each, left to right. Positional arguments fill successive parameters. Once you name an argument, name all the rest. `pair(1, units: 2)` works; `pair(1, tens: 2)` supplies the tens digit twice. A label names a parameter; the expression after the colon uses names in the caller. In `pair(units: tens, tens: units)` the two occurrences of `tens` could quite reasonably mean different things.

A parameter name is part of the service you offer callers. Changing it can break a program without changing a single type.

Each listing here is a separate `main.ly`. Compile and run with `lyric main.ly -o demo && ./demo`. For a listing followed by a diagnostic, stop at the compiler.

## 4.2 Values and slots

Suppose the two digits are packed into an integer. Taking a digit should leave the number ready for the next call. A `var` parameter does that.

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

The first `number` saves 12. The second designates the place where 12 is stored. `take` writes 1 there. The third saves 1. The three arguments look remarkably alike for the work they do.

Which call can change the caller's number? Look for `var` in the parameter list of `take` or `show`, not in the call. The arrow in `take` promises a `u32` result. The body must produce that result on every normal return. Omit the arrow and type, as in `report`, and the result is `unit`—not a type deduced from the body. A bare `return` or reaching the closing brace suffices. You can call a function defined farther down the file; there's no forward-declaration ceremony.

Write the types of ordinary parameters. Inside the function the compiler infers `u32` for `digit` from its initializer. `let` binds once; `var` lets us change `number`. `var` in a **parameter list** requires an already initialized, writable slot of exactly the stated type. There's no extra punctuation at the call. `take(12u32)` would give the right digit but leave the quotient in the wastebasket. It's illegal. So is passing a `u16` variable, even though its value would fit.

A plain scalar parameter saves a value. A plain array, tuple or struct parameter borrows writable storage instead. `const` on a parameter restricts writes through that name. It doesn't turn a scalar into a reference or a borrow into a snapshot.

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

In the first call we select the array before dividing, but `show` reads its element after the division. In the second call we pay for an independent array before dividing. Both calls borrow their second argument. What differs is **whose storage** they borrow.

The selected storage must stay put. A later argument may change a digit in place; it can't grow an array out from under an earlier argument that needs a slot in it. Chapter 5 takes up that distinction.

## 4.3 Defaults and inference

A parameter default supplies a value when the caller omits the argument. Here the weight comes first so that an old positional call supplying both numbers can stay as it is.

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

An omission is a hole, not a special value. Zero really means zero. `weighted(7)` would supply the weight and leave the required digit missing. For a new interface we'd put the required digit first.

Lyric supplies missing defaults after the written arguments, afresh, in declaration order. A default may use a constant visible at the declaration, not a caller's local or another parameter. When declaration and implementation live apart, put defaults only on the declaration; the implementation must agree on names, order, types and parameter modes. A `var` parameter can't have a default—whose slot would it be?

```lyric digit-hidden main.ly
package digits

func next() -> i32 { return 7 }
func emit(digit: i32 = next()) { println(digit) }
func main() { emit(2) }
```

```reject digit-hidden
LYC306 at main.ly:4:24
```

Nobody asked for the default. The compiler checks it anyway. Parameter defaults take the static data of §3.3, not calls, even to a function as innocent as `next`. A nullable class handle may also default to `null`. A struct used as a default must supply every field: an omitted field could run an initializer. **Field** initializers may call functions; we'll see that in Chapter 6.

Static data needn't be free. A literal array can supply fresh working storage on each call.

```lyric digit-fresh main.ly
package digits

func stamp(row: [u32] = [0]) {
    row[0] = row[0] + 1
    println(row[0])
}

func main() {
    stamp()
    stamp()
    var saved = [5u32]
    stamp(saved)
    stamp(saved)
    println(saved[0])
}
```

```output digit-fresh
1
1
6
7
7
```

The first two calls don't share a counter. The last two do. A named constant array in place of the literal wouldn't buy a permanent writable counter; its storage is read-only.

One more question of order. A generic function stands for functions with different types. Which one runs when there's nothing in the parentheses?

```lyric digit-pick main.ly
package digits

func pick<T>(digit: T = 0) -> T { return digit }

func main() {
    println(pick(7u8))
    println(pick<u64>())
}
```

```output digit-pick
7
0
```

```lyric digit-unknown main.ly
package digits

func pick<T>(digit: T = 0) -> T { return digit }
func main() { println(pick()) }
```

```reject digit-unknown
LYC303 at main.ly:4:23
```

In the first program the written argument tells us `T` is `u8`; on the next line we say `u64` explicitly. In the second there is no evidence. The compiler needs the type to interpret the default, not the default to guess the type. Chapter 13 develops the rule for less obliging types.

## 4.4 The first digit of zero

Dividing by ten gives us the digits backward. To find the leftmost digit we need only remember the last one we took.

```lyric digit-missing main.ly
package digits

func main() {
    var last: i32
    var n = 0
    while n > 0 {
        last = n % 10
        n /= 10
    }
    println(last)
}
```

```reject digit-missing
LYC307 at main.ly:10:13
```

The compiler wants `last` definitely assigned on every path to the print. `while` promises nothing of the sort. We could initialize `last` to zero. That gives the right digit, but it still leaves zero with no digits if we count them in the same loop.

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

A `do` block runs before the test, even on the last trip, so we can read `last` after the loop. We need the type on its declaration because there's no initializer to infer it from.

An `if` used for its value must provide an `else`. Only the chosen branch runs. Its last expression supplies the value; a newline before the closing brace is harmless, but a semicolon discards it. The branches must agree on a result type, allowing safe conversions. A branch that returns from the function doesn't have to produce a value for the `if`. When all we want is a conditional action, `if` needs no `else`. The test must be a `bool`.

## 4.5 A loop with the test in the middle

The digits arrive on a wire, one byte apiece, units first. They're numeric digits, not the characters `'0'` through `'9'`. A byte of 255 ends a field. To decide whether to process the next byte, we must first read it. We'd like to write the read once, and above all to **do** it once.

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

This reader handles well-formed data. Every field, even an empty one, has a terminator. `more()` guarantees a first byte, not a last separator. On a truncated field `read` would eventually fail a bounds check—a poor diagnostic for a bad transmission. Chapter 7 gives us a way to report the failure to our caller.

`Reader` keeps the bytes and the position together. It's the reader, not the summing loop, that knows how to advance. An instance method declares `self` first; `input.read()` supplies it implicitly. Don't supply it again by name. Plain `self` borrows the struct for writing. `const self: Reader` lets us call `more()` even on a read-only reader. The parentheses distinguish a call from a field selection like `input.pos`. A function declared in a type without `self` is static; call it on the type, not on an instance.

The three conditional loops are variations on one sequence:

* `while test { body }` tests first. The body may never run.
* `do { first } while test` works first. True repeats the work.
* `do { first } while test { body }` works first, tests, then on true runs the body and starts over.

In the last form `first` runs once more than `body` on normal completion. The empty field demonstrates the difference perfectly: we consumed one byte and added nothing. Putting the read at both the top of `do` and the bottom of the body would skip a byte on every successful test.

### Scope and exit

`b` in `field_sum` is new on each attempt. A name declared in the first block lasts through the test and the second block, **not** past the loop. On repetition, locals of the second block go away before those of the first. Even a false test cleans up the first block's locals. A nested block has its own ordinary scope, as does a standalone pair of braces.

Lyric doesn't let an inner declaration hide a visible name, even when you've finished using the old value. The two locals called `b` above are in different functions. Calling `read` doesn't import its locals into `field_sum`.

There's no `break` or `continue`. To skip some work, put it inside an `if`. To end a search, give it a function and return the answer. This advice gets more interesting when two functions share a loop.

## 4.6 Who gets control after `yield`?

Suppose we need several passes over fields: print some digits, sum others, search for a bad one. We can put the separator rule in one place without collecting the field into a second array. Keep `Reader` and replace `field_sum` with a free generator that borrows the reader. This time we also allow end of input to end the field.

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

What happened to 'resumed after 17'? We got the 17. Nobody asked for another digit.

The compiler used here rejects a separate `var pos: u64` parameter on a generator. We don't need one. The plain `Reader` parameter borrows the original struct, so `read` advances `wire.pos` all the way back in `main`.

`-> gen u8` says that `field` supplies bytes to a `for` loop. Its arguments are evaluated once per traversal, not once per byte. At `yield b` the consumer gets the value in a new immutable binding called `digit`. If the body finishes normally, production continues at the very next statement. That's why we hear from the producer again after 2, 1 and 3.

The two `return`s go to different places. The producer's bare `return` at 255 ends production; the consumer continues after the loop, prints `end of field` and returns false. The consumer's `return true` at 17 leaves `bad` itself. No `resumed after 17`, no `end of field`, no inspection of 4.

Where does this leave the cursor? Just past 17, pointing at 4. Move the advance from `read` to just below `yield` and we wouldn't even get past the bad byte—and we'd leave every separator unread. If a byte counts as consumed when we hand it over, record that **before** handing it over. A statement after `yield` is a fine place to prepare the next visit and a terrible place to promise cleanup. Lyric cleans up the scopes we leave; it doesn't finish our algorithm for us.

### What a generator costs

The compiler expands the generator at the consuming loop. Picture the body of `bad`'s loop inserted at the `yield`, with the names and the two destinations for `return` kept straight. One `yield` statement in the generator, though it can execute any number of times, including zero. No suspended iterator object, no call to fetch each next element, no switch to another fiber. Each use can add code.

An ordinary generator supplies a copy of the yielded value. For a byte that's cheap; for an array it can dominate the loop. An array itself supports `for item in data` for copies and `for ref item in data` for access to the actual slots. `for ref` doesn't turn a generator into a source of writable slots. Relationship visits have their own lifetime rules (Chapters 8 and 9). Don't assume a producer that follows a link after `yield` will still find that link if you remove its owner in the loop body.

## 4.7 Recursion and the other end of the number

A generator can't expand itself recursively. An ordinary function can call itself quite usefully. Suppose the customer wants the digits of a number in the usual order, with a dot between adjacent digits. Division still gives us the wrong end first.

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

The call for 1002 waits for 100, which waits for 10, which waits for 1. The call for 1 prints a digit and returns. Each waiting call now has a nonempty prefix on the page. It prints a dot and its own last digit. No flag for the first digit, no special case for zero, no power of ten large enough to overflow.

We did use storage for the digits. It's called the stack. Each unfinished call needs enough state to print its digit when the shorter number is done. The largest `u64` has twenty decimal digits, so at most twenty calls are active at once. We'd make a different bargain for a wire that might be a million digits long. If the first byte must come out last and the wire can be read only once, somebody has to remember it.

## Exercises

**4.1** Write `put` to undo `take` on a `u32`: given a quotient and a single digit, restore the old number in the caller's slot. Make it work for arbitrary inputs, returning false and leaving the slot unchanged on an invalid digit or overflow. Check the boundary without running a wider arithmetic operation. Why is restoring a number easier than restoring the original field on the wire?

**4.2** Change `bad` so that the next call always starts at the next field, even after an error. Report only the first bad byte and its position. Don't inspect the rest of the field for digit validity, don't duplicate the separator test, and don't lose an empty field. Which line in the trace must now appear after `inspect 17`?

**4.3** Print the dotted digits of any `u64` from left to right without recursion, an array or converting the number to text first. Find the highest power of ten needed without ever computing the next higher power. Count the divisions in your solution and in `dotted`. Which comparison, if any, would you expect a stopwatch on the printing program to settle?


# 5. Arrays, Strings and Storage

The number is 12. The customer insists it isn't 12. It's 0012.

Converting the digits on the wire to an integer has lost two perfectly good zeros. We could save the width separately. Then the customer sends a hundred digits.

These are still the little numbers from the wire in Chapter 4. The digit two arrives as 2, not 50, the byte for the character `2`.

## 5.1 Reading backwards

Digits arrive units first, one byte apiece, with 255 between fields. Every field ends in 255, and we want one line per field, even an empty one. Assume good input for now.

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

`[u8]` is a growable array of unsigned bytes. The brackets do two jobs: `[u8]` names a type; `[2u8, 1]` supplies two elements. In `[]` there's no element to suggest a type, so we supply one on the left. Each program here goes in its own `main.ly`. Run `lyric main.ly -o demo && ./demo` except where we expect a compiler diagnostic.

`len(line)` returns the number of initialized elements, a `u64`. Legal subscripts start at zero and stop **before** the length. So the first thing we do with the length is subtract one — and the first thing we do with an empty line is *not* subtract one. Starting at `len(line) - 1` and testing `i >= 0` gets both ends wrong. Safe Lyric checks arithmetic and subscripts; neither check will write the loop for us.

We read the wire once. The only digits we keep are those in the current field. The sample wire happens to be in memory; a reader supplying one byte at a time would do just as well. If we have the entire wire, we can dispense with `line` altogether (Exercise 5.1).

## 5.2 Length and capacity

Where do the digits go after the newline? Their places are available for the next line. The digits themselves are gone.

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

We used integers rather than bytes so we could see the numbers. The 8 and 9 didn't come back when we restored the length. Shrinking releases the removed elements. Growing again initializes new ones, even if no allocation is necessary. This isn't a promise to scrub discarded data from memory.

* `capacity(a)` — how many elements fit in the present storage, as a `u64`. It says nothing about the legality of `a[i]`. Use `len(a)` for that.
* `a.reserve(n)` — room for **at least** `n` elements in all, not `n` more. It neither shortens the array nor supplies any new elements. Don't count on a particular growth factor.
* `a.push(x)` — append one element by value, growing the allocation if necessary. Works even when there's no sensible default element.
* `a.resize(n)` — set the length to `n`. Growth requires a default for the element type: zero for integers, an empty array for arrays. `resize(0)` gives up the allocation even if the length is already zero.
* `a.truncate(n)` — shorten to `n`, not grow. Keeps the capacity, even at zero length.

For a long run of eighty-column cards, reserve 80 once and truncate between cards. For a service that just handled its one ten-megabyte line of the year, consider giving the space back. Giving it to the allocator doesn't mean the operating system sees it immediately.

## 5.3 Bytes and text

`display` calls the integer printer once for every digit. We'd rather write a line. Suppose we know the field length. We can put the first digit straight into its final position, provided we put the right byte there.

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

`'0'` is a byte, 48. `"0"` is an array containing that byte. `0u8` is a different byte altogether. Lyric prints a single byte as a number and a byte array as the bytes themselves. That's why §5.1 can print `line[i]` directly but can't just print `line` to get digits in arrival order.

There is no second type for strings. `text` builds a fresh array and returns it. `label.equals("0012")` compares length and contents. The leading zeros count. Don't write `label == "0012"` — the compiler rejects it.

The source is UTF-8. A subscript still counts bytes.

```lyric tape-encoding main.ly
package tape

func main() {
    let name = "é"
    println(len(name))
    for b in name { println(b) }
    var key = [65u8, 0, 66]
    println(len(key))
    println(key.equals([65u8, 0, 67]))
    println(key[2])
}
```

```output tape-encoding
2
195
169
3
false
66
```

That single letter is U+00E9. One byte won't hold its UTF-8 encoding. Reversing those two bytes doesn't reverse a word; it produces bad UTF-8. The reversal in `text` works because each decimal digit has a one-byte encoding. Arbitrary byte arrays needn't be text at all. A zero byte neither ends the array nor stops comparison — worth remembering when calling C (Chapter 16).

Use interpolation to assemble a short message from several values. For a growing line, append bytes to a buffer; don't repeatedly format the entire prefix to add one digit. Copying prefixes of lengths 1 through a million moves about half a trillion bytes. There's no string `+` in the compiler used here.

## 5.4 A value, a slot and a copy

We'd like to stamp the first column of a card. Keep an unstamped version for the audit.

```lyric tape-stamp main.ly
package tape

const MASTER: [u8] = "0012"

func stamp(card: [u8]) {
    card[0] = '*'
}

func main() {
    let card = copy MASTER
    let first = card[0]
    let view = card
    let audit = copy card
    stamp(view)
    println(first)
    println(card)
    println(view)
    println(audit)
    println(MASTER)
}
```

```output tape-stamp
48
*012
*012
0012
0012
```

The five `let` and `const` names in this program haven't changed their bindings. Two of them now print different contents.

`first` saved a scalar. `view` borrowed the array's storage. `audit` got its own array. A literal like `"0012"` used directly to initialize a local also gives fresh writable storage. The named constant `MASTER` has permanent read-only storage instead. We copied it to get something we could stamp. We could have kept `MASTER` itself as the audit copy if every card started with those same four digits.

Now replace the entire card, not just one column.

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

Read the equals sign twice. In the declaration it gives a place a name. In the assignment it puts a new value in that place. A fixed binding can still let us change the first byte: the byte is a different slot from the one holding the array. For the special case of binding a whole global, see C.2.

`var slot = current` didn't make a second owner. It gave us a writable name for the same place. Assigning through the borrow replaces what that place holds; it doesn't redirect the borrow. `issue` may replace the entire array, even without `var`. So why `var` on `reset`?

```lyric tape-place main.ly
package tape

func reset(var line: [u8]) { line = [] }

func main() {
    reset("12")
}
```

```reject tape-place
LYC327 at main.ly:6:11
```

The literal is writable. It's just not an existing caller slot. `issue` will happily issue a new card to a temporary, as it did in the first call. `reset` insists on somewhere to leave the result. The distinction matters more when the operation reads several thousand bytes from a file and the caller expects to find them in a buffer afterward.

For arrays: use a plain parameter for writable access, `var` to require an existing writable slot of the exact type, and `const` for reading. A `const` parameter accepts all three sources: writable storage, read-only storage and temporaries. It doesn't protect against writes through other names (§4.2). To return an independent array from a borrowed input `a`, write `return copy a`. To return the array you just built, do as `text` did.

## 5.5 Rows, columns and the price of a visit

The customer now wants the cards sorted into batches. A batch is `[[u8]]`, an array of byte arrays. The rows need not have equal lengths. The first row need not have a first column.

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

`batch[0][1]` selects the second byte of the first row. `len(batch)` counts rows; `len(batch[0])` counts bytes. Reserving twelve rows doesn't reserve a single extra byte in any row. Reserving eighty bytes in the first row does nothing for the second.

`copy batch` copies every row. At **each** level the new capacity equals the length, not the old capacity. Our copy has room for three rows and its first row has room for four bytes. The eighty-column reservation belongs to the original. This recursive rule copies arrays; it doesn't clone objects referred to by class handles (Chapter 9).

The first loop is surprisingly expensive for a census. `for card in batch` takes each element **by value** in an immutable binding. The first visit sees a capacity of four, not eighty — we copied a row just to find out how long it was. With a million eighty-byte cards that's eighty million bytes of copying, quite apart from allocating rows. How much survives optimization is a separate question.

`for ref card in batch` selects the actual slots. Use it to change rows in place. Keep the outer array stable throughout either walk. To count bytes without copies or writable access, index a read-only batch:

```lyric tape-census main.ly
package tape

func bytes(const batch: [[u8]]) -> u64 {
    var total = 0u64
    var i = 0u64
    while i < len(batch) {
        total += len(batch[i])
        i += 1
    }
    return total
}

func main() {
    println(bytes(["0012", "", "0"]))
    println(bytes([]))
}
```

```output tape-census
5
0
```

For a rectangular table of numbers, one flat array may be a better bargain. With `width` columns, row `r`, column `c` lives at `r * width + c`. One allocation suffices, and a row-by-row pass hits consecutive elements. But a subscript check on the product plus offset won't tell you that column `width` is out of range on the first row — it may be a perfectly good address on the second. Check the coordinates separately and make sure the product of the dimensions fits. For our cards, padding every line to the longest one would bring back the very problem we started with: how long was the original field?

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

There's plenty of room. The append doesn't remove row zero. Even if the outer array moved, why would the two bytes of `"12"` have to move?

They wouldn't. What `first` borrows is the **row slot**, not just those two bytes. Picture the outer array as a row of descriptors, each recording where to find a line and how long it is. An append can relocate the descriptors without moving any text. `rows` still designates the same local variable. The address of a slot inside its backing array is another matter.

The compiler checks for possible invalidation. It doesn't use our capacity arithmetic to excuse the `push`. A reservation is a performance decision, not permission to keep a borrow. Nor will it turn `first` back into `rows[0]` each time we mention it — that could silently select a different card.

```lyric tape-again main.ly
package tape

func main() {
    var rows = ["12"]
    let pos = 0u64
    let digit = rows[pos][0]
    let old = copy rows[pos]
    rows.push("3")
    let first = rows[pos]
    first[0] = '9'
    println(digit)
    println(old)
    println(first)
    println(rows)
}
```

```output tape-again
49
12
92
["92", "3"]
```

Pick the answer you need. A byte saved by value survived the append. So did an independent copy. For the **current** line we saved a position and acquired the slot after the append. That works because appending preserves the order and extent of the old prefix. After sorting, the same position might designate a different line. After truncation, it might designate nothing at all.

A borrow need only be good through its last use. Two statements can be too close if they're in the wrong order. So can two arguments of one call.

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

The objection is to the first argument. It was selected before `grow`, but `show` won't read it until afterward. Compute the new count first, then select the row. Or, if it's the old contents you want, pass `copy rows[0]` before calling `grow`. A copy isn't a cure for a stale borrow. It has to be made while the original is still good.

## 5.7 Taking the buffer along

One last change. Keep the batch in memory for later processing, but read the wire just once. We could push each finished line by value and truncate the working buffer. That copies every line. We'd rather hand over the whole buffer and start another.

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

The first `push` copies the four bytes. The second gets the old allocation, spare room and all. `replace` selects an initialized writable slot once, prepares its replacement, then takes the value and installs the new one. Instead of destroying the displaced value as assignment would, it returns it. No instant when `line` is uninitialized. No copy of the old bytes. No promise of an atomic operation between threads.

Here is the whole reader. Store the digits as text on arrival and reverse each finished line in place. The right end of the portion still to reverse is an exclusive bound, as in §5.1.

```lyric tape-batch main.ly
package tape

func reverse(line: [u8]) {
    var left = 0u64
    var right = len(line)
    while left < right {
        right -= 1
        let saved = line[left]
        line[left] = line[right]
        line[right] = saved
        left += 1
    }
}

func collect(const wire: [u8]) -> [[u8]] {
    var rows: [[u8]] = []
    var line: [u8] = []
    for b in wire {
        if b == 255 {
            reverse(line)
            rows.push(replace(line, []))
        } else {
            line.push('0' + b)
        }
    }
    return rows
}

func main() {
    println(collect([2u8, 1, 0, 0, 255, 255, 0, 255, 3, 2, 1, 255]))
}
```

```output tape-batch
["0012", "", "0", "123"]
```

With one byte left to reverse we exchange it with itself. With none left we never subtract. At a terminator `replace` leaves an empty line ready for more digits. Its fresh result supplies a whole owned value to `push`. Nothing in the batch borrows the local `line`.

Would you reserve eighty bytes on every new line? We just arranged to keep every allocation. For a million four-digit lines, eighty bytes instead of four costs seventy-six million extra bytes before counting the descriptors. The old plan — copy each line and reuse one large scratch buffer — starts to look quite respectable. An excellent reservation for a buffer you keep may be a poor one for a buffer you give away.

## Exercises

**5.1** Print the lines of §5.1 from a read-only array with no second array, no recursion and no search for a preceding separator. Visit each digit at most twice. What information must you keep when the next field is empty? What changes if the wire is delivered in two buffers and the first must be returned before you get the second?

**5.2** Store a batch as one byte array and an array of offsets. Make both the length and the starting position of any field available without scanning. Represent an empty batch, a batch of one empty field, and two consecutive empty fields at the end of a nonempty batch. Which offsets survive a relocation of the byte array? Which survive inserting a digit at the front of the first field?

**5.3** Remove empty rows from a batch in place, preserving order. Use a read position and a write position. Transfer a row only when the positions differ; leave an empty array behind. Truncate once at the end. How would you distinguish a solution that copies all the rows from one that transfers them, without a clock or a look at the generated code?


# 6. Structs, Enumerations and Pattern Matching

The calculator can point to the first zero in `12  0034   5`. Now underline the offending number. How many bytes?

Two, says the arithmetic unit. Seven, says the next token. They're both wrong.

## 6.1 Where a token ends

We saved the starting position before scanning the digits (§2.3). Save the stopping position too, **before** skipping spaces. The pair of positions is useful enough to have a name.

Three numbers and a few spaces will do. We can find the ends of the numbers without deciding what three numbers in a row might mean to the calculator.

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

Each program in this chapter stands alone. Put it in `main.ly` and run `lyric main.ly -o demo && ./demo` unless a diagnostic follows.

The span includes `at` and excludes `past`. Two equal positions denote an empty span; at end of input both equal the line length. Adjacent spans share a boundary without sharing a byte. For these lines, byte positions double as printing columns. A tab would spoil the correspondence; so would many UTF-8 characters.

`Span` is a struct. Every value has **both** fields. A pair of `u64`s in a tuple would store the same information, but what exactly was `p.1`? The length? The last position? `past` settles the question, and `width` settles the subtraction. A method's first parameter, `self`, receives the value to the left of the dot. `const self` lets us ask a read-only span either question. The span doesn't know which line it belongs to, so we supply the line when we need it.

We saved two integers, not a borrow of the scanner's cursor or a pointer into the input. Moving the line to a new allocation won't bother them. Editing the line may make them lies. Nothing in `struct Span` even guarantees that `past` is at least `at`. Here the forward motion of `i` proves it. Keep track of which facts the type guarantees and which the code that builds it must guarantee.

## 6.2 Constructing a struct

The scanner will occasionally need to try a reading and back up. Save the cursor. There's a small trap in that advice.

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

The byte offset counts from the start of the entire input. Plain `self` borrows writable struct storage, and so does `view` through its fixed binding. It sees the increments and even the replacement. `saved` is the bookmark. This is Chapter 5's array rule applied to a struct of integers.

`Cursor()` requests both field initializers. `Cursor(42, line: 9)` supplies both fields, as does the brace form in the example. In a call, positional arguments come first, in field order; subsequent arguments name their fields. In braces, name each supplied field. A field without an initializer must be supplied explicitly.

What if computing a default does some work? Unlike a parameter default (Chapter 4), a struct field initializer can call a function.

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

Read `8613` in two parts. First the written inputs, once each, in written order: 8, 6. Then the omitted fields' initializers, afresh, in declaration order: 1, 3. The compiler didn't compute 2 and 4 and throw them away. The record prints in field order regardless of the order we supplied the values.

`resize` made a perfectly good record without making a sound. Array growth uses the **inert default** of each field — here, integer zero. It doesn't evaluate field initializers. A struct has an inert default only if all its fields do. If the first line of your file is line 1, a row of zeroed cursors is already off by one. To get a new cursor with its line set to 1, append `Cursor()`.

## 6.3 All the fields, or one of the alternatives?

A token has a span **and** a kind. Its kind is a number **or** a name **or** a punctuation mark **or** an oversized number **or** the end. The conjunction gives us a struct. The alternatives give us an enumeration.

Why call ten nines `Large`? The scanner in §2.3 computes 9,999,999,999 easily in an `i64`. But the calculator's limit is 2,147,483,647, so the scanner discards the value. `Large` carries no number. The span tells us where to find the original digits in the line, whether there are ten of them or a thousand.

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

`Kind.Number(34)` supplies a tag, `Number`, and its payload, an `i64`. `Kind.End` supplies just a tag. In the pattern `Number(n)` the direction reverses: test the tag and, if it matches, bind the payload to `n`. The subject's type supplies `Kind`. When just the tag matters, `is End` gives a Boolean without extracting anything.

Suppose instead we kept a simple tag and three fields for number, slot and mark. Changing the tag from `Number` to `Name` would leave a stale number. We could initialize the slot to zero and it would still be nonsense. With the enumeration we can't even ask for the slot of a `Number`. To change the alternative we supply a new value. We can still supply `Kind.Name(255)`; the scanner must keep slots below 26. The type rules out the wrong *shape*, not every wrong answer.

`Mark(c) if c == '+'` tests the payload too. Use the guard here; this compiler accepts `'+'` in the comparison but rejects it as a literal pattern inside `Mark`. The guarded arm must precede `Mark(c)`, which accepts **every** mark. The latter prints the byte as an integer. In the rare `Large` arm we print one-element byte arrays to get the characters instead. For frequent long messages, assemble the message in a buffer rather than make a call per byte. A span costs two positions per token and requires the original line for a reprint; it doesn't require an allocation per token spelling.

## 6.4 When the type is enough

A calculator that also makes comparisons can hold the integer zero or the logical value false in the same register. We tell them apart by type.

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

`i64 | bool` is an anonymous tagged union. The parameter supplies the expected type; an argument of either member type goes straight in. The typed patterns select and bind the active value. `match` here is an expression: the final expressions of the chosen blocks supply its result, and all possible results must have compatible types. Both of ours are byte arrays.

Why not use a union for `Kind`? `Name` and `Mark` both carry `u8`. In fact, `Name(0)` and a mark for an embedded zero carry **the same byte**. `u8 | u8` is just `u8`. There is no first zero and second zero. Use a named enum when the distinction is what a value *means*.

A named enum can accept an untagged argument if exactly one single-payload alternative fits. Give marks a wider code for a moment.

```lyric ink-unique main.ly
package ink

enum Kind { Name(slot: u8); Mark(ch: u32) }

func show(k: Kind) { println(k) }

func main() { show(0u8) }
```

```output ink-unique
Kind.Name(0)
```

The argument has type `u8`. The compiler doesn't hunt for other possibilities by widening it. Now put the mark back in a byte. Nothing else changes.

```lyric ink-ambiguous main.ly
package ink

enum Kind { Name(slot: u8); Mark(ch: u8) }

func show(k: Kind) { println(k) }

func main() { show(0u8) }
```

```reject ink-ambiguous
LYC304 at main.ly:7:20
```

Write `show(Kind.Name(0))` or `show(Kind.Mark(0))`. I prefer the explicit tag even when the compiler can choose. It saves the reader a search through the alternatives and keeps working when we add another use for a byte.

## 6.5 Bindings, guards and coverage

Exercise 2.2 asks us to distinguish an unset variable from one set to zero. A separate array of flags will do it, provided every assignment updates the right flag. We can dispense with the proviso.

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

`Unset` comes first deliberately. The inert default of a named enum uses the zero tag — here, the first variant. Its payload, if any, must itself have an inert default. Reverse the variants and all 26 variables start out set to zero. The old bug would be back, beautifully typed.

`Set(n)` introduces a name local to the arm, available in the guard and in the body. To compare with a computed value, use a fresh name and a guard. Don't put the name of the desired value where the `n` goes. A bare identifier in a pattern that isn't a variant of the expected enum is a **binding**, not a lookup-and-compare. A literal like `0` really is a test. `_` matches without binding.

A guard runs only after its pattern succeeds. A false guard gives the next arm a chance at the **same subject**. With zero in memory and 7 wanted, `Set(n)` fits, the guard fails and `Set(0)` wins. With zero wanted, both arms could take the value. The first wins.

Even as a statement, a match must be exhaustive.

```lyric ink-gap main.ly
package ink

enum Cell { Unset; Set(value: i64) }

func show(cell: Cell) {
    match cell {
        Unset => { println("unset") }
        Set(n) if n >= 0 => { println(n) }
    }
}

func main() { show(Cell.Set(0)) }
```

```reject ink-gap
LYC304 at main.ly:6:5
```

The only call would work. The function wouldn't. Guarded arms don't establish coverage. Add an unguarded `Set(n)` arm, or write `_ => {}` if all remaining cases should do nothing.

There's a maintenance cost to `_`. Add a third state, `Computing`, to detect a circular formula. The first version of `show` in this section will stop compiling and ask what to print. A catchall could silently swallow the very case we wanted to find.

## 6.6 One guard, two chances?

Take the first set cell of a pair, provided its value is positive. Or take the first **positive** cell of a pair. The two orderings differ.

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

`(Cell, Cell)` is a tuple type; `a.0` and `a.1` are its components. The tuple patterns look inside those components. In an arm, `|` joins alternative patterns. They must supply the same names with the same types, though they can find them in different places.

For `a`, the first alternative binds `n` to −2. **That settles the choice of alternative.** The guard fails, so `try_first` falls through to the catchall. In `try_both` the next arm tries the right cell. For `b` the left pattern itself fails; both functions try the right cell. Zero can stand for "no answer" here because it cannot be a positive result.

## 6.7 What did the pattern bind?

We saved the spelling of a word because the input buffer is about to be reused. Will editing a pattern binding edit the saved spelling? Let a guard spoil the first digit and then decline the word.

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

Two decisions here. Constructing `Word.Text(line)` stores a value, not a borrow of `line`. Then the pattern binds `b` **by value**. That second decision is easy to miss after `let view = here` in §6.2. The guard's writable parameter borrows the binding's own array. The next arm gets the original digits. So does a later use of `word`. The guard's printing, on the other hand, hasn't been undone.

Binding an array can cost a copy for each guard tried. If all we want to know is whether there's text, test `word is Text`. If we need only the position, the span looks better all the time. Copying a value needn't copy everything it can reach: copying a class handle doesn't duplicate the object.

## 6.8 Nullable handles

An unset integer called for an enum. An absent object has a shorter spelling.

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

`Printer()` makes an object; `desk` is a handle to it. `Printer?` accepts a handle or `null`. The first pattern tests for absence. The second binds the whole subject, still of type `Printer?`. The arm order tells *us* it can't be null there. Postfix `!` gives the method call a nonnullable receiver; safe execution checks the assertion. Testing `printer != null` in a simple conditional likewise doesn't change the declared type.

`!` can't bring a destroyed printer back to life. Neither can a second name for the handle. We finish both calls before destroying the object (Chapters 8 and 9).

Don't generalize `Printer?` to `i64?`. For a value that may be absent, give the alternatives names, as we did with `Cell`. And consider what this printer interface can't say. An answer of zero, no printer, and a printer that ran out of paper halfway down the page are three quite different reports. The last one needs a way to report failure.

## Exercises

**6.1** Add spans to the scanner of §2.3. Underline a large number followed by three spaces and another number. Give a missing operand at end of line exactly one caret, even though `End` has width zero. Which function should make this exception? Arrange that the width of `End` is still zero when the parser asks.

**6.2** Give the calculator a spelling test. Two tokens are equal for this test if their original bytes are equal, even if they occur at different positions in different lines. Compare without allocating an array. Distinguish `34` from `0034`, and two oversized numbers that disagree only at the last digit. What if the two spans are empty?

**6.3** Store `Unset`, `Computing` or `Set` in each cell of a spreadsheet. Evaluating a formula may ask for the same cell indirectly. Specify the transitions that detect a cycle. After a failure halfway through a chain, which cells must you reset so a corrected formula can be tried again? Should a second request for a cell already computed during this evaluation count as a cycle?


# 7. Errors Are Values

What does the calculator print for `0 / b`?

If `b` is 3, zero. If `b` is zero, division by zero. If nobody's ever set `b`, we'd like to hear about that **before** we hear about division. A machine that simplifies zero divided by anything to zero will be very fast and wrong twice.

## 7.1 When absence is an error

An unset memory key is a perfectly good thing to find on a tour of the keyboard. It's a poor divisor. Keep `Unset` in the keyboard (§6.5). Let the operation that needs a number decide what to do about it.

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

Each program stands alone. Put it in `main.ly` and run `lyric main.ly -o demo && ./demo` unless a diagnostic follows. Use Chapter 2's display range for the calculator operands — we aren't offering to divide the most negative `i64` by −1.

`Result<T>` is an enum with two alternatives. `Ok(value)` supplies a `T`; `Err(problem)` supplies a `Status`. There is **no number** in an unsuccessful return from `divide`. We don't have to agree on a number never to use, or remember to check a flag before using it.

I wrote out the tag on one success and one failure. Find the other two. In `fetch`, the bare `Status` can go only into `Err`. In `divide`, the bare `i64` can go only into `Ok`. Same rule that let a byte become a `Name` in §6.4. It stops working the instant both tags accept the same type.

`Status`, `StatusCode` and `Result` need no import. Construct success with `Status.ok()` and failure with `Status.error(code, message)` using a code other than `StatusCode.Ok`. Ask `s.is_ok()` for a Boolean, `s.code()` for a recovery category and `s.message()` for a byte array. Success gives code `Ok` and an empty message. An empty message isn't a test for success.

The code is for programs. The message is for people. Change "unset" to "press a memory key first" without touching a single caller. If the calculator must highlight `b`, keep its position in the input as in Chapter 6. Don't make the highlighter read English.

## 7.2 The two exits from `?`

Read `let d = fetch(b)?` as follows. Evaluate `fetch(b)` once. On `Ok`, bind the payload to `d` and continue. On `Err`, return the failure **from `divide`**. The test for zero never runs. An ordinary `return` from `fetch` and an early return from `divide` carry the problem two levels without either function printing it.

The calculator's memory keys are about to get a new operation: divide the accumulator by each of a series of numbers. The accumulator has a ten-digit display as before. The new key must leave it alone if *any* division fails. We can afford one extra integer.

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

`Status` is a convenient return type for a command: on success there's no other news. Falling off the end or writing a bare `return` supplies success. `Result<unit>` also works; its success is `Ok(())`, where `()` is the unit value. A function promising `Result<i64>` can't leave the integer to our imagination.

Two questions about `?`:

* What did the operation return? A successful `Status` yields unit; a successful `Result<T>` yields its `T`.
* What did the **enclosing function** promise? On failure, a function returning `Status` returns the non-OK status. One returning `Result<U>` returns `Err` carrying that same status. `U` needn't be `T`.

On the first row, `legal` returns a bad status for the second divisor. `quotient` puts it in `Err`, `apply` takes it out again, and `key` passes it along unchanged. Nobody copies the text "division by zero" along this route. In the standard library a failure status holds a counted handle to the details. Calling `message()` to get your own copy is another matter.

Why is the first answer 24 rather than 12? **Not** because `?` undoes anything. `n` is an integer snapshot. `apply` hasn't written to `acc` yet. Change the loop to assign each quotient directly to `acc` and the failed row leaves 12; the next row starts with that 12 and stores 2.

The calculator kept its old answer on `a = 2$` for the same reason. Put the store ahead of the last possible failure and no amount of punctuation will get the old answer back.

For an array accumulator, `var n = acc` would borrow the very storage we're trying to protect (Chapter 5). Copy it, or arrange to compute just the changes before applying any of them.

## 7.3 Cleanup before returning

Suppose we want to diagnose a circular formula, as in Exercise 6.3. Mark a cell busy on entry and clear the mark on the way out. What if fetching a dependency fails? Try the calculation again after supplying the missing number. Here's the entire trouble with a single mark.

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

No cycle in this program. Not even a recursive call. `stuck` left a note saying it was still at work.

An early return through `?` does the usual return housekeeping: secures the outgoing value and cleans up local owners, including releasing counted references. But `self` borrows the caller's formula. Clearing a flag in it is *our* housekeeping. The first call to `stuck` returned before doing it.

The call that sets a mark owes us a clean slate. The call it makes may not even know there's a mark.

The repair uses one less punctuation mark. Keep the **whole result**, do the work common to both exits, then return the result. No need to unpack it. If `compute` has twenty failure exits, it can use `?` on every one. Put the mark in the caller that gets control back from all twenty.

The exception: the call that **finds** a busy cell mustn't clear it. That mark belongs to an older call. The call that set it owes us the cleanup.

## 7.4 Recover here or pass it on?

The calculator can save one display digit on disk. When it starts, no saved file means a new desk. A saved zero means somebody took the trouble to save zero. A file with no digit in it is bad news. Three outcomes before we even consider a disk error.

Use an empty scratch directory. This program creates `digit` there and leaves it. Use a fresh directory for another run. The file format is **one raw byte** from 0 through 9, not the printing character for the digit.

The compiler distributed with this book already loads `std.io`. Use the qualified names below; don't add `import "std.io"` as though the package name were a path (Chapter 12).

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

`open_file` treats a missing path as a failure. Only `load` knows that here it's a normal start. We match the code on **open**, not on every operation in the program. For any other open failure we keep the code and add the operation and path to the message. Passing `?` straight through would lose the chance to do either job. In a program that opens many files, saying which one failed can be worth more than a stack trace.

`Result<Memory>` has room for both sorts of choice. `Ok(NewDesk)` and `Ok(Saved(0))` are different successes. An empty file gives `Err`, not `NewDesk`. A successful read into a nonempty buffer can return a count of zero at end of file. The first read demands a byte; the second demands **no** byte. Without that second read, a perfectly good first digit could hide a book's worth of garbage.

`create_file` insists on a new file. Our attempt to save 7 got as far as the `?` on create. Reading back the zero answers a question the code `AlreadyExists` by itself can't settle: did the second attempt damage the first file?

Even after a successful create, two operations can fail. `write_all` returns a `WriteProgress` with **both** a count and a status. Remember the printer in §6.8. If it runs out of paper after 300 bytes, we want the error *and* the 300. A simple `Result<u64>` would force a choice. Repeating the whole job could print the first page twice.

Nor does every failure to open a file mean we're starting with a new desk. We may have a perfectly good old desk and no permission to read it.

`close()` reports its own `Status`. In `save`, we close **before** checking `?` on the write. If both fail we return the write failure; otherwise we return the close status. Reading uses the same policy: a close error matters only if the read succeeded. A utility might also log the secondary error. Don't retry the close; the file has given up its descriptor even on failure. The library's last-resort cleanup can't deliver a close error to this caller.

Separate the order of doing things from the order of asking how they went. In `load` we read, then close. By the time we ask `answer?`, the file is already closed. Reverse the two questions and a close failure wins. Move the first question up to the read itself and a read failure skips the explicit close altogether.

This format detects an empty file; it doesn't prevent one. A failure after creation can leave a file behind and make a retry fail on create. Delaying an assignment in memory was easy. Replacing a file reliably takes a file-system protocol.

## 7.5 Who has to look?

Even an operation guaranteed to succeed can get you into trouble.

```lyric key-ignored main.ly
package desk

func main() { let s = Status.ok() }
```

```reject key-ignored
LYC304 at main.ly:3:15
```

The compiler rejects a silently dropped `Status` or `Result`. Leaving out `let s =` won't help. Returning it to your caller transfers the obligation. To discard deliberately, write `let _ = operation()`. That runs the operation and cleans up the result; it says nothing about success. The file finalizer can do this with its last attempt at closing. An editor saving your day's work had better not.

Sometimes the natural place to stop passing the buck is `main`.

```lyric key-boundary main.ly
package desk

func main() { Status.ok()? }
```

```reject key-boundary
LYC304 at main.ly:3:26
```

The `main` we've been writing returns unit. Where would the failure go? Match a result there or inspect a status, as we did in §7.2. Neither an ordinary enum with variants named `Ok` and `Err` nor a nullable class handle supplies the standard propagation protocol. The question mark in the type `Printer?` means "possibly absent." The question mark on the expression `legal(d)?` means "return on failure."

## 7.6 When failure is a bug

In `read_digit` a bad byte from disk gets a polite reply. In `save` we asserted that a successful `write_all` of one byte had written one byte. If that assertion fails, the library or our understanding of it is broken. No point asking the user to try a nicer digit.

`assert` takes one Boolean. In safe code a false assertion reports a checked failure and terminates the program. So do a failed bounds check and an attempt to unwrap `null`. These aren't values you can match, and there's no promise of ordinary return cleanup. `--unsafe` suppresses the false-assertion check, not evaluation of the condition in this compiler. Keep required operations in plain view, outside assertions. Don't replace `legal(d)?` with `assert(d != 0)`. One bad key would end the entire session in safe mode, and the unchecked division would be worse.

The error machinery itself has a precondition.

```lyric key-impossible main.ly
package desk

func main() { println(Result<i32>.Err(Status.ok())) }
```

```reject key-impossible
LYC304 at main.ly:3:46
```

An `Err` must contain a non-OK status. Here the compiler sees the mistake. When the answer depends on runtime data, safe execution checks it. There is no integer to recover by treating that status as success.

A different question: can a successful operation **report** a failure? Suppose a test bench runs a device test and returns the device's status. Now the two tags accept the same type.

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

A simulation; our printer is perpetually out of paper. `return report` would be ambiguous. Propagation isn't: `?` specifically chooses `Err` on failure. Both statuses even have the same code. Only the outer tag tells us whether we reached the printer.

## Exercises

**7.1** Give the series key in §7.2 a diagnostic that identifies the position of the bad divisor, counting from 1. Keep `quotient` useful to callers that don't have a series. Don't change the error code. What should an empty series do?

**7.2** Change the contract of `apply`: store as many quotients as possible, stopping at the first error. The caller needs to know how many divisions succeeded so it can fix the divisor and resume. Design the return type. Try `[2, 1, 0, 3]` starting at 24. Why can't the caller deduce progress by looking at the accumulator?

**7.3** Extend the experiment in §7.4 with an empty file, one containing the printing character `0`, and one containing the two raw bytes 0 and 7. Use a different new name for each. Distinguish missing, corrupt and good files without examining the message. Now suppose the path is `desk/digit` and the directory `desk` is missing. Is the `NotFound` policy still the one you want?


# 8. Objects and Relationships

We have two players named Sam. Somebody has just corrected the spelling of one of them to Pam. How many rosters must we edit?

If we put names on rosters, we'll have to find out which teams Sam plays for. Worse, we'll have to find out **which Sam**. Give each player a name and put players on rosters. One assignment fixes the spelling everywhere.

That takes care of the easy part. On Saturday Pam plays for two teams. Where do we put her shirt number?

## 8.1 Identity and membership

First get the two Sams into the league. Each example in this chapter is a separate `main.ly`. Run `lyric main.ly -o demo && ./demo` for the programs that compile.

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

`Player(east, "Sam")` creates a new object each time. `a` holds a **handle** to one of them. Handles to objects of the same class compare equal only when they designate the same object; no fields are compared. `first` and `a` are two handles to one player. `let` won't let us change which player `first` designates. It doesn't prevent us from changing her name.

The copy in the constructor and the assignment in `main` serve opposite ends. The player needs her **own** bytes, independent of whatever the caller passed in. Everyone who holds a handle to that player sees the **same** bytes when they read her name. Neither byte equality nor a list position substitutes for player identity.

A class needs a constructor — even `League`, whose constructor does nothing. Write a function with the class's name, `self` first. The caller supplies the remaining arguments and gets back a handle. For a named argument use the constructor parameter's name, not a field or relationship name. We could have written `Player(east, name: "Sam")`.

The `relation` line selects a standard library implementation and gives it two participants. `alias` just saves typing `std.relations`. Read `DoublyLinkedList<League:players, Player:home>` as:

* The first participant, `League`, is the parent. On each league, under the name `players`, the list supplies `first`, `last`, `append`, `remove` and other operations.
* The second, `Player`, is the child. On each player, under the name `home`, the list supplies `parent`, `previous` and `next`.

The word after each colon names a **role on that participant**. `a.home.parent` leads to a league; `a.home.next` leads to another player. There's no `Home` object between them. The links start out null. An empty league has two null ends; a player alone on the list has two null neighbors but a non-null parent.

`append` on an empty list makes the player both first and last and sets her parent. A second append updates the old tail's `next`, the new tail's `previous` and `parent`, and the league's `last`. With both neighbors on hand, `remove` splices out a known player without a search and clears that player's three links. Try doing part of the move by hand:

```lyric league-shortcut main.ly
package league

alias std.relations as relations

class League { func League(self) {} }
class Player { func Player(self) {} }
relation relations.DoublyLinkedList<League:players, Player:home> owns

func main() {
    let east = League()
    let a = Player()
    east.players.append(a)
    a.home.parent = null
    east.destroy()
}
```

```reject league-shortcut
LYC308 at main.ly:13:12
```

That assignment would leave East convinced it still had a player. The links are readable, but only the relationship implementation can write them. The compiler enforces that division of labor. Getting the splice right is the list's job, not ours.

## 8.2 Removing a child and destroying a parent

`owns` means destroying East destroys its **current** players. Removing Pam first doesn't destroy her — it ends East's responsibility for her. We moved her to the tail by removing and re-appending. Between those operations nobody owned her. If we'd forgotten the append, destroying East wouldn't have reclaimed her.

These are ordinary classes, spelled `class`. An ordinary handle going out of scope doesn't destroy the object. Keeping the handle in scope doesn't keep the object alive either. We explicitly destroy the root, `east`. The compiler generates destruction code using the relationship's cleanup operations. To retire Pam instead of moving her, call `a.destroy()`. She'd be removed from East in the process. No resignation letter required.

There's room on East's list for many players, but room on Pam for only **one** `home.parent`. Remove her before appending her elsewhere in the same role. In this library `append` asserts that the child is detached and `remove` asserts that the child belongs to the receiver. Neither returns a `Status` you can sort things out with afterward.

That's one-to-many. Making a team's roster another direct list of players would let Pam belong to a league and a team at once. It still wouldn't let her play for two teams. Giving her two team links would work until Sunday.

## 8.3 A registration has two owners

Make an object out of the fact that Pam plays for a particular team. Now we have a place for the shirt number. We also have a precise answer to "What should disappear when the team folds?"

Correct Pam's name in one place. Change her number on Red and leave Blue alone. Now follow shirt 4 in the program below. On Pam's list you'll find 12, then 4. On Blue's you'll find 4, then 7. If we've made two copies of 4 we've already lost.

The league owns both teams and players. A team owns its registrations. So does a player. We'll put Pam on Red and Blue, Sam on Blue, then fold Red and retire Pam. Predict the **numbers** that disappear at each step.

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

Start with shirt 4. What's the shirt next to it? That depends on who's asking. On Pam's list, 12 precedes it. On Blue's roster, 7 follows it. The two declarations contribute **different sets of links** to the very same object. The roles `player` and `team` tell us which set we're following. They don't point to another copy of shirt 4.

`for r in self.roster()` is short for `for r in self.roster.each()`. The library generator starts at `first` and follows `next` in the roster role. For each registration we go back up the **other** relationship to get the player's current name. One correction reached two rosters and left Sam alone. No lookup by spelling. No scan of the league. Printing a roster visits exactly as many registrations as there are shirts on that team.

Why is `r.player.parent!` justified? The constructor attaches each registration to both parents before returning. We never remove one from just one list and leave it in circulation. That's a rule of **this program**. The link itself is nullable, just like the one in §8.1. The two declarations don't write the constructor for us, require team and player to share a league, or prevent two registrations for the same pair.

Now follow the destruction:

1. Red goes. Shirt 12 goes with it, detaching from Pam. We find 4 through Pam's **current** list. We don't need to know where Red stood.
2. Pam goes. Shirt 4 goes with her, detaching from Blue. Blue still has Sam.
3. The league goes. Whichever remaining parent goes first takes shirt 7. By the time the other goes, there's nothing left on its list to destroy.

The `final` method tells us when a registration is destroyed. Delete the method and all three shirts still go back; we just lose the receipt. Don't write a finalizer to walk the other parent's list and fix it up. That job belongs to the relationship.

Two owners here means **both are required**, not "either will do." Both destruction arrows point **into** the registration. You can walk back up either arrow to find a parent. Destruction doesn't follow you uphill.

What if Pam quits Blue but keeps playing for Red? Destroy just the registration for shirt 4. That one operation removes it from both lists. Calling only `blue.roster.remove(b)` would strand a live registration on Pam's list with no team. A perfectly correct list operation can be a perfectly dreadful league operation.

## 8.4 A scout has no such authority

A scout wants to watch a few players. The scout can tear up the shortlist. The players should survive.

One scouting desk keeps an ordered shortlist and may mark one player as first choice without changing the order. A list handles the first job; a pair of slots handles the second. Both use `refs`.

```lyric league-scout main.ly
package league

alias std.relations as relations

class League { func League(self) {} }
class Player {
    name: [u8]
    func Player(self, owner: League, const name: [u8]) {
        self.name = copy name
        owner.players.append(self)
    }
}

class Scout {
    func Scout(self) {}
    func choose(self, p: Player) -> bool {
        if p.watch.parent != self { return false }
        if self.pick.child != null || p.chosen.parent != null { return false }
        self.pick.insert(p)
        return true
    }
    func drop(self, p: Player) {
        if self.pick.child == p { self.pick.remove(p) }
        self.list.remove(p)
    }
}

relation relations.DoublyLinkedList<Scout:list, Player:watch> refs
relation relations.OneToOne<Scout:pick, Player:chosen> refs
relation relations.DoublyLinkedList<League:players, Player:home> owns

func main() {
    let desk = Scout()
    let club = League()
    let pam = Player(club, "Pam")
    let sam = Player(club, "Sam")
    desk.list.append(pam)
    println(desk.choose(sam))
    desk.list.append(sam)
    println(desk.choose(sam))
    println(desk.choose(pam))
    println(f"first {desk.list.first!.name}, pick {desk.pick.child!.name}")
    desk.drop(sam)
    assert(desk.pick.child == null && sam.chosen.parent == null)
    assert(sam.watch.parent == null)
    println(desk.choose(pam))
    desk.destroy()
    assert(pam.watch.parent == null && pam.chosen.parent == null)
    println(pam.name)
    club.destroy()
}
```

```output league-scout
false
true
false
first Pam, pick Sam
true
Pam
```

`OneToOne` means **at most** one at either end. `insert` requires *both* slots empty; it doesn't evict an incumbent. `choose` checks membership and both vacancies before writing anything. Sam is first refused because he isn't listed. Once listed, he's accepted. Pam is then refused because the desk already chose Sam. We can still read Sam's name through the pick. Asking a question hasn't cost us the old answer.

`drop` requires a listed player. Why the first line? Because `list.remove` maintains exactly one relationship. It doesn't know our rule that the pick must be on the list. Dropping Sam without clearing the pick would leave two internally consistent relationships and a broken promise. Keep changes that have to agree in the same operation.

The league still owns the players. Destroying the desk disconnects Pam twice and doesn't retire her. What about the opposite order?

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

We didn't call `drop`. Destruction disconnects **every** membership, not just the one through which we found the player. The desk gets no vote.

## 8.5 Which declaration?

Choose the shape by counting in **both** directions. Choose the policy by imagining the parent's funeral.

* Zero or one on each side: `OneToOne`. One child slot on the parent, one parent slot on the child.
* Many children, at most one parent in that role: a list. `DoublyLinkedList` pays for a previous link per child to make removal of a known child cheap. That matters when the child has to leave several lists in a hurry.
* Many in both directions: give each occurrence its own identity, as with `Registration`. Ask what facts belong to that occurrence and which endpoints it depends on.

For an ordinary child, `owns` destroys it with the parent; `refs` only detaches it. Destroying the child removes its membership under either policy. A counted child (`value class`) is different: `owns` isn't allowed, and a `refs` membership holds **one counted reference**. Don't read `refs` as a universal spelling for a weak pointer. Chapter 9 takes up counting and the much shorter guarantees you get from an ordinary local handle.

One last change in the requirements. Two scouts want independent lists, and both have their eye on Pam. Can we just construct a second `Scout`? Look at `pam.watch.parent`. How many desks fit there?

## Exercises

**8.1** Give each scout a list of observations instead of players. Two scouts can now watch Pam and disagree about her speed. Decide where the two ratings go. Demonstrate that losing one scout leaves the other's rating intact, and retiring Pam removes the remaining observation. Can the first choice now be an observation? What check is still necessary?

**8.2** In §8.3 add `Team.sign` returning `Status`. Refuse a player from another league, a number already in use on this team, or a second registration of the same player with this team. Don't create anything to undo on refusal. Which checks require a walk? Can two players named Sam still play together? Try the same number on a different team.

**8.3** The league wants last year's scoresheets to show who wore number 4 even if the team folds, the player retires and the number is reused. Should a scoresheet own the registration? Decide first what a correction to a player's name tomorrow ought to do to yesterday's box score. Give two plausible answers and a representation for each.


# 9. Lifetimes and Memory Safety

In §8.3 we went to some trouble to spell `blue` as `club.teams.first!`. We had just folded Red and retired Pam. We knew Blue was still in business. Didn't the compiler?

## 9.1 What a saved handle buys

Forget the players. Forget the league. Give the two teams no connections whatsoever. Each listing in this chapter is a separate `main.ly`; compile with `lyric main.ly -o demo` and run successful builds with `./demo`.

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

No, it didn't. `fold` can destroy a `Team`. That's enough to disqualify previously saved, unprotected ordinary handles to `Team` at later uses — even `blue`, even though we can prove by inspection that the teams are distinct. If we'd printed the code before the call and never touched `blue` again, there'd be no use to reject. There'd also be a team nobody destroyed. Memory safety doesn't settle the league's accounts.

Read `LYC330` backwards. Start at the use the compiler can't justify. Which class does it need alive? Find the intervening call that can destroy an instance of that class. Follow the notes into the called code. Here line 14 needs a live `Team`; line 13 calls `fold`; line 8 in `fold` can destroy a `Team`. That's a **witness** — a possible effect, not a report of an execution. The witness is entirely convincing about what happens to Red and tells us nothing about what happens to Blue.

Suppose we save a registration instead. A helper that folds a team can destroy a `Registration` without mentioning that class — generated destruction follows the team's `owns` edge. A final method can call another function; releasing a counted field can start another cleanup. The effects travel back to the caller. Extracting a helper doesn't make a destructive operation disappear.

## 9.2 Reacquire or preserve?

Two quite different specifications for the next line:

* Print the code of the **first remaining team**, if any.
* Print **Blue's** code. Blue must survive.

Put Gold between Red and Blue so the distinction matters.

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

For the first answer we need only `club`. Nothing in `fold` can destroy a league. We read the maintained link **after** the change. The null test allows for an empty list; nothing changes the list between test and unwrap. In Chapter 8 only Blue remained, so the first team was exactly the one we wanted. Here, replacing `blue` with the first team would introduce a bug.

Want yesterday's number? Save the number. Want the team at the head of the list now? Read the head now. Want Blue? You need a way to identify Blue among the survivors.

For the second answer we make a promise. `preserve blue` asserts that **this particular team will not be destroyed**. We can justify it: we constructed distinct teams, `fold` destroys just its argument, and neither team owns the other. Merely testing inequality wouldn't suffice if folding Red could shut down the league.

Write `preserve name`, not a function call. The name must be an immutable, nonnullable ordinary local handle or by-value parameter, still valid at the statement. The checker then lets us keep using that binding across the class-wide effect. It grants no dispensation to another local initialized from it. A helper's private promise can't cancel a destruction effect for its callers.

The promise begins at the statement. Its cleanup restores the previous protection in reverse order with the other cleanups of that scope, including on early return or propagation by `?`. Nested promises about the same object work. The braces matter: we intend to destroy Blue along with the league **after** the promise ends.

In safe code, destroying a preserved object — even by cascade — stops the program with `LYR016` before its final method runs. Destruction isn't postponed; it's prevented. Trying to preserve an object already being destroyed is also too late. Unsafe mode omits the runtime check. Don't use `preserve` to discover whether an object survives. Use it when you know why it must.

If all we wanted was Blue's code **as it was before the change**, neither technique would be necessary. Save the integer.

## 9.3 A live object can lose its storage

A team keeps the last few lineups, one row per game. This report saves the most recent row, records another game and tries to print the old row.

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

There isn't a `destroy` in the program. `row` borrows a slot of the outer array. The slot holds the description of an inner array. Even if not one byte of the shirt numbers moves, `push` may move **that description**. A borrow names storage, not a recipe for finding storage. Making the outer array the same length again wouldn't repair it.

```lyric lifetime-rematch main.ly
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
```

```output lifetime-rematch
[4, 7]
[12, 7]
```

The copy costs a row. The fresh selection costs a subscript. They buy different reports. Index zero still denotes the same game because we only **appended**. If we'd sorted the games, we'd need a way to identify the game, not a better way to remember zero.

Check both lifetimes whenever you lend part of an object. The storage for a field itself may move when the population of its class grows: the compiler can store one field of many objects in a single growable array. An object handle survives such growth; an address into the array doesn't.

Don't depend on a particular layout to get a field borrow past a possible relocation. Finish the borrow first, then select again through a valid handle.

## 9.4 Who uses the registration next?

Remember the missing message after 17 in §4.6? This time we *do* ask for another item. Where will the generator pick up, and what must still be alive when it does?

We want to return all the shirts without folding the team.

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

Where's the use after destruction? In the part of the loop we didn't write. The list generator yields a registration, **then**, when our body finishes, reads the registration's `team.next`. The smallest roster that exposes the mistake has one member: we need that member alive just to discover there's no successor.

What if we destroy the **next** registration instead? The list splices it out, but the checker still sees possible destruction of a `Registration` during the visit. Saving `next` ourselves before a destructive call is no general cure either. Suppose the call retires a player with two registrations. Nothing guarantees the other one isn't the very registration we saved.

For a drain, let the list keep our place.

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

Every pass removes at least the first registration. No pass adds one. Fetching the head and unlinking it each take constant time, so the drain runs in linear time. We don't need a second list of things to destroy. The second call doesn't even enter the body.

The assertion in `finish` would be outrageous in a general registration class. Here our only cancellations happen at the head of the list. The assertion checks a less obvious point: **the dying registration is still on it**.

## 9.5 The last word before teardown

A completed object's `final` method runs once when destruction begins, before the object's own links and fields are taken apart. Then generated code detaches it from its parents, handles its current children according to each relationship's policy, releases the remaining fields and reclaims the storage.

Don't depend on an order among the parents or among the child relationships. If a parent is itself being destroyed, it may already have lost its own parents. The final method gets a last look at **its object**, not a photograph of yesterday's league.

Only destruction calls the final method. It returns `unit`. It can't veto the operation, propagate an error to whoever set off the cascade, or save the object for another day. It can't suspend. It may not do something that can destroy another instance of its own class, even through a helper. The automatic destruction of children **after** the method returns is a different matter.

Keep the last word short. If the equipment manager can refuse a torn shirt, arrange the return while a caller can still do something about it.

## 9.6 When any holder will do

The printer wants to keep a draft scoresheet after the editor removes it from the issue. Making the issue an owning parent of an ordinary draft gives precisely the wrong answer. Use a `value class`.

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

First the membership outlives the local `draft`. Then `proof` outlives the membership. The first 4 rules out a tempting reading of "value": the printer did **not** get a private proof. The second rules out dependence on the issue. For a frozen proof we'd have to save the contents we meant to print.

Count the holders, not the arrows in a drawing of the list:

* An owning local or direct field that holds a counted handle retains the object. Copying an aggregate into a new owner also acquires references for the counted handles it contains. The objects themselves aren't cloned.
* A `refs` membership retains a counted child once. Even when the child is both first and last, that's one membership. Structural links — including the backlink to the issue — add no extra counts. Removal disconnects the links before releasing the membership's reference. `owns` isn't an option for a counted child.
* On a by-value call, the caller protects the counted handle for the call; the parameter borrows that protection. Storing it in an owning field needs a reference of its own. A counted visit keeps its item alive, but removing the item still clears its links. A live cursor with a null `next` makes a very short walk.

Release holders by replacing their values, ending their scopes or removing their memberships. Don't call `destroy()` on a counted object. The last release makes it eligible for destruction. Don't arrange a rendezvous for that instant; the language doesn't specify exactly when the final method runs.

Now make `Issue` counted too. The list retains the draft. Does the draft retain the issue? Not through `issue.parent`. But give the draft an ordinary field holding that counted issue, and you've made a cycle. Drop every outside holder and each object still has a vote for keeping the other alive. Putting the code to break the cycle in a final method is wonderfully economical. It never runs.

Use the maintained backlink for navigation. If two retaining directions are really necessary, arrange an explicit disconnect while someone outside the cycle still has access. Reference counting pays for changes of holders; it doesn't search for unreachable groups.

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

A player can't be on two courts at once. The bookings for the nine o'clock session, in the order they came in, are A, B, B, A. Who gets the first phone call?

B. We were still in business after the second booking. The third was the first one we couldn't honor. A program that starts with A and looks ahead for another A will call the wrong player.

## 10.1 Look backwards

For each new booking, look for the same player among the earlier bookings. Report the two positions, numbered from one. The player codes are integers and the whole session fits in an array. Each listing in this chapter stands alone; use `lyric main.ly -o demo` and `./demo`.

```lyric booking-pairs main.ly
package league

func audit(const codes: [i32]) {
    var later = 0u64
    while later < len(codes) {
        var earlier = 0u64
        while earlier < later {
            if codes[earlier] == codes[later] {
                println((earlier + 1u64, later + 1u64))
                return
            }
            earlier += 1u64
        }
        later += 1u64
    }
    println("clear")
}

func main() {
    audit([17, 42, 42, 17])
    audit([17, 42, 16, 31])
}
```

```output booking-pairs
(2, 3)
clear
```

The outer loop picks the earliest possible *second* booking. The inner loop has no choice: if two earlier bookings matched, we'd already have gone home.

The expensive case is the one we hope for. Certifying a clear session of *n* bookings takes 0 + 1 + … + (*n* − 1) comparisons. For eight bookings that's 28. For 10,000 it's 49,995,000. We'd like to keep the outer loop and get rid of the inner one.

If the league issues player numbers from 1 through 500, make an array of 501 positions, initially zero. At booking *i*, check the slot indexed by the player number. Zero means store *i*; anything else gives us the other half of the answer. Check the range before subscripting. This takes time proportional to the number of slots we clear plus the number of bookings we inspect. A fine solution. Now let two leagues merge, keeping their old codes, `E17` and `W17` among them.

## 10.2 From a spelling to a player

We could assign each player a new consecutive number, keep a translation table and use the new numbers to index the slots. But the office already has to translate an incoming code. It has to find the **player**. We want the same lookup when we change a phone number, whether or not we ever run an audit.

Give the league an index of its players. Use the league-qualified code as the key. Don't use the player's name.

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

`std.sym(text)` **interns** the spelling. The first call saves a private copy of the bytes. The next call with the same content, even from an entirely different buffer, returns the same `Sym`. A backtick literal like `` `E17` `` does the same job. That's why changing the E to a W in the input didn't rename the first player. Changing it to an X in the result of `get_name()` didn't work either — that call returns a copy.

The two Sams share one spelling. The two applicants for E17 share one code. Only the second coincidence matters to `try_insert`. Supply an unattached child and a key equal to its own. On a duplicate the call returns `false` and attaches nothing. The league won't dispose of Kim for us. We destroy the rejected applicant only after our last use of the other saved player handles (§9.1).

**Two lookups** happen here. Interning starts with bytes and compares complete spellings — no case folding, no Unicode normalization. The league starts with a symbol. It gets a cached hash and can compare identities. `get_hash` on the child must return the same hash as the lookup key for that child; `key_equals` must compare the actual keys. Two different keys may hash the same. A wrong answer from either method can make a live player unfindable.

Keep the key stable while the child is indexed. The symbol is permanent, but the `code` field could still receive a different symbol. To change a code: remove the player under the old code, change the field, insert again. Decide beforehand what to do if the new code is taken. Removing a membership doesn't destroy the player; abandoning the change halfway leaves the league without that player.

Expect a short search with well-distributed hashes, not a fixed bound on probes. Interning isn't free either. The first lookup must still read the input bytes. All distinct symbols — even misspelled codes in unsuccessful queries — stay until process exit. For an open-ended stream of inquiries, consider indexing players by `[u8]` directly, with stable, privately held key bytes. For a small vocabulary used over and over, symbols are handy.

## 10.3 Which order?

We need to find a player by code, but we must visit **bookings** in arrival order. A hash index promises no such order. Its traversal examines slots up to the capacity of the table, even if most entries have been removed.

An array looks more promising. The library's `ArrayList` maintains both a dense array of child handles and each child's position in it. Put a booking for player 9 ahead of our troublesome four, then cancel that booking.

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

We'd have called A again. The last booking filled the hole at the front. The assertion identifies it even though both players at the front of the dense array have code 17. The linked list describes the same four objects in their original order.

`ArrayList` gives constant-time `get_at` and constant-time removal of a known member, apart from any destruction the removal triggers. `get_index()` on the child's role is a position, not an identity. Even zero doesn't prove membership — it's also the index of a detached child in this implementation. Check `parent`.

A `DoublyLinkedList` spends a predecessor and successor link per child to preserve survivor order and unlink a known child without a search. Its `get_at(i)` starts at the head. So does `get_count()`, which walks the whole list. A loop that calls either one on each trip can put back the quadratic cost we set out to remove. Use the generator.

A `LinkedList` saves the predecessor link if we can afford to search for the predecessor on removal. For a stack with `prepend` and removal at the head, there's no search at all.

Density matters even when all alternatives take linear time. In §10.1 the next integer is beside the present one. In an `ArrayList` the next **handle** is beside the present one, but we still have to fetch the booking. In a linked list we may need the present booking just to find out which to fetch next. And a dense walk through bookings needn't be a dense walk through players.

If we rarely cancel, a plain array of booking data with a shift on cancellation may be just right. If retiring a player must cancel all that player's bookings, we'd like to reach those bookings from the player too.

## 10.4 The first booking belongs on the player

Data structures are destiny. Give me a name from outside the program and I'll happily pay for an index to find the player. Hand me the player and I'd feel pretty silly looking her up.

Once a booking has been accepted, it knows its player. No audit should have to look up E17 again. And once we have a player, why use a table to ask what we did the last time we saw that very object?

Give the player a position, initially zero, as in §10.1. Number the *current* bookings in arrival order. Keep a list on the session and a list on the player. Both own the booking, just as a team and a player owned a registration in Chapter 8. We build the players directly here; the office index has no part in the algorithm. The league needs only a list to collect its players at shutdown. Destroying them one at a time through saved handles would run us straight into §9.1.

One complication: a booking can be penciled in before a court is assigned. Stop at the first trouble. A player booked twice is a perfectly good answer. Court zero means we couldn't check the booking; report an error instead. Check the court first.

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

Just before booking *i*, a player has a nonzero position if and only if we've already passed that player on this scan. The position tells us where. That's the entire inner loop of §10.1 reduced to a field read. The constructor makes `b.player.parent!` reasonable: it attaches **both** ends, and no code detaches a surviving booking. The word `owns` alone wouldn't establish that invariant.

Now try to spoil the second answer. Leave A marked on the error return. The next call will find A guilty of occupying court 1 twice, on evidence supplied by booking 1 and booking 1. Leaving marks after `Clear` spoils the third answer; leaving them after a clash spoils the fourth.

`scan` has three returns and no cleanup. `audit` has one return and does all the cleanup. That's why we saved the result **without** a `?`. Propagating from `audit` at that point would skip the second walk on error. The language knows how to clean up the local result. It doesn't know what zero means to the league.

Run the audit twice. The second run is a test of the first run's housekeeping (§7.3). A clean exit isn't much help if another caller can see the marks before we get there.

The second walk is deliberately stupid. It clears B twice and even clears players we never reached. It works because the session doesn't change during the audit, every mark was clear on entry, and no other pass is using those fields. Keep `scan` private. Don't call out to a routine that might start a second audit on the same players, even for a different session. It needn't run on another processor to ruin the answer.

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

Eleven minutes. Now suppose somebody offers to do the four-minute job twice, once for each customer. It won't save a minute. We'd better make sure our program doesn't take him up on it.

## 11.1 Read a circuit backwards

Replace minutes by ticks and jobs by gates. A **gate** produces one signal. We allow a fixed delay after the last input is valid before we count the output as valid. The output needn't change at all. The output connection and all the input connections that share its signal form a **net**. We give the net a name. The gate producing the signal is the **driver**; each input **pin** connected to the net is a **load**. The signal reaches all the loads at once.

Here's the packing department as a circuit. Read a row as "drive this net, after this many ticks, using these inputs in order."

| Net | Delay | Inputs |
| --- | ---: | --- |
| out | 2 | left, right |
| left | 3 | stem |
| right | 5 | stem |
| stem | 4 | start |
| start | 0 | none |

A row without inputs supplies a signal from outside at the indicated time. The last row says something quite different from *no last row*. Without it, `start` has a customer but no supplier. It's **undriven**.

We won't bother with signal values. We're after the time at which the answer at `out` is ready, and a **critical path** — a chain of connections accounting for that time. Every input can matter. Wires have no delay. There are no storage elements. A signal that depends, however indirectly, on itself is a **combinational loop**. Reject it; don't try to guess what the voltages will do.

Start at `out` and ask for `left`. That sends us to `stem`, then `start`. Back come the answers 0, 4, 7. Now ask for `right`. That sends us to `stem` again.

Complaining about a second visit outlaws connecting a wire to two things. Starting over at `stem` each time can turn a chain of forks and joins into exponential work. There are three cases:

* **New** — nobody has asked. Start work.
* **Active** — somebody has asked and is waiting. We have a loop.
* **Done** — somebody has asked and got an answer. Use it.

The middle rule depends on the order of work. We finish one input before starting the next. The active nets are exactly the unanswered questions on this chain of calls. In a work queue full of half-finished jobs, the same test would be nonsense.

## 11.2 What a pin buys us

We could store the names of the inputs on each gate. Then every trip upstream would involve a lookup. And to ask who uses `stem`, we'd have to read every gate.

Instead, let the circuit own an index of nets by name, as the league did for players. On the first mention of `stem`, even as an input, make the net. When we read its definition, fill the driver slot. No second pass to resolve names, no dependence on definition order. The gate needs no name of its own; ask which net it drives.

A gate can read the same net twice. We need two input positions, but there is only one `stem` to link into the list. Make each **pin** an object. It belongs to its gate's ordered inputs and also to its net's loads. A gate owns its pins. A net merely lists its loads: unplugging a pin shouldn't amputate it from the gate. To rewire, take the pin off one load list and put it on another. Its place among the gate's inputs won't change.

Ownership runs from circuit to net to driving gate to input pins. Stop there. Following a pin to the net it reads takes us back into the graph, but adds no ownership. Even a circuit with a loop has an unremarkable destruction order.

## 11.3 The analyzer

Follow the input of `right` back to `stem`. Now turn around. From `stem` we can find that same pin among its loads, along with the one going to `left`. The first trip tells us when `right` is ready. The return trip tells us who cares if `stem` changes. Neither trip tells us who destroys the pin. Read the relationship declarations for that.

Save the following as `main.ly` and run `lyric main.ly -o timing` and `./timing`. Start reading at `main` if you like. We feed the reader one decoded row at a time: an output symbol, a delay and an array of input symbols. The output to time must be among the names we've read. All path sums must fit in a `u64`.

The first run omits the last row. The second supplies it. For the third, plug the input of `right` into `out` instead of `stem`. Before looking at the last run, decide how much time we'll save by plugging that pin directly into `start`.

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

We bypassed a four-tick gate and saved two ticks. `right` is ready at 5 instead of 9. But `left` is still ready at 7. To get another tick out of this circuit, don't spend it on `right`.

## 11.4 When the links are good

`wire` answers an unusual lookup question: "Which net is this, whether or not we've seen it before?" A miss followed by a duplicate insertion would be a bug in our index or our use of it. Two rows trying to drive the same net are a different matter — that's a mistake in the data. `read` returns `false` before it even looks at the second row's inputs. Otherwise the fictitious net `extra` would spoil every subsequent run.

The `!` in `self.driver.child!` rests on a walk over **all** the nets before the first call to `time`. We report all missing drivers at once. Only then do we look for a loop. We try the requested output first; even if it checks out, we try the rest of the circuit before printing a path. A perfectly good answer at `out` might conceal a loop in a disconnected corner. We report the first loop we find. Don't depend on the order of complaints from a hash index.

The `!` in `pin.net.parent!` needs a different argument. Nothing in `refs` says a pin must be plugged in. We connect every pin as we build it, move it only between nets of the same circuit and never remove a net while the circuit is in use. `connect` itself breaks the rule for one statement. It doesn't call the analyzer in the middle.

If we add a command to delete a net, we must decide what to do with its customers. An unplugged pin isn't an undriven net; our first walk wouldn't find it.

Notice the asymmetry between the two lists. We append inputs and read them in order. A tail link suffices. On a load list we want to lift out an arbitrary pin we already have. The predecessor link saves a search through the other customers.

Timing never reads the load lists. If we didn't need to find the customers we could drop that traversal, but we'd still need a maintained connection from each pin to its source.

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

Which file should contain `Net`? The reader makes nets. The wiring editor changes them. The timer spends most of its life in `Net.time`, and the reporter is the only customer for `Net.path`.

All four files would be a reasonable answer. Put the code for an operation where you can read it alongside the rest of the algorithm. I'd like to keep writing `source.time()` even when the timing algorithm gets a file of its own.

## 12.1 One class, several addresses

A **module** is a directory of source files. A **package** is a name and a boundary for access. The analyzer lives in one package, `circuit`, spread over several modules. Three of them declare `class Net`. All three mean **the same class**. One says how to make a net; another teaches it to tell time; the third prints a path.

Two ways to divide the work:

* If only the timer needs a method, put it — body and all — in a `class Net` block in the timing module.
* If the timer needs an operation supplied by the reporter, put the declaration in a `class Net` block they both import. Write the body in the reporting module as `func Net.method_name(self) { ... }`.

The first choice costs fewer explanations. The second lets you replace the reporter without changing an import in the timer. We do both.

## 12.2 A program in seven files

Already run Chapter 11? Start in `main.ly`. Stop at `target.show_path()` before the cleanup. Find its declaration among the four promises in Common, then find the module that keeps that promise. The caller needs the declaration. The program needs the body. The other three operations are divided up the same way.

Start in an empty directory. Save these files at the indicated paths. The first two go side by side at the top. Build **the directory** with `lyric . -o analyze` and run `./analyze` after the last file is in place.

Files for split-circuit: main.ly, run.ly, common/model.ly, reader/rows.ly, wiring/pins.ly, timing/scan.ly, reporting/path.ly

### main.ly — select the implementations

```lyric split-circuit main.ly
package main
import "reader"
import "wiring"
import "timing"
import "reporting"

func main() { circuit.run() }
```

Where's the import for `run`? The directory build includes every immediate `.ly` file, including `run.ly`. The two files share a module but not a package. For a directory executable the entry point is `func main()` in package `main`. Omitting a file's package header also selects `main`.

### run.ly — use the analyzer

```lyric split-circuit run.ly
package circuit
import "common"

pub func run() {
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

`pub` lets the other package call `run`; `circuit.` tells it whose `run`. That's the entire conversation between the two packages here. Inside `run` we need the vocabulary in `common`, but not one of the four imports in `main.ly`. The experiment shouldn't know which reporter we picked.

### common/model.ly — what the parts agree on

```lyric split-circuit common/model.ly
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

    func show_path(self)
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
    func connect(self, source: Net)
}
relation relations.OneToOne<Net:driver, Gate:output> owns
relation relations.TailLinked<Gate:inputs, Pin:gate> owns
relation relations.DoublyLinkedList<Net:loads, Pin:net> refs

class Circuit {
    func Circuit(self) {}
    func read(self, name: Sym, delay: u64, const inputs: [Sym]) -> bool
    func report(self, name: Sym)
}
relation relations.HashIndex<Circuit:nets, Net:circuit, Sym> owns
```

Common is a convention, not a keyword. Construction stays with the fields and links it must initialize. The two hash operations stay with the index that needs them. The four operations without bodies are promises. A newline ends each declaration; adding `{}` to `connect` would supply an implementation — a remarkably fast wiring editor.

### reader/rows.ly — give a name its first net

```lyric split-circuit reader/rows.ly
package circuit
import "common"

class Circuit {
    private func wire(self, name: Sym) -> Net {
        let found = self.nets.get(name)
        if found != null { return found! }
        let fresh = Net(name)
        let added = self.nets.try_insert(fresh, name)
        assert(added)
        return fresh
    }
}

func Circuit.read(self, name: Sym, delay: u64, const inputs: [Sym]) -> bool {
    let output = self.wire(name)
    if output.driver.child != null { return false }
    let gate = Gate(output, delay)
    for key in inputs {
        let pin = Pin(gate, self.wire(key))
    }
    return true
}
```

`wire` belongs to `Circuit` but nobody outside the reader needs its declaration. It's also `private`: a method of `Circuit` can call it here; a free function next to it cannot. Leave off `private` and it is package-visible, still subject to the caller seeing this contribution. Neither spelling means "local to this file."

### wiring/pins.ly — move the connection, not the pin

```lyric split-circuit wiring/pins.ly
package circuit
import "common"

func Pin.connect(self, source: Net) {
    self.net.parent!.loads.remove(self)
    source.loads.append(self)
}
```

A small file. It's also the first place to look if an edit leaves the old driver with one too many customers. For a new pin, look instead at the constructor. The difference: the editor has an old connection to remove.

### timing/scan.ly — decide when a path exists

```lyric split-circuit timing/scan.ly
package circuit
import "common"

class Net {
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
}

class Circuit {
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
        target.show_path()
    }
}

func Circuit.report(self, name: Sym) {
    self.scan(self.nets.get(name)!)
    for n in self.nets() { n.clear() }
}
```

### reporting/path.ly — decide how to print it

```lyric split-circuit reporting/path.ly
package circuit
import "common"

class Net {
    private func path(self) {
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

func Net.show_path(self) {
    self.path()
    println(f": {self.arrival}")
}
```

```output split-circuit
undriven start
start -> stem -> right -> out: 11
loop at out
start -> stem -> left -> out: 9
```
The reader built the pin. In `run` we saved it, changed its source twice and checked its identity on the gate. The timer found both the loop and the shorter path by following the changed link. No module had to tell the timer which copy to consult.

## 12.3 How long is a result good for?

Suppose we split the work differently. Make `report` compute the times, clean up and return a Boolean. On success have `run` tell the reporter to print the path. All the right objects are still alive. What time does `out` show?

Zero. The cleanup did its job.

The contract for `show_path` is stronger than its declaration. It runs only after every net is `Done`, before the first reset. It may read times and follow links. It must not edit the circuit or start another analysis. Even a reporter that never touches a field directly could spoil the calculation by calling `report` again. The compiler checks the call against the declaration; it won't deduce that rule from `self`.

The timer still diagnoses bad circuits. That's deliberate. To change how a **successful** run is displayed, supply another `Net.show_path` and change just the import in `main.ly`. For a totals-only report, print the arrival and skip the recursive walk. To translate all messages into another language, move the error printing too.

## 12.4 Loading a file and seeing its names

Try `lyric main.ly -o single` instead of the directory build. The compiler follows the four imports, and each of those files imports Common. It misses the one file sitting right beside `main.ly`: `run.ly`. There is no `circuit.run` to call.

For directory input the directory is the **program root**. For single-file input the file's parent is the root. A quoted import names a module relative to that root, not relative to the file containing it. So `import "common"` in `timing/scan.ly` finds `common/model.ly`, not `timing/common/model.ly`.

A directory contributes its immediate `.ly` files, not its descendants. Imports lead to other imports; a module reached by four routes loads once. Declaration order is not an initialization protocol. Files can refer to each other's declarations without arranging a lucky reading order.

Loading travels that whole distance. **Visibility travels one step.** Here's a smaller puzzle. In a fresh directory, build these files with `lyric . -o probe`.

Files for hidden-scale: main.ly, display/print.ly, units/scale.ly

```lyric hidden-scale main.ly
package main
import "display"

func main() {
    print_ticks(ticks())
}
```

```lyric hidden-scale display/print.ly
package main
import "units"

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

The call to `ticks` in `print.ly` is legal. The one in `main.ly` is not. Same package, same spelling, same program. Only one file imports `units`. Add `import "units"` to `main.ly` and it prints `9 of 9 ticks`. The directory name `display` doesn't give us a qualifier `display` either. The package in all three files is `main`.

## 12.5 From a program to a library

For a client in another package, keep three questions separate:

1. **Where is the declaration?** Be in its module or import that module directly. There is no re-export through a friend.
2. **May I use it?** Across the package boundary, the declaration must be `pub`. `circuit.test` is just as much an outsider to `circuit` as `main` is.
3. **How do I spell the name?** Qualify a foreign top-level name with its package: `circuit.run()`. A file can shorten a package name with `alias`, as Common does for `std.relations`. An alias neither loads source nor makes a private declaration public. The bundled library is special: the compiler already makes `std.relations` available, and public root names such as `Sym` need no qualifier.

Seeing one part of a class doesn't entitle you to see the rest, even inside the same package. `run.ly` can use `Net` but can't call `Net.time` merely because the entry file imported `timing`. Conversely, hiding a contribution doesn't subtract its fields from the object. There's one layout and the constructor must initialize the whole thing.

Contributions must agree on the kind of class; one can't turn an ordinary class into a counted one. A second field with the same name is an error, not an override. A `Net` declared in a different package is a different type.

A library selling circuit analysis should offer something better than `run`. One option: a public function accepting rows and a target, keeping the entire `Circuit` private. A client making a thousand edits between reports would rightly object to rebuilding from rows. For that client, expose a circuit with operations for reading, editing and reporting. Choose the edit operation carefully: a public `connect` taking any `Net` invites a connection between two circuits. An operation on a circuit taking names can look up both ends in *that circuit's* index and reject a missing name before touching a link.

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

That's a satisfactory answer to "Did anything happen at noon?" It's a poor place to start replaying the afternoon. We'd like the first entry at noon or later. If the clock jumped straight from 11:59 to 12:01 we'd still like an answer.

## 13.1 Search for a gap

Number the gaps in a sorted array from zero, just before the first element, to `len(a)`, just after the last. Find the gap that puts everything less than the key on the left and everything else on the right. This is the **lower bound**. An empty array has exactly the right number of gaps to make the problem soluble.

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

Both `lo` and `hi` are possible answers. While they differ, `m` is less than `hi`, so it names an element. If that element belongs on the left, even the gap just before it is too early. Otherwise the gap before it is still in the running. Hence the asymmetry between `m + 1` and `m`. Computing half the difference keeps the addition in range.

The first search lands on the middle of three equal stamps and keeps going left. The second finds a gap before tick 7 without finding tick 1. The third returns 5 — a good answer and a bad subscript. To test for an exact hit at gap `i`, use `i < len(a) && a[i].equals(key)`, in that order.

## 13.2 What the compiler infers

`lower<T: Comparable>` means "for a type `T` that meets `Comparable`." Strip off the constraint for a moment. Matching `[T]` against `[Stamp]` gives `T = Stamp`. Matching `T` against the second argument gives the same answer. Now check the constraint for `Stamp` and specialize the function. The return type is `u64` whatever `T` is.

The last two calls use the same specialization. The array length, the key's value and whether we wrote `<i32>` don't matter. An explicit type argument **settles** the type; it isn't a hint to try first. With inference, repeated occurrences must agree. Don't ask `lower` to choose between an array of `i32` and a key already typed `i64`. Convert the key deliberately, or handle the out-of-range cases before calling.

Inference can look inside a type. In a parameter `Result<T>`, `Result<Stamp>` gives `Stamp`. Another enum with the same two variants doesn't match `Result<T>`. For a function call, only arguments you supply help infer the type parameters. A default isn't a vote. If the only occurrence of `T` in the parameters is in an omitted argument, write the type argument explicitly.

## 13.3 An operation we never called

`Stamp` doesn't say it implements anything. Lyric checks the **structure** of the available operations. Try to get away with just the one we called:

```lyric missing-equality main.ly
struct Stamp {
    day: i32
    tick: i32
    pub func less(self, other: Stamp) -> bool {
        if self.day != other.day { return self.day < other.day }
        return self.tick < other.tick
    }
}

func earlier<T: Comparable>(a: T, b: T) -> bool {
    return a.less(b)
}

func main() {
    println(earlier(Stamp(1, 90), Stamp(2, 0)))
}
```

```reject missing-equality
LYC303 at stdlib/core.ly:4:5
```

The location makes sense once you know whose file it is. Open `stdlib/core.ly` beside the compiler. Line 4 requires `pub func T.equals(self, other: T) -> bool`. That's in `Equatable<T>`. A few lines down, `Comparable<T> extends Equatable<T>` adds `less`. Restore `equals` from the first program and this one prints `true`.

The **whole** contract applies, including inherited requirements, even in a function that never calls `equals`. The compiler checks accessibility, receiver and argument modes as well as names and types. A constraint doesn't supply missing methods or give `Stamp` a new `<` operator. Nor does passing the check certify a total order. Compare days first in `less` but ignore them in `equals` and tomorrow's noon will pass today's exact-hit test if it lands at the gap.

The compiler can check the type of the answer. It can't check that tomorrow comes after today.

A few useful relatives:

* `Hashable` also extends `Equatable`. It adds `get_hash() -> u64`. Equal keys must hash alike; unequal keys needn't hash differently.
* `Numeric` asks for the type operations `T.zero()` and `T.one()` and the instance operations `a.add(b)` and `a.mul(b)`. This won't widen a narrow accumulator or make floating addition associative.
* The integers have all four capabilities. Byte strings have a lexicographic order. Floating-point numbers have comparisons but no built-in `Comparable` contract. Where in our sorted array would you put a NaN? What should a search for it find?

## 13.4 Asking for less

The first program has a blemish. We'd like to declare `const a: [T]`. Try that one edit. For `Stamp`, `a[m].less(key)` gets `LYC308`: the plain struct receiver asks for writable access. We can see that `less` doesn't write, but the caller has to go by its signature.

Now put the event itself into the array. What should we pass as the search key? We could make up an event with an empty message. We'd have to decide whether the message takes part in comparisons. If it does, we need a message guaranteed to sort first. If it doesn't, we're perilously close to saying that at noon "power off" and "power on" are equal.

What we want to know about an event is its time.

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

Two searches give a half-open interval. The first includes **all** the events at its boundary; the second excludes **all** at its own. Adjoining replays don't lose or repeat an event. The search doesn't impose a tie breaker. It preserves whatever order the recorder gave us.

For a single short replay we could also stop scanning at the first time outside the window. Two searches pay off when all we want is the count: for ordered bounds, subtract the two gaps without reading a message.

`Timed` has one participant. `T.time` in the interface says who owes the method. `const self: T` lets us ask the question through a read-only borrow. The two structs meet that requirement differently. No array of converted samples is needed.

We do owe the search three facts that don't appear in the signature: times are stable during the search, nondecreasing in array order, and measured in milliseconds from the same origin as the key. For `Sample` we must also keep the conversion in range. A perfectly type-correct method returning seconds would give the gap **after** both samples.

Each search takes logarithmically many calls to `time`, not necessarily logarithmic time. If that method reads a timestamp by parsing a message, charge the search for the parsing. If it walks backward to the start of the log adding up deltas, start over with the representation.

## 13.5 What a binding adds

Chapter 12's `HashIndex<Circuit:nets, Net:circuit, Sym>` uses three type arguments very differently. `Circuit` and `Net` are participants; `Sym` is the lookup key. The binding gives a circuit index storage and a net the links needed to belong to it. Two bindings on the same classes with different roles can represent different memberships. `start` has no corresponding invitation to add a timestamp to `Event`.

Trace one insertion, `self.nets.try_insert(fresh, name)`. The index can hash the proposed key. It must also hash an existing net — for example when rebuilding its slots — and compare a net with a proposed key after a collision. That's why `Net` supplies both `get_hash()` and `key_equals(key: Sym)`. They read the same `name` used to insert it.

Changing that name in place could leave a perfectly live net in a slot no search ever visits. To change a key, take the object out of the index first, keeping it alive, and deal with a possible duplicate on reinsertion. Only the relationship implementation rewrites the managed links.

It's worth asking which change you're making to a class. A new search needs a method. Making the class a member of another index needs another place to keep the membership.

## 13.6 Selecting code by type

A trace dump should show a short message, but for an array of readings we'd rather know how many before we print them. There's a small trap: a message **is** an array.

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

`matchtype` tries patterns in order against the **static type** of its subject. `<U>` introduces a pattern variable. `[U]` matches any array and binds `U` to the element type. Put that arm first and even `"ready"` goes to the counting arm. `_` covers the rest. Only the selected body has to type-check for this specialization — we never ask for `len` of an integer.

The subject of `matchtype` isn't evaluated. The argument to `preview` certainly is. Put `sample()` directly on the `matchtype` line and the selection would still be `i32`, without taking another sample. `typeof(expression)` likewise names a checked type without running the expression. To discriminate alternatives of a value at run time, use `match`, not `matchtype`.

The first two calls produce the same specialization, for `[u8]`. There's no way to tell which caller thought it was sending text. For arbitrary binary data that first arm is a bad idea. Give a packet a type of its own, or choose a separate operation for dumping bytes.

## 13.7 The price of a type argument

Specialization leaves a direct call to a concrete method — or no call at all after inlining. It doesn't require a run-time table of `Timed` methods. In exchange, the compiler does work for each distinct specialization, and the machine code can grow. Three calls to `preview` with three different array element types can produce three copies even if all three just print a count. Don't deduce an executable size from that observation. Optimizers can also fold, inline or discard code.

Type arguments can also be part of a data type's identity. `Result<i32>` and `Result<[u8]>` are different enum types. A `std.collections.Dict<Sym, i32>` fixes its key and value types when you create the dictionary. Its `get` doesn't choose a new key type on each lookup. Its `set` must cope with whatever value type you chose. A dictionary of byte arrays can do far more work on insertion than a dictionary of counts. Specializing a copy doesn't make it a borrow.

Keep substantial work that doesn't depend on the type out of the generic body. In a larger dump program I'd have the array arm pass just `len(value)` to an ordinary formatting routine. In `start`, on the other hand, we'd have to extract the times to get rid of `T`. I'd sooner pay for a second copy of that little loop than for a second copy of the log's time column.

## Exercises

**13.1** Find the gap *after* the last stamp equal to a given key, or the insertion gap if there isn't one. Use just `less`, with one call per iteration. Give a test that distinguishes your answer from `lower` and another that defeats a solution based on adding one tick to the key.

**13.2** The recorder stores time deltas. A full timestamp costs eight bytes; there are a billion records. Store one absolute time per block of 256 records. Design the search for the first record at or after a tick. What if a thousand consecutive records have equal times and the first of them isn't at a block boundary? Account for the extra space, comparisons and additions.

**13.3** Make a message and a packet both containing the bytes 65 and 66. Have `preview` print `AB` for one and `41 42` for the other. Can you accomplish this just by changing the order of the arms? Which type should know how to print a packet if tomorrow's dump must include a checksum?


# 14. The Standard Library

A file of five bytes comes out eight bytes long. The first five are right. The last three look familiar.

## 14.1 Copying a file

Read into a four-byte array. Suppose the first read fills it and the second delivers one byte. A read needn't oblige us by splitting the file that way. The array still holds four perfectly good bytes — three of them from yesterday's news. No bounds error for the compiler to catch.

`file.read(buffer)` asks for up to `len(buffer)` bytes and returns a `Result<u64>`. The count on success tells how many bytes, starting at zero, belong to **this** read. `file.write_all(buffer)` takes the whole array. We don't need a second array to reconcile the two. Shorten the first one.

Run this program once in an empty scratch directory. It leaves `original` and `duplicate` there. The utility is `duplicate_file`; `trial` makes the input and examines the result. As in Chapter 12, an alias abbreviates a package name.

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

In hex the file is `41 00 FF 42 43`. With the two reads we imagined, omitting `truncate` appends `00 FF 42`. Even a program that correctly sums its *read* counts can make that mistake. We count what got out, then use a different loop to check the contents and the length. The extra read matters.

`truncate` keeps the allocation. `resize` restores the request size before each read; `reserve` wouldn't do it. Move `resize` out of the loop and a single one-byte read reduces the program to copying a byte at a time for the rest of the file. A short read isn't a reason to stop. A successful **zero** on a nonempty request from a regular file is. Make the block much larger for real work.

Each successful open has one function responsible for closing it. Pass the file to as many helpers as you like, provided they observe that agreement. `pump` can return in the middle of either operation without losing a close. Even failure to create the destination takes us back through the source close. We give the first failure precedence.

The trial tries to copy twice: `create_file` won't replace an existing file, not even one we just wrote.

## 14.2 How much got out?

`dst.write_once(bytes)` returns a `Result<u64>`. A successful short count calls for a decision. If you want the whole array written, use `write_all`. In `stdlib/io-files.ly`, look at `write_all_descriptor`. It keeps an offset into the original array and asks for the remaining bytes. A successful attempt that makes no progress with bytes outstanding becomes `Unavailable`, not an infinite loop.

Suppose 4096 bytes have gone out. On the next block of 4096 the first attempt accepts 700 bytes and the second fails. What do we tell the user?

* `write_all` returns one `WriteProgress`. Its `written` is 700 and its `status` is a failure. Both fields matter.
* `pump` adds **before** propagating. `duplicate_file` returns failure with `total` equal to 4796, not 4096 or 8192.
* Repeating the whole write on the same advancing file would duplicate the 700 bytes. Starting `duplicate_file` over would run into the file we left behind.

That's why `total` is an output parameter. A `Result<u64>` with the count in `Ok` loses the count just when it's most interesting. The count measures bytes accepted, not bytes safely on disk. Even a close error after a full count is still an error. This little utility neither publishes atomically nor removes a partial file on failure. If other programs take the appearance of a name as permission to read, don't copy straight to that name.

`std.io.write_once(fd, bytes)` takes a borrowed descriptor number — for example 2 for standard error on Unix. It makes one attempt, not the loop above. Formatting a diagnostic, sending it and detecting that it didn't arrive are three different jobs.

## 14.3 The most frequent line

Which line occurs most often in a log? In case of a tie, print the lexicographically first. A line is the bytes up to, but not including, a newline. Count a nonempty tail at end of file, too. A carriage return is data. So is a zero byte.

Start with what has to survive a read, not the read itself. We need the counts and the unfinished line. We don't need the block. Here we can give the program the worst possible breaks without negotiating with the operating system.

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

The first two calls supply exactly the same bytes. The first splits *both* occurrences of the winner across block boundaries. A block can even be empty. Only `most` knows when the stream has ended. After a final newline it mustn't invent one more empty line. Two newlines give two lines; no bytes give none. To use `feed` in `pump`, call it in place of the write, after `truncate`. Finish and report only after successful end of input. Put `destroy` in the caller of the read loop so a read error won't skip it.

Printing the pair instead of just `best` does us a favor. At top level a byte array goes out as bytes. Inside the tuple the same array is quoted and escaped, so the winning empty line is conspicuous. For a tool whose output feeds another program, agree on a record format instead of depending on how Lyric displays a tuple.

## 14.4 A dictionary owns its entries

What lets `record` empty the key it just used? A new `set` copies the key and the value into the dictionary. The next `push` can overwrite the first byte of our line without changing a stored key. Equal bytes in different arrays find the same entry. A hash narrows the search; `equals` settles it.

`get` returns the actual entry or `null`. Incrementing the entry's public `value` changes the dictionary in place. Calling `set` again for an equal key would update the same entry with a copy of the new value. With a large array as value, that's a very different proposition from changing one element through the entry. The key is private. `entry.get_key()` gives you your own copy to edit, not a way to rename the entry.

Open `stdlib/dict.ly` and look at the last two declarations. An owning `HashIndex` finds entries by key. An `ArrayList` refers to those same entries for enumeration. `remove(key)` returns false on a miss. On a hit it destroys one entry and both memberships go away. Don't carry an entry handle across a possible deletion; look it up again. Destroying the dictionary disposes of the remaining entries.

`keys()` makes an independent array in **unspecified order**. That's why the tie rule belongs in the comparison, not in a remark about which line we'll see first. In `report`, `for ref` avoids copying each string out of that array. But making the array copies every distinct line, and we hash them all again to retrieve the counts.

For a large log, choose the winner as you go. Only the count just incremented can beat the best so far. Save the winning entry and its count; copy the key only when needed for comparison or display. In this program no entry is removed before the report. If you don't need the spelling until the end and can live with *first to reach the winning count* as the tie rule, you needn't compare spellings at all. That's a change of specification, not a faster implementation of the same rule.

## 14.5 Permanent names and temporary counts

Should we intern the lines? Think of a server that does this job once an hour. Every request contains a different serial number. At the end of an hour we destroy the dictionary, but a `Sym` for every distinct line would still be with us at Christmas.

Now change the question. What fraction of the events are retries? The recorder has a small vocabulary. Classify incoming bytes **before** interning anything. We can spell all the symbols we need in the program. The report counts several kinds of events, including unrecognized ones, but folds all the latter into one bin.

```lyric retry-rate main.ly
alias std.collections as collections

func kind(text: [u8]) -> Sym {
    if text.equals("ok") { return `ok` }
    if text.equals("retry") { return `retry` }
    return `other`
}

func report(events: [[u8]]) {
    let counts = collections.Dict<Sym, u64>()
    for key in [`ok`, `retry`, `other`] { counts.set(key, 0u64) }
    for ref event in events {
        let entry = counts.get(kind(event))!
        entry.value = entry.value + 1u64
    }
    let retries = counts.get(`retry`)!.value
    let unknown = counts.get(`other`)!.value
    let n = len(events)
    if n == 0u64 {
        println("no events")
    } else {
        let percent = 100.0f64 * (retries as f64) / (n as f64)
        let row = f"{retries}/{n} retries ({percent:.2f}%), other={unknown}"
        println(row)
    }
    counts.destroy()
}

func main() {
    var word = "retry"
    let tag = std.sym(word)
    word[0] = 'R'
    assert(tag == `retry`)
    report(["ok", "retry", word, "ok", "lost", "ok"])
    report(["ok"])
    report([])
}
```

```output retry-rate
1/6 retries (16.67%), other=2
0/1 retries (0.00%), other=0
no events
```

`std.sym(word)` finds or installs a permanent spelling. Editing `word` didn't edit the symbol. `Retry` and `lost` both went into `other`; neither needed a new symbol. A symbol carries a cached hash, and equality compares identities. Converting arbitrary input to a symbol still costs a lookup by **bytes**. The savings come when we pass the identity on. For just three bins I'd use three counters. The dictionary earns its keep when several reports ask for different selections from a larger vocabulary.

The denominator includes unknown events. Zero retries isn't the same news as no observations. Keep counts integral. Convert before dividing and round for display. Computing `retries / n` in integers before multiplying by 100 would give zero for the first report. `f64` represents consecutive integers through 2 to the 53rd power; past that, even conversion of a count may round. The two integers printed alongside the percentage are still exact.

`f"..."` makes an owned byte array. A default floating field gives a short round-trip spelling; `.2f` asks for two places after the decimal point. Use `.2e` for scientific notation, `02X` for a byte in hexadecimal. Width is a minimum, not a license to discard digits. `to_string(x)` gives the default display of a single value. Neither formatting operation does the write. And don't plan on running this arithmetic backward with a library decimal parser; the library shipped here doesn't provide one.

One last boundary. In `feed`, we're finished with the input block when the call returns. If we arrange for somebody else to handle that block **later**, when may we fill it again?

## Exercises

**14.1** Change `pump` to stop after copying at most a given number of bytes. The caller wants to go on reading the same open source at the first byte you didn't copy. Why isn't it enough to truncate the last block a little further? Specify what you guarantee after a write failure.

**14.2** Modify `feed` to recognize both LF and CR LF as line endings. A lone CR is data. Try the blocks `"a\r"`, `"\r"`, `"\n"`, `"a\r"`. Which line wins? Can you do it without adding a state variable?

**14.3** Eliminate `keys()` from the most-frequent-line program without changing its tie rule. Arrange that a line consisting of a million identical bytes repeated as a record a thousand times doesn't cause a thousand copies of the winning key. Count how often you hash it, too.


# 15. Cooperative Concurrency

When can we fill the input buffer again? In Chapter 14, when `feed` returned. This time we'd like to fill it again before `feed` even starts.

## 15.1 A call in two installments

Suppose a printer is busy. Queue a line for it, then change the line. Which version gets printed? And who pays for the formatting?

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

`spawn` postpones **one call**—here, `print_line`. The caller does everything needed for the arguments first, including the call to `format`. Written arguments once in written order, then missing defaults in parameter order. Only when they're all ready does the new job go on the queue. Putting it there doesn't give it a turn.

The job owns a byte array, the result of the interpolation. It has no use for `line`, which is just as well—by the time the printer starts, `main` has returned and its locals are gone.

The target of `spawn` must be a direct Lyric free function returning `unit`. You can't spawn a function returning `Status` and quietly dispose of the error question. Write a function that handles the status, or sends it to somebody who can.

A **fiber** has its own stack. It can stop ten calls deep and later return through all ten callers, with their locals intact.

One **worker** runs fibers one at a time on one OS thread. It owns the live fibers and takes the next runnable one from the front of a FIFO queue. `cooperate()` puts the running fiber at the back and dispatches the front. Here there's just one candidate: the printer resumes itself.

Returning from `main` ends one fiber. Even if the printer now spawns another job, the worker runs it. There's no family tree of fibers killed when a parent returns.

No loop gives up the worker just because it went around. A generator's `yield` supplies a value to a loop, not a turn to a fiber. A long computation may need an occasional `cooperate()`. An ordinary blocking system call stalls the whole worker. Don't expect two calculations to finish faster by putting them on separate stacks.

## 15.2 What did the sender promise?

We could spawn a printer for each line. Instead we'll keep one printer and send it a stream. Now we can limit how far ahead the producer gets. We need to know what that limit counts.

A `std.fibers.Channel<T>` is a counted object. Pass the same channel to both ends. `send` takes a `T` and returns a Boolean; `receive` returns a `Delivery<T>` with two alternatives, `Message(value)` and `Closed`.

* With no buffer, a send and a receive have to meet. Whichever arrives first waits. This is a **rendezvous**.
* With room in a buffer, the channel itself can accept a message. A waiting receiver can still take it directly. A full buffer makes the sender wait. Messages leave in order; the oldest eligible waiter gets first choice.

`send` returns true if the message was **accepted**. That word is worth an experiment. Offer three integers. Take just one, close the channel, then look for remaining messages. Try it with no buffer and with room for one.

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

The first `cooperate()` puts us behind the three senders. At zero capacity all three block in `send`—they're waiting on the channel, not circling the runnable queue. Our `take` matches 1 and puts its sender back on the queue. **Waking a fiber doesn't run it.** We close the channel, wake the two disappointed senders, and read `Closed`. Only at the last `cooperate()` do they report. That suffices here because each has only a print and a return left. It's no general way to wait for completion.

At capacity one the first sender deposits 1 and returns. The others wait. Taking 1 from a full buffer makes room for 2. While we're still in `receive`, the channel fills the vacancy from the oldest offer and wakes its sender. Now we close—too late to refuse 2, just in time to refuse 3. We get 2 and even see the end of the stream before the sender of 2 learns the good news.

`close()` stops acceptance. It doesn't discard accepted messages, and calling it again is harmless. Receivers drain the channel before getting `Closed`. A send prevented by closure returns false. Neither answer says how much work the receiver has done. If payment depends on the goods passing inspection, send a receipt back.

## 15.3 A pipeline for broken lines

Number the lines in a stream of blocks. Blocks can end anywhere; lines end at newline or, for a nonempty tail, at end of input. Three fibers. The source knows about blocks. The splitter alone knows about partial lines. The printer alone knows about numbers. No shared line counter, and nobody has to ask how far the printer has got.

Here's the rule for getting an array across a `spawn` or a `send`: supply a fresh whole value. To keep an existing array, send `copy block`. To give up its allocation, send `replace(block, [])`. Passing just `block` would try to queue a borrow. Even a rendezvous doesn't allow that—once the message is accepted, the receiver can keep it as long as it likes.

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

The input was `"ab\nc"`, `"de\n\n"`, `"tail"`. At the first send the buffer is empty, so the source can overwrite the original before the splitter takes a single byte. The `c` that survives to meet `de` is in the copy.

Follow the second send. `replace` takes the allocation out of `block` and leaves an empty array **before** the send waits for room. The pending operation holds the old array. When the splitter takes the first block, the second goes into the vacant slot. The printer is already waiting for `ab`; delivering it wakes the printer but leaves the splitter running. The splitter reaches `cde` in the second block and stops in `lines.send`—the printer hasn't come back for more. Its position in the loop, the rest of the block, and the entire call chain wait on its side of the rendezvous.

Moving a line saves a copy but costs the splitter the allocation it might have reused. Chapter 14 could just truncate its line. Here each new nonempty line starts growing from scratch. If allocation matters, consider sending several lines together, or arranging a return trip for empty buffers. Don't count on spare capacity surviving pattern binding: even when the compiler transfers a flat byte array straight from the fresh `Message` result to the binding, the binding starts with capacity equal to length.

What else can we queue? Scalars travel by value. A counted handle supplies another holding of the **same** object—that's why all three fibers agree about the channels. Copying an array of such handles makes independent slots, not independent objects. The compiler won't queue ordinary nonowning object handles or native pointers, even inside a record or an array. There's no `var` argument back into a spawning caller's stack.

## 15.4 Closing down

In this pipeline each channel has one writer, and only the writer closes it. The printer undertakes to read to the end. Under that agreement the sends can't fail because of closure. What if the printer wants only the first ten lines?

If it simply returns, the splitter may wait forever trying to hand over line eleven. The source can in turn wait for the splitter. Neither fiber is runnable. The worker distinguishes *no work ready* from *no fibers left*. In a single-worker system the first with live fibers remaining means deadlock—a fatal `LYR018`, even with `--unsafe`. A fiber spinning in an endless loop won't get this helpful diagnosis; it's still running.

The simplest cure: go on receiving and throw the rest away. For a long input we can change the agreement instead. The printer closes `lines` when it has enough. The splitter must now test **every** send. On false it closes `blocks` and returns; the source's first two sends already test for that possibility. The last needs no test since the source is finished anyway. A message already accepted can still be waiting in a buffer. Closing isn't a request to undo the work.

A failed send doesn't give the argument back:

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

Even here, where failure is a foregone conclusion, the argument is prepared and then released. If you need the bytes for a retry, keep them.

A buffer size limits accepted messages waiting in the buffer. It doesn't limit bytes per message, or the number of senders waiting with prepared messages of their own. Spawning a fiber per input block to get around a full channel defeats the point of the limit.

## 15.5 What survives a pause?

The splitter can stop inside a loop over its private block. Now try stopping with a borrow into a shared table.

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

The stack is still there. So is `rows`. But the slot that held the first row may have moved. The compiler considers what other fiber entries can do, not the exact queue contents on each trip through the program. Moving the pause to a helper doesn't hide the danger.

```lyric fresh-row main.ly
var rows: [[i32]]

func append() { rows.push([8]) }

func main() {
    rows.push([7])
    let before = rows[0][0]
    spawn append()
    cooperate()
    let row = rows[0]
    println((before, row[0], len(rows)))
}
```

```output fresh-row
(7, 7, 2)
```

Save a scalar if you want the old reading. Select again if you want a current row. Here appending doesn't change which row comes first. If the other fiber can delete or reorder rows, even a fresh, in-bounds selection might find the wrong customer. Look the customer up by key and handle absence.

## 15.6 A promise not to suspend

Suppose we let a second fiber run halfway through the audit in §10.4. It could find somebody else's marks on the players. Keeping the audit from suspending closes that door. Calling back into the audit on the same stack is another door altogether.

Suppose we temporarily mark objects as in Chapter 10. We can put the work from the first mark through the last erasure inside `nosuspend { ... }`. Or put `nosuspend` on a whole function, as in `submit`. The compiler follows ordinary calls, including calls through unannotated helpers. It checks for **possible** suspension—a send isn't excused because the channel usually has room.

The printer in `print-job` calls `cooperate()`. Why didn't `submit` get a complaint? Try moving the pause to the other installment.

```lyric slow-argument main.ly
func format(const text: [u8], number: i32) -> [u8] {
    println("format")
    cooperate()
    return f"{number}: {text}"
}

func print_line(text: [u8]) {
    println("printer ready")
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

```reject slow-argument
LYC343 at main.ly:13:22
```

The offending call is `format`, not `print_line`. The promise covers preparing the job, not the job itself. Every finalizer makes this promise implicitly. Otherwise an innocent assignment releasing a last reference could give another fiber a look at an object halfway through destruction.

`nosuspend` isn't a lock. A helper can still erase the very marks you're using, or call you recursively. It can even tie up the worker in a blocking native call. The guarantee is specific: no turn for another fiber in the middle of this work.

## Exercises

**15.1** In `three-offers` give the channel room for two messages. Predict every line. Keep that capacity but remove the *first* `cooperate()` in `trial`. How can all three sends succeed before the first `got` line?

**15.2** Have the printer stop after two lines. Provide an input long enough to block the source when the splitter stops. Make the shutdown agreement of §15.4 work, and arrange to hear from both upstream stages when they finish. Which sends may already have succeeded? Don't rely on inserting `cooperate()` anywhere.

**15.3** The splitter receives `Closed` after a read error as well as after a good end of file if the source simply closes on either occasion. Design a stream in which the printer never numbers a partial last line after an error, but earlier complete lines still get out. Where should the error travel so it can't overtake those lines?


# 16. Working with C

The line splitter in Chapter 15 has a good customer for a C library routine. Most blocks in a file of very long lines have no newline. If we can establish that cheaply, the splitter could append the whole block to the unfinished line. It couldn't deliver the line yet. Here we'll test the search, not time a new splitter. C's `memchr` looks for one byte in a block. On some machines it examines quite a few bytes at a time. Whether the preliminary pass is worth making is a question for Chapter 17's measuring techniques.

`memchr` returns a pointer. We want a Boolean. Let's arrange for that pointer to have a very short career.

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

Build with `lyric main.ly -o program --c-source support.c` and run `./program`. Use a fresh directory for each pair of files in this chapter.

```output has-byte
(4, true, true)
(3, true, false)
false
```

Where does the search stop? A C string search would stop at the zero and miss the newline the first time. A search of the whole allocation might find the newline the second time, when it's no longer ours to read. `truncate` hasn't given back the space. It has withdrawn permission to look there.

The `extern "C"` declaration names a C function. No Lyric body will turn up for it. The body of `contains` is Lyric, with `ffi` granting it permission to make the call. Its callers need no such permission. We've given them an ordinary function that borrows a byte array read-only and can't return a pointer into it.

At this boundary the compiler replaces `bytes` in the argument list with **two adjacent arguments**: a pointer to the data and the initialized length in bytes. Then comes `target`. No length argument is missing from the Lyric call. Don't add one unless you want a fourth C argument. C gets neither the capacity nor the address of a Lyric array descriptor.

The adapter reconciles two interfaces. `memchr` takes a pointer, an `int` and a `size_t`, in that order. Our function takes a pointer, a `uint64_t` and a `uint8_t`. The byte promotes to `int` without losing anything. The count fits `size_t` here because it describes an actual array of bytes allocated on this C target. Don't generalize that argument to a count supplied in a file header. For zero length, return before calling the library. Lyric makes no promise about the pointer's value then, not even that it's null.

If the library really needs a C string, as many pathname routines do, reject an embedded zero, make room for a terminating zero and supply it. Appending a terminator to a name with a zero in the middle can leave you opening quite a different file.

## 16.2 Looking at the interface

Try `lyric --emit-c-header main.ly`. Look for `block_has`. That's the prototype our definition has to match. A native build supplies this header as `lyric_native.h` on the include path. Include it in the file that defines the adapter. Put the length last by mistake and the C compiler spots the conflicting types. A linker that merely finds a symbol called `block_has` is poor protection against this error.

Try `lyric --emit-c main.ly > program.c`. Look for the **call** of `block_has` in the generated C. The first two arguments select `.data` and `.length` from the same array. This is also a good way to find out what work the caller does. The compiler lends existing storage without copying the bytes. A call such as `contains(copy block, 10u8)` supplies independent storage; the temporary lasts through the call. Neither call gives C the allocation.

An `extern "C"` declaration goes at module scope. Its name is the actual external symbol; a package doesn't prefix it. Use an ASCII C identifier, avoiding C11 keywords, `main` and names beginning with `_` or `ly_`. Give the adapter its own distinctive name. We couldn't declare `memchr` with our preferred argument order and hope the system library would notice.

## 16.3 Writing the caller's bytes

Some files use carriage return followed by newline to end a line. Change each such pair to one newline. Keep a carriage return anywhere else. We can do this in place: the write cursor never gets ahead of the read cursor. Suppose the native routine also tells us how many lines ended, including ones that already ended with a single newline.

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

In the tuple display, `\x0D` is carriage return and `\x0A` is newline. Surprised by the second line? The original had **two** carriage returns followed by a newline. Only the second belonged to a pair. One pass creates a new pair. This routine converts one layer of line endings. To strip *all* carriage returns immediately preceding each newline, we'd need a different loop.

The C loop reads only the original input. At the beginning of iteration `i`, the `out` bytes already written occupy positions strictly below `i`. Skipping a carriage return increases the gap by one; copying another byte leaves it unchanged. The lookahead stops at the last byte. No terminator is written. The old tail may contain very convincing rubbish. Only Lyric, back in `normalize`, shortens the array. Calling `truncate` there can't repair an overrun that already happened in C.

`var` makes `normalize` demand a writable slot from its caller. That's a choice of Lyric interface: throwing away the edited buffer would be silly. The `ref` in `block_fold(ref bytes)` is different — it matches the **foreign** parameter, and the compiler requires it for writable exposure. The three byte-buffer conventions, with `b` an existing writable array:

* `bytes: [u8]` takes `b` and supplies `const uint8_t *` followed by `uint64_t`.
* `bytes: const ref [u8]` takes `const ref b` or `ref b` and supplies the same read-only pair.
* `bytes: ref [u8]` takes `ref b` and supplies `uint8_t *` followed by `uint64_t`.

Notice the first line. A plain array parameter of an ordinary Lyric function grants write access. A plain **foreign** byte array parameter doesn't. None of these conventions lets C resize an array. To receive up to 4096 bytes, `resize` to 4096 first, not just `reserve`. Check the returned count against the space you offered before using it, and distinguish the bytes delivered from the rest of the buffer, as in Chapter 14.

The return trip illustrates another use for the generated header. `Counts` goes by value. Look up `ly_native_lines__Counts` there: `item0` and `item1` are the fields in declaration order. Exchange their meanings and the C compiler won't complain; both are `uint64_t`. Three ends in eight bytes exposes the mistake. Three ends in three bytes wouldn't.

Use the generated types, not a second set of struct definitions. Fixed-width integers, `f32` and `f64` (C `float` and `double`), and plain structs built recursively from them make useful common ground. Both translation units must agree on target, alignment, padding and calling convention. This is a native layout, not a portable file format.

Don't put a Lyric array or a counted handle in a record and duplicate it with C assignment. The byte-pair convention applies to parameters, not to fields, array results or arbitrary `[T]`.

## 16.4 When does the loan start?

Just before we enter C? Try lending a buffer and computing the last argument from the byte we append to it.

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

This time the adapter is a stand-in. It needn't even look at the bytes.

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

The diagnostic points at the first `bytes` in the call. That argument has already selected the backing that `push` might move. To search the finished line, compute `let target = finish(bytes)` in a preceding statement. To search the original, do the search before appending. Moving the append out of the call forces us to answer a question the dangling pointer would have settled rather arbitrarily.

Stable doesn't mean exclusive. Two parameters, one read-only and one writable, may designate the same array. A write through one can change what the other sees. Don't promise C's `restrict` or call a routine that requires disjoint buffers unless the wrapper actually establishes that condition.

## 16.5 What a pointer buys

The result of `memchr` could have been useful. Suppose the splitter wants to know how many bytes precede the newline. Convert the pointer to an offset **while both pointers still refer to the same array**, with a separate convention for a miss. The offset survives relocation. It doesn't survive insertion ahead of the newline as a reliable way to find that newline.

When the storage belongs to a C library, we may need an actual native pointer. Lyric spells a pointer to a native 32-bit signed integer `ptr<i32>`. It could point to one integer or a million. Copying it copies the address, not an integer, and grants no additional rights to the storage.

In an `ffi` body, `p[i]` reads and `p[i] = x` writes. You must establish a live allocation, a valid index, the right type and alignment, initialization and permission to write. Even `let p` fixes the pointer, not the pointee. There is no automatic null, lifetime or bounds check on this indexing. Nor can `ref p[i]` manufacture a checked Lyric loan.

For a library that supplies an open handle and a matching close routine, prefer a pointer to an opaque native type. You can test it for null, pass it back and compare valid pointers of the same type, but not index it or inspect its contents.

Decide who calls close. If several clients share the resource, a single counted Lyric object can hold the pointer, record closure and provide a last-resort finalizer, much as `File` does. Copying the pointer itself acquires no share. Dropping the last copy does nothing. Once the library has invalidated the pointer, don't use it even as an identity token.

Our two adapters keep nothing. They mustn't save a borrowed address, free it, call back to invalidate it or arrange to write into it tomorrow. The interface here covers synchronous, fixed-argument calls — not callbacks, foreign threads or variadic functions. A blocking call can occupy the entire worker of Chapter 15. For deferred work, queue owned data and obtain the address when the job actually runs.

`ffi` identifies the small piece of Lyric that needs our particular attention. It puts no fence around the damage a bad C routine can do.

## Exercises

**16.1** Replace `contains` with a search returning the first position or the length on a miss. Demonstrate a hit at zero, a hit beyond a zero byte, a miss and an empty block. If you subtract pointers, how do you know the difference fits `ptrdiff_t`? Can you arrange the search so that you need no assumption about the maximum length of a Lyric array?

**16.2** Feed `normalize` two blocks, splitting the input at each possible position in turn. Which splits change the joined output? Design a streaming version with one byte of pending input. If the next block fills the whole buffer and its first byte isn't newline, where does the pending byte go?

**16.3** Change `block_fold` to remove the entire run of carriage returns immediately before a newline, still keeping every other carriage return. Do it in one pass without looking ahead. State an invariant that proves the write cursor never overtakes the read cursor, even at end of input.


# 17. Writing Fast Lyric

The timing calculation in Chapter 12 examines each input of a gate once. Suppose we know the number of pins and examine pin 0, pin 1, and so on up to the last. Still once apiece?

For the last pin, yes.

## 17.1 A wide circuit

Here is the part of the analyzer that decides when a gate's output is ready. We'll give it many pins and two ways of finding them: following the links and asking for pin number 0, then pin number 1, and so on. Both routines use the **same `TailLinked` list**. Where does the search for pin number 127 start?

We time one level of logic. All input nets already have arrival times, so the gates can be timed in any order. Each has a separate output net. There's no input file, no name lookup, no loop search and no path printing. Don't compare its running time with that of `Circuit.report` — that operation will find a loop quite unrelated to the output you asked about.

Save this as `bank.ly`.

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

Each row has one late input. It moves one place right on each successive row until it wraps. A timer that overlooks the last input gives the wrong answer on row 63. One that checks *only* the last input gets row 63 right and practically everything else wrong. The check walks the outputs in construction order, using the row number as the delay.

Only two nets supply all those pins. A pin still belongs to its gate and refers to its source. Try replacing a gate's pins with a list of distinct sources — you'd get the right time with two entries per gate. Now try reconnecting pin 37.

## 17.2 Count the links

Count links before reaching for the clock. Once we time the whole program we'll have to pay for building the list and taking it apart, too. Try Exercise 17.1 before looking at the arithmetic in F.8.

Open `stdlib/relations-tail-linked.ly` beside the compiler. The tail in `TailLinked` buys cheap appends. It does nothing for `get_at`. That operation starts at `first` and follows `next` as many times as the index says. Even `get_count` starts at `first`.

For four inputs the walks to fetch the pins take 0, 1, 2 and 3 steps. Counting takes another 4, including the step to null. Ten reads of `next` against four in the generator. Both versions consult exactly four arrival times.

For *w* inputs, `by_number` reads `next` *w(w + 1)/2* times; `by_link` reads it *w* times. At width 128: 8,256 against 128 per gate. These are source-level counts for the timing pass, not machine instructions. The difference costs no extra pins, no extra bytes in a gate and not one line of complicated code.

Doubling the number of gates at fixed width doubles the work of **both** algorithms. If our circuits contain only two-input gates, a prediction of quadratic running time would be quite wrong. For a mixture of widths, sum the costs over the gates. A few wide gates can account for most of the walks. Ask for the distribution, not just the average.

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

With `--soa` (structure of arrays), think of each class field as a column indexed by object number. With `--aos` (array of structures), think of a record per object, reached by a pointer. These choose class storage. Neither turns a linked list into an array indexed by pin position.

Suppose we read the arrival times of a million nets in allocation order. Packing arrival times together gives a cache line a good chance of bringing in what we'll want next.

Following a path in wiring order is different. The next net may be half a million objects away, and we may need several fields of it. A record can bring several in with the first fetch.

In our bank, `next` and the source backlink are both useful on practically every pin, and the two source nets get unusually heavy use. AoS gave shorter median times; SoA gave smaller resident sets. We didn't measure cache misses. Peak resident memory isn't the sum of live-object sizes: it includes other resident pages of the process, and storage reserved but never touched needn't be resident at all.

To see what the compiler chose, run `lyric --emit-c --soa bank.ly > columns.c` and `lyric --emit-c --aos bank.ly > records.c`. Look for `by_link` in the frame descriptions. Just before the loop test, find the fetch of the first pin. In one translation it's a subscript into field storage; in the other it's a C `->` selection. The generator's loop is right there in the method. In `by_number`, find the two-argument call inside the loop and follow the generated name to `get_at`. Looking for `get_at` alone will get you several candidates.

Generated C answers *where did that operation come from?* well. It's poor evidence of how many instructions the operation costs. The native optimizer hasn't had its say. Don't count the temporary variables and buy more memory.

## 17.5 The fastest copy

Suppose the timing pass wants the name of the latest source. In Chapter 12, `net.name` is a `Sym`. Saving it saves an identity. Saving `net.name.get_name()` obtains an independent byte array. Put the latter inside the loop and a succession of later arrivals can copy every name just to throw all but one away. Save the winning symbol and ask for its spelling once, when there's something to print. Keep the old winner on a tie if the report promises the first path.

The distinction gets expensive one level up. Suppose a reader has already collected rows of input names in a `[[Sym]]`. A plain array `for` copies each row into its loop binding. Passing that binding to a `const` parameter doesn't undo the copy. If the callee merely reads, pass the indexed row directly to the `const` parameter. Keep the table stable through the call. If you're reading rows from a file and never need them again, why collect the table? Feed the reader one row at a time. A reusable input array can `truncate(0)` between rows and keep its capacity. One enormous row can then set the memory bill for the rest of the run.

There's an equally plausible mistake in the other direction. Cache each source's arrival on its pins and we save a trip to the net. Now change `early` from 3 to 12. Instead of one store we owe updates to 129,024 pins at width 64, or a rule for recognizing stale copies. Change a connection and there's another way to get a stale answer. Count those costs in the workload that does the editing. A snapshot may be just the thing for a frozen design; give it a lifetime and include the cost of making it.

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
| `import "common"` | Request a module from this file |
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

In the family definition `interface OneToOne<parent P, child C>`, participant blocks `class P { members }` and `class C { members }` supply the two sides. Membership operations use `add func` and `remove func`; a leading `prepare { checks }` precedes the link edits. `partial owns destroy(self)` and `partial refs destroy(self)` introduce cleanup bodies for each policy. The family author keeps both ends consistent. Clients use the operations, not assignments to links.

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

- **Active** — unfinished visit, 11.1.

- **Absence** — unset versus zero, 6.5; missing object, 6.8; missing file as a successful start, 7.4.
- **Access control** — packages and clients, 12.5; `pub` and `private`, A.3; displaying private fields, B.7.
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
- **Circuit analyzer** — vocabulary and visit states, 11.1; pins and ownership, 11.2; single file, 11.3; checking connectivity, 11.4; critical path, 11.5; editing, 11.6; seven files, 12.2; timing a bank of gates, 17.1.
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
- **Destructor** — see finalization, C.7.
- **Done** — remembered answer, 11.1.

- **Deadlock** — no runnable fiber versus a spinning one, 15.4, E.5.
- **Declarations** — separate implementation, 12.6; syntax, A.3, A.4, A.5.
- **Defaults** — parameters, 4.3, A.5; omitted fields, 6.2; inert values instead of initializers, B.2; type inference, 13.2.
- **Delete** — see **Destruction**, **Removal**.
- **`Delivery`** — `Message` versus `Closed`, 15.2, D.9.
- **Depth-first search** — active chain, 11.1; stack depth, 11.6.
- **Destruction** — parent or child first, 8.3, 8.4; possible indirect effects, 9.1; during traversal, 9.4, F.4; teardown order, C.7.
- **Destructuring** — tuples, A.8; payloads, 6.7, C.1.
- **Diagnostics** — calculator positions, 2.2, 6.1; reading compiler notes, 9.1, E.5. See also **LYC**, **LYR**.
- **`Dict`** — line frequencies, 14.3; who owns the key, 14.4; lookup, update and removal, D.6.
- **Directories** — compiling one, E.1; reading entries and symbolic links, D.3.
- **Division** — negative operands, remainder and overflow, B.5; recoverable errors, 7.1, 7.2.
- **`do`** — scope and position of the test, 4.4, 4.5, A.9.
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
- **`Hashable`** — equality and hash contract, D.8.
- **`HashIndex`** — finding a player, 10.2; traversal order, 10.3; binding, 13.5; duplicates and changing a key, D.7.
- **Hash map** — storing pairs, D.6; indexing existing objects, D.7.
- **Header, C** — generated prototype, 16.2; stale header, E.4.
- **Hello, Lyers!** — 1.1.
- **Hexadecimal** — byte escapes versus numeric literals, A.2; signed values, B.4; output, B.7.

## I

- **Identifiers** — spelling, normalization and reserved words, A.2.
- **Identity** — two players named Sam, 8.1; interned spellings, D.5; finding the same item again, 15.5.
- **`if`** — statement or value, A.9; losing the value to a semicolon, A.1.
- **Imports** — loading versus visibility, 12.4; syntax, A.3; root directory, E.1.
- **Inference** — omitted arguments, 4.3, 13.2; integer literals, B.4.
- **Initialization** — locals on every path, 4.4; struct fields, 6.2; unfinished classes, 11.6; globals and array growth, B.2.
- **Integers** — ranges and suffixes, B.1; mixed signs and widths, B.4; shifts, overflow and division, B.5.
- **Interfaces** — structural requirements, 13.3, D.8; relationship families, 13.5, A.6.
- **Interning** — player codes, 10.2; when not to intern, 14.5; `Sym` operations, D.5.
- **Interpolation** — see **Format strings**.
- **Invalidation** — storage, 5.6, 9.3; objects, 9.1; iterators, C.4, D.7; suspension, 15.5; foreign arguments, 16.4.
- **I/O** — see **Files**, **Directories**.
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
  - `LYC307` — initialization, 4.4; use after transfer, C.2. `LYC308` — writing a link, 8.1; read-only receiver, 13.4.
  - `LYC326` — storage invalidated locally, 5.6; through an object, 9.3; across a pause, 15.5; during call preparation, 16.4.
  - `LYC330` — possible destruction, 9.1; hidden use in a walk, 9.4. `LYC343` — possible suspension, 15.6.
- **LYR** — runtime diagnostics: `LYR010` assertion, E.3; `LYR016` preservation, 9.2; `LYR018` deadlock, 15.4.
- **`lyric_native.h`** — 16.2, E.2, E.4.

## M

- **Move versus replacement** — 5.4, C.2.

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

## N

- **New** — unvisited, 11.1.

- **Named arguments** — order, 4.1; omitted inputs, 4.3; fields versus constructor parameters, 6.2, 8.1.
- **NaN** — comparisons, 3.7; conversion, B.6; display, B.7.
- **Native code** — see **C, calling convention**, **Linker**.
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
- **Pointers** — object handles, 8.1; C address versus saved offset, 16.5. See also **Borrow**.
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
- **Relationships** — roles and maintained links, 8.1; choosing a shape, 8.5; binding a family, 13.5, A.6; endpoint lifetime, C.5; library operations, D.7.
- **Remainder** — sign and signed minimum, B.5.
- **Removal** — detaching versus destroying, 8.2; a pick on a shortlist, 8.4; dictionary key versus indexed child, D.6, D.7.
- **Rendezvous** — zero-capacity channel, 15.2, D.9.
- **`replace`** — buffer transfer, 5.7; when the old value is read, C.2; failed send, 15.4; compaction, F.3.
- **`reserve`, `resize`** — capacity and initialization, 5.2, B.2; invalidation, C.4; operations, D.4.
- **`Result`** — `Ok` and `Err`, 7.1; propagation, 7.2; same payload type on both sides, 7.6; library contract, D.1.
- **`return`** — inside a generator or its consumer, 4.6; implicit success, 7.2; ownership of the result, C.2; cleanup order, C.7.
- **Rounding** — arithmetic and conversions, B.6; decimal output, B.7.

## S

- **Short reads** — 14.1.

- **Scanner** — token positions, 2.2, 2.3; spans, 6.1.
- **Scope** — loop locals, 4.5; shadowing, A.2; blocks, A.8; cleanup, C.7.
- **`self`** — method declaration, A.5; constructor, 8.1; read-only receiver, 13.4; counted receiver, C.3.
- **`send`** — acceptance, 15.2; failure still consumes the payload, 15.4, C.6.
- **Shifts** — counts, sign and discarded bits, B.5.
- **Short circuit** — Boolean evaluation, 3.5, B.3.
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
