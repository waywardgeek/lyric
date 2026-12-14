# Chapter 9 — Classes, Ownership, and Finalization on IR

<!-- common-diagram:start -->

![Class scopes and nominal types. Text relationships and class descriptions follow.](figures/ch09-common.svg)

**Changed classes.** No new class-definition object is introduced: a class is a `SemanticSymbol`.

- **SemanticSymbol:** the class declaration identity owns its member scope and maintains the reverse link from its canonical nominal type.
- **SemanticScope:** a member scope has both analysis and class owners; it retains both back-references.
- **SemanticType:** Permanent nominal identity, linked nonowningly to the live class symbol.
- **IrFunction:** The program and actual class symbol own a generated destruction body. Ordinary methods keep the Chapter 8 declaration role.

[Text relationships and source fields](figures/ch09-relationships.md).

<!-- common-diagram:end -->

<!-- canonical-forward-link -->
**Canonical model extension:** This chapter adds nominal declaration identities to the canonical types introduced in Chapters 4 and 7. Chapter 10 extends that same model with tuples, initializer scopes, and separate body identities; it does not replace the type model.


## Introduction

This chapter introduces some of the secret sauce I expect Lyric to use to win application-level benchmarks. Not a clever expression optimization. Not a benchmark trick. We are going to change how ordinary programs store and allocate their objects.

C++ lets you customize memory allocation. In my experience, most application code does not. The facility exists, but getting the benefit requires somebody to design the allocator, integrate it, and keep using it correctly. I want that work built into Lyric's normal class storage, not reserved for the programmer who has time to replace the defaults.

Lyric keeps storage for each class together and reuses freed object slots through a per-class free list. In this chapter, the array-of-structures layout uses slab-like chunks; the structure-of-arrays layout uses separate field buffers. Both reuse slots rather than send every object creation and destruction through the general-purpose allocator. The layouts differ, but the policy is deliberate: class storage is the default, not an optional optimization project for every application.

In theory, retaining freed slots could waste memory. In practice, I have yet to run into an application where these free lists increased memory consumption—and I have been using this approach since 1990, across roughly two million lines of code I have written. Memory grows over time. It is what I keep seeing in real systems. Storage released by one object is useful for the next object of that class.

That experience does not make retained memory free. A class's high-water allocation can outlive the workload that needed it. An especially clear case is when we no longer need any instances of that class. Returning that storage is a separate lifecycle problem; reusing individual slots does not solve it.

There is another capability I want later: dynamic class extensions. Being able to extend every existing object of a given type on the fly is tremendously useful. Trust me, I want it. We do not need it for self-hosting, and it is not yet part of the language specification. We will not quietly turn that future idea into a requirement for this chapter.

SoA has an apparent disadvantage beside our chunked AoS allocator: its field arrays need room to grow. For these class backing arrays, our growth policy is simple: double the capacity, subject to checked allocation limits. That is not a change to the growth policy of ordinary Lyric arrays. But does reserving twice the space mean using twice the physical memory? Not necessarily. Virtual memory gives us an important advantage here.

Large allocations can reserve address space without immediately acquiring a private physical page for every page in that range. Linux's glibc allocator uses anonymous mappings for sufficiently large allocations; Apple's allocator and virtual-memory system also support demand-zero allocation. The exact allocator policy and page-fault mechanism differ. The useful principle is the same: untouched spare pages need not consume their full capacity in resident physical memory. We must preserve that advantage by not eagerly initializing spare slots or copying unused capacity during growth. Initialize objects when they become live, not merely because we reserved room for them.

That is why I do not regard doubling capacity as automatically doubling the memory bill. It is not a claim that SoA has zero overhead: page rounding, allocator metadata, previously touched storage, and moving a growing buffer still matter. Our earlier macOS sparse-mapping experiment demonstrated virtual reservation and selective access, not the resident-memory cost of this class allocator. We need to measure the allocator we actually ship.

The other half of the story is what each cache line contains. AoS puts one object's fields together. SoA puts the same field from successive objects together. Accessing two fields of a 1 KiB object does not load the whole object, but it can fetch cache lines containing mostly fields we do not need. Repeat that across many objects and we spend bandwidth carrying the wrong data. With SoA, those lines can instead contain the field values we are about to process. When we need most fields of one object together, AoS can be the better fit. This is why we build both layouts.

Use the accepted production representations from Chapter 14 at this first construction: stable AoS record pointers and zero-reserved SoA `u32` indices. Compact references reduce SoA handle storage; they do not define source ownership or require configurable handle widths. Debug identities remain a later integration lesson.

The allocation strategy goes beyond object slots. Our planned performance storage also keeps dynamic-array payloads for a particular field of a particular class together in a field-specific heap. If we are working through those arrays, why scatter them among allocations belonging to unrelated classes? Group the related data and give the cache a better chance of carrying what the program will use next, rather than unrelated junk. Access patterns and packing still determine the benefit, but this is exactly the sort of application-level locality I want the language to provide without hand-tuning every program.

