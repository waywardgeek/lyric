package compiler
import "common"

// Locals are indexed before checking, but source-position lookup keeps them
// invisible until after their complete declaration (including initializer). Their
// symbols remain scope-owned for name bindings; leaving a block does not delete
// declarations or export block-local assignment facts into an outer join.
func semantic_binding(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<unit> {
    let pattern: SyntaxNode = node.children.get_first()!
    if pattern.kind is SyntaxKind.Wildcard {
        // A visible discard still checks and evaluates its initializer.
        if !semantic_text(source, node, "let") || node.children.get_count() != 2u64 {
            return Result<unit>.Err(semantic_unsupported(analysis, source, pattern))
        }
        let initializer: SyntaxNode = pattern.parent.get_next()!
        let _ = semantic_expression(analysis, source, scope, initializer, null)?
        return Result<unit>.Ok(())
    }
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
        var index = 0u64
        for part in pattern.children() {
            let position = component.components.get_at(index)
            semantic_pattern(analysis, source, scope, part, position.target.get_parent()!, publish)?
            index += 1
        }
    } else if publish {
        let symbol = pattern.declared_symbol.get_parent()!
        symbol.semantic_type = component
        symbol.owns_aggregate = semantic_aggregate(component.kind)
        symbol.definitely_assigned = true
        symbol.possibly_assigned = true
    } else {
        let plain = pattern.kind is SyntaxKind.PatternName && pattern.children.get_count() == 1u64
        let typed = pattern.kind is SyntaxKind.PatternTyped && pattern.children.get_count() == 2u64
        if !plain && !typed {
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
    var found: SemanticSymbol? = null
    if target.kind is SyntaxKind.Member {
        semantic_global_member(analysis, source, scope, target, found)?
    }
    if target.kind is SyntaxKind.Member && found == null {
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
    if found == null && !(target.kind is SyntaxKind.Name) {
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
    if found == null {
        found = scope_lookup_at(source, scope, name, target.span.start.offset)
    }
    if found == null {
        let spelling = name.get_name()
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, target), 301u32, f"Unknown name '{spelling}'."))
    }
    let symbol = found!
    if symbol.kind is SymbolKind.Constant {
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, target), 308u32,
            f"Cannot assign immutable binding '{name.get_name()}'."))
    }
    if !(symbol.kind is SymbolKind.Local || symbol.kind is SymbolKind.Parameter || symbol.kind is SymbolKind.Global) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, target))
    }
    let single_assignment = semantic_single_assignment(symbol) || semantic_match_slot(symbol)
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
        let floats = semantic_float(symbol.semantic_type!.kind) && semantic_float(fact.semantic_type.kind)
        if (!floats && (semantic_integer_width(symbol.semantic_type!.kind) == 0u64 ||
            semantic_integer_width(fact.semantic_type.kind) == 0u64)) {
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
        if (symbol.kind is SymbolKind.Global && semantic_aggregate(fact.semantic_type.kind) &&
            !semantic_transferable(source, semantic_unwrap(value))) {
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, value), 306u32,
                "Existing aggregate storage requires explicit 'copy'."))
        }
    }
    // Resolution of a destination is not a read or a store. Publish assignment
    // only after checking RHS, so `x = x` cannot initialize an unreadable x.
    // The RHS may initialize this same immutable binding through a value-if.
    if single_assignment && symbol.possibly_assigned {
        let spelling = name.get_name()
        return Result<unit>.Err(semantic_error(analysis, source, semantic_position(source, target),
            308u32, f"Cannot assign immutable binding '{spelling}' again."))
    }
    let binding = IdentifierBinding(analysis, target, symbol)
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

// Before checking guards and bodies, only later alternatives use these locals.
// IdentifierBinding prepends, so the head tells us who supplied the last copy.
func semantic_supplied(local: SemanticSymbol, pattern: SyntaxNode) -> bool {
    let latest = local.uses.get_first()
    if latest == null {
        return false
    }
    var node: SyntaxNode = latest!.identifier.get_parent()!
    while !(node.kind is SyntaxKind.Patterns) {
        if node == pattern {
            return true
        }
        node = node.parent.get_parent()!
    }
    return false
}

// Whole subjects and payloads introduce the same immutable, arm-local copies.
func semantic_match_local(analysis: SemanticAnalysis, source: SourceFile,
    bindings: SemanticScope, pattern: SyntaxNode, part: SyntaxNode, component: SemanticType) -> Result<unit> {
    let leaf: SyntaxNode = part.children.get_first()!
    let spelling = semantic_name(source, leaf)
    let local = bindings.symbols.get(spelling)
    if pattern.parent.get_parent()!.children.get_first() != pattern {
        if (local == null || local!.semantic_type != component || semantic_supplied(local!, pattern)) {
            return Result<unit>.Err(semantic_error(analysis, source, leaf.span.start,
                304u32, "Alternatives must bind the same names once with identical types."))
        }
        IdentifierBinding(analysis, part, local!)
        return Result<unit>.Ok(())
    }
    if local != null {
        return Result<unit>.Err(semantic_error(analysis, source, leaf.span.start,
            304u32, "Duplicate pattern binding."))
    }
    SemanticSymbol(bindings, part, spelling, SymbolKind.Local, null, false)
    semantic_pattern(analysis, source, bindings, part, component, false)?
    semantic_pattern(analysis, source, bindings, part, component, true)?
    return Result<unit>.Ok(())
}

