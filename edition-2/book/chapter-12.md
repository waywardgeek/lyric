# Chapter 12 — Multi-Class Generics and Explicit Links

<!-- ch12-model:start -->

These views introduce only Chapter 12 relationships. Earlier source, scope,
and analysis ownership remains in force; the companion links to those figures.

**Application ownership.**

![Application ownership.](figures/ch12-instances.svg)

- **SemanticAnalysis:** Owns scopes, generic specializations, multi-class instantiations and IR. The compilation supplies permanent canonical types. Replace a completed analysis as a unit.
- **MultiClassInstantiation:** One compile-time interface application, keyed by its template and ordered class/label occurrences. Analysis and template co-own it; it owns the private alias scope, contributions and ordered endpoints, and retains one copied syntax root.
- **SemanticSymbol:** A declaration identity: interface template, concrete class, contributed member, or lookup-only member namespace. Scope owns each symbol; an instantiation also owns its contributions. A namespace adds no runtime object.

**Generated material.**

![Generated material.](figures/ch12-material.svg)

- **MultiClassInstantiation:** One compile-time interface application, keyed by its template and ordered class/label occurrences. Analysis and template co-own it; it owns the private alias scope, contributions and ordered endpoints, and retains one copied syntax root.
- **SyntaxNode:** The application retains one copied root. Child links retain descendants. Original byte spans still locate diagnostics.
- **SemanticSymbol:** A declaration identity: interface template, concrete class, contributed member, or lookup-only member namespace. Scope owns each symbol; an instantiation also owns its contributions. A namespace adds no runtime object.
- **SemanticScope:** The analysis owns scopes. The application also owns its private alias scope; lexical parents provide navigation without ownership.

**Participant occurrences and class dependencies.**

![Participant occurrences and class dependencies.](figures/ch12-endpoints.svg)

- **MultiClassInstantiation:** One compile-time interface application, keyed by its template and ordered class/label occurrences. Analysis and template co-own it; it owns the private alias scope, contributions and ordered endpoints, and retains one copied syntax root.
- **ParticipantBinding:** One ordered participant occurrence, owned by its instantiation and dependent on a concrete class. It keeps contributor and lookup-view relationships separate; order records position and each occurrence carries its label.
- **SemanticSymbol:** A declaration identity: interface template, concrete class, contributed member, or lookup-only member namespace. Scope owns each symbol; an instantiation also owns its contributions. A namespace adds no runtime object.

**Declared and expression value views.**

![Declared and expression value views.](figures/ch12-views.svg)

- **ParticipantBinding:** One ordered participant occurrence, owned by its instantiation and dependent on a concrete class. It keeps contributor and lookup-view relationships separate; order records position and each occurrence carries its label.
- **SemanticSymbol:** A declaration identity: interface template, concrete class, contributed member, or lookup-only member namespace. Scope owns each symbol; an instantiation also owns its contributions. A namespace adds no runtime object.
- **SemanticFact:** An analysis-owned checked expression. Its canonical type and optional participant view describe runtime representation and compile-time lookup separately.

**Member contribution role.**

![Member contribution role.](figures/ch12-contributor.svg)

- **ParticipantBinding:** One ordered participant occurrence, owned by its instantiation and dependent on a concrete class. It keeps contributor and lookup-view relationships separate; order records position and each occurrence carries its label.
- **SemanticSymbol:** A declaration identity: interface template, concrete class, contributed member, or lookup-only member namespace. Scope owns each symbol; an instantiation also owns its contributions. A namespace adds no runtime object.

**Nullable type dependencies.**

![Nullable type dependencies.](figures/ch12-nullable.svg)

- **SemanticType:** Permanent canonical identity. A nullable wrapper and an array can have the same element but carry different kind tags.

[Exact fields, reverse links, co-owners, and retirement](figures/ch12-relationships.md).

<!-- ch12-model:end -->

## Introduction

Multi-class generics are the most exciting language feature I’ve seen since object-oriented programming.

We’ve just built them in Lyric. I expect the result will be a wild increase in code reuse.

Generics gave us reusable containers and algorithms. What I’ve wanted for years is a straightforward way to reuse entire sets of algorithms on *my* classes.

A linked list is a simple example of what I want to change.

The parent needs a first and last child. Each child needs a parent, previous sibling, and next sibling. Append and remove must update both sides consistently.

