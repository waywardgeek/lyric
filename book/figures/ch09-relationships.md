# Chapter 9 - Classes and generated execution

Extend [the IR foundation](ch08-relationships.md). Solid arrows own and dashed
arrows navigate. Different boxes for declarations and occurrences show roles,
not subclasses.

- The permanent canonical table indexes nominal SemanticType identities. Class
  syntax remembers the permanent identity. The live SemanticSymbol and type
  navigate via nominal_type and class_symbol. Detaching a symbol does not delete
  a type. Counted SemanticFact values can use permanent identities safely.
- The analysis and class symbol own a member scope. Its symbol index owns fields
  and methods. A member occurrence and its resolved member symbol jointly own
  the IdentifierBinding. Method parameters have lexical access to globals, not
  to unqualified field names. The finalizer role does not own the method.
- A class symbol and IrProgram own the generated destruction IrFunction. Its
  unnamed receiver is not a source declaration. Call the hook before selecting
  owned fields in reverse declaration order. Reclaim only after cleanup.
- Storage effects depend on a function and storage root; class effects depend on
  a function and class. Allocation and destruction are separate causes. Neither
  runtime reclamation nor a holder release destroys compiler IR nodes.

## Following a release

```text
caller declaration ──storage_effects──► LifetimeEffect ◄──lifetime_effects── class C
                                          │ Destruction
                                          └──requirements──► LifetimeRequirement
                                                               ▲
used formal ────────────────────────lifetime_requirements──────┘
```

Both incoming edges at each fact own it. For growth the class stays the same
but the cause and its requirements change. For payload mutation the right
owner is a formal or field. The call dependency runs the other way: when the
hook summary grows, its IR caller (the generated destruction body) must be
revisited. When that body's summary grows, follow `C.lifetime_effects` to
exporters of destruction, including callers whose only release is implicit.
The pending queue owns none of those declarations.
