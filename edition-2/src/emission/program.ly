package compiler
import "common"

func emission_statement(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode) -> Result<unit> {
    let temporary_start = len(state.temporary_owners)
    match node.kind {
        Block => {
            emission_block(ref state, source, node, false, 0u64)?
        }
        Binding => {
            let symbol = node.declared_symbol.get_parent()!
            let c_type = emission_storage_type(symbol.semantic_type!)
            let pattern: SyntaxNode = node.children.get_first()!
            var initializer: SyntaxNode? = pattern.parent.get_next()
            if initializer != null {
                let next: SyntaxNode = initializer!
                if next.kind is SyntaxKind.Annotation {
                    initializer = next.parent.get_next()
                }
            }
            if symbol.semantic_type!.kind is ScalarKind.Array {
                if symbol.owns_array {
                    let owner = emission_array_owner(ref state, symbol.semantic_type!, true)
                    append_text(ref state.output, f"ly_array *v{symbol.output_id} = t{owner};\n")
                    if initializer != null {
                        let value = emission_expression(ref state, source, initializer!)?
                        emission_array_store(ref state, source, initializer!, owner, value, true)
                    }
                } else {
                    let value = emission_expression(ref state, source, initializer!)?
                    append_text(ref state.output, f"ly_array *v{symbol.output_id} = t{value};\n")
                }
            } else if !(symbol.acquisition is Acquisition.Value) {
                let qualifier = if symbol.acquisition is Acquisition.ConstRef { "const " } else { "" }
                let value = emission_expression(ref state, source, initializer!)?
                append_text(ref state.output, f"    {qualifier}{c_type} *v{symbol.output_id} = p{value};\n")
            } else if (symbol.semantic_type!.kind is ScalarKind.Class
                && symbol.semantic_type!.class_symbol.get_child()!.counted_class) {
                // A local owns its own reference. Retain before statement
                // temporary cleanup, including when the initializer is fresh.
                let object_class = symbol.semantic_type!.class_symbol.get_child()!
                let ordinal = symbol.output_id
                if initializer != null {
                    let value = emission_expression(ref state, source, initializer!)?
                    append_text(ref state.output, emission_storage_type(symbol.semantic_type!))
                    append_text(ref state.output, f" v{ordinal} = ly_c{object_class.output_id}_retain(t{value}, ")
                    emission_site(ref state.output, source, node)
                    append_text(ref state.output, ");\n")
                } else {
                    append_text(ref state.output, emission_storage_type(symbol.semantic_type!))
                    append_text(ref state.output, f" v{ordinal} = 0;\n")
                }
                emission_counted_owner(ref state, source, node,
                    symbol.semantic_type!, ordinal, true)
            } else if initializer != null {
                let value = emission_expression(ref state, source, initializer!)?
                append_text(ref state.output, f"    {c_type} v{symbol.output_id} = t{value};\n")
            } else {
                append_text(ref state.output, f"    {c_type} v{symbol.output_id};\n")
            }
        }
        Assignment => {
            let target: SyntaxNode = node.children.get_first()!
            if target.kind is SyntaxKind.Index || target.kind is SyntaxKind.Member {
                var address = 0u64
                var receiver = 0u64
                if target.kind is SyntaxKind.Member {
                    receiver = emission_expression(ref state, source, target.children.get_first()!)?
                } else {
                    address = emission_index_address(ref state, source, target)?
                }
                let operand: SyntaxNode = node.children.get_last()!
                let value = emission_expression(ref state, source, operand)?
                let element = target.fact!.semantic_type
                if target.kind is SyntaxKind.Member {
                    // Ordinary stores retain a handle, not a pointer into movable
                    // SoA columns. Select the field only after RHS evaluation.
                    address = state.next_temporary
                    state.next_temporary = address + 1u64
                    append_text(ref state.output, emission_storage_type(element))
                    append_text(ref state.output, f" *t{address} = &")
                    emission_field_place(ref state.output, target.binding.get_child()!.symbol.get_parent()!,
                        receiver, source.sources.get_parent()!.class_layout)
                    append_text(ref state.output, ";\n")
                }
                if element.kind is ScalarKind.Array {
                    // Copy/transfer before dropping the destination: RHS may alias it.
                    let replacement = emission_array_owner(ref state, element, false)
                    emission_array_store(ref state, source, operand, replacement, value,
                        semantic_fresh_array(source, operand))
                    let depth = emission_array_depth(element)
                    let drop = emission_array_operation(element, "drop")
                    append_text(ref state.output, f"{drop}(t{address}, {depth});\n")
                    emission_array_store(ref state, source, operand, address, replacement, true)
                } else if (element.kind is ScalarKind.Class
                    && element.class_symbol.get_child()!.counted_class) {
                    let object_class = element.class_symbol.get_child()!
                    append_text(ref state.output, f"ly_c{object_class.output_id} ly_saved{value} = ly_c{object_class.output_id}_retain(t{value}, ")
                    emission_site(ref state.output, source, node)
                    append_text(ref state.output, f");\nly_c{object_class.output_id}_release(t{address}, ")
                    emission_site(ref state.output, source, node)
                    append_text(ref state.output, f");\n*t{address} = ly_saved{value};\n")
                } else {
                    append_text(ref state.output, f"*t{address} = t{value};\n")
                }
            } else {
                let symbol = target.binding.get_child()!.symbol.get_parent()!
                let compound = !semantic_text(source, node, "=")
                var previous = 0u64
                if compound {
                    // Snapshot before RHS effects, and read the target exactly once.
                    previous = state.next_temporary
                    state.next_temporary = previous + 1u64
                    append_text(ref state.output, emission_storage_type(symbol.semantic_type!))
                    append_text(ref state.output, f" t{previous} = ")
                    if !(symbol.acquisition is Acquisition.Value) {
                        append_text(ref state.output, "*")
                    }
                    append_text(ref state.output, f"v{symbol.output_id};\n")
                }
                let operand: SyntaxNode = node.children.get_last()!
                let value = emission_expression(ref state, source, operand)?
                if symbol.semantic_type!.kind is ScalarKind.Array {
                    let staged = emission_array_owner(ref state, symbol.semantic_type!, false)
                    emission_array_store(ref state, source, operand, staged, value,
                        semantic_fresh_array(source, operand))
                    let depth = emission_array_depth(symbol.semantic_type!)
                    let drop = emission_array_operation(symbol.semantic_type!, "drop")
                    append_text(ref state.output, f"{drop}(v{symbol.output_id}, {depth}u);\n*v{symbol.output_id} = *t{staged}; *t{staged} = (ly_array){{0}};\n")
                } else if (symbol.semantic_type!.kind is ScalarKind.Class
                    && symbol.semantic_type!.class_symbol.get_child()!.counted_class) {
                    // Preserve RHS before releasing destination: self-assignment
                    // must not finalize the object between the two operations.
                    let object_class = symbol.semantic_type!.class_symbol.get_child()!
                    append_text(ref state.output, emission_storage_type(symbol.semantic_type!))
                    append_text(ref state.output, f" ly_saved{value} = ly_c{object_class.output_id}_retain(t{value}, ")
                    emission_site(ref state.output, source, node)
                    append_text(ref state.output, f");\nly_c{object_class.output_id}_release(")
                    if symbol.acquisition is Acquisition.Value {
                        append_text(ref state.output, "&")
                    }
                    append_text(ref state.output, f"v{symbol.output_id}, ")
                    emission_site(ref state.output, source, node)
                    append_text(ref state.output, ");\n")
                    if !(symbol.acquisition is Acquisition.Value) {
                        append_text(ref state.output, "*")
                    }
                    append_text(ref state.output, f"v{symbol.output_id} = ly_saved{value};\n")
                } else {
                    if !(symbol.acquisition is Acquisition.Value) {
                        append_text(ref state.output, "*")
                    }
                    append_text(ref state.output, f"v{symbol.output_id} = ")
                    if compound {
                        emission_numeric(ref state, source, node, symbol.semantic_type!.kind,
                            operand.fact!.semantic_type.kind, previous, value, false)
                    } else {
                        append_text(ref state.output, f"t{value}")
                    }
                    append_text(ref state.output, ";\n")
                }
            }
        }
        ExpressionStatement => {
            let expression: SyntaxNode = node.children.get_first()!
            let plain = semantic_unwrap(expression)
            if plain.kind is SyntaxKind.If && plain.fact == null {
                emission_if(ref state, source, plain, false, 0u64)?
            } else {
                let value = emission_expression(ref state, source, expression)?
                append_text(ref state.output, f"(void)t{value};\n")
            }
        }
        If => {
            emission_if(ref state, source, node, false, 0u64)?
        }
        While => {
            // Condition effects repeat at the top of every iteration. Native C
            // transfers target this loop even when nested in condition branches.
            let condition: SyntaxNode = node.children.get_first()!
            let body: SyntaxNode = condition.parent.get_next()!
            let loop = EmissionLoop{locals_start: len(state.local_owners),
                temporaries_start: len(state.temporary_owners)}
            state.loops.push(loop)
            append_text(ref state.output, "while (1) {\n")
            let value = emission_expression(ref state, source, condition)?
            // Condition owners survive the true-path body. Each native exit
            // emits cleanup, but retains bookkeeping for the alternative path.
            append_text(ref state.output, f"if (!t{value}) {{\n")
            emission_array_cleanup(ref state, loop.locals_start, loop.temporaries_start)
            append_text(ref state.output, "break;\n}\n")
            emission_block(ref state, source, body, false, 0u64)?
            emission_array_cleanup(ref state, loop.locals_start, loop.temporaries_start)
            state.temporary_owners.truncate(loop.temporaries_start)
            append_text(ref state.output, "}\n")
            state.loops.truncate(len(state.loops) - 1u64)
        }
        Break => {
            let loop = state.loops[len(state.loops) - 1u64]
            emission_array_cleanup(ref state, loop.locals_start, loop.temporaries_start)
            append_text(ref state.output, "break;\n")
        }
        Continue => {
            let loop = state.loops[len(state.loops) - 1u64]
            emission_array_cleanup(ref state, loop.locals_start, loop.temporaries_start)
            append_text(ref state.output, "continue;\n")
        }
        Return => {
            let expression: SyntaxNode? = node.children.get_first()
            if expression != null {
                let value = emission_expression(ref state, source, expression!)?
                if expression!.fact!.semantic_type.kind is ScalarKind.Array {
                    append_text(ref state.output, f"ly_array returned = *t{value}; *t{value} = (ly_array){{0}};\n")
                    emission_array_cleanup(ref state, 0u64, 0u64)
                    append_text(ref state.output, "ly_active = frame.previous; return returned;\n")
                } else if (expression!.fact!.semantic_type.kind is ScalarKind.Class
                    && expression!.fact!.semantic_type.class_symbol.get_child()!.counted_class) {
                    // Cleanup can clear tN itself. Give the outgoing reference
                    // a distinct holder before releasing parameters and locals.
                    let object_class = expression!.fact!.semantic_type.class_symbol.get_child()!
                    append_text(ref state.output, emission_storage_type(expression!.fact!.semantic_type))
                    append_text(ref state.output, f" ly_return{value} = ly_c{object_class.output_id}_retain(t{value}, ")
                    emission_site(ref state.output, source, node)
                    append_text(ref state.output, ");\n")
                    emission_array_cleanup(ref state, 0u64, 0u64)
                    append_text(ref state.output, f"ly_active = frame.previous;\nreturn ly_return{value};\n")
                } else {
                    emission_array_cleanup(ref state, 0u64, 0u64)
                    append_text(ref state.output, f"    ly_active = frame.previous;\n    return t{value};\n")
                }
            } else {
                emission_array_cleanup(ref state, 0u64, 0u64)
                append_text(ref state.output, "    ly_active = frame.previous;\n    return (ly_unit){0};\n")
            }
        }
        DiscardResult => {}
        default => {
            return Result<unit>.Err(semantic_error(source.sources.get_parent()!.analysis.get_child()!,
                source, semantic_position(source, node), 401u32, "Unsupported statement during emission."))
        }
    }
    emission_array_cleanup(ref state, len(state.local_owners), temporary_start)
    state.temporary_owners.truncate(temporary_start)
    return Result<unit>.Ok(())
}

