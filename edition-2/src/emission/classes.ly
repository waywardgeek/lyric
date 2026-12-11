package compiler
import "common"

// Class storage has no runtime type registry. Its checked declaration determines
// each field and the existing emission ordinal supplies deterministic C names.
// All allocation checks remain active in unsafe programs.
func emission_class_handle(output: ref [u8], object_class: SemanticSymbol,
    layout: ClassLayout) {
    let id = object_class.emission_ordinal
    if layout is ClassLayout.Aos {
        append_text(ref output, f"typedef struct ly_c{id}_record *ly_c{id};\n")
    } else {
        append_text(ref output, f"typedef uint32_t ly_c{id};\n")
    }
}

func emission_class_storage(output: ref [u8], object_class: SemanticSymbol,
    layout: ClassLayout) {
    let id = object_class.emission_ordinal
    let declaration: SyntaxNode = object_class.declaration.get_child()!
    if layout is ClassLayout.Aos {
        append_text(ref output, f"struct ly_c{id}_record {{\n    ly_c{id} next;\n    uint64_t refs;\n    unsigned char state;\n")
    } else {
        append_text(ref output, f"typedef struct {{\n    uint32_t next;\n    uint64_t refs;\n    unsigned char state;\n}} ly_c{id}_meta;\n")
        append_text(ref output, f"static ly_c{id}_meta *ly_c{id}_slots;\n")
    }
    var cursor: SyntaxNode? = declaration.children.get_first()
    while cursor != null {
        let node: SyntaxNode = cursor!
        if node.kind is SyntaxKind.Field {
            let field = node.declared_symbol.get_parent()!
            if layout is ClassLayout.Aos {
                append_text(ref output, "    ")
            } else {
                append_text(ref output, "static ")
            }
            append_text(ref output, emission_storage_type(field.semantic_type!))
            if layout is ClassLayout.Aos {
                append_text(ref output, f" f{field.emission_ordinal};\n")
            } else {
                append_text(ref output, f" *ly_f{field.emission_ordinal};\n")
            }
        }
        cursor = node.parent.get_next()
    }
    if layout is ClassLayout.Aos {
        append_text(ref output, f"}};\nstatic ly_array ly_c{id}_chunks;\nstatic ly_c{id} ly_c{id}_free;\n")
    } else {
        append_text(ref output, f"static uint64_t ly_c{id}_capacity;\nstatic uint64_t ly_c{id}_used = 1;\nstatic uint32_t ly_c{id}_free;\n")
    }
    append_text(ref output, f"static ly_c{id} ly_c{id}_new(ly_site site) {{\n")
    if layout is ClassLayout.Aos {
        // Only an exhausted free chain allocates another 64 stable records.
        // The directory owns chunk addresses, never individual object payloads.
        append_text(ref output, f"    if (!ly_c{id}_free) {{\n")
        append_text(ref output, f"        struct ly_c{id}_record *chunk = ly_array_new(64, sizeof(*chunk), site).data;\n")
        append_text(ref output, "        memset(chunk, 0, 64 * sizeof(*chunk));\n")
        append_text(ref output, f"        if (ly_c{id}_chunks.length == UINT64_MAX) ly_fail(\"LYR007\", site, \"allocation too large\");\n")
        append_text(ref output, f"        if (ly_c{id}_chunks.length == ly_c{id}_chunks.capacity) {{\n")
        append_text(ref output, f"            if (ly_c{id}_chunks.capacity > UINT64_MAX / 2) {{\n                ly_fail(\"LYR007\", site, \"allocation too large\");\n            }}\n")
        append_text(ref output, f"            uint64_t count = ly_c{id}_chunks.capacity ? ly_c{id}_chunks.capacity * 2 : 1;\n")
        append_text(ref output, f"            ly_array directory = ly_array_new(count, sizeof(ly_c{id}), site);\n")
        append_text(ref output, f"            directory.length = ly_c{id}_chunks.length;\n")
        append_text(ref output, f"            if (directory.length) {{\n                memcpy(directory.data, ly_c{id}_chunks.data, (size_t)directory.length * sizeof(ly_c{id}));\n            }}\n")
        append_text(ref output, f"            free(ly_c{id}_chunks.data);\n            ly_c{id}_chunks = directory;\n        }}\n")
        append_text(ref output, f"        ((struct ly_c{id}_record **)ly_c{id}_chunks.data)[ly_c{id}_chunks.length++] = chunk;\n")
        append_text(ref output, "        for (unsigned i = 0; i < 63; ++i) chunk[i].next = &chunk[i + 1];\n")
        append_text(ref output, f"        ly_c{id}_free = chunk;\n    }}\n")
        append_text(ref output, f"    ly_c{id} result = ly_c{id}_free;\n    ly_c{id}_free = result->next;\n")
        append_text(ref output, "    memset(result, 0, sizeof(*result));\n    result->state = 1;\n    result->refs = 1;\n")
    } else {
        // Zero is permanently reserved. Grow each column to exactly the same
        // doubled capacity; fail-fast allocation means no partial pool escapes.
        append_text(ref output, f"    uint32_t result;\n    if (ly_c{id}_free) {{\n")
        append_text(ref output, f"        result = ly_c{id}_free;\n        ly_c{id}_free = ly_c{id}_slots[result].next;\n    }} else {{\n")
        append_text(ref output, f"        if (ly_c{id}_used > UINT32_MAX) ly_fail(\"LYR007\", site, \"allocation too large\");\n")
        append_text(ref output, f"        if (ly_c{id}_used == ly_c{id}_capacity || !ly_c{id}_capacity) {{\n")
        append_text(ref output, f"            uint64_t count = ly_c{id}_capacity ? ly_c{id}_capacity * 2 : 2;\n")
        append_text(ref output, f"            ly_c{id}_meta *slots = ly_array_new(count, sizeof(*slots), site).data;\n")
        append_text(ref output, "            memset(slots, 0, (size_t)count * sizeof(*slots));\n")
        append_text(ref output, f"            if (ly_c{id}_capacity) memcpy(slots, ly_c{id}_slots, (size_t)ly_c{id}_capacity * sizeof(*slots));\n")
        append_text(ref output, f"            free(ly_c{id}_slots);\n            ly_c{id}_slots = slots;\n")
        cursor = declaration.children.get_first()
        while cursor != null {
            let node: SyntaxNode = cursor!
            if node.kind is SyntaxKind.Field {
                let field = node.declared_symbol.get_parent()!
                append_text(ref output, "            ")
                append_text(ref output, emission_storage_type(field.semantic_type!))
                append_text(ref output, f" *field{field.emission_ordinal} = ly_array_new(count, sizeof(*field{field.emission_ordinal}), site).data;\n")
                append_text(ref output, f"            memset(field{field.emission_ordinal}, 0, (size_t)count * sizeof(*field{field.emission_ordinal}));\n")
                append_text(ref output, f"            if (ly_c{id}_capacity) memcpy(field{field.emission_ordinal}, ly_f{field.emission_ordinal}, (size_t)ly_c{id}_capacity * sizeof(*field{field.emission_ordinal}));\n")
                append_text(ref output, f"            free(ly_f{field.emission_ordinal});\n            ly_f{field.emission_ordinal} = field{field.emission_ordinal};\n")
            }
            cursor = node.parent.get_next()
        }
        append_text(ref output, f"            ly_c{id}_capacity = count;\n        }}\n        result = (uint32_t)ly_c{id}_used++;\n    }}\n")
        append_text(ref output, f"    ly_c{id}_slots[result] = (ly_c{id}_meta){{0}};\n    ly_c{id}_slots[result].state = 1;\n    ly_c{id}_slots[result].refs = 1;\n")
        cursor = declaration.children.get_first()
        while cursor != null {
            let node: SyntaxNode = cursor!
            if node.kind is SyntaxKind.Field {
                let field = node.declared_symbol.get_parent()!
                append_text(ref output, f"    memset(&ly_f{field.emission_ordinal}[result], 0, sizeof(ly_f{field.emission_ordinal}[result]));\n")
            }
            cursor = node.parent.get_next()
        }
    }
    append_text(ref output, "    return result;\n}\n")
}

