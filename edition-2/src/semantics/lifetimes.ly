package compiler
import "common"

func LifetimeEffect.LifetimeEffect(self, function: SemanticSymbol, storage_root: SemanticSymbol, depth: u64) {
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
    if function.lifetime_pending.get_parent() != null {
        return
    }
    let analysis = function.scope.get_parent()!.analysis.get_parent()!
    analysis.lifetime_pending.append(function)
}

// Multiple calls from one caller coalesce through its pending membership.
func lifetime_schedule_callers(function: SemanticSymbol) {
    // IR calls are authoritative even after a redirect. No source caller list.
    var current = function.ir_users.get_first()
    while current != null {
        let call: IrNode = current!
        lifetime_schedule(call.function.get_parent()!.declaration.get_parent()!)
        current = call.symbol.get_next()
    }
}

// Both prerequisites own this fact. A field can have different effects in each
// function, while repeated observations of the same triple allocate nothing.
func lifetime_effect(function: SemanticSymbol, storage_root: SemanticSymbol, depth: u64) -> LifetimeEffect {
    var current = function.storage_effects.get_first()
    while current != null {
        let effect = current!
        if effect.storage_root.get_parent() == storage_root && effect.depth == depth {
            return effect
        }
        current = effect.function.get_next()
    }
    let effect = LifetimeEffect(function, storage_root, depth)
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
        storage = storage.element.get_parent()!
        remaining = remaining - 1u64
    }
    return true
}

func lifetime_require(effect: LifetimeEffect, parameter: SemanticSymbol, depth: u64) -> bool {
    if !lifetime_formal_path(parameter, depth) {
        return false
    }
    var current = effect.requirements.get_first()
    while current != null {
        let requirement = current!
        if requirement.parameter.get_parent() == parameter && requirement.depth == depth {
            return false
        }
        current = requirement.effect.get_next()
    }
    LifetimeRequirement(effect, parameter, depth)
    lifetime_schedule_callers(effect.function.get_parent()!)
    return true
}
