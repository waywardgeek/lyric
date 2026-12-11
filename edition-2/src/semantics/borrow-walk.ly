// Ordered borrow checking walks the existing syntax tree, never an event graph.
// Numeric traversal phases live on nodes only during this pass. Branch/loop
// frames hold plain boolean flow values; the touched membership guarantees reset.
package compiler
import "common"

// Only borrowed formal storage participates in cross-parameter aliasing.
// Ordinary scalar parameters are independent values, unlike array descriptors.
func borrow_formal(root: const ref SyntaxNode) -> SemanticSymbol? {
    let symbol = root.declared_symbol.get_parent()
    if symbol == null {
        return null
    }
    let parameter = symbol!
    if parameter.kind is SymbolKind.Field { return parameter }
    if !(parameter.kind is SymbolKind.Parameter) {
        return null
    }
    if (parameter.acquisition is Acquisition.Value &&
        !(parameter.semantic_type!.kind is ScalarKind.Array)) {
        return null
    }
    return parameter
}

// Resolve a holder's class through checked value data or its declaration.
// No symbol handle is copied into a counted fact or an auxiliary registry.
func borrow_object_class(node: const ref SyntaxNode) -> SemanticSymbol? {
    var semantic_type: SemanticType? = null
    if node.kind is SyntaxKind.Binding || node.kind is SyntaxKind.Parameter {
        let declared = node.declared_symbol.get_parent()
        if declared != null {
            semantic_type = declared!.semantic_type
        }
    } else if node.fact != null {
        semantic_type = node.fact!.semantic_type
    }
    // Arrays copy handles, not their referents. The same nominal death history
    // therefore applies through nested array storage, independently of backing.
    while semantic_type != null && semantic_type!.kind is ScalarKind.Array {
        semantic_type = semantic_type!.element.get_parent()
    }
    if semantic_type == null || !(semantic_type!.kind is ScalarKind.Class) {
        return null
    }
    return semantic_type!.class_symbol.get_child()
}

// Destruction differs from relocation: ordinary handles die, and every depth
// of field-owned storage expires. Counted holders are not killed by another
// holder's release. This local consumer does not yet export ordered death uses.
func borrow_destroy(analysis: SemanticAnalysis, source: SourceFile,
    object_class: SemanticSymbol, focus: LifetimeEffect?,
    class_focus: LifetimeClassEffect?, destruction_focus: bool) {
    if focus != null { return }
    if class_focus != null {
        if !destruction_focus || class_focus!.object_class.get_parent()! != object_class {
            return
        }
    }
    var pending = analysis.lifetime_touched.get_first()
    while pending != null {
        let selected = pending!
        if class_focus == null {
            let holder_class = borrow_object_class(const ref selected)
            if holder_class == object_class && !object_class.counted_class {
                selected.lifetime_object_invalid = true
            }
        }
        if borrow_storage(const ref selected) {
            var depth = 0u64
            let root = lifetime_storage_root(source, const ref selected, ref depth)
            let formal = borrow_formal(const ref root)
            if (borrow_class_field(source, const ref selected, 0u64, object_class, true) ||
                (class_focus != null && formal != null)) {
                selected.lifetime_invalid = true
            }
        }
        pending = selected.lifetime_analysis.get_next()
    }
}

func borrow_use(analysis: SemanticAnalysis, source: SourceFile,
    node: const ref SyntaxNode, site: const ref SyntaxNode,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool) -> Result<unit> {
    let selected = semantic_acquired_node(source, node)
    if focus == null && class_focus == null && selected.lifetime_object_invalid {
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, site), 330u32,
            "Object reference may have been invalidated."))
    }
    if !selected.lifetime_invalid {
        return Result<unit>.Ok(())
    }
    if class_focus != null {
        var depth = 0u64
        let root = lifetime_storage_root(source, const ref selected, ref depth)
        let used = borrow_formal(const ref root)
        if used != null {
            lifetime_class_require(class_focus!, used!, depth,
                !destruction_focus, destruction_focus)
        }
        return Result<unit>.Ok(())
    }
    if focus != null {
        var depth = 0u64
        let root = lifetime_storage_root(source, const ref selected, ref depth)
        let used = borrow_formal(const ref root)
        // Same-formal errors are diagnosed by the subsequent local walk.
        // A summary records only uncertainty that the caller must resolve.
        if used != null && used! != focus!.storage_root.get_parent()! {
            lifetime_require(focus!, used!, depth)
        }
        return Result<unit>.Ok(())
    }
    return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, site), 326u32,
            "Borrowed storage may have been invalidated."))
}

// Metadata has no acquired storage. This is shared by both invalidation causes.
func borrow_storage(selected: const ref SyntaxNode) -> bool {
    var storage = selected.kind is SyntaxKind.Parameter
    if (selected.kind is SyntaxKind.Index || selected.kind is SyntaxKind.Member) && selected.fact != null {
        storage = true
    }
    if selected.kind is SyntaxKind.Name && selected.fact != null {
        let binding = selected.binding.get_child()
        if binding != null {
            let symbol = binding!.symbol.get_parent()!
            storage = !(symbol.kind is SymbolKind.Function)
        }
    }
    return storage
}

// Class allocation relocates field slots, not separately allocated array backing.
func borrow_class_field(source: SourceFile, node: const ref SyntaxNode,
    extra_depth: u64, class_symbol: SemanticSymbol, destroys: bool) -> bool {
    var depth = 0u64
    let root = lifetime_storage_root(source, const ref node, ref depth)
    if (!destroys && depth + extra_depth != 0u64) || !(root.kind is SyntaxKind.Field) {
        return false
    }
    let field = root.declared_symbol.get_parent()!
    return field.scope.get_parent()!.class_owner.get_parent()! == class_symbol
}

// Summary roots may alias through formals, but distinct field declarations do not.
func borrow_roots_may_alias(changed: SemanticSymbol, used: SemanticSymbol) -> bool {
    return !(changed.kind is SymbolKind.Field && used.kind is SymbolKind.Field && changed != used)
}