Those field-specific payload heaps come after bootstrap; this chapter still uses separate C allocations for array payloads. Here we build the class storage, SoA layout, reusable slots, and lifetime rules that make the next steps possible. Object identity must survive backing-storage growth. A pointer into storage that moves must not. Fast allocation is not much use if we cannot tell the difference.

I want Lyric to become the world's fastest language for most complex applications. These are some of the design choices behind that ambition. We still have to earn the result on real programs, but we are not leaving their memory layout to chance.

## TL;DR

Extend your Chapter 8 compiler with standalone ordinary classes and counted `value class` objects. Add constructors, explicitly qualified fields and methods, ordinary destruction, destructor-only final hooks, and arrays containing object handles. Generate both chunked array-of-structures storage (AoS) and growable structure-of-arrays storage (SoA). The choice changes representation, not source acceptance or object identity.

An object reference identifies stable object storage: a record pointer in AoS, or a `u32` slot index in SoA. Neither representation is a pointer into a movable SoA field buffer. Copying a reference shares the object. Copying an array creates independent array slots, but its object elements still refer to the same objects. Ordinary references do not prevent explicit destruction. Counted references keep their object alive until their owning holders are released.

Extend the existing semantic model, ownership IR and structured IR lifetime walk. Do not create an alternate class checker, runtime type registry, or generated-allocator AST that must be checked a second time. Common declares the authoritative vocabulary and relationships; Semantics checks them; Emission implements the checked storage contracts; the driver selects the layout.

Start from Chapter 8, including its updated assertion and capacity prerequisites. If your preserved Chapter 7 endpoint predates those updates, first implement the revised Chapter 4/5 assertion contract, Chapter 6 unsafe contract, and Chapter 7 capacity/resize-zero contract from their public teaching and graders. This is an explicit prerequisite refresh, not permission to copy a newer target solution or claim an old student tested new requirements. The [public grader contract](../graders/ch09/README.md) is readable alongside this chapter. This chapter does not add object-to-object fields, relationship graphs, fallible constructors, nullable references, user generics, escaping references, concurrency, or complete structural destruction. Unsupported features must reject explicitly rather than acquire accidental semantics.

## Separate identity, ownership, and storage

A small ordinary class makes the source contract concrete:

```lyric
class Counter {
    count: i32
    func Counter(self, n: i32) { self.count = n }
    func add(self, n: i32) { self.count = self.count + n }
}
func main() {
    let original = Counter(1)
    let alias = original
    alias.add(4)
    assert(original.count == 5)
    original.destroy()
}
```

`let` fixes the handle binding; it does not freeze the object's fields. The class-named function initializes the new object and returns unit, while `Counter(1)` produces the handle. Destroying through one alias ends the object, not just that variable's association. A later use through the other alias is invalid. For counted ownership, declare `value class Counter` instead and omit explicit destruction: its holders determine when destruction occurs.

An integer value tells us what it is. Two class declarations with the same spelling in separate compilations do not denote the same type. A class type therefore carries the actual declaration identity. At runtime, two copied handles can denote one mutable object even when they are stored in independent variables or arrays.

Ownership answers a different question: does removing this holder release an object? For an ordinary class, dropping a local handle does not destroy its object. The program explicitly calls `object.destroy()`. For a counted value class, copying a holder retains the object and removing that holder releases it. A value class is not necessarily immutable, stack allocated, or cloned on assignment.

Storage lifetime is different again. A handle can survive class allocation while a pointer to one of its fields becomes invalid. An array field's descriptor and its separately allocated payload can have different invalidation events. Do not use one undifferentiated “reference is alive” flag for these facts.

This increment uses conservative class-wide destruction analysis. Destroying an ordinary instance may invalidate existing references of its class, including references contained in arrays. This deliberately sacrifices instance precision. Fresh construction establishes a new value; it does not revive older aliases, even if the allocator reuses their slot number.

## Extend the shared model with nominal identity

Extend the permanent canonical type table from Chapters 4 and 7 with nominal class types. A nominal `SemanticType` is itself the permanent identity; spelling is diagnostic information, not equality. The declaration syntax saves this identity separately from disposable checked facts, so rechecking the same surviving declaration reuses it. Distinct same-spelling declarations remain distinct. Initialize the complete key and cached hash before inserting a new identity. Array keys continue to use permanent element identity, and scalar predicates inspect the canonical kind.

A class declaration is already a semantic symbol. Give it a member scope rather than introduce a redundant class-definition object. The class and analysis both strongly own that scope, with maintained backlinks. A method reaches its declaring class through its member-scope parent; its parameter scope has globals as its lexical parent, so bare field names do not become lexical names.