func emission_program(compilation: Compilation, state: ref EmissionState) -> Result<unit> {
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
    state.next_temporary = 0u64
    state.local_owners.truncate(0u64)
    state.temporary_owners.truncate(0u64)
    state.loops.truncate(0u64)
    emission_runtime(ref state.output, compilation.unsafe_mode)
    // Declare nominal handle types before their layout storage and helper signatures.
    var storage_pass = 0u64
    while storage_pass < 2u64 {
        var source: SourceFile? = compilation.source_files.get_first()
        while source != null {
            let file = source!
            var declaration: SyntaxNode? = file.syntax_root!.children.get_first()
            while declaration != null {
                let node: SyntaxNode = declaration!
                if node.kind is SyntaxKind.Class {
                    let object_class = node.declared_symbol.get_parent()!
                    if storage_pass == 0u64 {
                        emission_class_handle(ref state.output, object_class, compilation.class_layout)
                    } else {
                        emission_class_storage(ref state.output, object_class, compilation.class_layout)
                    }
                }
                declaration = node.parent.get_next()
            }
            source = file.sources.get_next()
        }
        storage_pass += 1u64
    }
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
    var pass = 0u64
    while pass < 2u64 {
        var current: SourceFile? = compilation.source_files.get_first()
        while current != null {
            let source = current!
            var declaration: SyntaxNode? = source.syntax_root!.children.get_first()
            while declaration != null {
                let node: SyntaxNode = declaration!
                declaration = node.parent.get_next()
                if node.kind is SyntaxKind.Class {
                    if node.children.get_first() != null {
                        declaration = node.children.get_first()
                    }
                    continue
                }
                let parent: SyntaxNode = node.parent.get_parent()!
                if declaration == null && parent.kind is SyntaxKind.Class {
                    declaration = parent.parent.get_next()
                }
                if !(node.kind is SyntaxKind.Function) {
                    continue
                }
                let function = node.declared_symbol.get_parent()!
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
                    if ((symbol.acquisition is Acquisition.ConstRef)
                        && !(symbol.semantic_type!.kind is ScalarKind.Array)) {
                        append_text(ref state.output, "const ")
                    }
                    append_text(ref state.output, parameter_type)
                    if (!(symbol.acquisition is Acquisition.Value)
                        || symbol.semantic_type!.kind is ScalarKind.Array) {
                        append_text(ref state.output, " *")
                    }
                    append_text(ref state.output, f" v{symbol.output_id}")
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
                    // By-value counted parameters own their incoming handle.
                    // Constructor/finalizer self borrows the currently managed
                    // lifetime; ordinary method self owns like any parameter.
                    var owned_parameter = function.parameters.get_first()
                    if semantic_constructor(function) != null || function.finalizer_owner.get_parent() != null {
                        owned_parameter = semantic_explicit_parameters(function)
                    }
                    while owned_parameter != null {
                        let owned_symbol = owned_parameter!
                        let parameter_type = owned_symbol.semantic_type!
                        if (owned_symbol.acquisition is Acquisition.Value &&
                            parameter_type.kind is ScalarKind.Class &&
                            parameter_type.class_symbol.get_child()!.counted_class) {
                            let object_class = parameter_type.class_symbol.get_child()!
                            let ordinal = owned_symbol.output_id
                            append_text(ref state.output, f"v{ordinal} = ly_c{object_class.output_id}_retain(v{ordinal}, ")
                            emission_site(ref state.output, source, node)
                            append_text(ref state.output, ");\n")
                            emission_counted_owner(ref state, source, node,
                                parameter_type, ordinal, true)
                        }
                        owned_parameter = owned_symbol.parameter_function.get_next()
                    }
                    var body: SyntaxNode? = node.children.get_first()
                    while body != null {
                        let child: SyntaxNode = body!
                        if child.kind is SyntaxKind.Block {
                            emission_statement(ref state, source, child)?
                            break
                        }
                        body = child.parent.get_next()
                    }
                    // The block has discharged its locals. Remaining owners
                    // are parameters; returns already emitted equivalent cleanup.
                    emission_array_cleanup(ref state, 0u64, 0u64)
                    state.local_owners.resize(0u64)
                    state.temporary_owners.resize(0u64)
                    // Reached only for unit fallthrough in checked code. A typed
                    // return above already restored the frame before leaving.
                    if function.semantic_type!.kind is ScalarKind.Unit {
                        append_text(ref state.output, "    ly_active = frame.previous;\n    return (ly_unit){0};\n")
                    }
                    append_text(ref state.output, "}\n")
                }
            }
            current = source.sources.get_next()
        }
        // Prototypes are now complete, including final hooks. Definitions may
        // call them, and all generated function bodies can call slot teardown.
        if pass == 0u64 {
            var source_cursor = compilation.source_files.get_first()
            while source_cursor != null {
                let class_source = source_cursor!
                var class_cursor: SyntaxNode? = class_source.syntax_root!.children.get_first()
                while class_cursor != null {
                    let declaration: SyntaxNode = class_cursor!
                    if declaration.kind is SyntaxKind.Class {
                        emission_class_destroy(ref state.output,
                            declaration.declared_symbol.get_parent()!, compilation.class_layout)
                        emission_class_arrays(ref state.output, class_source,
                            declaration.declared_symbol.get_parent()!)
                    }
                    class_cursor = declaration.parent.get_next()
                }
                source_cursor = class_source.sources.get_next()
            }
        }
        pass += 1u64
    }

    append_text(ref state.output, "int main(void) {\n    ly_init(ly_entry_site);\n")
    append_text(ref state.output, f"    f{entry.output_id}(")
    append_text(ref state.output, ");\n    return 0;\n}\n")
    return Result<unit>.Ok(())
}