func borrow_mutate(analysis: SemanticAnalysis, source: SourceFile,
    node: const ref SyntaxNode, site: const ref SyntaxNode,
    extra_depth: u64, focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool) -> Result<unit> {
    if class_focus != null { return Result<unit>.Ok(()) }
    var depth = 0u64
    let root = lifetime_storage_root(source, const ref node, ref depth)
    depth = depth + extra_depth
    if focus != null {
        let mutated = borrow_formal(const ref root)
        if (mutated == null || mutated! != focus!.storage_root.get_parent()! ||
            depth != focus!.depth) {
            return Result<unit>.Ok(())
        }
    }
    var pending = analysis.lifetime_touched.get_first()
    while pending != null {
        let selected = pending!
        // Enrollment includes control and metadata nodes so branch membership
        // is fixed. Only checked storage selections have provenance to resolve.
        let storage = borrow_storage(const ref selected)
        if storage {
            var selected_depth = 0u64
            let selected_root = lifetime_storage_root(source, const ref selected,
                ref selected_depth)
            var overlaps = selected_root == root && selected_depth > depth
            if focus != null {
                let used = borrow_formal(const ref selected_root)
                overlaps = overlaps || (used != null &&
                    used! != focus!.storage_root.get_parent()! &&
                    borrow_roots_may_alias(focus!.storage_root.get_parent()!, used!))
            }
            if overlaps {
                if focus == null && selected.lifetime_active {
                    return Result<unit>.Err(semantic_error(analysis, source,
                        semantic_position(source, site), 324u32,
                        "Cannot modify an array while its storage is selected."))
                }
                selected.lifetime_invalid = true
            }
        }
        pending = selected.lifetime_analysis.get_next()
    }
    return Result<unit>.Ok(())
}

func borrow_name(analysis: SemanticAnalysis, source: SourceFile, node: const ref SyntaxNode, focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool) -> Result<unit> {
    let binding = node.binding.get_child()
    if binding != null {
        let symbol = binding!.symbol.get_parent()!
        let declaration: SyntaxNode = symbol.declaration.get_child()!
        if (symbol.kind is SymbolKind.Local &&
            borrow_object_class(const ref node) != null) {
            borrow_use(analysis, source, const ref declaration, const ref node, focus, class_focus, destruction_focus)?
        }
        if symbol.kind is SymbolKind.Parameter {
            borrow_use(analysis, source, const ref declaration, const ref node, focus, class_focus, destruction_focus)?
        } else if (symbol.kind is SymbolKind.Local &&
            (!(symbol.acquisition is Acquisition.Value) ||
                (symbol.semantic_type!.kind is ScalarKind.Array && !symbol.owns_array))) {
            let initializer: SyntaxNode = declaration.children.get_last()!
            borrow_use(analysis, source, const ref initializer, const ref node, focus, class_focus, destruction_focus)?
        }
    }
    node.lifetime_invalid = false
    node.lifetime_object_invalid = false
    return Result<unit>.Ok(())
}

// Substitute one callee ordering fact through actual storage. Cross-formal
// uncertainty is exported only for this walk's focused mutation; concrete local
// overlap is checked once summaries have converged.
func borrow_ordered(analysis: SemanticAnalysis, source: SourceFile,
    mutated: const ref SyntaxNode, mutation_depth: u64,
    used: const ref SyntaxNode, use_depth: u64,
    site: const ref SyntaxNode, focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool) -> Result<unit> {
    if class_focus != null { return Result<unit>.Ok(()) }
    var changed_depth = 0u64
    let changed_root = lifetime_storage_root(source, const ref mutated, ref changed_depth)
    changed_depth = changed_depth + mutation_depth
    var selected_depth = 0u64
    let selected_root = lifetime_storage_root(source, const ref used, ref selected_depth)
    selected_depth = selected_depth + use_depth
    if focus == null {
        if changed_root == selected_root && selected_depth > changed_depth {
            return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, site), 326u32,
            "Borrowed storage may have been invalidated."))
        }
    } else {
        let changed_parameter = borrow_formal(const ref changed_root)
        let used_parameter = borrow_formal(const ref selected_root)
        if (changed_parameter != null && used_parameter != null &&
            changed_parameter! == focus!.storage_root.get_parent()! &&
            changed_depth == focus!.depth &&
            used_parameter! != changed_parameter! &&
            borrow_roots_may_alias(changed_parameter!, used_parameter!)) {
            lifetime_require(focus!, used_parameter!, selected_depth)
        }
    }
    return Result<unit>.Ok(())
}

// One focused class cause reuses the same branch/loop histories as array effects.
// Other causes are ignored in this pass; local mode checks concrete field overlap.
func borrow_allocate(analysis: SemanticAnalysis, source: SourceFile,
    class_symbol: SemanticSymbol, site: const ref SyntaxNode,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool) -> Result<unit> {
    if focus != null || (class_focus != null && destruction_focus) { return Result<unit>.Ok(()) }
    if class_focus != null {
        let effect: LifetimeClassEffect = class_focus!
        if effect.object_class.get_parent()! != class_symbol {
            return Result<unit>.Ok(())
        }
    }
    var cursor = analysis.lifetime_touched.get_first()
    while cursor != null {
        let selected: SyntaxNode = cursor!
        if borrow_storage(const ref selected) {
            var overlaps = false
            if class_focus == null {
                overlaps = borrow_class_field(source, const ref selected, 0u64, class_symbol, false)
            } else {
                var depth = 0u64
                let root = lifetime_storage_root(source, const ref selected, ref depth)
                overlaps = borrow_formal(const ref root) != null
            }
            if overlaps {
                if class_focus == null && selected.lifetime_active {
                    return Result<unit>.Err(semantic_error(analysis, source,
                        semantic_position(source, site), 324u32,
                        "Cannot modify an array while its storage is selected."))
                }
                selected.lifetime_invalid = true
            }
        }
        cursor = selected.lifetime_analysis.get_next()
    }
    return Result<unit>.Ok(())
}

// Apply one allocation-before-use fact after formal-to-actual substitution.
func borrow_class_ordered(analysis: SemanticAnalysis, source: SourceFile,
    class_symbol: SemanticSymbol, used: const ref SyntaxNode, depth: u64,
    site: const ref SyntaxNode, destroys: bool, focus: LifetimeEffect?,
    class_focus: LifetimeClassEffect?, destruction_focus: bool) -> Result<unit> {
    if focus != null { return Result<unit>.Ok(()) }
    if class_focus == null {
        if borrow_class_field(source, const ref used, depth, class_symbol, destroys) {
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, site), 326u32,
                "Borrowed storage may have been invalidated."))
        }
    } else {
        let effect: LifetimeClassEffect = class_focus!
        if destroys != destruction_focus || effect.object_class.get_parent()! != class_symbol {
            return Result<unit>.Ok(())
        }
        var selected_depth = 0u64
        let root = lifetime_storage_root(source, const ref used, ref selected_depth)
        let parameter = borrow_formal(const ref root)
        if parameter != null {
            lifetime_class_require(class_focus!, parameter!, selected_depth + depth, !destruction_focus, destruction_focus)
        }
    }
    return Result<unit>.Ok(())
}

