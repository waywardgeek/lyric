# Chapter 8 - Execution, meaning and ownership

The drawings show roles, not physical layout. Solid arrows own, dashed arrows
navigate without owning. The bold diamond arrow is a counted field.

## Execution

- SemanticAnalysis owns IrProgram. The program and the actual declaration symbol
  own each IrFunction. Predeclare these bodies before resolving recursive calls.
- IrFunction owns its IrNode arena, including detached drafts. Body selects the
  root; ordered children navigate to their parent. Break and Continue target a
  loop; the loop can enumerate its transfers. These links do not own nodes.
- A consumer owns its ordered IrOperand occurrences. Each occurrence has one
  consumer backlink and at most one definition. The producer enumerates uses.
  Removing a producer clears definitions, not positions. A missing required
  definition prevents publication. Removing a consumer removes its uses from
  producers. Never infer execution order from the arena.

## Temporary links during lifetime checking

Neither list owns an instruction. The function arena remains the owner.

- `IrFunction.captures` links candidate Borrow and SelectIndex nodes back
  through `tracking_function`. Save and restore branch facts on this list.
  Drain it from the front on every exit, so a singly linked list suffices.
- `IrNode.selections` links valid interior addresses to `storage_root`.
  Invalidation removes individual selections, so use doubly linked membership.
  A stale address leaves this list but stays on the function’s list: a sibling
  arm may need to restore its validity and reattach it to the root.

## Meaning

- IrNode reaches its selected SemanticSymbol and permanent SemanticType by
  maintained navigation. Neither relationship owns the instruction. Retire
  derived execution before changing its semantic prerequisites.
- The optional origin field retains a counted SyntaxNode. Find the SourceFile
  through the enclosing function declaration, not the symbol selected by a call.
  Keep accepted syntax stable while analysis lives. Immutable literal payloads
  and serialization labels are values, not independently owned compiler objects.
