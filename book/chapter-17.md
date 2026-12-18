# Chapter 17 — Loops without an iterator object

![Compiler-owned generator expansions](figures/ch16-expansions.svg)

- **GeneratorExpansion** is one checked use of a producer at a `for` site. The analysis and producer own it. The loop site identifies it through a reciprocal nonowning link. Destroying the expansion does not destroy its producer.
- **SemanticSymbol** represents both the original producer and the expansion's fresh function declaration. These are different identities even when their source names agree. Each consumption gets fresh parameter and local symbols.
- **SyntaxNode** represents the original `for` site and the expansion's cloned producer syntax. The clone preserves source anchors, not old checking facts. The consumer body remains caller syntax.
- **SemanticScope** supplies lexical lookup and owns symbols. Expansion scopes belong to the expansion as well as the analysis. Their lexical parent is a lookup relationship, not permission to share another consumption's locals.
- **SemanticAnalysis** owns the checked model. Retire published IR and checked identities together, not by editing individual declarations.

The relationship inventory is in [the figure companion](figures/ch16-relationships.md). Follow the solid arrows to find the owners. The three dashed links are not all alike: the site borrows the expansion, the expansion borrows its fresh declaration, and the declaration retains its counted syntax. Built-in array iteration adds no persistent expansion object: it uses existing checked symbols, storage selections, and structured IR.

## Introduction

A producer should let us name a useful traversal without buying a runtime iterator object. Here, `gen T` means a directly expanded producer of copied `T` values, consumed by `for`. It does not mean a function returning a stored or resumable object.

Arrays deserve a short spelling too. Strings are arrays of bytes, so an array of strings makes the choice visible: copying a string is different from borrowing its slot. We retain both operations explicitly rather than quietly changing the meaning of a value copy for iteration.

This chapter grew from working examples and failures. In particular, a loop's dependence on backing storage and an element reference's dependence on that storage are separate obligations. Testing only the next iteration missed a reference used immediately before returning from the traversal helper. There is no next iteration on that path. The construction below preserves both.

## TL;DR

- A producer contains exactly one syntactic `yield`. Its loops can execute that site zero or many times.
- Select the concrete producer, then create a fresh checked expansion for each consumption. A generic cache entry is not a consumption identity.
- Evaluate arguments once, left to right. Preserve producer lexical lookup and caller consumer lookup without textual renaming.
- Expand before lifetime analysis and lowering. The consumer's calls and cleanup can invalidate something the producer needs after `yield`.
- Give generation one exit scope. Completing a visit resumes after `yield`; returning from the consumer exits the caller. A producer return ends only generation.
- `for element in array` copies each selected element. `for ref element in array` aliases its actual writable slot. Neither operation copies the whole selected source array merely to begin traversal.
- Select the iterable once and capture its initial length. A computed array has an owned temporary lasting through the loop. A selected field stays a logical place, not an unjustified raw address.
- Preserve one backing-storage acquisition across the backedge. Derive its depth from the selected descriptor, and preserve that depth when giving an element alias a local name.
- Keep unsupported forms rejected. This is not reference-yielding user code, deletion-tolerant traversal, an async iterator system, or a stored generator value.

## 1. Establish the observable contract first

Start with a numeric producer that prints `P` immediately after yielding. Compare filtering an item, returning from a traversal helper, and returning from `main`. Print `E` after the traversal call. The suffix tells us which code ran; a sum alone can hide a missing increment or a wrong return destination.

```lyric
func numbers() -> gen u32 {
    var index = 0u32
    while index < 3u32 {
        yield index
        print("P")
        index += 1u32
    }
}
```

A filtered visit must still reach `print("P")` and the increment. Returning from the traversal helper skips both but reaches `E`. Returning from `main` skips all three. A producer `return` ends production without returning from the caller.

The public fixtures also make argument evaluation observable and give caller and producer locals the same spelling. Those cases distinguish actual lexical hygiene from a fortunate naming convention.

### Current admission boundary