// Field identity already carries its deterministic emission ordinal. No class
// lookup or address reconstruction is needed beyond the selected layout.
func emission_field_place(output: ref [u8], field: SemanticSymbol,
    receiver: u64, layout: ClassLayout) {
    let id = field.emission_ordinal
    if layout is ClassLayout.Aos {
        append_text(ref output, f"t{receiver}->f{id}")
    } else {
        append_text(ref output, f"ly_f{id}[t{receiver}]")
    }
}

// Finalization runs while the slot is unavailable for reuse. No SoA metadata or
// field address survives the hook: user code can grow this class's columns.
func emission_class_destroy(output: ref [u8], object_class: SemanticSymbol,
    layout: ClassLayout) {
    let id = object_class.emission_ordinal
    append_text(ref output, f"static void ly_c{id}_destroy(ly_c{id} value, ly_site site) {{\n")
    if layout is ClassLayout.Aos {
        append_text(ref output, "    if (!value || value->state != 1) {\n")
    } else {
        append_text(ref output, f"    if (!value || value >= ly_c{id}_used || ly_c{id}_slots[value].state != 1) {{\n")
    }
    append_text(ref output, "        ly_fail(\"LYR009\", site, \"invalid object destruction\");\n    }\n")
    if layout is ClassLayout.Aos {
        append_text(ref output, "    value->state = 2;\n")
    } else {
        append_text(ref output, f"    ly_c{id}_slots[value].state = 2;\n")
    }
    let hook = object_class.finalizer.get_child()
    if hook != null {
        append_text(ref output, f"    (void)f{hook!.emission_ordinal}(value);\n")
    }
    var cursor: SyntaxNode? = object_class.declaration.get_child()!.children.get_last()
    while cursor != null {
        let node: SyntaxNode = cursor!
        cursor = node.parent.get_previous()
        if node.kind is SyntaxKind.Field {
            let field = node.declared_symbol.get_parent()!
            let semantic_type = field.semantic_type!
            if semantic_type.kind is ScalarKind.Array {
                let ordinal = field.emission_ordinal
                let depth = emission_array_depth(semantic_type)
                if layout is ClassLayout.Aos {
                    append_text(ref output, f"    ly_array saved{ordinal} = value->f{ordinal};\n    value->f{ordinal} = (ly_array){{0}};\n")
                } else {
                    append_text(ref output, f"    ly_array saved{ordinal} = ly_f{ordinal}[value];\n    ly_f{ordinal}[value] = (ly_array){{0}};\n")
                }
                append_text(ref output, f"    ly_array_drop(&saved{ordinal}, {depth});\n")
            }
        }
    }
    if layout is ClassLayout.Aos {
        append_text(ref output, f"    value->state = 0;\n    value->next = ly_c{id}_free;\n    ly_c{id}_free = value;\n")
    } else {
        append_text(ref output, f"    ly_c{id}_slots[value].state = 0;\n    ly_c{id}_slots[value].next = ly_c{id}_free;\n    ly_c{id}_free = value;\n")
    }
    append_text(ref output, "}\n")
    if object_class.counted_class {
        // Retain the new RHS before releasing an old destination: the two
        // handles may denote the same object during self-assignment.
        append_text(ref output, f"static ly_c{id} ly_c{id}_retain(ly_c{id} value, ly_site site) {{\n")
        append_text(ref output, "    if (!value) {\n        return value;\n    }\n")
        if layout is ClassLayout.Aos {
            append_text(ref output, "    if (value->refs == UINT64_MAX) {\n")
        } else {
            append_text(ref output, f"    if (ly_c{id}_slots[value].refs == UINT64_MAX) {{\n")
        }
        append_text(ref output, "        ly_fail(\"LYR007\", site, \"allocation too large\");\n    }\n")
        if layout is ClassLayout.Aos {
            append_text(ref output, "    ++value->refs;\n")
        } else {
            append_text(ref output, f"    ++ly_c{id}_slots[value].refs;\n")
        }
        append_text(ref output, "    return value;\n}\n")
        // Clear the obligation before user finalization. No SoA metadata
        // pointer is saved across destroy, which may relocate the columns.
        append_text(ref output, f"static void ly_c{id}_release(ly_c{id} *holder, ly_site site) {{\n")
        append_text(ref output, f"    ly_c{id} value = *holder;\n    *holder = 0;\n")
        append_text(ref output, "    if (!value) {\n        return;\n    }\n")
        if layout is ClassLayout.Aos {
            append_text(ref output, "    if (--value->refs == 0) {\n")
        } else {
            append_text(ref output, f"    if (--ly_c{id}_slots[value].refs == 0) {{\n")
        }
        append_text(ref output, f"        ly_c{id}_destroy(value, site);\n    }}\n}}\n")
    }
}

