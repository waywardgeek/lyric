# Chapter 11 — specialization relationships

Read each solid arrow as ownership, each dashed arrow by its label (ordinary navigation or counted retention), and each dotted arrow as an argument value. A slash separates the parent role from its maintained reverse role. An ownership arrow need not be the only path to a child.

## Template and concrete callable ownership

`SemanticAnalysis.instances / GenericSpecialization.discovery` owns instances in first-discovery order. `SemanticSymbol.instances / GenericSpecialization.template` also owns them, indexed within one template by ordered type identities. These are different collections: a new instance goes into both, and a cache hit adds to neither.

`GenericSpecialization.owned_scopes / SemanticScope.instance` includes a private declaration scope. Its `symbols / scope` index owns the concrete function. `GenericSpecialization.callable / SemanticSymbol.specialization` supplies direct navigation only. The template remains the public lookup result even in a recursive call. The function also joins the original source’s `body_owners` list for provenance.

## Ordered bindings and canonical dependencies

`arguments` owns a copy of the ordered sequence, not the permanent identities it contains. The first two positions in the example are distinct occurrences of the same type. Their identity cannot retire, so no reverse retirement list is needed. The stored hash is valid only while the entire key is fixed.

## Independent checked bodies and scope lifetimes

The function retains a fresh declaration through `declaration / declared_symbol`. Each counted syntax parent retains its children, not vice versa. The original parsed root never adopts the copy. A retained copy can outlive a symbol; its byte offsets alone do not keep the source text alive.

The analysis owns every scope through `scopes / analysis`. An instance additionally owns its binder scope, function scope and lexical descendants. The private declaration scope is not the lexical parent: look up names from the parameter scope through the binder scope to globals. The lexical links are nonowning.

## Retirement order

The analysis and specialization finalizers remove a present IR program before generated teardown. Retiring a template retires its instances. Generated code detaches the co-owners, destroys owned scopes and symbols, and releases counted declarations. Reacquire through surviving parents; never dereference a saved ordinary handle after such a cascade. Do not dismantle an individual scope or mutate a published copy as an editing API. Recheck a fresh analysis before publishing a replacement.