The type's `class_symbol` and symbol's `nominal_type` form a maintained nonowning relationship. Analysis destruction detaches this navigation without destroying the permanent type. Permanent identities retain neither ordinary symbols nor declaration syntax. The canonical table indexes identities; it is not an analysis-owned reclamation list. This compiler-model lifetime is separate from object destruction emitted into C.

Resolved field and method occurrences use the existing two-parent `IdentifierBinding`, owned by syntax occurrence and symbol. Counted `SemanticFact` values hold permanent type/value information, not ordinary symbols. A destruction call carries a checked operation tag. Counted policy and the finalizer role belong to the actual class/member symbols, not a second registry. Functional implementations use Common's declared operations rather than sibling private helpers.

## Collect names before checking bodies

Continue the multipass checker:

1. Register builtins and collect every top-level function and class name.
2. Create each class's member scope and collect fields and methods after all nominal identities exist.
3. Resolve function and method signatures.
4. Check bodies and constructor initialization.
5. Lower and validate source and generated bodies together. Derive interprocedural lifetime effects to a fixed point, then diagnose unsafe uses with complete summaries.

Class members form a qualified namespace. Direct member lookup searches that namespace; ordinary lexical lookup skips it. A constructor can therefore have the class's name without weakening the language's general no-shadowing rule. Method bodies use `self.field`, not an implicit unqualified search for a field.

Instance methods take untyped `self` as their first parameter. Resolve it to the containing class's actual nominal type. Ordinary typed parameters and explicit `ref` parameters retain the earlier rules. Calls evaluate receiver first, then explicit arguments left to right. Parameter substitution and borrow obligations must account for the implicit receiver offset.

A same-name constructor body returns unit; the construction expression returns the allocated object handle. Do not require or accept a user `return self` as the construction mechanism. Allocate and establish `self`, execute the constructor, then produce the nominal result. An already constructed object cannot have its constructor invoked again as an ordinary method. This increment does not synthesize a default constructor: even an empty class needs an explicitly declared constructor before `C()` is legal.

## Initialization is not zero-filled memory

Fields in this increment have scalar or scalar/nested-array types, including strings. Field initializers and fields whose leaf is a class remain unsupported. Arrays of handles are supported in locals, parameters, results, and nested arrays; that does not silently authorize persistent object graphs.

Reuse branch-aware definite initialization for constructors. Every field must be assigned on each completing path, including explicit return and fallthrough. Only writes to the actual constructor `self` satisfy this obligation; writing another same-class object's field does not. A field read requires initialization. Copying or passing partially initialized `self` is rejected until all required fields have been initialized.

The allocator initializes cleanup-safe field storage, including empty descriptors. That prevents cleanup from interpreting arbitrary bytes as owned arrays, but it does not grant source permission to read an uninitialized field. Runtime defaults and semantic initialization obligations have different purposes.

The constructor's implicit result is a use of `self` after local cleanup. A helper or finalizer triggered during that cleanup must not be allowed to destroy the object and then return its stale bits as a successful construction result.

## Generate two payload layouts with the same lifetime rules

Use per-class generated allocation metadata with a high-water slot count and a free list. Each slot has free/live/destroying state and a free-list link; counted classes also have a reference count. Keep access to this metadata consistent with the physical handle representation. AoS metadata can be reached from the stable record; SoA metadata is selected by the compact index. A count does not widen the source handle.

For AoS, generate a record type containing all fields and allocate fixed chunks of records, retaining the existing 64-record chunk policy. Allocation selects a record and returns its pointer as the handle. Chunk bookkeeping may move, but existing records do not. Never compact live object slots.

For SoA, generate one growable field buffer per field. The same nonzero `u32` index selects its entry in every buffer; reserve zero for the empty handle. Reallocation may move a field buffer. Owned array fields contain descriptors in this buffer; their element payloads remain separately allocated by the Chapter 7 array machinery.

Class metadata, SoA field buffers, and the AoS chunk directory double their capacity when full, clamping the preferred capacity to the allocation-size limit. Ordinary source-level arrays retain their separate approximately 50% growth policy. Implement the class policy by computing the doubled request and passing it to the existing checked reservation helper; do not duplicate allocation failure handling. A first allocation requests at least the required count. Never initialize spare class slots: initialize only the selected object slot. Growth occurs after the previous buffer capacity has been used, so the allocator is not asked to copy an untouched spare half. This preserves an opportunity for demand paging, not a guaranteed resident-memory bound.

Allocation first pops a free slot. Otherwise it uses the next high-water slot, grows metadata and the required payload storage, and advances the high-water count only after successful allocation. AoS allocates a new chunk only at a chunk boundary. Reused slots do not consume new high-water positions. Preserve allocation-size and out-of-memory checks.

