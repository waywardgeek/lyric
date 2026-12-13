package compiler
import "common"

func emission_program(compilation: Compilation, output: ref [u8]) -> Result<unit> {
    output.truncate(0u64)
    let program = compilation.analysis.get_child()!.ir.get_child()!
    ir_check(program)?
    return emission_checked(compilation, ref output)
}

func emission_checked(compilation: Compilation, output: ref [u8]) -> Result<unit> {
    output.truncate(0u64)
    let program = compilation.analysis.get_child()!.ir.get_child()!
    ir_labels(program, false)
    let result = emission_translation_unit(compilation, ref output)
    ir_labels(program, true)
    match result {
        Ok(value) => { return Result<unit>.Ok(()) }
        Err(error) => {
            output.truncate(0u64)
            return Result<unit>.Err(error)
        }
    }
}

func emission_translation_unit(compilation: Compilation, output: ref [u8]) -> Result<unit> {
    emission_prepare(compilation)
    emission_runtime(ref output, compilation.unsafe_mode)
    var constant: EmissionConstant? = compilation.constants.get_first()
    while constant != null {
        let item = constant!
        let bytes = item.spelling.get_name()
        append_text(ref output, f"static const unsigned char c{item.ordinal}[] = ")
        emission_quote(ref output, bytes)
        append_text(ref output, ";\n")
        constant = item.compilation.get_next()
    }
    // Two passes: every signature precedes every body, including forward calls.
    let analysis = compilation.analysis.get_child()!
    let entry = scope_lookup(analysis.global_scope.get_child()!, std.sym("main"))!
    let program = analysis.ir.get_child()!
    // Records can embed handles; class storage can embed records.
    var body = program.functions.get_first()
    while body != null {
        let item: IrFunction = body!
        body = item.program.get_next()
        let owner = item.declaration.get_parent()!
        if owner.kind is Class {
            let id = owner.output_id
            if compilation.class_layout is ClassLayout.Aos {
                append_text(ref output, f"typedef struct ly_c{id}_record *ly_c{id};\n")
            } else {
                append_text(ref output, f"typedef uint32_t ly_c{id};\n")
            }
        }
    }
    emission_records(program, ref output)
    body = program.functions.get_first()
    while body != null {
        let item: IrFunction = body!
        body = item.program.get_next()
        let owner = item.declaration.get_parent()!
        if owner.kind is Class {
            emission_class_storage(ref output, owner, compilation.class_layout)
            emission_class_lifetime(ref output, owner, compilation.class_layout)
        }
    }
    emission_record_helpers(program, ref output)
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
                append_text(ref output, "static const ly_site ly_entry_site = ")
                emission_site(ref output, source, node)
                append_text(ref output, ";\n")
            }
            if function.kind is Class {
                // The lifetime helper already emitted the prototype. The first
                // Local is the incoming unnamed receiver, not an empty slot.
                if pass == 0u64 {
                    continue
                }
                let root: IrNode = body_ir.body.get_child()!
                let receiver = root.children.get_first()!.output_id
                let id = function.output_id
                append_text(ref output, f"static ly_unit f{id}(ly_c{id} t{receiver}, ly_site site")
            } else {
                let c_type = emission_storage_type(function.semantic_type!)
                append_text(ref output, "static ")
                if emission_const_scalar(function) {
                    append_text(ref output, "const ")
                }
                let pointer = if function.kind is Field && !(function.acquisition is Value) { "*" } else { "" }
                append_text(ref output, f"{c_type} {pointer}f{function.output_id}(")
                var parameter: SemanticSymbol? = function.parameters.get_first()
                while parameter != null {
                    let symbol = parameter!
                    let parameter_type = emission_storage_type(symbol.semantic_type!)
                    if parameter != function.parameters.get_first() {
                        append_text(ref output, ", ")
                    }
                    if emission_const_scalar(symbol) {
                        append_text(ref output, "const ")
                    }
                    append_text(ref output, parameter_type)
                    // The validated storage definition selects the calling convention.
                    let storage: IrNode = symbol.ir_users.get_first()!
                    if storage.kind is IrKind.Borrow {
                        append_text(ref output, " *")
                    }
                    append_text(ref output, f" t{storage.output_id}")
                    parameter = symbol.parameter_function.get_next()
                }
                if function.parameters.get_first() == null {
                    append_text(ref output, "void")
                }
            }
            if pass == 0u64 {
                append_text(ref output, ");\n")
            } else {
                append_text(ref output, ") {\n    ly_frame frame = {")
                var quoted_name: [u8] = []
                append_json(ref quoted_name, function.name.get_name())
                emission_quote(ref output, quoted_name)
                append_text(ref output, ", ly_active};\n    ly_active = &frame;\n")
                emission_body(ref output, source, body_ir)?
                append_text(ref output, "}\n")
            }
        }
        pass += 1u64
    }

    append_text(ref output, "int main(void) {\n    ly_init(ly_entry_site);\n")
    append_text(ref output, f"    f{entry.output_id}(")
    append_text(ref output, ");\n    return 0;\n}\n")
    return Result<unit>.Ok(())
}

