# Lyric: A Quick Tour

Lyric is a systems language built around one idea: **objects own each other, and
the compiler manages destruction for you.** If you've used C++, Rust, or Swift,
some of the surface will feel familiar — but the ownership model is different from
all of them. This tour covers everything you need to start writing idiomatic
Lyric. For exact rules and edge cases, there's a dry but complete
[language specification](../lyric-language-spec.md).

## Idiomatic Lyric is fast

**You must optimize for speed and memory every time you write Lyric**, even
when today's program is small and nobody has asked how fast it runs. Start
with the data model. Ask these questions as you write the code:

- **Per object:** How many will exist? An extra eight bytes on a million
  objects costs eight megabytes. Can you follow a link you already have?
- **Per iteration:** What do you visit, allocate, copy and release? If you
  scan the whole input once per item, doubling the input quadruples the work.
- **Per call:** Does the caller need an independent value? Borrow when you
  can. `copy` on a nested array duplicates the inner arrays too.

Measure elapsed time and peak memory on realistic inputs. Double the input
and measure again. Keep safety checks on. If a check is expensive, improve
how you perform it. Don't make the user turn it off.

When we choose officially preferred libraries for lyriclang.org, **speed
will weigh heavily**. If you write a library, show how it compares with
alternatives on the same workloads, with the same safety guarantees. Report
peak memory alongside speed.

---

## Compile and Run

Keep `stdlib/` beside the native compiler. Compile, then run:

```sh
/path/to/lyric hello.ly -o hello && ./hello
```

To rebuild from the repository root, use a compatible native compiler:

```sh
LYRIC_BOOTSTRAP=/path/to/lyric OPT=2 sh build.sh
```