That’s one reusable idea, but its implementation spans two classes.

In Lyric, I can write that collaboration once, then apply it directly to my domain classes:

```lyric
relation DoublyLinkedList<Graph:nodes, Node:graph>
```

That contributes the fields and methods to `Graph` and `Node`. Now I can write:

```lyric
graph.nodes.append(node)
graph.nodes.remove(node)
```

No separate list-node wrapper. The links belong to my actual domain objects.

Want the same node to participate independently in another list?

```lyric
relation DoublyLinkedList<Graph:selected, Node:selection>
```

Same classes. Different membership. Separate links.

The unit of reuse is no longer just a class or a function. It’s a cooperating set of classes.

Lyric spells these declarations `interface`, but “multi-class generics” better describes what they do. This is compile-time composition, not dynamic interface dispatch.

Existing libraries already achieve impressive generic reuse. I’m not claiming that became possible for the first time. What excites me is how directly I can express it here.

The larger ambition is graph libraries, trees, and other reusable collaborations that fit the objects in your application instead of forcing your application into someone else’s object model. The linked list is our first working example, not the limit of the idea.

I don’t just want reusable data structures. I want reusable algorithms, applied to *my* data structures.

That’s what we’re building in this chapter.

### What this chapter builds

An explicit `relation` binds ordered participants to concrete classes and requests their declared contributions. Calls use ordinary checked functions and the existing execution IR. The labels organize members at compile time; they do not allocate wrapper objects.

This chapter teaches the relationship protocol with writable counted fields and explicit cycle removal. Unmanaged uncounted handles are not admitted in persistent fields. Chapter 13 adds protected managed slots and generated relationship-aware teardown. This declaration-level restriction does not require the rejected persistent heap-attachment checker.

Existing definite-initialization checks, nullable access checks, counted ownership, and established borrow checks remain required. Counted fields retain their targets and can form cycles. Ordinary fields do not keep their targets alive. Neither rule becomes a different ownership policy merely because the field was contributed by an interface.

## TL;DR

Keep one semantic instantiation for an interface declaration and its complete ordered endpoint bindings. An endpoint records its concrete class, position, and optional placement label. Two roles bound to the same class are still different occurrences. A label selects a member namespace, not a runtime wrapper.

Preflight the complete contribution before changing any class. Copy the interface syntax into instance-owned checking state, bind participant names privately, and register the actual contributed symbols. Preserve those identities through checking and lowering; never reconstruct them from generated C names.

Keep a declaration's contributing participant separate from the participant view of its value or function result. A parent method may return a child-view value. Scalar views survive nullable wrapping and explicit unwrap; they do not propagate into array or tuple elements. A concrete type annotation deliberately selects the concrete class rather than retaining an inferred participant view.

Represent nullable class handles with the existing empty sentinel. An internal empty slot is not an initialized nonnullable language value. Explicit `!` checks for null in normal safe mode; `--unsafe` omits that check. Identity comparison neither unwraps nor narrows its operand.

Implement the list using ordinary fields. Append validates detached membership before its first write. Remove validates the parent before its first write, reconnects neighbors and endpoints, then clears the child's three links. Explicit removal is what breaks counted cycles and makes endpoint teardown appropriate in our examples.

## 1. Bind several classes without inventing a runtime object

The source form is:

```lyric
interface DoublyLinkedList<P, C> {
    class P {
        first:C?
        last:C?
        // append and remove belong to this participant.
    }
    class C {
        parent:P?
        previous:C?
        next:C?
    }
}
```

The participant blocks contribute members to `P` and `C`; they do not declare nested nominal classes. Each participant name must belong to the interface's parameter list. The methods inside a block have ordinary unqualified names. Parse these blocks using the existing aggregate syntax vocabulary rather than creating a second field/method grammar.

A bodyless `relation` declaration requests these contributions:

```lyric
relation DoublyLinkedList<Graph:nodes, Node:graph>
```

The parent fields and methods enter `Graph.nodes`, and the child fields enter `Node.graph`. `graph.nodes.append(node)` passes the original `Graph` as receiver. There is no allocated `nodes` object and no additional receiver evaluation. The namespace is semantic placement only; its fields are physical fields of the enclosing class.

