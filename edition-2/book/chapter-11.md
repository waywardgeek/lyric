# Chapter 11 — Generic Functions and Compile-Time Type Selection

<!-- ch11-model:start -->

These views introduce only Chapter 11 relationships. Earlier source, scope,
and analysis ownership remains in force; the companion links to those figures.

**Template and concrete callable ownership.**

![Template and concrete callable ownership.](figures/ch11-specializations.svg)

The template owns instances by ordered key. The analysis co-owns them in discovery order. Each instance owns a private scope whose symbol index owns the concrete callable.

**Ordered bindings and canonical dependencies.**

![Ordered bindings and canonical dependencies.](figures/ch11-bindings.svg)

The immutable argument sequence holds permanent canonical identities. Repeated positions remain distinct. No argument type can retire and take the specialization with it.

**Independent checked bodies and scope lifetimes.**

![Independent checked bodies and scope lifetimes.](figures/ch11-checked-bodies.svg)

The analysis and specialization co-own concrete scopes. The private function retains a counted syntax root, and each parent retains its children. Lexical lookup and structural backlinks do not reverse ownership.

**SemanticFact** also gains a selected-arm child index. It is value data, not another object relationship.

[Exact fields, reverse links, co-owners, and retirement](figures/ch11-relationships.md).

<!-- ch11-model:end -->

## Introduction

We can now write functions for arrays, tuples, and structs. But a function that merely returns its argument should not need a separate handwritten version for every type. Nor should a generic function need a runtime type tag to choose an operation already determined by the compiler.

This chapter adds ordinary generic functions, argument-based type inference, `typeof`, and `matchtype`. We specialize functions into concrete checked bodies, then use the existing borrow analysis, execution IR, and C emitter. This increment supports unconstrained ordinary generic functions. Generic classes, generic methods, overload sets, and optional named capability constraints remain later work; we do not add a second execution pipeline.

The difficult part is not substituting the spelling `i32` for `T`. It is preserving identity, independent checked facts, discovery order, and cleanup while the compiler creates new functions during checking.

## TL;DR

Keep the generic template as the one declaration found by name lookup. Identify each specialization by that actual declaration and its complete ordered list of canonical type bindings. Reuse an existing specialization before allocating anything. New concrete callables receive signatures before their bodies enter a growing work queue.

Give each specialization its own copied syntax and semantic facts, retaining original source offsets. Do not check one mutable syntax tree repeatedly under different bindings. Explicitly own every derived node and scope, and retire IR before destroying the semantic objects it uses.

Infer types by matching declared parameter shapes against once-checked argument types. This is bounded structural matching, not a search for a common type. Repeated variables require exact canonical identity; explicit arguments retain ordinary contextual conversions.

Check `typeof` operands and `matchtype` subjects for their static types without executing them or leaking their flow-state changes. A type query may inspect a declared but uninitialized variable. It does not initialize that variable or make a later read safe.

For `matchtype<U>`, validate every pattern, then select the first match with fresh bindings for each arm. Check only that arm's body. Feed the selected block through ordinary flow and lifetime checking. Lower it directly, without a runtime condition, while preserving its lexical cleanup boundary.

## 1. Give each concrete function a stable identity

Start with:

```lyric
func identity<T>(value:T)->T {
    return value
}

func main() {
    assert(identity<i32>(7)==7)
    assert(identity<bool>(true))
    assert(identity<i32>(9)==9)
}
```

There are two concrete functions here, not three. The third call reuses the first specialization. Their keys are the original `identity` symbol paired with `[i32]` or `[bool]`. The key uses actual canonical objects, not names, hashes alone, generated C labels, or the address of the calling syntax.

Declare `GenericSpecialization` in `src/common/generics.ly`; implement its operations in `src/semantics/generics.ly`. Use two ownership relationships: the template’s `HashIndex` for lookup and the analysis’s `TailLinked` list for discovery. Use the ordered `parts` of a transient `TypeKey` with tag zero. Check length and every canonical identity on a hash hit. On a miss only, copy the sequence and cache its hash. Never modify the stored key. Two positions can contain the same type. Permanent types need no reverse retirement links.