Keep empty-holder encodings distinct from source-level initialization: production AoS uses a null pointer and production SoA reserves index zero. Neither grants permission to read an uninitialized source object. Check representational slot exhaustion, allocation-size overflow, and allocation failure before publishing a new live slot, in safe and unsafe modes alike. Chapter 14 adds debug identity checks separately; debug identities do not change this production handle contract.

Expose `--emit-c --soa FILE` for SoA; ordinary `--emit-c FILE` selects AoS. The layout belongs to emission, not to a second semantic-analysis mode. Reject the layout option for unrelated inspection commands. Both representations must implement the same checked source behavior.

## Save handles across effects, not interior pointers

A direct field assignment evaluates the receiver before its RHS. Save the receiver's handle, evaluate the RHS, then resolve the current field storage from that handle before storing. This preserves evaluation order without keeping a movable SoA interior pointer across a possibly growing allocation. Saving a handle does not retain its object or permit access after destruction.

Likewise, generated methods access fields through their current `self` handle. Do not cache a SoA base pointer or movable metadata address across arbitrary user calls. AoS object records remain stable, but their lifetime still ends on destruction.

A deliberate `ref object.field` is different: it selects existing storage and retains that address. Such a borrow cannot be silently re-resolved after invalidation. The checker must ensure stability through its last possible use.

An array field owns its stored payload, but an ordinary read borrows that storage under Chapter 7's rules. Use explicit `copy` for an independent recursive snapshot. Field assignment selects the destination before evaluating the RHS; when the RHS produces a new owner, complete that value before dropping the old field and transferring the new descriptor. An explicit copied self-assignment therefore preserves the source until its copy is complete. Borrowed aliases do not become cleanup owners. Destruction drops owned fields after the final hook, resolving their current locations again after the hook's effects.

### Extend the operations, not the emitter’s knowledge of syntax

`SelectField` produces a Place: an evaluated receiver handle and the actual checked field symbol. Validate that the nominal receiver owns that field. Resolve a Place at use; `AddressOf` instead resolves once at acquisition. A store must still have a live receiver after RHS effects. For an indexed replacement, recheck captured storage even after releasing the old value: its finalizer can invalidate the container.

Evaluate a method receiver once before its arguments. For construction, evaluate explicit arguments first, then `NewObject`, then call the actual unit constructor with the allocated handle as borrowed self. Publish the handle, not the unit. Allocation can invalidate an earlier argument before the body uses it. Give allocation, method selection and field selection actual semantic identities, not class-name strings.

Validate construction in both directions. In this IR the next execution sibling
of `NewObject` must call that class's constructor. At a constructor call,
operand zero must be the preceding `NewObject` itself. Consider two successive
constructions of `C`. Redirect the second call's `self` to the first allocation:
the type still matches and the definition is available, but the second object
never gets initialized. Worse, a write to an old object can now look like a
write to fresh storage in the constructor's lifetime summary. Check the two
existing sibling links and the operand; no new identity or lookup table is
needed. Likewise, accept a call to a final hook only in the destruction body
owned by its class. Check that body's exact sequence separately.

## Destruction and final hooks

Ordinary `object.destroy()` takes no arguments. Record the resolved operation in its semantic fact; do not infer destruction from source spelling in the backend. Explicit destruction of a counted object is rejected: a live counted holder must not be invalidated by force-destroying its target.

A final hook takes only `self`, returns unit, and is unique per class. It is called only by generated destruction. Source calls are rejected; an application-controlled close operation should be an ordinary method. Finalization cannot cancel destruction or propagate a recoverable result. For example, a class can declare:

```lyric
final func finish(self) { print("released") }
```

The name `finish` is ordinary naming; the `final` modifier identifies the hook. Generated destruction calls it, but source code must not call `object.finish()`.

Generated destruction follows this order:

1. Defensively verify that the handle denotes a live slot.
2. Mark the slot destroying before invoking user code.
3. Invoke the checked final hook, if present, while fields remain accessible.
4. Re-resolve metadata and fields from the saved handle.
5. Release owned field values in reverse declaration order.
6. Mark the slot free and link it into the free list.

Predeclare a generated `IrFunction` per class alongside the source functions. Link it to its class, not a fabricated source declaration. Its unnamed receiver `Local` has the nominal instance type. The runtime wrapper performs steps 1–2. The IR body calls the actual hook if present, selects the fields **after** that call, emits their releases, executes `ReclaimObject`, then returns explicit unit. Reclamation only returns the slot; it must not hide a second cleanup algorithm. Both explicit `DestroyObject` and zero-count release dispatch through this path, even with no hook. Keep the caller’s diagnostic site distinct from the class declaration site. Emit prototypes before bodies for recursive dispatch.

