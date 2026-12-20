# Chapter 34 — Permanent names without counted handles

![The permanent symbol table and its indexed symbols](figures/ch33-symbols.svg)

**Sym** is a create-only identity-bearing object. It stores an independent private byte array and a cached hash. Its lifetime is permanent, but its name is immutable because the library prevents writes and returns copies—not because permanence implies immutability.

**SymTab** is the private create-only canonicalization table. Its `HashIndex` relationship has `refs` membership to symbols, not cascade ownership. The private nullable global remembers the one table; it is initialized on first use. Neither the table nor symbols have exit-time destruction.

**HashIndex** is Chapter 33's existing relationship. It resolves collisions with actual key equality and moves borrowed handles during growth. This chapter supplies permanent endpoints; it does not introduce another hashing algorithm.

## Introduction

A compiler repeatedly stores the same names in tokens, scopes, and declarations. Interning replaces repeated strings with canonical identities: equal names yield the same symbol, and unequal names remain distinct even when their hashes collide.

A table that merely promises to outlive its clients is not enough for ordinary destructible handles. A stored handle must remain safe under the language's lifetime rules. We could retain counted symbols, but then persistent copies carry counting obligations. Here we deliberately choose a different tradeoff: every interned name remains allocated until process exit. That is useful for compiler names, not a universal replacement for reclamation.

## TL;DR

- Add the general `create_only class` policy alongside ordinary and counted (`value class`) policies. Do not make Sym a compiler-only lifetime exception.
- Reject destruction, finalizers, mixed policies, inconsistent class contributions, and `owns` membership whose child is create-only.
- Permit uncounted stored handles to permanent targets. Continue checking the contents of those targets and the validity of interior borrows.
- Generate allocation but no destruction or counting helpers for permanent classes. There is no global teardown sweep.
- Implement `Sym`, private `SymTab`, and `sym(text)` in the ordinary standard library using `HashIndex ... refs`.
- Give backticks the same canonicalizer and effects as `sym(bytes)`. Keep the Symbol syntax node, with one decoded string argument, and reuse checked calls, lifetime analysis, and IR calls.

## 1. Establish the lifetime policy before building the interner

The policy belongs to the class declaration. Chapter 3 already recognizes `create_only` as an alternative to `value`, not a second combinable modifier. Read the single header modifier when declaring the class. Keep `permanent_class` beside `counted_class` on `SemanticSymbol`, including concrete generic instances. A class is ordinary only when both flags are false; never infer ordinary lifetime from the absence of counting alone.

Check all contributions to a class for agreement. Preserve the existing duplicate/contribution diagnostic contract (`LYC302`); policy misuse such as destroying a permanent object or declaring its finalizer is `LYC304`. A finalizer that silently never runs is not acceptable.

Update every place that previously inferred “destructible” from “not counted.” In particular:

1. Direct destruction rejects permanent classes.
2. Relationship admission rejects a permanent child under `owns`, including the internal relationship-instance constructor guard. `owns` still means cascade destruction.
3. `refs` may link permanent children without retaining or releasing them. Complete reciprocal membership updates remain required.
4. Recursive persistent-storage validation permits handles whose **target** is permanent, including handles in arrays and aggregates. It does not excuse ordinary destructible targets hidden inside permanent objects. Enum payload admission must make the same distinction: `Result<Sym>` and nullable permanent-handle payloads are safe without counting. Keep ordinary destructible payloads rejected; do not broaden unrelated payload-shape restrictions.
5. Lowering does not construct teardown IR for permanent classes, and emission does not produce their destroy, destroy-body, retain, or release helpers.

An ordinary holder may store permanent handles safely. A permanent parent may also own ordinary children through maintained relationships: explicitly destroying such a child still detaches it. The permanent parent simply has no automatic exit-time drain. Counted fields inside a permanent object continue to count; replacing one can release its previous value.

Keep the existing allocation representation initially. Removing unused free-list or liveness machinery is a separate optimization, not part of establishing this policy. Allocation-size overflow and nonzero allocation failure remain fatal checked stops even under unsafe arithmetic, as corrected in Chapter 28. There is no recoverable allocation rollback promise here.

### Permanence is not stable interior storage

A permanent object cannot be destroyed, but its array fields can resize. SoA field backing can also grow. Existing borrow invalidation rules still apply through the last possible use. Do not turn a permanent handle into permission to retain an interior address across relocation.

This increment is single-threaded. Permanence is neither synchronization nor payload immutability. Nor is it suitable for destructor-based external-resource cleanup. Constructors currently must be infallible; this chapter does not invent partial-construction rollback for permanent objects.

## 2. Make canonical creation an ordinary library operation