`semantic_specialize` is the admission boundary. Require the template kind and its admitted scope, the analysis’s global template and a requester from this analysis, a complete argument count and types from this compilation’s canonical table. Reject new call bindings on published IR. In the checking phase, reuse a complete key before testing depth. The internal constructor requires a validated miss; do not call it as a fallible insertion operation. Keep the insertion itself outside assertions.

### One public name, several callable identities

Ordinary scope registration rejects an already-visible name. Adding a second global symbol called `identity` would conflict with that rule. Renaming the specialization and recovering its meaning from the new spelling would merely hide the identity problem.

Give each new instance a private declaration scope with no lexical parent. Let the normal symbol constructor insert the concrete function under its original name there. Its declaration is always the freshly copied root, never a caller-supplied candidate. `callable` is navigation, not another owner. Register the function with the template’s declaring source for diagnostics and IR coverage.

The private declaration scope must not hide the public template during recursion. Put the **binder** scope between globals and the function’s parameter scope instead. Install one type symbol per binder with the corresponding permanent identity. The ordinary resolver then handles `T`, `[T]` and `(T,bool)` without substitution by spelling.

Deferring body checking does not defer declaration admission. Before setting a template aside, require an ordinary generic function without a separate implementation or named constraints. Validate type-parameter and value-parameter names using the existing duplicate and no-shadowing rules, including collisions between the two parameter groups. The parser can recognize constraint syntax for the eventual language without this increment admitting constrained declarations.

An unused template body may contain operations that only make sense for some types. Do not check it as though its type parameters were concrete. Check the body when an actual call supplies complete bindings. A selected specialization still receives all ordinary type and safety checks; generic syntax is not permission to postpone an invalid operation until runtime.

## 2. Copy syntax without destroying the analysis

Each syntax node has one semantic fact and declaration links. Checking the same node first as `i32` and then as `bool` would overwrite the first result. The two specializations therefore need separate checked syntax.

In `semantic_copy_template`, start with a fresh root and two cursors, one on each tree. Descend to a first child, skipping only the root’s `TypeParameters`. Append a fresh child on the copy for each descent. When a subtree ends, seek its next sibling while climbing both parent chains together. Stop on climbing back to the original root with no child left. The tree links replace a recursive stack. Do not accidentally strip generic arguments from a nested call.

Copy kind, span, text offset, text length and the text-present bit, never checked links. Use `copy source.span` before allocating another `SyntaxNode`. A plain aggregate argument can borrow a field address; allocating a node may relocate that field before the constructor reads it. Copying a position and byte length suffices. The fast bootstrap skips the lifetime check that found this error.

The copied root is retained by the private function’s declaration link. Counted children retain their own descendants. No operation adopts an existing parsed node or attaches a second root to the file. Recover source bytes through the function’s declaring source and keep the original text fixed while the analysis is published.

### Lexical ancestry is not ownership

A lexical parent lets lookup reach outer names; it does not destroy nested scopes. Add the private declaration and binder scopes to `owned_scopes`. Propagate their instance owner to the function scope, nested blocks and selected arms through scope construction. The analysis remains a co-owner.

An IR program spans functions. Deleting just one IR function would leave a partial program. In the analysis and instance finalizers destroy a present program **before** generated teardown starts. Let generated code detach memberships and destroy owned scopes and symbols. A retained counted root can survive its declaration link; never assume that retaining syntax also keeps its symbols or source bytes alive. Do not edit individual copied nodes or remove scopes from an accepted analysis. Recheck before republishing.

Probe this directly on an isolated build. Request `(i32,i32)`, `(i32,bool)` and the first key again. Check for two instances and distinct parsed and copied roots. Retire the first instance and reacquire the analysis through the compilation. Expect no IR, one remaining key, a detached copied declaration and a loss of exactly the instance’s scope count. Destroy the remaining template through a fresh link; verify the analysis list is empty. Retire the analysis and verify its compilation link cleared. This tests specific relationships, not leak freedom.

## 3. Discover signatures before bodies

A fixed loop over parsed functions is no longer enough. Checking one concrete body can discover another:

```lyric
func identity<T>(value:T)->T { return value }
func forward<T>(value:T)->T { return identity(value) }
```

