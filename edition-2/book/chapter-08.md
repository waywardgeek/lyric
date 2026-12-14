# Chapter 8 — Make Execution Explicit

<!-- common-diagram:start -->

![IR ownership and ordered structure. Text relationships and class descriptions follow.](figures/ch08-ownership.svg)

![IR retains checked meaning. Text relationships and class descriptions follow.](figures/ch08-meaning.svg)

**New data structures.**

- **IrProgram:** The execution representation owned by one semantic analysis. Owns the source-function bodies.
- **IrFunction:** Owns every node in one function arena, even detached drafts. Its body link selects the root region; its source declaration link identifies what it implements.
- **IrNode:** One typed operation or structured region. The function owns it; ordered child links describe execution, operands provide inputs, and semantic/source links preserve checked meaning.
- **IrOperand:** One ordered input use, owned by the consuming node. It points non-owningly to its defining node, which keeps a reverse list of uses.
- **SemanticType:** Permanent canonical identity. Type navigation is nonowning; retiring the IR never retires a type.
- **IrLiteral:** Immutable integer, Boolean or byte payload, not a fifth class or a runtime array owner.

Follow execution order through children, not through the function’s allocation list. Follow operands to learn what an operation uses. Follow the syntax origin to explain it to the programmer.

[Text relationships and source fields](figures/ch08-relationships.md).

<!-- common-diagram:end -->

<!-- canonical-forward-link -->
**Model extension:** This chapter adds IR users to the canonical identities introduced earlier. Chapter 10 adds tuple identities, member and initializer scopes, and separate body identities; it does not replace the type model.


## Introduction

I did not build a low-level intermediate representation for Rune. I regretted that decision when I wrote its LLVM IR generator.

It was horrible.

I printed LLVM IR directly from Rune’s high-level representation. That representation did not describe temporary array allocations, reference-count increments and decrements, or the other housekeeping required to execute the program. The generator had to figure all of that out while printing code.

Its complexity almost broke my resolve to finish the compiler. It remains a hideous piece of code that I am not proud of. It works, mostly. It has bugs. And it is so complicated that I suspect I am the only person who will ever understand it.

I do not want to do that again.

Generating C instead of LLVM IR helps enormously, but it does not remove the need to make execution explicit. If we want to optimize reference counting, temporary allocations, and ownership transfers, we need a representation where those operations exist. We cannot leave them hidden inside the code generator and hope the C compiler sorts them out afterward. By then, the language-level facts needed to justify many of those optimizations are gone.

This chapter builds that representation. It does not implement an optimizer yet. First, we need an execution description we can trust.

**Looking back at Edition 1, where IR followed classes:** This was a difficult chapter. By my estimate, Cadence worked on it for about two and a half hours, spending much of that time building tests to verify that the IR was correct. Getting the right numeric answer was not enough. We needed to know that a temporary survived long enough, that ownership transferred before cleanup, and that destruction happened in the right order.

Then a fresh student agent reconstructed the work from the chapter, the public graders, and the preceding compiler in about fifteen minutes.

That is what I want from an agentic codebook. We do the difficult work of discovering the design, exposing the mistakes, and explaining the reasons. The next agent should not have to repeat that discovery process. It should be able to build from what we learned.

Cadence had already written Chapters 1–7 and the compiler increments they teach. At one point, I asked it how long we had been working on the new Lyric compiler, starting with Chapter 1—the first chapter where it wrote compiler code. It guessed one or two weeks.

We committed that chapter yesterday.

OMG. The efficiency of our work together is off the chart.

## TL;DR

Keep C as our backend. Put a structured intermediate representation between checked source and C emission. Resolve names and types once, then lower their meaning into ordered operations with explicit storage, snapshots, transfers, and cleanup. Validate that representation before publishing inspection JSON or C. The C emitter translates these operations; it no longer decides who owns a value or when to destroy it.

This chapter adds no source-language feature. Start from Chapter 7. Preserve its behavior, diagnostics and unsafe policy. Classes still reject. Chapter 9 will extend this IR rather than teaching the checker and emitter two more ways to reconstruct destruction. We are changing where the compiler expresses execution, not what a Lyric program means. There is no optimizer, SSA conversion, general control-flow graph, or generator implementation in this increment. `Yield` means a region result, not suspension.

**Historical Edition 1 evidence:** The C# reference implementation passed the post-code-review cumulative Debug/Release checks and corrected walkthrough. Recorded sanitizer executions preceded those fixes and were not rerun afterward. One code review and one text review were completed and incorporated. The isolated reconstruction passed with setup-only assistance, and Bill accepted that chapter and walkthrough. These are historical results, not Edition 2 implementation verification. See the [Chapter 8 grader guide](../graders/ch08/README.md) for current inspection and comparison contracts.