Add `stdlib/sym.ly` in package `std`. Declare public create-only `Sym` with private `name:[u8]` and `hash:u64`. Its constructor is not public. It takes the table and text, copies the text, computes the cached hash, then establishes its own `refs` membership through the table's index.

Initialize the payload before publishing the relationship. Evaluate `try_insert` into a local before asserting its success: the older bootstrap can erase argument effects in unsafe builds. Chapter 28 native unsafe builds still evaluate the argument once. The insertion must not disappear with the assertion.

Expose these public operations:

- `get_name()` returns an independent copy of the spelling.
- `get_hash()` returns the cached byte hash.
- `key_equals(text)` compares the stored bytes with the lookup key in place.
- `equals(other:Sym)` compares canonical object identity, supplying the existing `Hashable` contract together with `get_hash`.

Private construction matters as much as private bytes. If callers could create arbitrary `Sym` instances, equal spellings would no longer imply equal identities.

The private create-only `SymTab` has the existing `HashIndex<SymTab:names, Sym:table, [u8]> refs` relationship. Its `intern` operation first looks up the bytes. Return the existing handle when found; otherwise construct a new `Sym(self, text)`. Lookup and insertion use full byte equality, not hash equality alone.

Use a private nullable global for the table. `sym(text)` checks it, constructs the table on first use, then delegates to `intern`. Existing inert global initialization suffices; there is no startup interner hook, shutdown hook, second hash table, or manual reference-count API.

Names are arbitrary bytes, not necessarily UTF-8. Empty spelling is a real symbol, distinct from null. Embedded zero bytes participate in equality. Unicode normalization is not performed. Mutating the caller's input or a `get_name()` result cannot change the stored key. By design, unused names and the table's current storage remain allocated until process exit; the operating system reclaims them.

## 3. Let backticks participate in the whole call pipeline

The lexer already recognizes raw backtick tokens and stores their decoded bytes. Chapter 3 constructs `SyntaxKind.Symbol` with its String argument child, but that alone does not provide semantic support.

Use the existing Symbol node’s String child as the byte-array argument. Backticks are raw: a backslash followed by `n` remains those two bytes. Do not run ordinary quoted-string escape decoding over the spelling again.

In expression checking, resolve the actual public `std.sym` function and validate its argument through the normal argument checker. Use the selected function’s result type; the library supplies the Sym contract, rather than a separate hard-coded literal signature. Record the selected function in the existing semantic fact. Do not create a separate interner registry or a synthetic executable function.

An ordinary Call has a callee at child zero and arguments starting at one. Symbol has arguments starting at zero. Make that difference explicit in shared argument checking and lifetime analysis. In the latter, apply the offset consistently when evaluating arguments, mapping them to parameters, propagating effects, and recording uses; Symbol has no receiver.

The effect-summary pass must also recognize this implicit call. Interning can attach a symbol to a managed relationship, so backticks must not conceal mutation inside a relationship `prepare` block. Test the ordinary `sym("name")` call and its literal counterpart against the same rejection contract.

Lower Symbol through the existing IR call scheduler. Its callee is already selected, so the ordinary syntactic name/member-callee guard does not apply. Argument borrowing, call construction, temporary-owner cleanup, and result handling still do. Emit a real call to the library function, not a constant handle or a second runtime implementation.

The lesson is broader than symbols: adding an implicit call only in emission bypasses earlier passes that reason about effects and lifetime. Sharing the complete call path is the requirement, not merely obtaining the right printed value.

## 4. Verify policy, canonicalization, and ordinary-call regressions

The public graders are described in `graders/ch33/README.md`. Their stable case identifiers are retained checks, not chapter-only checks.

Policy tests exercise stored permanent handles, generic classes, counted-field replacement, `refs` detachment, ordinary owned children, and continued SoA borrow rejection. Emission tests compare permanent classes with a counted control across default, debug, SoA, and SoA-debug representations. The control prevents an incorrect helper detector from passing merely because it finds nothing.

Symbol tests exercise runtime/literal identity, independent names, empty and zero-containing strings, raw backslashes, non-normalized Unicode spellings, Dict keys, table growth, constructor/field privacy, and managed-link effects. Layout tests reuse those fixtures in all four representations; each execution runs native O0 and O2.

These checks do not prove universal memory safety, concurrency, OS reclamation, or a performance advantage. A prior full-suite pass on Chapter 33 is not a cumulative pass on this changed compiler. The development notes retain the focused receipts and setup failures. The original code and text reviews completed, and their justified corrections were incorporated. Human walkthrough acceptance remained deferred; no student reconstruction was performed. These are Edition 1 receipts, not verification of the Lyric implementation.

### Native construction lessons

