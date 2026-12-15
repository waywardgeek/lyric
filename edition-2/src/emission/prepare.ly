package compiler
import "common"

// Discover every record, including those behind array descriptors.
// Membership fixes its C name before we visit its dependencies.
func emission_record(program: IrProgram, selected: SemanticType) {
    var root = semantic_array_leaf(selected)
    if root.kind is NativePointer {
        root = root.element.get_parent()!
    }
    if (root.kind is Tuple || root.kind is Struct || root.kind is Enum || root.kind is Union) && root.type_output.get_parent() == null {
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

// Copy one already selected field. The input bits are borrowed; replacing
// them with independent backing or a retain never releases those borrowed bits.
func emission_copy_part(var output: [u8], part: SemanticType, place: [u8], site: [u8]) {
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
            append_text(output, f"    {place} = {scalar}_array_copy({place}, {depth}, {policy}{site});\n")
        } else {
            append_text(output, f"    {place} = ly_array_copy({place}, {depth}, sizeof({scalar}), {site});\n")
        }
    } else if emission_managed(part) {
        let nested = emission_storage_type(part)
        let action = if part.kind is Class || part.kind is Nullable { "retain" } else { "copy" }
        if part.kind is Nullable {
            append_text(output, f"    if ({place}) ")
        }
        append_text(output, f"    {place} = {nested}_{action}({place}, {site});\n")
    }
}

// Release only selected, initialized storage. The containing holder has already
// been detached, so callbacks cannot invalidate this private field expression.
func emission_drop_part(var output: [u8], part: SemanticType, place: [u8]) {
    if part.kind is Array {
        var leaf = part
        var depth = 0u64
        while leaf.kind is Array {
            leaf = leaf.element.get_parent()!
            depth += 1u64
        }
        if emission_managed(leaf) {
            let scalar = emission_storage_type(leaf)
            append_text(output, f"    {scalar}_array_resize(&{place}, 0, {depth}, false, site);\n")
        } else {
            append_text(output, f"    ly_array_drop(&{place}, {depth});\n")
        }
    } else if emission_managed(part) {
        let nested = emission_storage_type(part)
        let action = if part.kind is Class || part.kind is Nullable { "release" } else { "drop" }
        append_text(output, f"    {nested}_{action}(&{place}, site);\n")
    }
}

// Ordinary records have every field active. Tagged records select their fields
// separately below; both reuse the same recursive field ownership operations.
func emission_record_operations(var output: [u8], record: SemanticType) {
    let name = emission_storage_type(record)
    append_text(output, f"static inline {name} {name}_copy({name} value, ly_site site) {{\n")
    var field = 0u64
    while field < semantic_part_count(record) {
        emission_copy_part(output, semantic_part(record, field), f"value.item{field}", "site")
        field += 1u64
    }
    append_text(output, "    return value;\n}\n")
    append_text(output, f"static inline void {name}_drop({name} *holder, ly_site site) {{\n")
    append_text(output, f"    {name} value = *holder;\n    *holder = ({name}){{0}};\n")
    field = 0u64
    while field < semantic_part_count(record) {
        emission_drop_part(output, semantic_part(record, field), f"value.item{field}")
        field += 1u64
    }
    append_text(output, "}\n")
}

// Zero is cleanup-empty, not a source variant. Copy/drop never inspect payload
// bytes unless the saved tag names that alternative. Drop detaches first.
func emission_tagged_cases(var output: [u8], record: SemanticType, dropping: bool) {
    if record.kind is Union {
        var index = 0u64
        while index < record.components.get_length() {
            let component = semantic_part(record, index)
            let tag = index + 1u64
            append_text(output, f"    case {tag}:\n")
            if dropping {
                emission_drop_part(output, component, f"value.payload.f{index}")
            } else {
                emission_copy_part(output, component, f"value.payload.f{index}", "site")
            }
            append_text(output, "        break;\n")
            index += 1u64
        }
        return
    }
    let owner = record.class_symbol.get_child()!
    var tag = 0u64
    var variant = owner.declaration.get_first()!.children.get_first()
    while variant != null {
        let syntax: SyntaxNode = variant!
        variant = syntax.parent.get_next()
        if syntax.kind is SyntaxKind.Variant {
            let symbol = syntax.declared_symbol.get_parent()!
            tag += 1u64
            let fields = symbol.member_scope.get_child()!
            append_text(output, f"    case {tag}:\n")
            var field = 0u64
            while field < fields.fields.get_length() {
                let part = fields.fields.get_at(field).semantic_type!
                if dropping {
                    emission_drop_part(output, part, f"value.payload.v{tag}.f{field}")
                } else {
                    emission_copy_part(output, part, f"value.payload.v{tag}.f{field}", "site")
                }
                field += 1u64
            }
            append_text(output, "        break;\n")
        }
    }
}