The implemented producer slice accepts direct top-level ordinary and generic producers, copied single-name consumer bindings, and supported value parameters. Supported yielded values include integers, Boolean, ordinary/counting class handles and nullable handles, arrays of supported scalar or nonnullable counted-handle elements, and tuples recursively composed of supported values. Do not infer general aggregate support from these examples: struct and nested array yields, scalar `var` inputs, reference yields, method producers, and indexed generator consumption remain gated here. Chapter 25 separates borrowed aggregate inputs from copied results. A producer can borrow `var rows: [[i32]]` and yield an integer without ever copying a row. The expansion must still reject a stale row used after the consumer grows `rows`.

Built-in arrays follow their own path. They support copied or explicit-reference single-name bindings over checked array values without embedded borrows. This path includes nested arrays such as strings; it does not pretend they are user-written producers. Indexed and destructuring iteration remain outside this slice. Explicit references require writable selected storage under the existing language rule; a computed array can be copied from but is not a writable reference source.

## 2. Separate producer selection from expansion ownership

Validate declaration-wide generator syntax before filtering generic templates out of the ordinary signature queue. Exactly one syntactic yield site is required even in an unused generic producer: counting sites does not require knowing `T`. Use the same syntax check for concrete and expansion declarations, but leave supported yielded-type checks until canonical type bindings have been restored. Otherwise an unused invalid template can escape validation merely because it was never instantiated.

Ordinary generic specialization answers, “Which concrete producer is this?” Reuse its canonical type bindings and checked argument types. Do not evaluate the arguments again merely because expansion is a separate step.

`GeneratorExpansion` answers a different question: “Which checked material belongs to this consumption?” Construct it with the live producer and `For` site in the same analysis. Validate both parents before publishing memberships. Refuse an already occupied site without modifying either side.

Clone the producer syntax with source locations intact. Do not copy semantic facts, declared symbols, or parameter storage. Attach the fresh declaration to the expansion before publishing its function scope. Hide that declaration from ordinary source lookup through its explicit expansion relationship, not a fabricated generic-specialization identity.

The expansion function scope uses the producer's declaration environment as lexical parent. For a selected generic producer, restore the ordered canonical type bindings into this fresh scope; the cloned body may still refer to `T`. Walk the selected producer's checked parameters and the clone's parameter syntax in parallel. Create a fresh symbol in the new scope for each pair, taking the name and location from the clone and the concrete type and acquisition rules from the checked parameter. Reuse the signature, not the storage.

Check the cloned producer in its own scope. Check the operand of `yield` against the element type, but require a bare producer `return`. Then check the consumer in a child scope of the caller, with the caller's return type. Preserve the caller's outer loop frames beneath the consumer loop frame. A write that happens at most once per traversal can still repeat in an enclosing loop.

It is lowering that inserts the consumer at `yield`. This distinction matters when the consumer destroys a list node. Name lookup in the two bodies stays separate, but lifetime checking sees the destruction before the producer's next read of the node's successor.

**Copied generator bindings are immutable.** In `for item in producer()`, the single-name consumer binding is immutable (let-like). Copying the yielded value determines value ownership; it does not permit reassignment or mutation of array contents through that binding. Declare a separate `var working = copy item` when an independent mutable aggregate working copy is needed. As with other immutable object handles, the binding does not freeze the referenced object. An immutable name alone prevents rebinding, not an indexed write. In `semantic_for`, mark the copied aggregate's storage read-only and keep `owns_aggregate` set. The visit must still release its copy before production resumes. Accordingly, `FreeArray` accepts an owner even if it is not writable. Do not extend that permission to a resize or an element write.

### Retire identities before their storage disappears

Build and roll back while the analysis is private. The analysis and producer each own the expansion. Losing either retires it. Rolling back one expansion detaches its site and leaves the producer and sibling uses alone. Keep checked syntax intact through checking and emission. On failure discard the analysis; retire it before editing the tree. Do not resume a partially dismantled analysis, including one whose nested sites were inside a discarded clone.

Follow the ownership path before adding another field. The expansion owns its private scopes. The hidden declaration scope owns the fresh function symbol, and that symbol's declaration membership holds the counted syntax root. `expansion.declaration` gives direct access to the symbol but does not own it again. The root already keeps its descendants alive. Generated teardown does the detaching; there is no handwritten retirement flag or call back up to a dying parent.

