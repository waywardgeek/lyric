package compiler
import "common"

func emission_program(compilation: Compilation, state: ref EmissionState) -> Result<unit> {
    state.output.truncate(0u64)
    let program = compilation.analysis.get_child()!.ir.get_child()!
    ir_check(program)?
    return emission_checked(compilation, ref state)
}

func emission_checked(compilation: Compilation, state: ref EmissionState) -> Result<unit> {
    state.output.truncate(0u64)
    let program = compilation.analysis.get_child()!.ir.get_child()!
    ir_labels(program, false)
    let result = emission_translation_unit(compilation, ref state)
    ir_labels(program, true)
    match result {
        Ok(value) => { return Result<unit>.Ok(()) }
        Err(error) => {
            state.output.truncate(0u64)
            return Result<unit>.Err(error)
        }
    }
}

func emission_translation_unit(compilation: Compilation, state: ref EmissionState) -> Result<unit> {
    emission_prepare(compilation)
    emission_runtime(ref state.output, compilation.unsafe_mode)
    var constant: EmissionConstant? = compilation.constants.get_first()
    while constant != null {
        let item = constant!
        let bytes = item.spelling.get_name()
        append_text(ref state.output, f"static const unsigned char c{item.ordinal}[] = ")
        emission_quote(ref state.output, bytes)
        append_text(ref state.output, ";\n")
        constant = item.compilation.get_next()
    }
    // Two passes: every signature precedes every body, including forward calls.
    let analysis = compilation.analysis.get_child()!
    let entry = scope_lookup(analysis.global_scope.get_child()!, std.sym("main"))!
    let program = analysis.ir.get_child()!
    var pass = 0u64
    while pass < 2u64 {
        var current = program.functions.get_first()
        while current != null {
            let body_ir: IrFunction = current!
            current = body_ir.program.get_next()
            let function = body_ir.declaration.get_parent()!
            let source = function.declaring_source.get_parent()!
            let node = function.declaration.get_child()!
            if pass == 0u64 && function == entry {
                append_text(ref state.output, "static const ly_site ly_entry_site = ")
                emission_site(ref state.output, source, node)
                append_text(ref state.output, ";\n")
            }
            let c_type = emission_storage_type(function.semantic_type!)
            append_text(ref state.output, f"static {c_type} f{function.output_id}(")
            var parameter: SemanticSymbol? = function.parameters.get_first()
            while parameter != null {
                let symbol = parameter!
                let parameter_type = emission_storage_type(symbol.semantic_type!)
                if parameter != function.parameters.get_first() {
                    append_text(ref state.output, ", ")
                }
                if emission_const_scalar(symbol) {
                    append_text(ref state.output, "const ")
                }
                append_text(ref state.output, parameter_type)
                // The validated storage definition selects the calling convention.
                let storage: IrNode = symbol.ir_users.get_first()!
                if storage.kind is IrKind.Borrow {
                    append_text(ref state.output, " *")
                }
                append_text(ref state.output, f" t{storage.output_id}")
                parameter = symbol.parameter_function.get_next()
            }
            if function.parameters.get_first() == null {
                append_text(ref state.output, "void")
            }
            if pass == 0u64 {
                append_text(ref state.output, ");\n")
            } else {
                append_text(ref state.output, ") {\n    ly_frame frame = {")
                var quoted_name: [u8] = []
                append_json(ref quoted_name, function.name.get_name())
                emission_quote(ref state.output, quoted_name)
                append_text(ref state.output, ", ly_active};\n    ly_active = &frame;\n")
                emission_body(ref state, source, body_ir)?
                append_text(ref state.output, "}\n")
            }
        }
        pass += 1u64
    }

    append_text(ref state.output, "int main(void) {\n    ly_init(ly_entry_site);\n")
    append_text(ref state.output, f"    f{entry.output_id}(")
    append_text(ref state.output, ");\n    return 0;\n}\n")
    return Result<unit>.Ok(())
}

// Preserve the pointee qualifier through local aliases as well as formals.
// C const on an array descriptor would not protect the elements it points to.
func emission_const_scalar(symbol: SemanticSymbol) -> bool {
    return (symbol.acquisition is Acquisition.ConstRef) && !(symbol.semantic_type!.kind is ScalarKind.Array)
}

// The arena determines declaration scope only. Order is the structured tree;
// parent and next-sibling navigation supply the return path without a work list.
func emission_body(state: ref EmissionState, source: SourceFile, function: IrFunction) -> Result<unit> {
    append_text(ref state.output, "/* Body emitted from validated structured IR. */\n")
    var cursor = function.nodes.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        cursor = node.function.get_next()
        if node.result is None {
            continue
        }
        let symbol = node.symbol.get_parent()
        if symbol != null && symbol!.kind is Parameter {
            continue
        }
        if node.kind is IrKind.Borrow && symbol != null && emission_const_scalar(symbol!) {
            append_text(ref state.output, "const ")
        }
        let c_type = emission_storage_type(node.semantic_type.get_parent()!)
        let pointer = if emission_pointer(node) { "*" } else { "" }
        append_text(ref state.output, f"{c_type} {pointer}t{node.output_id};\n")
    }
    var current: IrNode = function.body.get_child()!
    while true {
        emission_instruction(ref state, source, current)?
        let child = current.children.get_first()
        if child != null {
            current = child!
            continue
        }
        while true {
            if current.kind is If {
                append_text(ref state.output, f"}}\ndone{current.output_id}: ;\n")
            } else if current.kind is While {
                append_text(ref state.output, f"goto test{current.output_id};\ndone{current.output_id}: ;\n")
            }
            let sibling = current.parent.get_next()
            if sibling != null {
                current = sibling!
                break
            }
            let parent = current.parent.get_parent()
            if parent == null {
                return Result<unit>.Ok(())
            }
            current = parent!
        }
    }
    return Result<unit>.Err(Status.error(StatusCode.Internal, "Incomplete IR body traversal"))
}

