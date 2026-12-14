# Chapter 12 — participant and nullable relationships

Historical Edition 1 prerequisite source: `5947bed06e8327b0e3c0c079c14508847be0f84f`. The declaration and lifecycle references below describe that source; they are not fresh verification of an Edition 2 implementation.

Heavy solid arrows: strong ownership; deleting the parent destroys its children. Thin dashed arrows: non-owning links; deleting the holder does not destroy the target. Gray dotted arrows: stored value data. Purple dashed arrows: dependencies retired when their declaration is destroyed. Open arrowhead: one slot, possibly absent; filled arrowhead: potentially many. Back-references are maintained but not drawn twice.

Each new relationship appears once. Existing source, analysis, scope and canonical ownership remains in force:
[source-owned syntax](ch03-common.svg), [scopes and symbols](ch04-common.svg), and the canonical dependencies introduced in Chapters 4 and 7–10.

SemanticSymbol serves distinct interface-template, concrete-class and contributed-member roles in these views.
A lookup namespace is a symbol with a member scope, not a runtime wrapper. ParticipantBinding position and label are value data.

## Application ownership

- **analysis-multiclass**: `SemanticAnalysis.MultiClassInstantiations` → `MultiClassInstantiation`; strong.
  Reverse: `MultiClassInstantiation.Analysis`. Analysis and template co-own each application; retirement removes both memberships.
- **template-multiclass**: `SemanticSymbol.MultiClassInstantiations` → `MultiClassInstantiation`; strong.
  Reverse: `MultiClassInstantiation.Template`. The interface declaration owns applications of its body; retiring it retires them.

## Generated material

- **multiclass-syntax**: `MultiClassInstantiation.Nodes` → `SyntaxNode`; strong.
  Reverse: `SyntaxNode.MultiClass`. Copied syntax is also source-owned under the earlier source relationship; teardown clears facts before endpoint identities.
- **multiclass-contributions**: `MultiClassInstantiation.Contributions` → `SemanticSymbol`; strong.
  Reverse: `SemanticSymbol.MultiClass`. Physical members and lookup namespaces are also scope-owned. Published contributions are never removed individually.
- **multiclass-scopes**: `MultiClassInstantiation.Scopes` → `SemanticScope`; strong.
  Reverse: `SemanticScope.MultiClass`. Analysis remains a strong co-owner. Template lexical ancestry is the existing non-owning scope relationship.

## Participant occurrences and class dependencies

- **multiclass-participants**: `MultiClassInstantiation.Participants` → `ParticipantBinding`; strong.
  Reverse: `ParticipantBinding.Instantiation`. Each endpoint occurrence has its own identity even when concrete classes repeat.
- **participant-classes**: `SemanticSymbol.ParticipantBindings` → `ParticipantBinding`; dependency.
  Reverse: `ParticipantBinding.ConcreteClass`. Endpoints navigate to concrete classes without owning them. Both live within one frozen analysis.

## Declared and expression value views

- **participant-symbol-views**: `ParticipantBinding.ViewSymbols` → `SemanticSymbol`; weak.
  Reverse: `SemanticSymbol.ParticipantView`. A symbol view can name this endpoint nominal type or its nullable wrapper; retirement clears the view without destroying the symbol.
- **participant-fact-views**: `ParticipantBinding.ViewFacts` → `SemanticFact`; weak.
  Reverse: `SemanticFact.ParticipantView`. Expression lookup identity is separate from canonical type and does not authorize nullable dereference.

## Member contribution role

- **participant-members**: `ParticipantBinding.Members` → `SemanticSymbol`; weak.
  Reverse: `SemanticSymbol.ContributingParticipant`. The contributor identifies where a member was declared, not the participant view of its result. Strong contribution ownership is drawn separately.

## Nullable type dependencies

- **nullable-dependents**: `SemanticType.NullableUses` → `SemanticType`; dependency.
  Reverse: `SemanticType.Element`. The permanent class type links to its wrappers. Check the wrapper kind to distinguish an array from a nullable handle.

## Retirement

A completed analysis has no individual declaration deletion operation. Stop its readers and retire the whole analysis. Generated teardown detaches reciprocal links and destroys owned children. Neither the permanent canonical identities nor the source text belongs to an application.

These are compiler-model lifetimes. They do not supply runtime relationship-aware teardown to Chapter 12 programs.