Why not let the site own the expansion too? A counted syntax node would then have authority to destroy scopes and symbols whenever its last reference vanished. We need navigation, not that cascade. In the model probe only, detach a draft `For` while a helper holds the site. On losing its last holder the site clears the backlink but the expansion remains attached to the analysis and producer. Inspect the surviving links, then immediately retire the draft analysis. Check the retained clone's declaration backlink is clear. Never dereference a retired expansion or continue checking this damaged draft. [Chapter 35](chapter-35.md) traces the original cascade.

Once IR exists, refuse new expansions. Treat published syntax and checked identities as fixed: retire the analysis as a unit and check the retained source tree afresh. This is a compiler phase rule, not a claim that every syntax list operation enforces immutability. Do not port the C# tests that destroy individual published objects and query their retired shells literally.

## 3. Add one-shot boundaries to existing IR

A source `yield` is not the existing IR `Yield` operation. IR `Yield` supplies a value to a value-producing region. Do not overload it with a runtime resume protocol.

Add result-free `Scope` and `Leave` operations instead. A scope executes once. Falling through or leaving it reaches its end. Introduce a reciprocal relationship from a scope to its incoming leaves. Each leave targets one enclosing scope. Chapter 8 needed no jump relationship: the regions of an ordinary loop already determine both successors of the test.

Validate all three layers:

1. Structural validation checks region shape and reciprocal target relationships.
2. Operation validation checks that a leave targets an enclosing scope and that these operations have no result or operands.
3. Execution validation checks definition availability and pending ownership transfers on both natural completion and leave edges.

A scope-local definition cannot escape. Entering a scope records the pending transfer obligations; every continuing exit must preserve that entry state. A newly moved owner cannot disappear through a leave without being consumed. The malformed-IR test deliberately gets past the first two validators and must fail the third before emission.

C emission needs only a structured block and a local exit target. There is no fabricated one-iteration runtime loop, heap frame, callback, per-element function call, or resume-state dispatch. Keep the emitter's supported-operation whitelist in agreement with its handlers.

## 4. Expand producer and consumer into one checked execution

Give the producer a generation scope and the consumer a fresh cleanup frame at the yield site. Producer locals and parameters belong to the generation. The copied binding belongs to one visit. The visit needs cleanup, not a second jump target.

- A producer return cleans up through the generation boundary and leaves that scope. It does not return from the caller.
- On normal consumer fallthrough, release the copied binding and consumer locals in reverse construction order, then resume immediately after `yield`. Filtering out an item still runs the producer's increment.
- A consumer return protects the caller's result and cleans up the consumer, producer and enclosing caller scopes. Do not reconnect that path to the producer.
- To stop a search and keep working afterward, put the traversal in a helper and return from that helper. Returning from a helper called *inside* the body only finishes that visit's helper call.

Find the lexical function of a return before choosing its destination. `semantic_statement_function` stops at the nearest function node. Follow `declared_symbol` or, for a separate method body, `implemented_symbol`. A method can consume a producer without being one. Inside a nested traversal the innermost open generation may not be the lexical one: match the declaration's expansion site to the pending `Generation` task and use its scope and cleanup depth.

Lower parameter initialization in source argument order into the fresh parameter bindings, preserving each parameter’s ordinary borrowing or owning role. The shared IR insertion path already registers owning locals; adding a second generator-specific ownership registration would double cleanup, while registering a borrowed aggregate as an owner would incorrectly release caller storage. Yield bindings deliberately use typed copy operations: arrays own independent storage, counted copies retain, and ordinary object handles do not become owners.

Skip generator declarations when scheduling ordinary executable bodies and when registering emitted functions. A checker-only skip is insufficient because lowering discovers bodies independently. Reject ordinary calls to producers before checking their arguments, while leaving enum-constructor calls alone.

Reject recursive expansion by concrete producer identity, including mutual cycles. Follow expansion origins when applying the existing specialization-depth bound so changing-type recursion cannot reset its depth at every clone. Ordinary recursive helper functions are not recursive expansion and remain ordinary calls.

## 5. Analyze the combined lifetime, not two isolated bodies

