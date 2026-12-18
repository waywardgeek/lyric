# Chapter 17 — expansion relationship inventory

Read the arrows from parent to child. Solid arrows own ordinary children. Each dashed arrow is a `refs` relationship; **the child type determines whether it retains**. The declaration symbol is ordinary. The cloned syntax node is counted.

| Figure ID | Parent endpoint | Child endpoint | Relationship |
| --- | --- | --- | --- |
| `analysis-expansions` | SemanticAnalysis.expansions | GeneratorExpansion.analysis | LinkedList owns |
| `producer-uses` | SemanticSymbol.expansions | GeneratorExpansion.producer | LinkedList owns |
| `site-expansion` | SyntaxNode.expansion | GeneratorExpansion.site | OneToOne refs: nonowning |
| `expansion-scopes` | GeneratorExpansion.owned_scopes | SemanticScope.expansion | DoublyLinkedList owns |
| `scope-symbols` | SemanticScope.symbols | SemanticSymbol.scope | HashIndex owns |
| `expansion-declaration` | GeneratorExpansion.declaration | SemanticSymbol.expansion | OneToOne refs: borrows |
| `declaration-syntax` | SemanticSymbol.declaration | SyntaxNode.declared_symbol | TailLinked refs: retains |

The private declaration scope owns the fresh symbol by name. Following the direct link from the expansion saves a lookup without adding an owner. The symbol holds the cloned root, so the expansion needs no separate link to keep the syntax alive.

Retiring the analysis or producer retires the expansion, detaches its remaining links and destroys its scopes. Losing a draft site clears its link only; discard the damaged analysis before further checking. If a test keeps the cloned root alive, check that its declaration backlink has cleared. Never inspect the retired symbol. After publication retire the analysis as a unit.

See `src/common/generics.ly` and `src/common/scopes.ly`. The drawing omits shared analysis-to-scope ownership, lexical lookup and IR links. Built-in array iteration creates no expansion.

Regenerate from `edition-2`:

```sh
dot -Tsvg book/figures/ch16-expansions.dot -o book/figures/ch16-expansions.svg
```