func semantic_match_pattern(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, bindings: SemanticScope, root: SyntaxNode,
    pattern: SyntaxNode, subject: SemanticType) -> Result<unit> {
    if pattern.kind is SyntaxKind.PatternTyped {
        let annotation: SyntaxNode = pattern.children.get_last()!
        let selected = semantic_read_type(analysis, source, scope, annotation)?
        if (subject.kind is ScalarKind.Union &&
            semantic_union_index(subject, selected) < subject.components.get_length()) {
            // Coverage needs the whole domain; the local holds just the chosen payload.
            pattern.fact = SemanticFact(subject, ValueCategory.Value,
                IntegerConstant { present: false, negative: false, magnitude: 0u64 })
            return semantic_match_local(analysis, source, bindings, root, pattern, selected)
        }
        return Result<unit>.Err(semantic_error(analysis, source, annotation.span.start,
            304u32, "Typed pattern requires an exact union alternative."))
    }
    if pattern.kind is SyntaxKind.Wildcard {
        return Result<unit>.Ok(())
    }
    if pattern.kind is SyntaxKind.PatternTuple {
        if !(subject.kind is ScalarKind.Tuple) || subject.components.get_length() != pattern.children.get_count() as u64 {
            return Result<unit>.Err(semantic_error(analysis, source, pattern.span.start,
                304u32, "Tuple pattern does not match the subject shape."))
        }
        var position = 0u64
        for component in pattern.children() {
            let target = subject.components.get_at(position).target.get_parent()!
            semantic_match_pattern(analysis, source, scope, bindings, root, component, target)?
            position += 1
        }
        return Result<unit>.Ok(())
    }
    if pattern.kind is SyntaxKind.PatternLiteral || pattern.kind is SyntaxKind.PatternNegative {
        if semantic_integer_width(subject.kind) != 0u64 {
            let negative = pattern.kind is SyntaxKind.PatternNegative
            var digits: SyntaxNode = pattern
            if negative {
                digits = pattern.children.get_first()!
            }
            // Only integer pattern tokens start with a digit. They have
            // source text, not a lexer-decoded byte value.
            let first = source.bytes[digits.text_offset]
            if first >= 48u8 && first <= 57u8 {
                let number = semantic_integer(analysis, source, pattern, digits, negative, subject)?
                if number.semantic_type == subject {
                    pattern.fact = number
                    return Result<unit>.Ok(())
                }
            }
        }
        let truth = semantic_text(source, pattern, "true")
        let absence = subject.kind is ScalarKind.Nullable && semantic_text(source, pattern, "null")
        let string_leaf = (pattern.kind is SyntaxKind.PatternLiteral && semantic_byte_array_type(subject) &&
            semantic_pattern_token(source, pattern).kind is TokenKind.String)
        if (!absence && !string_leaf && (!(subject.kind is ScalarKind.Bool) ||
            (!truth && !semantic_text(source, pattern, "false")))) {
            return Result<unit>.Err(semantic_error(analysis, source, pattern.span.start,
                304u32, "Literal pattern does not match the subject type."))
        }
        let literal = SemanticFact(subject, ValueCategory.Value,
            IntegerConstant { present: false, negative: false, magnitude: 0u64 })
        literal.boolean_pattern = truth
        pattern.fact = literal
        return Result<unit>.Ok(())
    }
    if !(pattern.kind is SyntaxKind.PatternName) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, pattern))
    }
    let name: SyntaxNode = pattern.children.get_first()!
    if !(subject.kind is ScalarKind.Enum) {
        if name.kind is SyntaxKind.Name && pattern.children.get_count() == 1u32 {
            return semantic_match_local(analysis, source, bindings, root, pattern, subject)
        }
        return Result<unit>.Err(semantic_unsupported(analysis, source, pattern))
    }
    let owner = subject.class_symbol.get_child()!
    semantic_check_qualifier(analysis, source, scope, name, subject)?
    let found = owner.member_scope.get_child()!.symbols.get(semantic_name(source, name))
    if found == null || !(found!.kind is SymbolKind.Variant) {
        if name.kind is SyntaxKind.Name && pattern.children.get_count() == 1u32 {
            return semantic_match_local(analysis, source, bindings, root, pattern, subject)
        }
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            301u32, "Unknown enum variant in pattern."))
    }
    let variant = found!
    var count = 0u32
    if pattern.children.get_count() == 2u32 {
        count = pattern.children.get_last()!.children.get_count()
    }
    if count as u64 != variant.member_scope.get_child()!.fields.get_length() {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            304u32, "Variant pattern payload count does not match its declaration."))
    }
    if count != 0u32 {
        let arguments: SyntaxNode = pattern.children.get_last()!
        var index = 0u64
        for part in arguments.children() {
            let field = variant.member_scope.get_child()!.fields.get_at(index)
            semantic_match_pattern(analysis, source, scope, bindings, root, part, field.semantic_type!)?
            index = index + 1u64
        }
    }
    IdentifierBinding(analysis, pattern, variant)
    return Result<unit>.Ok(())
}

// A coverage cell is the actual checked test, or null for an unrestricted
// position. This includes names supplied by later alternatives, not just declarations.
func semantic_constraint(pattern: SyntaxNode) -> SyntaxNode? {
    if (pattern.kind is SyntaxKind.PatternLiteral || pattern.kind is SyntaxKind.PatternNegative ||
        pattern.kind is SyntaxKind.PatternTuple || pattern.kind is SyntaxKind.PatternTyped) {
        return pattern
    }
    if pattern.kind is SyntaxKind.Wildcard || pattern.declared_symbol.get_parent() != null {
        return null
    }
    if pattern.binding.get_child()!.symbol.get_parent()!.kind is SymbolKind.Local {
        return null
    }
    return pattern
}