The lifetime graph must visit producer continuation after consumer effects. A consumer may call a helper that destroys an object, or its copied binding cleanup may release the last counted owner. Either can matter to a reference that the producer uses after yield.

Register expansion parameters as fresh local bindings inside the producer body’s cleanup frame, not as new externally supplied caller parameters. Apply the ordinary parameter rules: aggregate parameters borrow selected storage, explicit copies own independent payloads, and counted value holders retain their references. Evaluate arguments once in order and keep fresh caller-owned aggregate argument temporaries alive throughout the expansion. Register cleanup only for actual owners, and associate observations and borrowed-storage effects with the fresh symbols. Fresh symbol identity does not itself make the storage independent or hide effects on caller storage.

Register yielded bindings inside the consumer frame. On any transfer, perform cleanup while storage is still live, then end storage. The graph, lowering, and separate managed-link effect walker must all visit the same expanded execution, preserving the exclusions for unevaluated `typeof` and unselected `matchtype` branches.

A maintained relationship traversal reads `current.next` after its consumer. Destroying `current` in that consumer is therefore rejected. Saving a successor is not a general deletion-tolerant solution: destruction can cascade into that successor too. This chapter adds no such permission. Relationship teardown continues to use its established representation-specific reacquire-and-drain algorithms.

## 6. Built-in arrays: select storage, then copy or borrow elements

Dispatch a recognized direct producer before ordinary expression checking, because producers are intentionally not ordinary calls. Otherwise check the iterable once as an array. Create a child scope with one real element symbol, retaining the normal no-shadowing rules.

An array loop may execute zero times. Restore the incoming definite-assignment set after checking it; assignments only in the body cannot initialize an outer variable for later use. Merge possible writes and reject writes to outer immutable variables that an enclosing loop can repeat.

### Select once without an accidental value copy

Use the existing storage-selection path with computed expressions allowed. Its result can be:

- a fixed address for local array storage;
- a logical place for an object's array field;
- an owning value for a computed array.

Preserve that category. Wrapping every result in `Borrow` is wrong: a logical place is not necessarily a fixed address, and an already evaluated array value is not an address at all. Metadata observation and element selection can consume the selected descriptor directly. Length observation needs no recursive value copy.

Open an outer cleanup scope before evaluating a computed iterable. Capture its initial length and initialize an internal unsigned index. In an ordinary `While`, select the indexed element and either copy its value into an owning holder or bind its actual address as a nonowning reference.

Copy describes the independent result, not necessarily an IR `Copy`. In `src/ir/lowering.ly`, forward the address to `FinishStore` only for an aggregate with owned contents. Otherwise use `ir_read`: a plain `(u64, u64)` needs a `Load` even when the body ignores it. Matching types do not turn a slot address into a value. Keep `for ref` on its separate address path.

Give each visit a fresh cleanup frame. Release an owned element copy after the body, before advancing the index. On caller return, protect the result and clean up the visit, traversal and enclosing function scopes instead. A reference binding never acquires an owning cleanup merely because its referent owns a value.

### Protect the right backing storage

In `src/ir/effects.ly`, `ir_traversal_range` recognizes the `ArrayLength` whose origin is the `For` itself. Its result feeds each test, so the existing selection analysis can check the backing at every test without another runtime instruction. An ordinary saved `len` is just an integer and survives growth. If it yields a selected descriptor target, derive the traversal backing acquisition at **descriptor depth plus one**. Keep this same acquired target through each header/backedge; reconstructing it from a path would wrongly revive storage invalidated in the previous body.

For `rows[0]`, the descriptor already has a nonzero depth. Hard-coding one protected the wrong storage and admitted growth of the selected row. The regression is compile-only and must reject before any unsafe execution.

For a reference element, derive its alias while preserving the traversal target's depth. Its new local name does not move the backing to depth zero. A test that grows the array, reads the reference, then returns from the traversal helper isolates this requirement: there is no next iteration to catch the mistake for us.

Computed arrays have an outer owned temporary instead of an external selected root. Register its cleanup in that outer frame. Object-field selections retain owning-object observations so a helper destroying the object invalidates later traversal use. Destruction followed by immediate return can remain allowed when no traversal or element use follows; do not replace last-use analysis with a blanket lexical prohibition.

