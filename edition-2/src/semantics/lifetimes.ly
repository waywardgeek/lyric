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

func LifetimeClassEffect.LifetimeClassEffect(self, function: SemanticSymbol,
    object_class: SemanticSymbol) {
    self.allocates = false
    self.destroys = false
    function.class_effects.prepend(self)
    object_class.class_dependents.prepend(self)
}

func lifetime_class_effect(function: SemanticSymbol, object_class: SemanticSymbol,
    allocates: bool, destroys: bool) -> LifetimeClassEffect {
    var found: LifetimeClassEffect? = null
    var current = function.class_effects.get_first()
    while current != null {
        let effect = current!
        if effect.object_class.get_parent()! == object_class {
            found = effect
            break
        }
        current = effect.function.get_next()
    }
    if found == null {
        found = LifetimeClassEffect(function, object_class)
    }
    let effect = found!
    let changed = (allocates && !effect.allocates) || (destroys && !effect.destroys)
    effect.allocates = effect.allocates || allocates
    effect.destroys = effect.destroys || destroys
    if changed {
        lifetime_schedule_callers(function)
    }
    return effect
}

func LifetimeClassRequirement.LifetimeClassRequirement(self,
    effect: LifetimeClassEffect, parameter: SemanticSymbol, depth: u64) {
    self.depth = depth
    self.allocation_before_use = false
    self.destruction_before_use = false
    effect.requirements.prepend(self)
    parameter.class_requirements.prepend(self)
}

func lifetime_class_require(effect: LifetimeClassEffect, parameter: SemanticSymbol,
    depth: u64, allocation: bool, destruction: bool) -> bool {
    if (!allocation && !destruction) || !lifetime_formal_path(parameter, depth) {
        return false
    }
    var found: LifetimeClassRequirement? = null
    var current = effect.requirements.get_first()
    while current != null {
        let requirement = current!
        if requirement.parameter.get_parent() == parameter && requirement.depth == depth {
            found = requirement
            break
        }
        current = requirement.effect.get_next()
    }
    if found == null {
        found = LifetimeClassRequirement(effect, parameter, depth)
    }
    let requirement = found!
    let changed = ((allocation && !requirement.allocation_before_use) ||
        (destruction && !requirement.destruction_before_use))
    requirement.allocation_before_use = requirement.allocation_before_use || allocation
    requirement.destruction_before_use = requirement.destruction_before_use || destruction
    if changed {
        lifetime_schedule_callers(effect.function.get_parent()!)
    }
    return changed
}

func lifetime_schedule(function: SemanticSymbol) {
    if function.lifetime_pending.get_parent() != null {
        return
    }
    let analysis = function.scope.get_parent()!.analysis.get_parent()!
    analysis.lifetime_pending.append(function)
}

// Attach caller navigation while lexical scope is already known. No duplicate
// call-edge object or counted syntax traversal is needed during propagation.
func lifetime_call(binding: IdentifierBinding, scope: SemanticScope) {
    var current: SemanticScope? = scope
    while current != null {
        let lexical = current!
        let function = lexical.function.get_parent()
        if function != null {
            function!.call_bindings.prepend(binding)
            return
        }
        current = lexical.lexical_parent.get_parent()
    }
}

// Multiple calls from one caller coalesce through its pending membership.
func lifetime_schedule_callers(function: SemanticSymbol) {
    // Once lowered, the actual calls (including redirects) are authoritative.
    if function.ir_body.get_child() != null {
        var current = function.ir_users.get_first()
        while current != null {
            let call: IrNode = current!
            lifetime_schedule(call.function.get_parent()!.declaration.get_parent()!)
            current = call.symbol.get_next()
        }
        return
    }
    var use = function.uses.get_first()
    while use != null {
        let binding = use!
        let caller = binding.caller.get_parent()
        if caller != null {
            lifetime_schedule(caller!)
        }
        use = binding.symbol.get_next()
    }

    // Implicit releases have no source call binding. Their existing class-effect
    // relationship records the dependency on this class's final hook instead.
    // Allocation alone does not execute that hook and must not be rescheduled.
    let owner = function.finalizer_owner.get_parent()
    if owner != null {
        var dependent = owner!.class_dependents.get_first()
        while dependent != null {
            if dependent!.destroys {
                lifetime_schedule(dependent!.function.get_parent()!)
            }
            dependent = dependent!.object_class.get_next()
        }
    }
}