// A union column splits by the payload type of the shared local, a boolean by its checked literal.
func semantic_choice_rows(rows: [SyntaxNode?], width: u64, column: u64,
    truth: bool, alternative: SemanticType?) -> bool {
    var split: [SyntaxNode?] = []
    var start = 0u64
    while start < len(rows) {
        let cell: SyntaxNode? = rows[start + column]
        var include = cell == null
        if cell != null {
            if alternative == null {
                include = cell!.fact!.boolean_pattern == truth
            } else {
                var local = cell!.declared_symbol.get_parent()
                if local == null {
                    local = cell!.binding.get_child()!.symbol.get_parent()
                }
                include = local!.semantic_type == alternative
            }
        }
        if include {
            if column + 1u64 == width {
                return true
            }
            var tail = column + 1u64
            while tail < width {
                split.push(rows[start + tail])
                tail += 1
            }
        }
        start += width
    }
    return semantic_covered(split, width - column - 1u64)
}

// When unrestricted tails leave a hole, every possible integer must
// contribute. Partition actual rows by successive bits, not by enumerating
// the domain. Equal constants reach one leaf and keep all their own tails.
func semantic_integer_split(rows: [SyntaxNode?], width: u64, column: u64,
    var offsets: [u64], first: u64, end: u64, bits: u64, var tails: [SyntaxNode?]) -> bool {
    if end - first < (1u64 << bits) {
        return false
    }
    var index = first
    if bits == 0u64 {
        if column + 1u64 == width {
            return true
        }
        let saved = len(tails)
        while index < end {
            let start = offsets[index]
            var tail = column + 1u64
            while tail < width {
                tails.push(rows[start + tail])
                tail += 1
            }
            index += 1
        }
        let covered = semantic_covered(tails, width - column - 1u64)
        tails.truncate(saved)
        return covered
    }
    let mask = 1u64 << (bits - 1u64)
    var middle = first
    while index < end {
        let position = offsets[index]
        let test: SyntaxNode = rows[position + column]!
        if (semantic_low_bits(test.fact!.integer) & mask) == 0u64 {
            offsets[index] = offsets[middle]
            offsets[middle] = position
            middle += 1
        }
        index += 1
    }
    return (semantic_integer_split(rows, width, column, offsets, first, middle, bits - 1u64, tails) &&
        semantic_integer_split(rows, width, column, offsets, middle, end, bits - 1u64, tails))
}

func semantic_literal_rows(rows: [SyntaxNode?], width: u64, column: u64, bits: u64) -> bool {
    var tails: [SyntaxNode?] = []
    var start = 0u64
    while start < len(rows) {
        if rows[start + column] == null {
            if column + 1u64 == width {
                return true
            }
            var tail = column + 1u64
            while tail < width {
                tails.push(rows[start + tail])
                tail += 1
            }
        }
        start += width
    }
    // These rows participate in every split, including the residual domain.
    if semantic_covered(tails, width - column - 1u64) {
        return true
    }
    // Only finite integer domains can be exhausted by singleton literals.
    if bits == 0u64 || bits == 64u64 || len(rows) / width < (1u64 << bits) {
        return false
    }
    var offsets: [u64] = []
    start = 0u64
    while start < len(rows) {
        if rows[start + column] != null {
            offsets.push(start)
        }
        start += width
    }
    let count = len(offsets)
    return semantic_integer_split(rows, width, column, offsets, 0u64, count, bits, tails)
}

// A tuple has one product. A variant has one product for its active tag.
func semantic_product_rows(rows: [SyntaxNode?], width: u64, column: u64,
    variant: SemanticSymbol?, arity: u64, var split: [SyntaxNode?]) -> bool {
    var start = 0u64
    var matched = false
    while start < len(rows) {
        let cell: SyntaxNode? = rows[start + column]
        if (cell == null || variant == null ||
            cell!.binding.get_child()!.symbol.get_parent() == variant) {
            if cell == null {
                var index = 0u64
                while index < arity {
                    split.push(null)
                    index += 1
                }
            } else if arity != 0u64 {
                let test: SyntaxNode = cell!
                var arguments: SyntaxNode = test
                if variant != null {
                    arguments = test.children.get_last()!
                }
                for part in arguments.children() {
                    split.push(semantic_constraint(part))
                }
            }
            matched = true
            var tail = column + 1u64
            while tail < width {
                split.push(rows[start + tail])
                tail += 1
            }
        }
        start += width
    }
    let remaining = width - column - 1u64 + arity
    return matched && (remaining == 0u64 || semantic_covered(split, remaining))
}

// Rows are contiguous in a single scratch buffer. Skip leading unconstrained
// columns together. Preserve the tail of EACH surviving row: covering each
// column independently would accept a diagonal and miss the crossed pairs.
func semantic_covered(rows: [SyntaxNode?], width: u64) -> bool {
    if len(rows) == 0u64 {
        return false
    }
    var column = width
    var start = 0u64
    var example: SyntaxNode? = null
    while start < len(rows) {
        var offset = 0u64
        while offset < width && rows[start + offset] == null {
            offset += 1
        }
        if offset == width {
            return true
        }
        if offset < column {
            column = offset
            example = rows[start + offset]
        }
        start += width
    }
    let selected: SyntaxNode = example!
    if selected.kind is SyntaxKind.PatternTyped {
        let domain = selected.fact!.semantic_type
        var index = 0u64
        while index < domain.components.get_length() {
            let alternative = domain.components.get_at(index).target.get_parent()!
            if !semantic_choice_rows(rows, width, column, false, alternative) {
                return false
            }
            index += 1u64
        }
        return true
    }
    if selected.kind is SyntaxKind.PatternLiteral || selected.kind is SyntaxKind.PatternNegative {
        let bits = semantic_integer_width(selected.fact!.semantic_type.kind)
        if !(selected.fact!.semantic_type.kind is ScalarKind.Bool) {
            return semantic_literal_rows(rows, width, column, bits)
        }
        return (semantic_choice_rows(rows, width, column, false, null) &&
            semantic_choice_rows(rows, width, column, true, null))
    }
    var split: [SyntaxNode?] = []
    if selected.kind is SyntaxKind.PatternTuple {
        return semantic_product_rows(rows, width, column, null, selected.children.get_count() as u64, split)
    }
    let scope = selected.binding.get_child()!.symbol.get_parent()!.scope.get_parent()!
    for variant in scope.symbols() {
        if variant.kind is SymbolKind.Variant {
            split.truncate(0u64)
            let arity = variant.member_scope.get_child()!.fields.get_length()
            if !semantic_product_rows(rows, width, column, variant, arity, split) {
                return false
            }
        }
    }
    return true
}

