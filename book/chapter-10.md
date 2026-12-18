# Chapter 10 — Composite Types and Canonical Type Identity

<!-- common-revisions:start -->

**Extended model — Chapter 10.** Chapter 4 gave us permanent type identities shared across compilations. This chapter extends the canonical model with tuple positions, and extends scopes and body identities.

**Canonical identity and tuple positions.**

![Canonical identity and tuple positions; extended Chapter 10 model.](figures/ch10-canonical.svg)

- **SemanticType:** A permanent identity in the driver’s `CanonicalTypes` table. A tuple key is its ordered sequence of canonical component identities.
- **SemanticTypeComponent:** One permanent position in that sequence. Two positions can name the same type.

[Type relationships and analysis teardown](figures/ch10-relationships.md).

**Member and initializer scopes.**

![Initializer-scope ownership; Chapter 10 model extension.](figures/ch10-scopes.svg)

- **SemanticScope:** An analysis-owned lexical scope. Member and initializer scopes additionally have their actual declaration owner; both back-references are maintained.
- **SemanticSymbol:** A declaration identity: class/struct symbols own member scopes, defaulted fields own initializer scopes, and methods link to separate implementation syntax without duplicating the callable.

[Exact source fields, predecessors, and retirement rules](figures/ch10-relationships.md).

**Separate implementation syntax.**

The earlier declaration-syntax and IR-body relationships remain in use: field initializers reuse the Chapter 9 declaration/body link, and the program and field co-own the generated IR function. They are not redrawn here.

![Separate implementation syntax; Chapter 10 model extension.](figures/ch10-bodies.svg)

- **SemanticSymbol:** A declaration identity: class/struct symbols own member scopes, defaulted fields own initializer scopes, and methods link to separate implementation syntax without duplicating the callable.
- **SyntaxNode:** One parsed construct. Ordered child memberships retain counted nodes. Parent backlinks do not retain the parent.

[Exact source fields, predecessors, and retirement rules](figures/ch10-relationships.md).

<!-- common-revisions:end -->

> **Historical Edition 1 evidence:** the original author and assisted student runs passed their cumulative Debug and Release checks, including the eighteen canonical corruption controls. The original code and text reviews and Bill’s `make spin09`/`make spin10` walkthrough acceptance were completed. These receipts do not verify or accept this Edition 2 adaptation; use the native commands in Section 8.

## Introduction

> **Migration note.** This chapter uses the Edition 2 compiler's current call and construction syntax. The [language revision](../../lyric-language-spec.md#ordinary-lyric-the-compiler-handles-addresses) moves parameter access to declarations. The storage rule below applies already.

An array gives us many values of one type. A tuple or struct lets us put different values together. That sounds like a small extension until the components own storage or borrow it.

A record can own an array. Copy the record and you get independent array storage. Pass the record to a helper instead and a write can reach the caller's array. The difference comes from the operation, not a pointer hidden in a field.

We need a model that makes those distinctions explicit. We also need a reliable answer to a simpler question: when do two composite type descriptions name the same type?

This chapter builds both foundations on Chapter 9's execution representation. We retain the C backend and the existing array and object contracts. We do not add enums, general generics, interfaces, or an optimizer.

## TL;DR

Intern types in the same permanent table across compilations. Scalars use their scalar kind; arrays use their canonical element type; tuples use their ordered canonical component types; nominal types use the actual declaration identity. Hashes select candidates, not answers. Published keys do not change.

Evaluate supplied expressions in written order, then omitted defaults in declaration order. Assemble the saved results in declaration order. Fields store values. Parameters can borrow storage. Reject a stored reference when resolving its type, before asking whether any execution path uses it.

## 1. Give each type one identity

Suppose two expressions independently produce the type `(i32, [u8])`. Their source syntax differs, but their structural type is the same: the same two component types, in the same order. Conversely, two structs with identical fields remain different types when they have different declarations. Shape is not nominal identity.

Extend `SemanticType` in Common, not `SemanticAnalysis`. The driver supplies one `CanonicalTypes` table. Both classes are `create_only`. Checking another function, or even another compilation with that table, must not allocate another `(i32, [u8])`.

Use the same boundary as `canonical_array` in `src/semantics/types.ly`. Gather the canonical components in order and check that each belongs to the destination table before publishing anything. Hash the ordered key and look it up in `entries`. Compare the kind, length and every component identity in order. A hash collision is not a match. On a hit, return the existing type without allocating **any permanent positions**. Only on a miss construct the type and its positions. Finish the key before inserting it. Never edit a published key; ask for another type instead.

For nominal types, `canonical_nominal` saves the permanent identity on the declaration syntax. Rechecking that declaration reuses the identity. A new declaration with the same spelling gets a different identity. The diagnostic name can contribute to the hash without deciding equality.

Canonical identity answers exact type equality, not whether a language conversion is permitted. Preserve the existing scalar widening rules at checked conversion boundaries.

### Ordered occurrences are relationships too