func lifetime_call_root(call: const ref SyntaxNode, function: SemanticSymbol, storage_root: SemanticSymbol) -> SyntaxNode? {
    if storage_root.kind is SymbolKind.Field {
        return storage_root.declaration.get_child()
    }
    return semantic_call_argument(const ref call, function, storage_root)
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

// Fixed-target aliases and ordinary aggregate borrows share their initializer's
// storage. Walk that existing syntax instead of constructing a second path graph.
// Checked local visibility rules exclude cycles through self-initializers.
func lifetime_storage_root(source: SourceFile, node: const ref SyntaxNode, depth: ref u64) -> SyntaxNode {
    depth = 0
    var current: SyntaxNode = node
    while true {
        current = semantic_acquired_node(source, current)
        if current.kind is SyntaxKind.Index {
            depth = depth + 1
            current = current.children.get_first()!
            continue
        }
        if current.kind is SyntaxKind.Member {
            // Repeated field selections share a conservative declaration root.
            let field = current.binding.get_child()!.symbol.get_parent()!
            current = field.declaration.get_child()!
            break
        }
        if !(current.kind is SyntaxKind.Name) {
            break
        }
        let symbol = current.binding.get_child()!.symbol.get_parent()!
        let declaration = symbol.declaration.get_child()!
        if !(symbol.kind is SymbolKind.Local) {
            current = declaration
            break
        }
        let borrowed = (!(symbol.acquisition is Acquisition.Value) ||
            (symbol.semantic_type!.kind is ScalarKind.Array && !symbol.owns_array))
        if !borrowed {
            current = declaration
            break
        }
        // Every checked borrowed local has an initializer. The last child is
        // that expression; annotations and the binding pattern precede it.
        current = declaration.children.get_last()!
    }
    return current
}

// Export only caller-visible array storage. Fresh expressions and owning locals
// are private roots. The declared type bounds depths even through recursive calls.
func lifetime_export_mutation(source: SourceFile, function: SemanticSymbol, selected: const ref SyntaxNode,
    additional_depth: u64) {
    var depth = 0u64
    let root = lifetime_storage_root(source, const ref selected, ref depth)
    let symbol = root.declared_symbol.get_parent()
    if symbol == null {
        return
    }
    let parameter = symbol!
    // Constructor self denotes fresh object storage. Initializing or changing
    // its payload does not replace the backing of already existing instances.
    // Other receivers and forwarded effects still describe external storage.
    if parameter.kind is SymbolKind.Field {
        var place: SyntaxNode = semantic_acquired_node(source, selected)
        while place.kind is SyntaxKind.Index {
            place = semantic_acquired_node(source, place.children.get_first()!)
        }
        if place.kind is SyntaxKind.Member {
            let receiver: SyntaxNode = place.children.get_first()!
            if semantic_self_constructor(receiver) == function { return }
        }
    }
    if !(parameter.kind is SymbolKind.Parameter) && !(parameter.kind is SymbolKind.Field) {
        return
    }
    var remaining = additional_depth + depth
    var storage = parameter.semantic_type!
    while remaining > 0 && storage.kind is ScalarKind.Array {
        storage = storage.element.get_parent()!
        remaining = remaining - 1
    }
    if remaining == 0 && storage.kind is ScalarKind.Array {
        lifetime_effect(function, parameter, additional_depth + depth)
    }
}

// Substitute each formal's exported depths onto the actual selected root.
// No temporary argument map or copied summary is needed: both lists are ordered.
func lifetime_call_effects(source: SourceFile, caller: SemanticSymbol,
    call: const ref SyntaxNode) {
    let callee: SyntaxNode = call.children.get_first()!
    // Intrinsic destruction exists even without a user finalizer binding.
    // The optional binding below imports the real hook's effects as usual.
    if call.fact!.object_operation is ObjectOperation.Destroy {
        let receiver: SyntaxNode = callee.children.get_first()!
        let object_class = receiver.fact!.semantic_type.class_symbol.get_child()!
        lifetime_class_effect(caller, object_class, false, true)
    }
    let binding = callee.binding.get_child()
    if binding == null {
        return
    }
    let function = binding!.symbol.get_parent()!
    // Allocation belongs to the constructor call, before its body executes.
    let constructed = semantic_constructor(function)
    if constructed != null {
        lifetime_class_effect(caller, constructed!, true, false)
    }
    var class_effect = function.class_effects.get_first()
    while class_effect != null {
        let effect = class_effect!
        lifetime_class_effect(caller, effect.object_class.get_parent()!,
            effect.allocates, effect.destroys)
        class_effect = effect.function.get_next()
    }
    // Visit exported effects directly. Formal roots substitute caller arguments;
    // field roots preserve declaration identity. No argument map is retained.
    var current = function.storage_effects.get_first()
    while current != null {
        let effect = current!
        let argument = lifetime_call_root(const ref call, function, effect.storage_root.get_parent()!)
        if argument != null {
            let actual: SyntaxNode = argument!
            lifetime_export_mutation(source, caller, const ref actual, effect.depth)
        }
        current = effect.function.get_next()
    }
}

// Root-bounded preorder reuses syntax navigation. Ordering is irrelevant ONLY
// for these possible-mutation summaries; ordered obligations need a separate pass.
func lifetime_function_effects(function: SemanticSymbol) {
    let source = function.declaring_source.get_parent()!
    let root: SyntaxNode = function.declaration.get_child()!
    var node: SyntaxNode = root
    while true {
        var erased = false
        if node.kind is SyntaxKind.Call && node.fact != null {
            let fact = node.fact!
            let callee: SyntaxNode = node.children.get_first()!
            if !(fact.array_operation is ArrayOperation.None) {
                let receiver: SyntaxNode = callee.children.get_first()!
                lifetime_export_mutation(source, function, const ref receiver, 0)
            } else if fact.object_operation is ObjectOperation.Destroy {
                // Hookless destruction has no function binding, but still
                // exports the class effect and any real finalizer dependency.
                lifetime_call_effects(source, function, const ref node)
            } else {
                let binding = callee.binding.get_child()
                if binding != null {
                    let called = binding!.symbol.get_parent()!
                    erased = source.sources.get_parent()!.unsafe_mode && called.builtin is BuiltinKind.Assert
                    if !erased {
                        lifetime_call_effects(source, function, const ref node)
                    }
                }
            }
        } else if node.kind is SyntaxKind.Assignment {
            let target: SyntaxNode = node.children.get_first()!
            if target.fact != null && target.fact!.semantic_type.kind is ScalarKind.Array {
                lifetime_export_mutation(source, function, const ref target, 0)
            }
        }
        let first: SyntaxNode? = node.children.get_first()
        if !erased && first != null {
            node = first!
            continue
        }
        while node != root && node.parent.get_next() == null {
            node = node.parent.get_parent()!
        }
        if node == root {
            break
        }
        node = node.parent.get_next()!
    }
}

func lifetime_discover_effects(analysis: SemanticAnalysis) {
    let compilation = analysis.compilation.get_parent()!
    var current_source = compilation.source_files.get_first()
    while current_source != null {
        let source = current_source!
        var current = source.semantic_functions.get_first()
        while current != null {
            let function = current!
            lifetime_schedule(function)
            current = function.declaring_source.get_next()
        }
        current_source = source.sources.get_next()
    }
    // Remove before processing so direct or mutual recursion can requeue us.
    while analysis.lifetime_pending.get_first() != null {
        let function = analysis.lifetime_pending.get_first()!
        analysis.lifetime_pending.remove(function)
        lifetime_function_effects(function)
    }
}

// Releasing an occupied counted holder can run its finalizer. Field effects
// have concrete roots; the self parameter is a class handle, not array storage.
func lifetime_release_effects(function: SemanticSymbol, object_class: SemanticSymbol) {
    lifetime_class_effect(function, object_class, false, true)
    let hook = object_class.finalizer.get_child()
    if hook == null { return }
    var storage = hook!.storage_effects.get_first()
    while storage != null {
        let effect = storage!
        let root = effect.storage_root.get_parent()!
        if root.kind is SymbolKind.Field {
            lifetime_effect(function, root, effect.depth)
        }
        storage = effect.function.get_next()
    }
    var current = hook!.class_effects.get_first()
    while current != null {
        let effect = current!
        lifetime_class_effect(function, effect.object_class.get_parent()!,
            effect.allocates, effect.destroys)
        current = effect.function.get_next()
    }
}