## Why I want this boundary

Our compiler already emits working C. That is not a reason to discard it. It is a reason to preserve what works while removing a responsibility that has become difficult to see.

Until now, C emission walked syntax and reconstructed execution: which expression must run first, where a value needs a snapshot, which temporary owns an array, and which exits release it. These are Lyric decisions. They should be made before we choose how to spell a C statement.

An intermediate representation gives those decisions a readable home. It also lets us test them independently. We can inspect whether an address was captured before a later effect without hoping a particular allocation happens to expose the mistake. We can remove a release from a test graph and check that an independent evaluator notices the leak.

I want one explicit execution description and one straightforward C translation. The C compiler can optimize the code we generate. It cannot fix the time we waste generating it.

Our users shouldn’t have to choose between memory safety and fast builds. Suppose a function contains a thousand array mutations. If we search every instruction in the function for endangered references at each mutation, doubling the function can quadruple the work. Ask which selections can actually depend on the storage that changed. Make those easy to reach.

Here’s the test for this chapter. Give the original Release C# compiler `--fast`, which skips lifetime analysis. Give the optimized Lyric compiler the same representative programs and leave all its checks on. We require a substantial, repeatable win, including on workloads large enough to see past startup and JIT costs. Measure the compilers doing the work, not the time it took to build them.

## 1. Keep meaning attached to the checked program

The checked AST already knows which declaration a call selects, which storage a name denotes, and which types and operation tags apply. Lower those facts. Do not parse again, dispatch by spelling, or ask the emitter to resolve a name.

Place the shared IR vocabulary, persistent state, relationships, and cross-module operations in Common. Put relationship implementations, lowering, validation, and inspection in their responsible modules. Preserve these responsibilities in Lyric rather than reproducing C# partial-file mechanics. Common remains the declaration vocabulary, not a second implementation of the algorithms.

The ownership chain is:

- `SemanticAnalysis` strongly owns one `IrProgram`.
- The program strongly owns its `IrFunction` objects.
- Each function strongly owns every node in its arena, including detached drafts.
- Ordered region nesting is a separate, weak relationship. Detaching a node from a region does not destroy it.

A source function has its actual semantic declaration and a matching reverse `IrBody` link. The actual declaration is a second owner of its body. Create all body identities before lowering calls so recursion does not require name-based placeholders.

Operands are relationships too. Each operand knows its consumer and defining node; the definition retains its incoming uses. Repeated operands remain distinct occurrences. Nodes retain actual source, canonical type, selected symbol, and loop-target relationships where applicable. Add and remove operations update both directions. Validate before changing either side: a refused cross-function operand or duplicate function attachment leaves the old graph intact.

Destroying an analysis retires its derived IR before the semantic identities disappear. Destroying a definition disconnects its incoming uses rather than deleting its consumers. That may leave an incomplete draft; publication validation rejects it. Destroying a function destroys every arena node, including detached drafts. Repeatedly select a live node from the owning collection and reread that collection after destruction; saved handles do not keep Lyric objects alive, and even a kind or destroyed flag cannot be read after destruction. Generated relationship cleanup performs the complete detachments; user cleanup must not duplicate them.

Consider `add a, a`. There are two ordered operands and two entries in `a.uses`, both pointing back to the same producer through `definition`. Redirect each use before deleting a producer in a normal rewrite. Delete it first in a model test: both operand slots must survive with absent definitions. Removing them would silently turn a variadic call into a different call. Deleting the consumer instead destroys its operand occurrences and removes their reverse memberships. Removing an execution parent detaches its children; the arena still owns them.

### Keep the source of truth reachable

Give an operation a nullable counted `origin` field pointing to its actual syntax node. Two operations may share an origin. No inverse list is needed just to keep it alive. The parser can still abandon a speculative draft by releasing the last holder. Once analysis depends on the accepted tree, keep its structure, syntax and source bytes stable. Counting alone protects neither ancestors nor the meaning of an edited tree. Preflight replacements separately: refusal leaves the existing tree and IR usable; success retires dependent analysis and IR before replacing the input. Reanalyze before publishing.

For a call written in file A to a function declared in B, follow the enclosing IR function to its declaration and `declaring_source.get_parent()` to get A. Compute `semantic_position(source, origin)` when needed. A copied position would lose the route back to the syntax, and the start of a span need not be the diagnostic token. Do not invent sites for unanchored structure or walk the syntax to recover execution.