func emission_tagged_operations(var output: [u8], record: SemanticType) {
    let name = emission_storage_type(record)
    append_text(output, f"static inline {name} {name}_copy({name} value, ly_site site) {{\n")
    append_text(output, "    switch (value.tag) {\n")
    emission_tagged_cases(output, record, false)
    append_text(output, "    default: break;\n    }\n    return value;\n}\n")
    append_text(output, f"static inline void {name}_drop({name} *holder, ly_site site) {{\n")
    append_text(output, f"    {name} value = *holder;\n    *holder = ({name}){{0}};\n")
    append_text(output, "    switch (value.tag) {\n")
    emission_tagged_cases(output, record, true)
    append_text(output, "    default: break;\n    }\n}\n")
}

func emission_records(program: IrProgram, var output: [u8], shared: u64) {
    var index = 0u64
    // An alias, not a second C layout, for each header definition.
    while index < shared {
        let name = emission_native_type(program.output_types.get_at(index))
        append_text(output, f"typedef {name} ly_t{index};\n")
        index += 1u64
    }
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        append_text(output, f"typedef struct ly_t{index} ly_t{index};\n")
        if record.kind is Enum {
            let owner = record.class_symbol.get_child()!
            var variant = owner.declaration.get_first()!.children.get_first()
            while variant != null {
                let syntax: SyntaxNode = variant!
                variant = syntax.parent.get_next()
                if syntax.kind is SyntaxKind.Variant {
                    let fields = syntax.declared_symbol.get_parent()!.member_scope.get_child()!
                    var field = 0u64
                    while field < fields.fields.get_length() {
                        emission_record(program, fields.fields.get_at(field).semantic_type!)
                        field += 1u64
                    }
                }
            }
        } else {
            var field = 0u64
            while field < semantic_part_count(record) {
                emission_record(program, semantic_part(record, field))
                field += 1u64
            }
        }
        index += 1u64
    }
    var order: [SemanticType] = []
    semantic_definition_order(program, order)
    index = 0u64
    while index < len(order) {
        let record: SemanticType = order[index]
        if record.type_output.get_index() >= shared {
            emission_define_record(record, output)
        }
        index += 1u64
    }
}

func emission_define_record(record: SemanticType, var output: [u8]) {
    let name = emission_storage_type(record)
    append_text(output, f"struct {name} {{\n")
    if record.kind is Enum {
        append_text(output, "    uint64_t tag;\n    union {\n")
        let owner = record.class_symbol.get_child()!
        var tag = 0u64
        var variant = owner.declaration.get_first()!.children.get_first()
        while variant != null {
            let syntax: SyntaxNode = variant!
            variant = syntax.parent.get_next()
            if syntax.kind is SyntaxKind.Variant {
                let symbol = syntax.declared_symbol.get_parent()!
                tag += 1u64
                let fields = symbol.member_scope.get_child()!
                append_text(output, "        struct {\n")
                if fields.fields.get_length() == 0u64 {
                    append_text(output, "            uint8_t unused;\n")
                }
                var field = 0u64
                while field < fields.fields.get_length() {
                    let part = fields.fields.get_at(field).semantic_type!
                    if emission_managed(part) {
                        record.output_managed = true
                    }
                    let spelling = emission_storage_type(part)
                    append_text(output, f"            {spelling} f{field};\n")
                    field += 1u64
                }
                append_text(output, f"        }} v{tag};\n")
            }
        }
        append_text(output, "    } payload;\n};\n")
    } else if record.kind is Union {
        append_text(output, "    uint64_t tag;\n    union {\n")
        var position = 0u64
        while position < semantic_part_count(record) {
            let component = semantic_part(record, position)
            if emission_managed(component) {
                record.output_managed = true
            }
            let spelling = emission_storage_type(component)
            append_text(output, f"        {spelling} f{position};\n")
            position += 1u64
        }
        append_text(output, "    } payload;\n};\n")
    } else {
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
            append_text(output, f"    {spelling} item{field};\n")
            field += 1u64
        }
        append_text(output, "};\n")
    }
}