A destructor is not a class inventory. Omitting permanent teardown first exposed a validator that required every class to have a destruction function. Fixing validation then exposed missing C declarations and allocators. In `ir_live_nominal`, check the permanent declaration's analysis and reciprocal type link and require **absence** of teardown. In `emission_classes`, follow each source's body owners to concrete class symbols, including specializations, once per class rather than once per header. Use this walk for field layouts, declarations and storage. Give permanent classes and unused fields labels too; clear those labels when retiring the numbering. Do not skip methods on later contributions.

The retained graders exposed two ways to mistake a convenient witness for an identity. Chapter 10 inferred class IDs only from destruction functions, missing `Sym` and `SymTab`. Keep checking destruction owners, but also collect non-null `ownerClass` IDs from source methods (struct methods report null). Compare type records against these independent witnesses. All 24 malformed controls still failed. Chapter 13 looked for a globally unique `remove`. The library now supplies another one. Find the unique injected `same_child` helper, then select `append` and `remove` by its owner and their names before checking their borrowing behavior.

For a literal, bind the Symbol node to the exported root-library function, not to a caller-relative namesake. Its first child is argument zero. The native effect checker sees the resulting ordinary IR call. Both `prepare` fixtures refused at the interning expression (LYC308, line 4, column 34, byte 128). Permanent identity does not make insertion pure.

Compiling the compiler revealed two independent integration errors. `semantic_fresh_aggregate` must recognize postfix `?`: extracting a successful struct produces a value. Asking for the address of the propagation expression instead reached “Expected named reference”. And a direct load of the visited child already has a lifetime guarantee throughout later arguments and the call. In both call lowering and validation, match its declaration to the enclosing relationship consumer through `ir_visiting`. An extra temporary owner's release looked like possible destruction. Do not extend this exemption to field loads, saved owners or returns. The three getter controls passed after correction; the next whole-program check still reported LYC330 in generic specialization. This is not self-hosting evidence.

### Edition 2 bootstrap note — relationship visits after Chapter 23

The C# bootstrap rejected even an unused parent generator with LYC306.
A library-only change therefore could not support `graph.nodes()`. A separate
Release build added Chapter 31's participant-aware expansion and borrowed
visits, with `each` in all five many-child families. Checking every suspended
expansion for recursion falsely rejected nested syntax-child walks. Follow the
lexical producer chain for recursion, but retain enclosing visits for lifetime
checks. A two-child nested traversal produced the pairs 22, 21, 12, 11 at both
C optimization levels. The parent generator suite retained 45 executions and
20 refusals. Earlier full-check probes rejected direct, helper and cascade
destruction and verified that returning a counted child directly from the visit
kept it alive after its parent was destroyed. Compiler source builds use
`--fast` and do not establish those lifetime results.

The full checker was conservative in a separate ArrayList probe. With a local
`saved: Node?` initialized to `null` before the loop, `saved = child` followed
by `return saved` gave LYC330 at assignment. Recognizing an empty initial
holder in a disposable build moved the refusal to return: securing a result
reference does not disarm the local's cleanup. That experiment was not adopted.
Do not exempt arbitrary local releases from the class-wide destruction check.

### Edition 2 bootstrap library note — Chapter 18

The compiler reads a file, closes it and checks `closed.is_ok()`. Removing
ordinary caller-side reference markers exposed LYC325: `stdlib/errors.ly`
still required an explicit read-only reference for that query. Declare
`const self: Status` on `is_ok`, `code` and `message` instead. This accepts
immutable bindings without granting writes. `message()` still returns an
independent copy. This was a library migration, not a checker change; keep
the matching library with the fast bootstrap. The compiler built against
that pair and passed the 82 source-reader checks. That build skipped host
lifetime analysis and does not establish a native compiler self-check.

### Crossover bootstrap note — reading relationship links

The original `9bcdfcf` bootstrap and native compiler refused `group.items.first`
across packages (LYC301) while accepting `get_first()`. Before migrating the
compiler itself, allow resolved scalar participant links in both the C# field
checker and its type preview (`compiler/Semantics/Check.cs`, `IsManagedHandle`),
matching Chapter 31's native `semantic_field`. Do not change writable-slot
checks or expose the backing buffer. Build a separate Release bootstrap with
its matching library, retaining the previous bundle. It accepted direct and
getter controls, refused both endpoint assignments and the `var` alias with
LYC308, and kept the buffer inaccessible (LYC301). With byte interpolation
for the older print API, ordinary child mutation printed `8` and the saved
counted child printed `1X` across removal. These are client tests, not a
native fixed point. Use `--fast` when building the compiler itself.

## Exercises

Start from Chapter 33 plus the accepted allocation-guard correction. Implement the policy, library, and literal integration described above. Preserve the earlier allocation, ownership, relationship, capability, and ordinary-call contracts. Read the public fixtures and harness; do not alter expected behavior to obtain a pass.