Use `analysis.instances` as both discovery order and pending work. Register a new callable before completing its signature. Check ordinary bodies and field defaults, then walk concrete bodies by `discovery.get_next()`. Read that link **after** checking the current body. Even the former last item may have acquired a successor. A cache hit never appends again.

Same-key recursion must find the existing callable instead of constructing another. Once all concrete bodies are checked, run the existing borrow/effect fixed point over the complete body set. Do not run safety analysis on an early prefix and silently omit later discoveries.

### Explicit signatures can depend on other signatures

Explicit results avoid inference from function bodies, but `typeof` can still introduce a signature dependency:

```lyric
func answer()->typeof(later()) { return 9 }
func later()->i32 { return 7 }
```

Make signature completion demand-driven and idempotent. Track active and completed function identities in temporary checker state. Complete the target signature before checking inputs against its parameters. For inferred calls, acquire the arguments first to discover the key. A request for a completed signature is harmless; a request for one already active indicates a signature dependency cycle and produces `LYC345`.

Resolve parameter annotations in the outer scope, including the binder scope for a specialization. Register parameters before resolving the result so `typeof(parameter)` sees them. Complete a source method’s signature **before** deciding whether it is static: an empty parameter list on an unchecked method tells us nothing about its receiver. A built-in has no source declaration to complete. Use the requesting scope’s `instance` backlink for discovery depth; checking another signature uses its own scopes.

A separately implemented method has two parameter scopes even though its declaration and implementation must match parameter names and acquisition modes. For `func f(x:i32)->typeof(x)` implemented as `func S.f(x:i32)->typeof(x)`, resolve each result in its own parameter scope, then compare canonical types. Keep the body’s function scope populated with implementation parameters. An analysis-owned sibling lexical scope holds declaration parameters and their syntax backlinks; it does not introduce another callable. Equal spellings do not merge the parameter symbols. Retain the scope with the analysis so query facts keep valid symbol dependencies.

A query in a separate implementation result can discover an instance too. Complete the signature on demand there as well. The discovery list grows independently of the original declarations; follow successor links after each body, never index a linked list repeatedly or cache its old tail.

### Bound discovery depth, not program breadth

A function can request endlessly new types: `grow<T>` can call `grow<[T]>`, which requests another array layer each time. Reusing identical keys does not stop that chain.

Allow discovery depth through 1,024, with an ordinary root request at zero. A newly discovered specialization requested from a specialized function has the requester's depth plus one. Keep this temporary accounting keyed by actual specialization identity. Reuse an existing key before applying the bound. Reject a new request beyond the bound at its call site with `LYC344`, before constructing another specialization.

This is not a total monomorphized-function cap: thousands of independent roots are permitted. It is a first-discovery resource bound, not a proof of termination or a complete memory budget. The retained cases distinguish broad roots, an exact-depth finite chain, reuse at the boundary, and unbounded growth.

## 4. Infer bindings from arguments once

For an inferred call, walk each declared parameter pattern against the corresponding actual argument type:

- `T` binds an unbound variable or checks an existing binding for exact identity.
- `[T]` requires an array and descends into its canonical element type.
- `(T,U)` requires a tuple of matching arity and visits corresponding positions.
- `(T,)` is a singleton tuple; `(T)` is grouping.
- Concrete portions do not create bindings. Validate the completed concrete signature with the ordinary argument-compatibility rules.

Use a work stack for composite matching. The parser already distinguishes grouping from a singleton tuple by its comma. A grouping node may have no text anchor; test its shape and anchor before reading token text. A retained case caught a crash caused by treating every structural node as a token-bearing node.

Check actual arguments once, left to right, without using unresolved parameter variables as contextual hints. Value arguments use the normal expression checker; explicit reference parameters use the normal reference acquisition and writability checker. Retain the resulting actual types, infer the bindings, obtain the concrete signature, and validate compatibility using those recorded results. Do not acquire a reference or perform semantic flow effects again merely to check the completed signature.

Repeated variables do not negotiate widening. If `T` is inferred as `i32` from one argument and `i64` from another, reject the conflict. An explicit type argument can instead request a concrete parameter type and its ordinary permitted conversions. Do not infer missing variables from the destination or expected return type. If arguments cannot determine every binding, require explicit arguments.

