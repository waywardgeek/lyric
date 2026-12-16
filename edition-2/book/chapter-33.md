# Chapter 33 — Hashing Relationships and a Real Dictionary

![Canonical relationship arguments and their dependencies](figures/ch32-arguments.svg)

`MultiClassArgument` binds one declaration-position argument to its canonical
`SemanticType`. The relationship instance owns the binding; the type retains a
reverse dependency so a surviving type can identify exactly its live uses.
Arguments include both class participants and ordinary types such as the key.
`ParticipantBinding` remains the existing, separate endpoint model: a key type is
not an extra parent or child and must not receive relationship-private privileges.

![Dictionary entry ownership and enumeration](figures/ch32-dict.svg)

`Dict<K,V>` is an ordinary identity class. Its HashIndex membership owns actual
`DictEntry<K,V>` objects. Its second, weak ArrayList membership enumerates those
same objects for `keys()`; it does not own another copy or promise insertion order.
An entry holds a private key and public writable value. Its constructor takes the
dictionary, initializes its fields, then establishes both relationships. Entry
destruction detaches both ends of both memberships using ordinary relationship
cleanup. The diagrams use the notation introduced earlier; the dependency edge
is not ownership. The [coverage inventory](figures/ch32-relationships.md) records
the source locations and avoids repeating earlier model relationships.

## Introduction

A hash is a filter, not an identity. Two different keys may have the same hash,
and a useful table must still distinguish them. We first build a reusable index
of actual children, then make a dictionary its consumer. Symbols need not come
first: integers, bytes and user-defined value keys already exercise the design.

The implementation is deliberately bounded. It uses scalar eight-slot control
byte groups, not SIMD. It makes no benchmark or adversarial-resistance claim.
Ordered hashing is deferred until executable relationship composition can supply
one coherent API; structural inheritance alone does not combine contributed
storage and operations. Duplicating the hash algorithm is not our workaround.

## TL;DR

- Separate all type arguments from the subset that are relationship participants.
- Infer a generic implementation's complete arguments from either concrete endpoint;
  reject underdetermined endpoint patterns rather than search for combinations.
- Let public operations on explicitly bound types be usable by generic libraries
  without a reverse import of the application. Private operations stay private.
- Store nullable borrowed child links in slots and ordinary bytes in controls.
  Membership owns children; rehashing does not detach or reattach them.
- Finish a candidate group before treating an empty control byte as absence.
  Tombstones never stop lookup. Fingerprints never replace key equality.
- Validate duplicates before a marked add operation. Clear endpoints before
  membership release. Do not put insertion effects inside `assert`.
- Copy Dict keys and values into entries; update values without replacing entries.
  Key accessors copy out, and `get` returns the actual entry.

## 1. Give relationship arguments their own meaning

`HashIndex<parent P, child C, K>` has three type arguments but only two endpoints.
The parser already accepts this distinction; rejecting K as a third participant
was a semantic implementation gap, not a need for new syntax.

Resolve ordinary arguments using the normal value-type vocabulary, including
named structs. A directly named struct key must be accepted just as the same
struct substituted for a generic `K` is accepted. Apply the concrete-class
restriction only to participant positions: admitting a struct key does not make
that struct a parent or child. Structural method, layout, copying and borrow rules
still apply; do not use a blanket struct prohibition as a substitute for them.

Keep an ordered binding for every argument, including the endpoints. Canonical
argument identities participate in instance matching and lifetime dependencies.
In Edition 2 canonical types are permanent. Applications are not. Append a
`MultiClassArgument` to its application's owning `arguments` list and link it
into its type's nonowning `dependencies`. A private splice maintains both
neighbors and clears the child's links. Public `try_remove` must first refuse a
wrong parent or a child still attached to its instance, without changing either
end. A detached construction can roll back; generated child teardown calls the
private splice directly. A general-purpose list would expose unconditional
removal. Doubly linked dependencies avoid scanning newer analyses' uses when
retiring an older one.

Keep endpoint order separate from argument order. For `K, parent P, child C`,
argument zero is K but endpoint zero is P. Link each participant argument to
its `ParticipantBinding`; ordinary arguments have no such link. Compare every
canonical argument in key order and read the label through that optional link.
Comparing endpoints alone would disagree with the hash. Inspect all parameter
markers rather than assuming the first parameter determines the policy.
Ordinary arguments cannot have endpoint labels or class
contributions and do not receive participant views. Preserve existing all-class
interfaces when no explicit roles distinguish ordinary arguments.

## 2. Discover generic implementations at concrete endpoints

A declaration such as this must work for more than one manually listed key type:

```lyric
relation<K: Hashable, V>
    std.relations.HashIndex<Dict<K,V>:index, DictEntry<K,V>:owner, K> owns
```

Validate the template first. Each endpoint pattern must expose every variable;
`Parent<K>` paired with `Child<V>` cannot determine the complete binding from
either endpoint and is rejected in this increment. Match nominal patterns by
canonical template identity and recursively match arguments. Repeated occurrences
must infer the same type. A nonmatching endpoint is not a compiler error.