// An ordered match is a chain of branch joins. Balance each frame on failure;
// only continuing arms contribute definite-assignment and result-type facts.
// Check a guard on the selected path, after bindings but before the body.
// The caller balances the assignment frame on either kind of failure.
func semantic_selected_arm(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, function: SemanticSymbol?, arm: SyntaxNode,
    expected: SemanticType?, value_mode: bool) -> Result<bool> {
    let bindings = arm.block_scope.get_parent()!
    let patterns: SyntaxNode = arm.children.get_first()!
    let guard: SyntaxNode = patterns.parent.get_next()!
    if guard.kind is SyntaxKind.Guard {
        let condition: SyntaxNode = guard.children.get_first()!
        let table = analysis.compilation.get_parent()!.types.get_parent()!
        let boolean = canonical_type(table, ScalarKind.Bool)
        let tested = semantic_expression(analysis, source, bindings, condition, boolean)?
        semantic_require_type(analysis, source, condition, boolean, tested.semantic_type)?
        assignment_step(scope, AssignmentStep.Guard, false, false)
    }
    let block: SyntaxNode = arm.children.get_last()!
    return semantic_block(analysis, source, bindings, function, block, expected, value_mode)
}

func semantic_match_arms(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, function: SemanticSymbol?, arm: SyntaxNode,
    expected: SemanticType?, value_mode: bool) -> Result<bool> {
    let block: SyntaxNode = arm.children.get_last()!
    let next: SyntaxNode? = arm.parent.get_next()
    assignment_step(scope, AssignmentStep.Begin, false, false)
    let checked = semantic_selected_arm(analysis, source, scope, function, arm, expected, value_mode)
    var left = false
    match checked {
        Ok(continues) => { left = continues }
        Err(status) => {
            assignment_step(scope, AssignmentStep.Finish, false, false)
            return Result<bool>.Err(status)
        }
    }
    assignment_step(scope, AssignmentStep.Else, false, false)
    var right = false
    if next != null {
        let rest = semantic_match_arms(analysis, source, scope, function, next!, expected, value_mode)
        match rest {
            Ok(continues) => { right = continues }
            Err(status) => {
                assignment_step(scope, AssignmentStep.Finish, false, false)
                return Result<bool>.Err(status)
            }
        }
    }
    assignment_step(scope, AssignmentStep.Finish, left, right)
    arm.semantic_continues = left || right
    let table = analysis.compilation.get_parent()!.types.get_parent()!
    var result_type = canonical_type(table, ScalarKind.Unit)
    if value_mode && arm.semantic_continues {
        if !left {
            result_type = next!.fact!.semantic_type
        } else if !right {
            result_type = block.fact!.semantic_type
        } else {
            let left_type = block.fact!.semantic_type
            let right_type = next!.fact!.semantic_type
            var joined: SemanticType? = left_type
            if left_type != right_type {
                joined = semantic_arithmetic_type(left_type, right_type)
            }
            if joined == null {
                return Result<bool>.Err(semantic_error(analysis, source, arm.span.start,
                    304u32, "Incompatible match branch types."))
            }
            result_type = joined!
        }
    }
    arm.fact = SemanticFact(result_type, ValueCategory.Value,
        IntegerConstant { present: false, negative: false, magnitude: 0u64 })
    return Result<bool>.Ok(arm.semantic_continues)
}

func semantic_byte_array_type(subject: SemanticType) -> bool {
    return subject.kind is ScalarKind.Array && subject.element.get_parent()!.kind is ScalarKind.U8
}

func semantic_match(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, function: SemanticSymbol?, node: SyntaxNode,
    expected: SemanticType?, value_mode: bool) -> Result<bool> {
    let subject: SyntaxNode = node.children.get_first()!
    let fact = semantic_expression(analysis, source, scope, subject, null)?
    if !(fact.semantic_type.kind is ScalarKind.Enum || fact.semantic_type.kind is ScalarKind.Union || fact.semantic_type.kind is ScalarKind.Bool ||
        fact.semantic_type.kind is ScalarKind.Nullable || fact.semantic_type.kind is ScalarKind.Tuple ||
        semantic_byte_array_type(fact.semantic_type) || semantic_integer_width(fact.semantic_type.kind) != 0u64) {
        return Result<bool>.Err(semantic_unsupported(analysis, source, subject))
    }
    var rows: [SyntaxNode?] = []
    var current = subject.parent.get_next()
    while current != null {
        let arm: SyntaxNode = current!
        if !(arm.children.get_last()!.kind is SyntaxKind.Block) {
            return Result<bool>.Err(semantic_unsupported(analysis, source, arm))
        }
        let bindings = SemanticScope(analysis, scope, null, null)
        bindings.block.insert(arm)
        let patterns: SyntaxNode = arm.children.get_first()!
        for pattern in patterns.children() {
            semantic_match_pattern(analysis, source, scope, bindings, pattern, pattern, fact.semantic_type)?
            if arm.children.get_count() == 2u32 {
                rows.push(semantic_constraint(pattern))
            }
            if pattern != patterns.children.get_first() {
                var local = bindings.symbols.get_first()
                while local != null {
                    if !semantic_supplied(local!, pattern) {
                        return Result<bool>.Err(semantic_error(analysis, source, pattern.span.start,
                            304u32, "Alternative omits a binding."))
                    }
                    local = local!.scope.get_next()
                }
            }
        }
        current = arm.parent.get_next()
    }
    if !semantic_covered(rows, 1u64) {
        return Result<bool>.Err(semantic_error(analysis, source, node.span.start,
            304u32, "Match must cover every possible value; guarded arms do not establish coverage."))
    }
    let first: SyntaxNode = subject.parent.get_next()!
    let continues = semantic_match_arms(analysis, source, scope, function, first, expected, value_mode)?
    node.fact = first.fact
    node.semantic_continues = continues
    return Result<bool>.Ok(continues)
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
    while current != null {
        let function = current!.function.get_parent()
        if function != null {
            return function
        }
        current = current!.lexical_parent.get_parent()
    }
    return null
}