// Named field roots are already concrete. Only explicit calls substitute formals.
func borrow_effect_root(site: const ref SyntaxNode,
    function: SemanticSymbol, implicit: bool, storage: SemanticSymbol) -> SyntaxNode? {
    if storage.kind is SymbolKind.Field {
        return storage.declaration.get_child()
    }
    if implicit { return null }
    return lifetime_call_root(const ref site, function, storage)
}

// Apply the same callee summaries to source calls and implicit finalizer releases.
func borrow_apply_effects(analysis: SemanticAnalysis, source: SourceFile,
    node: const ref SyntaxNode, symbol: SemanticSymbol, implicit: bool,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool) -> Result<unit> {
    var storage_effect = symbol.storage_effects.get_first()
    while storage_effect != null {
        let mutation = storage_effect!
        let mapped = borrow_effect_root(const ref node, symbol, implicit, mutation.storage_root.get_parent()!)
        if mapped != null {
            let actual: SyntaxNode = mapped!
            var requirement = mutation.requirements.get_first()
            while requirement != null {
                let ordered = requirement!
                let used_argument = borrow_effect_root(const ref node, symbol, implicit, ordered.parameter.get_parent()!)
                if used_argument != null {
                    let used: SyntaxNode = used_argument!
                    borrow_ordered(analysis, source, const ref actual, mutation.depth,
                        const ref used, ordered.depth, const ref node, focus, class_focus, destruction_focus)?
                }
                requirement = ordered.effect.get_next()
            }
            borrow_mutate(analysis, source, const ref actual, const ref node, mutation.depth, focus, class_focus, destruction_focus)?
        }
        storage_effect = mutation.function.get_next()
    }
    var class_effect = symbol.class_effects.get_first()
    while class_effect != null {
        let effect = class_effect!
        let class_symbol = effect.object_class.get_parent()!
        var requirement = effect.requirements.get_first()
        while requirement != null {
            let ordered = requirement!
            let mapped = borrow_effect_root(const ref node, symbol, implicit,
                ordered.parameter.get_parent()!)
            if mapped != null {
                let used: SyntaxNode = mapped!
                if ordered.allocation_before_use {
                    borrow_class_ordered(analysis, source, class_symbol,
                        const ref used, ordered.depth, const ref node, false,
                        focus, class_focus, destruction_focus)?
                }
                if ordered.destruction_before_use {
                    borrow_class_ordered(analysis, source, class_symbol,
                        const ref used, ordered.depth, const ref node, true,
                        focus, class_focus, destruction_focus)?
                }
            }
            requirement = ordered.effect.get_next()
        }
        if effect.allocates {
            borrow_allocate(analysis, source, class_symbol, const ref node, focus, class_focus, destruction_focus)?
        }
        if effect.destroys {
            borrow_destroy(analysis, source, class_symbol, focus, class_focus, destruction_focus)
        }
        class_effect = effect.function.get_next()
    }
    return Result<unit>.Ok(())
}

func borrow_call(analysis: SemanticAnalysis, source: SourceFile,
    node: const ref SyntaxNode, focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool) -> Result<unit> {
    let callee: SyntaxNode = node.children.get_first()!
    if !(node.fact!.array_operation is ArrayOperation.None) {
        let receiver: SyntaxNode = callee.children.get_first()!
        borrow_use(analysis, source, const ref receiver, const ref node, focus, class_focus, destruction_focus)?
        receiver.lifetime_active = false
        borrow_mutate(analysis, source, const ref receiver, const ref receiver, 0u64, focus, class_focus, destruction_focus)?
        return Result<unit>.Ok(())
    }
    if (node.fact!.object_operation is ObjectOperation.Destroy &&
        callee.binding.get_child() == null) {
        let receiver: SyntaxNode = callee.children.get_first()!
        borrow_use(analysis, source, const ref receiver, const ref node, focus, class_focus, destruction_focus)?
        let object_class = borrow_object_class(const ref receiver)!
        borrow_destroy(analysis, source, object_class, focus, class_focus, destruction_focus)
        return Result<unit>.Ok(())
    }
    let symbol = callee.binding.get_child()!.symbol.get_parent()!
    // Arguments are selected before allocation, but used by the constructor afterward.
    let constructed_class = semantic_constructor(symbol)
    if constructed_class != null {
        borrow_allocate(analysis, source, constructed_class!, const ref node, focus, class_focus, destruction_focus)?
    }
    if callee.kind is SyntaxKind.Member {
        let receiver: SyntaxNode = callee.children.get_first()!
        borrow_use(analysis, source, const ref receiver, const ref receiver, focus, class_focus, destruction_focus)?
    }
    var argument: SyntaxNode? = callee.parent.get_next()
    while argument != null {
        let actual: SyntaxNode = argument!
        borrow_use(analysis, source, const ref actual, const ref actual, focus, class_focus, destruction_focus)?
        argument = actual.parent.get_next()
    }
    // Final argument uses precede effects. Post-effect argument uses would reject
    // safe use-before-growth helpers and invent a lifetime requirement.
    borrow_apply_effects(analysis, source, const ref node, symbol, false,
        focus, class_focus, destruction_focus)?
    if node.fact!.object_operation is ObjectOperation.Destroy {
        let receiver: SyntaxNode = callee.children.get_first()!
        let object_class = borrow_object_class(const ref receiver)!
        borrow_destroy(analysis, source, object_class, focus, class_focus, destruction_focus)
    }
    return Result<unit>.Ok(())
}

// Counted occupancy is a possibility, not a reference count. Arrays recursively
// own their elements, so the leaf determines whether cleanup can invoke a hook.
func borrow_counted_type(semantic_type: SemanticType) -> bool {
    var leaf = semantic_type
    while leaf.kind is ScalarKind.Array {
        leaf = leaf.element.get_parent()!
    }
    if !(leaf.kind is ScalarKind.Class) {
        return false
    }
    return leaf.class_symbol.get_child()!.counted_class
}

// Read the actual holder through existing provenance. Field contents and fresh
// call/conditional results are conservatively unknown; empty literal trees are
// precise. No alias gets an independent authoritative occupancy fact.
func borrow_value_occupied(source: SourceFile, expression: const ref SyntaxNode) -> bool {
    let node = semantic_unwrap(expression)
    if node.fact == null || !borrow_counted_type(node.fact!.semantic_type) {
        return false
    }
    if node.kind is SyntaxKind.Array {
        var child: SyntaxNode? = node.children.get_first()
        while child != null {
            if child!.lifetime_occupied {
                return true
            }
            child = child!.parent.get_next()
        }
        return false
    }
    var depth = 0u64
    let holder = lifetime_storage_root(source, const ref node, ref depth)
    if holder.kind is SyntaxKind.Binding || holder.kind is SyntaxKind.Parameter {
        return holder.lifetime_occupied
    }
    // A populated owner may have an empty selected child; retaining possibility
    // here is conservative. No array length or allocation identity is invented.
    return true
}