Use `build/O2/lyric` with `build/O2/stdlib/`. For a machine without a native
compiler, see the [generated C and header route](../README.md#try-lyric).

### Flags

| Flag | Effect |
| --- | --- |
| `--unsafe` | Remove arithmetic, conversion, and bounds checks (benchmark mode) |
| `--soa` | Use structure-of-arrays class layout (default) |
| `--aos` | Use array-of-structures class layout |
| `--debug` | Enable debug call-stack tracking |
| `-O0` … `-O3` | Set optimization level |
| `-o OUTPUT` | Name the output executable |
| `--c-source FILE` | Link additional C source |
| `--c-library FILE` | Link additional C library |
| `-I DIR` | Add C include path |
| `-L DIR` / `-l NAME` | Add library search path / link library |

Safe mode is the default. `--unsafe` removes dynamic checks but preserves
typing, ownership, and static lifetime rules. Allocation-failure checks always
remain. Layout is independent of safety. Specify at most one layout flag.

---

## The 30-Second Version

[Chapter 37](../book/chapter-37.md) adds named arguments, parameter defaults
and struct calls. For older compilers, supply all arguments positionally and
use brace literals for structs, as in this example.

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

Conditions must be `bool`. Assignment uses `=`; logical operators are `!`,
`&&`, `||`. Casts use `value as T`, or `value !as T` for wrapping integer
conversions.

**Which comparison do I want?**

| Intent | Expression |
| --- | --- |
| Compare integers | `a == b` |
| Compare byte contents | `name == "Bill"` |
| Compare structs, tuples or arrays | `a == b` |
| Compare class handles, including interned `Sym` identities | `a == b` |
| Test just the enum variant | `choice is Choice.Number` |
| Test the variant and its payload | `choice == Choice.Number(7)` |

**Borrowing changes how you access a value, not what it means.** `==` compares
fields or elements recursively, stopping at class handles (same object, not
same contents). Enums and unions compare tags first, then the active payload.
`!=` negates the result. No deep copy is needed. A mismatch can stop the walk
early; equal arrays may require reading every element.

```lyric
struct Person {
    name: [u8]
    age: i32
}
func main() {
    let a = Person("Bill", 72)
    var b = Person("Bill", 72)
    assert(a.name == "Bill")
    assert(a == b)
    b.name[0] = 'J'
    assert(a != b)
}
```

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
- `path == "main.ly"` compares length and bytes, including embedded zeros.
  Capacity doesn't matter. Use `path.less(other)` for lexicographic ordering.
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

Use constant data for parameter defaults, or `null` for a nullable class
handle. No `var` defaults. Supply every field of a struct used as a parameter
default: an omitted field could hide a call. Field initializers themselves may
call functions. Only written inputs contribute to generic type inference.

For a struct, argument names come from fields. For a class, they come from
its explicit constructor’s parameters, never directly from its fields.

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
Write defaults only on the Common declaration, never on a separate body.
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

#### What does each relationship cost?

These are **extra field bytes per binding** on a 64-bit target with default
SoA, without `--debug`. Each handle costs 4 bytes, a `u64` costs 8 and an
array header costs 24. Fields occupy columns even for unlinked objects.
Count allocated column slots, not just live memberships. Exclude allocator
and class overhead, backing buffers and any destruction triggered by removal.

| Family | Parent bytes | Child bytes | Work for n children |
| --- | ---: | ---: | --- |
| `OneToOne` | 4 | 4 | O(1) access, insert and remove |
| `LinkedList` | 4 | 8 | O(1) prepend or insert after a known child; O(n) worst-case removal |
| `TailLinked` | 8 | 8 | Same, plus O(1) append; removal may still scan for the predecessor |
| `DoublyLinkedList` | 8 | 12 | O(1) append, prepend, insert beside or remove a known child |
| `ArrayList` | 24 | 12 | O(1) index, length and swap removal; amortized O(1) append, O(n) growth |
| `HashIndex` | 80 | 12 | Expected O(1) lookup with good hashing; collisions can scan the table. O(1) removal by known child and slot |

All three linked lists walk links to count or index: O(n) worst case.
If you repeatedly remove the first child, a singly linked list suffices.
For frequent arbitrary removal in order, the extra previous link costs
4 bytes per child. SoA changes where the links live, not how many you follow.

`ArrayList` adds 4 bytes per reserved element. `HashIndex` adds 4 bytes per
reserved slot and one byte per control entry, plus temporary scratch handles
when rebuilding. Allow for unused capacity, key hashing and comparison work;
insertion may rebuild the table. With 64-bit AoS, handles are pointers (8
bytes) and record padding matters; debug handles also use 8 bytes.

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

**Dynamic class extensions are planned, not implemented by the native
compiler.** A same-package class contribution adds fields to the whole class;
it doesn't allocate them only while an algorithm runs.

For now, put working fields on the relevant class. Comment each field with the
algorithm that owns it, its meaning and when it is valid. Budget for resident
storage. Don't build a separate set, map or wrapper graph to hold those facts.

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

Structural types get a default `equals` for `Equatable` when none is declared.
A custom `equals` affects method calls and generic clients, never `==`.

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

Use `match` — not `if let` or `let-else`. Use `is` for the tag alone and
`==` for the whole value. Unions like `i32 | bool` use typed arms: `number: i32 => ...`. Use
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

Save these two files together. In `larger.c`, use `int32_t` to match Lyric's `i32`:

```c
#include <stdint.h>
int32_t larger(int32_t a, int32_t b) { return a > b ? a : b; }
```

In `main.ly`, declare the same C symbol and call it from an `ffi` function:

```lyric
extern "C" func larger(a: i32, b: i32) -> i32

ffi func main() {
    println(larger(7, 42))
}
```

Compile and run from that directory (prints `42`):

```sh
/path/to/lyric main.ly --c-source larger.c -o demo && ./demo
```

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
- **[Construction chapters](../book/README.md)** — implementation
  algorithms, lifetime analysis, layouts, and chapter-specific obligations.
- **[Compiler usage](../README.md)** — invocation and build instructions.
- **[Cheat sheet evidence](lyric-cheat-sheet-evidence.md)** — what the example
  program actually tested.
