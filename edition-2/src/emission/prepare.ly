package compiler
import "common"

// A position remembers both the parent record and where to resume it.
// Publish each tuple once, after every record embedded in it by value.
func emission_record(program: IrProgram, selected: SemanticType) {
    let root = semantic_array_leaf(selected)
    if !(root.kind is Tuple || root.kind is Struct) || root.type_output.get_parent() != null {
        return
    }
    var path: [SemanticTypeComponent] = []
    var current = root
    var index = 0u64
    while true {
        if index < current.components.get_length() {
            let position = current.components.get_at(index)
            let child = semantic_array_leaf(position.target.get_parent()!)
            index += 1u64
            if (child.kind is Tuple || child.kind is Struct) && child.type_output.get_parent() == null {
                path.push(position)
                current = child
                index = 0u64
            }
        } else {
            program.output_types.append(current)
            if len(path) == 0u64 {
                break
            }
            let top = len(path) - 1u64
            let saved: SemanticTypeComponent = path[top]
            path.truncate(top)
            current = saved.tuple_type.get_parent()!
            index = saved.tuple_type.get_index() + 1u64
        }
    }
}

// The input record is borrowed. Replace each owning descriptor in the
// result with a deep copy; never release the borrowed bits it started with.
func emission_tuple_helpers(output: ref [u8], record: SemanticType) {
    let name = emission_storage_type(record)
    append_text(ref output, f"static inline {name} {name}_copy({name} value, ly_site site) {{\n")
    var field = 0u64
    while field < record.components.get_length() {
        let position = record.components.get_at(field)
        let part = position.target.get_parent()!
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
    while field < record.components.get_length() {
        let position = record.components.get_at(field)
        let part = position.target.get_parent()!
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
        append_text(ref output, "typedef struct {\n")
        if record.kind is Struct {
            let owner = record.class_symbol.get_child()!
            let members = owner.member_scope.get_child()!
            if members.fields.get_length() == 0u64 {
                // C11 has no empty record. This byte has no source-level field.
                append_text(ref output, "    uint8_t unused;\n")
            }
            var ordinal = 0u64
            while ordinal < members.fields.get_length() {
                let member = members.fields.get_at(ordinal)
                let spelling = emission_storage_type(member.semantic_type!)
                append_text(ref output, f"    {spelling} f{ordinal};\n")
                ordinal += 1u64
            }
        }
        var field = 0u64
        while field < record.components.get_length() {
            let position = record.components.get_at(field)
            let spelling = emission_storage_type(position.target.get_parent()!)
            append_text(ref output, f"    {spelling} f{field};\n")
            field += 1u64
        }
        append_text(ref output, "} ")
        append_text(ref output, f"ly_t{index};\n")
        index += 1u64
    }
}

// Retain and release definitions must be visible before tuple helpers.
func emission_record_helpers(program: IrProgram, output: ref [u8]) {
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        if semantic_owned_contents(record) {
            emission_tuple_helpers(ref output, record)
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