// Shared block walk: statement mode discards values; value mode captures only the
// final undiscarded expression. Checked transfers never fall through to a store.
func emission_block(state: ref EmissionState, source: SourceFile, node: SyntaxNode,
    value_mode: bool, result: u64) -> Result<unit> {
    let local_start = len(state.local_owners)
    let temporary_start = len(state.temporary_owners)
    append_text(ref state.output, "{\n")
    var current: SyntaxNode? = node.children.get_first()
    var assigned = false
    while current != null {
        let statement: SyntaxNode = current!
        current = statement.parent.get_next()
        if value_mode && current == null && statement.semantic_continues {
            if statement.kind is SyntaxKind.ExpressionStatement {
                let expression: SyntaxNode = statement.children.get_first()!
                let value = emission_expression(ref state, source, expression)?
                if expression.fact!.semantic_type.kind is ScalarKind.Array {
                    emission_array_store(ref state, source, expression, result, value,
                        semantic_fresh_array(source, expression))
                } else {
                    let value_type = expression.fact!.semantic_type
                    if value_type.kind is ScalarKind.Class && value_type.class_symbol.get_child()!.counted_class {
                        // Preserve the chosen holder before branch-local cleanup.
                        let object_class = value_type.class_symbol.get_child()!
                        append_text(ref state.output, f"t{result} = ly_c{object_class.output_id}_retain(t{value}, ")
                        emission_site(ref state.output, source, expression)
                        append_text(ref state.output, ");\n")
                    } else {
                        append_text(ref state.output, f"t{result} = t{value};\n")
                    }
                }
                assigned = true
            } else if statement.kind is SyntaxKind.If {
                emission_if(ref state, source, statement, true, result)?
                assigned = true
            } else {
                emission_statement(ref state, source, statement)?
            }
        } else {
            emission_statement(ref state, source, statement)?
        }
        if !statement.semantic_continues {
            break
        }
    }
    if value_mode && node.semantic_continues && !assigned {
        append_text(ref state.output, f"t{result} = (ly_unit){{0}};\n")
    }
    emission_array_cleanup(ref state, local_start, temporary_start)
    state.local_owners.truncate(local_start)
    state.temporary_owners.truncate(temporary_start)
    append_text(ref state.output, "}\n")
    return Result<unit>.Ok(())
}