func semantic_value_choice(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, expected: SemanticType?) -> Result<SemanticFact> {
    let function = semantic_enclosing_function(scope)
    // Input annotations and field types can query a block outside a function.
    // They need normal lexical checking, not a fabricated return target.
    var continues = false
    if node.kind is SyntaxKind.Match {
        continues = semantic_match(analysis, source, scope, function, node, expected, true)?
    } else if node.kind is SyntaxKind.MatchType {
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
    do {
        // Skip separators only after the preceding expression saw its raw successor.
        while ((current == null && resume != null) ||
            (current != null && current!.kind is SyntaxKind.DiscardResult)) {
            if current == null {
                current = resume
                resume = null
            } else {
                current = current!.parent.get_next()
            }
        }
    } while current != null {
        let statement: SyntaxNode = current!
        current = statement.parent.get_next()
        if !continues {
            return Result<bool>.Err(semantic_unsupported(analysis, source, statement))
        }
        let tail = value_mode && current == null
        match statement.kind {
            Binding => { semantic_binding(analysis, source, scope, statement)? }
            Assignment => { semantic_assignment(analysis, source, scope, statement)? }
            Yield => {
                let value = statement.children.get_first()
                if function == null || function!.expansion.get_parent() == null || value == null {
                    return Result<bool>.Err(semantic_unsupported(analysis, source, statement))
                }
                let element = function!.semantic_type!
                let fact = semantic_expression(analysis, source, scope, value!, element)?
                semantic_require_type(analysis, source, value!, element, fact.semantic_type)?
            }
            Return => {
                let value: SyntaxNode? = statement.children.get_first()
                if function == null {
                    return Result<bool>.Err(semantic_unsupported(analysis, source, statement))
                }
                let return_type = function!.semantic_type!
                // A producer's result describes yield, not a return operand.
                if function!.expansion.get_parent() != null {
                    if value != null {
                        return Result<bool>.Err(semantic_error(analysis, source, statement.span.start,
                            304u32, "A generator return cannot supply a value."))
                    }
                } else if value != null {
                    let fact = semantic_expression(analysis, source, scope, value!, return_type)?
                    semantic_require_type(analysis, source, value!, return_type, fact.semantic_type)?
                    if semantic_aggregate(return_type.kind) {
                        let returned = semantic_unwrap(value!)
                        if !semantic_transferable(source, returned) {
                            return Result<bool>.Err(semantic_error(analysis, source,
                                semantic_position(source, returned), 306u32,
                                "Existing aggregate storage requires explicit 'copy'."))
                        }
                    }
                } else if !semantic_empty_return(return_type) {
                    let wanted = semantic_type_name(return_type)
                    return Result<bool>.Err(semantic_error(analysis, source,
                        semantic_position(source, function!.declaration.get_first()!),
                        304u32, f"Expected {wanted}, got unit."))
                }
                semantic_complete_constructor(analysis, source, function!, statement)?
                continues = false
            }
            For => {
                semantic_for(analysis, source, scope, function, statement)?
            }
            While => {
                semantic_while(analysis, source, scope, function, statement)?
                continues = statement.semantic_continues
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
                if !tail && plain.kind is SyntaxKind.Match {
                    continues = semantic_match(analysis, source, scope, function, plain, null, false)?
                } else if !tail && plain.kind is SyntaxKind.MatchType {
                    continues = semantic_match_type(analysis, source, scope, function, plain, null, false)?
                } else if !tail && plain.kind is SyntaxKind.If {
                    continues = semantic_if(analysis, source, scope, function, plain, null, false)?
                } else {
                    let context: SemanticType? = if tail { expected } else { null }
                    let fact = semantic_expression(analysis, source, scope, expression, context)?
                    if !tail && semantic_fallible(fact.semantic_type) {
                        return Result<bool>.Err(semantic_discard_error(analysis, source, expression))
                    }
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

// Follow lexical expansion origins, not dynamically nested visits. Two
// caller loops can independently use the very same concrete producer.
func semantic_recursive_producer(function: SemanticSymbol?, producer: SemanticSymbol) -> bool {
    var caller = function
    while caller != null && caller!.expansion.get_parent() != null {
        let expansion = caller!.expansion.get_parent()!
        if expansion.producer.get_parent() == producer {
            return true
        }
        caller = semantic_statement_function(expansion.site.get_parent()!)
    }
    return false
}

func semantic_check_producer(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol?, node: SyntaxNode, call: SyntaxNode,
    producer: SemanticSymbol) -> Result<unit> {
    if node.has_text || semantic_recursive_producer(function, producer) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, call))
    }
    let origin = semantic_body_source(producer)
    let expansion = semantic_expand_producer(analysis, producer, node)
    if expansion == null {
        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
    }
    semantic_expansion_parameters(expansion!)
    let clone = expansion!.declaration.get_child()!
    let body = semantic_body(clone)!
    semantic_block(analysis, origin, clone.function_scope.get_child()!, clone, body, null, false)?
    return semantic_check_reads(analysis, origin, body)
}

func semantic_for(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    function: SemanticSymbol?, node: SyntaxNode) -> Result<unit> {
    let pattern: SyntaxNode = node.children.get_first()!
    let iterable: SyntaxNode = pattern.parent.get_next()!
    if (!(pattern.kind is SyntaxKind.PatternName) ||
        !(iterable.kind is SyntaxKind.Iterable)) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
    }
    let input: SyntaxNode = iterable.children.get_first()!
    let fact = semantic_expression(analysis, source, scope, input, null)?
    // A producer may itself yield arrays. Resolve the call before looking
    // at the type: only ordinary array iteration removes one array layer.
    if input.kind is SyntaxKind.Call {
        let callee: SyntaxNode = input.children.get_first()!
        if callee.binding.get_child() != null {
            let selected = callee.binding.get_child()!.symbol.get_parent()!
            let origin = selected.declaring_source.get_parent()
            let syntax = selected.declaration.get_first()
            if origin != null && syntax != null && semantic_generator(origin!, syntax!) {
                semantic_check_producer(analysis, source, function, node, input, selected)?
            }
        }
    }
    var element = fact.semantic_type
    if node.expansion.get_child() == null {
        if !(element.kind is ScalarKind.Array) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, input))
        }
        if node.has_text {
            let place = semantic_unwrap(input)
            if (!(place.kind is SyntaxKind.Name) && !(place.kind is SyntaxKind.Member) &&
                !(place.kind is SyntaxKind.Index)) {
                return Result<unit>.Err(semantic_unsupported(analysis, source, input))
            }
            semantic_writable(analysis, source, place, fact)?
        }
        element = element.element.get_parent()!
    }

    // The consumer may never run. Only its continuing paths can repeat.
    let bindings = SemanticScope(analysis, scope, null, null)
    semantic_prepare_pattern(source, bindings, pattern, pattern, node.has_text)
    semantic_pattern(analysis, source, bindings, pattern, element, false)?
    semantic_pattern(analysis, source, bindings, pattern, element, true)?
    if node.has_text {
        let alias = pattern.declared_symbol.get_parent()!
        alias.acquisition = Acquisition.Ref
        alias.owns_aggregate = false
    } else if node.expansion.get_child() != null && semantic_aggregate(element.kind) {
        // A visit owns its copy, but only an explicit working copy is writable.
        pattern.declared_symbol.get_parent()!.read_only_storage = true
    }
    loop_step(scope, source, LoopStep.Begin)?
    loop_step(scope, source, LoopStep.Condition)?
    let body: SyntaxNode = node.children.get_last()!
    var checked = Result<unit>.Ok(())
    match semantic_block(analysis, source, bindings, function, body, null, false) {
        Err(error) => { checked = Result<unit>.Err(error) }
        Ok(repeats) => {
            if repeats {
                checked = loop_step(scope, source, LoopStep.Repeat)
            } else {
                checked = loop_step(scope, source, LoopStep.Finish)
            }
        }
    }
    if checked is Err {
        loop_step(scope, source, LoopStep.Abort)?
    }
    return checked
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
    return Result<unit>.Ok(())
}