Literal payloads are the exception: they are explicitly immutable, value-like data. Defensively copy byte payloads. They do not need holder backlinks. Inspection IDs are another kind of value: serialization labels, not authoritative compiler identity.

## 2. Distinguish a value from its storage

Give operations an explicit result category:

- **Value:** an evaluated result, including a scalar snapshot or an owning array holder.
- **Address:** fixed storage captured at a particular execution point.
- **Place:** a logical location, reserved for Chapter 9 field selection. Do not accept unsupported operations to fill out the vocabulary.
- **None:** an operation without a result.

`Local` defines storage. `Load` reads a non-owning scalar snapshot. `Store` writes selected storage. An ordinary aggregate read borrows its selected storage; explicit `copy` uses `Copy` to produce an independent owner. Do not make a generic load silently invent ownership policy.

This distinction matters even without arrays. Given a read followed by a call that can modify the same variable, the earlier read must remain a snapshot. Emit a load before the call. C argument evaluation order cannot supply Lyric's left-to-right guarantee for us.

Compound assignment similarly reads the old destination value before evaluating its right-hand side. Implicit widening becomes an explicit `Convert` with the `widen` tag. Preserve `as` and `!as` as different tags, just as checked and wrapping arithmetic remain different operations even when their operand and result types match.

### An address is not a recipe for finding storage later

`Borrow` aliases a fixed address. `SelectIndex` checks bounds in safe mode and captures the element address. A later reallocation must not cause a second lookup that silently substitutes a new element for the one actually selected.

Writable nested indexing traverses the original descriptors without copying them. Capture each selected address before evaluating the next effectful index. Select an assignment destination before evaluating its RHS. Reading an indexed aggregate ordinarily borrows that selected storage; explicit `copy` creates independent recursive value storage.

A `let ref` fixes its target, not the referent’s contents. Passing it to another reference parameter forwards the address. Ordinary aggregate reads through it borrow; explicit copies snapshot the owned contents. Replacing an array through it releases the old value in the original slot, but leaving the reference’s scope must not release that slot.

An ordinary array alias also fixes the selected descriptor:

```lyric
func use() -> i32 {
    var a = [4]
    let b = a
    b = [8]
    return a[0]
}
```

This returns 8. `b` still denotes the same slot. The assignment replaces the
slot’s contents, not the alias. A reference to the old element cannot survive
that replacement. The same write is legal for an owning `let` array, but not
through a `const ref` or a view derived from one. Keep scalar single-assignment
checks separate from storage permissions, including when checking loop writes
and acquiring a writable reference.

## 3. Preserve structure instead of inventing jumps

Use ordered regions and explicit `If` and `While` nodes. `If` has Then and Else regions; only the selected one executes. A continuing branch ends in `Yield`, which supplies the enclosing `If` result. A branch that returns or transfers to a loop does not fabricate a result.

A statement-valued branch yields unit even when its last expression produces a value. Evaluate that expression normally, then yield a unit node instead of widening the produced value to unit. Keep discarded owned results registered for ordinary region cleanup: transferring them into the unit result would lose their cleanup responsibility. A value-producing branch still yields its checked value. Native calls obey the same rule; ignoring an integer result neither suppresses the call nor causes an internal IR-widening exception.

Short-circuit boolean operations lower to this same structure. Do not admit eager binary `&&` or `||` operations: equal result types would not preserve skipped effects. Else-if conditions belong inside the preceding else region, not before the outer condition.

`While` has Condition and Body regions. The condition executes for every test. A false result ends the loop. A true result enters Body, whose normal completion returns to Condition. Region nesting already identifies both successors; no jump link is needed. `Return` leaves the function, whereas `Yield` leaves a result-producing region.

Use iterative traversals for lowering and emission. Lowering schedules tasks in reverse execution order on a LIFO stack, but creates operands and appends operations in language order. During emission the ordered tree already tells us where to resume. This is not a cosmetic implementation choice: the retained deep-expression case contains 1,500 nonconstant operations, so constant folding cannot hide recursive traversal.

## 4. Make ownership visible before emitting C

Creating an owning holder pushes that very `IrNode` onto a reusable `[IrNode]` stack in the lowering context before returning to the caller. Do not leave a second registration call to remember. Save the entry depth for each region. Emit cleanup nodes from the top down to the depth of the region being exited, innermost first.

