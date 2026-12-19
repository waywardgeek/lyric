package compiler
import "common"

// Strip only transparent syntax and explicit acquisition markers. Canonical
// types describe the selected value; permission remains on its binding/use.
func semantic_acquisition(source: SourceFile, node: SyntaxNode) -> Acquisition {
    let plain = semantic_unwrap(node)
    if plain.kind is SyntaxKind.Modifier && semantic_text(source, plain, "var") {
        return Acquisition.Ref
    }
    if plain.kind is SyntaxKind.Unary || plain.kind is SyntaxKind.TypePrefix {
        if semantic_text(source, plain, "ref") {
            return Acquisition.Ref
        }
        if semantic_text(source, plain, "const") {
            let child: SyntaxNode = plain.children.first!
            if semantic_text(source, child, "ref") {
                return Acquisition.ConstRef
            }
        }
    }
    return Acquisition.Value
}

func semantic_acquired_node(source: SourceFile, node: SyntaxNode) -> SyntaxNode {
    var plain: SyntaxNode = semantic_unwrap(node)
    let mode = semantic_acquisition(source, plain)
    if mode is Acquisition.ConstRef {
        plain = plain.children.first!
    }
    if !(mode is Acquisition.Value) {
        plain = plain.children.first!
    }
    return semantic_unwrap(plain)
}

class SemanticSymbol {
    func is_match_slot(self) -> bool {
        // A pattern owns a copy, but its binding cannot be replaced through ref.
        if self.kind is SymbolKind.Local {
            let block = self.scope.parent!.block.child
            if block != null && block!.kind is SyntaxKind.MatchArm {
                return true
            }
        }
        return false
    }
}

// A fixed aggregate binding selects storage. Replacing its contents is a
// storage write, not a change of binding. Check read-only permission separately.
func semantic_single_assignment(symbol: SemanticSymbol) -> bool {
    return (symbol.acquisition is Acquisition.Value && !symbol.mutable_binding &&
        (symbol.semantic_type == null || !semantic_aggregate(symbol.semantic_type!.kind)))
}

// Check the existing place, never manufacture a temporary to satisfy ref.
// The ordinary expression checker establishes initialization and use bindings.
// A method receiver is checked before we know its parameter mode. Share
// the storage rules without checking the receiver expression a second time.
func semantic_existing_place(analysis: SemanticAnalysis, source: SourceFile,
    plain: SyntaxNode) -> Result<unit> {
    if (!(plain.kind is SyntaxKind.Name) && !(plain.kind is SyntaxKind.Index) &&
        !(plain.kind is SyntaxKind.Member)) {
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, plain), 327u32,
            "Borrowing requires an existing place."))
    }
    return Result<unit>.Ok(())
}

// Inline fields preserve the native address. A saved value does not.
func semantic_native_storage(node: SyntaxNode) -> bool {
    var current = semantic_unwrap(node)
    while current.kind is SyntaxKind.Member {
        current = semantic_unwrap(current.children.first!)
    }
    if !(current.kind is SyntaxKind.Index) {
        return false
    }
    let base: SyntaxNode = current.children.first!
    return base.fact!.semantic_type.kind is ScalarKind.NativePointer
}

// A qualified package binding is itself the place, not a field of a receiver.
func semantic_storage_root(source: SourceFile, node: SyntaxNode) -> SyntaxNode {
    var root = semantic_acquired_node(source, semantic_unwrap(node))
    while root.kind is SyntaxKind.Index || root.kind is SyntaxKind.Member {
        let binding = root.binding.child
        if binding != null && semantic_package_storage(binding!.symbol.parent!) {
            return root
        }
        root = semantic_acquired_node(source, semantic_unwrap(root.children.first!))
    }
    return root
}

