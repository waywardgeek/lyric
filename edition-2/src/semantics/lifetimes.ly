package compiler
import "common"

func LifetimeEffect.LifetimeEffect(self, parameter: SemanticSymbol, depth: u64) {
    self.depth = depth
    parameter.lifetime_effects.prepend(self)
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
    var use = function.uses.get_first()
    while use != null {
        let binding = use!
        let caller = binding.caller.get_parent()
        if caller != null {
            lifetime_schedule(caller!)
        }
        use = binding.symbol.get_next()
    }
}

func lifetime_effect(parameter: SemanticSymbol, depth: u64) -> LifetimeEffect {
    var current = parameter.lifetime_effects.get_first()
    while current != null {
        let effect = current!
        if effect.depth == depth {
            return effect
        }
        current = effect.parameter.get_next()
    }
    let effect = LifetimeEffect(parameter, depth)
    lifetime_schedule_callers(parameter.parameter_function.get_parent()!)
    return effect
}

func lifetime_require(effect: LifetimeEffect, parameter: SemanticSymbol, depth: u64) -> bool {
    // Bound the exported domain by the formal storage shape. The scalar leaf
    // slot is a valid borrow; paths beyond it cannot occur in a typed call.
    var storage = parameter.semantic_type!
    var remaining = depth
    while remaining != 0u64 {
        if !(storage.kind is ScalarKind.Array) {
            return false
        }
        storage = storage.element.get_parent()!
        remaining = remaining - 1u64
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
    let mutation_parameter = effect.parameter.get_parent()!
    lifetime_schedule_callers(mutation_parameter.parameter_function.get_parent()!)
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
func lifetime_export_mutation(source: SourceFile, selected: const ref SyntaxNode,
    additional_depth: u64) {
    var depth = 0u64
    let root = lifetime_storage_root(source, const ref selected, ref depth)
    let symbol = root.declared_symbol.get_parent()
    if symbol == null {
        return
    }
    let parameter = symbol!
    if !(parameter.kind is SymbolKind.Parameter) {
        return
    }
    var remaining = additional_depth + depth
    var storage = parameter.semantic_type!
    while remaining > 0 && storage.kind is ScalarKind.Array {
        storage = storage.element.get_parent()!
        remaining = remaining - 1
    }
    if remaining == 0 && storage.kind is ScalarKind.Array {
        lifetime_effect(parameter, additional_depth + depth)
    }
}

// Substitute each formal's exported depths onto the actual selected root.
// No temporary argument map or copied summary is needed: both lists are ordered.
func lifetime_call_effects(source: SourceFile, call: const ref SyntaxNode) {
    let callee: SyntaxNode = call.children.get_first()!
    let binding = callee.binding.get_child()
    if binding == null {
        return
    }
    let function = binding!.symbol.get_parent()!
    var parameter = function.parameters.get_first()
    var argument: SyntaxNode? = callee.parent.get_next()
    while parameter != null && argument != null {
        let formal = parameter!
        let actual: SyntaxNode = argument!
        var current = formal.lifetime_effects.get_first()
        while current != null {
            let effect = current!
            lifetime_export_mutation(source, const ref actual, effect.depth)
            current = effect.parameter.get_next()
        }
        parameter = formal.parameter_function.get_next()
        argument = actual.parent.get_next()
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
                lifetime_export_mutation(source, const ref receiver, 0)
            } else {
                let binding = callee.binding.get_child()
                if binding != null {
                    let called = binding!.symbol.get_parent()!
                    erased = source.sources.get_parent()!.unsafe_mode && called.builtin is BuiltinKind.Assert
                    if !erased {
                        lifetime_call_effects(source, const ref node)
                    }
                }
            }
        } else if node.kind is SyntaxKind.Assignment {
            let target: SyntaxNode = node.children.get_first()!
            if target.fact != null && target.fact!.semantic_type.kind is ScalarKind.Array {
                lifetime_export_mutation(source, const ref target, 0)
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