Suppose the stack holds `outer, inner` when one arm returns. Emit cleanup for inner and outer, **without popping either entry**. The other arm still has both obligations. Truncate only when lowering leaves the region. Reset length between functions, not capacity. The function owns every node throughout; no call can destroy nodes while the stack is active. Copy a handle out before a push can move its array slot. Clear the stack even on failure before retiring a candidate.
This bookkeeping is local to construction; the persistent graph contains the resulting actions. The C emitter must not recreate the list.

Array owners hold recursive value storage. `Copy` duplicates live contents, including nested arrays, without preserving spare reservation. Borrowed bindings and parameters do not acquire payload ownership. Fresh literals, explicit copies and array-valued call results need owners.

`Move` takes an owning holder, empties it, and produces a transfer. It is an internal IR operation, not a source keyword. The transfer is not a second owner to clean up. Its designated consumer is a store value, array element, push value, return, or yield. An eligible exact-type whole owning local return transfers that holder; projected or borrowed returns require explicit `copy` to produce an owner. `FreeArray` recursively releases and clears an array holder. Empty-holder cleanup is harmless, but an emptied source is unavailable until initialized again.

Replacement is explicit: select the destination, evaluate the new value, release the old contents, then store the transferred new value. Releasing through borrowed storage is valid during replacement; a blanket rule against releasing a Borrow operand would reject real programs. A release target can be storage holding an owner, including an indexed array slot; that does not make it a temporary eligible for Move. Validate those roles separately.

At an ordinary region exit, transfer its result before releasing its other holders in reverse acquisition order. Return releases all exited lifetime regions after preserving the outgoing value. Cleanup may occur between a Move and its consumer, so single consumption does not mean adjacent instructions. Emit normal fallthrough cleanup only when the checked block can continue. A Return has already emitted its exiting cleanup; appending another release afterward leaves unreachable residue. Execution evaluators stop at Return and may miss that residue, so inspect ordered operations as well as runtime results.

Keep the first condition’s temporaries through the selected arm. Clean a nested else-if condition inside its else region, and short-circuit RHS owners inside the selected RHS region. The skipped path never constructs them.

Register a conditional's result holder in the enclosing scope only after lowering its branches. Otherwise a return inside a branch could attempt to clean a result that was never created.

### Calls have contracts, not one universal ownership rule

Do not infer permission from the absence of `ref`. In `func change(xs: [i32])`, `xs` is a mutable borrow. After `let b = const ref a`, reject `change(b)` at `b` even if the current body never writes. Check permission after matching types. `change(copy b)` instead lends a fresh owner for the call. Byte output is a read-only builtin, not an ordinary mutable parameter.

Evaluate arguments left to right. A return inside a later argument must still clean earlier evaluated owners.

Ordinary aggregate parameters borrow selected storage, including fresh argument owners held by the caller. Keep those owners alive through the call; register the call result before releasing temporary arguments. A borrow into a temporary cannot escape its cleanup. Scalar values need no Move. Explicit reference parameters borrow addresses. Use an address-bearing Borrow parameter for an ordinary array too: resizing it must change the caller’s descriptor.

For `first([7])` with `first(a: [i32])`, the literal is an owning `NewArray`
Value. Emit `AddressOf` on that holder before evaluating the next argument.
It produces an Address of the same array type, not a copy of the descriptor or
a pointer to element zero. Even an empty array has a descriptor. If the callee
resizes it, the caller must clean up the resulting contents. No anonymous Local,
Move or second cleanup is needed. The same rule applies to a `Copy`, array-valued
`Call` or `If`. A named slot, alias or indexed descriptor already has an address;
forward it directly. A pending `Move` is not a holder.

Output builtins also borrow their evaluated arguments. `print` must not consume an array merely because it appears in a Call node. Keep its temporary owner in the region and release it through explicit cleanup. This distinction must agree in lowering, validation, independent evaluation, and C emission. Assertion-only tests cannot establish output-call correctness; exercise repeated print/println on the same value and check the specified output comparison, including its decoding and newline policy.

### A loop condition has a lifetime

A true condition keeps its temporary owners alive through the selected body. Release them on the normal backedge and before an exiting transfer. A false condition releases its holders inside the false path before yielding false.

Do not place unconditional cleanup after the loop. A break inside the condition can bypass later holder definitions. An empty holder exists and can be released; a holder whose defining instruction never ran does not exist. This difference is why definition-order validation belongs alongside ownership tests.

Loop condition and body regions are structural siblings, but their lifetime contexts overlap. Return from the body must clean both. A nested continue cleans only the regions it exits, not the outer loop's surviving condition owners.

## 5. Preserve the array contract

Use checker-resolved array operation tags, not method-name dispatch. Capture the receiver descriptor before evaluating an effectful count or pushed value. Reserve changes reservation without adding live elements. Resize initializes new live values with typed defaults; shrinking releases removed owners. Resize to zero releases reservation even if the array was already empty. Truncate to zero retains it.