// Inert construction never evaluates a user initializer. A cleared holder
// is safe to drop, but a nested enum still needs its first live tag.
func emission_default(part: SemanticType) -> [u8] {
    let name = emission_storage_type(part)
    if part.kind is Tuple || part.kind is Struct || part.kind is Enum {
        return f"{name}_default()"
    }
    return f"({name}){{0}}"
}

func emission_record_default(var output: [u8], record: SemanticType) {
    let name = emission_storage_type(record)
    append_text(output, f"static inline {name} {name}_default(void) {{\n    {name} value = {{0}};\n")
    var field = 0u64
    if record.kind is Enum {
        let owner = record.class_symbol.get_child()!
        var variant = owner.declaration.get_first()!.children.get_first()
        while !(variant!.kind is SyntaxKind.Variant) {
            let skipped: SyntaxNode = variant!
            variant = skipped.parent.get_next()
        }
        let first: SyntaxNode = variant!
        let symbol = first.declared_symbol.get_parent()!
        let fields = symbol.member_scope.get_child()!
        while field < fields.fields.get_length() {
            let initial = emission_default(fields.fields.get_at(field).semantic_type!)
            append_text(output, f"    value.payload.v1.f{field} = {initial};\n")
            field += 1u64
        }
        append_text(output, "    value.tag = 1;\n")
    } else {
        while field < semantic_part_count(record) {
            let initial = emission_default(semantic_part(record, field))
            append_text(output, f"    value.item{field} = {initial};\n")
            field += 1u64
        }
    }
    append_text(output, "    return value;\n}\n")
}

// Retain and release definitions must be visible before record helpers.
func emission_record_helpers(program: IrProgram, var output: [u8]) {
    // Helper calls can cross descriptors in either direction.
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        if semantic_has_default(record) {
            let storage = emission_storage_type(record)
            append_text(output, f"static inline {storage} {storage}_default(void);\n")
        }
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
        if semantic_has_default(record) {
            emission_record_default(output, record)
        }
        if record.output_managed {
            if record.kind is Enum || record.kind is Union {
                emission_tagged_operations(output, record)
            } else {
                emission_record_operations(output, record)
            }
            if semantic_has_array(record) {
                emission_managed_arrays(output, record)
            }
        }
        index += 1u64
    }
}

// Visit every global in source order, including unused storage.
func emission_globals(program: IrProgram) -> gen SemanticSymbol {
    let compilation = program.analysis.get_parent()!.compilation.get_parent()!
    var current = compilation.source_files.get_first()
    while current != null {
        let source: SourceFile = current!
        current = source.sources.get_next()
        var declaration = source.syntax_root.get_child()!.children.get_first()
        while declaration != null {
            let node: SyntaxNode = declaration!
            declaration = node.parent.get_next()
            if node.kind is SyntaxKind.Global {
                let symbol = node.declared_symbol.get_parent()!
                if symbol.kind is SymbolKind.Global {
                    yield symbol
                }
            }
        }
    }
}

func emission_prepare(compilation: Compilation) {
    // Rebuild from the current graph, including literals introduced by edits.
    while compilation.constants.get_first() != null {
        compilation.constants.get_first()!.destroy()
    }
    let program = compilation.analysis.get_child()!.ir.get_child()!
    // The g prefix gives storage its own C namespace, independent of IR uses.
    var global_id = 0u64
    for binding in emission_globals(program) {
        global_id += 1u64
        binding.output_id = global_id
        emission_record(program, binding.semantic_type!)
    }
    var current = program.functions.get_first()
    while current != null {
        let function: IrFunction = current!
        let owner = function.declaration.get_parent()!
        if owner.kind is Class {
            // Even a field never selected by a body needs a complete C type.
            let members = owner.member_scope.get_child()!
            var slot = 0u64
            while slot < members.fields.get_length() {
                let field = members.fields.get_at(slot)
                emission_record(program, field.semantic_type!)
                slot += 1u64
            }
        }
        var item = function.nodes.get_first()
        while item != null {
            let node: IrNode = item!
            let selected = node.semantic_type.get_parent()
            if selected != null && (semantic_aggregate(selected!.kind) || selected!.kind is Enum || selected!.kind is Union) {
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