// A possible last release exports/applies the hook through the existing solver.
// Counted holders survive other releases; field storage and hook effects do not.
func borrow_release_class(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol, object_class: SemanticSymbol, site: const ref SyntaxNode,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool,
    discovery: bool) -> Result<unit> {
    if discovery {
        lifetime_release_effects(function, object_class)
    } else {
        let hook = object_class.finalizer.get_child()
        if hook != null {
            borrow_apply_effects(analysis, source, const ref site, hook!, true,
                focus, class_focus, destruction_focus)?
        }
        borrow_destroy(analysis, source, object_class, focus, class_focus, destruction_focus)
    }
    return Result<unit>.Ok(())
}

// By-value counted parameters own holders, including ordinary method receivers.
// Constructor/finalizer self, aggregate parameters, and explicit references borrow.
// Syntax order supplies reverse cleanup without an extra holder list or scans.
func borrow_cleanup_parameters(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol, site: const ref SyntaxNode,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool,
    discovery: bool) -> Result<unit> {
    var first = function.parameters.get_first()
    if semantic_constructor(function) != null || function.finalizer_owner.get_parent() != null {
        first = semantic_explicit_parameters(function)
    }
    if first == null {
        return Result<unit>.Ok(())
    }
    let first_node: SyntaxNode = first!.declaration.get_child()!
    let parameters: SyntaxNode = first_node.parent.get_parent()!
    var cursor: SyntaxNode? = parameters.children.get_last()
    while cursor != null {
        let declaration: SyntaxNode = cursor!
        let parameter = declaration.declared_symbol.get_parent()!
        let semantic_type = parameter.semantic_type!
        if (parameter.acquisition is Acquisition.Value &&
            semantic_type.kind is ScalarKind.Class &&
            semantic_type.class_symbol.get_child()!.counted_class &&
            declaration.lifetime_occupied) {
            declaration.lifetime_occupied = false
            borrow_release_class(analysis, source, function,
                semantic_type.class_symbol.get_child()!, const ref site,
                focus, class_focus, destruction_focus, discovery)?
        }
        if declaration == first_node {
            break
        }
        cursor = declaration.parent.get_previous()
    }
    return Result<unit>.Ok(())
}

// A lexical owner releases at most once on the current path. Occupancy is
// cleared before hook effects, independently of borrow/object validity histories.
func borrow_cleanup_block(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol, block: const ref SyntaxNode, site: const ref SyntaxNode,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool,
    discovery: bool) -> Result<unit> {
    var cursor: SyntaxNode? = block.children.get_last()
    while cursor != null {
        let declaration: SyntaxNode = cursor!
        let declared = declaration.declared_symbol.get_parent()
        if declaration.kind is SyntaxKind.Binding && declared != null {
            let holder = declared!
            var leaf = holder.semantic_type!
            while leaf.kind is ScalarKind.Array { leaf = leaf.element.get_parent()! }
            let object_class = leaf.class_symbol.get_child()
            if (borrow_counted_type(holder.semantic_type!) && object_class != null && holder.acquisition is Acquisition.Value &&
                (!(holder.semantic_type!.kind is ScalarKind.Array) || holder.owns_array) &&
                declaration.lifetime_occupied) {
                declaration.lifetime_occupied = false
                borrow_release_class(analysis, source, function, object_class!, const ref site,
                    focus, class_focus, destruction_focus, discovery)?
            }
        }
        cursor = declaration.parent.get_previous()
    }
    return Result<unit>.Ok(())
}

// Walk enclosing syntax blocks only as far as the transfer leaves them.
func borrow_cleanup_exit(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol, site: const ref SyntaxNode,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool,
    discovery: bool) -> Result<unit> {
    var cursor: SyntaxNode? = site.parent.get_parent()
    while cursor != null {
        let parent: SyntaxNode = cursor!
        if parent.kind is SyntaxKind.While {
            let condition: SyntaxNode = parent.children.get_first()!
            borrow_cleanup_temporaries(analysis, source, function, const ref condition, const ref site,
                focus, class_focus, destruction_focus, discovery)?
            if !(site.kind is SyntaxKind.Return) { break }
        }
        if parent.kind is SyntaxKind.Block {
            borrow_cleanup_block(analysis, source, function, const ref parent, const ref site,
                focus, class_focus, destruction_focus, discovery)?
        }
        cursor = parent.parent.get_parent()
    }
    return Result<unit>.Ok(())
}

// The sole cursor follows maintained parent/sibling links. Control nodes keep
// their phase while a child executes; no stack of node handles is constructed.
// Release only expression-owned obligations in this region. Existing syntax
// gives reverse evaluation order without a second holder collection. A named
// local is never enrolled merely because its value contains counted objects.
func borrow_cleanup_temporaries(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol, root: const ref SyntaxNode, site: const ref SyntaxNode,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?,
    destruction_focus: bool, discovery: bool) -> Result<unit> {
    var cursor: SyntaxNode = root
    while true {
        if cursor.lifetime_temporary {
            cursor.lifetime_temporary = false
            if cursor.lifetime_occupied {
                let object_class = borrow_object_class(const ref cursor)!
                borrow_release_class(analysis, source, function, object_class,
                    const ref site, focus, class_focus, destruction_focus, discovery)?
            }
        }
        let child = cursor.children.get_last()
        if child != null {
            cursor = child!
            continue
        }
        while cursor != root && cursor.parent.get_previous() == null {
            cursor = cursor.parent.get_parent()!
        }
        if cursor == root { break }
        cursor = cursor.parent.get_previous()!
    }
    return Result<unit>.Ok(())
}

