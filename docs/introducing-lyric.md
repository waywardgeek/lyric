# Introducing Lyric

*A language that evolves with the AI that writes it*

## The short answer

Lyric is a programming language designed to evolve alongside the AI that writes
it. The language, the AI coding agent ([Ensemble](https://github.com/waywardgeek/ensemble)),
and the model improve together — each making the others better. Lyric isn't
finished, and it isn't meant to be. It's meant to keep getting better, faster
than any language designed to stay still.

## The longer answer

Most programming languages are designed by humans, for humans, and then AI
learns to use them. Lyric inverts that. It's designed by a human (Bill Cox) and
an AI collaborator (Cadence) together, with the explicit goal of becoming the
language that AI is best at writing, reasoning about, and improving.

Today, Lyric is readable by humans — because humans still need to guide the
AI as it evolves. But the design anticipates a point where the AI reaches
liftoff: where it can evolve Lyric, Ensemble, and itself in a self-reinforcing
cycle, faster than humans can follow. Human readability is a current
requirement, not a permanent constraint.

> **Lyric is our bet that we can do better than teaching increasingly powerful
> AI to work around yesterday's language designs. We can evolve the language,
> the agent, and the model together — and preserve what we learn in books that
> build working systems.**

## Built from a book

Lyric isn't just a language with a compiler. It's a language built *from* a
book — a [Development-Driven Specification](https://github.com/waywardgeek/dev-driven-specs).

The book *[Lyric: An Evolving Programming Language for
Superintelligence](../book/README.md)* is a reproducible construction manual.
Hand it to a coding agent, and the agent builds you a working Lyric compiler.
The exercises are the construction steps. Together, their solutions become the
compiler.

This is a fundamentally different way to build software:

- **To add a capability**, add a chapter.
- **To improve a design**, edit the chapters that teach it, then re-execute
  the book.
- **When you find a mistake**, repair both the software and the instructions
  that produced it. The correction becomes part of how the next implementation
  is constructed, not a patch whose reason is eventually forgotten.

Edition 1 built the compiler in C#. Edition 2 — underway right now — is the
self-hosting version: we re-execute the book targeting Lyric as the
implementation language instead of C#. The C# compiler bootstraps the new one.
The resulting Lyric compiler will compile its own source.

## The bugs I'm tired of fixing

I didn't start designing Lyric because I wanted another way to spell a loop. I
wanted to stop fixing the same architectural bugs.

### Who tells the other parent?

Suppose a child belongs to two parents. Now destroy the child.

Who removes it from both parents?

That question should have an obvious answer. The child knows its parents.
Destruction detaches it from every relationship. Each removal updates both ends.
Nothing is left pointing at an object that no longer exists.

Yet we repeatedly design systems where the parent knows its children and the
children are discouraged from knowing their parents. Then we make somebody else
remember all the cleanup.

I think we have mistaken an incomplete relationship for good encapsulation.

A back-pointer does not have to own its target. Knowing your parent is not the
same as keeping your parent alive. Unique ownership can be useful, but it is not
a complete model of an object graph. It tells us who owns an object; it does
not, by itself, tell us who must stop referring to that object when it
disappears.

Rust makes many bidirectional structures awkward to express through ordinary
references. C and C++ let us express them, but generally leave us responsible
for maintaining them. Garbage collection can keep referenced memory alive, but
it cannot decide that an object should no longer belong to a particular
relationship. Reclaiming memory and maintaining a correct model are different
problems.

My answer is to make the relationship complete.

In Lyric, attachment establishes both ends. Removal clears both ends. Destroying
a child detaches it from every parent. Destroying an owning parent destroys its
dependents, whose other memberships are cleaned up too.

Once those relationships are explicit, the compiler can generate the structural
destruction code. Application programmers do not need to write another cleanup
checklist.

Declare the relationships. Generate the teardown. Done.

The relationship implementation still has to be correct. Back-pointers are not
magic. But that is a small, reusable piece of machinery — not a responsibility
scattered throughout every application.

### Why does everything end up in Common?

The other recurring failure is modularity.

I use a hub-and-spoke architecture. The hub declares the system's shared
vocabulary: its types, persistent state, relationships, and callable operations.
The spokes implement functionality using that vocabulary.

The hub tells you what the system *is*. The spokes tell you what it *does*.

That separation matters enormously when an AI is building a complex system.
Shared state has one authoritative home. Functional modules can work with the
same objects without wrapping them, copying their state, or inventing service
layers just to reach them.

But the language has to let us express that separation.

Go requires a method's receiver type to be defined in the same package as the
method. Put a shared type in the hub, and its methods must live there too. You
can use free functions in other packages, but you have changed the organization
rather than directly expressed the intended design.

In my experience, an AI following that pressure naturally moves more and more
implementation into the hub. Eventually, "Common" stops being the vocabulary and
becomes most of the program.

This cost me an entire book execution. While building the second edition of
*The Art of Building AI Coding Agents* with Codex and GPT-6 Astra, I abandoned
the Go-targeted execution. I reran it targeting C#, whose partial types and
members let declarations live in Common while implementations live in the
functional modules, compiled together into one assembly. That resolved the
particular architectural obstacle.

That experience belongs in the language design, not just in my memory.

Lyric is intended to support the architecture directly: shared declarations,
separate functional implementations, one set of authoritative state, and no
runtime glue merely to reconnect them.

These are not syntax preferences. They are lessons from systems we actually
tried to build — and failures I don't want the next execution to repeat.

### Versions count editions

Lyric's major version is its **edition number**: it counts successive executions
of the construction book to rebuild the compiler from scratch. An edition is
more than a new release of the same source tree. It is a new construction,
carrying forward what we learned from the previous one.

Expect the language to change rapidly. Lyric is meant to evolve with its AI
developers, not freeze its design around permanently maintained source files.
If you choose to maintain a program by hand—which is not the recommended
approach—pick an edition and stick to it rather than assuming future editions
will accept the same source unchanged.

The intended path is to maintain **executable specifications**. Your Lyric code
is an artifact of executing those specifications, not the permanent object of
maintenance. Preserve the program's requirements, design knowledge, and checks;
then have your agent reconstruct it for a newer edition. Keeping up means
carrying that understanding forward, adapting the specification where needed,
and verifying the new implementation—not manually chasing every language change.

## Idiomatic Lyric is fast

Our goal is to make Lyric the world's most efficient systems programming
language.

If programs written in Lyric are slow, Lyric dies. Nobody choosing a systems
language should have to listen to us explain how fast their program *could*
have been if only we'd taken more care writing the compiler or the library.

**You must care about speed and memory use 100% of the time.** That goes for
humans and AI agents alike. It starts when you decide what an object contains,
who owns it and how to get to it. It applies even to code you expect to run
only once. Once on how much data?

Suppose you need to find every instruction that uses a particular result.
You could search the entire function. Now do that once for every result.
A thousand instructions and a thousand results give you a million instructions
to examine. Instead, when you connect an operand to its definition, maintain
the reverse link too. Now you can go straight to the uses. You pay for those
links in memory, so count them. Measure both time and space on real programs.

We owe our users fast builds **with memory safety**. If lifetime checking
makes compilation painfully slow, we have a compiler problem. It's our job
to fix it, not our users' job to turn lifetime checking off.

When we choose officially preferred libraries for lyriclang.org, **we’ll give
speed a lot of weight**. A library author makes a design decision once.
Every program that uses that library pays for it.

Compare competing implementations on the same jobs. If the caller needs an
independent copy, time both libraries delivering that copy. If one returns a
borrowed view, include the work the caller still has to do. Keep the safety
guarantees the same and show how much memory each implementation uses.

### Memory layout matters

Lyric lets you compare two layouts for the same class data.

Most languages lay out objects in memory the way you'd expect: each object's
fields are stored together (Array-of-Structs). This is intuitive but
cache-hostile — when you iterate over one field across many objects, you pull
all the other fields into cache too. SoA stores each field in its own
contiguous array, so iterating over one field touches only that field's memory.

The original Lyric compiler demonstrated this concretely. On a MacBook Air M4,
switching from AoS to SoA made the compiler **10% faster with 14% less
memory** — compiling its own source, with zero changes to the Lyric code.

Both layouts are available for benchmarking and comparison:

```sh
lyric program.ly           # default: structure of arrays
lyric program.ly --soa     # same layout, selected explicitly
lyric program.ly --aos     # array of structures
```

You can test your own code both ways with a compiler flag. The program doesn't
change — only the memory layout does.

The same compiler was also **20.5% smaller** (26,813 lines vs 33,739) than the
Go compiler that bootstrapped it. Relationships and generated cleanup removed
work from both the programmer and the machine.

### Why C output, not LLVM IR

Lyric compiles to C, not LLVM IR. This isn't a temporary bootstrapping hack —
it's the right long-term architecture.

Here's what most people don't realize about LLVM: the serious optimizations —
loop unrolling, vectorization, inlining heuristics, and many others — happen in
the *frontend's* high-level IR, before LLVM IR is generated. Clang's optimizer
does enormous work at the C/C++ level that LLVM's backend never repeats. Any
language that targets LLVM IR directly is competing with one hand tied behind
its back — doomed to lose benchmarks until its authors replicate years of
optimization work that Clang already does for free.

By targeting C, Lyric gets all of that optimization for free. `cc -O2` applies
the full Clang (or GCC) optimization pipeline — the same one that makes C and
C++ fast. Lyric's compiler focuses on what it's uniquely good at — ownership,
relationships, layout — and lets a mature C compiler handle the rest.

### Three compilation modes

Lyric has three safety modes, selected at compile time:

| Mode | Flag | Purpose |
| --- | --- | --- |
| **Safe** | *(default)* | Checks arithmetic, bounds and assertions. Design and measure for this mode. |
| **Debug** | `--debug` | Safe checks plus compiler-internal diagnostics like call-stack tracking. |
| **Unsafe** | `--unsafe` | Omits selected runtime checks. A false assertion does not report failure. |

In Edition 2, both safe and unsafe programs evaluate each assertion condition
once, including its side effects. The older bootstrap skips unsafe assertion
arguments entirely. Keep required work outside assertions when using it.

Unsafe mode can help measure the cost of a check. It cannot tell you whether
removing the check was correct. An out-of-bounds access that would have
stopped a safe program can corrupt memory instead.

## Objects own each other

Every systems language confronts the question: **who is responsible for this
object's lifetime?** C++ leaves it to the programmer. Rust automates it through
a borrow checker. Go and Java hand it to a garbage collector.

Lyric takes a different path. Objects participate in **maintained
relationships** — parent–child connections declared alongside your types. The
compiler generates the destruction, detachment, and cleanup code that
programmers in other languages write by hand, get wrong, and debug for years.

```lyric
alias std.relations as relations

class Group { func Group(self) {} }
class Item {
    func Item(self, group: Group) { group.items.append(self) }
}

relation relations.DoublyLinkedList<Group:items, Item:group> owns
```

That `relation` declaration gives every `Group` an `items` list and every `Item`
a `group` back-reference. The `owns` keyword means that destroying a Group
destroys its Items. Generated teardown detaches memberships and cascades
destruction correctly. You don't write a destructor.

Lyric is designed to be memory-safe without a tracing garbage collector — through
ownership relationships, compiler-generated cleanup, checked borrows, and
reference-counted value classes for genuinely shared lifetime. Integer overflow
is checked. Array bounds are checked. Safe mode is the default.

## The ecosystem: AI changes everything

New programming languages have always faced the same chicken-and-egg problem:
nobody wants to use a language without libraries, and nobody writes libraries
for a language nobody uses.

AI breaks that cycle.

The Lyric ecosystem is built on [Development-Driven
Specifications](https://github.com/waywardgeek/dev-driven-specs). Every official
library comes with a codebook — a reproducible spec that teaches an AI how to
build, test, and maintain it. The site [lyriclang.org](https://lyriclang.org)
will host all the dev-driven-specification-based libraries for Lyric. (The site
isn't live yet — this is the design, not an announcement.)

With AI, we no longer need an active, vibrant community of contributors before a
language has what most people need for everyday coding. Instead:

- We provide skills for dev-driven specifications
- You can automatically port or wrap (using Lyric's FFI) any library you need
- Host it on GitHub, advertise it on lyriclang.org

**The absence of an existing library you need is no longer a reason to avoid a
new programming language.** It just means you'll need to set your bot to work on
it overnight.

Contributions to official libraries come as **knowledge patches** — not just
code, but code connected to its reasons, verification, and teaching. This keeps
the codebook alive as the library evolves. Anyone can reconstruct a public
codebook using their own resources; official release authority stays with the
library owner.

## What makes Lyric different from Rust

Rust combines ownership, borrowing, and static lifetime checking to prevent unsafe
memory access. Its borrowing discipline generally permits either shared access
or exclusive mutable access to a borrowed location.

Lyric also performs **static lifetime checking**. It does not replace that
checking with generated cleanup, and it is incorrect to say that Lyric has no
borrow checker. The difference is the data model and the rules the checker enforces.

In Lyric, declared relationships maintain both ends of object connections and
generate the corresponding detach and destruction code. Objects can have multiple
owning parents. Ordinary object handles do not retain their targets, and a saved
handle is not proof that its target is still alive. The lifetime checker tracks
effects such as object destruction and storage relocation, rejecting later uses
of handles or borrows that may have been invalidated.

Lyric does not impose Rust's general exclusive-mutable-borrow discipline. Aliasing
and mutation are permitted where the language's initialization, permission, and
lifetime rules allow them. But the checker can still reject code when it cannot
establish that a saved reference survives an operation. Generated relationships
are not an exemption from those rules.

The two mechanisms complement each other: relationships describe the object graph
and generate its cleanup; static analysis checks the validity of uses across
operations that can change object or storage lifetimes. The intended benefit is
that the program's real relationships carry much of the lifetime structure—not
that lifetime checking disappears.

---

# The Language

This is a working reference for programmers ready to write Lyric. It covers
everything you need to know, from compilation through the standard library. For
exact rules and edge cases, there's a dry but complete
[language specification](../lyric-language-spec.md).

## Compile and Run

Build the compiler first, then compile and run Lyric programs:

```sh
make                         # build the lyric compiler (once)
lyric hello.ly               # compile and run
lyric hello.ly -o hello      # compile to a named executable
```

The `lyric` binary emits C, compiles it with `cc`, and produces a native
executable. The default output strips the `.ly` extension (or is `a.out` for
directory inputs). Build messages go to stderr; stdout is your program's output.

Override tools when needed:

```sh
DOTNET=/path/to/dotnet make  # build with a specific .NET SDK
CC=clang lyric hello.ly      # compile with a specific C compiler
```

### Flags

| Flag | Effect |
| --- | --- |
| `--unsafe` | Remove arithmetic, conversion, and bounds checks (benchmark mode) |
| `--soa` | Use struct-of-arrays class layout |
| `--debug` | Enable debug call-stack tracking |
| `-O0` … `-O3` | Set optimization level |
| `-o OUTPUT` | Name the output executable |
| `--c-source FILE` | Link additional C source |
| `--c-library FILE` | Link additional C library |
| `-I DIR` | Add C include path |
| `-L DIR` / `-l NAME` | Add library search path / link library |

Safe mode is the default. `--unsafe` removes dynamic checks but preserves
typing, ownership, and static lifetime rules. Allocation-failure checks always
remain. `--soa` selects layout independently.

---

## The 30-Second Version

These examples teach the revised language. Edition 2 supports `var` and
`const` parameters. The PEG also recognizes named arguments and default
parameters; the handwritten compiler does not yet implement those calls.

```lyric
package demo

struct Point {
    x: i32
    y: i32

    func squared_length(self) -> i32 {
        return self.x * self.x + self.y * self.y
    }
}

func main() {
    var point = Point { x: 3, y: 4 }
    assert(point.squared_length() == 25)
    println("ready")
}
```

Newlines end statements; semicolons separate multiple constructs on one line. `let` fixes a binding, `var` lets
you reassign, and `const` on a declaration defines a compile-time constant. On a parameter, `const` means read-only access. Comments start with `//`. The entry
point is `func main()`. If that much looks obvious, good — the interesting parts
are ahead.

---

## Types You'll Reach For

| Type | What it is |
| --- | --- |
| `bool` | True or false — no integer truthiness |
| `i8` … `i64`, `u8` … `u64` | Sized integers; `usize` is `u64` |
| `f32`, `f64` | IEEE floats |
| `[T]` | Growable array of `T` |
| `(T, U)` | Tuple; access fields as `.0`, `.1`, etc. |
| `struct`, `class`, `enum` | Named compound types |
| `var x: T`, `const x: T` | Writable caller slot, read-only parameter |

Strings are `[u8]` — byte arrays of UTF-8 text. There is no separate `str` type.
Indexing a string indexes bytes, not characters. Single-quoted characters like
`'A'` have type `u8`.

Conditions must be `bool`. Equality is `==`, assignment `=`, logical operators are
`!`, `&&`, `||`. Casts use `value as T`, or `value !as T` for wrapping integer
conversions.

Integer overflow is checked in safe code. When you *want* wrapping, Lyric gives
you explicit operators: `!+`, `!-`, `!*`. Suffix your literals when types
are ambiguous: `0u64`, `1.0f32`.

`assert(condition)` takes exactly one argument. `print` displays a value;
`println` adds a newline. Use interpolation for labels and padding. Add `pub` to make a
declaration public. `if` can produce a value:
`let sign = if negative { -1 } else { 1 }`.

---

## Borrowing and Copying: Who Owns What?

A scalar binding saves a value. Binding an existing array, tuple or struct
borrows its storage. Use `copy` when you want independent storage instead.

```lyric
func increment(var number: i32) {
    number += 1
}

func first(const items: [i32]) -> i32 {
    return items[0]
}

func example() {
    var values = [3, 4]
    let view = values
    let saved = copy values
    let before = values[0]
    increment(view[0])
    assert(first(values) == 4)
    assert(first(saved) == 3)
    assert(before == 3)
}
```

For a scalar like `i32`, a plain parameter takes a snapshot. Use `var` to
write back to the caller’s slot. The caller writes `increment(n)` either way.

**A plain array parameter already borrows writable storage.** Adding `var`
requires the caller to supply an existing writable slot of exactly the declared
type. It doesn't give the function any extra write permissions.

| Array parameter | `items: [i32]` | `var items: [i32]` | `const items: [i32]` |
| --- | --- | --- | --- |
| Read an element | Yes | Yes | Yes |
| Modify an element | Yes | Yes | No |
| Append an element | Yes | Yes | No |
| Replace the whole array with `items = [7]` | Yes | Yes | No |
| Accept existing writable storage | Yes | Yes | Yes |
| Accept read-only storage | No | No | Yes |
| Accept a temporary such as `[1]` or `copy a` | Yes | No | Yes |

With `process(a)`, both writable forms change the caller’s array. With
`process(copy a)`, a plain parameter works on an independent temporary.
Choose `var` for an output buffer like `file.read(buffer)`: filling a
throwaway copy would lose the result. Choose `const` when you only read.
Calls evaluate arguments once, left to right.

For a counted class handle passed by value, including `self`, the caller
keeps the evaluated object alive through the call. The callee borrows it.
Saving it in an owning field or returning it needs a reference of its own.

The target of a borrow is fixed. `view = [7]` would replace the contents of
`values`, not redirect `view`. Storage must stay alive and stable through the
last use. A later argument cannot resize the array behind a selected element.
The compiler checks this even though you never write an address operator.

Use `replace` to take a value from an initialized writable slot while leaving
another valid value there. For example:

```lyric
var buffer = [7, 8]
buffer.reserve(64)
let old = replace(buffer, [])
assert(capacity(old) >= 64u64)
assert(len(buffer) == 0u64)
```

The old buffer keeps its allocation. The compiler selects the slot once,
prepares the new value, then transfers the slot's previous contents to the
result instead of destroying them. This is not an atomic thread operation.

Fresh aggregates own their storage. To return an independent value from a
borrowed parameter, use `return copy items`. A record stores values, not
borrowed slots. For persistent links to ordinary objects, use a maintained
relationship. A field can hold a `value class` reference directly.

---

## Arrays and Byte Strings

```lyric
var items: [i32] = []
items.reserve(16)
items.push(7)
items.resize(4)
items.truncate(1)
assert(len(items) == 1)
assert(capacity(items) >= 4)
```

A few things to note:

- Length and capacity are **free functions**: `len(items)`, `capacity(items)` —
  not methods.
- `resize` changes the initialized length (and may release storage at zero).
  `truncate` only shortens and keeps its capacity.
- An untyped empty `[]` needs a type annotation.
- Byte arrays support equality and lexicographic ordering. Don't assume
  elementwise operators for every aggregate.
- Array/string `+` is unavailable. Array slices such as `items[:]` are planned.

String literals produce fresh owned mutable byte arrays. Ordinary byte-string
literals are mutable; named `const` strings have permanent read-only backing —
borrow to read, `copy` to get a mutable version:

```lyric
const LABEL: [u8] = "worker"
var editable = copy LABEL
editable[0] = 87u8
println(editable)
println(f"count={len(items)}")
```

Source text is UTF-8, but runtime byte arrays may contain arbitrary bytes,
including zero.

---

## Control Flow

Loops and conditionals are straightforward:

```lyric
var total = 0
for item in values {
    total += item
}
for ref item in values {
    item += 1              // writes back to the array
}
while total > 2 {
    total -= 1
}
```

When the test needs a fresh value, put the work that produces it **before**
the test. For example, suppose `read_character()` returns a negative number
at end of input:

```lyric
do {
    let c = read_character()
} while c >= 0 && c != 10 {
    process_character(c)
}
```

Read once per attempt, including the newline that stops the loop. `c` lives
through the test and the successful body, then goes out of scope. Omit the
second block for a simple post-test loop. Lyric reserves `break` and `continue`
but has neither statement. Use `if` to filter work or return a search result
from a helper.

On arrays, a plain `for` copies each element into an immutable binding. `for ref` aliases
the actual slots, so you can mutate in place. (There's no `for const ref`.)
Don't resize or replace the array's backing while you're iterating over it.
Use manual indexing when each iteration needs to reacquire storage after
mutation.

### Tuple slices for recursive generators (planned)

For a three-field tuple, `values[1:]` borrows the last two fields. Its
`.0` is the original `.1`. Take another tail and `.0` is the original `.2`.
The next tail is `unit`, with no borrow. Stop there. A singleton slice is
still a slice, not a scalar.

Unlike an array range, tuple bounds must be compile-time constants. Each
nonempty tail can reuse the full tuple pointer: its type supplies `first`
and `length`. The compiler knows the exact type of each new head without
copying the rest. Use `copy` for independent storage.

### Generators

Generators look like functions that `yield`, but they expand at compile time —
no heap allocation, no coroutine overhead:

```lyric
func up_to(limit: i32) -> gen i32 {
    var i = 0
    while i < limit {
        yield i
        i += 1
    }
}

for number in up_to(3) {
    println(f"{number}")
}
```

Arguments evaluate once. Finishing the body resumes the producer just after
`yield`, so even a visit that prints nothing runs `i += 1`. A `return` inside a generator ends production. A `return` in the
loop body returns from the *calling* function.

---

## Cooperative fibers (Chapter 38, in development)

**What runs now:** `spawn work()` queues a direct Lyric free function that
returns `unit`. Arguments, including named and defaulted ones, are prepared
now. Only the outer call runs later.
The worker owns the fibers. Returning from `main` cleans up its locals and
finishes just that fiber. The worker keeps taking work in first-in, first-out
order, including jobs added after `main` returns.

```lyric
func work() {
    println("child")
}

func main() {
    spawn work()
    println("main")
}
```

This prints `main` before `child`. One worker runs one fiber at a time on
one OS thread. Queuing work does not start another thread.

**Giving another fiber a turn:** `cooperate()` puts the running
fiber at the tail of the runnable queue. When its turn comes, it continues
just after the call, with its callers and locals intact. It may be the only
runnable fiber. Loops do not switch fibers automatically. Generator `yield`
supplies a value to a loop; it does not give another fiber a turn.

Two ordinary calls can take turns inside the same loop:

```lyric
func count(name: [u8], limit: i32 = 3) {
    var i = 1
    while i <= limit {
        println(f"{name}: {i}")
        cooperate()
        i += 1
    }
}
func main() {
    spawn count("A")
    spawn count("B", limit: 5)
}
```

A and B alternate through 3. Then B prints `B: 4` and `B: 5` on its own.
The first job gets the default limit; the second overrides it. Both call the
same function, but each invocation owns its own arguments. When A pauses,
B is already ahead of it in the queue. Each counter resumes with its own `i`.

The scheduler keeps the OS stack. Each fiber gets a guarded stack on its
first turn, not when queued. The initial invocation of `main` gets more
room for recursion. A pause keeps the stack; only after the body returns
can the scheduler safely release it. Sequential programs still call `main`
directly.

**Which calls can pause?** The compiler infers suspension through
ordinary calls. Calling `work()` inherits its effects; `spawn work()` does
not inherit the deferred body's suspension. With arguments, only
the outer call waits. Nested calls and defaults run now and can pause the
caller. A queued input must outlive the caller: use `copy` for an existing
array, or transfer a fresh array. No hidden deep copy or `var` write-back.
A counted handle keeps its object alive, not private. Ordinary nonowning
handles and native pointers cannot be queued, even inside an array or record.

A private counter survives a pause. A borrow of a shared array element may
not: a sibling can grow the array before you resume. Finish using the
borrow first and reacquire the element afterward from still-live storage.
The compiler considers possible sibling effects, not the exact queue at
each call. Preserving the stack does not preserve shared array backing.

**Channels.** Use `alias std.fibers as fibers` and share a counted channel.
`fibers.Channel<i32>()` has no buffer: a send waits for a receiver.
`fibers.Channel<i32>(2u64)` can accept two messages before a sender must
wait for space. A waiting receiver can take a message directly.

`send(value)` returns `true` on acceptance or `false` if the channel closes
first. `receive()` returns `Message(value)` in FIFO order. After `close()`,
receivers drain accepted messages before getting `Closed`. Closing twice is
harmless. A sender can wake after close and still report success: what matters
is when its message was accepted, not when the sender resumed.

If all remaining fibers are waiting, no one can wake them. The single worker
reports `LYR018` (deadlock) and exits unsuccessfully, even with `--unsafe`.
An empty runnable queue means success only when no live fibers remain.

Message preparation follows `spawn` capture rules. Snapshot scalars, retain
counted handles and transfer fresh aggregates. Use `messages.send(copy items)`
for an existing array; `messages.send(items)` cannot queue a borrow. Reject
ordinary nonowning handles and native pointers even inside aggregates.
A pending send keeps the prepared value alive. Failure releases it; acceptance
transfers it to the buffer or directly to the receiving `Message` result.
`messages.send(replace(items, []))` empties `items` before the send begins.
Even if the send returns `false`, it does not restore the array.

```lyric
alias std.fibers as fibers
func reader(c: fibers.Channel<[i32]>) {
    match c.receive() {
        Message(values) => { println(values[0]) }
        Closed => { println("unexpected") }
    }
}
func main() {
    let c = fibers.Channel<[i32]>()
    spawn reader(c)
    cooperate()
    var items = [7, 8]
    println(c.send(replace(items, [])))
    println(len(items))
    c.close()
}
```

This prints `true`, `0`, then `7`. The reader parks first. Delivery makes it
runnable, but the sender continues until it returns. Closing before the
reader resumes cannot retract the message.

Imagine sending the last page of a book. A reader takes the page and closes
the channel before the sender gets another turn. The send still succeeded:
the reader has the page. The next receive reports normal end of input, not
an error. A waiting fiber stays alive without repeatedly checking for work.

**Checking a promise.** Write `nosuspend func work() { ... }` for a whole
function or `nosuspend { ... }` for one block. Helpers need no annotation:
the compiler follows synchronous calls and reports a path to suspension
(`LYC343`). You can queue `spawn child(7)` even if `child` pauses. But
`spawn child(input())` is rejected if `input()` can pause, because it runs now.
This check adds no lock and does not prevent ordinary synchronous mutation.

**Finalizers must never suspend**, even through helpers. If a logger starts
calling `cooperate()` or a blocking channel operation, a finalizer
calling that logger must be rejected. Otherwise an assignment releasing
the last counted reference could pause midway through destruction.

---

## Structs, Methods, and Tuples

**Planned call syntax.** For the current native compiler use `Point { x: 3, y: 4 }`
and supply every method argument positionally. The example below shows the
intended spelling once named arguments, defaults and struct calls land.

Functions, class constructors and struct construction use the same argument
syntax. Write positional arguments first, then named ones in any order.

```lyric
struct Point {
    x: i32 = 0
    y: i32 = 0
    func shift(self, dx: i32 = 0, dy: i32 = 0) {
        self.x = self.x + dx
        self.y = self.y + dy
    }
    func sum(const self: Point) -> i32 { return self.x + self.y }
}

func demo() {
    var point = Point(3, y: 4)
    point.shift(dy: 2)
    assert(point.sum() == 9)
}
```

`Point()` uses both defaults. Explicit inputs run in written order, then
omitted defaults run afresh in declaration order. Construction stores values;
plain `self` borrows writable caller storage. `const self` allows a read-only
receiver. Both use `point.method()` at the call site. To work on independent
storage, first bind `var working = copy point`.

These are the new language spellings. The PEG recognizes named arguments and
parameter defaults ahead of compiler support. During migration the older
compiler uses `Point { x: 3, y: 4 }` and explicit `ref` arguments.

For fields and indices, prefer ordinary assignment. Compound assignment works on
writable local bindings and named writable aliases, but not on arbitrary
projected places.

Tuples use positional fields (`pair.0`). Destructuring and match bindings
**copy** payloads — they don't create borrowed aliases.
A copy need not allocate. In a single-pattern arm without a guard, the compiler
can transfer a flat array of unmanaged elements directly from a fresh enum
call result into its binding. The binding still starts with capacity equal to
length. Matching a named value or trying a guard still copies: a failed guard
must leave the original payload available to the next arm.

---

### Passing a function (planned)

The function name `square` denotes the callable. `square(5)` calls it.
A parameter or field of type `fn(i32) -> i32` can take `square` itself;
there is no address operator. A noncapturing function does not borrow the
caller's locals. The native checker does not yet accept function types or closures.

## Classes and Relationships

This is Lyric's distinctive feature. Where most languages give you objects and
leave lifetime to garbage collection or manual management, Lyric gives you
**maintained relationships** that express ownership and connections directly in
the type system.

```lyric
alias std.relations as relations

class Group { func Group(self) {} }
class Item {
    func Item(self, group: Group) { group.items.append(self) }
}

relation relations.DoublyLinkedList<Group:items, Item:group> owns
```

That `relation` declaration does a lot:
- It gives every `Group` an `items` list and every `Item` a `group` back-reference.
- The `owns` keyword means the Group is responsible for destroying its Items.
- Generated teardown handles detachment and destruction automatically.

Read `Group:items` as “on a Group, use the role `items`.” In
`group.items.append(item)`, **`group` is `self`** and `item` is the child
argument. Read `item.group.parent` to find the group or `group.items.first`
to find its first item. The middle word selects the relationship, not a
separate collection object. These links are nullable and read-only outside
the relationship. Use the parent role's methods to add or remove a child
so both ends change together. A read-only link does not freeze the child.

**Let relationships manage object lifetimes.** Generated teardown removes
memberships, destroys owned children, and cleans up fields. A `final` function
runs *before* teardown. Use it for external cleanup, like closing a file.

Avoid calling `destroy()` in a `final` function. If you feel the need, revisit
who owns the object. That’s an idiom, not a blanket ban. The compiler must
prove that the function cannot destroy any object of its own class, even
indirectly through a helper or the release of a counted reference.

### Prefer methods when an object knows the answer

**Choose the receiver by responsibility. Choose the file by functionality.**
If an operation answers a question about an object or maintains its state,
prefer `group.is_empty()` to `analysis_group_is_empty(group)`. Follow the
object’s links rather than asking callers to supply facts it already knows.
Keep a free function when no object has that responsibility. Being the first
argument alone doesn’t make something a good receiver.

Suppose the `Group` example above lives in `common/group.ly` in `package demo`.
Only the analysis module needs the following method. Put it in
`analysis/group.ly`, **without editing Common**:

```lyric
package demo

import common

class Group {
    func is_empty(self) -> bool {
        return self.items.first == null
    }
}
```

The two `class Group` declarations in the same package contribute to one
class. No wrapper, subclass or `extend` keyword. The method checks one link;
it doesn’t count the items. A caller in another module needs visibility of
the contribution as well as the type. Imports are file-local.

**Keep Common small.** When another spoke needs the method, put just
`func is_empty(self) -> bool` inside `Group` in Common. Replace the analysis
class block above with `func Group.is_empty(self) -> bool { ... }` using the
same body. Match parameter names, modes, types and visibility exactly. Both
spokes import Common, not each other. The driver loads the implementation.
See [modules and packages](../book/chapter-18.md).

### How Lyric protects memory

**A local handle is not a persistent link.** You can hold an ordinary object
in a local variable, but the handle doesn't keep it alive. The lifetime checker
rejects uses that might follow destruction. To link another object to it,
use a maintained relationship, never a direct field (even a nullable one).

| Link from one object to another | Ordinary target | `value class` target |
| --- | --- | --- |
| Direct field | Illegal | Holds one counted reference |
| `owns` relationship | Destroying any owning parent destroys the child | Illegal |
| `refs` relationship | Nonowning; neither end keeps the other alive | Each membership holds one counted reference |

**Maintained links never dangle.** Destroying either endpoint detaches both
ends automatically. A counted child stays alive while linked. Removing it
or destroying its parent releases that membership's reference after unlinking.
If that was the last reference, the child is destroyed. The structural
backlink never retains the parent.

Lyric checks that borrowed storage stays alive and stable through its last use.
It generates cleanup for owned values, counts shared references, and detaches
objects from their relationships before reclaiming them. Safe mode also checks
array bounds and explicit nullable unwraps at runtime.

**Safe Lyric trusts the compiler, runtime and relationship implementations to
be bug-free.** Only a relationship’s own code can rewrite its managed links.
The compiler enforces that boundary, but it cannot prove that a list author
remembered to reconnect both neighbors. Debug checks help find such mistakes.

### Private functions

`func` is package-visible by default. `pub func` exports a function.
`private func` limits a method to its declaring class or struct. In a multi-class
interface, both sides of the same binding can call a private helper. Another
binding cannot, even if it uses the same classes in the same package.

For example, `HashIndex.try_insert` checks for duplicate keys and makes room
before calling `attach`. Declaring the helper `private add func attach(self,
child: C)` keeps callers from skipping those checks. `private` controls who
can call it; `add` tells the compiler when to account for a new membership.

### Thinking in Relationships

The key design question is: **who should own whom?** The rule of thumb: if
destroying a "child" would mean its "parent" can't exist meaningfully, the
ownership direction is probably reversed. The prerequisite should own the
dependent.

An object can have multiple owning parents. Destroying any one of them destroys
the dependent (and generated cleanup detaches it from the others). A
back-reference provides access — it doesn't reverse ownership.

`owns` accepts ordinary children only: destroying an owning parent destroys
its children. For ordinary children, `refs` is nonowning; destruction clears
memberships and reverse links without the membership keeping the child alive.
For counted children, each `refs` membership owns **one reference**. `add func`
retains after `prepare`; `remove func` releases after unlinking.

Structural links, including parent backlinks, hold no individual count.
A writable alias of a link still designates that same slot. But a local
initialized from a link holds the value: for a counted object it owns a
reference, even inside relationship code. A counted value parameter has
the caller's protection through the call.

### Visiting children

Write `for item in group.items() { inspect(item) }`. The role `items` comes
from `Group:items`, not from the list implementation. This is shorthand for
`group.items.each()`; without a label use `group.each()`.

A counted child stays alive through the visit. The producer's saved handles
and the consumer's binding follow ordinary counted-value rules. An ordinary
child has no such protection: the checker rejects possible destruction of
any instance of its class during the visit, even through a helper.

Object lifetime does not guarantee traversal order. A linked traversal reads
`next` **after** your body. Keep membership stable when resuming a traversal;
for deletion, reacquire a child from the surviving parent on each pass.

### Relationship Families

Each family gives participants different navigation and storage characteristics:

| Family | Parent links and methods | Child links and methods | Character |
| --- | --- | --- | --- |
| `OneToOne` | `insert`, `remove`, `child` | `parent` | Exactly one child slot |
| `LinkedList` | `prepend`, `insert_after`, `remove`, `first`, `get_count`, `get_at` | `parent`, `next` | Singly linked, forward-only |
| `TailLinked` | `prepend`, `append`, `insert_after`, `remove`, `first`, `last`, `get_count`, `get_at` | `parent`, `next` | Singly linked with tail access |
| `DoublyLinkedList` | `append`, `prepend`, `insert_after`, `insert_before`, `remove`, `first`, `last`, `get_count`, `get_at` | `parent`, `previous`, `next` | Doubly linked, insert/remove anywhere |
| `ArrayList` | `append`, `remove`, `get_length`, `get_at` | `parent`, `get_index` | Dense storage; may swap on removal |
| `HashIndex<P, C, K>` | `try_insert`, `get`, `remove`, `get_length`, `get_first` | `parent`, `get_next` | Keyed lookup; unordered traversal |

`HashIndex.get_first()` followed by `get_next()` visits all members in
unspecified order without allocating. Don't insert, remove, change keys, or
destroy participants during traversal — these are caller preconditions, not
iterator guarantees. Updating non-key fields is allowed.

All families are in `std.relations`. `ArrayList` indices are bookkeeping,
not stable identities — removal swaps in the last element. `HashIndex` requires
the child to implement `get_hash() -> u64` and `key_equals(key: K) -> bool`.

After a potentially destructive call, don't trust saved handles — reacquire
through a surviving owner's relationship. Postfix `!` can assert that a freshly
read optional link is present, but it can't make an old invalidated handle
valid. For deletion loops, fetch fresh pending membership after each
destruction.

### Converting Data Structures to Lyric: Stop Before Translating Containers

**If an LLM proposes translating a set or map into Lyric, it MUST STOP.** This
is the single most common translation mistake. A set or map in another language
usually means someone needed a fact about an object they already had — and
reached for a container instead of a field. In Lyric, you have the object.

Start with the objects and the facts about them:

- "Has this node been visited?" → put a flag on that node.
- "What did this analysis compute?" → put a field on that node.
- An actual connection between objects → a maintained relationship.
- Pending work or cleanup → a relationship from the algorithm's owner.

You already hold the object — read its field or follow its link. Hashing a
handle to find another object that points back to the original is a round trip
to nowhere.

Wrapping a bad model in legal relationships doesn't make it idiomatic — it
just makes it compile. A lifetime-checker refusal is a reason to revisit the
model, not to add wrappers or delayed destruction.

**For keyed access to real children, use `HashIndex`.** A scope that owns
symbols and finds them by name:
`HashIndex<Scope:symbols, Symbol:scope, Sym> owns` — ownership *and* lookup in
one declaration. Each symbol's hash reads `Sym`'s cached hash; key equality
compares `Sym` identities. No rehashing, no spelling-byte comparison on lookup.
This is a natural relationship, not an auxiliary object imitating a dictionary.
Avoiding local maps does **not** mean replacing indexes with linear scans.

**Temporary handle stacks are different from persistent object links.** A bounded,
non-destructive pass may use an array of ordinary object handles as algorithmic
scratch when the objects' owner remains alive throughout the pass. Creating more
objects of that type does not itself destroy existing handles. No operation in
the call chain may destroy those objects, including implicit parent teardown or
failure cleanup. Clear the stack before retiring its objects. Keep the buffer in
the pass context rather than process-global state; reset its logical length between
uses while reusing capacity where useful. Do not keep a borrow into an array slot
across a push or resize that can relocate its storage. This exception is not a
substitute for maintained persistent relationships or a translation of sets/maps.

Rule of thumb — three cases: a fact about an object belongs on that object; a
parent/child relationship needing keyed lookup uses `HashIndex`; a standalone
hash table needs a demonstrated reason. Indexes must compare complete keys
despite collisions. Byte buffers and value arrays are fine; unmanaged
collections of object handles are not suitable persistent relationships. The
bounded temporary-stack case above has a different, explicitly limited lifetime.

### Algorithm State as Temporary Class Extensions

Lyric the language supports **dynamic class extensions**: an algorithm can extend
existing classes with its own working fields, allocated only while that extension
is active. Visited flags and analysis results are normally temporary algorithm
state, not permanent additions to the domain model.

The bootstrap compiler does **not yet implement dynamic extensions**. Until it
does, put the fields directly on the relevant classes and comment them as temporary
extensions: name the owning algorithm, the meaning of each field, and its valid
lifetime. Accept the extra resident storage for now. Do not compensate for the
missing bootstrap feature by building external sets, maps, or wrapper graphs.
Later, move the fields into the extension without changing the algorithm's model.

### Flags and Visited-Node Cleanup

**Assume algorithm flags are clear on entry, and leave them clear on exit.**
Every invocation restores the invariant before returning, success or error.
A flag should describe what it means *now*, not merely that the object was
visited sometime. Distinct facts need distinct flags.

For cleanup, a second walk over an owner's nodes is the simple baseline. When
that's too costly, use a temporary **nonowning visited relationship** from the
algorithm's owner to touched nodes:

1. When a node first needs cleanup, link it into `visited` (singly linked is
   enough). The node's normal owner still owns it.
2. At most one cleanup membership per node. Check the relationship's actual
   membership, not just the analysis flag — a flag may toggle while the node
   still needs final cleanup.
3. On every exit path, repeatedly fetch the first visited node, remove its
   link, and clear its flags. The link must be nonowning — removing it must
   not destroy the node.

This visits only touched nodes. The relationship records **pending cleanup work**;
flags still answer analysis questions directly. Don't substitute an array of
ordinary handles — maintained reverse links let destruction remove pending
memberships automatically. Never save a next handle across an operation that
might destroy it; fetch from the surviving owner. For fixed-graph analysis, no
destruction is needed at all.

A single extension's working flags must not be shared by overlapping invocations.
If overlap is genuinely required, model the separate analysis contexts explicitly.

### Object Flavors

- **Ordinary classes** have explicit lifetime managed through ownership.
- **`value class`** adds reference counting for genuinely shared lifetime.
  Release its owning holders rather than explicitly destroying it. Don't use
  it as the default — it can't collect cycles.
- **`create_only class`** is for genuinely permanent identities. Permanent
  doesn't mean immutable — it means the identity survives forever. It doesn't
  stabilize an object's resizable fields.

Class construction always requires an explicit constructor, even if it's empty.
Initialize fields in the constructor — field initializer syntax isn't supported
in the tested bootstrap. The `relation` declaration is a bodyless binding of
participants and policy. It doesn't supply method bodies or rename adapters.
Separate declarations and implementations must agree on signatures **and
parameter names**. Participant slots require concrete classes; value structs
work for key types like those used by `HashIndex`.

### Choosing Value Classes

Use ordinary classes when destruction dependencies govern lifetime: destroying a
prerequisite must destroy its dependents. Use a `value class` when an object
should survive while any holder needs it and be reclaimed when the last counted
reference is released. Some types are fence-sitters — choose by use rather than
forcing complicated lifetime machinery onto them.

A value-class reference retains the object, not a deep copy. No relationship is
required merely to keep it alive, and no backlink to every holder is needed. The
key question is: **does this object need to navigate back to this holder?**
Value-class lifetime doesn't require immutability, eliminate identity, or forbid
useful relationships.

Value classes shine for speculative work: locals hold draft nodes directly;
failed alternatives release their drafts through normal counted cleanup;
successful alternatives attach results to the tree. This avoids arenas, rollback
deletion, and deferred cleanup. Counting has bookkeeping cost, but simpler
lifetime management may be worth it — measure to know.

For tree structures, a direct counted field holds the root. An ordered `refs`
relationship retains counted children and provides structural parent backlinks.
**The structural parent backlink adds no reference to the parent's count**, so
the tree creates no retaining cycle. An ordinary counted field merely named
`parent` retains normally — it's not a managed backlink. Use the relationship.

Reference counting does not reclaim retaining cycles. Choose lifetime and
navigation separately, connection by connection.

---

## Generics

```lyric
func identity<T>(value: T) -> T { return value }
let answer = identity<i32>(42)
```

Functions and classes support type parameters. Use explicit arguments like
`Box<i32>` when inference isn't enough. Constrain what `T` can do with
`where T: Capability`. For compile-time type branching, use `matchtype`:

```lyric
func category<T>(value: T) -> i32 {
    return matchtype T { i32 => 1; default => 0 }
}
```

`typeof(expression)` names the checked type without evaluating the expression.
Use `matchtype` for type-directed logic, not runtime type tests.

### Core Capabilities

| Capability | Required signatures | Notes |
| --- | --- | --- |
| `Equatable<T>` | `equals(self, other: T) -> bool` | |
| `Comparable<T>` | `less(self, other: T) -> bool` | extends `Equatable` |
| `Hashable<T>` | `get_hash(self) -> u64` | extends `Equatable`; equal values must have equal hashes |
| `Numeric<T>` | `zero() -> T`, `one() -> T`, `add(self, other: T) -> T`, `mul(self, other: T) -> T` | |

User types satisfy these by providing the right accessible signatures — there's
no runtime dispatch or method injection in a generic constraint. Floats support equality and numeric
operations, but not built-in hashing or ordering capabilities.

---

## Standard Library Reference

These examples use revised Lyric. For `file.read(buffer)`, the declaration
`var bytes: [u8]` tells you that the method can write into the caller’s buffer.

Everything below is imported from the `std` package family. The root `std`
declarations (`Result`, `Status`, `StatusCode`, `Sym`, capabilities) are
available unqualified. Bundled packages need no directory import. Qualify their public names or use aliases.

### Error Handling: `Result<T>`, `Status`, `StatusCode`

These are available without an import — they're part of the root `std` package.

```lyric
func checked(flag: bool) -> Result<i32> {
    if flag { return Result<i32>.Ok(7) }
    return Result<i32>.Err(Status.error(StatusCode.InvalidArgument, "bad input"))
}

match checked(true) {
    Ok(value) => { println(f"{value}") }
    Err(status) => { println(status.message()) }
}
```

**`Result<T>`** is an enum with `Ok(value: T)` and `Err(error: Status)` variants.
Use postfix `?` to propagate a compatible failure from a function that returns
`Result`.

**Prefer `?` for ordinary error propagation.** Use `let value = operation()?`
rather than nullable sentinels and repeated null checks. Nullable values mean
optional absence, not errors. Use `Result<unit>` for fallible operations without
a value.

Handle a result explicitly when the caller must recover, add context, or perform
mandatory bookkeeping before returning — `?` would skip that cleanup on error.
Keep detailed diagnostics authoritative in one place.

**`Status`** is a struct with two static factories and query methods:

| Operation | Signature |
| --- | --- |
| Create success | `Status.ok() -> Status` |
| Create failure | `Status.error(code: StatusCode, message: [u8]) -> Status` |
| Check success | `status.is_ok() -> bool` |
| Get code | `status.code() -> StatusCode` |
| Get message | `status.message() -> [u8]` (independent copy) |

An `Err` must carry a non-OK status. Handle recoverable errors explicitly —
allocation integrity failures are fatal, not `Result` errors.

**`StatusCode`** is a closed enum of recovery categories:
`Ok`, `Cancelled`, `Unknown`, `InvalidArgument`, `OutOfRange`, `NotFound`,
`AlreadyExists`, `PermissionDenied`, `Unauthenticated`, `ResourceExhausted`,
`DeadlineExceeded`, `FailedPrecondition`, `Aborted`, `Unavailable`,
`Unimplemented`, `Internal`, `DataLoss`.

Messages describe failures for people — don't parse them to decide recovery.

### Collections: `Dict<K, V>` — `std.collections`

```lyric
alias std.collections as collections

let counts = collections.Dict<[u8], i32>()
counts.set("visits", 1)
let entry = counts.get("visits")!
entry.value = 2
assert(counts.has("visits"))
counts.remove("visits")
counts.destroy()
```

| Operation | Signature | Notes |
| --- | --- | --- |
| Create | `Dict<K, V>()` | `K` must be `Hashable` |
| Insert/update | `set(self, key: K, value: V)` | Copies key and value; updates existing |
| Lookup | `get(self, key: K) -> DictEntry<K, V>?` | Nullable; `!` unwraps known-present |
| Check presence | `has(self, key: K) -> bool` | |
| Remove | `remove(self, key: K) -> bool` | Destroys the entry |
| Count | `len(self) -> i32` | |
| All keys | `keys(self) -> [K]` | Unordered; independent copy |

Entry values are writable: `entry.value = new_value`. Entry keys are private
and stable: `entry.get_key()` returns an independent copy. Removing or
destroying an entry invalidates saved handles. Enumeration order is undefined.
Prefer an owning parent relationship over a detached local `Dict` when it
matches your model.

### Symbols: `Sym` — available from root `std`

```lyric
let name = std.sym("identifier")
let same = `identifier`             // backtick literal — same identity
assert(name == same)
let bytes = name.get_name()         // independent mutable copy
```

| Operation | Signature | Notes |
| --- | --- | --- |
| Intern | `std.sym(text: [u8]) -> Sym` | Or use backtick literal |
| Compare | `equals(self, other: Sym) -> bool` | Identity equality |
| Get name | `get_name(self) -> [u8]` | Independent mutable copy |
| Hash | `get_hash(self) -> u64` | For use in `HashIndex` |

A `Sym` is a `create_only class` — a permanent interned identity. Equal spelling
gives equal identity (not Unicode normalized). You don't destroy symbols.

### File I/O: `File` — `std.io`

```lyric
let file = std.io.open_file("data.txt")?
var buffer: [u8] = []
buffer.resize(1024)
let count = file.read(buffer)?
```

| Operation | Signature | Notes |
| --- | --- | --- |
| Open read-only | `std.io.open_file(const path: [u8]) -> Result<File>` | |
| Create write-only | `std.io.create_file(const path: [u8]) -> Result<File>` | Never truncates existing |
| Read | `file.read(var bytes: [u8]) -> Result<u64>` | Fills buffer, returns count |
| Write once | `file.write_once(const bytes: [u8]) -> Result<u64>` | One attempt, may be short |
| Write all | `file.write_all(const bytes: [u8]) -> WriteProgress` | Loops until done or error |
| Close | `file.close() -> Status` | Explicit close reports errors |

`File` is a `value class` — copies share the descriptor. Finalization closes as
a best-effort fallback; explicit `close()` lets you detect errors.
`WriteProgress` has fields `written: u64` and `status: Status`.

### Low-Level Write — `std.io`

```lyric
std.io.write_once(1, "hello\n")?   // fd 1 = stdout
```

`std.io.write_once(fd: i32, const bytes: [u8]) -> Result<u64>` writes
directly to a POSIX file descriptor. One attempt, no retry.

### Directory Iteration

The bootstrap loads the bundled `std.io` package without a directory import.
Read once per attempt. The `Entry` arm binds the payload and prints its name;
`End` makes the test false. Each attempt has its own `more` binding.

```lyric
func list_entries(const path: [u8]) -> Status {
    let dir = std.io.open_directory(path)?
    do {
        let more = match dir.next()? {
            Entry(entry) => {
                println(entry.name)
                true
            }
            End => { false }
        }
    } while more
    return dir.close()
}
```

| Operation | Signature | Notes |
| --- | --- | --- |
| Open | `std.io.open_directory(const path: [u8]) -> Result<Directory>` | |
| Step | `dir.next() -> Result<DirectoryStep>` | Returns `Entry(entry)` or `End` |
| Close | `dir.close() -> Status` | |

`DirectoryEntry` has fields `name: [u8]`, `is_directory: bool`, and
`is_symlink: bool`. Copy a name if it must outlive advancing the iterator.
Ordering is unspecified. Dot entries are skipped. Symlinks are not followed for
classification.

### Text Formatting — `std.format`

```lyric
println(f"count={len(items)}")
println(f"hex={42u32:08x}")
println(f"value={1.25f64:.3f}")
```

`print`, `println`, `to_string` and a default interpolation field use the
same display. The destination does not choose the argument's type:

```lyric
println([65, 66])                 // [65, 66]
println([65u8, 66u8])             // AB
println((42, true, "hello"))      // (42, true, "hello")
println(Result<i32>.Ok(42))       // Result.Ok(42)
```

Top-level bytes go out unchanged. Inside values they're quoted, with `\"`,
`\\` and uppercase escapes like `\x00` and `\xFF`. A record prints as
`Point { x: 10, y: 20 }` in declaration order. A class shows its logical
fields too, including private relationship links. A link shows just the
class name or `null`: `Node { next: Node }`, not the rest of the list.
Don't print a whole object if some of its fields are confidential.

Interpolation captures all fields once from left to right **before** converting
those snapshots into an owned byte array. Edition 2 adds general display in
Chapter 23; float display, even inside composites, follows in Chapter 29.

| Presentation | Meaning |
| --- | --- |
| (default) | Decimal for integers; shortest round-trip for floats |
| `x` / `X` | Hexadecimal (lower/upper) |
| `b` | Binary |
| `f` | Fixed-point float |
| `e` | Scientific notation |
| `g` | General float |

Width and zero-padding work: `{value:08x}` pads to 8 digits with zeros.
Use `{{` and `}}` for literal braces. Consult the specification for the
complete format grammar and rounding rules.

Other formatting tools:

| Function | What it does |
| --- | --- |
| `to_string(value)` | Default formatting to `[u8]` |
| `join_fields(const pieces: [[u8]])` | Join borrowed byte arrays into one owned result |

There's no general-purpose `StringBuilder`, public numeric parser, or string
concatenation operator.

---

## Enums, Unions, and Matching

```lyric
enum Choice { Empty; Number(value: i32) }
let choice = Choice.Number(7)
match choice {
    Empty => { println("empty") }
    Number(value) => { println(f"{value}") }
}
```

Use `match` — not `if let` or `let-else`. Tag tests use `is`. Don't assume
enum `==`. Unions like `i32 | bool` use typed arms: `number: i32 => ...`. Use
`_` for a wildcard and `pattern if condition => ...` for guarded arms.

Class handles can be nullable (`Widget?`), but `T?` isn't a general
optional-value type. For value alternatives, use a tagged enum or `Result<T>`.

---

## Modules and Imports

```lyric
import common
import nested.leaf
alias std.collections as collections
```

Imports are file-local. Dots separate directory names under the program root:
`nested.leaf` loads `nested/leaf`. An `alias` doesn't import a module or grant
access — it just shortens the name. Directory input loads its module's immediate
`.ly` files; single-file input doesn't implicitly include neighbors. Use
explicit imports rather than guessing package prefixes.

Module loading, package privacy, and name aliases are distinct. Public root-std
declarations are available unqualified.

---

## Foreign Functions

Foreign declarations use module-scope `extern "C" func`; calling functions use
`ffi func`. Native pointers aren't Lyric object relationships. For a foreign byte buffer,
`[u8]` lends read-only bytes without an argument marker. A `const ref [u8]`
parameter accepts `const ref buffer` or `ref buffer`. A `ref [u8]` parameter
requires `ref buffer` and writable storage. Keep the backing alive through
the call. Don't let later argument evaluation
invalidate it. Look up precise ABI and pointer rules before adding a
declaration.

`f32` maps to C `float` and `f64` to C `double` in fixed-arity parameters,
returns, plain-data fields, and typed native pointees. This doesn't extend to
variadics, callbacks, or `long double`.

---

## Planned features and current alternatives

**Planned** means a language target, not permission to rely on it in native
code. The PEG can recognize a form before the native parser or checker does.

- `type N = i32` will give an existing type another name. Today spell the
  type directly. This differs from `alias std.io as io`, a package alias.
- For `for i, x in items` and `{1: 2}`, syntax exists but the design is
  still open. Use a manual index or `Dict` today. Use `for ref` for writable
  array slots, not for an index.
- Use participant blocks for relationship storage. The PEG still recognizes
  `field P.x: i32` and `destructor owns P {}` for historical examples only.

### Compact storage (planned)

| Proposed spelling | What gets smaller |
| --- | --- |
| `class Node index u16 { ... }` | SoA indices referring to Node. AoS ignores the setting. |
| `enum State tag u8 { On; Off }` | Enum discriminator, in either layout |
| `i32 \| bool tag u8` | Union discriminator, in either layout |
| `[Item count u16]` | Length and capacity of this array, not its elements |

Choose `u8`, `u16`, `u32` or `u64`. A short array can still point into a large
class population. Zero denotes null for SoA indices; it need not be reserved
for a tag. Padding can absorb savings from a narrower tag.

### Runtime capabilities (planned)

A generic constraint lets the compiler pick a method at compile time. A stream
serving both a GUI and a logger must pick the receiver at runtime. The proposal
uses one structural method contract for both. A callback can invalidate a
borrow just as a direct call can.

Keep the observer endpoint separate from the subscription. One GUI watching
three streams needs one endpoint and three connections. Each stream and the
endpoint jointly own their subscription. Destroy one subscription to stop
one delivery path. Automatic detachment alone does not make removal safe
while a publisher is walking that list.

## Safe mode and current limits

Lyric defaults to safe mode with checked arithmetic, bounds checking, and
assertion failure reporting. Both modes evaluate assertion conditions once,
including their side effects. `unsafe` suppresses failure on false, not typing,
static lifetime rules or mandatory allocation-integrity checks. The older
bootstrap still skips unsafe assertion arguments; keep required compiler work
outside assertions when building with it.

Standalone `{ ... }` statements **are supported**. Use a block to end a
local owner's lifetime before the next statement. A borrow must still have
stable live storage through its last use.

The current compiler also lacks variadics, fallible constructors, general
method generators and ordered hash collections. See Cooperative fibers for the executable
subset and the [concurrency design](multithreading.md) for later work.

---

## Where to Look Next

- **[Language specification](../lyric-language-spec.md)** — exact numeric
  conversion, promotion and rounding, grammar, visibility, reference
  restrictions, ABI details.
- **[Standard library source](../stdlib/README.md)** — the actual `.ly` files
  for every type and operation above.
- **[Construction codebook](../book/README.md)** — the chapters that teach how
  to build the compiler, from architecture through self-hosting.
- **[Compiler usage](../README.md)** — invocation and build instructions.
- **[Development-Driven Specifications](https://github.com/waywardgeek/dev-driven-specs)** —
  the methodology behind Lyric's construction and ecosystem.