In `semantic_relation`, register each endpoint pattern on the class template it
names. Resolve fixed leaves now: `Pair<T,bool>` must not match `Pair<i32,i32>`.
Binders stay open. During `semantic_match_shape` a repeated variable must agree
with its first occurrence. A mismatch skips this pattern, not the whole class.

Use the growing list of specializations as the queue. While collecting declarations,
finish ordinary members but defer relationships. Once ready, start at the oldest
specialization; later drains start at the newly discovered one. While draining,
requesting the partner expands its ordinary members immediately, but leaves its
relationship work for the same walk. Read the successor **after** binding.
Unlike the C# walk at `9bcdfcf`, this visits only patterns on the concrete
class's template, not every relation in the program. It still allocates a scope
per candidate. This is a cost argument, not a timing result.

Parent that scope lexically under the declaring package, but attach it to the
requesting specialization for depth accounting. Otherwise each new partner
could start a fresh depth budget. Resolve concrete arguments on a fresh syntax
copy so one match's bindings cannot stick to the next. Keep the original node
as the source identity. Destroy the substitution scope on either outcome;
contributed scopes must not depend on it.

A child first mentioned in a signature worked when eight body-first programs
crashed. The late contributions had missed the signature pass. Require a
checked signature before checking a contributed body. Both a specialization
and a contribution can create more work of the other kind. Keep the last
processed item in each list and resume at its successor until both tails have
been reached. Do not restart at the head.

Repeated discovery of the same source implementation reuses its instance; a
second source implementation declaring the same relationship remains a duplicate.
Instance identity includes every canonical argument, endpoint label and policy.
If a contributed method already sees an identical ordinary type binding through
its generic endpoint, reuse it rather than constructing a duplicate symbol.
Participant bindings still establish their own relationship views.

Annotations such as `K: Hashable` use Chapter 32's structural checker before
contributions attach. `relation ... where` is not parsed here. Do not silently discard
annotations or claim general interface constraints beyond this supported path.

## 3. Resolve operations without reverse imports

The library imports no application module, yet its explicitly bound child and key
types must provide public methods. Ordinary name lookup still selects the concrete
method. Accessibility then recognizes canonical arguments of the enclosing
relationship or nominal specialization. This is permission to use public operations
on an explicit bound type, not permission to search arbitrary application types
or bypass private fields and methods.

Structural checking also needs two contexts. Requirement types resolve in the
contract's lexical scope; implementation accessibility normally uses the original
constraint use site, including through inherited requirements. An explicitly bound
relationship argument permits public implementation methods even when that use
site itself is inside a generic library. Keep that permission transient and carry
it through inherited checks. Do not add a second signature table or runtime dispatch.

## 4. Initialize storage without confusing ownership

Relationship-contributed ordinary arrays begin with valid empty descriptors,
alongside the existing initialized relationship bookkeeping. Unrelated ordinary
class arrays still require initialization. The generated allocation must actually
supply that descriptor before definite-initialization checking admits its use.

`controls: [u8]` is an ordinary owned byte array. `slots: [C?]` and
`scratch: [C?]` are approved direct participant-handle buffers. Their slots are
borrowed links: writing a slot does not establish ownership or retain membership.
The nullable element type permits clearing slots; an empty descriptor alone does
not make a non-nullable element nullable. Unwrap only an occupied slot.

The earlier restrictions on managed buffers remain: no whole-buffer copy,
replacement, escape or ordinary aggregate borrowing. Ordinary control arrays do
not acquire those restrictions; their explicit copies are independent values.

## 5. Implement the unordered index

Read `stdlib/relations-hash-index.ly` alongside this algorithm. Each child stores
its parent and current slot. The parent stores slots, scratch, control bytes and
membership length. Child methods `get_hash` and `key_equals` read the child's
stable private key without copying it out on every probe. They must agree with
K's operations; signatures alone cannot prove those laws.

The table-boundary mixer combines XOR, a rotation and explicitly wrapping
multiplication by a large odd constant. Its output is internal, not a stable hash
API. Controls encode empty as zero, deleted as one, and occupied as a high-bit tag
carrying seven mixed-hash bits. Start with eight slots and double when the next
insertion would exceed seven-eighths occupancy. Thus group count is a power of two.

Lookup chooses an initial group from the mixed hash. Visit all eight positions,
checking full key equality only for matching tags. Remember whether an empty
control was encountered, but finish the group before returning absent. A deleted
slot is not empty. If no match or stopping empty exists, advance by one group,
then two, then three, modulo group count. Triangular probing visits every group
under this power-of-two invariant. Bound the loop by group count even when
removals leave no never-used slot. Placement follows the same sequence and uses
an empty or deleted position.

