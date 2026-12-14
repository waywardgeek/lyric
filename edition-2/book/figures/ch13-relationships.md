# Chapter 13 — diagram relationships

## Approved Lyric traversal adaptation

- **in-flight**: `IrFunction` → pending `IrNode` objects; nonowning, many.
  Each pending node records its function membership and predecessor/successor
  links. Complete relationship operations update both ends and neighboring links.
  Generated node destruction detaches pending membership; removing membership
  does not destroy the node. One active pass per function; fresh nodes wait until
  the next pass. Early exit drains memberships without destroying nodes.

The strong function-to-node ownership relationship is drawn only in Chapter 9.
`IrFunction.in_flight` in `src/common/ir.ly` is a second relationship,
not a second owner. Its three links cost space on every node even outside
optimization. In `src/ir/operations.ly`, dequeue before simplifying, then
fetch the first remaining node again: deleting the matching `Unref` may
have removed the instruction you would otherwise visit next.