func semantic_reference_access(analysis: SemanticAnalysis, source: SourceFile,
    plain: SyntaxNode, fact: SemanticFact, mode: Acquisition) -> Result<unit> {
    if semantic_native_storage(plain) {
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, plain), 323u32,
            "Cannot borrow native pointer storage as a Lyric reference."))
    }
    // Permission follows the selected storage, even for a field whose receiver
    // is a computed expression rather than a named local.
    if mode is Acquisition.Ref && fact.read_only_storage {
        let storage_root = semantic_storage_root(source, plain)
        let root_binding = storage_root.binding.child
        if root_binding != null && root_binding!.symbol.parent!.kind is SymbolKind.Constant {
            return semantic_writable(analysis, source, plain, fact)
        }
        if fact.semantic_type.kind is ScalarKind.Struct {
            semantic_writable(analysis, source, plain, fact)?
        }
        if plain.kind is SyntaxKind.Member {
            let binding = plain.binding.child
            if binding != null && semantic_managed_link(binding!.symbol.parent!) {
                semantic_writable(analysis, source, plain, fact)?
            }
            let receiver: SyntaxNode = plain.children.first!
            if receiver.fact!.semantic_type.kind is Tuple || receiver.fact!.semantic_type.kind is Struct {
                semantic_writable(analysis, source, plain, fact)?
            }
        }
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, plain), 323u32,
            "Cannot acquire writable ref from const ref storage."))
    }
    if mode is Acquisition.Ref && plain.kind is SyntaxKind.Name {
        let symbol = plain.binding.child!.symbol.parent!
        if semantic_single_assignment(symbol) || symbol.is_match_slot() {
            let spelling = symbol.name.get_name()
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, plain), 308u32,
                f"Cannot modify immutable binding '{spelling}'."))
        }
    }
    return Result<unit>.Ok(())
}

func semantic_reference(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, mode: Acquisition) -> Result<SemanticFact> {
    let plain = semantic_unwrap(node)
    semantic_existing_place(analysis, source, plain)?
    let fact = semantic_expression(analysis, source, scope, plain, null)?
    semantic_reference_access(analysis, source, plain, fact, mode)?
    let integer = copy fact.integer
    let selected = SemanticFact(fact.semantic_type, ValueCategory.Place, integer)
    selected.read_only_storage = fact.read_only_storage || mode is Acquisition.ConstRef
    return Result<SemanticFact>.Ok(selected)
}

// This is storage provenance, not access permission. A computed conditional
// produces a fresh owner even when its selected tail borrows existing storage;
// lowering must copy that tail before its source scope is cleaned up.
func semantic_fresh_aggregate(source: SourceFile, node: SyntaxNode) -> bool {
    // Inline projections inherit the enclosing value's storage lifetime.
    // A package qualification has no receiver, and object fields belong to
    // the object even when a call produced the handle.
    var plain = semantic_unwrap(node)
    while plain.kind is SyntaxKind.Member || plain.kind is SyntaxKind.Index {
        let base: SyntaxNode = plain.children.first!
        if base.fact == null {
            return false
        }
        let kind = base.fact!.semantic_type.kind
        if kind is ScalarKind.Class {
            return false
        }
        if kind is ScalarKind.NativePointer {
            return true
        }
        plain = semantic_unwrap(base)
    }
    return semantic_whole_aggregate(source, plain)
}

// A projection can borrow temporary backing without owning the selected value.
func semantic_whole_aggregate(source: SourceFile, plain: SyntaxNode) -> bool {
    if (plain.kind is SyntaxKind.Array || plain.kind is SyntaxKind.String
        || plain.kind is SyntaxKind.InterpolatedString
        || plain.kind is SyntaxKind.Tuple || plain.kind is SyntaxKind.Record
        || plain.kind is SyntaxKind.Call || plain.kind is SyntaxKind.If
        || plain.kind is SyntaxKind.MatchType || plain.kind is SyntaxKind.Match) {
        return true
    }
    // Propagation secures the Ok payload as a value, not a slot in the Result.
    if plain.kind is SyntaxKind.Postfix && semantic_text(source, plain, "?") {
        return true
    }
    return plain.kind is SyntaxKind.Unary && semantic_text(source, plain, "copy")
}

// Read-only permission follows the descriptor, but diagnostics retain the alias
// the programmer selected rather than flattening to an underlying owner.
func semantic_writable(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode, fact: SemanticFact) -> Result<unit> {
    if !fact.read_only_storage {
        return Result<unit>.Ok(())
    }
    if node.kind is SyntaxKind.Member {
        let binding = node.binding.child
        if binding != null && semantic_managed_link(binding!.symbol.parent!) {
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, node), 308u32, "Cannot modify a protected relationship link."))
        }
    }
    let root = semantic_storage_root(source, node)
    if root.kind is SyntaxKind.Name || root.kind is SyntaxKind.Member {
        let symbol = root.binding.child!.symbol.parent!
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, root), 308u32,
            f"Cannot modify immutable binding '{symbol.name.get_name()}'."))
    }
    return Result<unit>.Err(semantic_unsupported(analysis, source, node))
}