Resolve each participant argument to its canonical type and require a nominal class identity. Reject `Graph?` and `[Graph]`: neither is the concrete class itself. A helper that reaches a class through `Element` wrappers is useful for storage and effect queries, but is not this admission test. Check the canonical kind before publishing an endpoint; do not silently discard a nullable wrapper.

Labels are optional independently. `Graph:nodes, Node` places the parent contribution under `nodes` and the child contribution directly in `Node`. Omission means flat placement, not a search across every role. Labels must not collide with ordinary members or another instance's label on the same class. Even disjoint sets of inner member names do not permit two instances to share a class-and-label pair. Flat contributions must have disjoint member names.

This increment accepts field declarations and supplied method bodies through bodyless bindings. The binding ends at the declaration separator; an empty or nonempty `{ ... }` body is rejected. Implementation bodies belong in the selected interface, not in the binding. It does not add overrides, mappings onto existing fields, implicit conformance, generic classes, erased dispatch, or a capability-constraint subsystem. Checking a body may discover that a concrete class lacks an operation it needs; that is ordinary specialization checking, not permission to inject unrequested storage.

## 2. Make endpoint occurrences authoritative

Declare both types in Common. The analysis owns applications in registration order; each interface symbol also owns its applications by key. Use the first path to check every body and the second to detect a repeated request. The application owns ordered endpoints and contributed symbols. Each lookup scope also owns its symbols.

An endpoint’s concrete-class link is a reciprocal dependency, not ownership of that class. All declarations remain present for the lifetime of the checked program. Removing a class from source requires a new analysis, not surgery on an existing one.

Compare keys using the actual template and each ordered class-and-label pair. Do not key by the receiver alone, by generated names, or by an unordered set of types. A class may occupy both participant positions. The bindings `Graph:nodes, Node:graph` and `Graph:selected, Node:selection` must have separate fields and operations even though their canonical class types are identical.

Validate arity, live parents, analysis identity, labels, duplicate complete bindings, and contribution collisions before publication. Relationship admission must reserve the necessary collection capacity before changing either end. Constructor failure must retire only the candidate's newly attached parts, leaving existing instances and ordinary class members intact. Test refusals by checking unchanged memberships, not merely an exception.

### Derived syntax is owned, not borrowed source

Copy the template in lockstep with the original, walking first child, next sibling and parent links as in Chapter 11. Preserve original byte spans but omit the outer binders. Retain the copied root through `syntax`. The child links already retain descendants. No second traversal is needed to give each node an application owner.

A copied node may belong to a generic specialization or a multi-class instantiation, never both. Reject adoption of existing parsed nodes. Finish copying before checking bodies, then leave the syntax structure unchanged. Semantic facts may then be attached, but the copied tree is not a general mutable escape hatch.

Reject collisions before publication. During construction, roll back a failed candidate without disturbing earlier applications. After publication, retire only the complete analysis, once no reader can observe partial teardown. Generated relationships remove memberships and release owned material. No class finalizer needs to find and destroy applications, and no application needs a recursive retirement guard.

## 3. Resolve participant annotations in a private environment

A contributed `peer:C?` field cannot resolve `C` through the ordinary concrete class namespace: `C` is the interface's private participant name. Create one instance-owned annotation scope whose weak lexical parent is the template's declaring scope. The analysis and instantiation jointly own that scope. Populate it with private role aliases bound to canonical concrete class types and their endpoint views.

Resolve contributed field annotations there, then place each resulting field symbol in its concrete class or chosen member namespace. Contributed field declaration initializers are not admitted in this increment: initialize these fields in concrete constructors. The shared grammar recognizes an initializer such as `count:i32=0`, so syntax acceptance alone does not establish executable support. Methods retain their private binding scopes. Private aliases must not become public members of the concrete class.

This distinction was exposed by an executable field case: method-only contributions worked, but resolving a child-typed field reported an unknown participant name. The missing mechanism was a private binding environment, not a new heap-lifetime analysis.

Constructor completion must inventory every physical field, including fields inside semantic member namespaces. A constructor cannot complete with an uninitialized nonnullable contributed field. Explicitly initialize nullable links to `null` in the examples. An internally cleanup-safe sentinel does not satisfy language initialization.

### Connect registration, checking, and lowering

