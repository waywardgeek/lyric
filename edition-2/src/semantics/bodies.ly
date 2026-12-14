package compiler
import "common"

// Locals are indexed before checking, but source-position lookup keeps them
// invisible until after their complete declaration (including initializer). Their
// symbols remain scope-owned for name bindings; leaving a block does not delete
// declarations or export block-local assignment facts into an outer join.
func semantic_binding(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<unit> {
    let pattern: SyntaxNode = node.children.get_first()!
    if !(pattern.kind is SyntaxKind.PatternTuple) {
        if !(pattern.kind is SyntaxKind.PatternName) || pattern.children.get_count() != 1u64 {
            return Result<unit>.Err(semantic_unsupported(analysis, source, pattern))
        }
        let name_node: SyntaxNode = pattern.children.get_first()!
        if !(name_node.kind is SyntaxKind.Name) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, pattern))
        }
        let name = semantic_name(source, name_node)
        semantic_unique(analysis, source, scope, name_node, name)?
    }
    var next: SyntaxNode? = pattern.parent.get_next()
    var declared: SemanticType? = null
    var mode = Acquisition.Value
    var view: ParticipantBinding? = null
    if next != null {
        let annotation: SyntaxNode = next!
        if annotation.kind is SyntaxKind.Annotation {
            let type_node: SyntaxNode = annotation.children.get_first()!
            mode = semantic_acquisition(source, type_node)
            let annotation_type = semantic_acquired_node(source, type_node)
            declared = semantic_read_type(analysis, source, scope, annotation_type)?
            view = semantic_annotation_view(annotation_type)
            next = annotation.parent.get_next()
        }
    }

    let local_mode = if next != null { semantic_acquisition(source, next!) } else { mode }
    if ((!(mode is Acquisition.Value) || !(local_mode is Acquisition.Value))
        && (!semantic_text(source, node, "let") || next == null)) {
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, pattern), 325u32,
            "A reference local requires let and a reference initializer."))
    }
    if next != null {
        let initializer: SyntaxNode = next!
        let acquired = semantic_acquisition(source, initializer)
        if mode is Acquisition.Value {
            mode = acquired
        } else if !((mode is Acquisition.Ref && acquired is Acquisition.Ref)
            || (mode is Acquisition.ConstRef && acquired is Acquisition.ConstRef)) {
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, initializer), 327u32,
                "Reference binding requires explicit matching acquisition."))
        }
        let fact = semantic_expression(analysis, source, scope, initializer, declared)?
        if declared != null {
            if mode is Acquisition.Value {
                semantic_require_type(analysis, source, initializer, declared!, fact.semantic_type)?
            } else if declared! != fact.semantic_type {
                return Result<unit>.Err(semantic_error(analysis, source,
                    semantic_position(source, initializer), 304u32,
                    "Reference binding must have exactly the selected type."))
            }
        } else {
            declared = fact.semantic_type
            view = fact.participant_view.get_parent()
        }
    }
    if next == null && !(mode is Acquisition.Value) {
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, node), 327u32,
            "Reference binding requires an initializer."))
    }
    if pattern.kind is SyntaxKind.PatternTuple {
        if next == null || !(mode is Acquisition.Value) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, pattern))
        }
        semantic_pattern(analysis, source, scope, pattern, declared!, false)?
        return semantic_pattern(analysis, source, scope, pattern, declared!, true)
    }
    // Preparation established identity; checking alone publishes its type/state.
    let symbol = node.declared_symbol.get_parent()!
    symbol.semantic_type = declared!
    semantic_declare_view(symbol, view)
    symbol.acquisition = mode
    symbol.read_only_storage = mode is Acquisition.ConstRef
    if next != null && semantic_aggregate(declared!.kind) {
        symbol.read_only_storage = symbol.read_only_storage || next!.fact!.read_only_storage
    }
    symbol.owns_aggregate = false
    if semantic_aggregate(declared!.kind) && mode is Acquisition.Value {
        symbol.owns_aggregate = next == null
        if next != null {
            symbol.owns_aggregate = semantic_fresh_aggregate(source, next!)
        }
    }
    symbol.definitely_assigned = next != null
    symbol.possibly_assigned = next != null
    return Result<unit>.Ok(())
}