Check the generated body against the declaration, not just one instruction at
a time. Suppose `first` and `second` are both byte arrays. A body that selects
`second` and then `first` but frees `second` twice can pass every individual
type check. Walk the fields backward and the instructions forward. For each
array field require a selection of that exact field on the loaded receiver,
then a release of that exact selection. Require reclamation of the original
slot, not of a newly loaded value, and the unit return with no trailing work.
No list of previously released fields is needed.

Never dereference a cached metadata pointer after the hook. Even a hook that merely constructs another same-class object can relocate metadata or SoA fields. A destroying state is necessary to detect reentry; a boolean live flag is insufficient.

A final hook may not transitively destroy or finalize any instance of its own class, including through helpers and counted releases. Compute this prohibition using the same transitive effects used for ordinary safety. Destruction of another class is permitted, but its effects propagate outward and can invalidate caller references. Runtime defensive failure uses the established located fatal reporting; it is not a replacement for static checking.

This is local standalone destruction, not the future relationship teardown algorithm. There are no parent detachments or strongly owned object children in the supported class-field subset. Do not teach a manual structural destructor as a workaround for relationships not yet implemented.

## Counted holders reuse the ownership machinery

A newly allocated counted object starts with one owning holder. A value read retains before making another holder. A move transfers the handle and empties the source. Release first empties the holder, then decrements the count; on zero, restore one **destruction hold** before entering the same generated destructor. In safe mode, guard count overflow before incrementing, with the distinct `LYR012` fatal diagnostic. This applies the normal no-overflow rule to reference counting; it is not a different arithmetic policy. The retain helper emits C directly, bypassing ordinary Lyric addition lowering, so it must explicitly emit this check for both AoS and SoA representations. In unsafe mode, omit the overflow guard but preserve the increment and all retain/release behavior. Empty internal holders release nothing.

Zero triggers destruction. It is not the count at which we run user code.
Suppose the last application holder releases a box. Decrement from one to
zero, restore one for teardown, and mark the slot destroying. If cleanup needs
a temporary counted holder, its retain and release take the count from one to
two and back to one. No retain ever has to resurrect an object at zero. The
hold spans the hook and all generated cleanup. It does not make the object
live again or permit a holder to escape. The destroying state still prevents
reentry. A borrowed field read needs no retain in the first place.

At `ReclaimObject`, exactly one reference must remain: the hold. The independent
IR evaluator checks this now; the later debug runtime checks it too. Reclaim the
slot directly, discarding the hold. Releasing it in the ordinary way would reach
zero again and start destruction a second time. Establish the hold in both safe
and unsafe code, not just in debug builds. Only the last release pays for the
extra write. Chapter 13 uses the same rule during relationship teardown.

Use Chapter 8’s lowering stack for arrays and counted holders together. Release in reverse acquisition order, not in groups by type. Emission translates these operations; it keeps no scope owner list. The caller owns counted snapshots, including ordinary method receivers, and any computed aggregate owners. Aggregate parameters borrow. Constructor and final-hook `self` are borrowed; neither creates another owner merely to execute that body.

Use `Ref` for a counted value read and `Unref` for release. Stage the incoming retained value before releasing the outgoing holder, even on self-assignment. A call observes a counted handle, never a `Move`. This includes ordinary method receivers. The caller holds the evaluated value, not the variable that supplied it.

Save the owner stack depth before evaluating the receiver or first argument. Retain each counted read immediately; reuse a fresh result's owner. In `use(box, replace(box))`, replacing the slot must not finalize the old object before `use` sees it. If a later argument returns early, ordinary exit cleanup still sees all the earlier owners.

After the call, set aside the secured result if it owns contents. For construction that owner is the new allocation, not the unit result of the constructor body. Release the remaining suffix in reverse acquisition order, including computed aggregate arguments, then restore the result owner. Check later uses against any destruction caused by those releases. Do not release value parameters in the callee. The generated final hook receives a load protected by the destruction hold, not a new owning argument.

A field Place can hold an owner for replacement without becoming a movable temporary.

For a named field receiver, borrow the handle to read the field; do not retain solely for that selection. A computed receiver is an owned temporary and must be cleaned at its actual scope boundary. Assignment uses the same rule for computed receivers as reading does.

Preserve ownership on every control edge: normal scope exit, return, break, continue, false loop-condition exit, short-circuit RHS completion, and conditional branch completion. A value-producing tail transfers its value; it is not a discarded expression. A genuine discarded owned result is released. Compute and protect a return value before cleaning the enclosing scopes, then check that cleanup has not invalidated an ordinary returned object.

The backend performs immediate updates at these ownership operations. This provides a useful helper-scope boundary for testing finalization. It does not define a universal ordering of unrelated finalizers for every future backend. Fatal termination still promises no normal cleanup.

## Arrays contain holders, not cloned objects

An ordinary object-array copy duplicates handles into independent slots. Mutating an object through one array is visible through another array's handle; replacing one array slot does not replace the other array's slot. Dropping ordinary elements does not destroy their objects.