Extend the existing registration pass rather than checking an interface in a second compiler. Register templates and concrete classes, then ordinary class members. Only then process explicit multi-class implementations. This order makes collisions with ordinary fields and methods visible before contributions are admitted. Validate an unused template's participant names and duplicate declarations, but defer its participant-dependent bodies until an explicit binding supplies concrete classes.

For each request, check its complete key first. Then ask which names each role would add to its class. A label claims one name even if its role is empty. A flat role claims every contributed name. Look each up in the concrete member index and compare against earlier roles on that same class. Check both directions: a label can collide with a flat method and a flat method with a label. This trades a short scan of prior roles for a second name index. The scan can be quadratic in the number of roles in one request, not the number of applications already registered.

After preflight, create the application and its private aliases. Match copied participant blocks by name, not block order. Register each member in the selected scope. Append fields to the concrete class’s physical field list even when lookup goes through a label. If registration fails, destroy the application. Test this with a successful first application and a second that contributes one field before an unknown type. Reacquire the class through the global scope. Only the first namespace and its field should remain. A correct diagnostic alone cannot establish rollback.

Complete signatures and check bodies through the ordinary function machinery after declarations exist. The implicit receiver is the physical concrete class; its participant view controls role-relative lookup. Use the existing initialization, borrow, ownership, and effect machinery for those bodies. Do not independently check the original template body as though it were another executable function.

For field lookup, an explicit member namespace selects its own scope. Otherwise try the receiver's participant members, then ordinary concrete-class members. This fallback permits participant code to use an ordinary concrete capability without searching unrelated labeled roles. Record the selected symbol and view in the checked fact; the emitter must not repeat name resolution.

Lower a namespace selection by forwarding its underlying receiver, not by constructing or loading a namespace object. The receiver path strips grouping and namespace selections before obtaining the object handle. Preserve once-only evaluation for computed and counted receivers. Inventory contributed physical fields and functions through semantic scopes, including namespace scopes, rather than only the original class's syntax children. Template and `relation` syntax do not independently emit executable bodies. This keeps one checked function identity, one execution IR, and one physical field for each contribution.

During construction, allow `self.label.field` as field selection only after validating the entire namespace path. That path must not let unfinished `self.label` escape as a whole object. Reads still require the selected physical field to be definitely initialized; constructor completion still requires all physical fields.

## 4. Preserve lookup views without changing runtime types

A symbol has two different relationships. `ContributingParticipant` identifies the role that introduced the declaration. `ParticipantView` describes the role through which its value, or function result, is used. Facts also retain a participant view. Keep these relationships reciprocal with the endpoint's user collections.

For example, a method contributed to `P` can return `C`. Its contributing role remains `P`, while its result view is `C`. Collapsing them makes same-class role bindings silently select the wrong methods.

Use `semantic_role_type` before attaching a view. Only the endpoint’s canonical class and its nullable wrapper qualify. Neither a different class nor an array of the right class qualifies.

Try both `self.first == null` and `null == self.first`. In the second expression the compiler needs a type before checking the left operand. Looking up `first` on the class alone misses a labeled contribution. In `semantic_discover`, carry the declaration of the just-completed receiver up the iterative walk. Visit the callee of a method call without evaluating arguments. A field or method supplies its own declared **result** view. Grouping and unwrap preserve the view; indexing and unrelated expressions clear it. This takes one local cursor, not a new link on every syntax node.

Use `semantic_role_member` for inferred lookup in preview and checking. An explicit namespace instead searches only its own scope, even through parentheses. In checked lookup, keep the ungrouped syntax node in a named counted local while following its binding. Borrowing the binding does not keep its owner alive.

An inferred `let x=child` preserves its participant view. An explicit participant annotation selects that role when canonically assignment-compatible. An explicit concrete `Graph?` annotation discards the view. This is compile-time selection, not a runtime conversion and not proof that the class supplies every required operation.

`self.first!.next` illustrates the complete path: the field has nullable child-view type; `!` checks null and produces a nonnullable value with the same child role; member lookup selects that role's `next`. This must still work when both roles bind the same concrete class and when another independently labeled instance contributes identically named members.

## 5. Add nullable handles without inventing default objects

Nullable types in this increment wrap nominal class handles only. `Box?` is a different canonical type from `Box`; `[Box?]` is an array whose element is that wrapper. Do not admit optional integers, tuples, or structs merely because the parser recognizes optional-type syntax.

