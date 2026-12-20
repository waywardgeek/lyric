package compiler
import "common"

func LifetimeEffect.LifetimeEffect(self, function: SemanticSymbol, storage_root: SemanticSymbol, depth: u64, cause: LifetimeCause) {
    self.cause = cause
    self.depth = depth
    function.storage_effects.prepend(self)
    storage_root.lifetime_effects.prepend(self)
}

func LifetimeRequirement.LifetimeRequirement(self, effect: LifetimeEffect,
    parameter: SemanticSymbol, depth: u64) {
    self.depth = depth
    effect.requirements.prepend(self)
    parameter.lifetime_requirements.prepend(self)
}

func lifetime_schedule(function: SemanticSymbol) {
    if function.lifetime_pending.parent != null {
        return
    }
    let analysis = function.scope.parent!.analysis.parent!
    analysis.lifetime_pending.append(function)
}

// Multiple calls from one caller coalesce through its pending membership.
func lifetime_schedule_callers(function: SemanticSymbol) {
    // A class owns its destruction body. Its consumers include implicit
    // releases with no Call node, but not expressions that merely allocate.
    if function.kind is SymbolKind.Class {
        var dependent = function.lifetime_effects.first
        while dependent != null {
            let effect: LifetimeEffect = dependent!
            if effect.cause is Destruction {
                lifetime_schedule(effect.function.parent!)
            }
            dependent = effect.storage_root.next
        }
        return
    }
    // A suspended caller can observe a later-discovered sibling effect.
    let body = function.ir_body.child
    if body != null && body!.fiber_program.parent != null {
        let analysis = body!.fiber_program.parent!.analysis.parent!
        let pause = analysis.global_scope.child!.symbols.get(`cooperate`)!
        for site in pause.ir_users() {
            lifetime_schedule(site.function.parent!.declaration.parent!)
        }
    }
    // IR calls are authoritative even after a redirect. No source caller list.
    var current = function.ir_users.first
    while current != null {
        let call: IrNode = current!
        lifetime_schedule(call.function.parent!.declaration.parent!)
        current = call.symbol.next
    }
}

// A formal belongs to one function. A field, global or class can occur in many
// functions, so look for those facts on the exporting body instead.
func lifetime_effect(function: SemanticSymbol, storage_root: SemanticSymbol, depth: u64, cause: LifetimeCause) -> LifetimeEffect {
    let shared = storage_root.kind is Class || storage_root.kind is Field || storage_root.kind is Global
    var current = storage_root.lifetime_effects.first
    if shared { current = function.storage_effects.first }
    while current != null {
        let effect = current!
        if (effect.function.parent == function && effect.storage_root.parent == storage_root &&
            effect.depth == depth && same_cause(effect.cause, cause)) {
            return effect
        }
        if shared {
            current = effect.function.next
        } else {
            current = effect.storage_root.next
        }
    }
    let effect = LifetimeEffect(function, storage_root, depth, cause)
    lifetime_schedule_callers(function)
    return effect
}

// Bound both summary families by the root storage shape. The scalar leaf
// slot is a valid borrow; paths beyond it cannot occur in a typed call.
func lifetime_formal_path(parameter: SemanticSymbol, depth: u64) -> bool {
    var storage = parameter.semantic_type!
    var remaining = depth
    while remaining != 0u64 {
        if !(storage.kind is ScalarKind.Array) {
            return false
        }
        storage = storage.element.parent!
        remaining = remaining - 1u64
    }
    return true
}

func lifetime_require(effect: LifetimeEffect, parameter: SemanticSymbol, depth: u64) -> bool {
    if !lifetime_formal_path(parameter, depth) {
        return false
    }
    var current = effect.requirements.first
    while current != null {
        let requirement = current!
        if requirement.parameter.parent == parameter && requirement.depth == depth {
            return false
        }
        current = requirement.effect.next
    }
    LifetimeRequirement(effect, parameter, depth)
    lifetime_schedule_callers(effect.function.parent!)
    return true
}

func same_cause(left: LifetimeCause, right: LifetimeCause) -> bool {
    match left {
        Payload => { return right is Payload }
        Growth => { return right is Growth }
        Destruction => { return right is Destruction }
    }
}
