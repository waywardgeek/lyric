package compiler
alias std.relations as relations

// Exported lifetime facts belong to formal storage, not copied flow-state sets.
// Depth zero names the parameter's storage; each index adds one depth. A fact
// records possible invalidation, independently of whether a later use exists.
class LifetimeEffect {
    depth: u64
    func LifetimeEffect(self, parameter: SemanticSymbol, depth: u64)
}
relation relations.LinkedList<SemanticSymbol:lifetime_effects, LifetimeEffect:parameter> owns

// Directional requirement: the effect may precede use of this formal path on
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
relation relations.LinkedList<SourceFile:semantic_functions, SemanticSymbol:declaring_source> refs

// Discover possible parameter-storage mutations after all bodies are checked.
// Changes schedule only dependent callers; this does not yet validate uses.
func lifetime_discover_effects(analysis: SemanticAnalysis)
// Check ordered local selection uses after mutation summaries converge. Always
// releases touched scratch memberships before returning success or failure.
func lifetime_check_borrows(analysis: SemanticAnalysis) -> Result<unit>

// An intrusive pending membership is also the queued bit. Scheduling an already
// pending function is a no-op; removing it before analysis permits recursion to
// enqueue it again when genuinely new exported information reaches it.
relation relations.TailLinked<SemanticAnalysis:lifetime_pending, SemanticSymbol:lifetime_pending> refs

// Lookup before allocation. New effects/requirements schedule affected callers;
// observing an existing fact does not. The requirement result reports insertion.
func lifetime_effect(parameter: SemanticSymbol, depth: u64) -> LifetimeEffect
func lifetime_require(effect: LifetimeEffect, parameter: SemanticSymbol, depth: u64) -> bool
func lifetime_schedule(function: SemanticSymbol)
func lifetime_schedule_callers(function: SemanticSymbol)

// Existing resolved call bindings also navigate to the enclosing caller. This
// is nonowning navigation; identifier and callee remain the owning parents.
relation relations.LinkedList<SemanticSymbol:call_bindings, IdentifierBinding:caller> refs
func lifetime_call(binding: IdentifierBinding, scope: SemanticScope)

// Resolve checked storage to an existing declaration or fresh expression root.
// Indexing adds to depth, which is reset on entry. Fixed borrowed locals follow
// their initializer; parameters remain formal roots. This computes provenance,
// not validity: following an old alias must never revive invalidated storage.
// No path object is allocated and no ordinary handle is stored in a value fact.
func lifetime_storage_root(source: SourceFile, node: const ref SyntaxNode, depth: ref u64) -> SyntaxNode

// Plain branch values, not model objects or copies of a borrow-state collection.
struct LifetimeBranchFrame {
    incoming_invalid: bool
    then_invalid: bool
}
enum LifetimeBranchStep { Begin; Else; Finish }

// Value-only fixed-point state for one enclosing loop. Header flags grow by
// union; each traversal may kill the current flag when it acquires fresh storage.
// Break exits do not feed the header, and body state is not a normal exit.
struct LifetimeLoopFrame {
    incoming_invalid: bool
    header_invalid: bool
    normal_invalid: bool
    break_invalid: bool
    changed: bool
}
enum LifetimeLoopStep { Begin; Condition; Backedge; Break; Repeat; Finish; Abort }

// Operate on the innermost loop. Repeat restores its header and returns whether
// any borrow gained header invalidation since the previous repeat. Finish joins
// condition-false and break exits; Abort restores entry. Both pop the frame.
func lifetime_loop(analysis: SemanticAnalysis, step: LifetimeLoopStep) -> bool

// Membership means pending scratch cleanup, independently of invalidation.
// Syntax nodes are counted: membership retains once; the syntax tree remains
// their normal holder. Detachment never destroys an ordinary semantic symbol.
relation relations.LinkedList<SemanticAnalysis:lifetime_touched, SyntaxNode:lifetime_analysis> refs

// Enroll once during preparation, before any branch frames are opened. Membership
// is fixed during traversal. Repeated enrollment leaves existing state intact.
func lifetime_track(analysis: SemanticAnalysis, node: const ref SyntaxNode)
// Save/restore/join invalidation flags. Both arms begin with the same incoming
// state. Only continuing arms contribute; neither continuing restores entry.
func lifetime_branch(analysis: SemanticAnalysis, step: LifetimeBranchStep,
    then_continues: bool, else_continues: bool)
// Clear every enrolled node on success or error, including unbalanced frames.
// Detach first and reread the surviving analysis list, never a saved successor.
func lifetime_clear(analysis: SemanticAnalysis)