For counted leaves, generate class-specific recursive copy/drop helpers. Above the leaf, copy or drop nested descriptors as before. At the leaf, copy retains each handle and drop releases each holder. The class is known at compile time: call its existing retain/release helpers, without a runtime type registry or a second reference-count implementation. Spare capacity owns no elements.

Before emitting these recursive helpers for a counted class `C`, follow
`nominal_type` to the permanent type and inspect its `arrays` children.
Even `[[C]]` requires the canonical type `[C]`. If there is no child, omit
both helpers. The converse need not hold: a previous analysis can leave a
permanent array type behind. Emitting an unused helper then costs some C
text but needs neither a new pass nor a flag to reset after failed emission.

Implement a full drop as a resize to zero. Take the entire old descriptor
and clear the public one before releasing anything. Free the detached backing
even when its initialized length was already zero.

For a shrink that keeps capacity, ask once when emitting the helper whether
cleanup can call user code. In `semantic_drop_calls_user`, follow array and
nullable elements, record components and the owning fields of counted classes.
Use the existing type-query queue so cycles terminate. Stop at a `final` hook;
a class without one can still own another class that has one. Ordinary handles
stop the walk: dropping the handle does not destroy its object.

If no callback is possible, shorten the live array and release the removed
slots backward in place. Keep the backing. Otherwise, if the length changes,
allocate checked scratch space for exactly the removed slots. Move
the suffix there with `memcpy`, then shorten the public length. This is a
transfer: the old tail is now spare capacity, not a second set of owners.
Do not retain it or release it again. At an outer level the slots are array
descriptors; at a leaf use the actual emitted element size.

For detached storage walk the slots backward, dropping each child or leaf,
then free the detached allocation. Why pay for scratch space? A finalizer can
reserve more space in the live array. A saved descriptor would still point
into the old allocation. After the first release, use only private storage;
even writing the new length on return could overwrite a callback’s change.

Reading a counted element must retain that selected handle before the temporary parent array is cleaned up. Moving elements into a literal, binding, return, or conditional result empties the moved source. Array replacement computes the independent RHS before releasing the old contents. Keep builtin lowering honest: calls borrow aggregate arguments, and inline `len` likewise leaves its evaluated array temporary owned by the caller. `capacity` observes selected storage without copying; a computed argument still has normal temporary ownership.

Non-nullable object handles have no default value. `reserve` allocates capacity without creating live elements; `push` supplies a valid handle. `resize` may shrink such an array but must fail before increasing its length, with `LYR011: array element has no default value`. This initialization guard remains in unsafe mode. An outer array whose elements are themselves arrays may grow, because those elements default to empty arrays rather than invented objects.

`resize(0)` releases all live elements and backing storage, including a reserved empty array. Truncate retains capacity. Copies remain tight at every nested level, as required by the observable capacity contract.

## Extend the structured lifetime walk

Extend Chapter 8’s structured IR traversal and change-driven interprocedural fixed point, not a per-expression event graph. Add object acquisitions, object uses, and class effects, including effects on evaluated argument temporaries and saved field receivers. Track class-leaf arrays as well as scalar handles. Reading elements after a class-wide destruction is unsafe even if the array allocation itself still exists.

Keep selected-storage invalidity, ordinary-object death, possible counted occupancy, and holder availability as separate direct scratch facts. Plain branch and loop frames preserve them; merge only continuing paths and include occupancy-only and availability-only loop changes. Touched membership records unconditional scratch cleanup, not ownership. Capture the traversal result before detaching and clearing all touched nodes on success or failure.

Give each effect two owners: the exporting body’s declaration and the affected
formal, field or class. Look up the fact before creating it. Keep payload change,
class growth and destruction as distinct causes. Suppose a helper allocates a
`C`, uses a reference, then destroys a `C`. The use follows growth but not
destruction. Combining the two causes would wrongly reject a reference into
the separately allocated payload of a `C` array field that survives growth. Attach each ordered
requirement to its particular effect and the used formal, with the use depth.

Schedule every body once. Remove the front declaration from the pending queue
**before** walking it so recursive changes can enqueue it again. Only a new
effect or requirement wakes dependents. Follow the selected function’s IR users
back to callers. For a final hook, that reaches the generated destruction body.
Who calls that body when a local goes out of scope? There is no source call.
Follow the class’s effects backward to bodies reporting destruction, skipping
those that only allocate. Pending membership coalesces repeated notifications.

Always discover effects. Then walk the body once per effect to find uses after
that effect, but only if there is a borrowed formal to name in a requirement.
Remember that an array parameter can borrow without an explicit `ref`. A
parameterless helper can still destroy an object. Its callers need that fact,
and its own local uses still need checking after the queue drains.