func emission_instruction(state: ref EmissionState, source: SourceFile, node: IrNode) -> Result<unit> {
    let kind = node.kind
    let id = node.output_id
    if kind is Region {
        if node.role is Else {
            append_text(ref state.output, "} else {\n")
        } else if node.role is Body && node.parent.get_parent() != null {
            let loop: IrNode = node.parent.get_parent()!
            append_text(ref state.output, f"body{loop.output_id}: ;\n")
        }
    } else if kind is While {
        append_text(ref state.output, f"test{id}: ;\n")
    } else if kind is Break || kind is Continue {
        let target = node.target.get_parent()!.output_id
        let label = if kind is Break { "done" } else { "test" }
        append_text(ref state.output, f"goto {label}{target};\n")
    } else if kind is Local {
        if node.semantic_type.get_parent()!.kind is Array {
            append_text(ref state.output, f"t{id} = (ly_array){{0}};\n")
        }
    } else if kind is Constant {
        append_text(ref state.output, f"t{id} = ")
        match node.literal {
            None => { append_text(ref state.output, "(ly_unit){0}") }
            Boolean(value) => { append_text(ref state.output, if value { "true" } else { "false" }) }
            Integer(negative, magnitude) => {
                let number = IntegerConstant { present: true, negative: negative, magnitude: magnitude }
                emission_integer(ref state.output, number, node.semantic_type.get_parent()!.kind)
            }
            Bytes(spelling) => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid constant")) }
        }
        append_text(ref state.output, ";\n")
    } else if kind is Call {
        let target = node.symbol.get_parent()!
        append_text(ref state.output, f"t{id} = ")
        if target.builtin is None {
            append_text(ref state.output, f"f{target.output_id}(")
            var input = node.operands.get_first()
            while input != null {
                let slot: IrOperand = input!
                let argument: IrNode = slot.definition.get_parent()!
                if slot != node.operands.get_first() {
                    append_text(ref state.output, ", ")
                }
                if argument.kind is Local {
                    state.output.push(38u8)
                }
                append_text(ref state.output, f"t{argument.output_id}")
                input = slot.consumer.get_next()
            }
        } else {
            if node.origin == null {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing builtin call site"))
            }
            let argument: IrNode = node.operands.get_first()!.definition.get_parent()!
            if target.builtin is Assert {
                append_text(ref state.output, f"ly_assert(t{argument.output_id}, ")
            } else {
                let address = if emission_pointer(argument) { "" } else { "&" }
                let newline = if target.builtin is Println { "true" } else { "false" }
                append_text(ref state.output, f"ly_print({address}t{argument.output_id}, {newline}, ")
            }
            emission_site(ref state.output, source, node.origin!)
        }
        append_text(ref state.output, ");\n")
    } else if kind is Unary || kind is Binary || kind is Convert {
        append_text(ref state.output, f"t{id} = ")
        emission_numeric(ref state, source, node)?
        append_text(ref state.output, ";\n")
    } else if (kind is If || kind is Return || kind is Yield || kind is Store ||
        kind is Load || kind is AddressOf || kind is Borrow) {
        // A parameter Borrow already is the incoming pointer.
        if node.operands.get_first() == null {
            return Result<unit>.Ok(())
        }
        let input: IrNode = node.operands.get_first()!.definition.get_parent()!
        let value = input.output_id
        if kind is If {
            append_text(ref state.output, f"if (t{value}) {{\n")
        } else if kind is Return {
            append_text(ref state.output, f"ly_active = frame.previous;\nreturn t{value};\n")
        } else if kind is Yield {
            let region: IrNode = node.parent.get_parent()!
            let owner = region.parent.get_parent()!.output_id
            if region.role is Condition {
                append_text(ref state.output, f"if (t{value}) goto body{owner};\ngoto done{owner};\n")
            } else {
                append_text(ref state.output, f"t{owner} = t{value};\ngoto done{owner};\n")
            }
        } else if kind is AddressOf || kind is Borrow {
            let address = if emission_pointer(input) { "" } else { "&" }
            append_text(ref state.output, f"t{id} = {address}t{value};\n")
        } else {
            let deref = if emission_pointer(input) { "*" } else { "" }
            if kind is Store {
                let right = node.operands.get_last()!.definition.get_parent()!.output_id
                append_text(ref state.output, f"{deref}t{value} = t{right};\n")
            } else {
                append_text(ref state.output, f"t{id} = {deref}t{value};\n")
            }
        }
    } else {
        return emission_array(ref state, source, node)
    }
    return Result<unit>.Ok(())
}
