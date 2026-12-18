# Chapter 32 — Static capabilities

![A canonical type owns its builtin member scope](figures/ch31-capabilities.svg)

**`SemanticType`** is the canonical identity of a type in the permanent canonical type store. Primitive capability operations belong to a member scope attached to that identity. This does not create a runtime interface object or a second type registry.

**`SemanticScope`** owns the symbols declared in it. A primitive member scope has a `type_owner` back-reference and belongs to that type alone. The analysis owns the uses of those permanent methods, not their declarations. Analysis ownership and scope-to-symbol ownership were introduced in Chapter 4; the figure shows only the new type-to-scope relationship. See [the relationship record](figures/ch31-relationships.md) for its lifecycle.

**`SemanticSymbol`** remains the authoritative callable signature: parameters, result type, reference modes, and selected builtin operation. Existing function symbols represent primitive methods too. A builtin does not need invented source syntax or an executable wrapper function.

## Introduction

A generic function should be able to say what it needs without prescribing how its caller's type is implemented. A function that compares two keys needs equality. It does not necessarily need a relationship implementation, additional storage, or runtime dispatch.

Chapter 30 supplied canonical generic specialization. Chapter 31 used interfaces to contribute relationship members and maintain ownership. This chapter adds a different use of interface declarations: inspect the methods a concrete type already has and reject a specialization when those methods do not satisfy its requirements.

## TL;DR

- Function constraints are checked at specialization, after concrete type bindings and the function signature exist.
- `T: Contract` on a function type parameter and `where T: Contract` impose the same structural obligation. Multiple obligations accumulate.
- Satisfaction uses existing accessible methods. It does not inject members, attach relationship roles, or introduce runtime dispatch.
- Match canonical parameter and result types, reference modes, and receiver identity. Similar spelling or arity alone is not sufficient.
- Primitive operations are ordinary selected builtin symbols in canonical type-owned scopes. Checking, lifetime analysis, lowering, and emission must agree about their receivers.
- Ship the standard contracts as ordinary declarations in `stdlib/core.ly`, not magic compiler-recognized names.

## 1. Describe a requirement, not an implementation

Start with a small contract:

```lyric
interface HasCode<T> {
    class T {
        func code(self) -> u64;
    }
}

func read_code<T>(value:T) -> u64 where T: HasCode {
    return value.code()
}
```

The participant name `T` in the interface is bound to the concrete type being checked. The requirement has no body. A concrete type satisfies it when it already exposes an accessible method with the required signature. No `relation` binding is needed solely to certify that fact.

A qualified direct declaration is another supported spelling:

```lyric
interface HasCode<T> {
    func T.code(self) -> u64;
}
```

Admit participant blocks first. Their member scopes tell us whether a block already exists. Then admit direct requirements into those same scopes, creating one if necessary. In source order an earlier `T.code` could make the first `class T` look like a second block.

Both spellings feed the same matching operation. Reject duplicate requirement names, including duplicates spread across these two forms. Reject a direct declaration naming a participant other than the declared one.

This is intentionally a bounded structural slice: one participant per contract, bodyless ordinary method requirements, and ordinary concrete implementations. Do not silently accept storage contributions, independently generic required methods, generators, or relationship-role binding as structural requirements. Those need their own semantics, not an approximate match.

Check every reader of the widened syntax. The first native version passed all three drivers but crashed on `relation HasCode<Key>` with the direct spelling. The contributor assumed every member named a participant block and unwrapped a missing role. In `semantic_bind_interface`, reject direct functions and `extends` among the immediate children before constructing the application. Diagnose the client’s binding using the client’s file. Do not reject functions *inside* a participant block: those can be real contributions.

## 2. Check constraints through the specialization

Keep the generic template authoritative. Concrete syntax clones may omit parameter annotations, so read annotation requirements through the specialization's template relationship rather than copying them into another registry.

