# Lyric Cheat Sheet

Lyric is a systems language with maintained object relationships and
compiler-generated destruction. See the [language specification](../lyric-language-spec.md).

## Design for speed and memory

Choose the data model before writing the loop. Count costs:

- **Per object:** How many will exist? An extra eight bytes on a million
  objects costs eight megabytes. Can you follow a link you already have?
- **Per iteration:** What do you visit, allocate, copy and release? If you
  scan the whole input once per item, doubling the input quadruples the work.
- **Per call:** Does the caller need an independent value? Borrow when you
  can. `copy` on a nested array duplicates the inner arrays too.

Measure elapsed time and peak memory on realistic inputs. Double the input
and measure again. Keep safety checks on. If a check is expensive, improve
how you perform it. Don't make the user turn it off.

---

## Compile and Run

Keep `stdlib/` beside the compiler. Put the input before flags. Compile, then run:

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
remain. Both modes evaluate assertion conditions once; only safe mode reports
a false assertion. Layout is independent of safety. Specify at most one layout flag.

---

## The 30-Second Version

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
    var point = Point(x: 3, y: 4)
    assert(point.squared_length() == 25)
    println("ready")
}
```

Newlines end statements; semicolons separate them on one line. Comments start
with `//`. `let` fixes a binding, `var` permits reassignment. `const` declares
a compile-time constant or marks a parameter read-only. Start at `func main()`.

**No shadowing.** A declaration can't hide a name already visible without
qualification. The built-in type `unit` rules out a helper named `unit`;
use `read_code_unit` instead.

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

A standalone block ends local ownership at its closing brace.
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

- Length and capacity are **free functions**: `len(items)`, `capacity(items)` —
  not methods.
- `resize` changes the initialized length (and may release storage at zero).
  `truncate` only shortens and keeps its capacity.
- An untyped empty `[]` needs a type annotation.
- `path == "main.ly"` compares length and bytes, including embedded zeros.
  Capacity doesn't matter. Use `path.less(other)` for lexicographic ordering.
- No array or string `+`. Use interpolation or `join_fields` for text.

Ordinary string literals produce fresh mutable arrays. Named `const` strings
have permanent read-only backing. Borrow to read, `copy` to edit:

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

Lyric reserves `break` and `continue` but has neither statement. Use `if` to
filter work or return a search result from a helper.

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
second block for a simple post-test loop.

