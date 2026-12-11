package compiler

import "common"

// Array expression results name pointers to actual descriptors. Owned storage
// additionally has a dN slot and exactly one compile-time cleanup obligation.
func emission_array_element_size(output: ref [u8], semantic_type: SemanticType) {
    let element = semantic_type.element.get_parent()!
    append_text(ref output, "sizeof(")
    if element.kind is ScalarKind.Array {
        append_text(ref output, "ly_array")
    } else {
        append_text(ref output, emission_storage_type(element))
    }
    append_text(ref output, ")")
}

func emission_array_owner(state: ref EmissionState, semantic_type: SemanticType,
    lexical: bool) -> u64 {
    let temporary = state.next_temporary
    state.next_temporary = temporary + 1u64
    emission_array_slot(ref state, semantic_type, temporary, lexical)
    return temporary
}

func emission_array_depth(semantic_type: SemanticType) -> u64 {
    var element = semantic_type
    var depth = 0u64
    while element.kind is ScalarKind.Array {
        depth += 1u64
        element = element.element.get_parent()!
    }
    return depth
}

func emission_array_slot(state: ref EmissionState, semantic_type: SemanticType,
    temporary: u64, lexical: bool) {
    let owner = EmissionOwner {
        temporary: temporary,
        semantic_type: semantic_type,
        storage: EmissionStorage.Descriptor
    }
    if lexical {
        state.local_owners.push(owner)
    } else {
        state.temporary_owners.push(owner)
    }
    append_text(ref state.output, f"ly_array d{temporary} = {{0}};\n")
    append_text(ref state.output, f"ly_array *t{temporary} = &d{temporary};\n")
}

// Register the actual scalar holder, not a retained duplicate. The source site
// is a generated C value, so later cleanup needs no saved syntax/symbol handle.
func emission_counted_owner(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, semantic_type: SemanticType, temporary: u64, lexical: bool) {
    let storage = if lexical { EmissionStorage.Binding } else { EmissionStorage.Temporary }
    let prefix = if lexical { "v" } else { "t" }
    append_text(ref state.output, f"ly_site ly_owner_{prefix}{temporary} = ")
    emission_site(ref state.output, source, node)
    append_text(ref state.output, ";\n")
    let owner = EmissionOwner{temporary: temporary, semantic_type: semantic_type,
        storage: storage}
    if lexical {
        state.local_owners.push(owner)
    } else {
        state.temporary_owners.push(owner)
    }
}

// Both cleanup lists share this dispatch. Releasing a counted holder clears it
// before finalizer effects; arrays keep their existing descriptor-drop behavior.
func emission_owner_cleanup(state: ref EmissionState, owner: EmissionOwner) {
    if owner.storage is EmissionStorage.Descriptor {
        let drop = emission_array_operation(owner.semantic_type, "drop")
        append_text(ref state.output, f"{drop}(&d{owner.temporary}, {emission_array_depth(owner.semantic_type)}u);\n")
    } else {
        let prefix = if owner.storage is EmissionStorage.Binding { "v" } else { "t" }
        let object_class = owner.semantic_type.class_symbol.get_child()!
        append_text(ref state.output,
            f"ly_c{object_class.emission_ordinal}_release(&{prefix}{owner.temporary}, ly_owner_{prefix}{owner.temporary});\n")
    }
}

// Emit only: a return in one branch must not erase obligations needed while
// generating its sibling. Callers truncate after finishing a lexical C scope.

func emission_array_cleanup(state: ref EmissionState, locals_start: u64,
    temporaries_start: u64) {
    var index = len(state.temporary_owners)
    while index > temporaries_start {
        index -= 1u64
        let owner = state.temporary_owners[index]
        emission_owner_cleanup(ref state, owner)
    }
    index = len(state.local_owners)
    while index > locals_start {
        index -= 1u64
        let owner = state.local_owners[index]
        emission_owner_cleanup(ref state, owner)
    }
}

// The destination is empty. A move clears the source before its registered
// cleanup runs; borrowed sources instead receive a recursive independent copy.
func emission_array_store(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, target: u64, value: u64, transfer: bool) {
    if transfer {
        append_text(ref state.output, f"*t{target} = *t{value};\n*t{value} = (ly_array){{0}};\n")
    } else {
        let semantic_type = node.fact!.semantic_type
        let depth = emission_array_depth(semantic_type)
        let copy_array = emission_array_operation(node.fact!.semantic_type, "copy")
        append_text(ref state.output, f"*t{target} = {copy_array}(*t{value}, {depth}u, ")
        var scalar = semantic_type
        while scalar.kind is ScalarKind.Array {
            scalar = scalar.element.get_parent()!
        }
        let c_type = emission_storage_type(scalar)
        append_text(ref state.output, f"sizeof({c_type}), ")
        emission_site(ref state.output, source, node)
        append_text(ref state.output, ");\n")
    }
}

