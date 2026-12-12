package compiler
import "common"

// A position remembers both the parent record and where to resume it.
// Publish each tuple once, after every record embedded in it by value.
func emission_record(program: IrProgram, root: SemanticType) {
    if !(root.kind is Tuple) || root.type_output.get_parent() != null {
        return
    }
    var path: [SemanticTypeComponent] = []
    var current = root
    var index = 0u64
    while true {
        if index < current.components.get_length() {
            let position = current.components.get_at(index)
            let child = position.target.get_parent()!
            index += 1u64
            if child.kind is Tuple && child.type_output.get_parent() == null {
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

func emission_records(program: IrProgram, output: ref [u8]) {
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        append_text(ref output, "typedef struct {\n")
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
            if selected != null && selected!.kind is Tuple {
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
