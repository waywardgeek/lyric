# Chapter 7 — diagram relationships

Dashed arrows denote maintained `refs` navigation, not destruction cascades.
Labels and line style carry the meaning independently of color. Both participant
classes in this figure are create-only permanent identities; analysis teardown
does not reclaim them. Reverse endpoints are maintained, not drawn twice.

## Canonical array identity

- `CanonicalTypes.entries` / `SemanticType.table`: a `HashIndex` keyed by the complete
  `TypeKey` (kind plus permanent element identity for arrays). Lookup occurs before
  constructing a new permanent type; equality compares the complete key despite
  hash collisions.
- `SemanticType.arrays` / `SemanticType.element`: a `LinkedList` `refs` relationship
  from an element type to canonical array types that use it. This provides real
  element navigation, not a second cache or per-analysis ownership hierarchy.

The process constructs one canonical table. Compilations reach it through the
existing relationship. Facts hold permanent type handles, not ordinary symbol
handles. These relationships do not retire types when an analysis or compilation
ends. Permanence does not mean resizable internal storage is stable; this diagram
claims identity lifetime only.

The chapter's lifetime-analysis relationships are described in the chapter and
`src/common/lifetimes.ly`; they are not represented by this focused type figure.