Capacity observes selected original storage or an evaluated temporary. Copying first would discard the reservation being queried. Length follows its existing evaluated-value contract. Both return u64. Preserve checked allocation-size arithmetic, located runtime failures, and safe-versus-unsafe bounds behavior.

Lower string literals to NewArray with immutable decoded byte payloads. Each execution creates fresh mutable storage. Do not expand a long literal into thousands of scalar IR nodes, reinterpret arbitrary bytes as Unicode, or add a sentinel to its language-visible length.

For `a.push(a[0])` with nested arrays, obtain the new element’s independent contents before growing the outer storage. Publish length only after initializing the slot. Likewise, stage an owning replacement before releasing the destination, even when source and destination coincide.

## 6. Validate completed graphs, not drafts

Allow incomplete editing through the model API. Require a complete graph before inspection or emission, and destroy partial lowering results on failure. Revalidate the current graph at publication: a successful lowering does not certify later edits. Refusal must leave the output empty and the editable graph unchanged. Malformed generated IR is an internal compiler defect, not a source diagnostic blaming an already checked program.

Use three bounded passes:

**Structure.** Check complete arena/tree membership, live operands, implemented region shapes, and enclosing target loops. A detached draft is legal during editing but illegal at publication. Do not silently accept unused vocabulary such as For or Clear without an execution contract.

**Operations.** Check arity, categories, exact types, and semantic identities. Calls use actual parameter scopes and reference roles. A graph may execute numerically in a permissive evaluator and still be malformed here. Constants require matching payloads: absent for unit, Boolean for bool, and representable Integer for an integer type. Byte-array payloads belong to NewArray. Give test fixtures real payloads too, so an unrelated malformed constant cannot mask the defect being tested.

An edit can preserve type and lifetime but lose permission. In `func forward(a: [i32], b: const ref [i32]) { change(a) }`, redirect the argument of `change` to `b`. Both addresses are available. Only `a` permits a mutable borrow. Refuse publication with empty output, leave the edit intact, then redirect back to `a` and publish again.

Check each named writable borrow against its own input. That lets a consumer stop at the nearest named binding instead of retracing every alias. Follow anonymous captures and indexed selections through their first operand. Reject missing inputs and bound the walk by the function’s node count: even unreachable edits undergo operation checks and may contain cycles. Check writes, releases and mutable arguments, but allow a direct store to initialize a scalar local. Initialization does not grant permission to lend an immutable scalar for writing.

Arithmetic uses the existing shared numeric rules. Shifts preserve the left operand type; comparisons allow mixed integer ranges; arithmetic selects its permitted common type. Do not require equal operand types everywhere. Check explicit conversion and wrapping tags rather than inferring them from result types.

Check transfer contracts in both directions: every Move has one consuming use, and every owning consuming operand receives a Move. Borrowed aggregate parameters and nonconsuming builtins are exceptions determined by semantic storage roles, not parameter-name strings. A Move source must be an owning holder, not a non-owning Load or captured address.

**Execution.** Walk reachable order iteratively. Definitions must execute before uses. Branch-local definitions do not escape except through the If result. Loop-condition definitions can survive into the body, but post-loop availability must intersect false exits with breaks; continue is not an exit. Require reachable function paths to return and result regions to yield. Unreachable suffixes still receive structural and operation checking.

Track pending transfers separately from definition availability. A transfer cannot be abandoned by a return, break, or continue before its designated consumer. Loop backedges preserve entry obligations rather than accumulate new transfers on every iteration. Intervening cleanup remains legal.

Suppose two moves, A and B, are pending before an If. Then consumes A and yields; Else consumes B and yields. Both arms finish with one pending move, but **both** obligations survive the join: each was skipped on one path. Each Move has exactly one consuming occurrence, so two distinct arms cannot both discharge it. When both arms yield, restore the incoming obligations. When only one yields, keep its changes. When neither yields, there is no continuation. If you ever allow multiple consumers, revisit this proof.

Save the incoming count for each open region. When a nested arm consumes an outer move, log which enclosing frame to credit on restoration. Restore the first arm’s decrements before walking its sibling; replay them if only the first arm yields. Require zero outstanding arm-local moves at Yield. At a loop jump, check both the total against loop entry and the outstanding moves born in the regions being left. Otherwise consuming A and creating a new move C could preserve the count while changing what the next iteration owes.

