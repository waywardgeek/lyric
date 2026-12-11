package compiler
import "common"

// A named place has no selection side effects; arrays already name descriptors.
// Alias forwarding reuses its pointer; taking the address of the pointer would
// select the alias implementation rather than the language's target storage.
func emission_named_address(output: ref [u8], source: SourceFile,
    node: SyntaxNode) -> Result<unit> {
    let selected = semantic_acquired_node(source, node)
    if !(selected.kind is SyntaxKind.Name) {
        return Result<unit>.Err(semantic_error(source.sources.get_parent()!.analysis.get_child()!,
            source, semantic_position(source, selected), 401u32,
            "Expected a named place during address emission."))
    }
    let symbol = selected.binding.get_child()!.symbol.get_parent()!
    if (symbol.acquisition is Acquisition.Value) && !(symbol.semantic_type!.kind is ScalarKind.Array) {
        append_text(ref output, "&")
    }
    append_text(ref output, f"v{symbol.emission_ordinal}")
    return Result<unit>.Ok(())
}

// Capture the actual slot before subsequent RHS evaluation. Capturing an address
// preserves evaluation order; the static lifetime pass must prove it stays valid.
func emission_index_address(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode) -> Result<u64> {
    let receiver = emission_expression(ref state, source, node.children.get_first()!)?
    let index = emission_expression(ref state, source, node.children.get_last()!)?
    let address = state.next_temporary
    state.next_temporary = address + 1u64
    let kind = node.fact!.semantic_type.kind
    append_text(ref state.output, emission_storage_type(node.fact!.semantic_type))
    append_text(ref state.output, f" *t{address} = &((")
    append_text(ref state.output, emission_storage_type(node.fact!.semantic_type))
    append_text(ref state.output, f" *)t{receiver}->data)[")
    emission_array_index(ref state, source, node, receiver, index)
    append_text(ref state.output, "];\n")
    return Result<u64>.Ok(address)
}

// Each acquisition supplies pN (the selected address) and tN (its ordinary value).
// Keeping the number shared avoids a second result stack or syntax-side registry.
func emission_acquired_address(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, temporary: u64) -> Result<unit> {
    var selected = semantic_unwrap(node)
    while selected.kind is SyntaxKind.Unary {
        selected = semantic_unwrap(selected.children.get_first()!)
    }
    var indexed = 0u64
    var receiver = 0u64
    if selected.kind is SyntaxKind.Index {
        indexed = emission_index_address(ref state, source, selected)?
    } else if selected.kind is SyntaxKind.Member {
        // Explicit acquisition fixes the address now. Ordinary field assignment
        // instead retains the handle and selects storage after evaluating RHS.
        receiver = emission_expression(ref state, source, selected.children.get_first()!)?
    }
    if semantic_acquisition(source, node) is Acquisition.ConstRef {
        append_text(ref state.output, "const ")
    }
    append_text(ref state.output, emission_storage_type(node.fact!.semantic_type))
    append_text(ref state.output, f" *p{temporary} = ")
    if selected.kind is SyntaxKind.Index {
        append_text(ref state.output, f"t{indexed}")
    } else if selected.kind is SyntaxKind.Member {
        append_text(ref state.output, "&")
        let field = selected.binding.get_child()!.symbol.get_parent()!
        emission_field_place(ref state.output, field, receiver,
            source.sources.get_parent()!.class_layout)
    } else {
        emission_named_address(ref state.output, source, node)?
    }
    append_text(ref state.output, ";\n")
    return Result<unit>.Ok(())
}