Nondiagnostic hints are not checked facts. They neither establish all expression errors nor acquire storage for a reference. Reusing a preview pass as the inference authority would skip necessary checking. Conversely, checking an expression twice can duplicate facts or flow changes. Keep preview, actual checking, matching, and completed-signature validation distinct.

## 5. Ask for a type without reading a value

Add `typeof(expression)` to the canonical PEG and the handwritten type parser, with a dedicated syntax kind and keyword classification. Parse its operand as an ordinary parenthesized expression. A type query is permitted wherever the supported type grammar permits a type, including annotations, composites, casts, and explicit generic arguments.

```lyric
var source:i32
let value:typeof(source)=7
```

This is valid because querying the declared type does not read uninitialized storage. A later evaluated read of `source` still fails definite-assignment checking. Similarly, asking for an expired reference's type does not access its target or make the reference valid again.

Use the real expression checker. In `semantic_query`, save `analysis.unevaluated`, set it, and open an assignment frame. Capture the expression result before propagating failure. Finish the frame as if neither branch continued, then restore the previous mode. Suppress uninitialized reads and contributions to enclosing loop writes and transfer edges, not checks of names, writable storage, loop targets or operand types. IR never visits the operand, so it contributes no runtime storage effects.

A parameter annotation can contain `typeof(if true { 1 } else { 2 })`. There is no enclosing body yet. Let the usual block checker accept an absent function context; reject a return without a target. Do not expose earlier parameters or assert that every value choice must have a function.

Cache the resulting canonical type in a fact on the query node. Preview remains a separate nondiagnostic operation that may return an available hint without attaching facts. A cast or branch preview must not accidentally perform the real operand check twice.

Borrow traversal must stop at the query before registering runtime temporaries or visiting the operand. IR lowering emits the actual initializer or cast operation, not the expression queried for its type. A call inside a query can require signature completion and discover a specialization, but it must not execute at runtime. Validate unknown names and invalid arithmetic normally; do not replace an intended type rejection with an arbitrary unsupported-feature diagnostic.

## 6. Select a type arm before execution

The syntax declares bindable names once:

```lyric
func describe<T>(value:T) {
    matchtype<U> value {
        (U,) => { println("singleton tuple") }
        [U] => { println("array") }
        _ => { println("other type") }
    }
}
```

Use the existing header-expression parsing boundary so the following brace begins the arm list rather than a record expression. The optional header is a name-only declaration list, not the function type-parameter helper's constraint grammar. Each arm contains a type pattern or whole-pattern `_`, an arrow, and a block. Ordinary newlines or semicolons separate arms. Parse every block, even when it will not be selected.

First validate duplicate and shadowing header names and resolve every concrete name in every pattern. A misspelled concrete type is an error even after an earlier matching arm. Only declared header variables may bind; unknown names never silently become variables.

Then match in source order with empty binder fields for each arm. Concrete leaves require exact canonical identity, not argument conversions: an `i32` subject does not match an `i64` pattern. A repeated variable requires equal canonical types. `(U,U)` matches `(i32,i32)`, not `(i32,bool)`. A failed arm's partial bindings must not contaminate the next arm. `_` matches without binding anything. No selected arm produces `LYC346`. Reuse `semantic_match_shape` from inference, but compare prechecked concrete leaf facts exactly. Clear every header symbol after each attempt, including mismatches. On success copy only bound identities into a new lexical parent for the selected block, before checking its expressions. Never put the scratch header scope on that path.

Create a normal lexical scope for the selected arm and install only the type variables acquired by its pattern. In `matchtype<U> value { i32 => {...} }`, that body's pattern did not bind `U`; using `U` there is an unknown-type error. Bindings do not escape the arm, and independent sibling arms can use the same header names.

Store the selected arm's immutable child position in the match node's fact. Validate the position and node kinds before attaching the fact. The syntax already owns its children; a redundant stored arm pointer would need another relationship without adding meaning. Syntax changes invalidate the fact and its selection.

### A selected block is still a block

Check the subject through the same unevaluated operation as `typeof`. Check only the selected body, using the ordinary block checker. A statement arm can initialize a variable, return, break, or continue. Since selection is already known, there is no runtime branch-state intersection with the other arms. An unselected assignment must not initialize anything.