func emission_array_value(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, values: [u64], start: u64, count: u64,
    temporary: u64) -> Result<unit> {
    let semantic_type = node.fact!.semantic_type
    let acquired = !(semantic_acquisition(source, node) is Acquisition.Value)
    if acquired {
        // Array values borrow the captured descriptor, not a metadata copy.
        let qualifier = if node.fact!.read_only_storage { "const " } else { "" }
        append_text(ref state.output, f"{qualifier}ly_array *t{temporary} = p{temporary};\n")
    } else if node.kind is SyntaxKind.Name {
        let symbol = node.binding.get_child()!.symbol.get_parent()!
        append_text(ref state.output, f"ly_array *t{temporary} = v{symbol.emission_ordinal};\n")
    } else if (node.kind is SyntaxKind.Group) || (node.kind is SyntaxKind.Expression) {
        let value = values[start]
        append_text(ref state.output, f"ly_array *t{temporary} = t{value};\n")
    } else if node.kind is SyntaxKind.Member {
        append_text(ref state.output, f"ly_array *t{temporary} = &")
        let field = node.binding.get_child()!.symbol.get_parent()!
        emission_field_place(ref state.output, field, values[start],
            source.sources.get_parent()!.class_layout)
        append_text(ref state.output, ";\n")
    } else if node.kind is SyntaxKind.Index {
        let receiver = values[start]
        let index = values[start + 1u64]
        append_text(ref state.output, f"ly_array *t{temporary} = &((ly_array *)t{receiver}->data)[")
        emission_array_index(ref state, source, node, receiver, index)
        append_text(ref state.output, "];\n")
    } else {
        emission_array_slot(ref state, semantic_type, temporary, false)
        if node.kind is SyntaxKind.String {
            let constant = emission_literal(source, node)
            append_text(ref state.output, f"ly_array_resize(t{temporary}, sizeof(c{constant.ordinal}) - 1, 1u, sizeof(uint8_t), false, ")
            emission_site(ref state.output, source, node)
            append_text(ref state.output, f");\nif (t{temporary}->length) memcpy(t{temporary}->data, c{constant.ordinal}, (size_t)t{temporary}->length);\n")
        } else if node.kind is SyntaxKind.Array {
            append_text(ref state.output, f"ly_array_reserve(t{temporary}, {count}, ")
            emission_array_element_size(ref state.output, semantic_type)
            append_text(ref state.output, ", ")
            emission_site(ref state.output, source, node)
            append_text(ref state.output, ");\n")
            let element = semantic_type.element.get_parent()!
            var child: SyntaxNode? = node.children.get_first()
            var index = 0u64
            while child != null {
                let value = values[start + index]
                if element.kind is ScalarKind.Array {
                    let slot = state.next_temporary
                    state.next_temporary = slot + 1u64
                    append_text(ref state.output, f"ly_array *t{slot} = &((ly_array *)t{temporary}->data)[{index}];\n*t{slot} = (ly_array){{0}};\n")
                    emission_array_store(ref state, source, child!, slot, value,
                        semantic_fresh_array(source, child!))
                } else {
                    let c_type = emission_storage_type(element)
                    append_text(ref state.output, f"(({c_type} *)t{temporary}->data)[{index}] = ")
                    if (element.kind is ScalarKind.Class
                        && element.class_symbol.get_child()!.counted_class) {
                        let object_class = element.class_symbol.get_child()!
                        append_text(ref state.output, f"ly_c{object_class.emission_ordinal}_retain(t{value}, ")
                        emission_site(ref state.output, source, child!)
                        append_text(ref state.output, ")")
                    } else {
                        append_text(ref state.output, f"t{value}")
                    }
                    append_text(ref state.output, ";\n")
                }
                index += 1u64
                // Publish only the successfully initialized prefix.
                append_text(ref state.output, f"t{temporary}->length = {index};\n")
                child = child!.parent.get_next()
            }
        } else if node.kind is SyntaxKind.Call {
            append_text(ref state.output, f"*t{temporary} = ")
            emission_call(ref state, source, node, values, start, count, temporary)?
            append_text(ref state.output, ";\n")
        } else if (node.kind is SyntaxKind.Unary) && semantic_text(source, node, "copy") {
            let value = values[start]
            emission_array_store(ref state, source, node.children.get_first()!, temporary, value, false)
        } else {
            let analysis = source.sources.get_parent()!.analysis.get_child()!
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, node), 401u32, "Unsupported array expression during emission."))
        }
    }
    return Result<unit>.Ok(())
}

// Convert only after preserving the sign: unsigned conversion alone would hide
// a negative index. Safe mode checks both the sign and initialized length.
func emission_array_index(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, receiver: u64, index: u64) {
    append_text(ref state.output, f"ly_array_index(*t{receiver}, (uint64_t)t{index}, ")
    let operand = node.children.get_last()!
    if semantic_signed(operand.fact!.semantic_type.kind) {
        append_text(ref state.output, f"t{index} < 0")
    } else {
        append_text(ref state.output, "false")
    }
    append_text(ref state.output, ", ")
    emission_site(ref state.output, source, node)
    append_text(ref state.output, ")")
}