// Validate the entire pattern before publishing any assignment state.
// Walking the bounded syntax again avoids a separate list of proposed locals.
func semantic_pattern(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    pattern: SyntaxNode, component: SemanticType, publish: bool) -> Result<unit> {
    if pattern.kind is SyntaxKind.Wildcard {
        return Result<unit>.Ok(())
    }
    if pattern.kind is SyntaxKind.PatternTuple {
        if !(component.kind is Tuple) || component.components.get_length() != pattern.children.get_count() {
            return Result<unit>.Err(semantic_error(analysis, source, semantic_position(source, pattern),
                304u32, "Tuple pattern must match the initializer shape."))
        }
        var child = pattern.children.get_first()
        var index = 0u64
        while child != null {
            let part: SyntaxNode = child!
            let position = component.components.get_at(index)
            semantic_pattern(analysis, source, scope, part, position.target.get_parent()!, publish)?
            index += 1
            child = part.parent.get_next()
        }
    } else if publish {
        let symbol = pattern.declared_symbol.get_parent()!
        symbol.semantic_type = component
        symbol.owns_aggregate = semantic_aggregate(component.kind)
        symbol.definitely_assigned = true
        symbol.possibly_assigned = true
    } else {
        if !(pattern.kind is SyntaxKind.PatternName) || pattern.children.get_count() != 1u64 {
            return Result<unit>.Err(semantic_unsupported(analysis, source, pattern))
        }
        let leaf: SyntaxNode = pattern.children.get_first()!
        if !(leaf.kind is SyntaxKind.Name) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, pattern))
        }
        if pattern.declared_symbol.get_parent() == null {
            return Result<unit>.Err(semantic_error(analysis, source, leaf.span.start,
                302u32, "Duplicate declaration in binding."))
        }
        semantic_unique(analysis, source, scope, leaf, semantic_name(source, leaf))?
    }
    return Result<unit>.Ok(())
}

