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
