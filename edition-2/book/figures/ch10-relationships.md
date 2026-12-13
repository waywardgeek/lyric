# Chapter 10 — revised relationships

The canonical diagram shows permanent identities. In the scope and body diagrams, heavy solid lines own lifetime and thin dashed lines denote `refs`. A `refs` membership retains a counted child, not an ordinary child.

## Canonical identity and tuple positions

- The tuple `(i32, i32)` links to two distinct ordered positions. Each position links back to its tuple.
- Both positions name the same `i32` identity. Its reverse uses include both positions. These are permanent `refs` relationships, not teardown dependencies.
- The driver’s permanent `CanonicalTypes` table indexes types, not positions. Lookup compares the entire ordered key before any permanent allocation.

## Member and initializer scopes

Historical view: [ch04-common](ch04-common.svg), Chapter 4.
Historical view: [ch08-common](ch08-common.svg), Chapter 8.

- `SemanticAnalysis.scopes` owns each scope; reverse `analysis`.
- A struct or class also owns its member scope via `member_scope`; reverse `class_owner`.
- For each default, construct `SemanticScope(analysis, global, field)`. The field reuses `function_scope` to co-own it; reverse `function`. There is no new scope relationship.
- Global lookup follows `lexical_parent`, the reverse of `nested`. This ordinary scope membership does not own. The initializer cannot see the member namespace or caller locals.

## Separate syntax and generated bodies

Historical view: [ch04-common](ch04-common.svg), Chapter 4.
Historical view: [ch09-ownership](ch09-ownership.svg), Chapter 9.
Historical view: [ch09-meaning](ch09-meaning.svg), Chapter 9.

- `SemanticSymbol.implementation` → `SyntaxNode`; reverse `implemented_symbol`. The `refs` membership retains one counted syntax node. Detachment releases that count, not a second callable. The reverse link does not retain the symbol.
- `IrProgram.functions` and `SemanticSymbol.ir_body` both own the generated initializer function; the reverse ends are `program` and `declaration`. The symbol is the field itself.

Retire the IR before its analysis. Symbol destruction detaches live nominal navigation without destroying the canonical type, its arrays or any tuples. The declaration syntax can reuse its identity when checked again.

### Chapter 17 evolution of the declaration relationship

This figure depicts the earlier one-slot stage. Chapter 17 replaces the stored
SemanticSymbol.Declaration slot with SemanticSymbol.Declarations, a weak reciprocal
collection: an ordinary class may have several contributing SyntaxNodes, each with
DeclaredSymbol pointing back. Non-class declarations still admit one node.
Declaration remains an anchor accessor for operations that need one syntax origin;
it is not the authority for contributed-class availability or complete membership.
Destruction detaches every declaration. This changes the existing relationship's
cardinality, not its ownership or the identity of the canonical symbol.