Use the existing canonical element dependency. On the base class type, distinguish array and nullable uses by kind. Both identities are permanent; navigation to the live declaration symbol ends with the analysis. Nullable wrapping adds neither array depth nor inline recursive storage.

A nullable class value defaults to null. A nonnullable class value has no language default. Its local or field storage may contain a cleanup-safe empty sentinel before initialization, but that is not a readable object and does not satisfy constructor completion. Neither source `0` nor source `null` initializes a nonnullable handle. Keep that semantic distinction independent of representation. With the Chapter 9 production layouts, AoS class values are record pointers and use a null pointer for empty storage; SoA class values are `u32` indices with zero reserved. The later debug identity representation has its own empty sentinel. Cleanup-safe empty storage is still not an initialized nonnullable value in any layout.

Context supplies the type of `null`. A nonnullable handle may widen to its nullable wrapper; the reverse requires explicit postfix `!`. Reject member access and destruction through a nullable handle until it is unwrapped. In safe mode, unwrap checks the sentinel and reports `LYR013` before producing the nonnullable result. Unsafe mode omits the check without changing evaluation or ownership transfer. Do not use a source program with a dangling handle to test this check: null is a valid nullable value, whereas an invalidated object is a different safety problem.

### Represent conversions in execution IR

A saved `Node?` is still a handle when present. Suppose `saved` contains an
ordinary `n` and `change(n)` destroys it. In `observe(saved, change(n))`,
the first argument is already evaluated when destruction happens. Track its
class through the nullable wrapper and check the saved operand again at the
call. In `ir_object_inputs`, do not skip nullable values with plain numbers.
Require LYC330 in both modes. Test with `--check` only; use a non-destructive
second argument as the positive control. A nonzero handle would pass a null
check even after destruction.

Add `NullHandle`, `WrapNullable`, and `UnwrapNullable`. Null creation has no operands; wrapping and unwrapping each have one operand with the exact canonical base/wrapper relationship. Validate node arity, types, result modes, and ownership transfers independently of source checking.

For counted classes, wrapping and unwrapping consume a `Move` transfer and produce a new cleanup holder. They preserve the count, rather than retaining a second reference or treating the handle as a numeric conversion. Sequence the operand once, transfer it, perform the checked conversion, and register the result for cleanup. Null owns no reference. Preserve the existing rule that moved-from storage is empty and cleanup-safe.

### Typed emptiness must reach containers

Scalar null handling is not enough. A copied array of nullable counted handles may contain both null and live elements. The leaf-copy helper must skip retention only for nullable null entries; nonnullable counted arrays retain their strict invalid-empty check. Determine that policy from the innermost canonical element and carry it through recursive array copies. Array depth alone does not say whether a leaf is nullable.

Growth must write the element's typed empty value before publishing the increased length. Use the handle sentinel for nullable elements, the aggregate empty constructor for tuples, and the appropriate existing empty value for other defaultable elements. Reused storage may contain old bits; neither allocation nor a previous shrink proves it is zeroed. Aggregate empty construction must also recognize ordinary nullable handles, not only counted ones.

Retain the earlier defaultability boundary: nonnullable class elements cannot be invented by growth. Empty arrays, supplied-element append, and shrinking are different operations. Test nested nullable counted copies with both null and live elements, growth and regrowth, and checked unwrap of a newly grown null element. The finalizer count tests retention behavior for those programs, not general leak freedom.

### Equality observes identity, not permission to dereference

Permit `==` and `!=` on handles of the same canonical nominal class, with either operand nullable. Use one declared type query in source checking and IR validation. Different classes, handle ordering, and handle arithmetic remain invalid. A bare `null` needs nullable context; two untyped null literals do not supply a class identity.

Lower both operands through the ordinary once-sequenced evaluation path and compare their handle identities. Comparison must not consume counted holders. `if link != null` does not narrow `link`; accessing a field still requires `link!`. Nullable equality and participant-view selection are separate from lifetime validity.

## 6. Make counted fields visible to ownership and effects