These passes do **not** prove full alias-sensitive holder liveness, storage initialization, balanced ownership on every possible path, or eventual termination. State that limit. Independent ownership execution and runtime regressions provide complementary evidence, not a formal proof that the validator rejects every malformed ownership graph.

### A well-formed graph can still use dead storage

Put lowering immediately after declaration, type and definite-assignment checking. Validate the candidate, solve its effects and check lifetimes **before** `--check` succeeds or inspection or C can publish. Recheck after edits. Never let a partially migrated path skip the negative checks. Once converted, retire the syntax lifetime traversal: analysis and emission must agree because both read the same operations, including the cleanup on each exit.

```lyric
func before(a: [i32], slot: ref i32) {
    slot = 7
    a.push(8)
}
func after(a: [i32], slot: ref i32) {
    a.push(8)
    slot = 7
}
```

Given `var a = [1]`, either call can pass `a, ref a[0]` to its parameters as far as types and definition order are concerned. `before` finishes using the address before growth. Reject `after(a, ref a[0])` at the call with `LYC326`. With a slot in an unrelated array it can succeed. Both functions grow their first parameter. A list of mutated parameters alone cannot tell them apart.

1. Follow storage definitions, fixed aliases and selections to their actual root and index depth. Check an older alias before acquiring through it. A fresh acquisition starts a new history for that occurrence only. Loading a scalar ends the storage dependency of that snapshot. A copy owns separate backing. Do not infer liveness from matching bits or a later regrowth.
2. At a possible backing mutation, invalidate deeper selections of that root, even with spare capacity. Replacing `a[0]` leaves its descriptor slot in place but invalidates an old `ref a[0][0]`. A scalar write does neither. Protect selected assignment targets through RHS evaluation and method receivers through argument evaluation: report `LYC324` at an invalidator during active selection. Otherwise diagnose a stale use with `LYC326`, not a mutation after last use. Recheck an index receiver after its index runs and earlier reference arguments after later arguments run.
3. Export mutations by function, storage root and depth. Record directional requirements for potentially overlapping formal paths used after each effect. Substitute actual roots and depths at calls; check ordered requirements before applying the callee’s outgoing mutations. Use the checked calls to schedule dependents when facts grow. Remove a pending function before processing so recursion can enqueue it again. Converge summaries before diagnosing callers.
4. Restore incoming facts for each alternative; join continuing paths only. Grow a loop header from entry, normal backedges and continues to a fixed point. Join false exits with breaks, each after its own cleanup. Do not carry scratch from a failed check into the next function. Walk fixed IR, changing facts, not creating or destroying instructions. Save the result before clearing scratch on every exit. An executed `FreeArray` destroys runtime storage, not an `IrNode`.

### Choose the relationship first. Profile the representation later.

Each mutation fact has two owners. To apply a callee’s summary, walk `function.storage_effects`. To ask whether we already recorded a mutation of a particular parameter, start at `storage_root.lifetime_effects` instead. Compare function and depth; membership already tells you the root. If a function grows each of ten different arrays once, searching its growing list would compare 45 unrelated facts. Each parameter’s own list is empty at first insertion. The same two relationships support both questions.

The function owns every instruction, but a growing array does not endanger every instruction. Which object has the dependents? The storage root does. Put the parent first. The name after each colon tells you what that participant can reach:

```lyric
relation relations.DoublyLinkedList<IrNode:selections, IrNode:storage_root> refs
```

In the local lifetime walk, attach a captured interior address to its root. A mutation of the root invalidates all its interior selections. For a nested mutation, check depths first. Detach invalidated selections so the next mutation need not visit them. Restoring validity for a sibling or loop path must restore membership too. Clear the temporary relationship on success and failure. The function still owns both nodes.

Which addresses need a frame when we enter an If or While? Scanning the arena at each branch makes even a long sequence of scalar tests quadratic. Once per tracking walk, prepend each Borrow and SelectIndex to a second, nonowning list:

```lyric
relation relations.LinkedList<IrFunction:captures, IrNode:tracking_function> refs
```

A Local or an AddressOf temporary has independent storage. A Borrow may trace to a formal, and a SelectIndex can reach inside a descriptor. Decide membership by operation alone. Don't follow operands until execution reaches them. Include captures in the condition from the start: they need a loop frame even if their first execution comes later.

Suppose the Then arm grows an array and returns. A stale selection leaves the root's valid list but stays on the function's list. Restore its incoming validity and root membership before checking Else. Save and join frames by walking the function's list, not the arena. On success or failure, drain that list from the front, detach remaining root memberships and clear the facts and frames. This costs structural links on each node and still visits every candidate per transition. It buys the most when captures are sparse.

