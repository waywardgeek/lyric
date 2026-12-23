package compiler
import common

// Discover every record, including those behind array descriptors.
// Membership fixes its C name before we visit its dependencies.
func emission_record(program: IrProgram, selected: SemanticType) {
    var root = semantic_array_leaf(selected)
    if root.kind is NativePointer {
        root = root.element.parent!
    }
    if (root.kind is Tuple || root.kind is Struct || root.kind is Enum || root.kind is Union) && root.type_output.parent == null {
        program.output_types.append(root)
    }
}

// Inline children already have their answer when we define a parent.
// An array owns its descriptor backing regardless of its leaf policy.
create_only class SemanticType {
    func needs_managed_copy(self) -> bool {
        if self.kind is Nullable {
            return self.element.parent!.class_symbol.child!.counted_class
        }
        if self.kind is Class {
            let owner: SemanticSymbol = self.class_symbol.child!
            return owner.counted_class
        }
        return self.kind is Array || self.output_managed
    }
}

// One class helper serves both canonical leaf types, with strict non-null retention.
create_only class SemanticType {
    func c_copy_policy(self) -> [u8] {
        if self.kind is Nullable { return "true, " }
        if self.kind is Class { return "false, " }
        return ""
    }
}

// Copy one already selected field. The input bits are borrowed; replacing
// them with independent backing or a retain never releases those borrowed bits.
func emission_copy_managed_part(var output: [u8], part: SemanticType, place: [u8], site: [u8]) {
    if part.kind is Array {
        var leaf = part
        var depth = 0u64
        while leaf.kind is Array {
            leaf = leaf.element.parent!
            depth += 1u64
        }
        let scalar = emission_storage_type(leaf)
        if leaf.needs_managed_copy() {
            let policy = leaf.c_copy_policy()
            append_text(output, f"    {place} = {scalar}_array_copy({place}, {depth}, {policy}{site});\n")
        } else {
            append_text(output, f"    {place} = ly_array_copy({place}, {depth}, sizeof({scalar}), {site});\n")
        }
    } else {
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
func emission_drop_managed_part(var output: [u8], part: SemanticType, place: [u8]) {
    if part.kind is Array {
        var leaf = part
        var depth = 0u64
        while leaf.kind is Array {
            leaf = leaf.element.parent!
            depth += 1u64
        }
        if leaf.needs_managed_copy() {
            let scalar = emission_storage_type(leaf)
            append_text(output, f"    {scalar}_array_resize(&{place}, 0, {depth}, false, site);\n")
        } else {
            append_text(output, f"    ly_array_drop(&{place}, {depth});\n")
        }
    } else {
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
        let part = semantic_part(record, field)
        if part.needs_managed_copy() {
            emission_copy_managed_part(output, part, f"value.item{field}", "site")
        }
        field += 1u64
    }
    append_text(output, "    return value;\n}\n")
    append_text(output, f"static inline void {name}_drop({name} *holder, ly_site site) {{\n")
    append_text(output, f"    {name} value = *holder;\n    *holder = ({name}){{0}};\n")
    field = 0u64
    while field < semantic_part_count(record) {
        let part = semantic_part(record, field)
        if part.needs_managed_copy() {
            emission_drop_managed_part(output, part, f"value.item{field}")
        }
        field += 1u64
    }
    append_text(output, "}\n")
}

// Zero is cleanup-empty, not a source variant. Copy/drop never inspect payload
// bytes unless the saved tag names that alternative. Drop detaches first.
func emission_tagged_cases(var output: [u8], record: SemanticType, dropping: bool, comparing: bool) {
    if record.kind is Union {
        var index = 0u64
        while index < record.components.get_length() {
            let component = semantic_part(record, index)
            let tag = index + 1u64
            append_text(output, f"    case {tag}:\n")
            if comparing {
                emission_compare(output, component, f"a->payload.f{index}", f"b->payload.f{index}", 0u64)
            } else if component.needs_managed_copy() {
                let place = f"value.payload.f{index}"
                if dropping {
                    emission_drop_managed_part(output, component, place)
                } else {
                    emission_copy_managed_part(output, component, place, "site")
                }
            }
            append_text(output, "        break;\n")
            index += 1u64
        }
        return
    }
    let owner = record.class_symbol.child!
    var tag = 0u64
    for syntax in owner.declaration.first!.children() {
        if syntax.kind is SyntaxKind.Variant {
            let symbol = syntax.declared_symbol.parent!
            tag += 1u64
            let fields = symbol.member_scope.child!
            append_text(output, f"    case {tag}:\n")
            var field = 0u64
            while field < fields.fields.get_length() {
                let part = fields.fields.get_at(field).semantic_type!
                if comparing {
                    emission_compare(output, part, f"a->payload.v{tag}.f{field}", f"b->payload.v{tag}.f{field}", 0u64)
                } else if part.needs_managed_copy() {
                    let place = f"value.payload.v{tag}.f{field}"
                    if dropping {
                        emission_drop_managed_part(output, part, place)
                    } else {
                        emission_copy_managed_part(output, part, place, "site")
                    }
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
    emission_tagged_cases(output, record, false, false)
    append_text(output, "    default: break;\n    }\n    return value;\n}\n")
    append_text(output, f"static inline void {name}_drop({name} *holder, ly_site site) {{\n")
    append_text(output, f"    {name} value = *holder;\n    *holder = ({name}){{0}};\n")
    append_text(output, "    switch (value.tag) {\n")
    emission_tagged_cases(output, record, true, false)
    append_text(output, "    default: break;\n    }\n}\n")
}

func emission_records(program: IrProgram, var output: [u8], shared: u64) {
    var index = 0u64
    // An alias, not a second C layout, for each header definition.
    while index < shared {
        let name = program.output_types.get_at(index).c_native_type()
        append_text(output, f"typedef {name} ly_t{index};\n")
        index += 1u64
    }
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        append_text(output, f"typedef struct ly_t{index} ly_t{index};\n")
        if record.kind is Enum {
            let owner = record.class_symbol.child!
            for syntax in owner.declaration.first!.children() {
                if syntax.kind is SyntaxKind.Variant {
                    let fields = syntax.declared_symbol.parent!.member_scope.child!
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
        let owner = record.class_symbol.child!
        var tag = 0u64
        for syntax in owner.declaration.first!.children() {
            if syntax.kind is SyntaxKind.Variant {
                let symbol = syntax.declared_symbol.parent!
                tag += 1u64
                let fields = symbol.member_scope.child!
                append_text(output, "        struct {\n")
                if fields.fields.get_length() == 0u64 {
                    append_text(output, "            uint8_t unused;\n")
                }
                var field = 0u64
                while field < fields.fields.get_length() {
                    let part = fields.fields.get_at(field).semantic_type!
                    if part.needs_managed_copy() {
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
            if component.needs_managed_copy() {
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
            if part.needs_managed_copy() {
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
create_only class SemanticType {
    func c_default(self) -> [u8] {
        let name = emission_storage_type(self)
        if self.kind is Tuple || self.kind is Struct || self.kind is Enum {
            return f"{name}_default()"
        }
        return f"({name}){{0}}"
    }
}

func emission_record_default(var output: [u8], record: SemanticType) {
    let name = emission_storage_type(record)
    append_text(output, f"static inline {name} {name}_default(void) {{\n    {name} value = {{0}};\n")
    var field = 0u64
    if record.kind is Enum {
        let owner = record.class_symbol.child!
        var variant = owner.declaration.first!.children.first
        while !(variant!.kind is SyntaxKind.Variant) {
            let skipped: SyntaxNode = variant!
            variant = skipped.parent.next
        }
        let first: SyntaxNode = variant!
        let symbol = first.declared_symbol.parent!
        let fields = symbol.member_scope.child!
        while field < fields.fields.get_length() {
            let initial = fields.fields.get_at(field).semantic_type!.c_default()
            append_text(output, f"    value.payload.v1.f{field} = {initial};\n")
            field += 1u64
        }
        append_text(output, "    value.tag = 1;\n")
    } else {
        while field < semantic_part_count(record) {
            let initial = semantic_part(record, field).c_default()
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
        let equality_type = emission_storage_type(record)
        append_text(output, f"static inline bool {equality_type}_equal(const {equality_type} *, const {equality_type} *);\n")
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
        emission_record_equality(output, record)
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

// Visit mutable and constant storage in source order, including unused storage.
func emission_package_storage(program: IrProgram) -> gen SemanticSymbol {
    let compilation = program.analysis.parent!.compilation.parent!
    for source in compilation.source_files() {
        for node in source.syntax_root.child!.children() {
            if node.kind is SyntaxKind.Global || node.kind is SyntaxKind.Constant {
                let symbol = node.declared_symbol.parent!
                if semantic_package_storage(symbol) {
                    yield symbol
                }
            }
        }
    }
}

// Class storage follows declarations, not the subset with teardown bodies.
func emission_classes(program: IrProgram) -> gen SemanticSymbol {
    let compilation = program.analysis.parent!.compilation.parent!
    for source in compilation.source_files() {
        for owner in source.body_owners() {
            if owner.kind is Class {
                yield owner
            }
        }
    }
}

func emission_prepare(compilation: Compilation) -> bool {
    var needs_worker = false
    // Rebuild from the current graph, including literals introduced by edits.
    while compilation.constants.get_length() != 0u64 {
        compilation.constants.get_first()!.destroy()
    }
    let program = compilation.analysis.child!.ir.child!
    // The g prefix gives storage its own C namespace, independent of IR uses.
    var global_id = 0u64
    for binding in emission_package_storage(program) {
        global_id += 1u64
        binding.output_id = global_id
        emission_record(program, binding.semantic_type!)
    }
    for owner in emission_classes(program) {
        // Even a field never selected by a body needs a complete C type.
        let members = owner.member_scope.child!
        var slot = 0u64
        while slot < members.fields.get_length() {
            let field = members.fields.get_at(slot)
            emission_record(program, field.semantic_type!)
            slot += 1u64
        }
    }
    for function in program.functions() {
        for node in function.nodes() {
            if node.kind is IrKind.Spawn || (node.kind is IrKind.Call && node.symbol.parent!.builtin is Cooperate) {
                needs_worker = true
            }
            let selected = node.semantic_type.parent
            if selected != null && (semantic_aggregate(selected!.kind) || selected!.kind is Enum || selected!.kind is Union) {
                emission_record(program, selected!)
            }
            match node.literal {
                Bytes(spelling) => {
                    let constant = emission_constant(compilation, spelling)
                }
                _ => {}
            }
        }
    }
    return needs_worker
}