The range is fixed initially, not the element values. Later element writes are observed when those slots are visited. Replacing or resizing backing needed later is rejected. Explicit indexing remains useful when an algorithm deliberately acquires fresh elements after mutation; it is not secretly the same lifetime contract.

## 7. Exercises and completion evidence

### Construction map

Use these paths as a map of responsibilities, not as permission for a fresh student to read an existing target implementation:

The following is the original C# implementation map. Preserve these responsibilities in the Lyric implementation; the `.cs` paths are historical reference locations, not required Lyric packaging.

- `compiler/Common/GeneratorExpansion.cs` declares the owner and its callable operations; `Semantics/GeneratorExpansion.cs` implements cloning, reciprocal publication, and retirement. The existing syntax, symbol, analysis, and scope modules maintain their ends of those relationships.
- `Semantics/Check.cs` owns `GeneratorValue`, signature admission, `CheckGeneratorFor`, and `CheckArrayFor`. Its borrowing graph has explicit generator and array `For` branches. Signature/body scheduling and the separate effect walk must agree with these branches.
- `IR/Lowering.cs` owns `ArrayFor` and the producer/consumer boundary lowering. Shared `Add`, storage selection, typed reads, and cleanup remain authoritative; do not duplicate their ownership policy.
- `Common/IR.cs` declares the new operation kinds. `IR/Model.cs`, `IR/Validation.cs`, and `IR/ExecutionValidation.cs` maintain targets and validate structure, operations, and continuing paths. `Emission/Compilation.cs` emits the already-checked operations, not source-language expansion.
- `Parser/SourceFile.cs`, `lyric-grammar.peg`, and Chapter 3's public recognition/tree fixtures agree on the optional array `ref` spelling without changing `For` child ordering. The accepted Chapter 15 parser does not yet satisfy these new fixtures: implement the handwritten parser changes and remove obsolete contextual `safe` iteration syntax (while retaining `safe` as an ordinary identifier). PEG agreement checks recognition independently; regenerating PEG does not rewrite the compiler parser. A new `for ref` fixture failing before this implementation is an expected feature baseline, not a regression in the accepted prerequisite.

### Build in checked increments

1. Implement `Scope`/`Leave` and pass `scope_model.py`, including the pending-transfer rejection. Do not emit malformed graphs.
2. Implement expansion ownership and pass `expansion_native.py` before enabling executable producers. Prove independent consumptions and every retirement path.
3. Add signature classification and loop-only call admission. Pass `call_admission.py`; invalid ordinary calls must not inspect their arguments first.
4. Coordinate scalar producer checking, lifetime traversal, lowering, and emission exclusion. Add generic selection and supported copied values through the existing operations, retaining all earlier generator cases. Reject zero/two-yield generic declarations even when unused. Verify that copied consumer bindings reject reassignment while a separately declared mutable copy remains usable.
5. Add the distinct built-in array path. Preserve storage categories and initial range, then prove both backing and element-reference lifetime obligations with `array_iteration.py`. Enforce the single-name boundary explicitly: indexed and destructuring bindings are not admitted by this increment.
6. Pass the direct-C checks and cumulative suite. Inspect the source relationships independently of test output; no result authorizes a hidden frame, duplicate state, or runtime source expansion.

Start with the one-shot IR and ownership model before coordinating checking and lowering. Keep producer admission closed until all executable paths agree. Add the public positive and compile-only negative fixtures alongside each increment; do not defer safety checking until prose is complete.

### Run the native checks

From `edition-2`, use the prepared bootstrap environment and native builds at `build/O0/lyric` and `build/O2/lyric`. The grader directory keeps its original number. The model probes build disposable candidates from source; the other runners take the candidate executable. Run these checks in addition to the retained earlier chapters.

```sh
set -eu
for opt in 0 2; do
    exe="build/O$opt/lyric"
    for probe in scope_model expansion_native; do
        OPT="$opt" python3 "graders/ch16/$probe.py" "$PWD"
    done
    python3 graders/ch16/call_admission.py "$exe"
    for mode in default soa debug both; do
        case "$mode" in
            default) set -- ;;
            soa) set -- --soa ;;
            debug) set -- --runtime-debug ;;
            both) set -- --soa --runtime-debug ;;
        esac
        for suite in generators inline_codegen array_iteration array_codegen; do
            python3 "graders/ch16/$suite.py" "$@" "$exe"
        done
    done
done
```