In a value position, require a value-producing selected block under the existing block rules. Do not infer function return signatures from that value or expand the language's treatment of noncontinuing value expressions as an incidental part of this feature.

Borrow analysis must visit only the selected block. Reuse its outgoing-result snapshot and post-cleanup validation. An unselected array resize cannot invalidate a live reference, but a selected resize still can. A struct can carry an ordinary object handle, not a stored reference. Save the struct result before releasing arm locals, then check that it remains usable after their finalizers. For example, if a counted local’s finalizer destroys an `Item`, the class-wide effect can invalidate an `Item` inside the result. Reject the outgoing value even if the caller never reads it. A finalizer that just prints must not invalidate the handle.

## 7. Lower the selection without losing cleanup

Do not manufacture a boolean condition and lower `matchtype` as an `If`. Neither the subject nor the unselected blocks belong in executable IR.

Lower the selected block directly into the enclosing execution region. Save the current boundary of that region's owner list. While lowering the arm, register locals and temporaries normally. This allows ordinary `return`, `break`, and `continue` cleanup to see all currently live holders.

On normal completion, preserve the outgoing result holder before dropping the other arm-local holders. Preserve the stable holder itself; do not replace it with a transient `Move` consumed more than once. A transfer and the storage holding its result have different ownership contracts. Remove the arm's ownership suffix and retain the surviving result in the enclosing region. Apply any already-validated widening at the ordinary result boundary. Unit selection still executes selected statements and cleans up their values.

On a noncontinuing path, use the existing transfer cleanup; do not fabricate a result or append unreachable cleanup. Remove the temporary bookkeeping after the transfer has been scheduled. An owned array or tuple result must survive its arm; a counted local that is not returned must finalize before the following statement.

Generic lowering also needs a complete callable inventory. Skip unresolved templates; register concrete functions before lowering calls. Have C emission enumerate actual source-kind IR functions instead of independently rebuilding its callable list from parsed declarations. Keep generated destructors and field-initializer bodies in their existing categories. Source traversal may still identify class storage and the entry point, but it must not omit discovered concrete callables or emit unresolved templates.

The retained IR inspection looks at `main` in a small selection example. Its only call must target the selected function, and it must contain no runtime `If`. The subject and unselected function declarations may still exist in the program; the requirement concerns executed operations, not an unrelated dead-code elimination pass.

### What the implementation costs

Compare the original `compiler` changes from `0ea3d8e` to `5947bed` with Edition 2 `src` from `23efbd3` to `f46eec5`. The original `FindSpecialization` walks the analysis list, even for unrelated templates. Here a template index hashes the ordered key and compares complete candidates. On a hit we still pay for forming and comparing the key, not a second tree. Each miss costs a syntax copy, private scopes and eventually a body in IR and emitted C. The discovery list supports cheap append and sequential traversal; arbitrary removal can require a predecessor scan.

Generated cleanup replaces hand-maintained reverse links. Permanent types remove the need for a binding object per argument. Existing IR enumeration saves a second inventory in the emitter. Reusing the call’s result cleanup for selected blocks works because lowering first snapshots a borrowed tail. Never drop the source storage before that copy.

There are tradeoffs. Signature state occupies space on symbols and selected positions on facts even when unused. Exact matching and inference share a comparison stack, but each attempt allocates scratch and resetting a header visits all its binders. Keep those costs distinct from lookup. Inference must finish nested calls before touching template binder fields, and must clear them even after a partial mismatch.

On one machine, generate 0, 128 and 256 groups with distinct function names. In each group, define `first<T>(value: T) -> typeof(value[0])`, select `[U]` to return the first item, infer an integer-array call, reuse it explicitly and infer a Boolean-array call. Assert the three results and print one dot per group followed by a final `ok` line. Time separate `--check` and `--emit-c` processes, alternate compiler order, discard the first pair and take the median of five runs for each compiler and operation. Compile and execute the first emitted C outside the timed interval.

At 256 groups the native O2 compiler took 26.42 ms to check and 34.30 ms to emit, versus 654.97 and 979.20 ms for the compatible Release C# bootstrap with `--fast`: 24.8× and 28.5× respectively. The zero-group check alone took 2.45 versus 439.02 ms. These are whole-process measurements, not isolated algorithm speedups or memory results.

## Exercises and completion