func semantic_while_body(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, function: SemanticSymbol?, node: SyntaxNode) -> Result<unit> {
    // Only enclosing bindings have loop frames. A prefix introduces fresh
    // locals each time, visible through both the test and the successful body.
    let first: SyntaxNode = node.children.get_first()!
    var condition: SyntaxNode = first
    var iteration = scope
    if first.kind is SyntaxKind.Block {
        let reaches_test = semantic_block(analysis, source, scope, function, first, null, false)?
        iteration = first.block_scope.get_parent()!
        condition = first.parent.get_next()!
        node.semantic_continues = reaches_test
    } else {
        node.semantic_continues = true
    }
    let table = analysis.compilation.get_parent()!.types.get_parent()!
    let boolean = canonical_type(table, ScalarKind.Bool)
    let fact = semantic_expression(analysis, source, iteration, condition, boolean)?
    semantic_require_type(analysis, source, condition, boolean, fact.semantic_type)?
    loop_step(scope, source, LoopStep.Condition)?
    let body = condition.parent.get_next()
    var continues = true
    if body != null {
        continues = semantic_block(analysis, source, iteration, function, body!, null, false)?
    }
    if node.semantic_continues && continues {
        return loop_step(scope, source, LoopStep.Repeat)
    }
    return loop_step(scope, source, LoopStep.Finish)
}

// Check methods and top-level functions through the same body path. The
// prepared parameter scope supplies lexical lookup independently of membership.
func semantic_function_body(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let function = declaration.declared_symbol.get_parent()!
    let body = semantic_body(function)
    if semantic_foreign(function) {
        return Result<unit>.Ok(())
    }
    if body == null {
        return Result<unit>.Err(semantic_error(analysis, source,
            declaration.span.start, 342u32, "A callable declaration requires exactly one body."))
    }
    // Only a checked consumption supplies a consumer for the yield site.
    if semantic_generator(source, declaration) {
        return Result<unit>.Ok(())
    }
    let constructor = semantic_constructor(function)
    if constructor != null {
        semantic_reset_fields(constructor!, true)
    }
    let checked = semantic_block(analysis, semantic_body_source(function),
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
    if continues && !semantic_empty_return(function.semantic_type!) {
        let name = function.name.get_name()
        let result_name = semantic_type_name(function.semantic_type!)
        return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, declaration), 309u32,
            f"Function '{name}' may finish without returning {result_name}."))
    }
    return semantic_check_reads(analysis, semantic_body_source(function), body!)
}