All designated Chapter 17 contracts are retained. See [the public grader guide](../graders/ch16/README.md) for exact comparison rules, model observations, performance commands, and evidence limits. The behavior suites currently contain 45 generator executions/20 specified rejections and 18 array executions/16 specified rejections. Some positive helpers are checked but deliberately uncalled; they do not prove that helper's runtime path executed. Invalid lifetime fixtures must never be executed to demonstrate rejection.

The structural graders inspect generated C and execute their valid examples at `-O0` and `-O2`. For nested arrays, require the plain loop's necessary depth-one row copy, forbid a depth-two whole-source copy, and require neither copy in the reference variant. These are bounded structural claims, not proof of optimal machine code or a timing speedup.

Model probes use candidate compiler objects and ordinary operations; Python owns the expected observations. A build, an arbitrary exception, or a C# adapter reporting success is not a substitute for the specified comparisons. Source review must independently check declarations, reciprocal relationships, cleanup, and forbidden runtime machinery.

### Edition 1 completion evidence

The corrected array implementation passed all eight configuration/layout/runtime-debug combinations, with emitted C at both optimization levels. The same campaign passed default generator and cross-call regressions in both compiler configurations and the full retained cumulative suite through Chapter 15. Earlier generator all-mode, scope, lifecycle, and matched numeric/list measurements have separate receipts; do not relabel them as freshly rerun by the array campaign.

The original Edition 1 chapter was accepted; this receipt does not certify Edition 2 implementation or human acceptance. The new figure and its placement beside the class guide were visually inspected in the rendered print PDF, its six relationship IDs were checked against the companion, and the exact published walkthrough ran successfully. One consolidated code review reported no required corrections; its inaccurate lifecycle/helper descriptions and call-admission count are qualified in the development notes rather than treated as source evidence. The single consolidated chapter review is complete; its required correction distinguished historical grader milestones from current contracts, and prepared-workspace prerequisites were clarified. A fresh isolated reconstruction completed with recorded clarification assistance. A subsequent bounded reference repair enforced the single-yield syntax rule for unused generic producers and passed the full Chapter 17 behavior matrix and retained cumulative checks. The reconstruction record preserves which checks preceded later corrections. Bill approved both the chapter prose and Take it for a Spin; that acceptance is separate from automated verification.

## Take it for a Spin

The walkthrough below uses a disposable directory, no network or credentials, and writes only source, emitted C, and a local executable there. It demonstrates direct production, copied strings, and explicit slot references. It is not a benchmark. Run from `edition-2` after building the native compiler. `copy word` creates independent bytes. The second traversal instead selects the actual slots, so only its writes survive.

```sh
set -eu
compiler=${COMPILER:-build/O0/lyric}
work=$(mktemp -d)
cat > "$work/spin.ly" <<'LYRIC'
func numbers() -> gen u32 {
    var index = 0u32
    while index < 3u32 {
        yield index
        index += 1u32
    }
}
func main() {
    var total = 0u32
    for number in numbers() { total += number }
    if total != 3u32 { print("bad total"); return }
    var words = ["ab", "cd"]
    for word in words {
        var working = copy word
        working[0u64] = 88u8
    }
    for ref word in words { word[0u64] = 90u8 }
    for word in words { print(word) }
}
LYRIC
"$compiler" \
    --emit-c "$work/spin.ly" > "$work/spin.c"
clang -std=c11 -O2 "$work/spin.c" -o "$work/spin"
"$work/spin"
printf '\n'
# Expected program output: ZbZd
# Remove only this disposable directory when finished:
rm -rf "$work"
```

Inspect the emitted C before cleanup if you want to see the expanded loop. There should be no independently emitted `numbers` producer function or resumable frame. Try replacing an element before it is visited: iteration observes the later value. Do not execute deliberately invalid lifetime experiments; use the public rejection fixtures in compile-only mode instead.