Admit scalar counted class fields, nullable or nonnullable, while preserving constructor definite initialization. Reject unmanaged uncounted handles in persistent fields. Inspect stored tuple, struct, and array shapes recursively, stopping at class handles rather than traversing the referenced class graph. Nullability and immutable bindings do not establish lifetime maintenance. Chapter 13 extends admission to protected relationship-managed slots; its existing refusal checks remain at that grading boundary, with Chapter 12 fixtures reconciled at chapter entry. Class-array fields and unit fields remain outside this slice. Initialize handle storage to its cleanup-safe empty representation before the first assignment could release an old holder.

Counted fields use normal retain-on-copy and release-on-replacement behavior. Copying a counted holder keeps the same object alive; it does not deep-copy that object's fields. Explicit destruction of a counted object remains a compile-time error. Writable counted links are sufficient for this chapter's manual list; rejecting unmanaged uncounted fields requires no inference about append/remove execution.

Generated destruction calls the finalizer while the object's fields are live. After that call, load the stable object handle again and reselect each owned field, since the call may have grown class storage. Emit explicit `Unref` for scalar counted fields and the existing array release for owned arrays, then reclaim the object. Do not hide a new field-release operation in the C emitter where IR validation and safety effects cannot see it.

Let `ir_release_effects` import the released class’s destruction summary. If a summary grows, reschedule its callers, including implicit releases. This closes the chain from outer holder to inner holder to final hook without a separate walk of the class graph. Effects only grow, so cycles settle. Before checking local stale uses, reject any hook that can destroy its own class, even transitively through counted cleanup, in both safe and unsafe modes. A cross-class destroy without a path back is legal, but reconsider the ownership design before putting one in a hook.

## 7. Maintain the list in ordinary source

The algorithm uses five fields: parent `first` and `last`, child `parent`, `previous`, and `next`. Each successful operation must leave both directions consistent. These fields have the ordinary ownership semantics just described; they are not yet compiler-managed relationship slots.

Append first asserts that the child's parent is null. With no writes performed yet, refusal leaves existing membership unchanged. Set the child's previous link to the old tail, its next link to null, and its parent to this parent. If the old tail exists, set its next link to the child; otherwise set first to the child. Finally set last to the child. The empty and nonempty cases share the same child-link initialization.

Remove first asserts that the child's parent equals this parent. If previous exists, set that neighbor's next to the child's next; otherwise replace first. If next exists, set that neighbor's previous to the child's previous; otherwise replace last. Then clear the child's parent, previous, and next. Singleton removal naturally clears both endpoints; head and tail removal each use one empty neighbor case.

The terminating assertion grader checks the intended `LYR010`, source location, method/main stack, empty stdout, and exit status. It cannot inspect the heap after termination. The guarantee that refusal performs no partial mutation also requires reading the method and verifying that its guard precedes every write. Do not report a fatal diagnostic alone as proof of rollback.

Keep endpoints alive while operating on a counted list. Its ordinary counted parent and neighbor fields can form cycles. Explicit removal clears the cycle before local holders are released. The lifecycle fixture checks `liveNGdone`, with one finalizer per endpoint, after all five membership slots become null. This is not the later policy in which a counted `refs` membership retains the child once and structural backlinks are nonowning.

Test empty, singleton, three-node middle/head/tail removal, detached state, and reattachment. Then bind another independently labeled list to the same classes. One child can belong to both lists; removing it from one must preserve the other. Test same-class participant roles separately as well. Run the list under both default and SoA layouts: the semantic namespace must not depend on a particular field-storage representation.

## Exercises and completion

Use the Chapter 11 build procedure and the [Chapter 12 grader guide](../graders/ch12/README.md). Keep all earlier retained checks and corruption controls. Run the native compiler at both optimization levels, and run the independent grammar comparisons separately.

Start from the accepted Chapter 11 implementation. Keep the public graders outside your solution and read-only. You may read the specification, grammar, earlier teaching, grader code, fixtures, and comparison rules; do not inspect another Chapter 12 solution or private repair history. The implementation language is Lyric; public behavioral graders remain Python and the independent grammar checks use JavaScript, not C# or Lyric.