`try_insert` first requires a detached child and a supplied key equal to its key.
If lookup finds an existing key it returns false before mutation. Otherwise grow
if needed and invoke a private marked add helper. That helper places the child,
sets its parent, and increments length as one relationship operation. Keep the
conditional refusal outside the marked helper; marked structural operations are
not conditional half-attachments.

Growing moves all borrowed handles into scratch and clears their old slots,
resizes the primary slots and controls, clears controls, and places the same
children again. Placement updates each child's slot. Clear scratch before
shrinking it. No add/remove operation occurs during rehash: identities, owning
memberships and reference counts do not change.

Removal validates parent and slot identity before mutation. Clear the slot, mark
the tombstone, clear the child's parent and slot, and decrement length before
membership release can finalize it. Owning teardown destroys occupied children
while attached; child cleanup removes their memberships. Reference teardown calls
remove without destroying children. No rename API is provided: keys remain stable
while attached. Explicit repositioning and ordered traversal are deferred.

## 6. Build Dict as a consumer

`stdlib/dict.ly` supplies ordinary generic classes, not compiler-recognized Dict
objects. Entry construction copies key and value before calling index insertion,
then attaches the weak enumeration membership. Store the insertion Boolean and
assert it separately. Edition 2 evaluates assertions even in unsafe mode, but
the historical bootstrap may skip them. Insertion is required in either mode.

`set` looks up the key. If present, assign `copy value` to that same entry's
public value; ordinary assignment releases the old value and preserves entry
identity. Otherwise construct a new entry with its owning dictionary. `get`
returns the nullable actual entry, `has` tests membership, and `remove` destroys
the actual entry or returns false when absent. Do not manufacture copied entries.

`get_key` returns a copy of private storage. `keys()` traverses the weak dense
ArrayList and returns copied keys in unspecified order. Dense removal may reorder
that list. Byte-array inputs and returned keys are independent; mutable class
handles inside arbitrary keys are not magically frozen by copying. Require stable
hash/equality state while attached. Floats have no automatic Hashable policy.

Preserve ordinary lifetime analysis. The current class-wide conservative
invalidation can reject a later use of another object of the same nominal type
after destruction. A passing duplicate-refusal test can use one parent, detach an
old child, insert a replacement with its key, refuse reattachment, then clean up
both. Do not weaken lifetime rules just to accommodate a cross-parent fixture.

## Exercises and completion

Implement the compiler prerequisites, library and documented boundaries above.
The visible graders live outside the compiler under `graders/ch32/`. Use the native compiler with its adjacent library. The retained drivers use
`/usr/bin/env` as launcher and the absolute executable as their second argument.
The [grader contract](../graders/ch32/README.md) lists retained cases, comparisons,
commands and the bounded regression selection. Read it rather than treating any
nonzero exit or crash as an expected rejection.

Completion requires the applicable checks, structural code review, accurate
teaching and human use—not merely one successful dictionary demonstration.
The original Edition 1 work subsequently completed the recorded five-stage core
and 75-stage supplemental campaign, including numerical and performance checks.
The development record preserves failures, corrections, and input identities.
This is historical evidence, not an Edition 2 run; human Chapter 33 walkthrough
acceptance and student reconstruction were not recorded at that boundary.

Run the retained model probe from Edition 2 with the configured fast bootstrap:

```sh
for OPT in 0 2; do OPT=$OPT python3 graders/ch32/argument_model.py .; done
```

The original C# probe destroyed a canonical type. With permanent identities,
test the actual retirement boundary instead. Verify refusal without mutation,
then check the same fixture twice on one type store. Retire the older analysis
first. Inspect the shared `i32` and the second analysis: the remaining argument
must be the second application's third argument, not merely one surviving link.
After both retire the type must have no dependencies. Never inspect dead objects.
This does not test construction rollback or prove general leak freedom.

## Take it for a Spin

From Edition 2, set `COMPILER` to the absolute native executable beside its
`stdlib` directory. This builds a disposable client without installing anything.

```sh
set -eu
: "${COMPILER:?provide the native compiler path}"
work=$(mktemp -d /tmp/lyric-ch32.XXXXXX)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.ly" <<'LYRIC'
package main
func main() {
    let words = std.collections.Dict<[u8], i32>()
    words.set("answer", 41)
    let original = words.get("answer")!
    words.set("answer", 42)
    let updated = words.get("answer")!
    println(f"{original == updated} {updated.value} {words.len()}")
    let independent_key = updated.get_key()
    independent_key[0] = 88u8
    let original_present = words.has("answer")
    let changed_present = words.has("Xnswer")
    println(f"{original_present} {changed_present}")
    let removed = words.remove("answer")
    println(f"{removed} {words.len()}")
    words.destroy()
}
LYRIC
"$COMPILER" "$work/main.ly" -o "$work/demo"
"$work/demo"
```

Expected stdout is three lines, with empty stderr and exit zero:

```text
true 42 1
true false
true 0
```

The first line demonstrates identity-preserving update, the second demonstrates
key-copy independence, and the third observes removal. Human walkthrough acceptance is separate.
