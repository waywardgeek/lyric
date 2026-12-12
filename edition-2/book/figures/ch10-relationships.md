# Chapter 10 — revised relationships

The canonical diagram shows permanent identities. In the scope and body diagrams, heavy solid lines own lifetime and thin dashed lines provide navigation.

## Canonical identity and tuple positions

- The tuple `(i32, i32)` links to two distinct ordered positions. Each position links back to its tuple.
- Both positions name the same `i32` identity. Its reverse uses include both positions. These are permanent `refs` relationships, not teardown dependencies.
- The driver’s permanent `CanonicalTypes` table indexes types, not positions. Lookup compares the entire ordered key before any permanent allocation.

## Member and initializer scopes

Historical view: [ch04-common](ch04-common.svg), Chapter 4.
Historical view: [ch08-common](ch08-common.svg), Chapter 8.

- **initializer-scope**: `SemanticSymbol.InitializerScope` → `SemanticScope`; strong.
  Reverse: `InitializerField`. Predecessors: none (new). A defaulted struct field co-owns its execution scope with the analysis.
## Separate syntax and generated bodies

Historical view: [ch04-common](ch04-common.svg), Chapter 4.
Historical view: [ch09-ownership](ch09-ownership.svg), Chapter 9.
Historical view: [ch09-meaning](ch09-meaning.svg), Chapter 9.

- **implementation**: `SemanticSymbol.Implementation` → `SyntaxNode`; weak.
  Reverse: `ImplementedSymbol`. Predecessors: none (new). Separate implementation syntax links to the original callable identity, not a duplicate symbol.

Retire the IR before its analysis. Symbol destruction detaches live nominal navigation without destroying the canonical type, its arrays or any tuples. The declaration syntax can reuse its identity when checked again.

Initializer scopes are co-owned by their field and analysis. Their lexical parent is the enclosing declaration scope, not the struct member namespace. Generated initializer IR bodies remain program-owned and use the existing Declaration/IrBody link with FieldInitializer kind. Separate implementation syntax remains source-owned.

### Chapter 17 evolution of the declaration relationship

This figure depicts the earlier one-slot stage. Chapter 17 replaces the stored
SemanticSymbol.Declaration slot with SemanticSymbol.Declarations, a weak reciprocal
collection: an ordinary class may have several contributing SyntaxNodes, each with
DeclaredSymbol pointing back. Non-class declarations still admit one node.
Declaration remains an anchor accessor for operations that need one syntax origin;
it is not the authority for contributed-class availability or complete membership.
Destruction detaches every declaration. This changes the existing relationship's
cardinality, not its ownership or the identity of the canonical symbol.