func semantic_assignment(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<unit> {
    let target: SyntaxNode = node.children.get_first()!
    if target.kind is SyntaxKind.Member {
        if !semantic_text(source, node, "=") {
            return Result<unit>.Err(semantic_unsupported(analysis, source, node))
        }
        let receiver: SyntaxNode = target.children.get_first()!
        let receiver_fact = semantic_expression(analysis, source, scope, receiver, null)?
        let selected = semantic_field(analysis, source, scope, target, false)?
        semantic_writable(analysis, source, target, selected)?
        let expression: SyntaxNode = node.children.get_last()!
        let value = semantic_expression(analysis, source, scope, expression, selected.semantic_type)?
        semantic_require_type(analysis, source, expression, selected.semantic_type, value.semantic_type)?
        if semantic_self_constructor(receiver) != null {
            let field = target.binding.get_child()!.symbol.get_parent()!
            field.definitely_assigned = true
            field.possibly_assigned = true
        }
        return Result<unit>.Ok(())
    }
    if target.kind is SyntaxKind.Index {
        // Element selection is a storage write, not assignment to the container
        // binding. Lifetime checking separately validates the selection across RHS effects.
        if !semantic_text(source, node, "=") {
            return Result<unit>.Err(semantic_unsupported(analysis, source, node))
        }
        let selected = semantic_expression(analysis, source, scope, target, null)?
        semantic_writable(analysis, source, target, selected)?
        let operand: SyntaxNode = node.children.get_last()!
        let value = semantic_expression(analysis, source, scope, operand, selected.semantic_type)?
        semantic_require_type(analysis, source, operand, selected.semantic_type, value.semantic_type)?
        return Result<unit>.Ok(())
    }
    if !(target.kind is SyntaxKind.Name) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
    }
    // Sharing numeric lowering must not enable later assignment operators.
    if (!semantic_text(source, node, "=") &&
        !semantic_operator(source, node, "+") &&
        !semantic_operator(source, node, "-") &&
        !semantic_operator(source, node, "*") &&
        !semantic_operator(source, node, "/") &&
        !semantic_operator(source, node, "!+") &&
        !semantic_operator(source, node, "!-") &&
        !semantic_operator(source, node, "!*")) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
    }
    let name = semantic_name(source, target)
    let found = scope_lookup_at(scope, name, target.span.start.offset)
    if found == null {
        let spelling = name.get_name()
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, target), 301u32, f"Unknown name '{spelling}'."))
    }
    let symbol = found!
    if !((symbol.kind is SymbolKind.Local) || (symbol.kind is SymbolKind.Parameter)) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, target))
    }
    let single_assignment = semantic_single_assignment(symbol)
    if single_assignment && symbol.possibly_assigned {
        let spelling = name.get_name()
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, target), 308u32,
            f"Cannot assign immutable binding '{spelling}' again."))
    }
    if symbol.acquisition is Acquisition.ConstRef || symbol.read_only_storage {
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, target), 323u32,
            "Cannot write through const ref binding."))
    }
    let compound = !semantic_text(source, node, "=")
    if compound && !analysis.unevaluated && !symbol.definitely_assigned {
        let spelling = name.get_name()
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, target), 307u32,
            f"Local '{spelling}' is not definitely assigned."))
    }
    let value: SyntaxNode = node.children.get_last()!
    let fact = semantic_expression(analysis, source, scope, value, symbol.semantic_type)?
    if compound {
        if (semantic_integer_width(symbol.semantic_type!.kind) == 0u64 ||
            semantic_integer_width(fact.semantic_type.kind) == 0u64) {
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, node), 312u32,
                "Compound arithmetic requires compatible numeric operands."))
        }
        // Reading a mutable target supplies its type, never a guessed constant.
        let previous = SemanticFact(symbol.semantic_type!, ValueCategory.Value,
            IntegerConstant { present: false, negative: false, magnitude: 0u64 })
        let result = semantic_binary_fact(analysis, source, node, previous, fact)?
        semantic_require_type(analysis, source, value, symbol.semantic_type!, result.semantic_type)?
    } else {
        semantic_require_type(analysis, source, value, symbol.semantic_type!, fact.semantic_type)?
    }
    // Resolution of a destination is not a read or a store. Publish assignment
    // only after checking RHS, so `x = x` cannot initialize an unreadable x.
    // The RHS may initialize this same immutable binding through a value-if.
    if single_assignment && symbol.possibly_assigned {
        let spelling = name.get_name()
        return Result<unit>.Err(semantic_error(analysis, source, semantic_position(source, target),
            308u32, f"Cannot assign immutable binding '{spelling}' again."))
    }
    let binding = IdentifierBinding(target, symbol)
    target.fact = SemanticFact(symbol.semantic_type!, ValueCategory.Place,
        IntegerConstant { present: false, negative: false, magnitude: 0u64 })
    if single_assignment {
        loop_write(analysis, symbol, semantic_position(source, target))
    }
    symbol.definitely_assigned = true
    symbol.possibly_assigned = true
    return Result<unit>.Ok(())
}