Start with a doubly linked list when you need to visit children and remove individual members. Once the system works, profile it. Revisit the cost in time **and** bytes per participant. Don't spend a week saving a pointer while another line copies a thousand objects per iteration.

That happened to us. We profiled the compiler checking thousands of `a.push(a[0])` statements. The surprise was in lowering. Our bootstrap generated a copy of the entire pending task array for `copy work[top]`. Parentheses around `work[top]` didn't help. We wanted one independent task before changing the stack:

```lyric
let top_slot = work[top]
let task = copy top_slot
work.truncate(top)
```

The borrow ends with the copy. Check the generated C: the index must select a slot in the original buffer and only the task should be copied. Then double the number of statements and measure again. A regression test that checks only the answer won't catch this mistake.

## 7. Translate the IR, not the source again

Keep the existing C runtime, checked arithmetic helpers, array copy/drop functions, and allocation guards. Replace the syntax-body traversal and its ownership inventory.

Give each IR definition a C spelling. Declare temporaries outside nested C blocks where validated uses require visibility; execute their assignments at the IR position. Locals are actual slots. Fixed addresses are pointer variables whose dereferenced spelling denotes the selected storage.

Walk the arena once for declarations. A parameter already has a C name in the signature: follow its unique storage definition and use that definition’s label. A Local is a slot; pass its address with `&`. A Borrow or SelectIndex already contains the pointer; forward it unchanged. A Load through it saves the value in a different temporary. This is why a subsequent call can change the slot without changing the earlier read.

Now walk the ordered execution tree. Emit the opening action and descend to the first child. When a subtree finishes, emit its closing action, move to its next sibling if present, otherwise climb to its parent and repeat the closing step. Stop after closing the root. Every edge is traversed a bounded number of times. No recursion, separate action stack, parameter set or table of C names is needed.

An If opens a C conditional. Entering Else switches arms. Each Yield assigns the If result and jumps to the label after the conditional. A loop instead has test, body and exit labels: the condition’s Yield branches to body or exit, and closing the loop jumps back to the test. Break and Continue use their actual target’s labels. These are C implementation details, not arbitrary jump edges added to our IR. Return restores the runtime frame after the already-emitted cleanup and leaves the function. Do not add another scope-cleanup policy.

Follow a read-only scalar alias through both passes. In `func read(x: const ref i32) -> i32 { let y = const ref x; return y }`, declare **both** the parameter and the local pointer as `const int32_t *`. The assignment between them copies an address, not an integer. An unqualified local pointer would discard the qualifier; `int32_t * const` would protect the pointer instead of the integer. Use the same test on each binding’s semantic symbol. For arrays, C’s `const` on a descriptor alone cannot protect the elements behind its data pointer. Lyric must enforce inherited read-only access through projections itself.

Reuse numerical helpers rather than relying on C promotions. Preserve negative-versus-unsigned comparison behavior, checked shift counts, wrapping operations, diagnostics, and stack-trace locations. Emit all source body prototypes before definitions to support recursion.

Finally remove the old fallback. A passing example is weak evidence if unsupported bodies silently use the old path. Body markers let public tests count the bodies that advertise the IR path. To check what actually drives emission, change a byte literal in a valid graph without changing the source. Revalidate, emit C and run it. The program must print the edited bytes. At the finished boundary every supported function is emitted from validated IR. Buffer output until successful completion; a failure must not publish half a C translation unit.

## 8. Inspect and test different obligations independently

`--inspect-ir [--unsafe] FILE` checks a library, so main is optional. It writes one `lyric-ir-1` JSON document only after successful lowering and validation. It does not accept a layout option. Inspection exposes flat nodes, ordered children and operands, semantic symbol IDs, types, operator tags, byte payloads, and source offsets. Preserve the inspection field `target` as JSON `null` without storing a redundant relationship on each node. IDs identify relationships within the document; display names do not resolve calls.

The Python scalar evaluator checks snapshots, calls, branches, recursion, and loop transfers. The ownership evaluator independently models mutable addresses, heap allocations and reservation. Neither evaluator calls the C runtime.

Test the graders themselves with damaged graphs: replace Copy with a shared read, remove releases, or reorder selection past an effect. Expectations must be independent of the graph under test.

The C grader checks generated-body markers, compiles and executes at O0 and O2, then checks stdout under its published text-decoding and newline-normalization rules, exit status, and expected failure diagnostics. Retain Chapter 7’s execution and rejection tests, including the unsafe cases. Sanitizers add concrete memory/undefined-behavior checks; they are not a performance measurement or universal safety proof.