First establish the concrete function signature. Then validate annotations and `where` requirements under the active signature-check guard. This ordering makes concrete types available without recursively restarting the same signature check.

The two forms can be combined:

```lyric
func inspect<T: HasCode>(value:T) -> u64 where T: AnotherContract {
    return value.code()
}
```

Every obligation must hold. Repeated `where` requirements use commas, such as `where T: HasCode, T: AnotherContract`; do not invent a `+` conjunction syntax. An unknown contract is a diagnostic, not an empty set of requirements.

Resolve unqualified contract names with visible lexical lookup. Resolve qualified names through the existing qualified-declaration path. Both must preserve package accessibility. A qualified-only resolver is insufficient: it can reject valid bare names while making negative tests appear to pass for the wrong reason.

Function type-parameter annotations are supported here. Nominal class and enum annotations remain outside this increment; reject them rather than dropping their constraints during cloning.

## 3. Resolve requirements without injecting members

For each contract, create a temporary scope under the contract's declaration scope. Bind its participant name to the concrete canonical type there. This gives requirement types their declaration-site meaning and access rules.

Do not use a relationship `MultiClassInstantiation` for this work. That object owns contributed members and endpoints; structural satisfaction must not acquire those effects. Likewise, do not create a synthetic executable function merely to reuse signature checking: doing so can attach state and schedule a body.

Resolve each required parameter and result in the temporary substitution scope. Look up the actual method in the concrete declaration's member scope, or in the canonical primitive type's own member scope. Require a function accessible from the **constrained function’s** source. Keep that access context unchanged down the inheritance chain. A contract library need not import a future caller’s `CallerKey`, and the library’s access to its own package-private methods must not grant that access to a client. Check ordinary source signatures on demand; compiler-built symbols already have their complete signatures.

Compare:

- Parameter count and canonical parameter type identity.
- Reference versus value mode, and write permission for references.
- The canonical result type, including unit when no result is declared.
- Whether parameter zero is a `self` receiver rather than an ordinary static parameter.
- Whether that receiver is plain `self` or explicitly annotated. Check this declaration fact separately from canonical type/reference modes; builtin instance receivers use implicit acquisition.

The two receiver checks matter even when types and reference modes match. A static function whose first parameter happens to have the owner's type is not an instance method. Plain borrowing struct `self` and an explicitly annotated receiver also have distinct call contracts; preserve that distinction instead of inferring everything from canonical types.

Array, tuple, and value-struct parameters follow ordinary aggregate borrowing rules. Scalar values do not become writable borrows simply because their function is spelled as a method. Classes retain their handle semantics.

Destroy the temporary scope on both successful and rejected checks. The original C# implementation used `finally`; the Lyric implementation must preserve the cleanup responsibility, not that language-specific mechanism. Its lexical parent must not accidentally make it owned by the caller's live specialization: destroying a specialization-owned scope can retire more than this temporary check.

## 4. Check inherited obligations in place

A contract may extend another single-participant contract. Resolve the base argument in the current substitution scope, resolve the base contract with ordinary visibility rules, and recursively check it before the derived requirements.

Mark the contract symbol `checking_bases` while checking obligations. Save the result, clear the flag and destroy the substitution scope before returning that result. An early `?` at this boundary would skip cleanup. A diamond can reach the same base again after the first branch returns; a cycle returns to a still-active ancestor. Do not flatten inherited members into copied declarations or cache an independent satisfaction graph. Empty derived contracts still inherit their base obligations.

This implementation diagnoses an inheritance cycle when the contract is used for satisfaction. It is not a whole-program audit of unused interface inheritance graphs. Malformed base applications and unsupported arities must still be rejected, not ignored.

After the bases pass, check this contract's requirements in written order.
Registration groups participant blocks before direct methods to catch duplicate
contributions. That order does not decide which missing method to report. Walk
the contract syntax again. Check a qualified function where it appears; at a
participant class check its members in order before continuing. Include fields:
they cannot satisfy a method requirement. Follow each declaration's symbol link
and use the concrete type's index for lookup, never for diagnostic ordering.