// An if statement and a value-if use the same effects, scopes, and joins.
// Only value mode asks continuing arms to publish a block-tail fact.
func semantic_if(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    function: SemanticSymbol?, node: SyntaxNode, expected: SemanticType?,
    value_mode: bool) -> Result<bool> {
    let condition: SyntaxNode = node.children.get_first()!
    let then_block: SyntaxNode = condition.parent.get_next()!
    let alternative: SyntaxNode? = then_block.parent.get_next()
    if value_mode && alternative == null {
        return Result<bool>.Err(semantic_error(analysis, source, semantic_position(source, node),
            319u32, "Value-producing if requires an else branch."))
    }
    let table = analysis.compilation.get_parent()!.types.get_parent()!
    let bool_type = canonical_type(table, ScalarKind.Bool)
    let condition_fact = semantic_expression(analysis, source, scope, condition, bool_type)?
    semantic_require_type(analysis, source, condition, bool_type, condition_fact.semantic_type)?
    assignment_step(scope, AssignmentStep.Begin, false, false)
    let left_result = semantic_block(analysis, source, scope, function,
        then_block, expected, value_mode)
    var left_continues = false
    match left_result {
        Ok(continues) => { left_continues = continues }
        Err(status) => {
            assignment_step(scope, AssignmentStep.Finish, false, false)
            return Result<bool>.Err(status)
        }
    }
    assignment_step(scope, AssignmentStep.Else, false, false)
    var right_continues = true
    if alternative != null {
        let arm: SyntaxNode = alternative!
        var right_result = Result<bool>.Ok(true)
        if arm.kind is SyntaxKind.If {
            right_result = semantic_if(analysis, source, scope, function, arm, expected, value_mode)
        } else {
            right_result = semantic_block(analysis, source, scope, function, arm, expected, value_mode)
        }
        match right_result {
            Ok(continues) => { right_continues = continues }
            Err(status) => {
                assignment_step(scope, AssignmentStep.Finish, false, false)
                return Result<bool>.Err(status)
            }
        }
    }
    assignment_step(scope, AssignmentStep.Finish, left_continues, right_continues)
    node.semantic_continues = left_continues || right_continues
    if !value_mode || !node.semantic_continues {
        return Result<bool>.Ok(node.semantic_continues)
    }
    var result_type: SemanticType? = expected
    if result_type == null {
        if !left_continues {
            result_type = alternative!.fact!.semantic_type
        } else if !right_continues {
            result_type = then_block.fact!.semantic_type
        } else {
            let left_type = then_block.fact!.semantic_type
            let right_type = alternative!.fact!.semantic_type
            if left_type == right_type {
                result_type = left_type
            } else {
                result_type = semantic_arithmetic_type(left_type, right_type)
                if result_type == null {
                    let left_name = semantic_type_name(left_type)
                    let right_name = semantic_type_name(right_type)
                    return Result<bool>.Err(semantic_error(analysis, source,
                        semantic_position(source, node), 320u32,
                        f"Incompatible conditional branch types: {left_name} and {right_name}."))
                }
            }
        }
    }
    node.fact = SemanticFact(result_type!, ValueCategory.Value, IntegerConstant { present: false, negative: false, magnitude: 0u64 })
    return Result<bool>.Ok(true)
}

func semantic_unwrap(node: SyntaxNode) -> SyntaxNode {
    var current: SyntaxNode = node
    while current.kind is SyntaxKind.Expression || current.kind is SyntaxKind.Group {
        current = current.children.get_first()!
    }
    return current
}

func semantic_enclosing_function(scope: SemanticScope) -> SemanticSymbol? {
    var current: SemanticScope? = scope
    var function: SemanticSymbol? = null
    while current != null {
        function = current!.function.get_parent()
        if function != null {
            break
        }
        current = current!.lexical_parent.get_parent()
    }
    return function
}

func semantic_value_choice(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, expected: SemanticType?) -> Result<SemanticFact> {
    let function = semantic_enclosing_function(scope)
    // Input annotations and field types can query a block outside a function.
    // They need normal lexical checking, not a fabricated return target.
    var continues = false
    if node.kind is SyntaxKind.MatchType {
        continues = semantic_match_type(analysis, source, scope, function, node, expected, true)?
    } else {
        continues = semantic_if(analysis, source, scope, function, node, expected, true)?
    }
    if !continues {
        // Expression-wide never/transfer propagation is not part of this chapter.
        return Result<SemanticFact>.Err(semantic_unsupported(analysis, source, node))
    }
    return Result<SemanticFact>.Ok(node.fact!)
}