## Exercises and completion

Also run the retained [`discarded_result.py`](../graders/ch08/discarded_result.py) check using the command contract in the [grader guide](../graders/ch08/README.md). It requires statement-valued conditional branches to execute their final scalar expression and discard its result without a lowering failure, at O0 and O2.

Start with your accepted Chapter 7 implementation, not a target solution. Read the public guide and fixtures. Preserve the assertion, unsafe, capacity and resize-zero contracts. Do not edit expected results or grader logic to obtain a pass.

1. Build the relationship-bearing IR model and test refusal without mutation, reverse links, invalidation, and complete arena destruction.
2. Lower checked scalar execution and structured control. Add explicit snapshots and conversions before ownership work.
3. Lower ownership, reference selection, and arrays using the contracts above. Test transferring exits and condition lifetimes.
4. Implement structure, operation, and reachable-execution validation, then run IR lifetime analysis. Isolate malformed fixtures so a different defect cannot satisfy the expected refusal.
5. Publish the flat inspection schema and pass both independent evaluators, including their deliberate-defect checks.
6. Translate every supported body from IR to C, retaining runtime helpers but deleting syntax execution and inferred cleanup. Pass current and retained regressions.

From `edition-2`, run the following for each built compiler. See the guide for exact comparison and timeout rules. Retain the cumulative suite, including the Chapter 4 and 6 selectors at `--chapter=8`. Body markers check this migration; they are not a proof of correct lowering.

```sh
set -e
for compiler in build/O0/lyric build/O2/lyric; do
    for check in ir ownership c_emission discarded_result; do
        python3 graders/ch08/$check.py "$compiler"
    done
done
```

Optional memory diagnostics on supported hosts: set `CC='cc -fsanitize=address,undefined -fno-sanitize-recover=all'` for the C execution grader.

Report unavailable sanitizer support as unperformed, not passed. In confined macOS setups, a launcher may remove DYLD_LIBRARY_PATH needed by a supplied Node runtime. If grammar-check fails before Node starts, preserve that setup failure and run the unchanged grammar script directly with the prescribed runtime environment; report the actual command rather than claiming the failed Make invocation passed. Behavioral grading does not replace architectural review. Independent reconstruction and human use are separate completion evidence; do not infer them from reference-implementation results.

## Take it for a Spin

From `edition-2`, use the built compiler, Python 3 and a C compiler.
Run this in a Bash subshell. It creates a disposable directory and removes
it on exit. No installation, network access or credentials are needed.

```sh
(
set -euo pipefail
compiler=build/O2/lyric
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
cat > "$work/main.ly" <<'LY'
func pair() -> [i32] {
    return [3, 7];
}
func main() {
    var original = pair();
    var independent = copy original;
    original[0] = 9;
    assert(independent[0] == 3);
    println("Independent copy survived");
}
LY
"$compiler" --inspect-ir "$work/main.ly" > "$work/ir.json"
python3 - "$work/ir.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as stream:
    program = json.load(stream)
pair = next(f for f in program["functions"] if f["name"] == "pair")
nodes = {node["id"]: node for node in pair["nodes"]}
body = nodes[pair["body"]]
steps = [nodes[key] for key in body["children"]]
for step in steps:
    print(step["id"], step["kind"], step["operands"])
array, move, cleanup, result = steps[-4:]
assert [step["kind"] for step in steps[-4:]] == ["NewArray", "Move", "FreeArray", "Return"]
assert move["operands"] == cleanup["operands"] == [array["id"]]
assert result["operands"] == [move["id"]]
PY
"$compiler" --emit-c "$work/main.ly" > "$work/main.c"
cc -std=c11 -O0 "$work/main.c" -o "$work/demo"
"$work/demo"
printf 'func main() { missing() }\n' > "$work/bad.ly"
status=0
"$compiler" --inspect-ir "$work/bad.ly" > "$work/bad.json" 2> "$work/error" || status=$?
cat "$work/error"
test "$status" = 1
test ! -s "$work/bad.json"
grep -q 'error LYC301:' "$work/error"
)
```

Read each line as a node ID, an operation and its inputs. Follow the body’s
children, not the numerical order of IDs. The two constants run before
`NewArray`, even if their IDs are larger. `Move` takes the payload and empties
the holder. `FreeArray` cleans that same, now empty holder. `Return` uses the
transfer, **not** the holder. That is why cleanup does not free the caller’s array.

The executable prints `Independent copy survived` and a newline. The caller
changed the original, not the copy. Finally expect a located `LYC301` for
`missing` and no partial JSON. The temporary path varies.