## 5. Give canonical primitives ordinary member symbols

Think of the scope on `i32` as the place to find `add`, not the place to find the components of a tuple. Each analysis declares its own name for `i32`. The type behind that name and its operations survive the analysis.

The first version attached each primitive scope to both type and analysis. The pointer probe keeps two analyses alive on one canonical store. The second reused the first analysis’s scalar methods, then tried to install another byte-array scope in an occupied slot. Guarding just that insertion would still let retiring the first analysis destroy the second’s methods.

Instead, guard registration in `semantic_primitive_members` for scalars and bytes alike. This also handles `usize` naming `u64`. Pass the type as the fourth `SemanticScope` argument and no analysis. The type owns the namespace, the namespace owns the methods, and each method owns its parameter scope, also constructed without an analysis. No signature needs a source file. In IR, allow a primitive symbol reference or call only from the same canonical store. Executable bodies still require the exact analysis.

A use is different. Syntax may survive for rechecking, so neither the syntax nor a permanent symbol guarantees timely retirement of `IdentifierBinding`. Pass the requesting analysis to the constructor. When the symbol’s scope has a type owner, prepend the binding to `analysis.primitive_uses` as a third owning parent. Generated teardown drains that list and detaches each binding from syntax and symbol. Keep the symbol’s uses doubly linked: otherwise removing each older use might scan all the newer analysis’s uses. This costs a previous link plus the two analysis-list links on every binding, even when the latter are unused.

The source-level probes are constructor clients too. Pass `null` for the new type owner in `expansion_probe.ly`, `package_probe.ly` and `formatter_probe.ly`. These scopes are not primitive namespaces. The first cumulative run stopped while building the formatter probe, before it could check any observations. Keep those observations unchanged.

This is source-reviewed lifecycle behavior. The focused execution suite does not measure compiler allocation leaks or independently prove every destruction order.

Treat static operations separately from instance receivers. `T.zero()` and `i32.one()` select a member through a type namespace and insert no receiver. `value.add(other)` inserts the selected signature's `self`. Calling an instance operation through a type must remain an error. Bind `T` to the source type parameter, but look up the operation on its concrete type. Even a zero-argument operation needs an empty function scope. Creating the scope only when adding `self` made all four identity examples fail IR validation. Fix registration, not the validator: an empty signature and an absent signature are different facts.

Carry the same selected symbol through checking, lifetime analysis, lowering, and emission. In particular, lifetime argument indexing must account for the implicit receiver. Adding semantic lookup without updating that indexing caused a real out-of-range failure during development.

For arrays, admit a canonical member only when that scope actually contains the selected name. Otherwise continue through the existing array-operation checker. An overbroad member-scope branch intercepted `resize` even though it was not a newly registered capability operation.

## 6. Implement the primitive operations

The shipped declarations are ordinary public interfaces in `std`:

- `Equatable<T>` requires `equals(self, other:T) -> bool`.
- `Comparable<T>` extends equality and requires `less(self, other:T) -> bool`.
- `Hashable<T>` extends equality and requires `get_hash(self) -> u64`.
- `Numeric<T>` requires receiverless `T.zero()` and `T.one()`, plus `add(self, other:T)` and `mul(self, other:T)`, each returning `T`.

Integers provide all four contracts. Boolean provides equality, ordering, and hashing, with `false` before `true`, but not numeric operations. Floating types provide equality and numeric operations, not implicit ordering or hashing. IEEE equality remains intact: signed zeros compare equal, and NaN does not equal itself.

Use existing arithmetic emission for numeric methods. Integer `add` and `mul` must retain ordinary safe overflow checks and unsafe policy; do not bypass those rules with unchecked C expressions. The implementation shares the arithmetic-selection tail with operator emission. Its operands are already evaluated and captured. Integer ordering uses `<`, not subtraction that can overflow. Zero and one emit constants of the selected concrete type.