Follow `(i32, i32)` in the figure. The tuple has two ordered `SemanticTypeComponent` occurrences, at positions zero and one. Each links to the same permanent `i32`. Walking back from `i32` reaches both uses. Deduplicating the positions would turn a pair into a singleton. All three kinds of participant are permanent, so these links provide navigation, not destruction ownership.

### Retire the analysis, not its vocabulary

Suppose we discard a checked program but keep its syntax for another check. Retire the derived IR and the analysis’s facts, symbols and scopes as before. Destroying a nominal symbol detaches its live `class_symbol` link. The permanent identity retains neither the syntax nor the symbol. A surviving declaration still knows its identity, but inspecting a field requires a live declaration in the current analysis. Even a nested array of that type cannot recover an ownership policy from the name alone.

The price is that distinct keys and their positions accumulate for the process lifetime. A rejected foreign component must leave the table and all memberships unchanged. Repeated successful lookups must not add positions. Check these properties in the model; serialized IDs cannot prove them.

For `--inspect-ir`, start at the current program’s typed nodes and follow array elements and tuple positions. Emit just that closure, not the permanent table. A previous compilation may have interned types that this program never mentions. Assign document-local labels and clear them after use.

## 2. Build tuples without losing evaluation or ownership

A tuple is an ordered collection of values with a statically known type at each position. `(value,)` constructs a one-element tuple; `(value)` groups an expression; `()` remains unit. Keep that distinction in the parser rather than asking the checker to reinterpret parentheses from an expected type.

Use `.0`, `.1`, and subsequent decimal positions for selection. After a member-access dot, consume the digits as one selector, leaving another dot for the next selection. Thus `nested.0.1` selects twice; it is not a floating-point token. Reject a position outside the tuple's known arity during checking. Do not implement tuple selection as runtime array indexing: different positions can have different types.

The receiver is evaluated once. An ordinary aggregate component read borrows its storage; an explicit copy gives arrays independent backing and retains counted handles in owning copied holders. Ordinary object handles still identify the same object: copying is not deep-cloning every reachable object. Writing an inline component requires writable containing storage, and borrowing it requires storage that remains live and stable through the borrow’s last possible use.

Keep reads and destinations distinct in IR. A selected address identifies the component's storage; obtaining an independent value from it is a separate read or copy operation. Do not move ownership out of a borrowed component merely because the backend can address it. Aggregate construction, selection, and cleanup must exercise the same ownership rules as their scalar, array, and object ingredients.

### Looking ahead: tuple slices after the book