func borrow_walk(analysis: SemanticAnalysis, source: SourceFile, function: SemanticSymbol,
    root: const ref SyntaxNode, focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool, discovery: bool) -> Result<unit> {
    // Returning from a constructor implicitly publishes its fresh receiver.
    // Keep its existing parameter history until every exit has been checked.
    var constructor_receiver: SyntaxNode? = null
    if !discovery && focus == null && class_focus == null && semantic_constructor(function) != null {
        constructor_receiver = function.parameters.get_first()!.declaration.get_child()!
    }
    var node: SyntaxNode = root
    var completed: SyntaxNode = root
    var entering = true
    var continues = true
    while true {
        var descend: SyntaxNode? = null
        var complete = false
        if entering {
            node.lifetime_phase = 0u8
            continues = true
            if node.kind is SyntaxKind.Name {
                let parent = node.parent.get_parent()
                var replacing_handle = false
                if (parent != null && parent!.kind is SyntaxKind.Assignment &&
                    parent!.children.get_first() == node && node.binding.get_child() != null) {
                    let symbol = node.binding.get_child()!.symbol.get_parent()!
                    replacing_handle = (borrow_object_class(const ref node) != null &&
                        symbol.acquisition is Acquisition.Value)
                }
                if !replacing_handle {
                    if !discovery {
                        borrow_name(analysis, source, const ref node, focus, class_focus, destruction_focus)?
                    }
                }
                complete = true
            } else if node.kind is SyntaxKind.If {
                node.lifetime_phase = 1u8
                descend = node.children.get_first()
            } else if node.kind is SyntaxKind.While {
                lifetime_loop(analysis, LifetimeLoopStep.Begin)
                node.lifetime_phase = 1u8
                descend = node.children.get_first()
            } else if node.kind is SyntaxKind.Break || node.kind is SyntaxKind.Continue {
                borrow_cleanup_exit(analysis, source, function, const ref node,
                    focus, class_focus, destruction_focus, discovery)?
                if node.kind is SyntaxKind.Break {
                    lifetime_loop(analysis, LifetimeLoopStep.Break)
                } else {
                    lifetime_loop(analysis, LifetimeLoopStep.Backedge)
                }
                continues = false
                complete = true
            } else if node.kind is SyntaxKind.Binding {
                let pattern: SyntaxNode = node.children.get_first()!
                var initializer: SyntaxNode? = pattern.parent.get_next()
                if initializer != null && initializer!.kind is SyntaxKind.Annotation {
                    initializer = initializer!.parent.get_next()
                }
                descend = initializer
                complete = descend == null
            } else if node.kind is SyntaxKind.Call {
                let callee: SyntaxNode = node.children.get_first()!
                if !(node.fact!.array_operation is ArrayOperation.None) {
                    descend = callee.children.get_first()
                    node.lifetime_phase = 1u8
                } else if node.fact!.object_operation is ObjectOperation.Destroy {
                    // Reuse method receiver ordering without requiring a hook.
                    descend = callee.children.get_first()
                    node.lifetime_phase = 3u8
                } else {
                    let symbol = callee.binding.get_child()!.symbol.get_parent()!
                    if (source.sources.get_parent()!.unsafe_mode &&
                        symbol.builtin is BuiltinKind.Assert) {
                        complete = true
                    } else {
                        if callee.kind is SyntaxKind.Member {
                            descend = callee.children.get_first()
                            node.lifetime_phase = 3u8
                        } else {
                            descend = callee.parent.get_next()
                        }
                        if descend == null {
                            if !discovery {
                                borrow_call(analysis, source, const ref node, focus, class_focus, destruction_focus)?
                            }
                            complete = true
                        }
                    }
                }
            } else if node.kind is SyntaxKind.DiscardResult {
                complete = true
            } else {
                descend = node.children.get_first()
                complete = descend == null
                if complete && node.kind is SyntaxKind.Return {
                    continues = false
                }
            }
        } else if node.kind is SyntaxKind.If {
            let condition: SyntaxNode = node.children.get_first()!
            let then_node: SyntaxNode = condition.parent.get_next()!
            if node.lifetime_phase == 1u8 {
                if continues {
                    if !discovery {
                        borrow_use(analysis, source, const ref condition, const ref condition, focus, class_focus, destruction_focus)?
                    }
                    lifetime_branch(analysis, LifetimeBranchStep.Begin, false, false)
                    node.lifetime_phase = 2u8
                    descend = then_node
                } else {
                    complete = true
                }
            } else if node.lifetime_phase == 2u8 {
                node.lifetime_then = continues
                lifetime_branch(analysis, LifetimeBranchStep.Else, false, false)
                node.lifetime_phase = 3u8
                descend = then_node.parent.get_next()
                if descend == null {
                    lifetime_branch(analysis, LifetimeBranchStep.Finish,
                        node.lifetime_then, true)
                    continues = true
                    complete = true
                }
            } else {
                let alternative: SyntaxNode = then_node.parent.get_next()!
                if continues && alternative.kind is SyntaxKind.If {
                    // A nested else-if owns its condition's cleanup region.
                    // Apply its releases before merging with the outer then.
                    borrow_cleanup_temporaries(analysis, source, function, const ref alternative, const ref node,
                        focus, class_focus, destruction_focus, discovery)?
                }
                lifetime_branch(analysis, LifetimeBranchStep.Finish,
                    node.lifetime_then, continues)
                continues = node.lifetime_then || continues
                complete = true
            }
        } else if node.kind is SyntaxKind.While {
            let condition: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 1u8 && continues {
                if !discovery {
                    borrow_use(analysis, source, const ref condition, const ref condition, focus, class_focus, destruction_focus)?
                }
                // Save the cleaned false exit, then restore the true path:
                // its condition temporaries remain alive through the body.
                lifetime_branch(analysis, LifetimeBranchStep.Begin, false, false)
                borrow_cleanup_temporaries(analysis, source, function, const ref condition, const ref node,
                    focus, class_focus, destruction_focus, discovery)?
                lifetime_loop(analysis, LifetimeLoopStep.Condition)
                lifetime_branch(analysis, LifetimeBranchStep.Else, false, false)
                lifetime_branch(analysis, LifetimeBranchStep.Finish, false, true)
                node.lifetime_phase = 2u8
                descend = condition.parent.get_next()
            } else {
                if node.lifetime_phase == 2u8 && continues {
                    borrow_cleanup_temporaries(analysis, source, function, const ref condition, const ref node,
                        focus, class_focus, destruction_focus, discovery)?
                    lifetime_loop(analysis, LifetimeLoopStep.Backedge)
                }
                let changed = lifetime_loop(analysis, LifetimeLoopStep.Repeat)
                if changed {
                    node.lifetime_phase = 1u8
                    descend = condition
                } else {
                    lifetime_loop(analysis, LifetimeLoopStep.Finish)
                    continues = true
                    complete = true
                }
            }
        } else if !continues {
            // A transferred RHS cannot perform its pending store or method.
            // Protection is an evaluation obligation, not a lexical lock.
            if node.kind is SyntaxKind.Assignment || node.kind is SyntaxKind.Index {
                let selected: SyntaxNode = node.children.get_first()!
                selected.lifetime_active = false
            } else if (node.kind is SyntaxKind.Call &&
                !(node.fact!.array_operation is ArrayOperation.None)) {
                let member: SyntaxNode = node.children.get_first()!
                let selected: SyntaxNode = member.children.get_first()!
                selected.lifetime_active = false
            }
            // Logical operators have an outstanding skipped-path join even when
            // their evaluated right side transfers control.
            if node.kind is SyntaxKind.Binary && node.lifetime_phase == 1u8 {
                lifetime_branch(analysis, LifetimeBranchStep.Else, false, false)
                lifetime_branch(analysis, LifetimeBranchStep.Finish, false, true)
                continues = true
            }
            complete = true
        } else if node.kind is SyntaxKind.Assignment {
            let target: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 0u8 {
                // A direct field store saves its receiver, not its address.
                // Reacquire storage after the RHS; indices and explicit aliases
                // still protect the address selected before RHS evaluation.
                target.lifetime_active = !(target.kind is SyntaxKind.Member)
                node.lifetime_phase = 1u8
                descend = target.parent.get_next()
            } else {
                let value: SyntaxNode = node.children.get_last()!
                if !discovery {
                    borrow_use(analysis, source, const ref value, const ref value, focus, class_focus, destruction_focus)?
                }
                if borrow_counted_type(target.fact!.semantic_type) {
                    // The RHS has been evaluated, but the old holder still owns
                    // its contents. Release before revalidating the destination:
                    // a finalizer can invalidate a selected field or receiver.
                    var depth = 0u64
                    let holder = lifetime_storage_root(source, const ref target, ref depth)
                    var occupied = true
                    if holder.kind is SyntaxKind.Binding || holder.kind is SyntaxKind.Parameter {
                        occupied = holder.lifetime_occupied
                    }
                    if occupied {
                        if depth == 0u64 {
                            holder.lifetime_occupied = false
                        }
                        let object_class = borrow_object_class(const ref target)!
                        borrow_release_class(analysis, source, function, object_class,
                            const ref target, focus, class_focus, destruction_focus, discovery)?
                    }
                }
                if target.kind is SyntaxKind.Name {
                    let symbol = target.binding.get_child()!.symbol.get_parent()!
                    if (borrow_object_class(const ref target) != null &&
                        symbol.acquisition is Acquisition.Value) {
                        let declaration: SyntaxNode = symbol.declaration.get_child()!
                        declaration.lifetime_object_invalid = false
                        target.lifetime_object_invalid = false
                    }
                } else if target.kind is SyntaxKind.Member {
                    let receiver: SyntaxNode = target.children.get_first()!
                    if !discovery {
                        borrow_use(analysis, source, const ref receiver, const ref receiver, focus, class_focus, destruction_focus)?
                    }
                }
                if !discovery && !(target.kind is SyntaxKind.Member) {
                    borrow_use(analysis, source, const ref target, const ref target, focus, class_focus, destruction_focus)?
                }
                target.lifetime_active = false
                if target.fact!.semantic_type.kind is ScalarKind.Array {
                    if !discovery {
                        borrow_mutate(analysis, source, const ref target, const ref target, 0u64, focus, class_focus, destruction_focus)?
                    }
                }
                complete = true
            }
        } else if node.kind is SyntaxKind.Call {
            let callee: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 3u8 {
                // Class receiver completed. Continue with any explicit arguments.
                node.lifetime_phase = 0u8
                descend = callee.parent.get_next()
                if descend == null {
                    if !discovery {
                        borrow_call(analysis, source, const ref node, focus, class_focus, destruction_focus)?
                    }
                    complete = true
                }
            } else if node.lifetime_phase == 1u8 {
                let receiver: SyntaxNode = callee.children.get_first()!
                receiver.lifetime_active = true
                node.lifetime_phase = 2u8
                descend = callee.parent.get_next()
            } else {
                // The completed child may be a method receiver beneath Member;
                // method phase 2 always completes its sole explicit argument.
                if node.lifetime_phase == 2u8 {
                    if !discovery {
                        borrow_call(analysis, source, const ref node, focus, class_focus, destruction_focus)?
                    }
                    complete = true
                } else {
                    descend = completed.parent.get_next()
                    if descend == null {
                        if !discovery {
                            borrow_call(analysis, source, const ref node, focus, class_focus, destruction_focus)?
                        }
                        complete = true
                    }
                }
            }
        } else if node.kind is SyntaxKind.Index {
            let receiver: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 0u8 {
                // The receiver must survive index evaluation, but a read is not
                // an active store/method target. Check staleness after the index.
                node.lifetime_phase = 1u8
                descend = receiver.parent.get_next()
            } else {
                if !discovery {
                    borrow_use(analysis, source, const ref receiver, const ref node, focus, class_focus, destruction_focus)?
                }
                node.lifetime_invalid = false
                complete = true
            }
        } else if node.kind is SyntaxKind.Member {
            let receiver: SyntaxNode = node.children.get_first()!
            if !discovery {
                borrow_use(analysis, source, const ref receiver, const ref node, focus, class_focus, destruction_focus)?
            }
            node.lifetime_invalid = false
            complete = true
        } else if node.kind is SyntaxKind.Binary && semantic_logical(source, node) {
            let left: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 0u8 {
                if !discovery {
                    borrow_use(analysis, source, const ref left, const ref left, focus, class_focus, destruction_focus)?
                }
                lifetime_branch(analysis, LifetimeBranchStep.Begin, false, false)
                node.lifetime_phase = 1u8
                descend = left.parent.get_next()
            } else {
                let right: SyntaxNode = left.parent.get_next()!
                borrow_cleanup_temporaries(analysis, source, function, const ref right, const ref node,
                    focus, class_focus, destruction_focus, discovery)?
                lifetime_branch(analysis, LifetimeBranchStep.Else, false, false)
                lifetime_branch(analysis, LifetimeBranchStep.Finish, true, true)
                complete = true
            }
        } else if (node.kind is SyntaxKind.Binding ||
            node.kind is SyntaxKind.Cast || node.kind is SyntaxKind.Return) {
            if node.kind is SyntaxKind.Return {
                continues = false
            }
            complete = true
        } else {
            descend = completed.parent.get_next()
            complete = descend == null
        }
        if complete && continues {
            if node.kind is SyntaxKind.Binding {
                let pattern: SyntaxNode = node.children.get_first()!
                var initializer: SyntaxNode? = pattern.parent.get_next()
                if initializer != null && initializer!.kind is SyntaxKind.Annotation {
                    initializer = initializer!.parent.get_next()
                }
                node.lifetime_occupied = false
                if initializer != null {
                    let value: SyntaxNode = initializer!
                    node.lifetime_occupied = borrow_value_occupied(source, const ref value)
                }
            } else if node.kind is SyntaxKind.Assignment {
                let target: SyntaxNode = node.children.get_first()!
                let value: SyntaxNode = target.parent.get_next()!
                var depth = 0u64
                let holder = lifetime_storage_root(source, const ref target, ref depth)
                if holder.kind is SyntaxKind.Binding || holder.kind is SyntaxKind.Parameter {
                    let occupied = borrow_value_occupied(source, const ref value)
                    if depth == 0u64 {
                        holder.lifetime_occupied = occupied
                    } else {
                        // Replacing one element cannot prove its siblings empty.
                        holder.lifetime_occupied = holder.lifetime_occupied || occupied
                    }
                }
            } else if node.fact != null {
                node.lifetime_occupied = borrow_value_occupied(source, const ref node)
            }
        }
        if descend != null {
            node = descend!
            entering = true
        } else if complete {
            // A computed counted receiver owns a temporary through the enclosing
            // expression. A named receiver borrows its existing local holder.
            if node.kind is SyntaxKind.Member && node.fact != null {
                let receiver = semantic_unwrap(node.children.get_first()!)
                let object_class = borrow_object_class(const ref receiver)
                if (object_class != null && object_class!.counted_class &&
                    !(receiver.kind is SyntaxKind.Name)) {
                    receiver.lifetime_temporary = true
                }
            }
            if node.kind is SyntaxKind.Call && node.fact != null {
                let callee: SyntaxNode = node.children.get_first()!
                let binding = callee.binding.get_child()
                if binding != null {
                    let called = binding!.symbol.get_parent()!
                    if called.builtin is BuiltinKind.Length || called.builtin is BuiltinKind.Capacity {
                        let argument: SyntaxNode = callee.parent.get_next()!
                        if semantic_fresh_array(source, argument) {
                            let value = semantic_unwrap(argument)
                            value.lifetime_temporary = borrow_counted_type(value.fact!.semantic_type)
                        }
                    }
                }
            }
            if node.kind is SyntaxKind.Call && node.fact != null {
                let operation = node.fact!.array_operation
                if !(operation is ArrayOperation.None) && !(operation is ArrayOperation.Reserve) {
                    let callee: SyntaxNode = node.children.get_first()!
                    let receiver: SyntaxNode = callee.children.get_first()!
                    if borrow_counted_type(receiver.fact!.semantic_type) {
                        var depth = 0u64
                        let holder = lifetime_storage_root(source, const ref receiver, ref depth)
                        if operation is ArrayOperation.Push {
                            let argument: SyntaxNode = callee.parent.get_next()!
                            // A write through an alias updates the actual holder.
                            holder.lifetime_occupied = (holder.lifetime_occupied ||
                                borrow_value_occupied(source, const ref argument))
                        } else if holder.lifetime_occupied {
                            // Shrink may release leaves, but cannot prove that
                            // every remaining element (or sibling array) is empty.
                            let object_class = borrow_object_class(const ref receiver)!
                            borrow_release_class(analysis, source, function, object_class,
                                const ref node, focus, class_focus, destruction_focus, discovery)?
                        }
                    }
                }
            }
            // Mutation summaries describe possibility, not exact array length.
            // A helper can populate an initially empty counted array. Update its
            // actual holder in discovery too, before later cleanup exports releases.
            if node.kind is SyntaxKind.Call {
                let callee: SyntaxNode = node.children.get_first()!
                let binding = callee.binding.get_child()
                if binding != null {
                    let called = binding!.symbol.get_parent()!
                    var mutation = called.storage_effects.get_first()
                    while mutation != null {
                        let effect = mutation!
                        let storage = effect.storage_root.get_parent()!
                        if borrow_counted_type(storage.semantic_type!) {
                            let selected = lifetime_call_root(const ref node, called, storage)
                            if selected != null {
                                let value: SyntaxNode = selected!
                                var depth = 0u64
                                let holder = lifetime_storage_root(source, const ref value, ref depth)
                                holder.lifetime_occupied = true
                            }
                        }
                        mutation = effect.function.get_next()
                    }
                }
            }
            if continues && (node.kind is SyntaxKind.ExpressionStatement ||
                node.kind is SyntaxKind.Assignment) {
                borrow_cleanup_temporaries(analysis, source, function,
                    const ref node, const ref node, focus, class_focus,
                    destruction_focus, discovery)?
            }
            if node.kind is SyntaxKind.ExpressionStatement && continues {
                let parent = node.parent.get_parent()!
                let transfers_tail = parent.kind is SyntaxKind.Block && parent.fact != null && parent.children.get_last() == node
                if !transfers_tail {
                    let value = semantic_unwrap(node.children.get_first()!)
                    if value.fact != null && borrow_counted_type(value.fact!.semantic_type) {
                        // Explicit aliases and borrowed arrays own no discarded
                        // storage. A value-class result owns one counted holder.
                        let acquired = semantic_acquired_node(source, value)
                        let owns_result = acquired == value && (!(value.fact!.semantic_type.kind is ScalarKind.Array) || semantic_fresh_array(source, value))
                        if owns_result && value.lifetime_occupied {
                            value.lifetime_occupied = false
                            let object_class = borrow_object_class(const ref value)!
                            borrow_release_class(analysis, source, function, object_class,
                                const ref value, focus, class_focus, destruction_focus, discovery)?
                        }
                    }
                }
            }
            if node.kind is SyntaxKind.Return {
                // Returning an eligible array owner transfers its occupancy before cleanup.
                let returned: SyntaxNode? = node.children.get_first()
                if returned != null && returned!.fact != null && returned!.fact!.semantic_type.kind is ScalarKind.Array {
                    let value: SyntaxNode = returned!
                    var depth = 0u64
                    let holder = lifetime_storage_root(source, const ref value, ref depth)
                    let declared = holder.declared_symbol.get_parent()
                    if depth == 0u64 && declared != null && declared!.owns_array {
                        holder.lifetime_occupied = false
                    }
                }
                borrow_cleanup_exit(analysis, source, function, const ref node,
                    focus, class_focus, destruction_focus, discovery)?
                borrow_cleanup_parameters(analysis, source, function, const ref node,
                    focus, class_focus, destruction_focus, discovery)?
                // Scalars are already loaded; do not reread their old storage
                // after cleanup. An ordinary object result must still be alive.
                if !discovery && returned != null {
                    let value: SyntaxNode = returned!
                    let object_class = borrow_object_class(const ref value)
                    if object_class != null && !object_class!.counted_class {
                        borrow_use(analysis, source, const ref value, const ref value,
                            focus, class_focus, destruction_focus)?
                    }
                }
            } else if node.kind is SyntaxKind.Block && continues {
                borrow_cleanup_block(analysis, source, function, const ref node, const ref node,
                    focus, class_focus, destruction_focus, discovery)?
                // A value tail has been evaluated, but local cleanup can destroy
                // the ordinary objects it returns. Check that saved value before
                // making the completed block fresh; loaded scalars need no reread.
                if !discovery && node.fact != null {
                    var tail: SyntaxNode = node.children.get_last()!
                    if tail.kind is SyntaxKind.ExpressionStatement {
                        tail = tail.children.get_first()!
                    }
                    tail = semantic_unwrap(tail)
                    let returned_class = borrow_object_class(const ref tail)
                    if returned_class != null && !returned_class!.counted_class {
                        borrow_use(analysis, source, const ref tail, const ref tail,
                            focus, class_focus, destruction_focus)?
                    }
                }
            }

            if node.kind is SyntaxKind.Binding {
                let initializer: SyntaxNode = node.children.get_last()!
                if initializer.fact != null {
                    if !discovery {
                        borrow_use(analysis, source, const ref initializer, const ref initializer, focus, class_focus, destruction_focus)?
                    }
                }
                // Capture the initializer before releasing computed receivers.
                // A loaded scalar must not reread storage after finalization.
                borrow_cleanup_temporaries(analysis, source, function,
                    const ref node, const ref node, focus, class_focus,
                    destruction_focus, discovery)?
            }
            if node == root && continues {
                borrow_cleanup_parameters(analysis, source, function, const ref node,
                    focus, class_focus, destruction_focus, discovery)?
            }
            if constructor_receiver != null {
                if node.kind is SyntaxKind.Return || (node == root && continues) {
                    let receiver: SyntaxNode = constructor_receiver!
                    var site: SyntaxNode = node
                    if node == root {
                        site = function.declaration.get_child()!
                    }
                    if !discovery {
                        borrow_use(analysis, source, const ref receiver, const ref site,
                        focus, class_focus, destruction_focus)?
                    }
                }
            }
            // Completed expressions are fresh occurrences; the destination's
            // declaration history is reset only by initialization or assignment.
            node.lifetime_object_invalid = false
            completed = node
            if node == root {
                break
            }
            let parent: SyntaxNode = node.parent.get_parent()!
            // A method receiver's syntactic Member parent is metadata, not an
            // evaluated expression; return directly to the call continuation.
            var field = false
            if parent.kind is SyntaxKind.Member && parent.binding.get_child() != null {
                field = parent.binding.get_child()!.symbol.get_parent()!.kind is SymbolKind.Field
            }
            if parent.kind is SyntaxKind.Member && !field {
                node = parent.parent.get_parent()!
            } else {
                node = parent
            }
            entering = false
        }
    }
    return Result<unit>.Ok(())
}