1. Extend participant-block and endpoint-label parsing in the handwritten parser and PEG. Run the same public syntax fixtures against both. Do not confuse syntactically valid binding syntax with a semantically valid contribution.
2. Implement instantiation and endpoint declarations, reciprocal ownership and navigation, preflight and syntax copying. Check same-class roles, duplicate admissions, refusal without partial contributions, and whole-analysis retirement. Review the opening relationship inventory against the actual declarations and cleanup operations.
3. Integrate private annotation/method environments, physical contributed fields, signatures, member lookup, constructor initialization, and ordinary lowering. Demonstrate flat and labeled placement without introducing runtime wrappers or evaluating a receiver twice.
4. Add scalar participant views independently of contributor identity. Test nullable fields, unwrap, inferred locals, declared participant results, concrete annotations that discard views, same-class roles, and independent labels. Keep arrays and tuples outside view propagation.
5. Implement canonical nullable handles, explicit IR conversions, checked unwrap, typed empty container growth, counted copy/drop, and same-class identity equality. Preserve nonnullable initialization and growth rejection. Validate malformed IR independently; do not execute dangling-handle experiments.
6. Integrate scalar counted-field release with generated IR and transitive destruction effects. Then implement the explicit list as ordinary Lyric source. Check all transitions, independent memberships, counted removal, and guard-before-write refusal. Do not substitute automatic relationship teardown for the manual contract taught here.
7. Run the cumulative public suite, separate grammar checks, structural self-review, and walkthrough below. Explain any setup failure or unperformed check; do not weaken a fixture or count an arbitrary crash as an intended rejection.

Exercise the compiler on its own sources with `tools/self_source.py` at both levels. Report the per-file parse inventory separately from checking `src/main.ly`. Parsing every file does not establish package support or self-hosting.

For the structural review, redirect a counted wrap or unwrap around its `Move` using the operand API. Require validation to fail, restore the edge and require validation to succeed. The reciprocal links were intact throughout: that is why this tests transfer rules, not just graph integrity. Run the manual lists with `--soa` as well as the default layout.

## Take it for a Spin

Run this from `edition-2` with the freshly built O2 compiler. Before removing the head, predict which links must change. The remaining node becomes both first and last. Its previous link must be empty, and the old head must no longer point into the list.

```sh
(
set -eu
d=$(mktemp -d build/spin12.XXXXXX)
cat > "$d/list.ly" <<'LYRIC'
interface DoublyLinkedList<P,C> {
    class P {
        first:C?
        last:C?
        pub func append(self, child:C) {
            assert(child.parent==null)
            child.previous=self.last
            child.next=null
            child.parent=self
            if self.last!=null { self.last!.next=child }
            else { self.first=child }
            self.last=child
        }
        pub func remove(self, child:C) {
            assert(child.parent==self)
            if child.previous!=null { child.previous!.next=child.next }
            else { self.first=child.next }
            if child.next!=null { child.next!.previous=child.previous }
            else { self.last=child.previous }
            child.parent=null
            child.previous=null
            child.next=null
        }
    }
    class C { parent:P?; previous:C?; next:C? }
}
value class Graph {
    func Graph(self) { self.nodes.first=null; self.nodes.last=null }
}
value class Node {
    func Node(self) {
        self.graph.parent=null
        self.graph.previous=null
        self.graph.next=null
    }
}
relation DoublyLinkedList<Graph:nodes,Node:graph>
func main() {
    let owner=Graph()
    let first=Node()
    let second=Node()
    owner.nodes.append(first)
    owner.nodes.append(second)
    assert(owner.nodes.first==first)
    assert(owner.nodes.last==second)
    assert(first.graph.next==second)
    assert(second.graph.previous==first)
    println("two nodes linked")

    owner.nodes.remove(first)
    assert(owner.nodes.first==second)
    assert(second.graph.previous==null)
    assert(first.graph.parent==null)
    assert(first.graph.next==null)
    println("head removed; second remains")

    owner.nodes.remove(second)
    assert(owner.nodes.first==null)
    assert(owner.nodes.last==null)
    assert(second.graph.parent==null)
    assert(second.graph.previous==null)
    assert(second.graph.next==null)
    println("all links detached; list empty")
}
LYRIC
build/O2/lyric --emit-c "$d/list.ly" > "$d/list.c"
"${CC:-cc}" -std=c11 -O2 "$d/list.c" -o "$d/list"
"$d/list"
)
```

Expect exit zero, empty standard error and exactly:

```text
two nodes linked
head removed; second remains
all links detached; list empty
```

The program leaves its source, C and executable in the new `build/spin12.*` directory for inspection. The second removal matters even though the program is about to end: these are counted fields in both directions. Letting the local holders go out of scope cannot break a retaining cycle.