A whole-array local replacement is not an element read. It can establish a fresh value after the old ordinary objects were destroyed. In contrast, indexing into that old array, copying its handles, or reusing it after a slot is recycled remains invalid. Distinguish descriptor depth zero from contained-object use rather than exempting all array selections.

Class allocation invalidates potentially moving field-descriptor addresses. Apply this conservative acceptance rule in both layouts, even though AoS field addresses are physically stable. Class destruction invalidates every owner-dependent depth. Plain field assignments keep their saved-handle exception for address movement, but not for destruction of their receiver.

For an array field, use the actual field symbol as the root and retain nesting depth. Class growth invalidates its descriptor borrow at depth zero, not a separately allocated payload borrow at a deeper depth. Replacing or growing that payload invalidates its interior storage. Destruction invalidates both. This is the same distinction as an inner array descriptor stored in an outer array; it is not a new kind of fat reference.

Export field mutations as well as formal-reference mutations in helper summaries. Ordered obligations must handle a formal that aliases a field: replacing `object.items` and then using a reference into its old payload is unsafe inside the helper. Preserve unrelated-field and last-use controls rather than rejecting every helper involving a field.

Constructor initialization needs a narrow distinction, not a constructor-wide exemption. A store proven to affect only newly allocated `self` storage does not replace an existing caller object's payload; it still invalidates earlier local borrows of that fresh payload. A constructor may also take an existing same-class object as a parameter and mutate its fields. Those effects must reach callers, including mutations through aliases or helpers. Omit an outward mutation only when its fresh-storage provenance is established; the enclosing constructor or matching class name alone is insufficient. Constructor allocation still carries the class-growth effect before its body uses reference arguments.

For example, this library fragment must be rejected at the final use of `element`:

```lyric
class C {
    a: [i32]
    func C(self, others: [C]) {
        self.a = [1]
        if len(others) > 0 { others[0].a = [2] }
    }
}
func use() {
    let c = C([])
    let element = ref c.a[0]
    let other = C([c])
    element = 3
}
```

The first construction initializes only fresh storage. The second also replaces
an existing object's array through `others[0]`. The array parameter borrows
its handle elements; it does not clone their objects. That replacement releases the payload selected by
`element`. Class allocation alone is not the reason for rejection: the field
descriptor can move without moving its separately allocated element payload.
The constructor's existing-object mutation must reach the caller and invalidate
that payload borrow. Track the same distinction through aliases and helper
arguments. A passing public suite does not replace this source-level reasoning;
this counterexample was found during the student's own review after an earlier
public pass.

## Cleanup effects require possible occupancy

A declared counted type alone does not mean a holder currently owns anything. Use the IR analysis to track possible occupancy separately from definite initialization. Counted value parameters and constructor/final receivers have no callee cleanup obligation. Register uninitialized locals as empty. Each executed declaration resets its holder state, including on loop iterations.

A conditional value needs one result identity shared by its continuing branches. Transfer the selected tail into that identity before branch cleanup, then check its validity after cleanup and after any enclosing `else if` condition-scope cleanup. Do not acquire a fresh result identity at expression completion: that would revive an ordinary reference invalidated by a final hook. Apply this to class-leaf arrays as well as scalar object results, just as an explicit return preserves and checks its result across cleanup.

At a join, union possible occupancy. A cleanup event applies finalization effects only if its holder may be occupied. Moves empty the source obligation. Replacement releases the old occupant before installing the new one. This does not require proving exact alias counts: any potentially last release conservatively includes the object's final-hook effects, while retained counted aliases are not invalidated as ordinary references would be.

Occupancy belongs to the owner selected by a storage path, not to the symbol spelling an assignment. Writing through `let r=ref a` must update `a`'s cleanup holder. A depth-zero replacement releases and replaces that whole holder; a deeper store may populate its containing owner but cannot declare all sibling elements empty. Chained aliases and aliases of nested descriptors use the same root-and-depth rule.

For a concrete trace, start with `var a: [V] = []`, where `V` is counted, then bind `let r = ref a` and assign `r = [V()]`. Initially `a` owns no elements. The alias owns no array; it selects `a`'s descriptor. The store moves the new array into that descriptor and marks `a`'s holder possibly occupied. When the scope ends, cleaning `a` releases its element and may run `V`'s final hook. Marking only `r` occupied would miss that effect, because references do not own the selected value.

Arrays add partial removal. A shrink can release elements without proving the whole array empty. Known-empty literal trees contain no counted leaves, but later pushes, indexed replacement, or helper mutation may populate them. Update occupancy for those operations; an empty-literal special case alone would be unsound. Unknown calls and array contents remain conservative.