func semantic_block(analysis: SemanticAnalysis, source: SourceFile, parent: SemanticScope,
    function: SemanticSymbol?, block: SyntaxNode, expected: SemanticType?,
    value_mode: bool) -> Result<bool> {
    let scope = semantic_prepare_block(analysis, source, parent, block)
    let table = analysis.compilation.get_parent()!.types.get_parent()!
    var tail_type = canonical_type(table, ScalarKind.Unit)
    var current: SyntaxNode? = block.children.get_first()
    var resume: SyntaxNode? = null
    if current != null && current!.kind is SyntaxKind.Prepare {
        let prepare: SyntaxNode = current!
        if (function == null || semantic_body(function!) != block ||
            semantic_operation(function!) is RelationshipOperation.None) {
            return Result<bool>.Err(semantic_error(analysis, source, prepare.span.start,
                303u32, "Preparation must begin a relationship operation."))
        }
        resume = prepare.parent.get_next()
        let body: SyntaxNode = prepare.children.get_first()!
        current = body.children.get_first()
    }
    var continues = true
    while current != null || resume != null {
        if current == null {
            current = resume
            resume = null
        }
        let statement: SyntaxNode = current!
        current = statement.parent.get_next()
        if statement.kind is SyntaxKind.DiscardResult {
            continue
        }
        if !continues {
            return Result<bool>.Err(semantic_unsupported(analysis, source, statement))
        }
        let tail = value_mode && current == null
        match statement.kind {
            Binding => { semantic_binding(analysis, source, scope, statement)? }
            Assignment => { semantic_assignment(analysis, source, scope, statement)? }
            Return => {
                let value: SyntaxNode? = statement.children.get_first()
                if function == null {
                    return Result<bool>.Err(semantic_unsupported(analysis, source, statement))
                }
                let return_type = function!.semantic_type!
                if value != null {
                    let fact = semantic_expression(analysis, source, scope, value!, return_type)?
                    semantic_require_type(analysis, source, value!, return_type, fact.semantic_type)?
                    if semantic_aggregate(return_type.kind) {
                        let returned = semantic_unwrap(value!)
                        var transferable = semantic_fresh_aggregate(source, returned)
                        if returned.kind is SyntaxKind.Name {
                            let symbol = returned.binding.get_child()!.symbol.get_parent()!
                            transferable = symbol.owns_aggregate
                        }
                        if !transferable {
                            return Result<bool>.Err(semantic_unsupported(analysis, source, returned))
                        }
                    }
                } else {
                    semantic_require_type(analysis, source, function!.declaration.get_child()!,
                        return_type, canonical_type(table, ScalarKind.Unit))?
                }
                semantic_complete_constructor(analysis, source, function!, statement)?
                continues = false
            }
            While => {
                semantic_while(analysis, source, scope, function, statement)?
            }
            Break => {
                semantic_loop_transfer(analysis, source, function, statement, LoopStep.Break)?
                continues = false
            }
            Continue => {
                semantic_loop_transfer(analysis, source, function, statement, LoopStep.Back)?
                continues = false
            }
            If => {
                continues = semantic_if(analysis, source, scope, function, statement, expected, tail)?
                if tail && continues {
                    tail_type = statement.fact!.semantic_type
                }
            }
            ExpressionStatement => {
                let expression: SyntaxNode = statement.children.get_first()!
                let plain = semantic_unwrap(expression)
                if !tail && plain.kind is SyntaxKind.MatchType {
                    continues = semantic_match_type(analysis, source, scope, function, plain, null, false)?
                } else if !tail && plain.kind is SyntaxKind.If {
                    continues = semantic_if(analysis, source, scope, function, plain, null, false)?
                } else {
                    let context: SemanticType? = if tail { expected } else { null }
                    let fact = semantic_expression(analysis, source, scope, expression, context)?
                    if tail {
                        tail_type = fact.semantic_type
                        if expected != null {
                            semantic_require_type(analysis, source, expression, expected!, tail_type)?
                        }
                    }
                }
            }
            default => { return Result<bool>.Err(semantic_unsupported(analysis, source, statement)) }
        }
        statement.semantic_continues = continues
    }
    block.semantic_continues = continues
    if value_mode && continues {
        if expected != null {
            semantic_require_type(analysis, source, block, expected!, tail_type)?
        }
        block.fact = SemanticFact(tail_type, ValueCategory.Value, IntegerConstant { present: false, negative: false, magnitude: 0u64 })
    }
    return Result<bool>.Ok(continues)
}

