package compiler
alias std.relations as relations

// A storage effect depends on both its function and its root (formal or field).
// Both parents own the fact, so removing either prerequisite removes the summary.
// Depth zero names root storage; each index adds one depth. The fact records
// possible invalidation, independently of whether a later use exists.
class LifetimeEffect {
    depth: u64
    func LifetimeEffect(self, function: SemanticSymbol, storage_root: SemanticSymbol, depth: u64)
}
relation relations.LinkedList<SemanticSymbol:lifetime_effects, LifetimeEffect:storage_root> owns
relation relations.LinkedList<SemanticSymbol:storage_effects, LifetimeEffect:function> owns

// Directional requirement: the effect may precede use of this storage path on
// one execution path. Both prerequisites own the requirement; deleting either
// detaches it from the other through generated cleanup. No counted fact retains
// a destructible symbol, and no copied source spelling identifies a parameter.
class LifetimeRequirement {
    depth: u64
    func LifetimeRequirement(self, effect: LifetimeEffect, parameter: SemanticSymbol, depth: u64)
}
relation relations.LinkedList<LifetimeEffect:requirements, LifetimeRequirement:effect> owns
relation relations.LinkedList<SemanticSymbol:lifetime_requirements, LifetimeRequirement:parameter> owns

// Source navigation for queued functions; scope ownership is unchanged.
// Source functions and classes with generated destruction bodies both need
// source positions and coverage checks, even when nobody calls them.
relation relations.LinkedList<SourceFile:body_owners, SemanticSymbol:declaring_source> refs

// An intrusive pending membership is also the queued bit. Scheduling an already
// pending function is a no-op; removing it before analysis permits recursion to
// enqueue it again when genuinely new exported information reaches it.
relation relations.TailLinked<SemanticAnalysis:lifetime_pending, SemanticSymbol:lifetime_pending> refs

// Lookup before allocation. New effects/requirements schedule affected callers;
// observing an existing fact does not. The requirement result reports insertion.
func lifetime_effect(function: SemanticSymbol, storage_root: SemanticSymbol, depth: u64) -> LifetimeEffect
func lifetime_require(effect: LifetimeEffect, parameter: SemanticSymbol, depth: u64) -> bool
func lifetime_schedule(function: SemanticSymbol)
func lifetime_schedule_callers(function: SemanticSymbol)