// Early refusal can leave incomplete declarations. Clear marks in that case
// without dereferencing their fields. Finish the sweep even on an audit error.
func semantic_finish_types(analysis: SemanticAnalysis, completed: bool) -> Result<unit> {
    let compilation = analysis.compilation.get_parent()!
    let table = compilation.types.get_parent()!
    var pending = table.entries.get_first()
    var bad_pointee: SemanticSymbol? = null
    var problem: SemanticType? = null
    while pending != null {
        let domain: SemanticType = pending!
        pending = domain.table.get_next()
        // Forward declarations now have complete fields. A shared type table
        // may also contain wrappers from a different or retired analysis.
        if completed && bad_pointee == null && domain.kind is NativePointer {
            let element = domain.element.get_parent()!
            if (element.kind is Struct && canonical_pointer(analysis, element) == domain &&
                !semantic_native_value(element)) {
                bad_pointee = element.class_symbol.get_child()
            }
        }
        if domain.audit_union {
            domain.audit_union = false
            if completed && problem == null {
                problem = semantic_union_problem(domain, true)
            }
        }
    }
    if bad_pointee != null {
        let owner = bad_pointee!
        let source = owner.declaring_source.get_parent()!
        let site = owner.declaration.get_first()!
        return Result<unit>.Err(semantic_error(analysis, source, site.span.start,
            306u32, "A native pointer requires a plain-data record pointee."))
    }
    if problem != null {
        let declaration = problem!.class_symbol.get_child()
        var source: SourceFile = compilation.source_files.get_first()!
        var site: SyntaxNode = source.syntax_root.get_child()!
        if declaration != null {
            source = declaration!.declaring_source.get_parent()!
            site = declaration!.declaration.get_first()!
        }
        return Result<unit>.Err(semantic_error(analysis, source, site.span.start,
            306u32, "Unsupported storage in a union alternative."))
    }
    return Result<unit>.Ok(())
}

// Late methods may not yet have been called. Complete their signatures too.
func semantic_member_bodies(analysis: SemanticAnalysis, declaration: SyntaxNode) -> Result<unit> {
    for member in declaration.children() {
        if member.kind is SyntaxKind.Function {
            let method = member.declared_symbol.get_parent()!
            let source = method.declaring_source.get_parent()!
            semantic_signature(analysis, source, member)?
            semantic_function_body(analysis, source, member)?
        } else if member.kind is SyntaxKind.Field {
            let field = member.declared_symbol.get_parent()!
            let source = field.declaring_source.get_parent()!
            let scope = field.function_scope.get_child()
            if scope != null {
                let expression: SyntaxNode = semantic_body(field)!
                let value = semantic_expression(analysis, source, scope!, expression, field.semantic_type)?
                semantic_require_type(analysis, source, expression, field.semantic_type!, value.semantic_type)?
            }
        }
    }
    return Result<unit>.Ok(())
}

func semantic_check(analysis: SemanticAnalysis, executable: bool) -> Result<unit> {
    let checked = semantic_check_sources(analysis, executable)
    let errors = semantic_finish_errors(analysis, checked is Ok)
    semantic_finish_types(analysis, checked is Ok)?
    errors?
    checked?
    ir_program(analysis)?
    let program = analysis.ir.get_child()!
    ir_lower(program)?
    ir_validate(program)?
    ir_simplify(program)
    return ir_check(program)
}