// Resolve the nearest lexical loop, including transfers in a value-if condition.
// Syntax ancestry is authoritative; no copied active-loop stack is needed.
func semantic_loop_transfer(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol?, node: SyntaxNode, step: LoopStep) -> Result<unit> {
    var current: SyntaxNode? = node.parent.get_parent()
    while current != null {
        let ancestor: SyntaxNode = current!
        if ancestor.kind is SyntaxKind.While {
            // A query checks the transfer target but contributes no runtime edge.
            if analysis.unevaluated {
                return Result<unit>.Ok(())
            }
            var parent: SyntaxNode? = ancestor.parent.get_parent()
            while parent != null {
                let enclosing: SyntaxNode = parent!
                if enclosing.kind is SyntaxKind.Block {
                    return loop_step(enclosing.block_scope.get_parent()!, source, step)
                }
                parent = enclosing.parent.get_parent()
            }
        }
        current = ancestor.parent.get_parent()
    }
    let spelling = if step is LoopStep.Break { "break" } else { "continue" }
    var location = node
    if function != null {
        location = function!.declaration.get_child()!
    }
    return Result<unit>.Err(semantic_error(analysis, source,
        semantic_position(source, location), 315u32, f"{spelling} requires an enclosing loop."))
}

func semantic_while(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, function: SemanticSymbol?, node: SyntaxNode) -> Result<unit> {
    loop_step(scope, source, LoopStep.Begin)?
    // Capture before propagating: every error restores entry flags and pops frames.
    let checked = semantic_while_body(analysis, source, scope, function, node)
    match checked {
        Err(error) => {
            loop_step(scope, source, LoopStep.Abort)?
            return Result<unit>.Err(error)
        }
        Ok(_) => {}
    }
    return loop_step(scope, source, LoopStep.Finish)
}

func semantic_while_body(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, function: SemanticSymbol?, node: SyntaxNode) -> Result<unit> {
    let condition: SyntaxNode = node.children.get_first()!
    let body: SyntaxNode = condition.parent.get_next()!
    let table = analysis.compilation.get_parent()!.types.get_parent()!
    let boolean = canonical_type(table, ScalarKind.Bool)
    let fact = semantic_expression(analysis, source, scope, condition, boolean)?
    semantic_require_type(analysis, source, condition, boolean, fact.semantic_type)?
    loop_step(scope, source, LoopStep.Condition)?
    let continues = semantic_block(analysis, source, scope, function, body, null, false)?
    if continues {
        loop_step(scope, source, LoopStep.Back)?
    }
    // Conservatively retain a false-condition exit even for a literal true.
    node.semantic_continues = true
    return Result<unit>.Ok(())
}