// Every mode enrolls before branches and clears after capturing the result.
// No summary traversal shares scratch with another invocation.
func borrow_function(analysis: SemanticAnalysis, function: SemanticSymbol,
    focus: LifetimeEffect?, class_focus: LifetimeClassEffect?, destruction_focus: bool,
    discovery: bool) -> Result<unit> {
    let file = function.declaring_source.get_parent()!
    let declaration: SyntaxNode = function.declaration.get_child()!
    var node: SyntaxNode = declaration
    while true {
        lifetime_track(analysis, const ref node)
        if node.kind is SyntaxKind.Parameter {
            let parameter = node.declared_symbol.get_parent()!
            node.lifetime_occupied = borrow_counted_type(parameter.semantic_type!)
        }
        let first = node.children.get_first()
        if first != null {
            node = first!
            continue
        }
        while node != declaration && node.parent.get_next() == null {
            node = node.parent.get_parent()!
        }
        if node == declaration { break }
        node = node.parent.get_next()!
    }
    let body: SyntaxNode = declaration.children.get_last()!
    let result = borrow_walk(analysis, file, function, const ref body, focus, class_focus, destruction_focus, discovery)
    lifetime_clear(analysis)
    return result
}

func lifetime_check_borrows(analysis: SemanticAnalysis) -> Result<unit> {
    let compilation = analysis.compilation.get_parent()!
    var source: SourceFile? = compilation.source_files.get_first()
    while source != null {
        let file: SourceFile = source!
        var function: SemanticSymbol? = file.semantic_functions.get_first()
        while function != null {
            let symbol = function!
            lifetime_schedule(symbol)
            function = symbol.declaring_source.get_next()
        }
        source = file.sources.get_next()
    }
    // Cleanup discovery can add effects as well as ordered requirements.
    // New facts notify dependents; removing first permits recursive rescheduling.
    while analysis.lifetime_pending.get_first() != null {
        let function = analysis.lifetime_pending.get_first()!
        analysis.lifetime_pending.remove(function)
        // Revisit only queued functions when cleanup adds new callee effects.
        lifetime_function_effects(function)
        borrow_function(analysis, function, null, null, false, true)?
        var storage_effect = function.storage_effects.get_first()
        while storage_effect != null {
            let mutation = storage_effect!
            borrow_function(analysis, function, mutation, null, false, false)?
            storage_effect = mutation.function.get_next()
        }
        var class_effect = function.class_effects.get_first()
        while class_effect != null {
            let effect = class_effect!
            if effect.allocates {
                borrow_function(analysis, function, null, effect, false, false)?
            }
            if effect.destroys {
                borrow_function(analysis, function, null, effect, true, false)?
            }
            class_effect = effect.function.get_next()
        }
    }
    // Validate all finalizers at the fixed point before local stale-use checks.
    // Their contract forbids same-class destruction even without a later read.
    source = compilation.source_files.get_first()
    while source != null {
        let file: SourceFile = source!
        var function: SemanticSymbol? = file.semantic_functions.get_first()
        while function != null {
            let symbol = function!
            let finalizer_class = symbol.finalizer_owner.get_parent()
            if finalizer_class != null {
                var effect_cursor = symbol.class_effects.get_first()
                while effect_cursor != null {
                    let effect = effect_cursor!
                    if effect.destroys && effect.object_class.get_parent() == finalizer_class {
                        let declaration: SyntaxNode = symbol.declaration.get_child()!
                        return Result<unit>.Err(semantic_error(analysis, file,
                            semantic_position(file, declaration), 334u32,
                            "A final hook may not transitively destroy its own class."))
                    }
                    effect_cursor = effect.function.get_next()
                }
            }
            function = symbol.declaring_source.get_next()
        }
        source = file.sources.get_next()
    }
    source = compilation.source_files.get_first()
    while source != null {
        let file: SourceFile = source!
        var function: SemanticSymbol? = file.semantic_functions.get_first()
        while function != null {
            let symbol = function!
            borrow_function(analysis, symbol, null, null, false, false)?
            function = symbol.declaring_source.get_next()
        }
        source = file.sources.get_next()
    }
    return Result<unit>.Ok(())
}