// Methods select their receiver before evaluating the sole argument. The checker
// records the operation, so emission never reinterprets a member's spelling.
func emission_array_method(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, temporary: u64) -> Result<unit> {
    let callee: SyntaxNode = node.children.get_first()!
    let receiver_node: SyntaxNode = callee.children.get_first()!
    let argument_node: SyntaxNode = callee.parent.get_next()!
    let receiver = emission_expression(ref state, source, receiver_node)?
    let argument = emission_expression(ref state, source, argument_node)?
    let semantic_type = receiver_node.fact!.semantic_type
    let element = semantic_type.element.get_parent()!
    let operation = node.fact!.array_operation
    if operation is ArrayOperation.Reserve {
        append_text(ref state.output, f"ly_array_reserve(t{receiver}, t{argument}, ")
        emission_array_element_size(ref state.output, semantic_type)
        append_text(ref state.output, ", ")
        emission_site(ref state.output, source, callee)
        append_text(ref state.output, ");\n")
    } else if operation is ArrayOperation.Resize || operation is ArrayOperation.Truncate {
        let depth = emission_array_depth(semantic_type)
        var scalar = element
        while scalar.kind is ScalarKind.Array {
            scalar = scalar.element.get_parent()!
        }
        let c_type = emission_storage_type(scalar)
        let resize = emission_array_operation(semantic_type, "resize")
        append_text(ref state.output, f"{resize}(t{receiver}, t{argument}, {depth}u, sizeof({c_type}), ")
        if operation is ArrayOperation.Truncate {
            append_text(ref state.output, "true, ")
        } else {
            append_text(ref state.output, "false, ")
        }
        emission_site(ref state.output, source, callee)
        append_text(ref state.output, ");\n")
    } else {
        // A nested element may borrow from this very array. Stage an independent
        // owner before reserve relocates descriptors, then transfer into the slot.
        var staged = argument
        if element.kind is ScalarKind.Array {
            staged = emission_array_owner(ref state, element, false)
            emission_array_store(ref state, source, argument_node, staged, argument,
                semantic_fresh_array(source, argument_node))
        }
        // This is allocation integrity, not an optional safe-mode precondition.
        append_text(ref state.output, f"if (t{receiver}->length == UINT64_MAX) ly_fail(\"LYR007\", ")
        emission_site(ref state.output, source, callee)
        append_text(ref state.output, ", \"array size is not representable\");\n")
        append_text(ref state.output, f"uint64_t n{temporary} = t{receiver}->length;\n")
        append_text(ref state.output, f"ly_array_reserve(t{receiver}, n{temporary} + 1, ")
        emission_array_element_size(ref state.output, semantic_type)
        append_text(ref state.output, ", ")
        emission_site(ref state.output, source, callee)
        append_text(ref state.output, ");\n")
        if element.kind is ScalarKind.Array {
            append_text(ref state.output, f"((ly_array *)t{receiver}->data)[n{temporary}] = *t{staged};\n")
            append_text(ref state.output, f"*t{staged} = (ly_array){{0}};\n")
        } else {
            let c_type = emission_storage_type(element)
            append_text(ref state.output, f"(({c_type} *)t{receiver}->data)[n{temporary}] = ")
            if (element.kind is ScalarKind.Class
                && element.class_symbol.get_child()!.counted_class) {
                let object_class = element.class_symbol.get_child()!
                append_text(ref state.output, f"ly_c{object_class.emission_ordinal}_retain(t{argument}, ")
                emission_site(ref state.output, source, callee)
                append_text(ref state.output, ")")
            } else {
                append_text(ref state.output, f"({c_type})t{argument}")
            }
            append_text(ref state.output, ";\n")
        }
        // Cleanup sees only initialized elements, including after nested transfer.
        append_text(ref state.output, f"t{receiver}->length = n{temporary} + 1;\n")
    }
    append_text(ref state.output, f"ly_unit t{temporary} = (ly_unit){{0}};\n")
    return Result<unit>.Ok(())
}

// Scalar arrays keep the generic runtime; nominal leaves use their declared
// class helper family. No runtime registry or per-element indirect call exists.
func emission_array_operation(semantic_type: SemanticType, operation: [u8]) -> [u8] {
    var leaf = semantic_type
    while leaf.kind is ScalarKind.Array {
        leaf = leaf.element.get_parent()!
    }
    if leaf.kind is ScalarKind.Class {
        let object_class = leaf.class_symbol.get_child()!
        return f"ly_c{object_class.emission_ordinal}_array_{operation}"
    }
    return f"ly_array_{operation}"
}