Lower cleanup once for both analysis and emission. The first `if` condition belongs to the enclosing statement or value-expression region: its temporary owners survive the selected arm. A nested `else if` condition has its own branch-local region and releases its owners before leaving that branch. Loop condition temporaries survive the body but are released on false exit, backedge, break, and continue as appropriate. Short-circuit RHS temporaries release before the join, while the skipped edge creates no owners. Computed field receivers participate whether selected for reading or writing. Generated cleanup and final hooks cannot be invisible effects simply because their calls are absent from source syntax.

## Exercises and completion

Build the increment in the sequence above, keeping both layouts working together. Extend your own Chapter 8 solution. Form a design from the chapter, and use the supplied C# reference to clarify contracts, challenge algorithms, and find missed cases; prefer idiomatic Lyric over mechanical translation. Reference assistance is intentional, not a blind reconstruction test. Read the public graders and fixtures, which are requirements, not hidden tests. Do not modify their expected results to make your implementation pass.

Keep Chapter 8’s inspection schema, independent evaluation and C translation. The ownership evaluator relocates storage on allocation. Its deliberate defects must expose a wrong same-named method, omitted hook or premature reclamation. Check hook counts independently of emitted calls. Run all retained checks, with Chapter 4 and Chapter 6 selectors at `--chapter=9`, plus these commands from `edition-2`:

```sh
set -e
for compiler in build/O0/lyric build/O2/lyric; do
    for check in run check layout allocation ownership ir_ownership ir_c_emission; do
        python3 graders/ch09/$check.py "$compiler"
    done
done
```

All class cases are retained; there are no chapter-only exemptions. The current static inventory is 154 cases. The layout inventory has 49 successful programs plus two default-growth failure programs tested in both safe and unsafe modes, giving 212 executions across both layouts and both optimization levels. See the grader contract for exact exit, output, diagnostic, timeout, and allocation-count comparison rules. A crash or unrelated rejection is not an expected failure.

The allocation grader compares one cycle with 257 cycles to detect failure to reuse slots. The ownership grader compares outstanding allocations for ordinary, counted, and counted-array workloads. These are bounded observations, not proofs of universal leak freedom or class-backing reclamation at shutdown. An optional sanitizer run is:

```sh
CC='cc -fsanitize=address,undefined -fno-sanitize-recover=all' \
  python3 graders/ch09/layout.py build/O0/lyric
```

Structural review remains necessary: trace nominal backlinks, constructor refusal, complete model destruction, counted transfers, and every cleanup edge. Runtime tests cannot establish that Common owns the declarations or that a hidden duplicate field is absent. Observed C execution so far is on Apple Clang ARM64; do not claim x86 execution or a performance advantage from the layout switch alone.

## Take it for a Spin

From the Edition 2 root with `build/O2/lyric` built, run this in a fresh shell.
Predict who releases the ticket if `take` never starts. The temporary directory
keeps the source, IR, C and binaries for inspection.

```sh
set -eu
work=$(mktemp -d)
cat >"$work/ticket.ly" <<'LYRIC'
value class Ticket {
    func Ticket(self) {}
    final func finish(self) { print("drop;") }
}
func take(ticket: Ticket, n: i32) { print("call;") }
func attempt(stop: bool) {
    take(Ticket(), if stop { return } else { 1 })
}
func main() {
    attempt(true)
    print("|")
    attempt(false)
}
LYRIC
build/O2/lyric --inspect-ir "$work/ticket.ly" >"$work/ir.json"
for layout in aos soa; do
    set --
    if [ "$layout" = soa ]; then set -- --soa; fi
    build/O2/lyric --emit-c "$@" "$work/ticket.ly" >"$work/$layout.c"
    cc -O2 "$work/$layout.c" -lm -o "$work/$layout"
    "$work/$layout"
    printf '\n'
done
printf 'Inspect %s/ir.json\n' "$work"
```

Expect `drop;|call;drop;` twice, once per layout, then the inspection path.
The bar separates two calls to `attempt`. Follow the region's `children` in
execution order, not the labels in the arena. Follow `operands` back to the
holder. Here is the ownership path, omitting the scalar instructions:

```text
Ticket() → caller owns temporary
    stop → Unref temporary → return
    else → yield 1 → take observes temporary → print call;
                   → return to caller → Unref temporary
```

Both `drop;` events come from the caller. Delaying construction would skip
its side effects on early return. Transferring ownership would complicate
both paths. Evaluate now and leave the temporary on the caller's cleanup
stack until the call finishes or control leaves early. Check the IR: the
output alone cannot tell us which function released the ticket.

### Sources for the virtual-memory discussion

- [Linux malloc documentation](https://man7.org/linux/man-pages/man3/malloc.3.html): glibc's large-allocation mapping policy is an allocator implementation detail, not a universal C or Linux guarantee.
- [Apple, Tips for Allocating Memory](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/ManagingMemory/Articles/MemoryAlloc.html): archived explanation of demand-zero large allocations and lazy initialization with `calloc`. Its historical thresholds and page-size examples are not current platform requirements.
