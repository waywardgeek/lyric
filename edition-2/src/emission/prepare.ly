package compiler
import "common"

// Discover every record, including those behind array descriptors.
// Membership fixes its C name before we visit its dependencies.
func emission_record(program: IrProgram, selected: SemanticType) {
    let root = semantic_array_leaf(selected)
    if (root.kind is Tuple || root.kind is Struct) && root.type_output.get_parent() == null {
        program.output_types.append(root)
    }
}

// Inline children already have their answer when we define a parent.
// An array owns its descriptor backing regardless of its leaf policy.
func emission_managed(t: SemanticType) -> bool {
    if t.kind is Nullable {
        return t.element.get_parent()!.class_symbol.get_child()!.counted_class
    }
    if t.kind is Class {
        let owner: SemanticSymbol = t.class_symbol.get_child()!
        return owner.counted_class
    }
    return t.kind is Array || t.output_managed
}

// One class helper serves both canonical leaf types, with strict non-null retention.
func emission_copy_policy(leaf: SemanticType) -> [u8] {
    if leaf.kind is Nullable { return "true, " }
    if leaf.kind is Class { return "false, " }
    return ""
}

// The input record is borrowed. Replace each owning descriptor in the
// result with a deep copy; never release the borrowed bits it started with.
func emission_record_operations(var output: [u8], record: SemanticType) {
    let name = emission_storage_type(record)
    append_text(output, f"static inline {name} {name}_copy({name} value, ly_site site) {{\n")
    var field = 0u64
    while field < semantic_part_count(record) {
        let part = semantic_part(record, field)
        if part.kind is Array {
            var leaf = part
            var depth = 0u64
            while leaf.kind is Array {
                leaf = leaf.element.get_parent()!
                depth += 1u64
            }
            let scalar = emission_storage_type(leaf)
            if emission_managed(leaf) {
                let policy = emission_copy_policy(leaf)
                append_text(output, f"    value.f{field} = {scalar}_array_copy(value.f{field}, {depth}, {policy}site);\n")
            } else {
                append_text(output, f"    value.f{field} = ly_array_copy(value.f{field}, {depth}, sizeof({scalar}), site);\n")
            }
        } else if emission_managed(part) {
            let nested = emission_storage_type(part)
            let action = if part.kind is Class || part.kind is Nullable { "retain" } else { "copy" }
            if part.kind is Nullable {
                append_text(output, f"    if (value.f{field}) ")
            }
            append_text(output, f"    value.f{field} = {nested}_{action}(value.f{field}, site);\n")
        }
        field += 1u64
    }
    append_text(output, "    return value;\n}\n")
    // Detach before a finalizer can relocate the original storage.
    append_text(output, f"static inline void {name}_drop({name} *holder, ly_site site) {{\n")
    append_text(output, f"    {name} value = *holder;\n    *holder = ({name}){{0}};\n")
    field = 0u64
    while field < semantic_part_count(record) {
        let part = semantic_part(record, field)
        if part.kind is Array {
            var leaf = part
            var depth = 0u64
            while leaf.kind is Array {
                leaf = leaf.element.get_parent()!
                depth += 1u64
            }
            if emission_managed(leaf) {
                let scalar = emission_storage_type(leaf)
                append_text(output, f"    {scalar}_array_resize(&value.f{field}, 0, {depth}, false, site);\n")
            } else {
                append_text(output, f"    ly_array_drop(&value.f{field}, {depth});\n")
            }
        } else if emission_managed(part) {
            let nested = emission_storage_type(part)
            let action = if part.kind is Class || part.kind is Nullable { "release" } else { "drop" }
            append_text(output, f"    {nested}_{action}(&value.f{field}, site);\n")
        }
        field += 1u64
    }
    append_text(output, "}\n")
}

func emission_records(program: IrProgram, var output: [u8]) {
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        append_text(output, f"typedef struct ly_t{index} ly_t{index};\n")
        var field = 0u64
        while field < semantic_part_count(record) {
            emission_record(program, semantic_part(record, field))
            field += 1u64
        }
        index += 1u64
    }
    var order: [SemanticType] = []
    semantic_definition_order(program, order)
    index = 0u64
    while index < len(order) {
        let record: SemanticType = order[index]
        let name = emission_storage_type(record)
        append_text(output, f"struct {name} {{\n")
        let count = semantic_part_count(record)
        if count == 0u64 {
            // C11 has no empty record. This byte has no source-level field.
            append_text(output, "    uint8_t unused;\n")
        }
        var field = 0u64
        while field < count {
            let part = semantic_part(record, field)
            if emission_managed(part) {
                record.output_managed = true
            }
            let spelling = emission_storage_type(part)
            append_text(output, f"    {spelling} f{field};\n")
            field += 1u64
        }
        append_text(output, "};\n")
        index += 1u64
    }
}

// Retain and release definitions must be visible before record helpers.
func emission_record_helpers(program: IrProgram, var output: [u8]) {
    // Helper calls can cross descriptors in either direction.
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        if record.output_managed {
            let name = emission_storage_type(record)
            append_text(output, f"static inline {name} {name}_copy({name}, ly_site);\n")
            append_text(output, f"static inline void {name}_drop({name} *, ly_site);\n")
            if semantic_has_array(record) {
                append_text(output, f"static ly_array {name}_array_copy(ly_array, unsigned, ly_site);\n")
                append_text(output, f"static void {name}_array_resize(ly_array *, uint64_t, unsigned, bool, ly_site);\n")
            }
        }
        index += 1u64
    }
    index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        if record.output_managed {
            emission_record_operations(output, record)
            if semantic_has_array(record) {
                emission_managed_arrays(output, record)
            }
        }
        index += 1u64
    }
}

func emission_prepare(compilation: Compilation) {
    // Rebuild from the current graph, including literals introduced by edits.
    while compilation.constants.get_first() != null {
        compilation.constants.get_first()!.destroy()
    }
    let program = compilation.analysis.get_child()!.ir.get_child()!
    var current = program.functions.get_first()
    while current != null {
        let function: IrFunction = current!
        let owner = function.declaration.get_parent()!
        if owner.kind is Class {
            // Even a field never selected by a body needs a complete C type.
            let declaration: SyntaxNode = owner.declaration.get_child()!
            var member = declaration.children.get_first()
            while member != null {
                let child: SyntaxNode = member!
                member = child.parent.get_next()
                if child.kind is Field {
                    let field = child.declared_symbol.get_parent()!
                    emission_record(program, field.semantic_type!)
                }
            }
        }
        var item = function.nodes.get_first()
        while item != null {
            let node: IrNode = item!
            let selected = node.semantic_type.get_parent()
            if selected != null && semantic_aggregate(selected!.kind) {
                emission_record(program, selected!)
            }
            match node.literal {
                Bytes(spelling) => {
                    let constant = emission_constant(compilation, spelling)
                }
                _ => {}
            }
            item = node.function.get_next()
        }
        current = function.program.get_next()
    }
}
