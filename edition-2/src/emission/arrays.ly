package compiler

import "common"
func emission_array_depth(semantic_type: SemanticType) -> u64 {
    var element = semantic_type
    var depth = 0u64
    while element.kind is ScalarKind.Array {
        depth += 1u64
        element = element.element.get_parent()!
    }
    return depth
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
        return f"ly_c{object_class.output_id}_array_{operation}"
    }
    return f"ly_array_{operation}"
}

// A Local is a slot. Every other Address already holds a C pointer.
func emission_pointer(node: IrNode) -> bool {
    return node.result is Address && !(node.kind is Local)
}

func emission_array(state: ref EmissionState, source: SourceFile, node: IrNode) -> Result<unit> {
    let kind = node.kind
    let id = node.output_id
    if kind is NewArray {
        if node.origin == null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing allocation site"))
        }
        let element = node.semantic_type.get_parent()!.element.get_parent()!
        let c_type = emission_storage_type(element)
        append_text(ref state.output, f"t{id} = ly_array_new(")
        match node.literal {
            Bytes(spelling) => {
                // The C terminator isn't part of the mutable byte array.
                let constant = source.sources.get_parent()!.constants.get(spelling)!
                let label = constant.ordinal
                append_text(ref state.output, f"sizeof(c{label}) - 1, 1, ")
                emission_site(ref state.output, source, node.origin!)
                append_text(ref state.output, f");\nif (t{id}.capacity) memcpy(t{id}.data, c{label}, sizeof(c{label}) - 1);\n")
                append_text(ref state.output, f"t{id}.length = t{id}.capacity;\n")
            }
            _ => {
                let count = node.operands.get_count()
                append_text(ref state.output, f"{count}, sizeof({c_type}), ")
                emission_site(ref state.output, source, node.origin!)
                append_text(ref state.output, ");\n")
                var cursor = node.operands.get_first()
                var index = 0u64
                while cursor != null {
                    let slot: IrOperand = cursor!
                    let value = slot.definition.get_parent()!.output_id
                    append_text(ref state.output, f"(({c_type} *)t{id}.data)[{index}] = t{value};\n")
                    index += 1u64
                    cursor = slot.consumer.get_next()
                }
                // No calls between installation of transferred elements and publication.
                append_text(ref state.output, f"t{id}.length = {count};\n")
            }
        }
        return Result<unit>.Ok(())
    }
    let holder: IrNode = node.operands.get_first()!.definition.get_parent()!
    let array = holder.semantic_type.get_parent()!
    let receiver = holder.output_id
    let pointer = emission_pointer(holder)
    let place = if pointer { f"(*t{receiver})" } else { f"t{receiver}" }
    if kind is Move {
        append_text(ref state.output, f"t{id} = {place};\n{place} = (ly_array){{0}};\n")
    } else if kind is FreeArray {
        let depth = emission_array_depth(array)
        append_text(ref state.output, f"ly_array_drop(&{place}, {depth});\n")
    } else if kind is ArrayLength || kind is ArrayCapacity {
        let field = if kind is ArrayLength { "length" } else { "capacity" }
        append_text(ref state.output, f"t{id} = {place}.{field};\n")
    } else {
        if node.origin == null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing array operation site"))
        }
        let origin: SyntaxNode = node.origin!
        let last: IrNode = node.operands.get_last()!.definition.get_parent()!
        let value = last.output_id
        let element = array.element.get_parent()!
        let c_type = emission_storage_type(element)
        if kind is SelectIndex {
            append_text(ref state.output, f"t{id} = &(({c_type} *){place}.data)[ly_array_index({place}, (uint64_t)t{value}, ")
            let signed = semantic_signed(last.semantic_type.get_parent()!.kind)
            append_text(ref state.output, if signed { f"t{value} < 0" } else { "false" })
            append_text(ref state.output, ", ")
            emission_site(ref state.output, source, origin)
            append_text(ref state.output, ")];\n")
        } else if kind is ArrayPush || kind is ArrayReserve {
            // The second operand is already a value, even for a.push(a[0]).
            if kind is ArrayPush {
                append_text(ref state.output, f"if ({place}.length == UINT64_MAX) ly_fail(\"LYR007\", ")
                emission_site(ref state.output, source, origin)
                append_text(ref state.output, ", \"array size is not representable\");\n")
            }
            let required = if kind is ArrayPush { f"{place}.length + 1" } else { f"t{value}" }
            append_text(ref state.output, f"ly_array_reserve(&{place}, {required}, sizeof({c_type}), ")
            emission_site(ref state.output, source, origin)
            append_text(ref state.output, ");\n")
            if kind is ArrayPush {
                append_text(ref state.output, f"(({c_type} *){place}.data)[{place}.length] = t{value};\n{place}.length++;\n")
            }
            append_text(ref state.output, f"t{id} = (ly_unit){{0}};\n")
        } else {
            var leaf = element
            var depth = 1u64
            while leaf.kind is Array {
                leaf = leaf.element.get_parent()!
                depth += 1u64
            }
            let scalar = emission_storage_type(leaf)
            if kind is Copy {
                append_text(ref state.output, f"t{id} = ly_array_copy({place}, {depth}, sizeof({scalar}), ")
            } else if kind is ArrayResize || kind is ArrayTruncate {
                let truncate = if kind is ArrayTruncate { "true" } else { "false" }
                append_text(ref state.output, f"ly_array_resize(&{place}, t{value}, {depth}, sizeof({scalar}), {truncate}, ")
            } else {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Unknown IR array operation"))
            }
            emission_site(ref state.output, source, origin)
            append_text(ref state.output, ");\n")
            if !(kind is Copy) {
                append_text(ref state.output, f"t{id} = (ly_unit){{0}};\n")
            }
        }
    }
    return Result<unit>.Ok(())
}