Strings are byte arrays. Their methods borrow descriptors; they do not copy or own either buffer. Equality first compares lengths and then compares exactly those bytes. Skip `memcmp` for empty buffers. Ordering compares the common prefix as unsigned bytes, then uses length when the prefixes are equal. Embedded zero bytes are data, not terminators; no UTF-8 decoding, normalization, or locale participates.

Byte hashing walks the exact bytes with an allocation-free FNV-1a implementation. Integer hashing converts to an unsigned representation; Boolean hashes to zero or one. These are implementation choices, not promises of particular numeric hashes, strong distribution, cryptographic security, or collision resistance. Equal values must hash equally; unequal values may collide. Hash-table consumers must still resolve collisions with equality.

The compiler verifies signatures, not algebraic laws in arbitrary user methods. A method named `equals` can still be incorrectly implemented. In particular, a mutable key's stability policy belongs to its future collection contract, not to this structural checker.

## Exercises and retained checks

Implement this slice on the Chapter 31 endpoint. Preserve earlier documented behavior, including ordinary array operations and the explicit-versus-implicit struct receiver distinction. The reference also includes the approved plain-struct-`self` borrowing correction taught in Chapters 10 and 20; it is not a special exception for capability calls.

From `edition-2`, set `COMPILER` to the absolute path of the built native executable with its adjacent, updated standard library. The shared drivers take two command words; `/usr/bin/env` launches the executable without adding compiler flags.

```sh
python3 graders/ch31/static_capabilities.py /usr/bin/env "$COMPILER"
python3 graders/ch31/visibility.py /usr/bin/env "$COMPILER"
python3 graders/ch31/arithmetic.py /usr/bin/env "$COMPILER"
```

All named cases in these three public graders are retained; there are no Chapter-31-only cases. Their stable names identify the requirements. Read the fixtures and imported runners: successful cases require the specified stdout and successful exit; refusals require their intended diagnostic, not an arbitrary exception or nonzero exit. The arithmetic runner checks exact safe-overflow diagnostics and stack locations at native O0 and O2. It deliberately does not execute undefined unsafe overflow.

The verified focused baseline is 45 execution cases and 34 compile refusals in `static_capabilities.py`, six executions and four refusals in `visibility.py`, and three cases in `arithmetic.py`. Execution cases run at native O0 and O2. This baseline is not a claim that the full earlier retained suite ran against this increment. Full cumulative acceptance, independent review, and student reconstruction must be recorded separately; none is established merely by these counts.

## Take it for a Spin

Use the same `COMPILER` as above. This example is local and requires no credentials or network access. It specializes the same ordinary `std.Numeric` contract for integers and floats:

```sh
work=$(mktemp -d "${TMPDIR:-/tmp}/lyric-ch32.XXXXXX")
cat > "$work/main.ly" <<'LYRIC'
func next<T: std.Numeric>(value:T) -> T {
    let one = T.one()
    return value.add(one)
}
func main() {
    let integer = next(6)
    let floating = next(6.0)
    println(f"{integer} {floating.equals(7.0)}")
}
LYRIC
"$COMPILER" "$work/main.ly" -o "$work/demo"
"$work/demo"
sed 's/next(6)/next(true)/' "$work/main.ly" > "$work/bool.ly"
if "$COMPILER" --check "$work/bool.ly" > "$work/out" 2> "$work/err"; then
    exit 1
else
    test "$?" = 1
fi
test ! -s "$work/out"
grep -q 'error LYC303:' "$work/err"
```

Expected output:

```text
7 true
```

The second file tries `next(true)` without changing the first. Inspect `"$work/err"`: Boolean is not numeric. A contract is a requirement checked before execution, not a branch that tries an operation at runtime.

Remove only the disposable directory you created:

```sh
rm -r "$work"
```
