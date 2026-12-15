package compiler

import "common"

// A Local is a slot. Every other Address already holds a C pointer.
func emission_pointer(node: IrNode) -> bool {
    return node.result is Address && !(node.kind is Local)
}

func emission_array(var output: [u8], source: SourceFile, node: IrNode) -> Result<unit> {
    let kind = node.kind
    let id = node.output_id
    if kind is BytesEqual {
        // Compare the saved subject directly with pooled bytes. An empty
        // array can have a null data pointer; don't pass it to memcmp.
        match node.literal {
            Bytes(spelling) => {
                let label = source.sources.get_parent()!.constants.get(spelling)!.ordinal
                let array = node.operands.get_first()!.definition.get_parent()!.output_id
                append_text(output, f"t{id} = t{array}.length == sizeof(c{label}) - 1 && ")
                append_text(output, f"(!t{array}.length || memcmp(t{array}.data, c{label}, sizeof(c{label}) - 1) == 0);\n")
                return Result<unit>.Ok(())
            }
            _ => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing pattern bytes")) }
        }
    }
    if kind is NewArray {
        if node.origin == null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing allocation site"))
        }
        let element = node.semantic_type.get_parent()!.element.get_parent()!
        let c_type = emission_storage_type(element)
        append_text(output, f"t{id} = ly_array_new(")
        match node.literal {
            Bytes(spelling) => {
                // The C terminator isn't part of the mutable byte array.
                let constant = source.sources.get_parent()!.constants.get(spelling)!
                let label = constant.ordinal
                append_text(output, f"sizeof(c{label}) - 1, 1, ")
                emission_site(output, source, node.origin!)
                append_text(output, f");\nif (t{id}.capacity) memcpy(t{id}.data, c{label}, sizeof(c{label}) - 1);\n")
                append_text(output, f"t{id}.length = t{id}.capacity;\n")
            }
            _ => {
                let count = node.operands.get_count()
                append_text(output, f"{count}, sizeof({c_type}), ")
                emission_site(output, source, node.origin!)
                append_text(output, ");\n")
                var cursor = node.operands.get_first()
                var index = 0u64
                while cursor != null {
                    let slot: IrOperand = cursor!
                    let value = slot.definition.get_parent()!.output_id
                    append_text(output, f"(({c_type} *)t{id}.data)[{index}] = t{value};\n")
                    index += 1u64
                    cursor = slot.consumer.get_next()
                }
                // No calls between installation of transferred elements and publication.
                append_text(output, f"t{id}.length = {count};\n")
            }
        }
        return Result<unit>.Ok(())
    }
    let holder: IrNode = node.operands.get_first()!.definition.get_parent()!
    let array = holder.semantic_type.get_parent()!
    let place = emission_place(source, holder)
    if array.kind is Tuple || array.kind is Struct || array.kind is Enum || array.kind is Union {
        let name = emission_storage_type(array)
        if kind is Move {
            append_text(output, f"t{id} = {place};\n{place} = ({name}){{0}};\n")
        } else if (kind is DropRecord || kind is DropEnum || kind is DropUnion) && node.origin != null {
            append_text(output, f"{name}_drop(&{place}, ")
            emission_site(output, source, node.origin!)
            append_text(output, ");\n")
        } else if kind is Copy && node.origin != null {
            append_text(output, f"t{id} = {name}_copy({place}, ")
            emission_site(output, source, node.origin!)
            append_text(output, ");\n")
        } else {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid tuple operation or missing site"))
        }
        return Result<unit>.Ok(())
    }
    if kind is Move {
        let empty = if array.kind is Class || array.kind is Nullable { "0" } else { "(ly_array){0}" }
        append_text(output, f"t{id} = {place};\n{place} = {empty};\n")
    } else if kind is ArrayLength || kind is ArrayCapacity {
        let field = if kind is ArrayLength { "length" } else { "capacity" }
        append_text(output, f"t{id} = {place}.{field};\n")
    } else {
        if node.origin == null && !(kind is FreeArray) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing array operation site"))
        }
        let last: IrNode = node.operands.get_last()!.definition.get_parent()!
        let value = last.output_id
        let element = array.element.get_parent()!
        let c_type = emission_storage_type(element)
        if kind is SelectNative {
            // The wrapper, not an array descriptor, guarantees extent and lifetime.
            append_text(output, f"t{id} = &({place})[t{value}];\n")
        } else if kind is SelectIndex {
            append_text(output, f"t{id} = &(({c_type} *){place}.data)[ly_array_index({place}, (uint64_t)t{value}, ")
            let signed = semantic_signed(last.semantic_type.get_parent()!.kind)
            append_text(output, if signed { f"t{value} < 0" } else { "false" })
            append_text(output, ", ")
            emission_site(output, source, node.origin!)
            append_text(output, ")];\n")
        } else if kind is ArrayPush || kind is ArrayReserve {
            // The second operand is already a value, even for a.push(a[0]).
            if kind is ArrayPush {
                append_text(output, f"if ({place}.length == UINT64_MAX) ly_fail(\"LYR007\", ")
                emission_site(output, source, node.origin!)
                append_text(output, ", \"array size is not representable\");\n")
            }
            let required = if kind is ArrayPush { f"{place}.length + 1" } else { f"t{value}" }
            append_text(output, f"ly_array_reserve(&{place}, {required}, sizeof({c_type}), ")
            emission_site(output, source, node.origin!)
            append_text(output, ");\n")
            if kind is ArrayPush {
                append_text(output, f"(({c_type} *){place}.data)[{place}.length] = t{value};\n{place}.length++;\n")
            }
            append_text(output, f"t{id} = (ly_unit){{0}};\n")
        } else {
            var leaf = element
            var depth = 1u64
            while leaf.kind is Array {
                leaf = leaf.element.get_parent()!
                depth += 1u64
            }
            let managed = semantic_owned_contents(leaf)
            if kind is FreeArray && !managed {
                append_text(output, f"ly_array_drop(&{place}, {depth});\n")
                return Result<unit>.Ok(())
            }
            if node.origin == null {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing array release site"))
            }
            let scalar = emission_storage_type(leaf)
            let prefix = if managed { scalar } else { "ly" }
            let size = if managed { "" } else { f"sizeof({scalar}), " }
            if kind is Copy {
                let argument = if managed { emission_copy_policy(leaf) } else { copy size }
                append_text(output, f"t{id} = {prefix}_array_copy({place}, {depth}, {argument}")
            } else if kind is ArrayResize || kind is ArrayTruncate || kind is FreeArray {
                // Reject before mutation, even when spare capacity exists or checks are off.
                if kind is ArrayResize && !semantic_has_default(element) {
                    append_text(output, f"if (t{value} > {place}.length) ly_fail(\"LYR011\", ")
                    emission_site(output, source, node.origin!)
                    append_text(output, ", \"array element has no default value\");\n")
                } else if kind is ArrayResize && (element.kind is Tuple || element.kind is Struct || element.kind is Enum || element.kind is NativePointer) {
                    // Reserve may relocate the backing. Fill the new suffix before
                    // publishing length, including dirty slots left by truncate.
                    let initial = emission_default(element)
                    append_text(output, f"if (t{value} > {place}.length) {{\n")
                    append_text(output, f"    ly_array_reserve(&{place}, t{value}, sizeof({c_type}), ")
                    emission_site(output, source, node.origin!)
                    append_text(output, ");\n")
                    append_text(output, f"    for (uint64_t i = {place}.length; i < t{value}; ++i) {{\n")
                    append_text(output, f"        (({c_type} *){place}.data)[i] = {initial};\n    }}\n")
                    append_text(output, f"    {place}.length = t{value};\n}} else ")
                }
                let truncate = if kind is ArrayTruncate { "true" } else { "false" }
                let length = if kind is FreeArray { "0" } else { f"t{value}" }
                append_text(output, f"{prefix}_array_resize(&{place}, {length}, {depth}, {size}{truncate}, ")
            } else {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Unknown IR array operation"))
            }
            emission_site(output, source, node.origin!)
            append_text(output, ");\n")
            if !(kind is Copy) && !(kind is FreeArray) {
                append_text(output, f"t{id} = (ly_unit){{0}};\n")
            }
        }
    }
    return Result<unit>.Ok(())
}
