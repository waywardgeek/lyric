# Chapter 8 relationships

CanonicalTypes and SemanticType are create-only process identities. The canonical
HashIndex indexes types; it is not an analysis-owned reclamation list. Class
syntax preserves its nominal identity across reanalysis. A nonowning two-ended
class-symbol relationship detaches when an analysis is destroyed; permanent types
retain neither symbols nor syntax.

The ordinary class symbol owns its member scope, which owns fields and methods.
Resolved member occurrences use IdentifierBinding, owned by occurrence and symbol.
Counted SemanticFact values hold permanent type/value information, not symbols.
The finalizer is a role on an existing scope-owned method, not a new lifetime owner.

Storage and class effects are durable facts owned by their function and affected
root/class. Ordered requirements are owned by effect and used parameter. Existing
call bindings navigate to callers; an intrusive TailLinked pending relationship
schedules changed dependents. Direct syntax scratch and plain branch/loop frames
replace the reference's per-expression lifetime graph. Touched membership records
cleanup responsibility, not storage ownership or counted occupancy.

The diagram shows the nominal/member relationships; the lifetime declarations in
Common separately document effect ownership and unconditional scratch teardown.