Start from the accepted Chapter 10 implementation. Keep public graders outside your solution and read-only. Do not inspect another Chapter 11 implementation or private repair history. The public language specification, PEG, fixtures, comparison rules, and earlier chapter teaching are available inputs.

1. Add the specialization vocabulary, ordered dependencies, copied syntax, complete relationship operations, and retirement paths. Test refused attachments and shared-owner teardown directly.
2. Extend signature completion and body discovery without duplicating the checker, borrow engine, or backend. Demonstrate explicit calls, reuse, recursive discovery, and the depth boundary.
3. Implement once-checked structural inference, preserving explicit-call conversions and reference acquisition.
4. Add `typeof` and its isolated semantic context. Test forward signature dependencies, cycles, and non-evaluation.
5. Extend both grammars for `matchtype`, validate all patterns, and check only the selected body. Integrate flow, result ownership, borrows, and selected-only IR.
6. Run every retained check through this chapter in both configurations, the separate PEG checks, and the walkthrough. Review declarations and cleanup paths as well as output.

Run the retained Chapter 10 sequence from `edition-2` with the current sources, not the previous executable. Use the compatible Chapter 10 bootstrap with `var`, `const` and paired C/header emission, without `--fast`. For each build, add the three runners in the [Chapter 11 contract](../graders/ch11/README.md). Run the independent PEG checks there in addition to Chapter 3. Exercise each candidate on its own sources and record the separate entry check even when package support is still missing. Do not install missing prerequisites automatically.

All cases in the three Chapter 11 runners and their syntax fixtures are retained; none is chapter-only. See [the public grader contract](../graders/ch11/README.md) for focused commands and exact comparison rules. Positives require successful C emission and execution at both optimization levels with exact output and no unexpected stderr. Negatives require the intended located diagnostic and exit status, not a crash or arbitrary failure. The IR inspection and its corruption controls are retained too.

The source-linked development model probe is supplementary author evidence, not a hidden student grader or a replacement for public behavior. Your structural self-review must still account for all owners, backlinks, refused mutations, derived syntax, and scope retirement. Passing output tests does not certify those relationships.

## Take it for a Spin

Run this Bash example from `edition-2` with the optimized candidate. The aggregate parameter borrows, so the generic function returns an explicit copy. The static query would print an error marker if evaluated. The comma in `(3,)` matters: `(3)` would select the last arm.

```sh
set -euo pipefail
d=$(mktemp -d)
cat > "$d/demo.ly" <<'LY'
func identity<T>(value: T) -> T {
    return copy value
}
func noisy() -> i32 {
    println("ERROR: type query executed")
    return 1
}
func describe<T>(value: T) {
    matchtype<U> value {
        (U,) => { println("singleton tuple") }
        [U] => { println("array") }
        _ => { println("other type") }
    }
}
func main() {
    let original = [3]
    let saved = identity(original)
    saved[0] = 9
    assert(original[0] == 3 && saved[0] == 9)
    println("generic array copy stays independent")
    let number: typeof(noisy()) = 7
    assert(number == 7)
    println("type query did not execute")
    describe((3,))
    describe(original)
    describe(number)
}
LY
cat "$d/demo.ly"
build/O2/lyric --emit-c "$d/demo.ly" > "$d/demo.c"
"${CC:-cc}" -std=c11 -O2 "$d/demo.c" -lm -o "$d/demo"
"$d/demo" > "$d/actual" 2> "$d/err"
test ! -s "$d/err"
cat > "$d/expected" <<'TEXT'
generic array copy stays independent
type query did not execute
singleton tuple
array
other type
TEXT
cmp "$d/expected" "$d/actual"
cat "$d/actual"
```

After the displayed source, the execution section must contain exactly:

```text
generic array copy stays independent
type query did not execute
singleton tuple
array
other type
```

There must be no `ERROR: type query executed` line. The script checks the process exit, stdout bytes, and stderr as well as the assertions. Try changing a pattern to an unknown concrete name: it should fail even if an earlier arm matches. Try changing an unselected body to a type-invalid expression while keeping it syntactically valid: it should remain unchecked until a call selects that arm.

These experiments distinguish parsing, pattern validation, selected checking and execution. They do not establish self-hosting.