func emission_if(state: ref EmissionState, source: SourceFile, node: SyntaxNode,
    value_mode: bool, result: u64) -> Result<unit> {
    let condition: SyntaxNode = node.children.get_first()!
    let then_arm: SyntaxNode = condition.parent.get_next()!
    let alternative: SyntaxNode? = then_arm.parent.get_next()
    // The first condition belongs to the enclosing statement/value region.
    // Its temporary holders survive the selected arm and that arm's cleanup.
    let value = emission_expression(ref state, source, condition)?
    append_text(ref state.output, f"if (t{value})\n")
    emission_block(ref state, source, then_arm, value_mode, result)?
    if alternative != null {
        let arm: SyntaxNode = alternative!
        append_text(ref state.output, "else {\n")
        if arm.kind is SyntaxKind.If {
            let nested_start = len(state.temporary_owners)
            emission_if(ref state, source, arm, value_mode, result)?
            // Nested conditions run only in this else branch. Release their
            // holders before the corresponding C declarations leave scope.
            emission_array_cleanup(ref state, len(state.local_owners), nested_start)
            state.temporary_owners.truncate(nested_start)
        } else {
            emission_block(ref state, source, arm, value_mode, result)?
        }
        append_text(ref state.output, "}\n")
    }
    return Result<unit>.Ok(())
}

func emission_value_if(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, result: u64) -> Result<unit> {
    if node.fact!.semantic_type.kind is ScalarKind.Array {
        emission_array_slot(ref state, node.fact!.semantic_type, result, false)
    } else {
        let semantic_type = node.fact!.semantic_type
        let type_name = emission_storage_type(semantic_type)
        if semantic_type.kind is ScalarKind.Class && semantic_type.class_symbol.get_child()!.counted_class {
            append_text(ref state.output, f"{type_name} t{result} = 0;\n")
            // The result belongs to the enclosing expression region, not either arm.
            emission_counted_owner(ref state, source, node, semantic_type, result, false)
        } else {
            append_text(ref state.output, f"{type_name} t{result};\n")
        }
    }
    return emission_if(ref state, source, node, true, result)
}