Run from `edition-2` with each native compiler build (O0 and O2), its adjacent library including `sym.ly`, Python 3, a C11 compiler and Node with the existing offline PEG dependency. The two launcher arguments let the original harness run a native executable without a DLL. The grammar comes from the parent tree, the lexer from the candidate.

```sh
set -eu
: "${COMPILER:?Set COMPILER to the absolute path of the native lyric executable}"
export LYRIC_CANDIDATE_ROOT="$(cd .. && pwd)"
export NODE_PATH="$LYRIC_CANDIDATE_ROOT/tools/peg/node_modules"
LYRIC_LEXER_COMMAND=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$COMPILER")
export LYRIC_LEXER_COMMAND
python3 graders/ch33/create_only.py /usr/bin/env "$COMPILER"
python3 graders/ch33/interning.py /usr/bin/env "$COMPILER"
python3 graders/ch33/create_only_emission.py /usr/bin/env "$COMPILER"
python3 graders/ch33/symbol_layouts.py /usr/bin/env "$COMPILER"
node tools/peg/test.mjs graders/ch33/syntax.json
```

All commands and cases must pass. `symbol_layouts.py` includes the default suite. Do not install missing prerequisites silently.

These are the new required checks, not a substitute for the applicable retained suite through Chapter 33. Cumulative execution for the changed compiler is not certified by this draft. No student or broad campaign is implied by publishing the commands.

## Take it for a Spin

This local walkthrough writes only a temporary source and executable, then removes them. It uses no credentials or network services. Interned names remain allocated for the short executable's lifetime. It does not install the compiler or alter an existing installation.

From `edition-2`, with the same `COMPILER`:

```sh
set -eu
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/main.ly" <<'LYRIC'
func main() {
    var input="compiler"
    let runtime=sym(input)
    let literal=`compiler`
    input[0]=88u8
    var spelling=runtime.get_name()
    spelling[0]=89u8
    let same=runtime==literal
    let name=literal.get_name()
    let empty=sym("")
    let absent:Sym?=null
    let present=empty!=absent
    println(f"same identity: {same}")
    println(f"stored name: {name}")
    println(f"empty is present: {present}")
}
LYRIC
"$COMPILER" "$WORK/main.ly" -o "$WORK/demo"
"$WORK/demo"
```

Expected output:

```text
same identity: true
stored name: compiler
empty is present: true
```

The two mutations affect only independent arrays. Try replacing the program with a direct call to `Sym()` or a write to `literal.name`; both must be rejected for privacy rather than creating or changing a canonical symbol. Human use and acceptance of this walkthrough are still pending.

### Crossover bootstrap: standalone blocks

The preservation seed parsed braces but rejected a standalone block with
LYC306. Checking the block in a child scope and cleaning only its own holders
lets protection end before intentional destruction. The separate Release
seed `bseed.WyVG56pN` ran the `AX` example without replacing the older pins.
See [Chapter 35](chapter-35.md#standalone-blocks-end-protection-before-destruction)
for construction and native verification.

### Counted values inside relationships

The separate Release seed `ownunwrap.BD8JFAHj` replaces the earlier
participant-local borrowing rule. Use normal counted reads and local cleanup,
including producer locals and consumer bindings. Keep structural destinations
nonowning. The first build rejected `previous!.parent` in LinkedList preparation:
the computed receiver cleanup could not finalize the immutable argument while
its caller held it. Correct that effect without skipping the actual decrement.
The counted visit emitted C; direct ordinary child destruction still failed
with LYC330. See Chapter 35 for the last-membership experiment.

### Byte literals in the website digest reader

The compiler at `e291055` recognized `'0'` but reported `LYC306` even for
`println('0')`. The lexer and parser had done their jobs. Restore the fixed
`u8` hint and decoded integer fact from Chapter 4 and admit byte literals
in Chapter 24's static-data walk. The rebuilt compiler ran the original
digest comparisons. A named zero digit printed 48, an escaped newline printed
10 and `'0' == 48u8` printed true. Keep numeric bounds in clients that still
need to build with the earlier compiler.

### Building after the crossover

The old build used Edition 1 twice: to translate the compiler and to supply
library files. Replacing the translator alone would still leave a dependency
on the old installation. Edition 2 now carries `stdlib/errors.ly` and links
its own file, directory and write adapters. The incoming compiler uses its
own adjacent library; the new compiler gets the checkout’s deployed library.

We tested [both bootstrap paths](../README.md#try-lyric) in an export without
Edition 1. A native compiler built the first compiler. Its generated C and
header built the second. We asked the second to translate the same source
again and compared C and headers separately. Both matched byte for byte.
The second compiler also built the graph example, whose output matched the
README. Comparing the copied seed alone would never test the second compiler.