// Check methods and top-level functions through the same body path. The
// prepared parameter scope supplies lexical lookup independently of membership.
func semantic_function_body(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let function = declaration.declared_symbol.get_parent()!
    let body = semantic_body(function)
    if body == null {
        let owner = function.scope.get_parent()!.class_owner.get_parent()
        if owner != null && owner!.kind is SymbolKind.Struct {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 342u32, "Missing struct method implementation."))
        }
        return Result<unit>.Err(semantic_unsupported(analysis, source, declaration))
    }
    let constructor = semantic_constructor(function)
    if constructor != null {
        semantic_reset_fields(constructor!, true)
    }
    let checked = semantic_block(analysis, source,
        function.function_scope.get_child()!, function, body!, null, false)
    // Capture every error before resetting constructor-only field flow state.
    var completion = Result<unit>.Ok(())
    match checked {
        Ok(continues) => {
            if continues {
                completion = semantic_complete_constructor(analysis, source, function, declaration)
            }
        }
        Err(error) => {}
    }
    if constructor != null {
        semantic_reset_fields(constructor!, false)
    }
    let continues = checked?
    completion?
    if continues && !(function.semantic_type!.kind is ScalarKind.Unit) {
        let name = function.name.get_name()
        let result_name = semantic_type_name(function.semantic_type!)
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, declaration), 309u32,
            f"Function '{name}' may finish without returning {result_name}."))
    }
    return Result<unit>.Ok(())
}

func semantic_check(analysis: SemanticAnalysis, executable: bool) -> Result<unit> {
    semantic_declarations(analysis)?
    let compilation = analysis.compilation.get_parent()!
    let global = analysis.global_scope.get_child()!
    if executable {
        let main_symbol = scope_lookup(global, std.sym("main"))
        let source = compilation.source_files.get_first()!
        if main_symbol == null || !(main_symbol!.kind is SymbolKind.Function) {
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, source.syntax_root!), 305u32,
                "Executable requires a main function."))
        }
        let entry = main_symbol!
        if entry.parameters.get_count() != 0u64 || !(entry.semantic_type!.kind is ScalarKind.Unit) {
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, entry.declaration.get_child()!), 305u32,
                "main must have no parameters and return unit."))
        }
    }
    var current_source: SourceFile? = compilation.source_files.get_first()
    while current_source != null {
        let source = current_source!
        var current: SyntaxNode? = source.syntax_root!.children.get_first()
        while current != null {
            let declaration: SyntaxNode = current!
            if declaration.kind is SyntaxKind.DiscardResult {
                current = declaration.parent.get_next()
                continue
            }
            if declaration.kind is SyntaxKind.Class || declaration.kind is SyntaxKind.Struct {
                var next_member: SyntaxNode? = declaration.children.get_first()
                while next_member != null {
                    let member: SyntaxNode = next_member!
                    if member.kind is SyntaxKind.Function {
                        semantic_function_body(analysis, source, member)?
                    } else if member.kind is SyntaxKind.Field {
                        let field = member.declared_symbol.get_parent()!
                        let scope = field.function_scope.get_child()
                        if scope != null {
                            let expression: SyntaxNode = semantic_body(field)!
                            let value = semantic_expression(analysis, source, scope!, expression, field.semantic_type)?
                            semantic_require_type(analysis, source, expression, field.semantic_type!, value.semantic_type)?
                        }
                    }
                    next_member = member.parent.get_next()
                }
            } else if (declaration.declared_symbol.get_parent() != null &&
                declaration.declared_symbol.get_parent()!.kind is SymbolKind.Function) {
                semantic_function_body(analysis, source, declaration)?
            }
            current = declaration.parent.get_next()
        }
        current_source = source.sources.get_next()
    }
    var active = analysis.applications.get_first()
    while active != null {
        let application = active!
        var entry = application.contributions.get_first()
        while entry != null {
            let method = entry!
            if method.kind is SymbolKind.Function {
                semantic_function_body(analysis, method.declaring_source.get_parent()!, method.declaration.get_child()!)?
            }
            entry = method.application.get_next()
        }
        active = application.analysis.get_next()
    }
    // Checking the tail may append work. Advance only after the body returns.
    var pending = analysis.instances.get_first()
    while pending != null {
        let instance = pending!
        let function = instance.callable.get_child()!
        semantic_function_body(analysis, function.declaring_source.get_parent()!, function.declaration.get_child()!)?
        pending = instance.discovery.get_next()
    }
    ir_program(analysis)?
    let program = analysis.ir.get_child()!
    ir_lower(program)?
    ir_validate(program)?
    ir_simplify(program)
    return ir_check(program)
}
