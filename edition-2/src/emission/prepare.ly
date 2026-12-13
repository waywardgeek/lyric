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

// The input record is borrowed. Replace each owning descriptor in the
// result with a deep copy; never release the borrowed bits it started with.
func emission_record_operations(output: ref [u8], record: SemanticType) {
    let name = emission_storage_type(record)
    append_text(ref output, f"static inline {name} {name}_copy({name} value, ly_site site) {{\n")
    var field = 0u64
    while field < semantic_part_count(record) {
        if semantic_reference_part(record, field) {
            field += 1u64
            continue
        }
        let part = semantic_part(record, field)
        if part.kind is Array {
            var leaf = part
            var depth = 0u64
            while leaf.kind is Array {
                leaf = leaf.element.get_parent()!
                depth += 1u64
            }
            let scalar = emission_storage_type(leaf)
            if semantic_owned_contents(leaf) {
                append_text(ref output, f"    value.f{field} = {scalar}_array_copy(value.f{field}, {depth}, site);\n")
            } else {
                append_text(ref output, f"    value.f{field} = ly_array_copy(value.f{field}, {depth}, sizeof({scalar}), site);\n")
            }
        } else if semantic_owned_contents(part) {
            let nested = emission_storage_type(part)
            let action = if part.kind is Class { "retain" } else { "copy" }
            append_text(ref output, f"    value.f{field} = {nested}_{action}(value.f{field}, site);\n")
        }
        field += 1u64
    }
    append_text(ref output, "    return value;\n}\n")
    // Detach before a finalizer can relocate the original storage.
    append_text(ref output, f"static inline void {name}_drop({name} *holder, ly_site site) {{\n")
    append_text(ref output, f"    {name} value = *holder;\n    *holder = ({name}){{0}};\n")
    field = 0u64
    while field < semantic_part_count(record) {
        if semantic_reference_part(record, field) {
            field += 1u64
            continue
        }
        let part = semantic_part(record, field)
        if part.kind is Array {
            var leaf = part
            var depth = 0u64
            while leaf.kind is Array {
                leaf = leaf.element.get_parent()!
                depth += 1u64
            }
            if semantic_owned_contents(leaf) {
                let scalar = emission_storage_type(leaf)
                append_text(ref output, f"    {scalar}_array_resize(&value.f{field}, 0, {depth}, false, site);\n")
            } else {
                append_text(ref output, f"    ly_array_drop(&value.f{field}, {depth});\n")
            }
        } else if semantic_owned_contents(part) {
            let nested = emission_storage_type(part)
            let action = if part.kind is Class { "release" } else { "drop" }
            append_text(ref output, f"    {nested}_{action}(&value.f{field}, site);\n")
        }
        field += 1u64
    }
    append_text(ref output, "}\n")
}

func emission_records(program: IrProgram, output: ref [u8]) {
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        append_text(ref output, f"typedef struct ly_t{index} ly_t{index};\n")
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
        append_text(ref output, f"struct {name} {{\n")
        let count = semantic_part_count(record)
        if count == 0u64 {
            // C11 has no empty record. This byte has no source-level field.
            append_text(ref output, "    uint8_t unused;\n")
        }
        var field = 0u64
        while field < count {
            let spelling = emission_storage_type(semantic_part(record, field))
            append_text(ref output, "    ")
            if semantic_reference_part(record, field) {
                let symbol = record.class_symbol.get_child()!.member_scope.get_child()!.fields.get_at(field)
                if emission_const_scalar(symbol) {
                    append_text(ref output, "const ")
                }
                append_text(ref output, f"{spelling} *f{field};\n")
            } else {
                append_text(ref output, f"{spelling} f{field};\n")
            }
            field += 1u64
        }
        append_text(ref output, "};\n")
        index += 1u64
    }
}

// Retain and release definitions must be visible before record helpers.
func emission_record_helpers(program: IrProgram, output: ref [u8]) {
    // Helper calls can cross descriptors in either direction.
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        if semantic_owned_contents(record) {
            let name = emission_storage_type(record)
            append_text(ref output, f"static inline {name} {name}_copy({name}, ly_site);\n")
            append_text(ref output, f"static inline void {name}_drop({name} *, ly_site);\n")
            if record.arrays.get_first() != null {
                append_text(ref output, f"static ly_array {name}_array_copy(ly_array, unsigned, ly_site);\n")
                append_text(ref output, f"static void {name}_array_resize(ly_array *, uint64_t, unsigned, bool, ly_site);\n")
            }
        }
        index += 1u64
    }
    index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        if semantic_owned_contents(record) {
            emission_record_operations(ref output, record)
            if record.arrays.get_first() != null {
                emission_managed_arrays(ref output, record)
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
