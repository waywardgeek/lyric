# Chapter 15 relationship companion

This chapter adds tagged-type kinds and broadens existing relationships. It does
not add a persistent enum registry, alternative registry, pattern tree, or pending
storage-validation list. Consequently it introduces no new relationship arrows.
Earlier figures remain the record of where each relationship was introduced;
the field-name changes below are explicit cross-references, not duplicate figures.

## Canonical components: Chapter 10

Follow `components` from a tuple or union to an occurrence. Its `container`
points back; its `target` points to the component type. Follow `component_uses`
from that type to find its occurrences. Both relationships are `refs` between
create-only objects. The array position supplies the index. Tuple identity uses
that order; union identity uses membership, not order.

In contrast, the nominal type’s `class_symbol` and the declaration’s
`nominal_type` form a live one-to-one relationship. Generated teardown detaches
it when the analysis retires. No component occurrence needs to change.

## Concrete declarations: Chapter 11

Follow `GenericSpecialization.owned_scopes` to the private declaration scope.
The scope owns the concrete symbol. `GenericSpecialization.declaration` ↔
`SemanticSymbol.specialization` is a one-to-one `refs` shortcut, not another
owner. The template index and the analysis discovery list both own the instance.
Generated teardown removes both memberships and detaches the shortcut.

The earlier figure’s concrete callable is now a concrete declaration of the
template’s kind. Filter callable enumeration so an enum never enters function
lowering. There is still only one specialization cache.

## Variant declarations: existing symbol/scope relationships

An enum declaration owns its member scope. That scope owns variant declarations.
Each variant owns its member scope, which owns the actual payload field symbols.
These use the already introduced declaration/member-scope and scope/symbol
relationships. Walk the declaration’s syntax children in order, counting only
`Variant` nodes. `semantic_variant_tag` compares each child’s `declared_symbol`
with the selected symbol. Type parameters never get tags.

Enum pattern and construction facts refer to actual variant or field symbols
through existing fact/symbol relationships. Tagged IR does the same through its
existing symbol link. Union IR instead uses its existing canonical type link and
integer literal index. New operation kinds add no persistent edges.

## Direct pattern syntax: no new persistent edges

The match-only implementation uses original syntax nodes directly. The earlier transient conditional-pattern view was removed; it never introduced persistent model relationships.

## Source audit and limits

The original C# construction draft was checked against `Common/GenericSpecialization.cs`,
`Common/SemanticTypes.cs`, `Common/SemanticModel.cs`, `Common/IR.cs`,
`Semantics/GenericSpecialization.cs`,
`Semantics/EnumModel.cs`, and `Semantics/UnionTypes.cs`, with existing Chapter 10
and 11 inventories consulted for duplicate-edge avoidance. This is an author
source mapping, not an independent structural review or rendered-page inspection.
Historical figure manifests have not been refreshed or relabeled as current
verification receipts. Before chapter publication, verify the book's rendered
cross-references and class-guide placement at reading size.