// Preserve the pointee qualifier through local aliases as well as formals.
// Aggregate permission follows IR projections, including separately stored payloads.
func emission_const_scalar(symbol: SemanticSymbol) -> bool {
    return (symbol.acquisition is Acquisition.ConstRef) && !semantic_aggregate(symbol.semantic_type!.kind)
}

// The arena determines declaration scope only. Order is the structured tree;
// parent and next-sibling navigation supply the return path without a work list.
func emission_body(output: ref [u8], source: SourceFile, function: IrFunction) -> Result<unit> {
    append_text(ref output, "/* Body emitted from validated structured IR. */\n")
    var cursor = function.nodes.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        cursor = node.function.get_next()
        if node.result is None || node.kind is SelectField || (node.kind is Local && node.symbol.get_parent() == null) {
            continue
        }
        let symbol = node.symbol.get_parent()
        if symbol != null && symbol!.kind is Parameter {
            continue
        }
        if emission_pointer(node) && symbol != null && emission_const_scalar(symbol!) {
            append_text(ref output, "const ")
        }
        let c_type = emission_storage_type(node.semantic_type.get_parent()!)
        let pointer = if emission_pointer(node) { "*" } else { "" }
        append_text(ref output, f"{c_type} {pointer}t{node.output_id};\n")
    }
    var current: IrNode = function.body.get_child()!
    while true {
        emission_instruction(ref output, source, current)?
        let child = current.children.get_first()
        if child != null {
            current = child!
            continue
        }
        while true {
            if current.kind is If {
                append_text(ref output, f"}}\ndone{current.output_id}: ;\n")
            } else if current.kind is While {
                append_text(ref output, f"goto test{current.output_id};\ndone{current.output_id}: ;\n")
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

// A Local names the storage itself. Every other Address already names a pointer.
func emission_saved_input(output: ref [u8], input: IrNode) {
    if input.kind is Local {
        output.push(38u8)
    }
    append_text(ref output, f"t{input.output_id}")
}

func emission_instruction(output: ref [u8], source: SourceFile, node: IrNode) -> Result<unit> {
    let kind = node.kind
    let id = node.output_id
    if kind is Region {
        if node.role is Else {
            append_text(ref output, "} else {\n")
        } else if node.role is Body && node.parent.get_parent() != null {
            let loop: IrNode = node.parent.get_parent()!
            append_text(ref output, f"body{loop.output_id}: ;\n")
        }
    } else if kind is While {
        append_text(ref output, f"test{id}: ;\n")
    } else if kind is Break || kind is Continue {
        let target = node.target.get_parent()!.output_id
        let label = if kind is Break { "done" } else { "test" }
        append_text(ref output, f"goto {label}{target};\n")
    } else if kind is Local {
        let symbol = node.symbol.get_parent()
        if symbol == null || symbol!.kind is Parameter {
            return Result<unit>.Ok(())
        }
        if node.semantic_type.get_parent()!.kind is Class {
            append_text(ref output, f"t{id} = 0;\n")
        } else if semantic_owned_contents(node.semantic_type.get_parent()!) {
            let name = emission_storage_type(node.semantic_type.get_parent()!)
            append_text(ref output, f"t{id} = ({name}){{0}};\n")
        }
    } else if kind is SelectField {
        // The receiver is already saved. Resolve the field at the use.
        return Result<unit>.Ok(())
    } else if kind is NewObject || kind is DestroyObject || kind is ReclaimObject || kind is Ref || kind is Unref {
        return emission_object(ref output, source, node)
    } else if kind is Constant {
        append_text(ref output, f"t{id} = ")
        match node.literal {
            None => { append_text(ref output, "(ly_unit){0}") }
            Boolean(value) => { append_text(ref output, if value { "true" } else { "false" }) }
            Integer(negative, magnitude) => {
                let number = IntegerConstant { present: true, negative: negative, magnitude: magnitude }
                emission_integer(ref output, number, node.semantic_type.get_parent()!.kind)
            }
            Bytes(spelling) => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid constant")) }
        }
        append_text(ref output, ";\n")
    } else if kind is SelectStruct {
        let receiver: IrNode = node.operands.get_first()!.definition.get_parent()!
        let place = emission_place(source, receiver)
        let field = node.symbol.get_parent()!
        let index = field.field_scope.get_index()
        let address = if field.acquisition is Value { "&" } else { "" }
        append_text(ref output, f"t{id} = {address}({place}).f{index};\n")
    } else if kind is SelectTuple {
        let receiver: IrNode = node.operands.get_first()!.definition.get_parent()!
        let place = emission_place(source, receiver)
        match node.literal {
            Integer(negative, index) => {
                append_text(ref output, f"t{id} = &({place}).f{index};\n")
            }
            default => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing tuple position")) }
        }
    } else if kind is NewStruct || kind is NewTuple {
        if node.operands.get_first() == null {
            append_text(ref output, f"t{id}.unused = 0;\n")
        }
        // All component expressions have already executed in source order.
        var index = 0u64
        var input = node.operands.get_first()
        while input != null {
            let slot: IrOperand = input!
            let item: IrNode = slot.definition.get_parent()!
            append_text(ref output, f"t{id}.f{index} = ")
            emission_saved_input(ref output, item)
            append_text(ref output, ";\n")
            index += 1u64
            input = slot.consumer.get_next()
        }
    } else if kind is Call || kind is CallInitializer {
        let target = node.symbol.get_parent()!
        append_text(ref output, f"t{id} = ")
        if target.builtin is None {
            append_text(ref output, f"f{target.output_id}(")
            var input = node.operands.get_first()
            while input != null {
                let slot: IrOperand = input!
                let argument: IrNode = slot.definition.get_parent()!
                if slot != node.operands.get_first() {
                    append_text(ref output, ", ")
                }
                emission_saved_input(ref output, argument)
                input = slot.consumer.get_next()
            }
        } else {
            if node.origin == null {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing builtin call site"))
            }
            let argument: IrNode = node.operands.get_first()!.definition.get_parent()!
            if target.builtin is Assert {
                append_text(ref output, f"ly_assert(t{argument.output_id}, ")
            } else {
                let address = if emission_pointer(argument) { "" } else { "&" }
                let newline = if target.builtin is Println { "true" } else { "false" }
                append_text(ref output, f"ly_print({address}t{argument.output_id}, {newline}, ")
            }
            emission_site(ref output, source, node.origin!)
        }
        append_text(ref output, ");\n")
    } else if kind is Unary || kind is Binary || kind is Convert {
        append_text(ref output, f"t{id} = ")
        emission_numeric(ref output, source, node)?
        append_text(ref output, ";\n")
    } else if (kind is If || kind is Return || kind is Yield || kind is Store ||
        kind is Load || kind is AddressOf || kind is Borrow) {
        // A parameter Borrow already is the incoming pointer.
        if node.operands.get_first() == null {
            return Result<unit>.Ok(())
        }
        let input: IrNode = node.operands.get_first()!.definition.get_parent()!
        let value = input.output_id
        if kind is If {
            append_text(ref output, f"if (t{value}) {{\n")
        } else if kind is Return {
            append_text(ref output, "ly_active = frame.previous;\nreturn ")
            emission_saved_input(ref output, input)
            append_text(ref output, ";\n")
        } else if kind is Yield {
            let region: IrNode = node.parent.get_parent()!
            let owner = region.parent.get_parent()!.output_id
            if region.role is Condition {
                append_text(ref output, f"if (t{value}) goto body{owner};\ngoto done{owner};\n")
            } else {
                append_text(ref output, f"t{owner} = t{value};\ngoto done{owner};\n")
            }
        } else if kind is AddressOf || kind is Borrow {
            let selected = emission_place(source, input)
            append_text(ref output, f"t{id} = &{selected};\n")
        } else {
            let selected = emission_place(source, input)
            if kind is Store {
                let right = node.operands.get_last()!.definition.get_parent()!.output_id
                append_text(ref output, f"{selected} = t{right};\n")
            } else {
                append_text(ref output, f"t{id} = {selected};\n")
            }
        }
    } else {
        return emission_array(ref output, source, node)
    }
    return Result<unit>.Ok(())
}
