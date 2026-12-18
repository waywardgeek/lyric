# Chapter 32 — canonical primitive member scopes

## Native ownership

- `SemanticType:primitive_members` owns one optional `SemanticScope:type_owner`. This is the edge in the figure. Neither this namespace nor the parameter scopes owned by its methods belong to an analysis.
- `SemanticAnalysis:primitive_uses` owns a singly linked list of `IdentifierBinding:analysis` for calls to these methods. Retirement destroys the bindings, not the methods. The existing syntax and symbol owners remain; `SemanticSymbol:uses` is now doubly linked for removal across overlapping analyses.

## Historical relationship

- **type-member-scope**: `SemanticType.MemberScope` → `SemanticScope`; strong ownership, one optional slot. Reverse: `SemanticScope.TypeOwner`.
- Historical Edition 1 source map (not Lyric file-layout requirements):
- Shared declarations: `compiler/Common/SemanticTypes.cs` and `compiler/Common/SemanticModel.cs`.
- Type-side add/remove and destruction: `compiler/Semantics/CanonicalTypes.cs`.
- Scope constructor and destruction: `compiler/Semantics/SemanticModel.cs`.

In the original C# implementation, the constructor takes the owning type, registers with analysis, then attaches to the type; failure destroys the partially constructed scope. That failure-unwind mechanism is historical, not a requirement to introduce fallible Lyric constructors. Add/remove maintain both ends. Type destruction destroys the scope; scope destruction clears its type backlink and analysis membership. Analysis also strongly owns the scope. Its existing relationship is drawn in Chapter 4 and is not repeated here; neither is scope ownership of symbols. This is not an ownership tree.

The figure draws the new edge once; the reverse reference is documented rather than drawn as a duplicate edge. The heavy solid line denotes strong ownership; the open head denotes one optional slot. See Chapter 0 for the full notation.

## Reproduction and evidence

From the repository root:

```sh
dot -Tsvg edition-2/book/figures/ch31-capabilities.dot -o edition-2/book/figures/ch31-capabilities.svg
```

The diagram covers only the type slot. The pointer probe exercises overlapping analyses, not every teardown order or allocation lifetime.