On arrays, a plain `for` copies each element into an immutable binding. `for ref` aliases
the actual slots, so you can mutate in place. (There's no `for const ref`.)
Don't resize or replace the array's backing while you're iterating over it.
Use manual indexing when each iteration needs to reacquire storage after
mutation.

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

## Cooperative fibers

`spawn` queues a direct free function returning `unit`. One worker runs one
fiber at a time on one OS thread. Returning from `main` ends that fiber;
the worker drains the FIFO queue, including later spawns. A native call that
blocks the worker's OS thread stops every fiber on that worker until it returns.

```lyric
alias std.fibers as fibers

func offer(c: fibers.Channel<i32>) {
    let accepted = c.send(42)
    assert(accepted)
}

func main() {
    let c = fibers.Channel<i32>()
    spawn offer(c)
    match c.receive() {
        Message(n) => { println(n) }
        Closed => { println("closed") }
    }
    c.close()
}
```

This prints `42`. The unbuffered channel pairs sender and receiver. With
`fibers.Channel<i32>(2u64)`, two messages can wait in the buffer.

| Input to `spawn` or `send` | What crosses the queue |
| --- | --- |
| Scalar | Snapshot |
| Counted handle | Retained handle; the object is still shared |
| Fresh aggregate | Ownership transfers |
| Existing aggregate | Supply `copy items` or transfer with `replace(items, [])` |
| Ordinary nonowning handle or native pointer | Rejected, even inside aggregates |
| `var` write-back | Rejected |

These rules apply recursively. A pending send holds its prepared value.
Acceptance transfers it; failure releases it. Even a failed
`c.send(replace(items, []))` leaves `items` empty.

`send` returns true on acceptance, false if closed first. `close()` is
idempotent. `receive()` drains accepted messages in FIFO order before
returning `Closed`. Closing before a sender resumes cannot undo acceptance.
If every live fiber waits, the worker reports deadlock (`LYR018`) even with
`--unsafe`.

`cooperate()` moves the current fiber to the queue tail. Loops don't switch
fibers automatically. Generator `yield` supplies a value, not a scheduling turn.

**Preserving the stack does not preserve shared array backing.** A sibling
can grow an array while you pause. Finish using a borrowed element before
suspension and reacquire it afterward from still-live storage.

`nosuspend func` or `nosuspend { ... }` rejects suspension through synchronous
calls (`LYC343`); it isn't a lock. `spawn child(input())` defers only `child`:
arguments and defaults run now and may pause. Finalizers must never suspend,
even through helpers, but may queue work with nonsuspending preparation.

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
The compiler may transfer a fresh payload's storage when no later arm
needs it. The bound array still starts with capacity equal to length.

---

## Classes and Relationships

```lyric
alias std.relations as relations

class Group { func Group(self) {} }
class Item {
    func Item(self, group: Group) { group.items.append(self) }
}

relation relations.DoublyLinkedList<Group:items, Item:group> owns
```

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

Avoid `destroy()` in `final`. The compiler must rule out destroying any
object of the finalizer's class, even indirectly via a helper or last release.

### Choosing an object flavor

**The prerequisite owns the dependent.** A graph edge depends on both
endpoints. Construct it with both parents and attach it through their roles.
Destroying either endpoint destroys the edge and detaches it from the other.
A backlink provides navigation, not ownership.

| Link from one object to another | Ordinary target | `value class` target |
| --- | --- | --- |
| Direct field | Illegal | Holds one counted reference |
| `owns` relationship | Destroying any owning parent destroys the child | Illegal |
| `refs` relationship | Nonowning; neither end keeps the other alive | Each membership holds one counted reference |

**Maintained links never dangle.** Destroying either endpoint detaches both
ends automatically. A saved ordinary handle doesn't keep the object alive.

- **Ordinary class:** use for ownership dependencies. Even a nullable field
  can't hold an ordinary target.
- **`value class`:** use for shared lifetime. Release holders instead of
  calling `destroy()`. The last release destroys the object; cycles leak.
  A local draft can disappear on failure or join a tree on success. Store
  the root directly; an ordered `refs` relationship retains children without
  retaining parents. An ordinary counted field named `parent` would retain.
- **`create_only class`:** use for permanent identities such as `Sym`.
  Permanence doesn't freeze fields or stabilize resizable storage.

Give each class an explicit constructor, even if empty. Initialize fields
there. A bodyless `relation` binds concrete class participants and a policy;
key types can be structs. Put relationship storage in participant blocks.

**Relationship authors:** validate before mutation; update both ends together.
Only the implementation can write managed links. The compiler can't prove
that you reconnected both neighbors. For counted `refs`, `add func` retains
after `prepare`; `remove func` unlinks before releasing. Structural slots
hold no separate count. A writable alias still names the slot, but a local
initialized from a counted link owns a reference.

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

### Private functions

`func` is package-visible by default. `pub func` exports a function.
`private func` limits a method to its declaring class or struct. In a multi-class
interface, both sides of the same binding can call a private helper. Another
binding cannot, even if it uses the same classes in the same package.

For example, `HashIndex.try_insert` checks for duplicate keys and makes room
before calling `attach`. Declaring the helper `private add func attach(self,
child: C)` keeps callers from skipping those checks. `private` controls who
can call it; `add` tells the compiler when to account for a new membership.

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

After possible destruction, reacquire through a surviving owner. `!` checks
presence; it can't revive a stale handle.

### Converting Data Structures to Lyric: Stop Before Translating Containers

**STOP before translating a set or map.** What fact do you need, and which
object already knows it?

| Need | Representation |
| --- | --- |
| Has this node been visited? | Flag on the node |
| Computed result | Field on the object |
| Persistent connection | Maintained relationship |
| Pending work or cleanup | Relationship from the algorithm's owner |
| Find a child by key | `HashIndex` |
| Independent key-value associations | `Dict` when justified |

Don't hash a handle to recover facts about the object in hand. Don't hide a
map in wrappers or ordinal-indexed arrays. Reconsider the model when lifetime
checks fail instead of delaying destruction.

`HashIndex<Scope:symbols, Symbol:scope, Sym> owns` combines ownership and lookup.
Use cached symbol hashes; compare complete keys (here, `Sym` identities) on
collisions. Avoiding redundant maps doesn't justify linear searches.

**Temporary handle stacks:** a bounded pass may keep ordinary handles in a
scratch array if the owner survives and no call, teardown or error cleanup
can destroy those objects. Creating more instances alone is fine. Keep the
buffer in the pass context. Clear it before retiring objects; reuse capacity.
Never borrow a slot across a push or resize that could relocate it.

### Algorithm State as Temporary Class Extensions

Class contributions add resident fields, not per-invocation storage. Document
each working field's algorithm, meaning and valid lifetime. Use separate
contexts for overlapping invocations.

### Flags and Visited-Node Cleanup

**Enter and leave with flags clear, including on error.** Give distinct facts
separate flags. For cleanup, scan the owner's nodes or, if costly:

1. Link each touched node once into a `visited` list using `refs`. Check
   membership, since a flag may toggle before cleanup.
2. On every exit, clear the first node's flags **before** unlinking it.
   Fetch the head afresh each time; cascades can delete a saved successor.

For ordinary nodes the list is nonowning. For counted nodes each membership
retains the node; unlinking can release its last reference. If the pass must
not prolong node lifetimes, scan the owner's nodes instead.

The list records pending cleanup; flags answer queries. Maintained backlinks
detach destroyed nodes automatically. A scratch array wouldn't.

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

Bundled packages need no directory import. Root `std` names (`Result`,
`Status`, `StatusCode`, `Sym`, capabilities) are available unqualified.
Qualify other public names or use package aliases.

### Error Handling: `Result<T>`, `Status`, `StatusCode`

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
those snapshots into an owned byte array.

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

## Current limits and alternatives

| Not available | Use today |
| --- | --- |
| Array or tuple slices | Array indexing or tuple positions |
| Indexed `for` | Manual index |
| Function values and closures | Direct calls |
| Dynamic class extensions | Documented resident working fields |
| Compact storage annotations | Default layout |
| Runtime capabilities | Concrete types or static generic constraints |
| Type aliases | Spell the type directly |
| Map literals | `Dict` for independent associations |

No variadics, fallible constructors, general method generators or ordered
hash collections. See the [language roadmap](../book/roadmap.md).

---

## Where to Look Next

- **[Language specification](../lyric-language-spec.md)** — exact numeric
  conversion, promotion and rounding, grammar, visibility, reference
  restrictions, ABI details.
- **[Standard library source](../stdlib/)** — the actual `.ly` files
  for every type and operation above.
- **[Construction chapters](../book/README.md)** — implementation
  algorithms, lifetime analysis, layouts, and chapter-specific obligations.
- **[Compiler usage](../README.md)** — invocation and build instructions.
- **[Cheat sheet evidence](lyric-cheat-sheet-evidence.md)** — what the example
  program actually tested.