// Nominal leaf operations share the ordinary array shape. Counted leaves own
// one reference per initialized slot; ordinary handles remain nonowning.
func emission_class_arrays(output: ref [u8], source: SourceFile,
    object_class: SemanticSymbol) {
    let id = object_class.emission_ordinal
    append_text(ref output, f"static const ly_site ly_c{id}_array_site = ")
    emission_site(ref output, source, object_class.declaration.get_child()!)
    append_text(ref output, ";\n")
    append_text(ref output, f"static void ly_c{id}_array_drop(ly_array *array, unsigned depth) {{\n")
    append_text(ref output, f"    ly_array saved = *array;\n")
    append_text(ref output, f"    *array = (ly_array){{0}};\n")
    append_text(ref output, f"    if (depth > 1) {{\n")
    append_text(ref output, f"        ly_array *children = (ly_array *)saved.data;\n")
    append_text(ref output, f"        for (uint64_t i = saved.length; i > 0; --i) {{\n")
    append_text(ref output, f"            ly_c{id}_array_drop(&children[i - 1], depth - 1);\n")
    append_text(ref output, f"        }}\n")
    append_text(ref output, f"    }}\n")
        if object_class.counted_class {
        append_text(ref output, f"    else {{\n")
        append_text(ref output, f"        ly_c{id} *items = (ly_c{id} *)saved.data;\n")
        append_text(ref output, f"        for (uint64_t i = saved.length; i > 0; --i) {{\n")
        append_text(ref output, f"            ly_c{id}_release(&items[i - 1], ly_c{id}_array_site);\n")
        append_text(ref output, f"        }}\n")
        append_text(ref output, f"    }}\n")
        }
    append_text(ref output, f"    free(saved.data);\n")
    append_text(ref output, f"}}\n")
    append_text(ref output, f"static ly_array ly_c{id}_array_copy(ly_array source, unsigned depth, size_t leaf_size, ly_site site) {{\n")
    append_text(ref output, f"    (void)leaf_size;\n")
    append_text(ref output, f"    size_t stride = depth > 1 ? sizeof(ly_array) : sizeof(ly_c{id});\n")
    append_text(ref output, f"    ly_array result = ly_array_new(source.length, stride, site);\n")
    append_text(ref output, f"    if (depth > 1) {{\n")
    append_text(ref output, f"        ly_array *from = (ly_array *)source.data;\n")
    append_text(ref output, f"        ly_array *to = (ly_array *)result.data;\n")
    append_text(ref output, f"        for (uint64_t i = 0; i < source.length; ++i) {{\n")
    append_text(ref output, f"            to[i] = ly_c{id}_array_copy(from[i], depth - 1, sizeof(ly_c{id}), site);\n")
    append_text(ref output, f"            result.length = i + 1;\n")
    append_text(ref output, f"        }}\n")
    append_text(ref output, f"    }} else {{\n")
    append_text(ref output, f"        ly_c{id} *from = (ly_c{id} *)source.data;\n")
    append_text(ref output, f"        ly_c{id} *to = (ly_c{id} *)result.data;\n")
    append_text(ref output, f"        for (uint64_t i = 0; i < source.length; ++i) {{\n")
        if object_class.counted_class {
        append_text(ref output, f"            to[i] = ly_c{id}_retain(from[i], site);\n" )
        } else {
    append_text(ref output, f"            to[i] = from[i];\n" )
    }
    append_text(ref output, f"            result.length = i + 1;\n")
    append_text(ref output, f"        }}\n")
    append_text(ref output, f"    }}\n")
    append_text(ref output, f"    return result;\n")
    append_text(ref output, f"}}\n")
    append_text(ref output, f"static void ly_c{id}_array_resize(ly_array *array, uint64_t length, unsigned depth,\n")
    append_text(ref output, f"    size_t leaf_size, bool truncate_only, ly_site site) {{\n")
    append_text(ref output, f"    (void)leaf_size;\n")
    append_text(ref output, f"    if (truncate_only && length >= array->length) {{\n")
    append_text(ref output, f"        return;\n")
    append_text(ref output, f"    }}\n")
    append_text(ref output, f"    if (depth == 1 && length > array->length) {{\n")
    append_text(ref output, f"        ly_fail(\"LYR011\", site, \"array element has no default value\");\n")
    append_text(ref output, f"    }}\n")
    append_text(ref output, f"    if (length < array->length) {{\n")
    append_text(ref output, f"        uint64_t previous = array->length;\n")
    append_text(ref output, f"        array->length = length;\n")
    append_text(ref output, f"        if (depth > 1) {{\n")
    append_text(ref output, f"            ly_array *children = (ly_array *)array->data;\n")
    append_text(ref output, f"            for (uint64_t i = previous; i > length; --i) {{\n")
    append_text(ref output, f"                ly_c{id}_array_drop(&children[i - 1], depth - 1);\n")
    append_text(ref output, f"            }}\n")
    append_text(ref output, f"        }}\n")
        if object_class.counted_class {
        append_text(ref output, f"        else {{\n")
        append_text(ref output, f"            ly_c{id} *items = (ly_c{id} *)array->data;\n")
        append_text(ref output, f"            for (uint64_t i = previous; i > length; --i) {{\n")
        append_text(ref output, f"                ly_c{id}_release(&items[i - 1], site);\n")
        append_text(ref output, f"            }}\n")
        append_text(ref output, f"        }}\n")
        }
    append_text(ref output, f"    }} else if (length > array->length) {{\n")
    append_text(ref output, f"        ly_array_reserve(array, length, sizeof(ly_array), site);\n")
    append_text(ref output, f"        ly_array *children = (ly_array *)array->data;\n")
    append_text(ref output, f"        for (uint64_t i = array->length; i < length; ++i) {{\n")
    append_text(ref output, f"            children[i] = (ly_array){{0}};\n")
    append_text(ref output, f"        }}\n")
    append_text(ref output, f"        array->length = length;\n")
    append_text(ref output, f"    }}\n")
    append_text(ref output, f"    if (!truncate_only && length == 0) {{\n")
    append_text(ref output, f"        free(array->data);\n")
    append_text(ref output, f"        *array = (ly_array){{0}};\n")
    append_text(ref output, f"    }}\n")
    append_text(ref output, f"}}\n")
}