Leave [compile-time tuple slices](../../lyric-language-spec.md#compile-time-tuple-slices) for a later chapter, after we finish executing the book. Do not use them to bootstrap the compiler. Keep `SelectTuple` relative to its typed receiver. Check the logical ordinal against the visible arity before selecting the canonical component. Today that ordinal is also the physical field number. Copy and cleanup concern the visible components; record layout concerns the entire backing type.

A later chapter can intern a slice by base tuple, first position and count. For `v[1:3].0` on an ordinary tuple, keep the original record pointer and select `f1`. No runtime range or cast is needed. Casting an interior address to a shorter record can misalign later fields; even a prefix's trailing padding can overlap the next live field. An owned copy can reserve the full base layout but must copy and clean up only the visible range. Never use a whole-record store through a borrowed slice.

This identity lets ordinary generic specialization distinguish successive tails without a second layout key. Follow the specification's `arity` example to `unit`. In the later chapter, check nested slices, hidden counted fields, writable versus read-only views and invalidation of the backing address. Inspect generated C to verify recursion passes the same pointer rather than copying shrinking tuples. These are future design notes, not new Chapter 10 checks.

### Destructuring introduces names

Creating a local symbol, making its name visible and proving it has an initialized value are three different operations. Use the same block preparation as for an ordinary local. Branch assignment frames need stable scope membership, and a branch preview may need a component's type before checking reaches the declaration.

**Prepare identities.** For `let ((x, y), _) = expression`, walk the pattern left to right in `semantic_prepare_block`. The block scope owns `x` and `y` through its existing name index. Link each symbol to its own named pattern leaf: the whole binding cannot be the one-to-one declaration of both symbols. A wildcard gets no symbol. Keep only the first declaration of each spelling in this scope. Leave later occurrences unlinked for checking to diagnose in source order; never give them the first declaration's type.

**Decide visibility.** In `scope_lookup_at`, follow a leaf's syntax parents to the enclosing binding. All its names become visible at the end of that statement, not at the ends of their individual leaves. Thus `let (a, b) = (1, a)` fails with `LYC301` when there is no earlier `a`. A preview may distribute initializer type hints to the prepared leaves, but a hint proves neither visibility nor definite assignment.

**Check before publishing.** Type-check the initializer first. Walk the pattern and initializer type together in `semantic_pattern`, visiting children left to right. The syntax nesting limit bounds this recursion. Check shape and names on the first pass; publish on a second pass. Each tuple pattern requires a tuple of exactly the same arity, including wildcard positions. Reject a missing declaration link for a duplicate name and check for visible enclosing declarations. For example, `let (a, (b, a)) = (1, (2, 3))` fails with `LYC302` at the second `a`, even though the first is not yet visible. The scope index already distinguishes the two occurrences; no separate collection of names is needed.

Only after the entire pattern succeeds, give each named leaf its checked component type and mark it assigned. `let` and `var` choose the new locals' mutability; neither assigns to existing variables. The original C# `CheckDestructuring` postpones symbol construction itself. Edition 2 postpones the checked facts instead, so a failed pattern cannot leave a partially initialized group of locals.

Lower the initializer once into an aggregate snapshot. Walk the same pattern shape, selecting component addresses from that snapshot. Copy each named leaf according to its type and store it in its newly declared local. A wildcard needs no destination. After all named leaves have their own ownership, release the aggregate snapshot if it owns contents.

That final ordering is essential. Ignoring a component does not suppress its cleanup, and cleanup can run a finalizer. Establish the named owners first; then release the snapshot, including discarded components. The binding branch in `IR/Lowering.cs` uses precisely this ordering rather than dropping each wildcard as soon as the traversal encounters it.

Test nested and singleton patterns, shape mismatches, duplicate names, shadowing, one-time initializer evaluation, and cleanup of discarded owned values. A successful scalar destructuring example alone cannot establish these ownership properties.

## 3. Construct named values without constructing partial instances

A struct is nominal: its identity comes from its declaration, not from a matching set of fields. Resolve a named construction to that declaration and resolve each input name to an actual field symbol. Reject unknown names, duplicates, and omitted fields lacking declaration defaults. Do not silently supply zero or an empty array. A forgotten required input should be an error, not a plausible value.

For example:

```lyric
struct Point {
    x: i32
    y: i32 = 0
}

// Inside a function:
let first = Point { x: 5 }
let second = Point { y: 8, x: 5 }
```

Both constructions supply `x`; only the first evaluates the default for `y`. Named input order is not storage order. The second construction evaluates its `y` expression before its `x` expression even though the declaration lists `x` first. This compiler still requires named fields in braces. The revised language also specifies positional construction, which is not implemented here.

### Evaluate first, arrange afterward

Extend the expression-lowering work stack so explicit field expressions evaluate left to right in their written order. Preserve each result before proceeding. A later expression may change storage that an earlier expression read; an earlier value must remain the value it already produced, not a delayed load from that storage.

In `src/ir/lowering.ly`, separate three responsibilities:

1. Associate each saved explicit operand with its resolved field symbol. Use the field’s temporary link, not a second name lookup. Clear temporary links after arranging the saved results.
2. Visit fields in declaration order. For each missing field, emit its `CallInitializer` and retain the result. Supplied fields skip their defaults entirely.
3. Visit fields in declaration order again to assemble the operands for `NewStruct`. Ordinary fields use the existing permitted widening and ownership-transfer operations.

The original C# lowering builds a dictionary for each construction. Here each field needs just one answer: which definition supplies me? In `ir_arrange_fields`, wait until **all** explicit expressions have finished before calling `saved.supplied_fields.prepend(field)`. A nested construction of the same struct can then use and clear the same field links without disturbing its caller.

Trace `second` above. The initial slots contain 8 and 5. `ir_order_fields` redirects the first slot to `x`'s saved 5. Both slots now name 5! Reading the first slot to find the old 8 would lose it. Follow `y.saved_input` instead. Save the result of `ir_order_fields`, remove every supplied-field link, then propagate the result. Returning early with `?` at that boundary would leave links behind on failure.

Do not transfer the first owned result into the aggregate before evaluating the remaining inputs. Keeping the results as temporary owners through all explicit inputs and defaults preserves cleanup on early exits and allows lifetime checking to account for later effects. Reordering saved operands is harmless; reordering evaluations or changing ownership early is not.

The IR validator must require a Value for a stored scalar. An Address of the same type is not a substitute. For managed inputs require the corresponding ownership transfer.

### Defaults belong to declarations, not callers

A default is an expression evaluated once for each construction that omits its field. It is not a value computed once when the declaration is checked. Two constructions with an array-producing default must obtain the ownership required by two separate evaluations; they must not accidentally share one cached array descriptor.

Check every declared default in its declaration scope, even if no construction uses it or every construction overrides it. Overriding a field skips runtime evaluation of its default, not declaration-time validation. For example, an `i32` field defaulted to `false` remains a type error even when a construction supplies an integer.

Resolve the expression in its declaration scope. Caller locals do not become visible, and neither `self` nor sibling fields of the partially built instance are available. Declaration order chooses when defaults run; it does not create a field-dependency language. If values depend on one another, compute them in an ordinary factory function and supply the named fields explicitly.

Represent a default with its own initializer scope and generated IR function role, associated with the actual field. Do not paste the same default syntax into every caller or manufacture a source-level function symbol. Reusing caller checking context would give the expression the wrong lexical environment; reusing syntax-keyed temporary ownership across callers would merge separate evaluations. `CallInitializer` names the field whose initializer it invokes, keeping that relationship explicit.

Every initializer returns a value. Run its cleanup and validate the saved result afterward, as for an ordinary function.

Finally, keep three questions separate: was a named field omitted legally, can an array grow by constructing default elements, and can internal empty storage be cleaned up safely? Explicit field defaults answer only the first. Structs do not become implicitly defaultable array elements merely because every field has a default. The array-growth rule is taught separately below.

## 4. Add methods without adding object identity

A struct method is an ordinary callable associated with the struct's declaration. It does not allocate an object or turn every receiver into a shared handle. A first parameter named `self` has the enclosing struct's type and borrows mutable caller storage, just like an ordinary struct parameter. Keep that mode in the signature.

Plain `point.translate(3, 4)` therefore changes `point`; there is no hidden receiver copy. Use `var working = copy point` before calling a method when independent storage is wanted. Declare `func get(const self: Point) -> i32` to borrow read-only. Call `point.get()` without a prefix. Repeat `const` on a separate implementation. During migration, legacy `self: ref Point` and `self: const ref Point` still use `(ref point)` and `(const ref point)` respectively. A read-only view cannot provide the mutable borrow required by plain `self`.

Select the receiver storage before evaluating later arguments. In-place updates by later arguments are visible when the method runs, but invalidating the selected address is rejected. Keep a fresh computed receiver alive through the call, then release its temporary ownership. Existing argument-lifetime rules apply; a borrow is neither ownership transfer nor lifetime extension.

A method without `self` is static and is selected through the type namespace, as in `Point.origin()`. Type-namespace lookup is not a runtime receiver expression. Such a method has no hidden instance and no special construction privilege. A factory still has to supply required fields normally.

### One declaration, one body

Support inline bodies and a semicolon declaration followed by a qualified implementation:

```lyric
struct Pair {
    left: i32
    right: i32
    func sum(self) -> i32;
}

func Pair.sum(self) -> i32 {
    return self.left + self.right
}
```

This is one callable. Preserve the declared member symbol as the authority used by calls, type checking, and IR. Add a separate reciprocal `implementation` relationship from that symbol to its implementation syntax. Its `refs` membership retains one counted node. Use `implemented_symbol` for reverse navigation; do not replace its declaration or register another function under the qualified spelling. Retire derived IR before detaching the body. Removing the membership releases its count; another syntax owner may still retain the node.

Collect nominal declarations and their members before matching qualified bodies. Resolve the qualifier to the actual struct and the member to its existing callable. Reject an undeclared member, a second body, or a missing required body. Match parameter count and names, canonical parameter types, reference modes, receiver status, and result type. The checker uses `LYC342` for these separate-body contract failures.

Parameter names must match exactly, along with their order, types, and reference modes. The declaration supplies the callable's contract; the implementation binds those same names inside its body. Resolve signature types outside body-local names so parameter bindings cannot change the meaning of a type. Check duplicate and shadowing rules on the declaration. Once the names and types match, reuse the declaration’s parameter symbols in the implementation. `self` is not an arbitrary ordinary parameter rename: whether a parameter is the receiver must agree.

Try declaring `func f(self, var x:i32);` and implementing `func S.f(self, x:ref i32) { x=1 }`. Both inputs lower to an address. Even the checked type, `Acquisition.Ref` and writable access agree. But one contract requires `s.f(x)` and the other `s.f(ref x)`. In `semantic_implementation`, compare the modifier on the declaration (via `semantic_parameter_modifier`, as in `semantic_input`) with the incoming annotation for this mode. Reject either mismatch before attaching the body. No extra field on every symbol is needed.

Checking and lowering select the actual body through the relationship, but call operands still name the original member. Lower that callable once. A wrapper function would duplicate identity and introduce an unnecessary second call boundary; replacing the declaration would lose the contract being checked.

The language specification permits declaration and implementation files in different directories of one explicitly configured package. This chapter's verified CLI increment exercises the syntax and matching within a single source file. Directory layout is not package identity, and these tests do not establish a multi-file package loader. Preserve that distinction when extending the driver later.

## 5. Ask separate questions about layout, ownership, and defaults

A canonical type graph supports several queries, but those queries do not follow the same edges. Keep their contracts explicit in `src/common/semantics.ly` and implement them in the semantic module. Compute these properties from the authoritative type and field relationships rather than introducing mutable cached flags that must be repaired when declarations change.

### Can this value fit in finite inline storage?

`HasFiniteLayout` follows tuple components and ordinary inline struct fields. It stops at array descriptors and object handles: those representations have fixed size without embedding their targets. Consequently, a struct containing an array of its own type can have finite layout; a struct containing itself directly cannot.

A chain of shallow declarations can exceed the parser’s nesting limit without nesting any syntax. Use an explicit depth-first work stack in `semantic_finite`. On entry check `layout_active` **before** skipping a type already linked to the analysis. An active type is an inline cycle (`LYC341`); a linked but inactive type is a completed dependency we can share. For a new record, link it, mark it active, schedule its exit and visit the inline dependencies. On exit clear the active flag but keep the link. Drain the temporary links and clear any remaining active flags even on failure. Otherwise a later pass over the same permanent types can see a cycle that no longer exists.

Collect field types before performing the complete layout check. Checking a declaration before a forward-declared dependency's fields are known could miss the cycle. Do not follow every reachable type indiscriminately: that would incorrectly turn an array's element type into an inline field.

### Does copying or discarding this value manage owned contents?

`HasOwnedContents` answers a different question. An array owns backing storage, so encountering an array is sufficient without expanding its element type. A counted class handle participates in retain/release ownership. A tuple or struct inherits owned contents from ordinary components. Ordinary object handles do not acquire counted ownership just because they appear inside an aggregate.

Use this classification to select the existing recursive copy and cleanup operations. Copy arrays according to their independent-storage contract, retain counted handles. Cleanup mirrors ownership, not arbitrary reachability. Replacing one selected field releases that field's previous owned value, not its siblings. A partial-field update must never be recorded as proof that the whole holder is empty. In `ir_whole_slot`, require both zero array depth and the same canonical type as the root. Selecting an inline field does not increase array depth, but finite layout prevents a proper inline descendant from having the enclosing type.

### Can array growth create a valid new element?

`HasDefaultValue` is deliberately stricter than cleanup-safe initialization. Scalars have their typed zero or unit defaults. An array has an empty descriptor default without constructing any elements. A tuple defaults if and only if all its components default. Nominal structs and class handles do not implicitly default.

In `src/semantics/types.ly`, ask `semantic_contents` for a counterexample with `MissingDefault`. Reuse the table's `query_types` work queue. Enqueue a component only if its `query_table` link is absent. Keep processed entries linked until the search ends, then remove every entry, even on an early match. A class or struct fails immediately. Stop at an array without visiting its element.

Why keep the processed entries? Start with `a = (1, 2)` and repeatedly form pairs `b = (a, a)`, `c = (b, b)` and so on. Each level adds just one canonical tuple type but doubles the number of paths to `a`. The default query needs one answer per distinct type, while copying an actual value must still handle both positions.

Thus `([Point], i32)` can default: its first component is an empty array, not a constructed `Point`. `(Point, i32)` cannot. A struct remains nondefaultable for growth even when all its fields have declaration defaults. Array resizing must not silently become a loop of arbitrary struct initializer calls.

For a nondefaultable element type, reserving capacity, appending explicitly supplied values, and shrinking remain legal. Growth that would expose unspecified new values fails with `LYR011` before mutation. Unsafe mode does not waive this initialization rule. For defaultable elements, initialize every newly live slot, including previously used slots exposed again after shrinkage; stale bytes are not a default value.

## 6. Borrow storage without storing a borrow

Suppose a helper updates a point in an array. It needs access to the selected point for the duration of the call. It does not need a field that can remember the address of that point after the array grows.

```lyric
struct Point { x:i32 }
func update(point:Point) { point.x=9 }
func example() {
    var points=[Point { x:1 }]
    let saved=copy points[0]
    update(points[0])
    assert(points[0].x==9)
    assert(saved.x==1)
}
```

The selection produces an address in IR. The call borrows the actual slot. The copy reads the slot into independent storage. If a later argument could resize `points`, the checker must protect the already selected address through its last use. Do not evaluate the index again to manufacture a replacement address. The compiler needs addresses; the record does not.

### Let the formal choose the operation

For `func increment(var n: i32)`, the call `increment(counts[index()])` must select one initialized writable slot of exactly that type. Check the place without widening it. Lower the address at this argument position, evaluating `index()` once. A literal has the right type but no caller slot. A later argument that grows `counts` can invalidate the selected address before entry.

For `const n: i32`, save a value instead. For `const items: [i32]`, borrow the descriptor and reject writes and forwarding to a writable parameter. If a later argument changes the first element from 3 to 9, a previously evaluated scalar input `items[0]` still supplies 3; a read through the array parameter sees 9. Read-only access does not freeze the owner.

Keep the call contract on the parameter declaration. In Edition 2 follow the formal's declaration to the modifier when choosing an address for `var`; preserve read-only access on the checked storage. Do not infer source syntax from an IR address. Plain aggregate inputs and `var` can both use an address, yet only the latter always requires an existing writable slot.

### Reject the type, not the first escape

In `src/semantics/declarations.ly`, resolve parameter access separately before passing the underlying value type to `semantic_read_type`. When the reader itself encounters a reference prefix, diagnose `LYC343`. The same reader descends through tuple components and array elements. Thus even an unused `struct Bad { slot:ref i32 }` fails. So does a read-only reference: prohibiting writes cannot keep the target alive. Do not wait for construction, a return or an array insertion to discover the problem.

A class handle is an object identity, not the address of the variable holding that identity. Use a class when several records must identify the same object. Retain the class lifetime and persistent-storage restrictions from Chapter 9. An owned array descriptor also remains legal: copying its owner copies its live elements according to their own ownership rules.

### Why this boundary matters

If a record could contain an address, copying it would copy the address. A subsequent whole-record assignment could change the original's target while a saved copy still pointed at the old slot. Two fields of identical type could then have different invalidation histories. Prohibiting the stored address avoids that entire problem. It does not excuse the existing checker from validating a selected destination across right-hand-side effects, a borrowed argument across later arguments or an outgoing value across cleanup.

## 7. Carry aggregates through the IR-backed C emitter

Keep the Chapter 9 pipeline: checked source lowers into the actual IR, and validated IR drives C emission. Do not introduce a second source-tree emitter for tuples, structs, or defaults. `NewTuple` and `NewStruct` assemble saved operands; selectors produce addresses; copy, move, and drop retain their explicit ownership meanings. Struct selection names the actual field declaration, not a string that the backend resolves again.

### Discover broadly, order narrowly

Generate a named C record for each canonical aggregate type needed by the program. Discovery must follow array elements as well as inline fields: those types can require emitted operations or pointer declarations even though they do not contribute inline bytes to the containing record.

Definition order answers a narrower question. Order records by inline aggregate dependencies only. An array field is a descriptor and does not require its element record to be complete at that point. Publish every record's `typedef struct` name first, then emit record definitions in inline dependency order. This supports recursive references without admitting infinitely large inline values. Semantic layout validation has already rejected the latter.

When an aggregate lives in a class field, the outer selection is a deferred class place. Resolve that place to a fixed address before selecting a nested tuple component or struct field; the nested selection must not consume an unresolved place. Preserve the established receiver and assignment evaluation order. During class destruction, release aggregate fields recursively with the same tuple/struct cleanup operations used for owning local holders, rather than treating them as scalar counted handles. This releases their arrays and counted contents exactly once, after the user finalizer and relationship teardown.

Represent tuple components and struct fields in their established order. An empty Lyric struct needs a private byte because C11 forbids empty records; that byte is not a language field and cannot become selectable or affect semantic field counts.

### Copy owned storage and preserve object identities

Use the child-first order twice in the same field loop in `emission_records`: spell the field and decide whether its parent needs copy and drop helpers. An array always owns backing storage, a class needs management exactly when counted, and an inline record already has its answer. Set `output_managed` on the parent if any field needs management. Look through array descriptors for the leaf helper only **after** all record definitions are complete. Declare all needed helper prototypes before emitting any bodies: an array can lead back to its own enclosing record.

Why not ask `semantic_owned_contents` afresh for each record? On a chain of *n* inline records ending in one scalar, that visits *n* + (*n* − 1) + … + 1 records just to learn that no helpers are needed. Instead pay one Boolean per canonical type until temporary extensions are available. Initialize it to false and reset it in `ir_clear_types` before removing the output membership. It describes this emission only, never the permanent key.

Use the same component descriptions for all three operations:

- Empty a holder with a typed C zero initializer. In Edition 2 both a null AoS pointer and SoA index zero represent empty handles, including inside nested records. No generated empty function is needed. This is not permission to default-construct a source value.
- Copy applies the existing type-directed copy to each ordinary component. Arrays receive independent backing storage, counted handles retain their sharing semantics, and nested aggregates recurse.
- Drop detaches the old value and empties the holder before releasing the old components in order. A hook cannot find the old contents still in the holder.

Do not replace those operations with a shallow byte copy for aggregates that own arrays.

Selecting an inline field takes the address of its slot. The address is an intermediate compiler result for a load, a store or a borrow, never a storable field value.

### Check the result after cleanup

Field defaults return values. Save the result before cleanup, then check it at the outgoing transfer. Cleanup can invoke a finalizer that destroys an ordinary object needed by the result. A successful check at the earlier evaluation point cannot establish that the saved result is still usable.

## 8. Exercises and completion checks

### Have the candidate read its own source

From `edition-2`, use the binary you just built and a new receipt path:

```sh
python3 tools/self_source.py build/O2/lyric build/self-source.jsonl
```

The driver takes one input at a time. The runner discovers tracked `src/**/*.ly` files including the entry point, reads working bytes, and invokes `--parse` separately for each. Stage new compiler sources before running it. It then invokes `--check src/main.ly` even if a parse failed. It records each result, verifies the inputs stayed fixed, and returns nonzero if either stage fails. Inspect the individual results; never turn an arbitrary nonzero exit into a pass.

Our first candidate parsed 61 of 68 files. Six used `ffi func` and one used `extern "C" func`. The bootstrap had already compiled those same files. Teach declaration dispatch to recognize the prefixes and let the function parser retain the ABI string under the `extern` modifier. Still require `func`. This records the contract without treating foreign code as an ordinary checked body.

The revised development candidate parsed all 68 files. The entry check failed with `LYC306` at line 1, column 9, an unsupported top-level construct. That is a semantic limit, not another parser failure. Require complete parsing now, report the deeper result separately, and investigate regressions as the compiler grows. Neither this count nor this diagnostic is a permanent expectation. Parsing individual files is not loading a package or rebuilding the compiler.

### Build in stages

Extend the accepted Chapter 9 implementation. Preserve the independent graders and their comparison rules. Report a suspected grader error rather than changing expectations to match the candidate.

Implement the increment in checked stages:

1. Extend the permanent canonical identities from Chapters 4, 7 and 9 with compound types. Preserve complete keys, collision checks, reciprocal links, refusal without mutation and analysis teardown without type retirement. Extend `--inspect-ir` with the documented type table without breaking older inspection fields.
2. Add ordered tuple types and values, numeric selection, and nested declaration destructuring. Preserve one evaluation, exact shape checks, no shadowing, and named ownership before discard cleanup.
3. Add nominal struct declarations, finite-layout validation, named construction, fresh declaration-scoped defaults, and independent value copies. Keep written evaluation order separate from declaration storage order.
4. Implement the established borrowing, explicit-copy, and explicit-reference receiver modes and separate qualified bodies on the original callable identity. Match complete signatures, including parameter names and acquisition modes. Retain the existing CLI scope; these checks do not require inventing a package loader.
5. Carry aggregates through the real IR and C backend, including recursive owned contents and borrowed call arguments. Implement the approved array-growth default query rather than treating cleanup-safe storage as a public value.
6. Reject stored references during value-type resolution. Verify that borrowing a nested record still updates the caller and that an explicit copy remains independent.

### Run the public checks

Run from `edition-2` with Python 3.10+, a C11 compiler, and the already provisioned .NET 10 host and compatible Release bootstrap. Export `DOTNET` and `LYRIC_BOOTSTRAP` as absolute paths to the host and DLL. The DLL must understand `var` and `const`, keep counted arguments alive in the caller and support `--header-out`. Its standard library must be beside it. Do not restore or download dependencies.

```sh
(
    set -eu
    for opt in 0 2; do
        OPT=$opt bash build.sh
        exe="build/O$opt/lyric"
        for test in ch01/grade ch02/tokens ch02/unicode ch03/recognition ch03/trees ch03/boundaries; do
            python3 "graders/$test.py" -- "$exe"
        done
        python3 graders/ch04/check.py --chapter=9 "$exe"
        python3 graders/ch05/run.py "$exe"
        python3 graders/ch06/run.py "$exe"
        python3 graders/ch06/unsafe.py --chapter=9 "$exe"
        python3 graders/ch07/run.py "$exe"
        for test in ir ownership c_emission discarded_result; do
            python3 "graders/ch08/$test.py" "$exe"
        done
        for test in run check layout allocation ownership ir_ownership ir_c_emission; do
            python3 "graders/ch09/$test.py" "$exe"
        done
        for test in canonical tuples structs struct_values borrowed_structs; do
            python3 "graders/ch10/$test.py" "$exe"
        done
        python3 graders/ch10/array_defaults.py --chapter-only "$exe"
    done
    python3 graders/ch01/check_comparisons.py
    LYRIC_CANDIDATE_ROOT="$(cd .. && pwd)" LYRIC_LEXER_COMMAND="$(python3 -c 'import json, os; print(json.dumps([os.path.abspath("build/O0/lyric")]))')" \
        NODE_PATH="$(cd .. && pwd)/tools/peg/node_modules" \
        node tools/peg/test.mjs graders/ch03/cases.json
)
```

Use the provisioned Node and Peggy installation for the last comparison. The two `--chapter=9` switches select the earlier retained cases, not the compiler version. The canonical grader includes its corruption selfcheck. `--chapter-only` includes eight retained cases **and** four temporary struct-growth refusals; Chapter 19 replaces those four with positive cases. Stop on a failed command; skipped checks are not passes. Run the separate self-source exercise above for each binary with distinct new receipt paths, so an unsupported entry check cannot hide a skipped grader.

The four growth exceptions above are chapter-only; the old stored-alias inventory was retired in favor of declaration refusals. Their stable identifiers and full inputs live in the public Python files. `graders/ch10/README.md` gives the exact inspection schema and comparison contracts. Canonical inspection compares JSON structure and links, not record order or formatting. Struct declaration checks exercise `--check-library`. Runtime suites require successful C emission and C compilation, then the expected exit code, exact stdout bytes, and required stderr at both `-O0` and `-O2`. Intended compiler rejections require exit 1 and the specified located diagnostic, not merely any nonzero exit. Array-default runtime rejections require the exact `LYR011` diagnostic contract in the guide; they also run in unsafe mode. Crashes, timeouts, and unrelated errors fail.

Passing these commands establishes the tested behavior, not all architectural properties. Review actual Common declarations, ownership links, refusal paths, destruction, and the main execution paths against this chapter. Public identity output cannot prove collision handling or internal pointer identity; execution success cannot establish complete reclamation or sanitizer safety. The practical walkthrough and human acceptance remain distinct from automated checks.

### Compare the implementations

Compare the original C# compiler from `1aa497c` to `0ea3d8e` with the Lyric changes under `edition-2/src` from `bd45a3e` through `0a28ce0`. Split the latter at the parent of `9dcc461` and resume after that commit to separate the 51-file parameter migration. The C# diff adds 4,862 lines and removes 762. The two Lyric diffs add 1,921 and 65 and remove 419 and 53, respectively. These are source changes including comments and formatting, not counts of algorithms. The subsequent five-line separate-body correction is outside those numbers.

- **Common and parsing.** Edition 2 extends existing canonical identities and already parses much of the composite syntax. It also changes parameter syntax and foreign declaration dispatch for the compiler’s own sources. The original added a canonical type implementation here. Neither comparison includes generated C.
- **Checking and lifetime.** Follow the declaration through the scope index, checked facts, lowered selection and cleanup. The original `Semantics/Check.cs` also tracks stored references with `ReferenceOccurrences` and `MergeStorage`. Rejecting those types removes that work, not the need to check addresses across effects. An omitted default is a call: include its effects even when no call appears in the source.
- **IR.** Compare the original per-argument field search for borrowed fields with `NewStruct` validation in `src/ir/operations.ly`. Walk the operand list once alongside indexed components. Require exact types, values rather than addresses, and `Move` for managed components. Ownership queries can still traverse nested types. One `DropRecord` covers both record kinds. For inspection, C# grows a list and indexes it with a dictionary; Lyric uses each type’s `output_types` membership index directly. Both discover children while writing. Lyric must explicitly clear temporary memberships before another use of the permanent table.
- **C output.** Both emit calls to child helpers rather than expanding all paths inline. The child-first computation in Section 7 replaced repeated ownership searches. On one-field chains ending in a scalar, two development runs at 2,048 records went from 71.6–73.9 ms to 9.3–9.5 ms for emission. Generated C matched byte for byte at 512, 1,024 and 2,048 records. This comparison is between two Lyric versions.

### Time the same work

For a repeatable workload, generate 0, 128 and 256 copies of this group, suffixing both names with the group number starting at zero. Call every `exercise` in order from `main`, then `println("ok")`.

```lyric
struct Record {
    items:[i32]=[3,4]
    scale:i32
    func update(self) { self.items[0]=self.scale }
}
func exercise() {
    var record=Record { scale:9 }
    let saved=copy record
    record.update()
    let (a,b)=(record.items[0],saved.items[0])
    assert(a==9)
    assert(b==3)
    print(".")
}
```

Time a fresh process with stdout redirected to a file, alternating compiler order. Use `--check FILE` and `--emit-c FILE` separately, adding `--fast` **after** the operation for the compatible Release C# bootstrap only. Discard one warm-up and take the median of five further runs. Require success and empty stderr. Outside the timing, compile the first C output from each compiler at each size with `cc -O0` and check for one dot per group followed by `ok` and LF.

Measured milliseconds on Darwin 27 arm64, .NET SDK 10.0.403, native O2 at `0a28ce0` before the separate-body correction:

| Groups | Lyric check | C# check | Lyric emit | C# emit |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 2.749 | 433.814 | 2.588 | 553.343 |
| 128 | 9.957 | 504.451 | 16.191 | 706.107 |
| 256 | 17.657 | 569.197 | 30.056 | 954.508 |

At 256 groups (83,818 bytes), the ratios were 32.2× for checking and 31.8× for emission. Even the zero-group program costs hundreds of milliseconds under .NET. These are whole-command comparisons, including startup and different checking policies, not algorithm speedups, peak memory measurements or timings of the generated programs.

## 9. Take it for a Spin

From `edition-2`, with the optimized development compiler already built:

```sh
(
    set -eu
    spin=$(mktemp -d "${TMPDIR:-/tmp}/lyric-spin10.XXXXXX")
    trap 'rm -rf "$spin"' EXIT

    cat > "$spin/composites.ly" <<'LYRIC'
struct Point { x:i32; y:i32=4 }
func update(point:Point) { point.x=9 }
func main() {
    var point=Point { x:3 }
    let saved=copy point
    point.x=8
    assert(saved.x==3)
    assert(saved.y==4)
    assert(point.x==8)
    print("value copy stays independent\n")

    update(point)
    assert(point.x==9)
    assert(saved.x==3)
    print("parameter updates caller storage\n")

    var pairs:[(i32,i32)]=[]
    pairs.resize(2)
    let (first,second)=pairs[1]
    assert(first==0)
    assert(second==0)
    print("tuple growth constructs defaults\n")
}
LYRIC
    build/O2/lyric --emit-c "$spin/composites.ly" > "$spin/composites.c"

    clang -std=c11 -O2 "$spin/composites.c" -o "$spin/composites"
    "$spin/composites"
)
```

Expected output, with exit status zero:

```text
value copy stays independent
parameter updates caller storage
tuple growth constructs defaults
```

Why can `update` change `point` without changing `saved`? Trace the borrow at the call and the independent snapshot created by `copy`. The tuple array can grow because both scalar components have defaults. An explicit field default on `Point` does not authorize implicit array growth.