func semantic_check_sources(analysis: SemanticAnalysis, executable: bool) -> Result<unit> {
    semantic_declarations(analysis)?
    let compilation = analysis.compilation.get_parent()!
    if executable {
        var first: SourceFile? = compilation.source_files.get_first()
        while first != null && first!.resident.get_parent() != null && first!.resident.get_parent()!.library {
            first = first!.sources.get_next()
        }
        if first == null {
            analysis.diagnostic = ParseResult {
                code: 305u32,
                position: Position { offset: 0u64, line: 1u64, column: 1u64 },
                message: "Executable requires a main function.",
            }
            return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, ""))
        }
        let source = first!
        let name = std.sym("main")
        var group: SemanticPackage? = source.logical_package.get_parent()
        if compilation.directory_input {
            group = analysis.packages.get(name)
        }
        var main_symbol: SemanticSymbol? = null
        if group != null {
            main_symbol = group!.declarations.get_child()!.symbols.get(name)
        }
        if main_symbol == null || !(main_symbol!.kind is SymbolKind.Function) {
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, source.syntax_root.get_child()!), 305u32,
                "Executable requires a main function."))
        }
        let entry = main_symbol!
        if entry.parameters.get_count() != 0u64 || entry.semantic_type == null || !(entry.semantic_type!.kind is ScalarKind.Unit) {
            let file = entry.declaring_source.get_parent()!
            return Result<unit>.Err(semantic_error(analysis, file,
                semantic_position(file, entry.declaration.get_first()!), 305u32,
                "main must have no parameters and return unit."))
        }
        analysis.entry.insert(entry)
    }
    var current_source: SourceFile? = compilation.source_files.get_first()
    while current_source != null {
        let source = current_source!
        for declaration in source.syntax_root.get_child()!.children() {
            if ((declaration.kind is SyntaxKind.Class || declaration.kind is SyntaxKind.Struct) &&
                semantic_nominal_parameters(declaration) == null) {
                semantic_member_bodies(analysis, declaration)?
            } else if (declaration.declared_symbol.get_parent() != null &&
                declaration.declared_symbol.get_parent()!.kind is SymbolKind.Function) {
                semantic_function_body(analysis, source, declaration)?
            }
        }
        current_source = source.sources.get_next()
    }
    // Either kind of body can discover more of the other kind. Recheck
    // the last processed links, not the entire lists, after each drain.
    var last_application: MultiClassInstantiation? = null
    var last_instance: GenericSpecialization? = null
    do {
        var active = analysis.applications.get_first()
        if last_application != null {
            active = last_application!.analysis.get_next()
        }
        while active != null {
            let application = active!
            for method in application.contributions() {
                if method.kind is SymbolKind.Function {
                    let file = method.declaring_source.get_parent()!
                    let declaration = method.declaration.get_first()!
                    semantic_signature(analysis, file, declaration)?
                    semantic_function_body(analysis, file, declaration)?
                }
            }
            last_application = application
            active = application.analysis.get_next()
        }
        var pending = analysis.instances.get_first()
        if last_instance != null {
            pending = last_instance!.discovery.get_next()
        }
        while pending != null {
            let instance = pending!
            let concrete = instance.declaration.get_child()!
            if concrete.kind is SymbolKind.Function {
                semantic_function_body(analysis, concrete.declaring_source.get_parent()!, concrete.declaration.get_first()!)?
            } else if concrete.kind is SymbolKind.Class || concrete.kind is SymbolKind.Struct {
                for root in concrete.declaration() {
                    semantic_member_bodies(analysis, root)?
                }
            }
            last_instance = instance
            pending = instance.discovery.get_next()
        }
    } while analysis.applications.get_last() != last_application
    semantic_instance_layouts(analysis)?
    // Only now do we have every use and its resolved callee. Follow the
    // field's reverse links instead of revisiting every expression.
    for application in analysis.applications() {
        for field in application.contributions() {
            if semantic_managed_buffer(field) {
                for use in field.uses() {
                    let node = use.identifier.get_parent()!
                    if !semantic_buffer_use(node) {
                        let source = semantic_site_source(field.declaring_source.get_parent()!, node)
                        return Result<unit>.Err(semantic_error(analysis, source,
                            semantic_position(source, node), 308u32, "Managed buffer cannot escape its relationship."))
                    }
                }
            }
        }
    }
    return Result<unit>.Ok(())
}

// Even a grouped borrow would lose the field's special element policy.
func semantic_buffer_use(node: SyntaxNode) -> bool {
    let parent = node.parent.get_parent()!
    if parent.kind is SyntaxKind.Index {
        return parent.children.get_first() == node
    }
    if parent.kind is SyntaxKind.Call {
        let callee = parent.children.get_first()!
        let binding = callee.binding.get_child()
        return (callee != node && binding != null &&
            binding!.symbol.get_parent()!.builtin is BuiltinKind.Length)
    }
    if parent.kind is SyntaxKind.Member && parent.children.get_first() == node {
        let call = parent.parent.get_parent()!
        if call.kind is SyntaxKind.Call && call.children.get_first() == parent {
            let operation = call.fact!.array_operation
            return (operation is ArrayOperation.Resize || operation is ArrayOperation.Reserve ||
                operation is ArrayOperation.Truncate)
        }
    }
    return false
}

// Both returns and global assignments need ownership. For a checked,
// ungrouped name the binding distinguishes an owner from a writable borrow.
func semantic_transferable(source: SourceFile, value: SyntaxNode) -> bool {
    if value.kind is SyntaxKind.Name {
        let symbol = value.binding.get_child()!.symbol.get_parent()!
        return symbol.owns_aggregate
    }
    return semantic_fresh_aggregate(source, value)
}

// Both explicit bare returns and a reachable end of the function body.
func semantic_empty_return(value: SemanticType) -> bool {
    if value.kind is ScalarKind.Unit || semantic_status(value) {
        return true
    }
    let success = semantic_result_value(value)
    return success != null && success!.kind is ScalarKind.Unit
}

func semantic_fallible(value: SemanticType) -> bool {
    return semantic_status(value) || semantic_result_value(value) != null
}

func semantic_discard_error(analysis: SemanticAnalysis, source: SourceFile, node: SyntaxNode) -> Status {
    return semantic_error(analysis, source, semantic_position(source, node), 304u32,
        "Fallible value must be used or explicitly discarded with let _.")
}

// Binding the left side of '=' identifies a slot, not a read of its contents.
func semantic_has_read(source: SourceFile, symbol: SemanticSymbol) -> bool {
    for use in symbol.uses() {
        let name = use.identifier.get_parent()!
        let parent = name.parent.get_parent()!
        if (!(parent.kind is SyntaxKind.Assignment) || parent.children.get_first() != name ||
                !semantic_text(source, parent, "=")) {
            return true
        }
    }
    return false
}

// Check after the entire body: a do-prefix binding can be used by the test.
// Predeclared names in unchecked branches have no checked type.
func semantic_check_reads(analysis: SemanticAnalysis, source: SourceFile, body: SyntaxNode) -> Result<unit> {
    var current = body.children.get_first()
    while current != null {
        var node: SyntaxNode = current!
        if node.kind is SyntaxKind.Binding {
            let symbol = node.declared_symbol.get_parent()
            if (symbol != null && symbol!.semantic_type != null &&
                    semantic_fallible(symbol!.semantic_type!) && !semantic_has_read(source, symbol!)) {
                return Result<unit>.Err(semantic_discard_error(analysis, source, node))
            }
        }
        current = node.children.get_first()
        while current == null && node != body {
            current = node.parent.get_next()
            node = node.parent.get_parent()!
        }
    }
    return Result<unit>.Ok(())
}
