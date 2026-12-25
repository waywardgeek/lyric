# Chapter 35 — Self-Hosting

The first useful result of asking a compiler to compile itself may be a very good bug report. Ours asked why copying a syntax tree might destroy a symbol.

**Lyric compiles itself.** With native lifetime checks enabled, successive native compilers emitted byte-identical C and headers for the compiler itself. The failures below describe how we got there. See [the fixed point](#the-native-fixed-point) for the build and its limits.

## What would count as a crossover?

Keep the source revision, source paths, adjacent standard library, settings and C toolchain fixed. Work in fresh directories. Keep the bootstrap intact.

1. For the original Chapter 34 experiment use the pinned Release C# compiler (`9bcdfcf`). The direct-link migration used `c6fb08f` for normal checking and type preview. To reproduce the completed crossover, build the separate Release seed from `b26dde8`. Keep the original bundle intact. Use `--emit-c --fast --header-out` with the header path and absolute entry source. `--fast` skips the bootstrap's final lifetime-effects pass. It does not turn off the new compiler's own lifetime checker.
2. Ask this native compiler to compile `src/main.ly`. Native `--emit-c` and `--emit-c-header` are separate operations. Require success and matching inputs for both before using either artifact. Compile the generated C with `-Dmain=lyric_entry`. Compile `src/native.c` separately without that definition; it owns the entry point. Link with the matching native library adapters and deploy the same adjacent library. This gives the second native compiler.
3. Repeat with the second native compiler. Compare successive **native** emissions of C and header byte for byte. The C# and Lyric emitters need not agree on spelling. Compare executables separately and investigate differences, including build metadata. Identical output establishes repeatability for these inputs, not correctness. Keep the retained behavioral checks.

Do not time an early refusal against a complete compile. Compare repeated successful emissions, excluding the C compiler and linker, and identify the different checking modes. See [the timing comparison](#time-the-complete-emission).

## Read the first failure, not just the last line

At [Chapter 34](chapter-34.md), `Sym` finally resolved. Native emission then stopped at “Expected named reference.” In a disposable diagnostic build we reported the syntax span and its owning source at the address-lowering fallback. `expressions.ly:961` was a local initialized from `semantic_format_options(...)?`. The call returned a `Result`; propagation extracted a struct on success. `semantic_fresh_aggregate` recognized a call but not the enclosing postfix `?`. Classify that success as a fresh value. Do not invent an address or extend the rule to every postfix operator.

The next refusal was LYC330 in `prepare.ly` while calling a getter on a counted syntax child during a relationship visit. Compare a field read, an ordinary method and the getter on the same child. Only the field read passed. The extra caller temporary introduced a possible last release, even though the visit already prohibits destruction of the visited class. In lowering and validation recognize the direct load of that exact iteration binding in its own consumer. Follow generator expansion sites when necessary. Do not exempt a field read through the child or a saved or returned owner. All three checks then passed, as did 18 traversal checks and 20 executions. These two corrections landed with Chapter 34.

Now consider `GenericSpecialization.GenericSpecialization` in `src/semantics/generics.ly`:

```lyric
let root = semantic_copy_template(template.declaration.get_first()!)
let source = template.declaring_source.get_parent()!
```

Both compiler builds parsed all 73 sources individually. Both whole-program checks rejected the second line at `142:18`, byte 5969, with LYC330. Of 595 recorded stages at the chapter boundary, 593 succeeded and these two refused. Recognizing an expected diagnostic in a runner does not make the program compile.

### Trace the invalidator

A later read tells us which handle the checker distrusts, not what changed it. In an isolated copy of the generated compiler, trace the call edges exporting class destruction, the effects imported at each call and the first transition of an ordinary holder to `object_dead`. Record function identities, not just names. Compare with the untouched compiler's diagnostic.

The copy call at `141:16` already imported possible symbol destruction. Cleanup of the unwrapped getter result at `141:39` independently imported it. The path was:

```text
possible last release of SyntaxNode
    → destruction of its GeneratorExpansion
    → destruction of owned SemanticScopes
    → destruction of their SemanticSymbols
```

The checker predicts a possible cascade. We did not observe a symbol being destroyed at runtime. A small `owns` versus `refs` experiment isolated the cascade, but changing that edge alone would have broken the original contract. [Chapter 17](chapter-17.md) originally required the last holder of a draft loop site to retire its expansion. The checker currently cannot distinguish the saved template from another symbol of the same class.

## Two different proofs about a reference

Bill pointed out why we chose caller protection. Passing a counted value, including `self`, does not move the caller's reference into the callee. The caller holds the evaluated handle through later arguments and the call. A callee that saves or returns it must acquire its own ownership. This makes many pairs visible in one function.

### 1. Can the entire pair disappear?

Read the IR in region execution order, not arena allocation order:

```text
temporary = Ref(box)       →  temporary = Load(box)
Call(show, temporary)      →  Call(show, temporary)
Unref(temporary)           →  deleted
Unref(box)                 →  Unref(box)
```

Match the holder introduced by `Ref`, not the object. Both holders name the same object, but only one release balances this acquisition. `Load` preserves the point at which we captured the handle.

In `src/ir/operations.ly`, extend `ir_simplify_ref` before lifetime checking, even at optimization level zero. `ir_stable_snapshot` requires a direct immutable value local, not a participant borrow. An ordinary local owns its handle; a by-value parameter has its caller's protection. Require the same witness in `ir_valid_call` for the resulting load. Count every operand use, including repeated arguments. Follow siblings through the matching release, not just through the last read. Permit intervening calls and other temporary retains and releases only for stable storage. Stop at a release of the source, a transfer, write, region boundary or unknown operation. Rewrite the definition in place and delete the matching release through the existing in-flight work relationship.

Why not any field? A later argument could clear the field holding the only other reference, or the callee could remove a membership. The temporary must survive the entire interval. [Chapter 13](chapter-13.md)'s receiver inspection now requires the load and the original owner's later cleanup; `keep` must still retain a returned `self`. The amended inspection rejected the old IR and accepted the new IR.

### 2. Must this decrement test for zero?

A weaker proof can still help when the pair remains. At a particular `Unref`, if a non-null holder and one independent surviving owner designate the same object, the count before decrement is at least two. Decrementing cannot enter the destructor. **Still empty the holder and decrement the count.** A null or already moved-from holder requires no decrement.

The first implementation proves this case without a general count table:

1. In `src/ir/effects.ly`, after structural validation in `ir_check`, recompute `IrNode.nonfinal_release` for each `Unref` before propagating effects. Do not trust an old annotation after an edit.
2. Start from the released holder. For a stable local, `ir_copy_source` follows its unique initializing `Store` back through `Move` to the retained holder. A direct `Ref` holder needs no such detour. Require the retain and release in the same region and a different, stable source binding.
3. A protected external parameter survives local cleanup. For a local protector, require a single initialization, no unaccounted uses and a unique release later in the same sequence of releases. If the proof fails, keep the normal path. Scanning uses and cleanup successors can repeat work; this is not a constant-time count analysis.
4. Preserve the occupancy transition. Skip importing destruction effects only for the proven `Unref`. Membership removal and general aggregate destruction keep their own checks.
5. In `src/emission/classes.ly` emit a decrement-only helper for counted objects. Share the ordinary release prologue: read the holder, clear it and return on null. Production then decrements without testing the result. Debug also checks the handle and count and diagnoses a missing survivor. Retain the ordinary zero test, destruction hold and destructor for every uncertain release.

### Take it for a spin

Save as `copy.ly`:

```lyric
value class Box {
    func Box(self) {}
    final func finish(self) { print("X") }
}
func observe(x: Box) {
    let a = x
    let b = a
    assert(b == x)
}
func main() {
    let box = Box()
    observe(box)
    print("A")
}
```

From a temporary directory, with `COMPILER` naming the absolute native executable and its library installed alongside:

```sh
set -eu
"$COMPILER" --inspect-ir copy.ly > copy.json
"$COMPILER" --emit-c copy.ly > copy.c
cc -std=c11 -O2 copy.c -lm -o copy
./copy
```

Expect `AX`, with no newline. `x` is protected by the caller. `a` retains `x`; `b` retains `a`. Release `b` while `a` lives, then `a` while `x` lives. The last owner in `main` still needs the general release. Look at the generated calls as well as the output: a cleanup of an emptied move source does not change a count. Counting helper invocations alone overstates the work.

In the O2 compiler experiment, default, debug, SoA and SoA-debug clients all printed `AX`. The focused drivers passed 64 object-identity, four debug-mode, 18 cross-call safety and two production-handle checks. This is not a cumulative campaign for the new code. Self-check still refused at `generics.ly:142:18`.

## What remains open

Tracing occupied releases after pair elimination showed `Local` and `Ref` holders inside the copy loop. The caller's cleanup at `141:39` was an `UnwrapNullable`, not a `Ref`. The getter acquired ownership on the other side of the call. Rewriting a getter as a field read or inlining it might expose a pair, but neither proves the membership survives. A C `static inline` hint is useful for performance; the C compiler runs too late to establish Lyric lifetime safety.

Bill's design target is that inlining and redundant pair elimination should not change lifetime acceptance. A proposed extension tracks a minimum count with the identity of the guarantees behind it. Four guaranteed owners can lose three before the next release might be final. Saturating at “two or more” loses precision after the first decrement. `Move` changes the holder, not the count. At a join keep only facts justified on every incoming path. A function summary would need to relate a result to a particular argument or membership and describe operations that can remove that guarantee. These summaries and moves into calls are **not** implemented here.

A counted child's membership supplies one reference, not one per structural link. A parent backlink supplies none. Never assign `get_parent()` an unconditional minimum of two. With future concurrency, even a shared owner present at acquisition could disappear before release. Count only guarantees that remain protected; safe acquisition itself needs synchronization. The current compiler targets single-threaded programs.

### Which owner can disappear?

`template.declaration.get_first()` reads `first` from a `TailLinked` binding between `SemanticSymbol:declaration` and `SyntaxNode:declared_symbol`. The non-null result has a counted membership there. Copying syntax appends children through a different binding: `DoublyLinkedList` between `SyntaxNode:children` and `SyntaxNode:parent`. The existing `writes_links` bit answers whether a function can change links, not whether it can end that particular membership. An append to the copy is not evidence that the declaration lost its child.

The IR already distinguishes the operations. `src/ir/lowering.ly` emits `MembershipRetain` for a counted add and `MembershipRelease` for a counted removal. `src/ir/operations.ly` checks the charge and its placement. In `src/ir/effects.ly` only the release of those two imports possible destruction. Keep `writes_links` for `prepare`, which forbids both directions. That bit did not cause LYC330. What the caller lacks is a separate answer to “can this call remove the membership I am relying on?” An add does not itself remove a membership, but its body could call a helper that does.

A proposed summary would identify the binding that supplies the extra reference and any operations capable of ending that guarantee. Include implicit removal through parent destruction and transitive calls. A getter returning a handle does not itself guarantee that the caller keeps its receiver alive: even cleanup of a temporary parent could release the membership. If the guarantee is lost, use the ordinary release. This would address the caller's getter result; the copy loop's own cursor releases still require separate proofs.

## Does the site actually own the expansion?

Bill asked whether the compiler needed that cascade at all. The original C# design allowed individual retirement. In this compiler a failed expansion aborts checking. Even the retry that loads floating-point formatting discards the old compilation. Published syntax stays fixed until the analysis is retired. The only example we found that required a disappearing draft site to destroy an expansion was the model probe itself.

We changed the contract, not the destruction checker. In `src/common/generics.ly`, the analysis and producer still own each expansion. The `OneToOne` relationship from the loop site now uses `refs`. Its target is ordinary, so this is nonowning navigation. The probe still checks explicit rollback and producer retirement. Dropping a draft site's last holder must clear the expansion's site backlink while leaving the expansion, its owners and its declaration intact. Then immediately discard the analysis and verify the retained clone no longer has a declaration. Never resume checking a damaged draft: a nested expansion may have lost its site when an outer clone disappeared.

The revised probe passed 30 observations. The O2 build passed call admission and all four generator drivers in four configurations. Self-emission passed the old symbol read and stopped at `generics.ly:150:40`. The call to copy a split-class header was inside a borrowed visit over `SyntaxNode` objects. A copy can release temporary syntax nodes; a visit prohibits possible destruction anywhere in the visited class.

The first header is already copied. Rather than iterating all headers and comparing each with the first, start with the primary header's successor. Follow `declared_symbol.get_next()` through the unchanged source list, keeping a counted cursor during each copy. This preserves declaration order without borrowing a visited child across a call that may release syntax.

### A read-only query inside a visit

The successor walk passed the 16 nominal executions and 15 refusal checks. The next refusal was in `semantic_generator`. It visits a function declaration's children, finds the `ResultType` wrapper, takes its only child as `result`, and tests `semantic_text(source, result, "gen")` after checking the prefix kind.

Trace the operand of the rejected release before changing the loop. At `generics.ly:777:82` it was `Unref → Ref → Local`. The source was stable and the temporary had two uses. Between the retain and release the IR contained `NewArray`, `AddressOf`, `Call`, `FreeArray`: the string literal needed its own storage. For a stable source, let the matcher cross the allocation, address and cleanup of a byte literal. Keep those instructions and their order. This is not permission to ignore arbitrary array destruction.

After that change the refusal moved to `777:57`. A second trace showed `Unref → Local`. The caller temporary was gone. The local still owns the child returned by the getter. The class-wide visit guard treats its possible last release as a threat to the outer visit, even though the code only inspects the tree. Do not infer the kind of cleanup from the diagnostic column alone.

### Expose the link, protect the slot

The Lyric tester proposed direct navigation. In `semantic_field` allow a cross-package read when `semantic_managed_handle` proves that the selected field is a scalar role link in its own relationship. Keep the separate write check against the exact application. A client can mutate an ordinary writable child field through `first!`, but cannot replace `first`, pass it as a writable slot or read the private array buffer. A counted child saved before removal survived the call and finalized after its last local use.

We deprecated 16 library methods that simply returned links. They remain callable. The 33 direct substitutions in the Chapter 31 fixtures preserved the 14 execution results and nine refusal expectations. Do not mechanically replace every `get_first()` or `get_next()`: HashIndex computes both by searching occupied slots.

In a disposable compiler copy, changing only `part.children.get_first()!` to `part.children.first!` still produced LYC330 at line 777, column 57. The direct spelling exposes the link but `let result` still saves an owning handle. The earlier C# bootstrap also rejected the new field spelling at the visibility check, so migrating compiler sources requires a compatible bootstrap. These are different problems.

### Migrate the callers, not the searches

First change both compilers and keep the old getters callable. Then migrate the compiler and its model probes separately. Resolve each role against its receiver: `SemanticAnalysis:applications` walks a linked list, while `SemanticSymbol:applications` searches a hash index. Even on one index, `scope.parent` reads a stored backlink but `scope.get_next()` searches for another occupied slot. Neither a method name nor a role label alone identifies a forwarding getter.

The isolated migration (`bb860a4`) replaced 2,862 calls across 50 files and left 16 computed searches. The O2 build passed the 97 focused relationship and aggregate checks. All 13 affected model drivers passed after correcting the export layout. The first identity run failed before comparison: its driver needed the parent repository's `stdlib/errors.ly`, not the Edition 2 file. Reproduce that directory layout rather than changing the grader.

With the separate Release seed and `--fast`, the migrated compiler built. Its own lifetime checking still refused emission at `generics.ly:142:18` (byte 5771). With the Chapter 35 changes described above included, the O2 compiler again reached `777:57` (byte 35267). Reading `part.children.first!` directly removed the call, not the independent owner saved by `let result`. Neither experiment produced a second native generation.

### Two releases at the same column

Bill asked why pair removal did not handle this code. Keep `semantic_generator` unchanged. In a small self-relationship query, use a `value class` with a `DoublyLinkedList` of its own kind, a `refs` binding, and a caller-protected parameter `declaration`. Return a Boolean from inside `for part in declaration.children()` using a saved `let result = part.children.first!`, a tag test and a short-circuited call like `semantic_text`. Compare with the same query taking `part` as a parameter. Inspect both the IR and generated C. The direct query exposed the chain even when the visit refused:

```text
SelectField → Ref → Move → UnwrapNullable → Move → Store(local)
Unref(emptied unwrap), Unref(emptied capture)
read tag; If { read bytes } else { false }
Unref(local); Return
```

There is a simpler proof than identifying the membership. Immediately before retaining a live non-null counted handle, at least one reference already exists. In single-threaded code, if no count can fall between capture and cleanup, that reference survives. This does **not** say that a backlink retains a parent.

In `src/ir/effects.ly`, after validation, clear `IrNode.elide_count` before matching. In `ir_quiet_pair` walk back from the local cleanup with `ir_copy_source`, then check the forward sibling sequence and operand identities above. Require only that store, loads and the one release of this stable local. Inspect every intervening step up to that release, not just the last use. Allow the two empty-source cleanups; check both arms of an `If`. A return inside a called leaf returns to us; a return in our own interval could bypass the release. Inspect the leaf's entire IR, including loops. Accept only known operations such as reads, the byte literal's storage operations and the loop's direct unsigned 64-bit index store. Reject unknown calls, lazy globals, unrelated releases and membership removal. A saved last child followed by removal must still acquire its own count. This limited proof may rescan a leaf at different sites.

Mark both ends only on success. Keep the IR storage transitions and suppress destruction for this cleanup. In `src/emission/classes.ly` emit the capture without incrementing and clear the holder without decrementing. Keep the unwrap check, both moves and short-circuit evaluation. The first bootstrap attempts failed on a line break after `||` and nullable successor navigation. Split the conditions and bind the checked successor as a nonnullable `IrNode` before following its next link.

The O2 compiler **still reported 777:57**. Tracing the matched release and the failing instruction in the smaller visit showed different identities. The first was `Unref → Local`; the second was `Unref → Ref → Local`. The latter protects the generator receiver. Nested return and normal completion have separate cleanup sites for one capture. A direct `Ref` of a stable external value parameter can use `ir_nonfinal_release` even when the cleanup is nested: the caller protects the parameter until the callee returns. Keep the retain and decrement here. A local protector does not automatically outlive a nested exit. Do not give cloned producer parameters the external guarantee.

With both corrections the visit passed IR inspection. The O2 compiler passed 97 relationship and aggregate checks and 88 identity, debug, handle and cross-call checks. Native emission advanced to `src/ir/lowering.ly:57:17` (LYC330, byte 2558), at `ir_declare_body(program, node)?`. This is not a fixed point or a cumulative pass.

### Follow the exported cause

At `lowering.ly:57:17` the call and its `?` exit share a source expression. Trace the node passed to `ir_object_error` and the active frames in a disposable build. Keep the matching generated header: omitting it broke the adapter build. Decode opcode tags against the generating compiler. Here the seed used zero-based tags: 20, 18, 8 meant `Call → Load → Local`, not a store. The frames led through `ir_import_effects` and `ir_class_effect`. It was the call, not the error cleanup, that failed first.

Isolate one possible source. Forward a counted parameter `n:Node` to `observe(n)` in a helper called during a visit over `Node`. With an empty `observe` taking `Node`, C emission succeeded; changing just its parameter to `Node?` produced LYC330. The no-visit IR showed `Ref → Move → WrapNullable`. Widening a non-null handle does not change object identity. For this wrapper in `ir_nonfinal_release`, follow the move to the retain and require a stable caller-protected external parameter. Keep the retain and decrement. No such protection follows just from being nullable. Both signatures then emitted C. A separate earlier `--inspect-ir` attempt on the exact visit hit LYR006 in `decode` via `semantic_position` and `ir_write_node`; C emission does not establish that inspection works.

The O2 compiler still refused self-emission at the same call. Trace `ir_export_mutation` during summary discovery, not just `ir_class_effect` during checking. Print function identities and the callee or the release's operand chain. Two paths independently export possible `SyntaxNode` destruction:

- `ir_declare_body → IrNode` releases `SelectField(origin)` through a load of `self` before the constructor's store. Do not confuse this with the legitimate release during teardown. Proving a fresh slot empty is different from proving a retained copy nonfinal. A field not definitely assigned at a join might already be occupied on one path.
- `ir_declare_body → semantic_foreign → semantic_external` includes cleanups of the locals `node`, `name` and `marker`, as well as `UnwrapNullable → Move → Ref` captures of `node` and `marker`. These helpers inspect syntax but nested owners obscure that fact. The earlier single-pair proof does not cover this whole chain.

These are predicted effects, not observed destructions. At this point both proofs remained open.

### Empty slots and nested pairs

Start with the constructor. Validation requires a fresh receiver. In `src/ir/effects.ly`, `ir_empty_field` follows a direct field selection through a load of that receiver in the top-level constructor body. Require the next instruction to store into the same address. Walk the body prefix in execution order. Permit direct stores to other fields, simple value construction and the empty-array setup used here. Stop on a store to this field, an alias write, a branch, a call or an unknown operation. Not definitely assigned is **not** definitely empty. A failed proof keeps the release. For a proven empty field, `src/emission/classes.ly` need not emit even a holder clear. Do not change field teardown.

Compare emitted C before and after on a constructor with a tag, an empty array and a nullable counted field. After accounting for different deployment paths the first field release disappeared. The compiler still stopped at `57:17`. For a replacement control, pass two temporary items that print their numbers at finalization. Assign the first and then the second to the same field. Print `A` before destroying the box. The result was `1A2`, not `A2`.

Now match the inner intervals first. `ir_quiet_pair` accepts a retained handle moved into a stable local directly or through an unwrap, or an unwrap used for a read or call and released directly. Check operand identities and forward adjacency, reject escapes and require the matching cleanup in the same sequence. Mark the transfer chain and both ends only after checking the entire interval. A surrounding proof may cross that completed pair, its moved-out source cleanups and null cleanups. A decrement known not to be final still changes the count and does not qualify.

Clear marks on **all** bodies before using any of them. Within each function repeat until no additional pair succeeds. Each success marks a previously unmarked release. Sweep the functions twice: the first sweep settles leaves, and the second lets callers see them regardless of declaration order. This bound relies on refusing calls inside a leaf. Nested scans can repeat work; this is not a general interprocedural count analysis.

The O2 compiler passed the 185 focused checks and the `AX` walkthrough. These are not cumulative checks. Native self-emission advanced from the call at `src/ir/lowering.ly:57:17` to its `?` at `57:47`, LYC330, byte 2588. A fresh trace through `ir_release_effects` showed `Unref → UnwrapNullable → Move → Ref → SelectField(child) → Load → Local(source)`. This is the receiver `source.syntax_root.child!` of the inner visit. `ir_cleanup` unwinds owners in reverse and assigns the exit site to their releases. A diagnostic site does not, by itself, tell us which suspended visits remain active at each stage of unwinding. No change to the visit rule has been made.

### Distinguish the two temporaries at `?`

The call returns a `Result`. Propagation inspects it, constructs the outgoing error on failure, and secures that result before reverse cleanup. The rejected temporary was instead the receiver of the loop, acquired before entering the producer. When reverse cleanup reaches it on a terminal exit, the consumer and producer cannot resume.

In `src/ir/effects.ly`, `ir_leaving_receiver` recognizes an `Unref` of the actual receiver by syntax identity, using the same receiver selection as parameter zero. Require a suffix of cleanup instructions ending in `Return`. In `ir_visiting` skip only that visit for this destruction check. Keep walking outwards. Do not skip the release, suppress its effects, exempt the call or change the binding test. The first build failed on nullable navigation; bind the pattern before following its successor.

Return an error with message `kept` through `?` inside a visit over `root.children.first!.children()`. Before the change this refused with LYC330 at the propagation site. Afterward the caller printed `kept` with empty runtime stderr. Nest the same loop inside another visit of that class: the inner receiver cleanup still refused at the `?` because the outer visit remained protected. The focused traversal driver reported 18 checks and 20 executions. Native O2 self-emission advanced to LYC330 at `src/ir/lowering.ly:61:17`, byte 2848. This is not a cumulative pass.

### Retry exposed pairs

At `lowering.ly:61:17`, trace the effect exported by `ir_declare_members`. The equality `node.declared_symbol.parent!.declaration.first == node` still released a retained copy of `first`. The first trace injector could not identify `Sym` from an array-shaped field alone. Follow the declared symbol name link, not every array-bearing record. In a small `primary` query, after one simplification pass the right operand had become a load. That exposed a left-hand pair whose interval now contained just the load and the comparison. No new permission to cross an arbitrary release was needed.

In `src/ir/operations.ly`, repeat the in-flight walk of that function while a rewrite succeeds. Each success removes one `Ref` and its cleanup; no rewrite adds another. This can rescan a long function and is not a claim of linear time. The first version tested `pending.kind` after the rewrite. It simplified the comparison but failed self-check at `operations.ly:1130:24`: the helper can destroy an IR node. Return a Boolean from `ir_simplify_ref` instead. Return true immediately after deleting the matched cleanup, false on every refusal. Do not inspect a saved handle for evidence of progress after a destructive operation.

With that change the comparison used loads without the temporary release. Native O2 self-emission reached LYC330 at `src/semantics/declarations.ly:1755:17`, byte 84010. A disposable trace of `semantic_declare_shell` showed eight distinct call traces and eleven release traces exporting possible syntax destruction, including named locals and call results. These are conservative effects, not nineteen runtime destructions. The regression suite has not been rerun on this retry change.

### Hold the declaration while building its shell

In `semantic_declarations`, keep the two source-order passes separate. Preclaim contracts across **all** files before processing ordinary definitions. In each file start a counted cursor at `file.syntax_root.child!.children.first`. While non-null, bind the unwrapped current declaration, perform the existing checks and shell work, then advance via the current declaration’s `parent.next`. An error propagated with `?` cleans up the counted holders normally.

The cursor protects the current node, not the order of the list. This works because adding a declaration to a symbol’s `declaration` relationship does not splice the syntax tree’s `children` relationship. It trades count operations for the ability to call helpers that may release other syntax nodes. Do not apply this reasoning to a walk that edits its own input list.

The O2 build passed 185 focused checks plus nine CLI checks and eight native CLI cases, including eleven program executions across those CLI drivers. Native self-emission passed the two changed loops and stopped at `semantic_nominal_parameters(node)` in the separate member pass, `src/semantics/declarations.ly:1792:34`, LYC330, byte 85829. This was not a cumulative campaign.

### What does the cursor protect?

Use the same counted traversal for the remaining file declaration passes and the nested signature walk. Preserve the separate passes, written order and successor reads after processing. Only use this argument for helpers that leave the input child list intact. The cursor keeps a syntax node alive. It does not keep the ordinary objects reachable through its links alive.

At `declarations.ly:1797:21`, the first operand of the failing call was not the rejected input. Trace the actual operand passed to `ir_object_input` at the `object_dead` branch. It was argument four of `semantic_members`, the writable slot holding `borrowed_field: SemanticSymbol?`. This was not the counted declaration in argument three. The deferred LYC343 needs the first annotation’s position and the contribution file, not the symbol. Save those facts when discovering the field, including in generic contributions. Report at the existing decision point so earlier diagnostics keep their priority.

At `1838:42`, reacquire the global symbol through its declaration after resolving the type. Nine focused drivers passed at this stage: borrowed structs, enums, const references, return refusals, nominal generics and four global drivers. Later edits are not covered by those results.

After signature resolution, recover the method through its counted declaration before reading the successor. That alone moved the refusal from `1897:21` to `1904:18`: the outer application handle also needs refreshing. Use the method’s reciprocal application link even on its last contribution. Reading successors before resolution could miss additions. At `1925:32` the constants array saved ordinary symbols across later expression checks. Keep counted declarations in the existing ordered array instead. Start the dependency walk from syntax and follow the current symbol link to check and reset initializer state, including after failure.

The recursive tuple and union walk then refused at `153:29`. Initialize a counted component cursor from the first child after the singleton shortcut. The O2 native self-check still refused, now at `155:66` (LYC330, byte 8007), the ordinary `scope` argument to `semantic_read_type`. The cursor protects the component, not the scope.

Trace possible `SemanticScope` destruction through summary exports. Temporary bindings and input scopes are explicitly destroyed; failed relationship application rollback can also tear down an alias scope. No last counted release is required. Lexical nesting is nonowning, but scopes own symbols and symbols can own scopes. A freshly allocated root alone does not prove that every object reachable by destruction is fresh. These are possible effects, not evidence that the caller’s scope was destroyed. The scope proof remains open.

### Preserve one object, not a class

Bill pointed out that we had planned for precisely this limit of static checking. Resolving a tuple component can destroy a temporary scope without destroying the scope supplied by the caller. We need the latter promise, not a proof that no scope dies. Implement the assertion **before** crossover. In `semantic_read_type`, the intended statement before the recursive walk is:

```lyric
preserve scope
```

Start with a live ordinary object. The assertion lasts from this statement to the end of its enclosing block. It does not retain the object, delay its destruction or bring back a stale handle. Allow the checker to keep using this particular binding across conservative same-class destruction effects. Keep the effects for everyone else. Preserving an object does not preserve its children or stabilize its array backing.

In safe code the object carries a bit, initially clear. Each execution saves the exact handle and the previous bit, then sets the bit. Reject entry on an object already being destroyed. At the common entry to destruction, before finalization or unlinking, trap if the bit is set. This includes destruction through another alias or an owning parent. Checking at reclamation is too late: the finalizer could already have changed the program.

Register restoration with lexical cleanup. Run it in reverse order on fallthrough, return and propagated error, after securing the result. Restore the **saved** bit, not necessarily false. If recursion preserves the same scope, returning from the inner call must leave the outer assertion active. Unsafe code assumes the promise and omits the tracking, not required evaluation or other cleanup.

Check that destroying a different scope succeeds, that ending the last assertion permits normal teardown, and that ending an inner assertion does not cancel the outer one. Check both direct and cascading violations before finalizer output. Verify `?` delivers the original error and restores protection. Inspect unsafe output using a valid program; do not run an unsafe violation. Keep the old seed intact: `--fast` does not teach a parser new syntax.

This is the implementation contract, not yet a verified crossover result.

### A separate seed understands preservation

Add a contextual `Preserve` statement: `preserve name` is distinct from the ordinary call `preserve(name)`. Admit an immutable, nonnullable ordinary local or value parameter. Evaluate and check the name before asserting protection; a stale handle cannot become live again. In the C# seed, mark the target class so unrelated class layouts need no tracking byte.

Lower to a `Preserve` capture registered at that point in the existing reverse cleanup list. Its matching `Restore` consumes the capture, not the current value of a binding. Validate the handle type, input category and restore/capture connection. The runtime saves an identity and a previous byte, never a pointer into movable metadata. Resolve debug identities anew on restoration. Allocate/reset the byte on every fresh or reused slot in safe builds: clear, preserved or destroying. Trap with LYR016 before entering the destruction body if preserved, and before entering preservation if destruction has begun. Unsafe omits tracking, not evaluation.

For the C# lifetime graph, first emit ordinary use checking for the operand. Put a restoration marker in its ordered cleanup frame. Each effect event records the protected binding indices active there. A reverse exit walk excludes markers already crossed without popping frames needed to construct another branch. Popping a frame removes only its own assertions. Destruction summaries are unchanged; only invalidation of the particular protected binding is suppressed. A caller must assert its own survival promise across a call that exports same-class destruction.

The separate Release seed is `build/pseed.2OhukWcM`, with source and artifact manifests and the matching parent-compiler patch. The original rolehost and linkhost bundles remain intact. Earlier builds failed on omitted repository packaging inputs and a C# local-name collision; neither was a language refusal. A first client also used numeric print unsupported by this older seed; interpolation corrected it. A second client protected only the callee, correctly leaving the caller's subsequent use refused.

The final seed passed 20 runtime checks across AoS, SoA, debug and SoA-debug: nested same-object restoration, ordinary final cleanup, `?` error preservation/restoration, direct violation and an owning cascade. Positive outputs were `X7X` and `EX`; violations exited 1 with LYR016 and no finalizer output. Six additional checks covered mutable, nullable, counted and stale target refusals, an ordinary `preserve(...)` function, and attempted preservation from a finalizer before its side effects. Unsafe C contained no tracking. Receipt: `build/pseedcheck.dZ6oZQ2e`. These are seed checks, not native implementation or a cumulative campaign. No compiler source yet uses the new statement.


### Native preservation: syntax and cleanup construction

The first native slice adds the contextual parser branch, ordinary immutable
binding admission, a class-local tracking requirement, and explicit `Preserve`
and `Restore` IR operations. The preserve completion task captures the evaluated
handle once and registers a restoration obligation on the existing block cleanup
list. It does not classify the ordinary handle as a counted owner. Statement-end
temporary cleanup must not consume this obligation; block exit, return and `?`
use the existing reverse cleanup traversal instead.

The verified separate seed compiled these native sources with `--fast` in
`build/pnative-front.2o1FBDPs`; input fingerprints matched before and after.
The preceding attempt exposed a missing exhaustive syntax inspection arm.
The lowercase inspection label was corrected afterward and remains to be checked
in the next build. This is source integration evidence only: native static
protection intervals and runtime enforcement are still pending. No compiler
source yet asserts preservation, and no new self-hosting result follows.


### Native preservation: checked interval and runtime enforcement

The native checker uses its existing per-node control-region frames, not a
second binding registry. Each exact immutable binding carries a temporary
preservation depth. `Preserve` first checks operand liveness, then increments
that depth and protects its saved capture. `Restore` decrements the binding
and ends capture protection at its actual reverse-cleanup position. Nested
assertions therefore balance independently. Sibling arms and loop revisits
restore the frame's incoming depth: cleanup on a terminal path must not clear
an assertion on another path. Structured lowering balances assertions introduced
inside each region before its continuing exit. Clear these temporary facts on
all checker exits. Class destruction summaries, visits, selected backing and
unrelated aliases remain unchanged.

Safe runtime emission adds a byte only to marked classes. AoS initialization
clears it with the record; SoA reserves a byte column and resets new and reused
slots. Per-class preserve/restore helpers resolve debug identities afresh and
never retain metadata addresses across calls. Each capture saves the previous
byte. Destroy checks for preserved state and records destroying state before
calling teardown. Preservation attempted during finalization fails before later
side effects. Unsafe emission keeps operand capture but omits metadata and
tracking helpers.

The first static-slice builds exposed unsupported compound field assignment
and a validator local-name collision. Explicit assignments and the distinct
`preserved_symbol` name corrected them. `build/pnative-static.ttyh4UcA`
then compiled successfully. `build/pnative-runtime.p6Yg7ziq` compiled through
the verified separate Release seed with `--fast`, linked at O2, and retained
matching input fingerprints and the verified adjacent library. The earlier
inspection-label correction is included in these builds.

`build/pnative-check.Jt3EAmW9` passed the same 20 runtime cases in all four
layouts and six admission/lifetime controls as the seed, with exact positive
outputs and LYR016 violations before finalizer output. Unsafe output had no
preservation tracking. Client and native artifact fingerprints matched.
These are focused feature checks, not a cumulative compiler regression pass.

The next compiler use adds `preserve scope` at `semantic_read_type` entry.
This states the required instance-survival promise explicitly rather than
rewriting scope ownership or suppressing class effects. Its self-compilation
result remains to be measured; no fixed point follows from the feature tests.


### The preserved scope passes; a nullable parameter cleanup remains

The rebuilt native compiler in `build/pscope.qybRsB3R` used the verified
`pseed.2OhukWcM` Release seed with `--fast`, then compiled and linked at C O2.
Its sources and adjacent library were verified. The first self-check command
incorrectly supplied the seed-only `--header-out` option and exited 2 with usage;
that receipt is retained, not counted as a language-check result. Native emission at that point
used separate `--emit-c` and `--emit-c-header` operations.

The corrected self-emission in `build/pscopeself.BXw56aP2` ran the same executable
with native lifetime checking enabled. It passed the former recursive `scope`
refusal and exited 1 with LYC330 at `src/common/scopes.ly:358:22`, byte 19835.
Source and artifact checks matched before and after. No fixed point or cumulative
regression result follows from this advance.

Disposable generated-C traces, never changes to compiler source, isolated the new
failure. `pformattrace.vbORqY9Z` showed it was not the operand dead-root check;
`pformatstack.pt2hLfzZ` identified the constructor-return check. The coordinate on
`self.options = options` is the generated return's origin, not evidence that the
scalar-only `FormattingOptions` assignment destroys objects. An initial replacement
hypothesis was also rejected: OneToOne `insert` requires an empty slot rather than
replacing its child.

`pformatdeath.z2DwLCxv` and `pformatchain.uN5Xl111` identified the actual conservative
invalidation: `Unref -> UnwrapNullable -> Move -> Ref -> Local(site)` in the
`FormattingFact` constructor. The counted SyntaxNode parameter `site` is
caller-protected, but this nullable-unwrap temporary release is not recognized by
`ir_nonfinal_release`. Its possible SyntaxNode destruction imports destruction of
the owned FormattingFact and marks the constructor receiver dead. All trace runs
reproduced the exact production diagnostic and verified their frozen inputs.

Proposed next change, pending discussion: recognize this exact unwrap/transfer
shape only when it leads to a stable external value parameter, retaining the null
check, clear, and decrement while proving the release nonfinal. Do not generalize
to mutable/local protectors or erase destruction summaries. Adding `preserve self`
is not the recommended workaround for an already caller-protected counted owner.
This proof extension has not been implemented or tested.

### Borrow a parameter through a temporary conversion

Bill chose a stronger, simpler rule instead. The caller already protects the
object passed by value through callee cleanup. We need neither a numerical
reference-count interval nor a guarantee about what happens to other owners.
Do not infer the same guarantee for a field of the protected object.

After validation, start only at a Ref of a stable external value parameter.
`ir_parameter_temporary` checks all uses of that holder. Calls borrow, field
selection and comparison observe, and Unref clears. Follow a Move only to a
single nullable wrap or unwrap. Reject other uses, notably a transfer into an
owning store or return. Only after the complete chain passes, walk it again to
mark the capture and all its releases, including alternative exits and emptied
move sources. Keep the null trap and clearing, but omit both count operations.
A caller taking its argument from a replaceable field still needs protection.

The O2 compiler in `build/ptemp.viFYlxkt` passed the constructor site; seven
focused drivers passed in `ptests.FlusqK7A`. A probe cleared the caller's field,
then observed the saved parameter; a separate function returned its argument.
The first probe used `func final`, an ordinary method, so no finalizer ran.
With `final func finish`, old and new clients printed `7XA7X` at C O0 and O2
(`pfinal.eqBFbuQg`). The new observer had no count operations, but the caller
and returning function still retained. This is not a concurrency guarantee.

### Retire forwarding getters

The earlier compatibility phase is over. Remove the sixteen literal link
forwarders from the six Edition 2 relationship units. Keep HashIndex's
`get_first` and `get_next`: they search occupied slots. Keep checked indexing,
bookkeeping and user-defined methods. Three remaining standard-library calls
in the hash and permanent-class drivers now read the links directly.

With the updated adjacent library (`noget.IwmM6H4O`), the old Group getter
failed with LYC329, and the relationship, hash-index and create-only drivers
passed. The Chapter 31 walkthrough (`nospin.K4Fo6ws8`) checked count, index,
detachment and order 10, 30, 20. Native self-emission before and after removal
stopped at the same LYC330, `src/semantics/types.ly:658:49`, byte 24283.
The next question is which effect `semantic_variant_arity` imports during
the borrowed visit. No fixed point or cumulative regression claim yet.

### Why the arity query still looks destructive

The disposable trace `arity.uOOBSKoo` reproduced the visit refusal and found
both the unwrap temporary and the saved payload local exporting possible
SyntaxNode destruction. In `qcount.vX4dkln1` the first rejected operation in
`get_count` was a Store. Stopping at the first rejection hid the rest.
`qbarriers.TMr22rCr` recorded every rejected step in that leaf while preserving
a failed verdict. It reproduced the same LYC330. The barriers were stores to
u32 and nullable locals and an unwrap of a loaded nullable handle. Compare
`DoublyLinkedList.get_count`: it increments a counter and advances a borrowed
cursor. The trace identifies rejected operations, not actual destruction.

Proposed, not implemented: recognize local u32 bookkeeping and verified
nonowning participant cursor stores and loaded unwraps in a checked leaf.
Keep actual decrements, membership releases and unknown calls as barriers.
No membership-stability analysis follows from the method name, and the trace
does not establish that fixing this leaf suffices for both enclosing pairs.

### Is the quiet-interval proof optional today?

In `build/noquiet.8Me38lU0` (10471) a disposable generated-C copy returned
false at entry to `ir_quiet_pair`, leaving caller protection and the native
lifetime checker enabled. With the getter-free library, self-emission exited
1 at `src/semantics/generics.ly:775:57` (LYC330, byte 35214), earlier than
`types.ly:658:49` with the proof enabled. This is a dependency of today's
source and checker, not evidence that self-hosting inherently needs this
optimization. A local instruction scan cannot rule out a concurrent release
by another thread. Do not extend it to shared mutable data on that basis.

### Prefer an owning cursor to a quiet-interval assumption

Bill and I retired `ir_quiet_pair`, its helpers and the repeated sweep rather
than extend a local instruction scan to stand in for protection against other
threads. Keep the independent owner proofs. A cursor is the variable that
remembers where to continue. A relationship visit borrows its iteration
variable. Outside relationship code, `var cursor: SyntaxNode?` initialized
from `children.first` owns a counted handle because SyntaxNode is a value
class, not because of `var` or `while`. Read the next link after inspection
and before dropping the current node. This requires a stable traversal order;
keeping a node alive does not keep it attached or synchronize a shared list.

Native self-emission with lifetime checking after each O2 build:

- `ownwalk.CnQDXp4t`: generator classification and enum injection switched to
  owning cursors; LYC330 lowering.ly:57:17.
- `ownbody.PGhUHhpJ`: body declaration walks follow child and contribution
  links separately; LYC326 arithmetic.ly:112:90.
- `intcopy.vR3wqMAo`: copy three IntegerConstant arguments before allocating
  another SemanticFact can move the borrowed storage; LYC330 expressions.ly:500:25.
- `exprscope.QY8Y3TT2`: preserve the evaluation scope through assignment-frame
  cleanup, including errors; LYC330 blocks.ly:10:13.
- `pattern.jnNVdcur`: own the tuple pattern cursor during recursive preparation;
  LYC330 bodies.ly:65:58. No fixed point or cumulative regression claim.

### Keep the lookup live, not the old answer

`bindscope.vVPugP9g` protected the lexical scope across annotation and
initializer checking. That did not protect a saved participant view. In
`bindview.YICyjFb0` keep the counted annotation syntax instead and resolve
its current view at publication. Only an inferred declaration inherits the
initializer's view. `tuplewalk.gDechmXy` keeps each tuple child through the
recursive check and advances the component index and cursor together.

For a package global, return the counted declaration after resolving its type;
the reader and assignment checker then follow its live symbol link. Null
still distinguishes ordinary member access from package lookup. The first
build (`globaldecl.JoongLH9`) found a stale `found` guard, corrected in
`globalguard.OrW8jdeU`. `assignscope.IuYgLRTB` protects the assignment scope
and destination symbol while checking the right-hand side. Keep only the
permanent expected type for a field or index. Do not snapshot assignment
flags: the right-hand side can itself initialize the destination.

Nine focused drivers passed in `assignchecks.yezhc1aF` on that build.
`assigntrace.oBnJmpRb` traced the next refusal to Store of the NewObject
result, not an input to IdentifierBinding. The constructor attaches itself;
there is no need to save its unused result. `assignlink.66NlYLW5` kept the
call and omitted the local. Native self-emission stopped at LYC330 in
`semantic_if`, bodies.ly:321:21. This last change postdates the nine drivers.

### Branches, matches and lexical function identity

Keep the same assignment scope until its frame closes, even on errors. A
callee's `preserve` ends before its caller unwinds. In `semantic_if` and the
match helpers, stop forwarding a saved nullable function across evaluation.
Follow the enclosing function link at block entry instead. The arm already
links to its binding scope; its lexical parent resolves annotations, while
pattern names belong to the arm. Hold the counted arm separately from the
root alternative. Advance owning tuple and variant cursors with their field
indices after successful recursion. Resolve the owner after qualifier checking
and preserve the selected variant through field checking and publication.
Only unguarded alternatives contribute coverage.

The initial arm-frame edit guard rejected its own intermediate state before
writing. Check the final signatures and callers together. In `semantic_block`
keep the pre-indexed scope across iterations; a later statement's effects can
reach an earlier line on the next iteration. Look up the current function only
for Yield, Return, For, While and matchtype. Preserve the actual return owner
through result evaluation and constructor completion. Keep the Prepare check
on entry. These changes in `src/semantics/bodies.ly` built through the separate
Release seed with `--fast`. `blocklookup.sufcHc8u` linked at O2; full native
self-emission stopped at LYC330 bodies.ly:1158:59, byte 54902. This is not a
fixed point; the earlier nine-driver run predates the branch and match work.

### What crosses the loop boundary?

In `semantic_for` and `semantic_while`, keep the scope that owns the assignment
frame. Resolve the consumer's function from its lexical scope when needed;
the producer clone has its own function. Reacquire the prefix scope after
checking the test. After checking a function body, follow the declaration to
its function again and reset constructor field state before propagating errors.
Keep the member syntax across each body check and the field's canonical type
across initializer evaluation. The 21 stages in `walkchecks.dNbWF2jL` passed
on `memberwalk.0HSdj9rX`, including generator checks in four configurations.
They predate the following discovery changes.

File syntax is fixed, but checking a method can append another application or
specialization. Read the successor **after** checking the body. Follow the
counted declaration back to the method and its application. `methodwalk.DHgl5Jhq`
still carried an ordinary specialization across the other list's pass. In
`bookmarks.OHL1OBGW`, save the application's copied root and the specialization's
primary concrete declaration instead. The shared template would not identify a
position. Recover each item via its reciprocal links before reading its successor.
If no application was processed, check whether a first one appeared while
processing specializations. These walks rely on successful work staying linked;
counting syntax alone would not enforce that invariant.

The managed-buffer audit visits applications, contributions and uses. A trace
(`audittrace.CEcUUeFG`) identified the affected class as `IdentifierBinding`,
the innermost visit. Saving the next ordinary binding before dropping the current
syntax still failed at the next loop test (`auditwalk.wo0YBGu4`). Acquire the
next counted identifier **before** releasing this one. The audit and read check
leave bindings attached. Both use `semantic_use_node` to convert the first or
next binding to its identifier, preserving null at the end. A plain assignment
destination still does not count as a read.

`auditnode.6Pu9LmjS` reached the read check at `bodies.ly:1611:20`.
`readnode.LP37sdCj` built with the separate Release seed (`--fast`) and C O2.
Native self-emission with lifetime checking stopped at LYC330 in
`capabilities.ly:18:45`, byte 905. `discoverychecks.PHbg0kT9` passed all nine
focused drivers: nominal generics, both relationship suites, managed aggregate
participants and the five Chapter 33 behavior drivers. This is neither a
cumulative pass nor a fixed point.

### A counted generator and a shorter protection interval

Use a free generator `syntax_children` for the two nested child walks in
`semantic_constraints`. Its counted cursor survives `yield`; read the next
link after the consumer finishes and before dropping the current child. This
requires stable child links. The consumer gets an owning copy. In the small
`gencompare.1QFvFqN1` comparison both walks printed 7 at C O0 and O2. Generated
C showed an extra retain for the parent and a retain and release per yielded
copy. That is not a timing result. `directyield.Uj538zx5` failed with LYC304
on chained navigation after an unwrap; keep the named nonnullable child.

The generator does not keep the ordinary input scope alive. Preserve `inputs`
through the loops and `contract` through the cycle flag reset. Save the result
of checking obligations instead of propagating it immediately: even a failure
must clear the flag and destroy the temporary scope. The O2 build in
`capchildren.VgoDV5hh` reached LYC330 at `capabilities.ly:56:5`, byte 2767,
on `bindings.destroy()`. Protection must end **before** that intentional
destruction. Both the separate seed and the native compiler parsed a standalone
block but rejected it semantically with LYC306 (`braces.w40OuHJv`). Standalone
lexical blocks are a proposal, not an implemented feature.

### Standalone blocks: end protection before destruction

Bill approved standalone blocks for both compilers. A block statement executes
once, in a child lexical scope. It does not introduce a conditional, a loop or
a new return target. Its local names end at the closing brace. Assignments to
outer bindings survive. This gives `preserve` an explicit endpoint without a
second statement that could accidentally cancel an outer assertion.

Save this as `block.ly`:

```lyric
class Box {
    func Box(self) {}
    final func finish(self) { print("X") }
}
func main() {
    let box = Box()
    {
        preserve box
        print("A")
    }
    box.destroy()
}
```

Run `"$COMPILER" --emit-c block.ly > block.c` with the native compiler,
then `cc -std=c11 -O2 block.c -lm -o block && ./block`. Expect `AX` with
no newline. `A` runs under protection. The closing brace restores the old
state; only then may `destroy` enter the finalizer and print `X`. Extending
protection to function exit would make this intended destruction trap.

Both parsers already produced `Block`. In the C# seed's statement dispatch,
use `CheckBlock` and `BuildBlock` with their normal child scope and cleanup
frame. In `IR/FunctionLowering.cs`, let a missing `ending` distinguish a
standalone block from a region that needs a terminator. Save the current
owner count before scheduling its statements. On fallthrough call `Cleanup`
in reverse order down to that count, not through the enclosing scope. A
preservation capture needs `Restore`, not an ordinary drop. A terminal return
already emitted its cleanup. In either case trim the compiler's owner list
back to the saved count. Emitting runtime cleanup and forgetting the finished
scope during compilation are different jobs.

In `src/semantics/bodies.ly`, call `semantic_block` in statement mode with
the current scope as parent and the same enclosing function. Propagate its
continuation result. In `src/ir/lowering.ly`, schedule `InlineBlock` in the
current region. It schedules its own `FinishStatement`; do not schedule a
second one. As in the seed, no new IR opcode or C branch is needed.

In `src/semantics/capabilities.ly`, declare `checked: Result<unit>` outside
the braces. Inside, preserve `bindings` and `contract`, set `checking_bases`,
assign the result of `semantic_obligations` to `checked`, and clear the flag.
Outside, destroy `bindings` and return the saved result. Using `?` here would
skip the manual flag reset and scope destruction on failure. The block ends
the assertions; it does not perform that application-specific work.

The separate Release seed `bseed.WyVG56pN` and the native O2 compiler both
ran the example. The native build `blocks.i5Ym6ZbD` used `--fast` only for
seed construction of the compiler. Full native self-emission passed the
intentional destruction and stopped at LYC330, `capabilities.ly:74:41`, byte
3600. `blockcheck.QPeyS9UL` passed the walkthrough and the published
`graders/ch31/static_capabilities.py` suite (45 execution and 34 rejection
cases). These are focused checks, not a completed crossover.

### Count values, not structural slots

Tracing the refusal at `74:41` showed the suspended visit rejecting possible
destruction of a counted class. Converting IdentifierBinding and FormattingFact
to counted classes in a disposable copy did not move it. The first attempt
also exposed an explicit formatting rollback that had to detach memberships
instead of forcing destruction. Do not adopt that experiment: losing one
parent would no longer necessarily retire its dependent.

Bill wanted the same ownership for a handwritten loop and a generator. Give
counted locals and yielded values normal ownership in both compilers. Keep
caller protection for value parameters. In native lowering acquire counted
reads even from managed slots. Remove the special participant call shortcut
from lowering and validation together. Keep class-wide visit rejection for
ordinary children; still propagate destruction effects to ordinary dependents.

Try a linked list with one counted child, held only by membership. In the
consumer unlink it, check its id, print 7 and return immediately. Print X in
the finalizer and A in the caller. `solevisit.qWcApSO7` and `soleout.hx13WFLb`
produced `7XA` at C O0 and O2 with the Release seed and the first native
build. This tests early exit, not resuming a modified traversal.

`ownnative.rANiAAYT` exposed seven failures. Four wrong finalizer counts came
from treating a writable formal alias of a structural slot as ordinary owning
storage. Restore the participant-slot test for that alias, not for a local
copy (`ownalias.laq9CgRI`). Three preparation refusals remained. In a small
comparison, IR showed Ref, Load, Binary, Call assert, Unref. Once only the
release remains, the resolved built-in assertion consumes a Boolean and
continues or traps. Let `ir_simplify_ref` cross it without removing argument
evaluation or allowing arbitrary calls. Do not weaken preparation checking.

The O2 build `ownassert.9SWQfouE` passed 58 execution and 46 rejection cases
across the Chapter 13 relationship, managed aggregate, library relationship
and hash-index drivers. Full native self-emission passed `74:41` unchanged
and stopped at `capabilities.ly:78:63`, LYC330 byte 3919, on the ordinary
scope `bindings`. This is not a fixed point or a cumulative regression result.

### Use the index for lookup, not diagnostic order

Preserving `bindings` in `semantic_obligations` cleared the scope refusal.
Recovering the sole role after checking bases still left a suspended visit
over ordinary requirement symbols (`roleonly.MVVfQFe1`, LYC330 at 90:17).
Instead, keep base checking first and enumerate requirements from the counted
syntax, as described in Chapter 32. Drop the forwarded role. Both direct and
nested declarations use `semantic_requirement`; `semantic_satisfies` still
looks up an implementation by name. No extra list or sorting pass is needed.

`sourceorder.7IUO8oh9` passed 45 execution and 34 refusal cases in
`ordercheck.Yu8GJwxS`. With two missing methods, putting the direct method
first selected 2:5; putting the participant block first selected 2:15.
A missing base requirement won at 1:21 and a field still failed at 2:15.
All four produced LYC303 with empty stdout. Native self-emission advanced
to LYC330 at `capabilities.ly:140:26`, byte 6703, after signature resolution.

### The method is not its parameters

In `semantic_satisfies`, keep the selected method through signature resolution.
A builtin need not have a declaration to look it up from again. Keep the
substitution scope through the comparison and each formal only through its
own annotation check and successor lookup. Preserving a method does not
preserve its parameters. Reading the next formal early would merely carry a
different ordinary handle through the same call.

The disposable `matchscope.lRRh2zjk` reached `declarations.ly:43:21`. Even
though `typeof` does not execute its operand, checking it temporarily changes
assignment state. Preserve the scope in `semantic_query` so Finish can undo
that work on success and failure alike. Do not propagate an error before
closing the frame.

`queryscope.lDqlYSoT` (Release seed with `--fast`, O2 native build) passed
45 execution and 34 rejection cases for capabilities and 17 execution and
9 rejection cases for `typeof` in `querychecks.sRBojJ2Y`. Full native
self-emission still refused with LYC330 at `declarations.ly:543:35`, byte
26683, comparing a split definition's parameter with its declaration.

### What has to survive a signature check?

In `semantic_bind_body` the implementation's parameter annotation must match
one particular formal of the contract. Protect that formal until we have read
its type and successor. `splittry` still carried the lookup scope through the
loop. `splitparent` read it from the implementation scope's lexical parent
but still carried the formal cursor around the outer declaration walk.

Even `()` has a Parameters group. Start the cursor there and leave it there.
At the end of the group, remember only whether we consumed every formal.
Keep the decision at the block so a bad result annotation still gets its
turn. Result lookup uses the body scope, where parameter names are visible;
parameter annotations use its parent. Publish the replacement list only
after matching. `splitgroup.7qjfvjV1` reached the global reset instead.

A reset needs identity, not a Boolean. In `semantic_global_type` and
`semantic_signature`, preserve the exact symbol before setting Active.
Restore Pending before propagating an error; only success publishes Complete.
`splitglobal.GIgN7ZS2` passed the global reset and stopped at the function
reset (724:5). Checking revised sources with that executable exposed the next
issues at 837:25, 978:30, 1034:40 and 1126:37 in `declarations.ly`.

Use the permanent receiver type for type comparison, not for identifying a
relationship role. Read the contributor from the function when assigning the
view. Keep the counted contract syntax through constraint checking and follow
the specialization to its template again afterward. Keep lookup and insertion
scopes distinct: enum payload field names must not change how later payload
types resolve. When two bindings name one scope, nested preservation restores
the previous state, not necessarily the unprotected state.

`enuminputs.2Dnh5I2u` and the rebuilt `declscope.VVppKiiz` (Release seed
with `--fast`, O2 native compiler) both stopped at LYC330 in
`expressions.ly:534:51`, byte 24025, with native lifetime checks enabled.
`declchecks.b9w56X8x` on the rebuild passed capabilities (45 executions,
34 rejections), `typeof` (17 and 9) and enums (197 and 168). These are 470
focused cases, not a cumulative run or a fixed point.

### A lookup miss is not a symbol

In `semantic_call`, a package hit selects the function directly. Only a miss
needs variant inference and method lookup. Writing null back after inference
(`pkgmiss`) got through one join but `staticmethod` hit the same problem at
the next one. Instead split the paths and carry one selected function plus a
Boolean saying whether we already checked the method. After evaluating a
receiver, produce a fresh primitive lookup result even on a miss.

Keep the caller's type name distinct from the method selected on its concrete
type. A builtin may lack syntax. Where signature resolution does take a
declaration, keep that counted node and follow its current symbol afterward.
Save the class result type *before* switching to its constructor. Preserve the
current formal through its argument and successor read, but save a scalar
acquisition mode or canonical byte sink type when that is all we need.

`calltemplate` protected the template through argument resolution but still
failed reading the writable output slot. Return the concrete declaration from
`semantic_instance_declaration` instead. Its syntax survives independently;
the caller follows the live symbol link. Selection itself must not bind a
class as the callable or invent an identifier use for implicit formatting.

### Formatting rollback and field order

Keep the scope through selection. Protect the root choice in a short block,
carry the status out, then destroy the choice on failure. `choiceblock`
exposed LYC326: protecting an object does not stabilize a borrowed field.
Copy the seven scalar options once. That exposed LYC330 at the same call.
Read each canonical field type by index from the completed ordered layout
before specialization instead of suspending a visit over ordinary symbols.
Use element formatting for enum payloads and link formatting for class links.

A site owns its root choice; that choice owns its pieces. Follow the site
link when attaching a piece. `formatpiece` still failed storing the result
of construction with a mutable nullable location. Pass null for a piece and
the site for a root directly. `directsite` cleared that refusal; this alone
does not identify the precise cleanup instruction responsible.

`exprbuild.ei4q4Sn9` (Release seed with `--fast`, O2 native link) reproduced
LYC330 at `generics.ly:407:19`, byte 17837, with native lifetime checks on.
`exprchecks.Jta6cVVI` passed 547 focused cases: capabilities 79, typeof 26,
enums 365, generics 27, formatting execution 13 and formatting semantics 37.
This is not a full regression run or a fixed point.

### Read the successor late, but keep the current position

Discovery can append another specialization while processing the old tail.
Preserve the current instance through expansion and read `discovery.next`
**after** success. An early read would miss the append. In inference, by
contrast, the template variant and concrete variant are different objects.
Keep their common permanent name, then look up the concrete variant. Finish
checking arguments before writing inferred binder types: a nested call can
use the same template. Keep lexical and binder scopes distinct in `matchtype`;
validate all arms and recover the enclosing function only at block entry.

In relationship matching protect the current formal through the successor
read. Protect the temporary inputs during checking, then leave the block
before destroying them. Do the same for the draft application on rollback.
`placement.pOjVi5dn` failed at the contribution append, not the layout append.
Keep four roles distinct: aliases resolve annotations, the participant's
member scope handles lookup, the layout orders fields and the application
records who contributed them. A label changes lookup, not physical order.

Keep the counted result of `semantic_storage_root` while reading its binding.
In `ir_capture_object`, preserve the current formatter piece through its use
and successor read. In `ir_format_captured` the root doesn't advance: read it
from the site after assembling parts. `rootformat` still used the old selection
after constructing the unit literal; refresh that path too. These were source
checks with the preceding executable. `unitformat.FVx7Lgsm` reached LYC330
at `src/ir/lowering.ly:1226:39`, byte 56826, on `piece!` in `ir_tagged_parts`.

### Explain a refusal without changing the decision

Bill asked for the call path. Start with the rejected read, but don't guess
that the last call we visited caused the problem. A branch may destroy an
object and return. That branch cannot explain a read after the conditional.

In `ir_export_mutation`, when first discovering a destruction summary,
link the effect to its instruction and, if imported, to the callee's existing
effect. Use the nonowning `explained_effects` and `explanations` relationships.
Never replace this first derivation. Each step goes to an older fact even
when calls are recursive. This is one possible reason, not the shortest path.

In `ir_walk_storage` keep a local array of `IrDeath` events. The graph is
fixed during the walk. Record the instruction, affected class and optional
imported fact once when the class effect first invalidates any live holder.
Share that event among those holders. Zero means live; a nonzero `death_event`
is the one-based position of its explanation. Save and restore it in the same
frames as the old Boolean. At joins keep one contributing reason. A backedge
changes the loop header only from live to possibly dead, not when a second
explanation arrives. Fresh acquisition clears the event. A prohibited ordinary
visit reports immediately rather than waiting for another use.

In `ir_object_error` render the explanation into the analysis's byte buffer
before retiring the temporary summaries. Resolve each instruction in its own
body and site source, quote paths, and name implicit cleanup. Print the notes
below the unchanged primary. The log costs space per invalidating event and
the frames now carry positions instead of bits; only failures format text.

`deathnotes.uKyZ51WC` built with the isolated Release seed `ownunwrap.BD8JFAHj`
(`--fast`) and C O2. Full native emission exited 1 with the same primary line
byte for byte. The first witness began **64 lines earlier**, at the child loop
at 1162:13. A possible last release of `SyntaxNode` reaches its generated
teardown (`syntax.ly:136:13`), then the owning OneToOne `destroy` fragment
(`relations-one-to-one.ly:31:29`) which may destroy a `FormattingFact`.
This does not establish that the saved piece itself was destroyed.

`deathpaths.v4Gkh5Zh` checked direct destruction, a two-call chain, continuing
versus returning arms, a backedge, fresh assignment and an ordinary visit.
`deathchecks.3O6yQiHZ` passed the six preceding suites (547 cases) and both
cleanup refusals. Chapter 9 passed 152 of 154. The two expected LYC334 refusals
for copying or passing counted final-hook `self` were accepted. The previous
`exprbuild` produced identical driver output (`finalbase.HfGYfQBa`). This
contract question remains open. No cumulative pass or fixed point yet.

### Remember the object, not its position

Move the first piece lookup past the variant count. In `latepiece.Imybrbre`
this still refused at 1226:39. The explanation now started at 1173:25:
advancing the syntax cursor itself can release a node. Removing one witness
is not a proof of survival. In particular, protecting a piece only after
entering a payload loop misses all the preceding empty variants.

An owning ArrayList and a running payload index passed that use
(`densepiece.E3EqFHfo`). Bill asked why we were changing the collection to
remember a position when we wanted to remember an object. Keep the existing
list. Give its root a temporary nonowning bookmark as taught in Chapter 23.
`bookmarkpiece.glbvllkx` got just as far without an extra backing allocation.
This costs two resident link slots per fact and constant work per advance.
It replaces neither the owning relationship nor its order.

The nullable path needs the root again after emitting `null`. Follow the
site link. `optionalroot.R54PWi0e` then reported **an active visit** at
1340:13. The record walk was suspending an ordinary piece iterator across
`ir_record_text`. Use the same bookmark for records, nullable records and
tagged values; they are mutually exclusive. End it in their common caller,
even on failure. Never nest two walks on the same root.

`sharedpiece.Vsp0sggv` exposed the next distinction. The link formatter
needed only width and alignment after preparing its label. Save those scalars
before `ir_complete`. `linkoptions.bZWnV7rs` reached the general formatter:
`ir_value_input` may release syntax too. Use `copy selection.options` before
that call. An ordinary aggregate binding would only borrow the field.
The C# seed (`b26dde8`, `IR/FunctionLowering.cs`, `FormatCaptured`) already
receives options by value and accumulates arguments in a list. Here operands
attach directly to the call. The extra bookmark logic handles composite
walks not present in that C# routine. No lifetime rule changed.

## The native fixed point

Use the compatible Release seed (`b26dde8`, `ownunwrap.BD8JFAHj`), not the
earlier navigation-only seed. In `piecebuild.PXsacspD`, `--fast` was used
only for seed construction. The C O2 compiler emitted its own C with no
lifetime bypass, exit zero and empty stderr. After relocation, replacing just
the old directory prefix in that first output accounted for all differences
(4,295 occurrences). **Do not normalize the fixed-point comparison.** Keep
all generations beside the very same Edition 2 `stdlib`.

From `edition-2`, let `D` be a fresh absolute directory containing that
installed library and the seed-built native executable `gen1`. In Bash:

```sh
set -euo pipefail
for i in 1 2; do
    g="$D/g$i"
    mkdir "$g"
    "$D/gen$i" --emit-c "$PWD/src/main.ly" > "$g/emit.c"
    "$D/gen$i" --emit-c-header "$PWD/src/main.ly" > "$g/lyric_native.h"
    cc -std=c11 -O2 -Dmain=lyric_entry -c "$g/emit.c" -o "$g/compiler.o"
    cc -std=c11 -O2 -Wall -Wextra -Werror -c src/native.c -o "$g/native.o"
    cc -std=c11 -O2 -I "$g" "$g/compiler.o" "$g/native.o" \
        "$D/stdlib/native/"{directories,files,write}.c -lm -o "$D/gen$((i+1))"
done
cmp "$D/g1/emit.c" "$D/g2/emit.c"
cmp "$D/g1/lyric_native.h" "$D/g2/lyric_native.h"
```

Match the adapters to the declarations. In `crossover.oI1dNFG2` the first
link command used the seed's adapter, which expected `NativeDirectoryStep`.
The native header declares `directory_next` returning `NativeEntry` instead.
Resume from the verified objects using the adjacent library's adapters.
`nativeabi.D2BoshsN` kept the generation-two build files separately but
placed the executables together. Both links passed. Its final inventory
comparison exited 90: the script used the changing output variable `g` in
its input check. Independent verification found exactly four changed path
prefixes, no changed hashes. Verify each file at its original path and keep
the input paths fixed in the exit trap.

Apple clang 21.0.0, arm64, C O2, default safe native settings. Both native
emissions matched byte for byte:

| Output | Bytes | SHA-256 |
| --- | ---: | --- |
| C | 11,452,931 | `c6184bc4917004cd178067603b7ec6fec2570eabcb3c0b84cc07fd1d8f2d76a3` |
| Header | 2,601 | `421c427de9d1c805be136cfa3e37f22f79bdcb0343a1bb5f05dc40c6c90c29b4` |

Both pairs of object files also matched. The two 2,241,448-byte executables
differed in the Mach-O UUID and signature region. The bytes between the load
commands and signature were identical. An emission fixed point is not a claim
of identical signed binaries, compiler correctness or speed parity.

Generation two passed the six published suites listed above (547 cases).
`piecechecks.rHxr2BrP` also ran a mixed enum, union and nullable example and
a graph captured before destruction. The first runner exited 1 because six
flagged builds put flags before the source (usage, exit 2). In
`piecemodes.5ZSkApjy`, put `--soa` and `--debug` after `source -o output`.
All eight client executions across the four layouts matched exact bytes.
This is focused evidence, not a cumulative run. The separate Chapter 9
finalizer question remains open.

## Time the complete emission

On an Apple M5 Pro running macOS 27.0, generation two took **6.897 seconds**
at the median to emit C for the compiler at `f5cb589`, against **8.492 seconds**
for the compatible Release C# seed (`b26dde8`, .NET 10.0.14). That is 18.8%
less elapsed time for this job. Native took less time in all six pairs.

Use the same absolute `src/main.ly` path for both commands, each with its
own deployed library. Run `gen2 --emit-c "$source"` (compiler built at O2,
lifetime checks on) and `dotnet Lyric.dll --emit-c --fast "$source"` (skips
final lifetime effects). Open separate regular files for stdout and stderr.
Time from launching each fresh process through its exit. Discard one warmup
per compiler, then alternate which runs first in six pairs. Take the median
for each compiler separately. This includes startup, JIT work and output;
it excludes hashing, C compilation and linking. Warming filesystem caches
does not keep a JIT session alive between processes.

Our first guard compared the seed output with an earlier split-header build.
It failed. Even two C-only invocations differed, so the header option alone
cannot explain the variation. In `emitbench.FZBMyG5V` we recorded each hash
and checked all fourteen outputs with `cc -fsyntax-only` after timing. All
passed; all emitters exited zero with empty stderr and inputs stayed fixed.
Native always reproduced the fixed-point C (11,452,931 bytes); the seed wrote
about 24 MB. Syntax checks do not establish equivalence. Different output
volumes, libraries and checking modes make this a comparison of the two
commands, not a measurement of any one pass or a general language speed ratio.

### Why optimize a compiler we throw away?

Time the work it does before we throw it away. In a later clean build on
Apple silicon, compiling the temporary compiler at O0 took only 1.93 seconds.
But that compiler spent 36.86 seconds emitting C and 36.62 emitting the
native header. The two commands each process the compiler sources. A small
header does not imply a cheap invocation.

Changing just the seed to O2 cost about ten extra seconds up front, but the
two passes together fell to 7.60 seconds. Total build time fell from 87.76
to 31.76 seconds in this pair of runs. The headers matched exactly. The C
matched after replacing only the temporary library directory in diagnostic
paths. These are observations, not performance thresholds.

Ask two separate questions in `tools/build_compiler.py`. Can we skip the
build? Compare the recorded inputs and products for the requested configuration,
including names and contents so a deletion counts. Can we reuse a translator?
If only compiler sources changed, a verified O2 compiler with its matching
library can still translate them. Finish emission before replacing
that pair. Serialize Make builds so a release build cannot replace it while a
debug build is reading it. Record success only after checking the inputs again.

Try an unchanged build, then a source edit in a disposable checkout. We saw
0.05 seconds and 19.6 seconds respectively. Removing the deployed release
library forced a fresh seed; a nonexistent explicit compiler failed rather
than reporting a cache hit. Both rebuilt configurations passed `CH39-ROOTS`.

### Emit the pair once

The two passes above measured the old recipe. Why did a 2,601-byte header
cost nearly as much as 13 MB of C? In `src/main.ly`, `emission_native`
already produced both buffers. Each invocation discarded one. Change the
driver, not the emitter. The earlier seed-only option now belongs to the
native driver too:

```sh
lyric --emit-c --header-out "$D/lyric_native.h" "$ROOT/src/main.ly" > "$D/compiler.c"
```

Use a fresh staging directory `D`. Accept one nonempty header path only in
`--emit-c` mode. Reuse the destination slot: executable output and C emission
are mutually exclusive. Carry it through any deferred float retry. Only after
successful emission, create the header without truncating an existing file,
write all its bytes and close it even if writing failed. Check both results
before sending C to stdout. A header error fails the command. A later stdout
failure can leave a complete header, so use neither file unless the command
succeeds. The staging directory, not two independent writes, keeps a failed
pair out of the build.

**Cross the interface change once.** Use the predecessor's two-command
recipe to build the revised driver with its matching library. Run that
translator as above to generate both distribution files. Remove machine-local
source and library prefixes only from diagnostic site labels. Replace the
matched pair in `bootstrap/` and switch `build.sh` to the single invocation
together. Do not retry with the old interface on failure. Preserve the old
recipe with its revision rather than making each build guess which generation
it is running.

The transition compiler emitted both files in 3.86 seconds. A clean build
from the refreshed seed took 28.0 seconds, including 3.80 seconds for combined
emission. This demonstrates the bootstrap path, not a new fixed-point proof.

## What we can build now

The last obstacle to compiling Lyric was remembering which piece of a value
to print next. The list already owned the pieces. A bookmark on the root
let us name the next one without changing the list. Once we got that small
relationship right, the compiler could finish checking its own source.

Keep the working native compiler and its matching library together. We can
now use that compiler to build its successor. In [Chapter 36](chapter-36.md)
we turn to a different question: how do we teach Lyric something new using
only the Lyric we have today?

## After crossover: structural equality

The tester wanted a reminder to write `name.equals("Bill")`. Why did a
programmer have to remember that? The old compiler rejected `name == "Bill"`
with LYC313. Bill asked whether two structs could compare by value too.
That question gave us a better rule than a special case for strings.

**Follow the same boundary as `copy`.** Copying a document duplicates the
bytes of its title but retains its counted author handle. Two such documents
start equal. Change one title and they differ. Give the copy a different
author object with identical fields and they still differ. Compare the handle;
don't follow it into the object graph. Borrowing either document changes how
we reach its value, not what the value means.

This is a successor exercise, not a prerequisite for the first fixed point.
Write the change in the predecessor's language. For instance, keep using
`.equals` to compare byte buffers inside the emitter until a compiler that
understands the new operator has built and tested its successor.

1. **Check the types.** For `==` and `!=`, admit the same canonical array,
   tuple, struct, enum or union type on both sides. Return `bool`. Share this
   test between semantic checking and IR validation. Don't widen ordering or
   change which parameters borrow just to include enums and unions.
2. **Check the storage.** Our first client passed type checking but failed
   with `Invalid scalar IR operation`. The validator required scalar values
   before it even asked whether the types could compare. For structural
   equality alone, accept readable values, addresses and selected places on
   either side. Evaluate operands once, left to right. Use `emission_place`
   to read the results, not their addresses. Keep the left selection live
   through the right operand: if that operand grows the array behind a
   selected element, expect LYC326. Don't hide the hazard with a deep copy.
3. **Walk the value.** Declare record comparison helpers before defining
   them so an array of the enclosing type can call back into its helper.
   Compare fields in declaration order, including those that need no cleanup.
   Compare tags before reading only the active payload. Compare array lengths
   before elements, ignoring capacity. Stop at the first difference. Use
   `memcmp` for nonempty byte buffers, never for record padding or floats.
   Even an array compared with itself may contain a NaN. Negate the final
   answer for `!=`.
4. **Keep method lookup honest.** Supply a default `equals` on the canonical
   type only when the structural type has no declaration of that name. Use
   the same comparison walk for that default. Direct calls and `Equatable`
   checks must both respect a declared method, including access and signature
   checks. The operators never dispatch to it.

Run the [equality client](../graders/ch31/structural_equality.ly) from the
repository root with the upgraded compiler and its matching library. The
client uses later struct call syntax; run it after Chapter 37. Set `LYRIC`
to the executable and `OUT` to a fresh directory.

```sh
for layout in soa aos; do
    "$LYRIC" graders/ch31/structural_equality.ly -o "$OUT/$layout" "--$layout" || exit 1
    "$OUT/$layout" || exit 1
done
```

Expect `structural equality passed` twice. Look particularly at `Key`: its
method deliberately considers different keys equal. The generic call must
agree with that method while `!=` must still notice the different fields.
Both layouts passed this client. The native O0 compiler built the optimized
successor; that build alone did not establish a new fixed point.

## After crossover: when a built-in takes a helper’s name

During Chapter 39 regression testing, `ref-array` and `counted-reference`
failed before ownership analysis. Both the new compiler and its predecessor
reported `LYC302` at the same declarations. Chapter 38 had made `replace`
visible without qualification. The old fixtures declared functions of that name.

We renamed the helpers and their calls to `reset_array` and `reset_counter`,
including the array example in the C-emission grader. The assignments and
expected results stayed unchanged. Chapter 8 passed 57/57 ownership and
30/30 C-emission cases; Chapter 9 passed 35/35 ownership IR cases.

## After crossover: preserve the command-line input

Bill typed `lyric fool.ly` instead of `lyric foo.ly`. LYC004 displayed
`""`. The driver quoted the path correctly, but `source_discover` returned
only a code before a source file existed. Copy `input` into the diagnostic
on that early return. Use the existing probe result (`-2` for missing) to
supply the reason without a second lookup. `report_input` prints the reason
or its usual read-failure wording, then the JSON-quoted name.

The [Chapter 18](chapter-18.md) CLI exercise now checks the exact relative
name without flags. The new case caught the empty quotes on Stable. The
rebuilt Candidate passed ten CLI checks and six emitted-C executions.

## After crossover: identify the import that failed

During the JSON walkthrough, `lyric main.ly` reported “Cannot read source
file.” The file was readable. Without a binding for `json`, discovery tried
`json/common` under the example's root. The loader kept that directory in
`Diagnostic.path` through rollback, but the driver discarded it. Chapter 17's
CLI grader even required the unhelpful message verbatim.

First we printed the quoted path. That fixed the immediate ambiguity but
still left the reader to find the import. Discovery queues a directory and
opens it later. Which declaration put it there? When `source_visit` attaches
a new `ModuleImport`, save the first name's byte offset on that edge. A
repeated import does not replace it. Zero means no parsed site.

Only if listing an imported directory fails, follow its first importer back
to the source. Match the offset to the first name of an import declaration.
Join its identifier spans with dots, so `absent . leaf` reads as `absent.leaf`.
Before rollback, copy the importing path, position and name into the diagnostic.
Keep the attempted directory in `path` for loader clients. This costs one
scalar per edge, not another filesystem lookup per import. Without a source
site, report the attempted path rather than inventing a location.

Compare the importing and destination trees before they disappear. If the
lookup stayed in the same tree, preserve its root as the first operand of
`--bind FROM NAME TO`. Say **if external**: a misspelled local name is
possible too. If the lookup already crossed a binding, suggest checking that
binding and the module path. Adding another binding would create a conflict.

The path-only compiler failed the location check. The rebuilt compiler passed
Chapter 17's nine CLI checks and six emitted-C executions, including a missing
second import at 2:8. `CH39-ROOTS` checked both wrong-owner and already-bound
failures. The real summary pointed first to `json.common`, then to the library's
`utf8` import; supplying both bindings produced a module count of two.

### One rule for every importer

Bill tried `main.ly --root ../..` during the JSON walkthrough. Our shorthand
for an application binding sounded like an option to set the application's
own root. The two usage messages disagreed, and improving them still left a
question: why should JSON and UTF-8 require different flags?

They don't. Remove `--root` and the empty-origin shortcut. The application is
already a source tree. Give every edge the same three operands: the importing
source directory, the name used there and the target source directory. Resolve
both directory arguments from the working directory. From `examples/summary`:

```sh
"$LYRIC" main.ly --bind . json ../../json \
    --bind ../../json utf8 ../../../lyric-utf8/utf8 -o summary
```

Here `.` names the application because we are standing in its directory.
`json.common` consumes `json` and looks for `common` inside `../../json`.
The second binding starts in that tree, not the application. Register targets
before resolving origins so the two options can also appear in reverse order.

Use one `driver_usage` for help (stdout, status zero) and generic usage errors
(stderr, status 2). A short binding deserves a specific explanation of all
three operands. In check and emission modes reserve the final input argument.
Check the useful facts rather than freezing the entire help text.

The rebuilt Candidate produced a module count of two for the summary. The
Chapter 17 CLI checks and Chapter 39 graph grader passed, including refusal of
the retired spelling in the native CLI grader. Both Chapter 39 walkthrough
names printed `42`. These checks do not constitute a new student trial.
