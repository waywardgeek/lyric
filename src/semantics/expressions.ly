package compiler
import common

func semantic_pattern_token(source: SourceFile, node: SyntaxNode) -> Token {
    // Tokens stay ordered and unchanged after parsing. Lower-bound search avoids
    // a full token scan for every literal, without storing another node payload.
    var low = 0u64
    var high = source.tokens.get_length()
    while low < high {
        let middle = low + (high - low) / 2u64
        let token = source.tokens.get_at(middle)
        if token.span.start.offset < node.text_offset {
            low = middle + 1u64
        } else {
            high = middle
        }
    }
    assert(low < source.tokens.get_length())
    let token = source.tokens.get_at(low)
    assert(token.span.start.offset == node.text_offset)
    return token
}

func semantic_literal_token(source: SourceFile, node: SyntaxNode) -> Token {
    let token = semantic_pattern_token(source, node)
    assert(token.has_value)
    return token
}

func semantic_text(source: SourceFile, node: SyntaxNode, const text: [u8]) -> bool {
    if !node.has_text || node.text_length != len(text) {
        return false
    }
    var index = 0u64
    while index < len(text) {
        if source.bytes[node.text_offset + index] != text[index] {
            return false
        }
        index += 1u64
    }
    return true
}

// A subset conversion preserves each exact alternative. It is not a
// search for compatible injections of the individual payloads.
func semantic_union_accepts(expected: SemanticType, actual: SemanticType) -> bool {
    if !(expected.kind is ScalarKind.Union) {
        return false
    }
    let count = expected.components.get_length()
    if !(actual.kind is ScalarKind.Union) {
        return semantic_union_injection(expected, actual) < count
    }
    if actual.components.get_length() > count {
        return false
    }
    var index = 0u64
    while index < actual.components.get_length() {
        if semantic_union_index(expected, semantic_part(actual, index)) == count {
            return false
        }
        index += 1u64
    }
    return true
}

func semantic_require_type(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode, expected: SemanticType, actual: SemanticType) -> Result<unit> {
    if semantic_can_widen(actual, expected) {
        return Result<unit>.Ok(())
    }
    let variant = semantic_injection_variant(actual, expected)
    if variant != null {
        semantic_queue_error(source, variant!, node)
        return Result<unit>.Ok(())
    }
    if semantic_union_accepts(expected, actual) {
        return Result<unit>.Ok(())
    }
    let wanted = semantic_type_name(expected)
    let found = semantic_type_name(actual)
    return Result<unit>.Err(semantic_error(analysis, source,
        semantic_position(source, node), 304u32, f"Expected {wanted}, got {found}."))
}

func semantic_queue_error(source: SourceFile, variant: SemanticSymbol, input: SyntaxNode) {
    if variant.name == `Err` && semantic_result_value(variant.semantic_type!) != null {
        if input.error_site.parent == null {
            source.pending_errors.append(input)
        }
    }
}

// Prove only an explicitly null-backed record, directly or in the sole
// return of a zero-argument factory. Never interpret a second call.
func semantic_known_ok(source: SourceFile, input: SyntaxNode) -> bool {
    var record: SyntaxNode = semantic_unwrap(input)
    var origin = source
    if record.kind is SyntaxKind.Call && record.children.get_count() == 1u64 {
        let callee: SyntaxNode = record.children.first!
        let binding = callee.binding.child
        if binding == null {
            return false
        }
        let function = binding!.symbol.parent!
        if !(function.kind is SymbolKind.Function) {
            return false
        }
        let body = semantic_body(function)
        if body == null || body!.children.first == null || body!.children.first != body!.children.last {
            return false
        }
        let statement: SyntaxNode = body!.children.first!
        if !(statement.kind is SyntaxKind.Return) || statement.children.first == null {
            return false
        }
        record = semantic_unwrap(statement.children.first!)
        origin = semantic_body_source(function)
    }
    if (!(record.kind is SyntaxKind.Record) || record.children.get_count() != 2u64 ||
        record.fact == null || !semantic_status(record.fact!.semantic_type)) {
        return false
    }
    let name: SyntaxNode = record.children.first!
    let field: SyntaxNode = name.parent.next!
    let value = semantic_unwrap(field.children.first!)
    return value.kind is SyntaxKind.Literal && semantic_text(origin, value, "null")
}

func semantic_finish_errors(analysis: SemanticAnalysis, check: bool) -> Result<unit> {
    var result = Result<unit>.Ok(())
    var current = analysis.compilation.parent!.source_files.first
    while current != null {
        let file: SourceFile = current!
        while file.pending_errors.first != null {
            let input: SyntaxNode = file.pending_errors.first!
            if check && result is Ok && semantic_known_ok(file, input) {
                result = Result<unit>.Err(semantic_error(analysis, file,
                    semantic_position(file, input), 304u32, "Result.Err requires a non-OK status."))
            }
            file.pending_errors.remove(input)
        }
        current = file.sources.next
    }
    return result
}

func semantic_logical(source: SourceFile, node: SyntaxNode) -> bool {
    return ((node.kind is SyntaxKind.Binary) &&
        (semantic_text(source, node, "&&") || semantic_text(source, node, "||")))
}

// These shapes participate in the iterative scalar spine. Direct negative
// integer literals stay leaves; computed negation visits its operand normally.
func semantic_binary(source: SourceFile, node: SyntaxNode) -> bool {
    return ((node.kind is SyntaxKind.Binary) &&
        (semantic_text(source, node, "+") || semantic_text(source, node, "-") ||
        semantic_text(source, node, "*") || semantic_text(source, node, "/") ||
        semantic_text(source, node, "%") || semantic_text(source, node, "!+") ||
        semantic_text(source, node, "!-") || semantic_text(source, node, "!*") ||
        semantic_text(source, node, "&") || semantic_text(source, node, "|") ||
        semantic_text(source, node, "^") || semantic_comparison(source, node) ||
        semantic_shift(source, node) || semantic_logical(source, node)))
}

func semantic_group(source: SourceFile, node: SyntaxNode) -> bool {
    return ((node.kind is SyntaxKind.Group) || (node.kind is SyntaxKind.Expression) ||
        node.kind is SyntaxKind.Postfix ||
        (node.kind is SyntaxKind.Member) || node.kind is SyntaxKind.Cast ||
        node.kind is SyntaxKind.VariantTest ||
        ((node.kind is SyntaxKind.Unary) &&
            (semantic_text(source, node, "copy") || semantic_text(source, node, "!-") ||
             semantic_text(source, node, "!") ||
             (semantic_text(source, node, "-") &&
              !(node.children.first!.kind is SyntaxKind.Integer)))))
}

// Search real enum member scopes without publishing bindings. Ambiguity is a
// separate result: checking diagnoses it, while speculative discovery has no hint.
func semantic_unique_variant(source: SourceFile, name: Sym,
    var ambiguous: bool) -> SemanticSymbol? {
    ambiguous = false
    var selected: SemanticSymbol? = null
    let global = semantic_package_scope(source)
    for candidate in global.symbols() {
        if ((candidate.kind is SymbolKind.Enum || candidate.kind is SymbolKind.EnumTemplate) &&
            semantic_available(source, candidate)) {
            let variant = candidate.member_scope.child!.symbols.get(name)
            if variant != null && variant!.kind is SymbolKind.Variant {
                if selected != null {
                    ambiguous = true
                    return null
                }
                selected = variant
            }
        }
    }
    return selected
}

// No expected type is available during discovery. Lexical declarations still
// win, and payload compatibility must never disambiguate a constructor name.
func semantic_variant_hint(source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode) -> SemanticSymbol? {
    if callee.kind is SyntaxKind.Name {
        let name = semantic_name(source, callee)
        if scope_lookup_at(source, scope, name, callee.span.start.offset) != null {
            return null
        }
        var ambiguous = false
        return semantic_unique_variant(source, name, ambiguous)
    }
    if callee.kind is SyntaxKind.Member {
        let base: SyntaxNode = callee.children.first!
        if base.kind is SyntaxKind.Name {
            let owner = scope_lookup_at(source, scope, semantic_name(source, base), base.span.start.offset)
            if owner != null && owner!.kind is SymbolKind.Enum {
                let name = semantic_name(source, callee)
                let variant = owner!.member_scope.child!.symbols.get(name)
                if variant != null && variant!.kind is SymbolKind.Variant {
                    return variant
                }
            }
        }
    }
    return null
}

func semantic_package_storage(symbol: SemanticSymbol) -> bool {
    return symbol.kind is SymbolKind.Global || symbol.kind is SymbolKind.Constant
}

class SemanticScope {
    // The caller decides when the prefix denotes a package rather than a receiver.
    func check_package_qualifier(self, analysis: SemanticAnalysis, source: SourceFile,
        prefix: SyntaxNode) -> Result<unit> {
        let first = prefix.qualifier_base()
        let name = semantic_name(source, first)
        if scope_lookup_at(source, self, name, first.span.start.offset) != null {
            return Result<unit>.Err(semantic_error(analysis, source,
                prefix.span.start, 302u32, "Ambiguous package qualifier."))
        }
        return Result<unit>.Ok(())
    }
}

// Only an unrecognized qualifier can fall back to a runtime receiver.
func semantic_global_member(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<SyntaxNode?> {
    let prefix: SyntaxNode = node.children.first!
    let group = semantic_qualifier(analysis, source, prefix)
    if group == null || !semantic_package_visible(source, group!) {
        return Result<SyntaxNode?>.Ok(null)
    }
    scope.check_package_qualifier(analysis, source, prefix)?
    let name = semantic_name(source, node)
    let found = semantic_package_member(source, group!, name)
    if found == null || !(semantic_package_storage(found!)) {
        let spelling = name.get_name()
        return Result<SyntaxNode?>.Err(semantic_error(analysis, source,
            semantic_position(source, node), 301u32, f"Unknown global '{spelling}'."))
    }
    // Keep the declaration through type resolution; callers follow its live symbol link.
    let storage: SyntaxNode = found!.declaration.first!
    semantic_global_type(analysis, found!)?
    return Result<SyntaxNode?>.Ok(storage)
}

// Return the child to visit, or null when this node's hint is ready.
func semantic_hint_step(source: SourceFile, scope: SemanticScope,
    table: CanonicalTypes, node: SyntaxNode, var declaration: SemanticSymbol?) -> SyntaxNode? {
    // A qualified constructor has a type qualifier, not a runtime receiver.
    // Look up names for the hint without installing bindings.
    if node.semantic_phase == SEMANTIC_CLEAR {
        if node.kind is SyntaxKind.Member {
            let prefix: SyntaxNode = node.children.first!
            let group = semantic_qualifier(scope.analysis.parent!, source, prefix)
            if group != null && semantic_package_visible(source, group!) {
                let found = semantic_package_member(source, group!, semantic_name(source, node))
                if found != null && semantic_package_storage(found!) {
                    declaration = found
                    node.semantic_hint = found!.semantic_type
                }
                node.semantic_phase = SEMANTIC_READY
                return null
            }
        }
        var variant: SemanticSymbol? = null
        if node.kind is SyntaxKind.Name || node.kind is SyntaxKind.Member {
            variant = semantic_variant_hint(source, scope, node)
        } else if node.kind is SyntaxKind.Call {
            let callee: SyntaxNode = node.children.first!
            if callee.kind is SyntaxKind.Name || callee.kind is SyntaxKind.Member {
                variant = semantic_variant_hint(source, scope, callee)
            }
        }
        if variant != null {
            node.semantic_hint = variant!.semantic_type
            node.semantic_phase = SEMANTIC_READY
            declaration = variant
            return null
        }
    }
    let binary = semantic_binary(source, node) || node.kind is SyntaxKind.Index
    let group = (semantic_group(source, node)
        || !(semantic_acquisition(source, node) is Acquisition.Value))
    // Only the first array element supplies an intrinsic hint. Index
    // operands use the ordinary iterative two-child traversal below.
    let selection = (node.kind is SyntaxKind.Array &&
        node.children.first != null)
    let method = node.kind is SyntaxKind.Call && node.children.first!.kind is SyntaxKind.Member
    if node.semantic_phase == SEMANTIC_CLEAR && (binary || group || selection || method) {
        node.semantic_phase = SEMANTIC_HINT_LEFT_PENDING
        return node.children.first!
    }
    if binary && node.semantic_phase == SEMANTIC_HINT_LEFT_PENDING {
        node.semantic_phase = SEMANTIC_HINT_RIGHT_PENDING
        return node.children.last!
    }
    let child_declaration = declaration
    declaration = null
    if node.kind is SyntaxKind.Index {
        let receiver = node.children.first!
        if receiver.semantic_hint != null {
            if receiver.semantic_hint!.kind is ScalarKind.Array {
                node.semantic_hint = receiver.semantic_hint!.element.parent
            }
        }
    } else if binary {
        let left: SyntaxNode = node.children.first!
        let right: SyntaxNode = node.children.last!
        if semantic_comparison(source, node) || semantic_logical(source, node) {
            node.semantic_hint = canonical_type(table, ScalarKind.Bool)
        } else if semantic_shift(source, node) {
            node.semantic_hint = left.semantic_hint
        } else if left.semantic_hint == null {
            node.semantic_hint = right.semantic_hint
        } else if right.semantic_hint == null {
            node.semantic_hint = left.semantic_hint
        } else {
            node.semantic_hint = semantic_arithmetic_type(
                left.semantic_hint!, right.semantic_hint!)
        }
    } else if node.kind is SyntaxKind.Array {
        let first = node.children.first
        if first != null && first!.semantic_hint != null {
            node.semantic_hint = canonical_array(first!.semantic_hint!)
        }
    } else if node.kind is SyntaxKind.VariantTest {
        node.semantic_hint = canonical_type(table, ScalarKind.Bool)
    } else if node.kind is SyntaxKind.Cast {
        let target = node.children.last!
        if target.kind is SyntaxKind.TypeName {
            let symbol = scope_lookup_at(source, scope, semantic_name(source, target), target.span.start.offset)
            if symbol != null {
                if symbol!.kind is SymbolKind.Type {
                    node.semantic_hint = symbol!.semantic_type
                }
            }
        }
    } else if node.kind is SyntaxKind.Member {
        let receiver: SyntaxNode = node.children.first!
        if receiver.semantic_hint != null {
            let owner = receiver.semantic_hint!.class_symbol.child
            if owner != null {
                let name = semantic_name(source, node)
                if child_declaration != null && child_declaration!.kind is SymbolKind.Namespace {
                    declaration = child_declaration!.member_scope.child!.symbols.get(name)
                } else {
                    var endpoint: ParticipantBinding? = null
                    if child_declaration != null {
                        endpoint = child_declaration!.participant_view.parent
                    }
                    declaration = semantic_role_member(owner!, endpoint, name)
                }
                if declaration != null {
                    if declaration!.kind is SymbolKind.Field {
                        if semantic_accessible(source, declaration!) {
                            node.semantic_hint = declaration!.semantic_type
                        } else {
                            declaration = null
                        }
                    } else if declaration!.kind is SymbolKind.Namespace {
                        node.semantic_hint = receiver.semantic_hint
                    }
                }
            }
        }
    } else if group {
        let child: SyntaxNode = node.children.first!
        if node.kind is SyntaxKind.Postfix {
            if semantic_text(source, node, "?") {
                if child.semantic_hint != null {
                    node.semantic_hint = semantic_success_type(table, child.semantic_hint!)
                }
            } else if child.semantic_hint != null && child.semantic_hint!.kind is ScalarKind.Nullable {
                declaration = child_declaration
                node.semantic_hint = child.semantic_hint!.element.parent
            }
        } else if semantic_text(source, node, "!") {
            node.semantic_hint = canonical_type(table, ScalarKind.Bool)
        } else {
            declaration = child_declaration
            node.semantic_hint = child.semantic_hint
        }
    } else if node.kind is SyntaxKind.Float {
        node.semantic_hint = canonical_type(table, semantic_float_kind(source, node))
    } else if node.kind is SyntaxKind.Byte {
        node.semantic_hint = canonical_type(table, ScalarKind.U8)
    } else if node.kind is SyntaxKind.Integer {
        node.semantic_hint = semantic_integer_hint(table, source, node)
    } else if (node.kind is SyntaxKind.Unary) && semantic_text(source, node, "-") {
        let child: SyntaxNode = node.children.first!
        if child.kind is SyntaxKind.Integer {
            node.semantic_hint = semantic_integer_hint(table, source, child)
        }
    } else if node.kind is SyntaxKind.If {
        let preview = semantic_preview_if(source, scope, table, node)
        node.semantic_hint = preview.semantic_type
    } else if node.kind is SyntaxKind.String || node.kind is SyntaxKind.InterpolatedString {
        node.semantic_hint = canonical_array(canonical_type(table, ScalarKind.U8))
    } else if node.kind is SyntaxKind.Unit {
        node.semantic_hint = canonical_type(table, ScalarKind.Unit)
    } else if node.kind is SyntaxKind.Literal {
        if semantic_text(source, node, "true") || semantic_text(source, node, "false") {
            node.semantic_hint = canonical_type(table, ScalarKind.Bool)
        }
    } else if node.kind is SyntaxKind.Name {
        let symbol = scope_lookup_at(source, scope, semantic_name(source, node), node.span.start.offset)
        if symbol != null {
            if symbol!.kind is SymbolKind.Local || symbol!.kind is SymbolKind.Parameter || semantic_package_storage(symbol!) {
                declaration = symbol
                node.semantic_hint = symbol!.semantic_type
            }
        }
    } else if node.kind is SyntaxKind.Call {
        let callee: SyntaxNode = node.children.first!
        if callee.kind is SyntaxKind.Name {
            let symbol = scope_lookup_at(source, scope, semantic_name(source, callee), callee.span.start.offset)
            if symbol != null {
                if (symbol!.kind is SymbolKind.Function || symbol!.kind is SymbolKind.Class) {
                    declaration = symbol
                    node.semantic_hint = symbol!.semantic_type
                }
            }
        } else if method && child_declaration != null {
            if child_declaration!.kind is SymbolKind.Function {
                declaration = child_declaration
                node.semantic_hint = declaration!.semantic_type
            }
        }
    }
    node.semantic_phase = SEMANTIC_READY
    return null
}

// A read-only, bottom-up hint walk. Pending states resume after their child;
// READY marks a completed hint, including the absence of an intrinsic type.
// Names are looked up but not read or bound; calls supply only their result type.
func semantic_discover(source: SourceFile, scope: SemanticScope,
    table: CanonicalTypes, root: SyntaxNode) {
    // Only unary receiver paths carry a view. The just-completed child’s
    // declaration suffices; no hint links are needed on syntax nodes.
    var declaration: SemanticSymbol? = null
    var cursor: SyntaxNode? = root
    while cursor != null {
        let node = cursor!
        cursor = semantic_hint_step(source, scope, table, node, declaration)
        if cursor == null && node != root {
            cursor = node.parent.parent!
        }
    }
}

// Discovery visits method callees but not arguments. Arguments run and
// clear separate invocations. Prune zero-phase
// subtrees so nested calls do not repeatedly walk already-cleared descendants.
// Cleanup never destroys nodes or accepted facts.
value class SyntaxNode {
    func clear_scratch(self) {
        var node: SyntaxNode = self
        do {
            var child: SyntaxNode? = null
            if node.semantic_phase != SEMANTIC_CLEAR {
                node.semantic_phase = SEMANTIC_CLEAR
                node.semantic_hint = null
                node.semantic_expected = null
                child = node.children.first
            }
            if child != null {
                node = child!
            } else {
                while node != self && node.parent.next == null {
                    node = node.parent.parent!
                }
                if node != self {
                    node = node.parent.next!
                }
            }
        } while node != self
    }
}

func semantic_expression(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, root: SyntaxNode, expected: SemanticType?) -> Result<SemanticFact> {
    // Evaluation must leave this scope alive to unwind its assignment frames.
    preserve scope
    let compilation = analysis.compilation.parent!
    let table = compilation.types.parent!
    semantic_discover(source, scope, table, root)
    root.semantic_expected = expected
    // Capture the Result before cleanup: ? here would leak traversal state.
    var open_branches = 0u64
    let result = semantic_evaluate(analysis, source, scope, table, root, open_branches)
    // An operand error can leave nested short-circuit frames open. They all
    // belong to this invocation's scope; restore innermost first before returning.
    while open_branches != 0u64 {
        assignment_step(scope, AssignmentStep.Finish, false, false)
        open_branches -= 1u64
    }
    root.clear_scratch()
    return result
}

// As in discovery, null means complete. Failure is a distinct outcome:
// the caller must unwind any unfinished short-circuit branches.
func semantic_value_step(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, table: CanonicalTypes, node: SyntaxNode,
    var open_branches: u64) -> Result<SyntaxNode?> {
    preserve scope
    let binary = semantic_binary(source, node) || node.kind is SyntaxKind.Index
    let group = semantic_group(source, node)
    if node.semantic_phase == SEMANTIC_READY && node.kind is SyntaxKind.Member {
        let storage_node = semantic_global_member(analysis, source, scope, node)?
        if storage_node != null {
            let found = storage_node!.declared_symbol.parent
            let binding = IdentifierBinding(analysis, node, found!)
            node.fact = SemanticFact(found!.semantic_type!, ValueCategory.Place,
                IntegerConstant { present: false, negative: false, magnitude: 0u64 })
            node.fact!.read_only_storage = found!.read_only_storage
            return Result<SyntaxNode?>.Ok(null)
        }
    }
    // A bare variant is a value, not a field access on a runtime receiver.
    // Resolve it before descending into a qualified enum name. Ordinary
    // lexical bindings leave this path untouched.
    if (node.semantic_phase == SEMANTIC_READY &&
        (node.kind is SyntaxKind.Name || node.kind is SyntaxKind.Member)) {
        var inferred = false
        semantic_called_variant(analysis, source, scope, node, node.semantic_expected, inferred)?
        let binding = node.binding.child
        if binding != null && binding!.symbol.parent!.kind is SymbolKind.Variant {
            node.fact = semantic_variant_call(analysis, source, scope,
                node, binding!.symbol.parent!, inferred)?
            return Result<SyntaxNode?>.Ok(null)
        }
    }
    if node.semantic_phase == SEMANTIC_READY && (binary || group) {
        let left: SyntaxNode = node.children.first!
        var context: SemanticType? = node.semantic_expected
        if binary {
            // The enclosing bool destination must not type numeric operands.
            if semantic_comparison(source, node) {
                context = null
            }
            let right: SyntaxNode = node.children.last!
            if !semantic_shift(source, node) && right.semantic_hint != null {
                context = right.semantic_hint
            }
            if left.semantic_hint != null {
                context = left.semantic_hint
            }
        }
        // A cast's target describes its result, never its operand context.
        if (node.kind is SyntaxKind.Cast || node.kind is SyntaxKind.Member ||
            node.kind is SyntaxKind.VariantTest) {
            context = null
        }
        if node.kind is SyntaxKind.Postfix {
            context = null
        } else if semantic_logical(source, node) || semantic_text(source, node, "!") {
            context = canonical_type(table, ScalarKind.Bool)
        }
        if node.kind is SyntaxKind.Index {
            context = null
        }
        left.semantic_expected = context
        node.semantic_phase = SEMANTIC_VALUE_LEFT_PENDING
        return Result<SyntaxNode?>.Ok(left)
    }
    if binary && node.semantic_phase == SEMANTIC_VALUE_LEFT_PENDING {
        let left: SyntaxNode = node.children.first!
        let right: SyntaxNode = node.children.last!
        var context: SemanticType? = node.semantic_expected
        if semantic_comparison(source, node) {
            context = null
        }
        if semantic_shift(source, node) {
            // Counts have their own type, never the result's width/context.
            context = right.semantic_hint
        } else {
            if left.semantic_hint != null {
                context = left.semantic_hint
            }
            if right.semantic_hint != null {
                context = right.semantic_hint
            }
        }
        if semantic_logical(source, node) {
            let boolean = canonical_type(table, ScalarKind.Bool)
            semantic_require_type(analysis, source, left, boolean, left.fact!.semantic_type)?
            // The left operand always ran. Only the right path is optional.
            assignment_step(scope, AssignmentStep.Begin, true, true)
            open_branches += 1u64
            context = boolean
        }
        if node.kind is SyntaxKind.Index {
            let base = left.fact!.semantic_type
            if base.kind is ScalarKind.NativePointer && !(base.element.parent!.kind is ScalarKind.Opaque) {
                if !semantic_trusted(source, node) {
                    return Result<SyntaxNode?>.Err(semantic_error(analysis, source,
                        semantic_position(source, left), 321u32,
                        "Native pointer access requires a trusted ffi body."))
                }
            } else if !(base.kind is ScalarKind.Array) {
                return Result<SyntaxNode?>.Err(semantic_error(analysis, source,
                    semantic_position(source, left), 321u32,
                    "Indexing requires an array value."))
            }
            context = null
        }
        // A checked left operand may supply more than its preview did.
        if semantic_comparison(source, node) && (left.fact!.semantic_type.kind is ScalarKind.Nullable ||
            left.fact!.semantic_type.kind is ScalarKind.NativePointer) {
            context = left.fact!.semantic_type
        }
        right.semantic_expected = context
        node.semantic_phase = SEMANTIC_VALUE_RIGHT_PENDING
        return Result<SyntaxNode?>.Ok(right)
    }
    if binary {
        let left: SyntaxNode = node.children.first!
        let right: SyntaxNode = node.children.last!
        if node.kind is SyntaxKind.Index {
            if semantic_integer_width(right.fact!.semantic_type.kind) == 0u64 {
                return Result<SyntaxNode?>.Err(semantic_error(analysis, source,
                    semantic_position(source, right), 322u32,
                    "Array index must be an integer."))
            }
            // A native read takes a snapshot; assignment selects the address directly.
            let native = semantic_native_storage(node)
            let category = if native { ValueCategory.Value } else { ValueCategory.Place }
            node.fact = SemanticFact(left.fact!.semantic_type.element.parent!,
                category, IntegerConstant{present: false, negative: false, magnitude: 0u64})
            node.fact!.read_only_storage = !native && left.fact!.read_only_storage
        } else if semantic_logical(source, node) {
            let boolean = canonical_type(table, ScalarKind.Bool)
            semantic_require_type(analysis, source, right, boolean, right.fact!.semantic_type)?
            assignment_step(scope, AssignmentStep.Else, true, true)
            assignment_step(scope, AssignmentStep.Finish, true, true)
            open_branches -= 1u64
            node.fact = SemanticFact(boolean, ValueCategory.Value, IntegerConstant { present: false, negative: false, magnitude: 0u64 })
        } else {
            node.fact = semantic_binary_fact(analysis, source, node, left.fact!, right.fact!)?
        }
    } else if node.kind is SyntaxKind.Member {
        node.fact = semantic_field(analysis, source, scope, node, true)?
    } else if group {
        let child: SyntaxNode = node.children.first!
        if node.kind is SyntaxKind.VariantTest {
            semantic_test_variant(analysis, source, scope, node, child.fact!.semantic_type)?
            node.fact = SemanticFact(canonical_type(table, ScalarKind.Bool),
                ValueCategory.Value, IntegerConstant { present: false, negative: false, magnitude: 0u64 })
        } else if node.kind is SyntaxKind.Postfix && semantic_text(source, node, "?") {
            let success = semantic_success_type(table, child.fact!.semantic_type)
            if success == null {
                return Result<SyntaxNode?>.Err(semantic_error(analysis, source,
                    semantic_position(source, node), 304u32, "Propagation requires Status or Result<T>."))
            }
            let target = semantic_statement_function(node)
            if (target == null || target!.semantic_type == null ||
                    semantic_success_type(table, target!.semantic_type!) == null) {
                return Result<SyntaxNode?>.Err(semantic_error(analysis, source,
                    semantic_position(source, node), 304u32, "Propagation requires a Status or Result<T> function result."))
            }
            let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
            node.fact = SemanticFact(success!, ValueCategory.Value, absent)
        } else if node.kind is SyntaxKind.Postfix {
            let wrapper = child.fact!.semantic_type
            if !(wrapper.kind is ScalarKind.Nullable) {
                return Result<SyntaxNode?>.Err(semantic_error(analysis, source,
                    semantic_position(source, node), 304u32, "Expected a nullable class handle."))
            }
            let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
            node.fact = SemanticFact(wrapper.element.parent!, ValueCategory.Value, absent)
            semantic_observe_view(node.fact!, child.fact!.participant_view.parent)
        } else if semantic_text(source, node, "!") {
            let boolean = canonical_type(table, ScalarKind.Bool)
            semantic_require_type(analysis, source, child, boolean, child.fact!.semantic_type)?
            node.fact = SemanticFact(boolean, ValueCategory.Value, IntegerConstant { present: false, negative: false, magnitude: 0u64 })
        } else if node.kind is SyntaxKind.Cast {
            let target = semantic_read_type(analysis, source, scope, node.children.last!)?
            node.fact = semantic_cast_fact(analysis, source, node, child.fact!, target)?
        } else if (node.kind is SyntaxKind.Unary && semantic_text(source, node, "-") &&
            semantic_float(child.fact!.semantic_type.kind)) {
            // Subtracting from positive zero would lose the sign of -0.0.
            let operand = child.fact!
            let result = SemanticFact(operand.semantic_type, ValueCategory.Value, copy operand.integer)
            result.floating_known = operand.floating_known
            result.floating = -operand.floating
            node.fact = result
        } else if (node.kind is SyntaxKind.Unary) && (semantic_text(source, node, "-") || semantic_text(source, node, "!-")) {
            // Computed negation is subtraction from zero at the operand width.
            // This is not the direct negative-literal representability rule.
            let zero = IntegerConstant { present: true, negative: false, magnitude: 0u64 }
            let left = SemanticFact(child.fact!.semantic_type, ValueCategory.Value, zero)
            node.fact = semantic_binary_fact(analysis, source, node, left, child.fact!)?
        } else {
            if node.kind is SyntaxKind.Unary && semantic_text(source, node, "copy") {
                let integer = copy child.fact!.integer
                node.fact = SemanticFact(child.fact!.semantic_type, ValueCategory.Value, integer)
            } else {
                node.fact = child.fact
            }
        }
    } else {
        node.fact = semantic_leaf(analysis, source, scope, table, node, node.semantic_expected)?
    }
    return Result<SyntaxNode?>.Ok(null)
}

// READY enters evaluation; pending states resume after their child succeeds.
// Child expectations are fixed before entry. Publish parents only after success.
func semantic_evaluate(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, table: CanonicalTypes, root: SyntaxNode,
    var open_branches: u64) -> Result<SemanticFact> {
    preserve scope
    var cursor: SyntaxNode? = root
    while cursor != null {
        let node = cursor!
        cursor = semantic_value_step(analysis, source, scope, table, node, open_branches)?
        if cursor == null && node != root {
            cursor = node.parent.parent!
        }
    }
    return Result<SemanticFact>.Ok(root.fact!)
}

// Tag-test names belong to the subject's enum, not the expression namespace.
// Qualifiers must designate that same nominal owner; locals cannot hide variants.
// An omitted argument list can name the template of the subject. Written
// arguments instead select one concrete identity, even in a nested pattern.
func semantic_enum_owner(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, base: SyntaxNode, expected: SemanticType?) -> Result<unit> {
    var plain: SyntaxNode = base
    if base.kind is SyntaxKind.Generic {
        plain = base.children.first!
    }
    if !(plain.kind is SyntaxKind.Name || plain.kind is SyntaxKind.Member) {
        return Result<unit>.Ok(())
    }
    let named = semantic_type_symbol(analysis, source, scope, plain)
    if named == null {
        // A qualified specialization before a dot cannot be a runtime receiver.
        if base.kind is SyntaxKind.Generic && plain.kind is SyntaxKind.Member {
            return Result<unit>.Err(semantic_error(analysis, source, plain.span.start,
                301u32, "Unavailable enum qualifier."))
        }
        return Result<unit>.Ok(())
    }
    if named!.kind is SymbolKind.Enum {
        if base.kind is SyntaxKind.Generic {
            return Result<unit>.Err(semantic_error(analysis, source, base.span.start,
                303u32, "This enum takes no type arguments."))
        }
        IdentifierBinding(analysis, base, named!)
    } else if named!.kind is SymbolKind.EnumTemplate {
        if base.kind is SyntaxKind.Generic {
            // Explicit specialization always binds the concrete enum on success.
            semantic_enum_application(analysis, source, scope, base, named!, base.children.last!)?
            return Result<unit>.Ok(())
        }
        if expected != null && expected!.kind is ScalarKind.Enum {
            let concrete = expected!.class_symbol.child!
            let instance = concrete.specialization.parent
            if instance != null && instance!.template.parent == named {
                IdentifierBinding(analysis, base, concrete)
            }
        }
        if base.binding.child == null {
            IdentifierBinding(analysis, base, named!)
        }
    }
    return Result<unit>.Ok(())
}

func semantic_check_qualifier(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, name: SyntaxNode, subject: SemanticType) -> Result<unit> {
    if name.kind is SyntaxKind.Member {
        let base: SyntaxNode = name.children.first!
        semantic_enum_owner(analysis, source, scope, base, subject)?
        let binding = base.binding.child
        // A bridge can return an enum without granting access to its name.
        if binding == null {
            var plain: SyntaxNode = base
            if base.kind is SyntaxKind.Generic {
                plain = base.children.first!
            }
            if plain.kind is SyntaxKind.Member {
                return Result<unit>.Err(semantic_error(analysis, source, plain.span.start,
                    301u32, "Unavailable enum qualifier."))
            }
        } else if binding!.symbol.parent == subject.class_symbol.child {
            return Result<unit>.Ok(())
        }
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            304u32, "Variant qualifier does not match the subject's enum."))
    }
    return Result<unit>.Ok(())
}

func semantic_test_variant(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, subject: SemanticType) -> Result<unit> {
    let name: SyntaxNode = node.children.last!
    if !(subject.kind is ScalarKind.Enum) {
        return Result<unit>.Err(semantic_error(analysis, source,
            node.span.start, 304u32, "A variant test requires an enum value."))
    }
    semantic_check_qualifier(analysis, source, scope, name, subject)?
    let owner = subject.class_symbol.child!
    let variant = owner.member_scope.child!.symbols.get(semantic_name(source, name))
    if variant == null || !(variant!.kind is SymbolKind.Variant) {
        return Result<unit>.Err(semantic_error(analysis, source,
            name.span.start, 304u32, "Unknown variant in the subject's enum."))
    }
    IdentifierBinding(analysis, name, variant!)
    return Result<unit>.Ok(())
}

// A record names its type. Bind all fields before checking nested values.
func semantic_record(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<SemanticFact> {
    preserve scope
    let name: SyntaxNode = node.children.first!
    let record = semantic_read_type(analysis, source, scope, name)?
    if !(record.kind is Struct) {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            node.span.start, 306u32, "Unsupported record construction."))
    }
    return semantic_construct_record(analysis, source, scope, node, record)
}

func semantic_construct_record(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, record: SemanticType) -> Result<SemanticFact> {
    preserve scope
    let name: SyntaxNode = node.children.first!
    let owner: SemanticSymbol = record.class_symbol.child!
    let members = owner.member_scope.child!
    // Bind all names before checking any input. Binding prepends a use,
    // so no nested expression can hide a duplicate within this pass.
    var positional = 0u64
    var supplied = 0u64
    var current = name.parent.next
    while current != null {
        let input: SyntaxNode = current!
        let labeled = input.kind is FieldValue || input.kind is NamedArgument
        var field: SemanticSymbol? = null
        if labeled {
            field = members.symbols.get(semantic_name(source, input))
        } else if positional < members.fields.get_length() {
            field = members.fields.get_at(positional)
        } else {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                input.span.start, 303u32, "Too many struct arguments."))
        }
        if field == null || !(field!.kind is SymbolKind.Field) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                input.span.start, 329u32, "Unknown struct field."))
        }
        if !semantic_accessible(source, field!) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                input.span.start, 301u32, "Unavailable field."))
        }
        let previous = field!.uses.first
        if labeled {
            if (field!.field_scope.get_index() < positional ||
                (previous != null && previous!.identifier.parent!.parent.parent == node)) {
                return Result<SemanticFact>.Err(semantic_error(analysis, source,
                    input.span.start, 302u32, "Duplicate struct field."))
            }
            IdentifierBinding(analysis, input, field!)
        } else {
            positional += 1u64
        }
        supplied += 1u64
        current = input.parent.next
    }
    if supplied != members.fields.get_length() {
        // Before descending into expressions, the newest use still
        // identifies any explicit input belonging to this construction.
        var position = positional
        while position < members.fields.get_length() {
            let field = members.fields.get_at(position)
            let use = field.uses.first
            if (field.function_scope.child == null &&
                (use == null || use!.identifier.parent!.parent.parent != node)) {
                return Result<SemanticFact>.Err(semantic_error(analysis, source,
                    node.span.start, 304u32, "Missing required field."))
            }
            position += 1u64
        }
    }
    var index = 0u64
    current = name.parent.next
    while current != null {
        let input: SyntaxNode = current!
        var expression = input
        let field = if index < positional {
            record.class_symbol.child!.member_scope.child!.fields.get_at(index)
        } else {
            expression = input.children.first!
            input.binding.child!.symbol.parent!
        }
        index += 1u64
        let value = semantic_input(analysis, source, scope, expression, field)?
        current = input.parent.next
    }
    let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
    return Result<SemanticFact>.Ok(SemanticFact(record, ValueCategory.Value, absent))
}

func semantic_symbol_literal(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<SemanticFact> {
    // A local named sym cannot redirect a literal. Its only child is the raw spelling.
    let root = analysis.packages.get(`std`)
    if root != null {
        let selected = root!.declarations.child!.symbols.get(`sym`)
        if (selected != null && selected!.kind is SymbolKind.Function &&
            semantic_library_binding(selected!, `sym`)) {
            preserve scope
            let origin = selected!.declaring_source.parent!
            let declaration: SyntaxNode = selected!.declaration.first!
            semantic_signature(analysis, declaration)?
            let function = declaration.declared_symbol.parent!
            if (function.parameters.get_count() == 1u32 && !semantic_foreign(function) &&
                !semantic_generator(origin, declaration)) {
                IdentifierBinding(analysis, node, function)
                return semantic_call_arguments(analysis, source, scope, node.children.first,
                    function, function.semantic_type!, false)
            }
        }
    }
    return Result<SemanticFact>.Err(semantic_error(analysis, source,
        node.span.start, 306u32, "Symbol literals require the standard-library sym function."))
}

func semantic_leaf(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, table: CanonicalTypes, node: SyntaxNode,
    expected: SemanticType?) -> Result<SemanticFact> {
    if !(semantic_acquisition(source, node) is Acquisition.Value) {
        return semantic_foreign_marker(analysis, source, node)
    }
    if (node.kind is SyntaxKind.If || node.kind is SyntaxKind.MatchType ||
        node.kind is SyntaxKind.Match) {
        return semantic_value_choice(analysis, source, scope, node, expected)
    }
    if node.kind is SyntaxKind.Float {
        let selected = canonical_type(table, semantic_float_kind(source, node))
        return semantic_float_literal(analysis, source, node, selected)
    }
    if node.kind is SyntaxKind.Byte {
        // Lexing already decoded escapes and required exactly one byte.
        let token = semantic_literal_token(source, node)
        let value = IntegerConstant { present: true, negative: false, magnitude: token.value[0] as u64 }
        let selected = canonical_type(table, ScalarKind.U8)
        return Result<SemanticFact>.Ok(SemanticFact(selected, ValueCategory.Value, value))
    }
    if node.kind is SyntaxKind.Integer {
        return semantic_integer(analysis, source, node, node, false, expected)
    }
    if (node.kind is SyntaxKind.Unary) && semantic_text(source, node, "-") {
        let child: SyntaxNode = node.children.first!
        if child.kind is SyntaxKind.Integer {
            return semantic_integer(analysis, source, node, child, true, expected)
        }
    }
    if node.kind is SyntaxKind.Record {
        return semantic_record(analysis, source, scope, node)
    }
    let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
    if node.kind is SyntaxKind.Tuple {
        preserve scope
        var contextual = true
        var key = semantic_type_key(ScalarKind.Tuple)
        for part in node.children() {
            var context: SemanticType? = null
            if expected != null && expected!.kind is Tuple {
                let tuple: SemanticType = expected!
                let index = len(key.parts)
                if index < tuple.components.get_length() {
                    let position = tuple.components.get_at(index)
                    context = position.target.parent
                }
            }
            let item = semantic_expression(analysis, source, scope, part, context)?
            let actual = item.semantic_type
            if context != null {
                semantic_require_type(analysis, source, part, context!, actual)?
                key.parts.push(context!)
            } else {
                contextual = false
                key.parts.push(actual)
            }
        }
        // A checked prefix still needs its own type if the tuple ends early.
        let result = if (contextual && expected != null && expected!.kind is Tuple &&
            expected!.table.parent == table && len(key.parts) == expected!.components.get_length()) {
            expected!
        } else {
            canonical_tuple(table, key)!
        }
        return Result<SemanticFact>.Ok(SemanticFact(result, ValueCategory.Value, absent))
    }
    if node.kind is SyntaxKind.Array {
        preserve scope
        var element: SemanticType? = null
        if expected != null {
            if expected!.kind is ScalarKind.Array {
                element = expected!.element.parent
            }
        }
        for child in node.children() {
            let item = semantic_expression(analysis, source, scope, child, element)?
            if child == node.children.first {
                if element == null {
                    element = item.semantic_type
                }
                if !element!.can_be_array_element() {
                    return Result<SemanticFact>.Err(semantic_unsupported(analysis, source, child))
                }
            }
            semantic_require_type(analysis, source, child, element!, item.semantic_type)?
        }
        if element == null {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                semantic_position(source, node), 320u32,
                "An empty array literal requires an array context."))
        }
        return Result<SemanticFact>.Ok(SemanticFact(
            canonical_array(element!), ValueCategory.Value, absent))
    }
    if node.kind is SyntaxKind.InterpolatedString {
        preserve scope
        for field in node.children() {
            if field.kind is SyntaxKind.Interpolation {
                let expression: SyntaxNode = field.children.first!
                semantic_display_value(analysis, source, scope, field, expression, null)?
            }
        }
        let defaults = FormattingOptions { width: 0u32, precision: 0u32,
            has_precision: false, left: false, sign: 0u8, zero: false, presentation: 0u8 }
        semantic_bind_format(analysis, source, scope, node, null, defaults)?
    }
    if node.kind is SyntaxKind.String || node.kind is SyntaxKind.InterpolatedString {
        return Result<SemanticFact>.Ok(SemanticFact(
            canonical_array(canonical_type(table, ScalarKind.U8)), ValueCategory.Value, absent))
    }
    if node.kind is SyntaxKind.Unit {
        return Result<SemanticFact>.Ok(SemanticFact(
            canonical_type(table, ScalarKind.Unit), ValueCategory.Value, absent))
    }
    if node.kind is SyntaxKind.Literal && semantic_text(source, node, "null") {
        if expected == null || !(expected!.kind is ScalarKind.Nullable || expected!.kind is ScalarKind.NativePointer) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                semantic_position(source, node), 304u32, "Null requires a nullable class type."))
        }
        return Result<SemanticFact>.Ok(SemanticFact(expected!, ValueCategory.Value, absent))
    }
    if ((node.kind is SyntaxKind.Literal) &&
        (semantic_text(source, node, "true") || semantic_text(source, node, "false"))) {
        return Result<SemanticFact>.Ok(SemanticFact(
            canonical_type(table, ScalarKind.Bool), ValueCategory.Value, absent))
    }
    if node.kind is SyntaxKind.Name {
        let name = semantic_name(source, node)
        var symbol = scope_lookup_at(source, scope, name, node.span.start.offset)
        if symbol == null {
            let spelling = name.get_name()
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                semantic_position(source, node), 301u32, f"Unknown name '{spelling}'."))
        }
        if symbol!.kind is SymbolKind.Local || symbol!.kind is SymbolKind.Parameter || semantic_package_storage(symbol!) {
            if semantic_package_storage(symbol!) {
                let declaration: SyntaxNode = symbol!.declaration.first!
                semantic_global_type(analysis, symbol!)?
                symbol = declaration.declared_symbol.parent!
            }
            if !analysis.unevaluated && !symbol!.definitely_assigned {
                let spelling = name.get_name()
                return Result<SemanticFact>.Err(semantic_error(analysis, source,
                    semantic_position(source, node), 307u32,
                    f"Local '{spelling}' is not definitely assigned."))
            }
            IdentifierBinding(analysis, node, symbol!)
            semantic_self_use(analysis, source, node)?
            let fact = SemanticFact(symbol!.semantic_type!, ValueCategory.Place, absent)
            semantic_observe_view(fact, symbol!.participant_view.parent)
            fact.read_only_storage = symbol!.read_only_storage
            return Result<SemanticFact>.Ok(fact)
        }
    }
    if node.kind is SyntaxKind.Symbol {
        return semantic_symbol_literal(analysis, source, scope, node)
    }
    if node.kind is SyntaxKind.Call {
        return semantic_call(analysis, source, scope, node, expected)
    }
    return Result<SemanticFact>.Err(semantic_unsupported(analysis, source, node))
}

// A library cannot import its future clients. Only their exported operations
// on actual type arguments become available, never their package names.
func semantic_bound_method(scope: SemanticScope, method: SemanticSymbol) -> bool {
    let lexical = scope.enclosing_function()
    if lexical == null || !method.is_exported() {
        return false
    }
    let target = method.scope.parent!.class_owner.parent!.semantic_type!
    let caller = semantic_authority(lexical!)
    let application = caller.application.parent
    if application != null {
        for argument in application!.arguments() {
            if argument.argument_type.parent == target {
                return true
            }
        }
        return false
    }
    let owner = caller.scope.parent!.class_owner.parent
    if owner != null {
        let instance = owner!.specialization.parent
        if instance != null {
            for argument in instance!.arguments {
                if argument == target {
                    return true
                }
            }
        }
    }
    return false
}

// A contribution shares its application with the other roles, not the
// privileges of the concrete class that happens to store its members.
func semantic_method_access(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, callee: SyntaxNode, method: SemanticSymbol) -> Result<unit> {
    let declaration = method.declaration.first
    if (declaration != null && method.scope.parent!.class_owner.parent != null &&
        !semantic_accessible(source, method) && !semantic_bound_method(scope, method)) {
        return Result<unit>.Err(semantic_error(analysis, source, semantic_position(source, callee),
            301u32, "Unavailable method."))
    }
    if declaration == null || !semantic_private_method(method.declaring_source.parent!, declaration!) {
        return Result<unit>.Ok(())
    }
    let lexical = scope.enclosing_function()
    if lexical != null {
        let caller = semantic_authority(lexical!)
        let application = method.application.parent
        if application != null {
            if caller.application.parent == application {
                return Result<unit>.Ok(())
            }
        } else if caller.application.parent == null {
            let owner = method.scope.parent!.class_owner.parent
            if owner != null && caller.scope.parent!.class_owner.parent == owner {
                return Result<unit>.Ok(())
            }
        }
    }
    return Result<unit>.Err(semantic_error(analysis, source, semantic_position(source, callee),
        301u32, "Private method is not accessible here."))
}

// Resolve a called or bare constructor name before inspecting payload arguments. Lexical names
// win; a direct expected enum forbids fallback to another nominal owner. Qualified
// selection has no runtime receiver. An unresolved name leaves ordinary call checking
// in charge; successful selection attaches the existing identifier relationship.
func semantic_called_variant(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, callee: SyntaxNode, expected: SemanticType?,
    var inferred: bool) -> Result<unit> {
    preserve scope
    var owner: SemanticSymbol? = null
    if callee.kind is SyntaxKind.Member {
        let base: SyntaxNode = callee.children.first!
        semantic_enum_owner(analysis, source, scope, base, expected)?
        let binding = base.binding.child
        if binding == null {
            return Result<unit>.Ok(())
        }
        owner = binding!.symbol.parent
        if owner == null || !(owner!.kind is SymbolKind.Enum || owner!.kind is SymbolKind.EnumTemplate) {
            return Result<unit>.Ok(())
        }
    } else if !(callee.kind is SyntaxKind.Name) {
        return Result<unit>.Ok(())
    }
    let name = semantic_name(source, callee)
    if owner == null {
        // Only a bare name can reach this point without an enum qualifier.
        if scope_lookup_at(source, scope, name, callee.span.start.offset) != null {
            return Result<unit>.Ok(())
        }
        if expected != null && expected!.kind is ScalarKind.Enum {
            owner = expected!.class_symbol.child
        }
    }
    var variant: SemanticSymbol? = null
    if owner != null {
        variant = owner!.member_scope.child!.symbols.get(name)
        if variant == null || !(variant!.kind is SymbolKind.Variant) {
            let spelling = name.get_name()
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, callee), 304u32,
                f"No variant '{spelling}' exists on the selected enum."))
        }
    } else {
        var ambiguous = false
        variant = semantic_unique_variant(source, name, ambiguous)
        if ambiguous {
            let spelling = name.get_name()
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, callee), 304u32,
                f"Ambiguous variant '{spelling}'; qualify its enum."))
        }
        if variant == null {
            return Result<unit>.Ok(())
        }
        owner = variant!.scope.parent!.class_owner.parent!
    }
    if owner!.kind is SymbolKind.EnumTemplate {
        inferred = true
        return semantic_infer_variant(analysis, source, scope, callee, owner!, variant!)
    }
    IdentifierBinding(analysis, callee, variant!)
    return Result<unit>.Ok(())
}

// Payloads are checked once, left to right, against their actual field symbols.
// The enclosing enum supplies the result identity; no callable is synthesized.
func semantic_variant_call(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, variant: SemanticSymbol, inferred: bool) -> Result<SemanticFact> {
    let called = node.kind is SyntaxKind.Call
    let callee: SyntaxNode = if called { node.children.first! } else { node }
    let fields = variant.member_scope.child!
    // A typeof expression can select this variant while its own payload
    // types are being checked. The resolved prefix is not the declared arity.
    let declaration: SyntaxNode = variant.declaration.first!
    let required = declaration.variant_arity()
    if !called && required != 0u64 {
        let spelling = variant.name.get_name()
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 304u32,
            f"Variant '{spelling}' requires payload arguments."))
    }
    let count = if called { node.children.get_count() - 1u64 } else { 0u64 }
    if count != required {
        let spelling = variant.name.get_name()
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 303u32,
            f"Variant '{spelling}' expects {required} argument(s), got {count}."))
    }
    if fields.fields.get_length() != required {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 345u32, "Circular dependency in variant signature."))
    }
    preserve variant
    preserve fields
    preserve scope
    var argument: SyntaxNode? = null
    if called {
        argument = callee.parent.next
    }
    var index = 0u64
    while argument != null {
        let value: SyntaxNode = argument!
        let field = fields.fields.get_at(index)
        let fact = semantic_call_input(analysis, source, scope, value, field, inferred)?
        argument = value.parent.next
        index += 1u64
    }
    let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
    if count == 1u64 {
        semantic_queue_error(source, variant, callee.parent.next!)
    }
    return Result<SemanticFact>.Ok(SemanticFact(variant.semantic_type!, ValueCategory.Value, absent))
}

// An unavailable package must not shadow an ordinary receiver. Finding an
// available source here does not authorize members from other modules.
func semantic_package_visible(source: SourceFile, group: SemanticPackage) -> bool {
    for file in group.members() {
        if semantic_file_available(source, file) {
            return true
        }
    }
    return false
}

// Resolve the written base before checking signatures. A local name may
// denote a value; its symbol alone does not commit us to type selection.
func semantic_call_base(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, base: SyntaxNode, var symbol: SemanticSymbol?) -> Result<unit> {
    if base.kind is SyntaxKind.Name {
        symbol = scope_lookup_at(source, scope, semantic_name(source, base), base.span.start.offset)
    } else if base.kind is SyntaxKind.Member {
        let prefix: SyntaxNode = base.children.first!
        let group = semantic_qualifier(analysis, source, prefix)
        if group != null && semantic_package_visible(source, group!) {
            symbol = semantic_package_member(source, group!, semantic_name(source, base))
            if symbol != null && symbol!.kind is SymbolKind.Struct {
                scope.check_package_qualifier(analysis, source, prefix)?
            }
        }
    }
    return Result<unit>.Ok(())
}

class SemanticSymbol {
    // Bind the written T, but look up methods on its concrete type.
    func static_members(self) -> SemanticScope? {
        if !(self.kind is SymbolKind.Struct || self.kind is SymbolKind.Type) {
            return null
        }
        if self.semantic_type == null {
            return null
        }
        let concrete = self.semantic_type!
        if concrete.kind is ScalarKind.Struct {
            return concrete.class_symbol.child!.member_scope.child
        }
        return concrete.primitive_members.child
    }
}

func semantic_destroy(analysis: SemanticAnalysis, source: SourceFile,
    callee: SyntaxNode, owner: SemanticSymbol) -> Result<SemanticFact> {
    if callee.parent.next != null {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 303u32, "Destruction expects no arguments."))
    }
    if owner.permanent_class {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 304u32,
            "Permanent objects cannot be destroyed."))
    }
    if owner.counted_class {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 331u32,
            "Counted value objects cannot be explicitly destroyed."))
    }
    // A real hook supplies a call dependency; hookless destruction does
    // not manufacture a function merely to satisfy call traversal.
    let hook = owner.finalizer.child
    if hook != null {
        IdentifierBinding(analysis, callee, hook!)
    }
    let table = analysis.compilation.parent!.types.parent!
    let fact = SemanticFact(canonical_type(table, ScalarKind.Unit),
        ValueCategory.Value,
        IntegerConstant { present: false, negative: false, magnitude: 0u64 })
    fact.object_operation = ObjectOperation.Destroy
    return Result<SemanticFact>.Ok(fact)
}

value class SyntaxNode {
    func is_iterable_root(self) -> bool {
        let site = self.parent.parent
        return site != null && site!.kind is SyntaxKind.Iterable
    }
}

class SemanticSymbol {
    // Check the already evaluated receiver after resolving the method signature.
    func check_instance_receiver(self, analysis: SemanticAnalysis, source: SourceFile,
        callee: SyntaxNode, receiver: SyntaxNode, receiver_fact: SemanticFact, record: bool) -> Result<unit> {
        if record {
            if !semantic_has_receiver(self) {
                return Result<unit>.Err(semantic_error(analysis, source,
                    semantic_position(source, callee), 304u32, "Static method requires a type name."))
            }
            let formal = self.parameters.first!
            let required_mode = formal.acquisition
            if required_mode is Acquisition.Ref {
                let plain = semantic_unwrap(receiver)
                semantic_existing_place(analysis, source, plain)?
                semantic_reference_access(analysis, source, plain, receiver_fact, required_mode)?
            } else if !formal.read_only_storage {
                semantic_writable(analysis, source, receiver, receiver_fact)?
            }
        }
        // Fields can be initialized individually, but a method receives the
        // whole instance. Partial constructor self must not escape this way.
        let constructor = semantic_self_constructor(receiver)
        if constructor != null {
            semantic_complete_constructor(analysis, source, constructor!, callee)?
        }
        return Result<unit>.Ok(())
    }
}

func semantic_instance_method(call: SyntaxNode, receiver: SyntaxNode,
    owner: SemanticSymbol, name: Sym, record: bool) -> SemanticSymbol? {
    if !record && name == owner.name {
        return null
    }
    let member = semantic_member(receiver, owner, name)
    if member == null || member!.kind is SymbolKind.Function {
        return member
    }
    // A role names a scope, not a callable value.
    if member!.kind is SymbolKind.Namespace && call.is_iterable_root() {
        let each = member!.member_scope.child!.symbols.get(`each`)
        if (each != null && each!.kind is SymbolKind.Function &&
            semantic_generator(each!.declaring_source.parent!, each!.declaration.first!)) {
            return each
        }
    }
    return null
}

func semantic_call(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, expected: SemanticType?) -> Result<SemanticFact> {
    let callee: SyntaxNode = node.children.first!
    var named = callee
    if callee.kind is SyntaxKind.Generic {
        named = callee.children.first!
    }
    // A role call can select each. Keep the written name for diagnostics.
    var written: Sym? = null
    var qualified: SemanticSymbol? = null
    if named.kind is SyntaxKind.Member {
        let prefix: SyntaxNode = named.children.first!
        let group = semantic_qualifier(analysis, source, prefix)
        if group != null && semantic_package_visible(source, group!) {
            scope.check_package_qualifier(analysis, source, prefix)?
            let member_name = semantic_name(source, named)
            written = member_name
            qualified = semantic_package_member(source, group!, member_name)
            if qualified == null {
                let spelling = member_name.get_name()
                return Result<SemanticFact>.Err(semantic_error(analysis, source,
                    semantic_position(source, named), 301u32, f"Unknown name '{spelling}'."))
            }
        }
    }
    preserve scope
    var function: SemanticSymbol? = null
    var method_selected = false
    if qualified != null {
        function = qualified
    } else {
        var inferred_variant = false
        semantic_called_variant(analysis, source, scope, callee, expected, inferred_variant)?
        let binding = callee.binding.child
        if binding != null && binding!.symbol.parent!.kind is SymbolKind.Variant {
            return semantic_variant_call(analysis, source, scope, node, binding!.symbol.parent!, inferred_variant)
        }
        var selected_method: SemanticSymbol? = null
        if callee.kind is SyntaxKind.Member {
            let base: SyntaxNode = callee.children.first!
            var symbol: SemanticSymbol? = null
            semantic_call_base(analysis, source, scope, base, symbol)?
            let type_members: SemanticScope? = if symbol != null { symbol!.static_members() } else { null }
            if type_members != null {
                written = semantic_name(source, callee)
                let member = type_members!.symbols.get(written!)
                if member == null || !(member!.kind is SymbolKind.Function) {
                    return Result<SemanticFact>.Err(semantic_error(analysis, source,
                        semantic_position(source, callee), 304u32, "Expected a static method."))
                }
                let method = member!
                let named_type = symbol!
                preserve method
                preserve named_type
                if method.builtin is BuiltinKind.None {
                    semantic_signature(analysis, method.declaration.first!)?
                }
                if semantic_has_receiver(method) {
                    return Result<SemanticFact>.Err(semantic_error(analysis, source,
                        semantic_position(source, callee), 304u32, "Expected a static method."))
                }
                IdentifierBinding(analysis, base, named_type)
                selected_method = method
            }
        }
        if callee.kind is SyntaxKind.Member && selected_method == null {
            let receiver: SyntaxNode = callee.children.first!
            let receiver_fact = semantic_expression(analysis, source, scope, receiver, null)?
            semantic_default_equals(analysis.compilation.parent!.types.parent!,
                receiver_fact.semantic_type, semantic_name(source, callee))
            let primitives = receiver_fact.semantic_type.primitive_members.child
            selected_method = if primitives != null {
                written = semantic_name(source, callee)
                primitives!.symbols.get(written!)
            } else {
                null
            }
            if selected_method != null {
                if !semantic_has_receiver(selected_method!) {
                    return Result<SemanticFact>.Err(semantic_error(analysis, source,
                        semantic_position(source, callee), 304u32, "Static method requires a type name."))
                }
            } else {
                if receiver_fact.semantic_type.kind is ScalarKind.Array {
                    return semantic_array_method(analysis, source, scope, node, callee, receiver_fact)
                }
                if receiver_fact.semantic_type.kind is ScalarKind.Nullable {
                    return Result<SemanticFact>.Err(semantic_error(analysis, source,
                        semantic_position(source, callee), 304u32, "Unwrap the nullable receiver before selecting a member."))
                }
                let record = receiver_fact.semantic_type.kind is ScalarKind.Struct
                if !record && !(receiver_fact.semantic_type.kind is ScalarKind.Class) {
                    return Result<SemanticFact>.Err(semantic_error(analysis, source,
                        semantic_position(source, callee), 329u32, "Unknown class method."))
                }
                let owner = receiver_fact.semantic_type.class_symbol.child!
                if written == null {
                    written = semantic_name(source, callee)
                }
                let member_name = written!
                if !record && member_name == `destroy` && !semantic_role_label(semantic_unwrap(receiver)) {
                    return semantic_destroy(analysis, source, callee, owner)
                }
                var member = semantic_instance_method(node, receiver, owner, member_name, record)
                if member == null {
                    let class_name = owner.name.get_name()
                    let method_name = member_name.get_name()
                    return Result<SemanticFact>.Err(semantic_error(analysis, source,
                        semantic_position(source, callee), 329u32,
                        f"No instance method '{method_name}' exists on {class_name}."))
                }
                semantic_method_access(analysis, source, scope, callee, member!)?
                // A query can reach a later method before its receiver is installed.
                let declaration: SyntaxNode = member!.declaration.first!
                semantic_signature(analysis, declaration)?
                member = declaration.declared_symbol.parent!
                member!.check_instance_receiver(analysis, source, callee, receiver, receiver_fact, record)?
                if member_name == `send` {
                    let instance = receiver_fact.semantic_type.class_symbol.child!.specialization.parent
                    let fibers = analysis.packages.get(std.sym("std.fibers"))
                    if instance != null && fibers != null {
                        let channel = fibers!.declarations.child!.symbols.get(`Channel`)
                        if channel != null && instance!.template.parent == channel {
                            member!.parameters.last!.channel_input = true
                        }
                    }
                }
                selected_method = member
            }
        }
        if !(named.kind is SyntaxKind.Name) && selected_method == null {
            return Result<SemanticFact>.Err(semantic_unsupported(analysis, source, callee))
        }
        function = selected_method
        method_selected = selected_method != null
    }
    let name = if written != null { written! } else { semantic_name(source, named) }
    if function == null {
        function = scope_lookup_at(source, scope, name, node.span.start.offset)
    }
    if function == null {
        let spelling = name.get_name()
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 301u32, f"Unknown name '{spelling}'."))
    }
    // Inference checks arguments. Reject an ordinary producer call before that work.
    if function!.kind is SymbolKind.Template || function!.kind is SymbolKind.Function {
        let target = function!
        // Built-ins are callable without a source declaration.
        let origin = target.declaring_source.parent
        let syntax = target.declaration.first
        if !node.is_iterable_root() && origin != null && syntax != null && semantic_generator(origin!, syntax!) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                semantic_position(source, callee), 306u32,
                "Generators may only be consumed directly by a for loop."))
        }
    }
    let inferred = function!.kind is SymbolKind.Template && !(callee.kind is SyntaxKind.Generic)
    let generic_class = function!.kind is SymbolKind.ClassTemplate
    if generic_class && !(callee.kind is SyntaxKind.Generic) {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            callee.span.start, 303u32, "Generic class requires type arguments."))
    }
    if inferred {
        semantic_infer(analysis, source, scope, callee, function!)?
        function = callee.binding.child!.symbol.parent
    } else if callee.kind is SyntaxKind.Generic {
        if !generic_class && !(function!.kind is SymbolKind.Template) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                callee.span.start, 304u32, "Expected a generic function or class."))
        }
        // Wait for constructor lookup before binding a call to a concrete class.
        let arguments: SyntaxNode = named.parent.next!
        let declaration = semantic_explicit_instance(analysis, source, scope, callee, function!, arguments)?
        function = declaration.declared_symbol.parent!
    }
    if function!.finalizer_owner.parent != null {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 332u32,
            "A final hook may only be invoked by generated destruction."))
    }
    // A constructor body returns unit, but its call produces the nominal handle.
    // Bind the occurrence to the function so existing call dependencies still apply.
    // Built-ins already have signatures and no declaring source.
    if (!method_selected && function!.kind is SymbolKind.Function &&
        function!.builtin is BuiltinKind.None) {
        let declaration: SyntaxNode = function!.declaration.first!
        semantic_signature(analysis, declaration)?
        function = declaration.declared_symbol.parent!
    }
    let result_type = function!.semantic_type
    if function!.kind is SymbolKind.Struct {
        if callee.binding.child == null {
            IdentifierBinding(analysis, callee, function!)
        }
        return semantic_construct_record(analysis, source, scope, node, result_type!)
    }
    if function!.kind is SymbolKind.Class {
        function = function!.member_scope.child!.symbols.get(name)
        if function == null || !(function!.kind is SymbolKind.Function) {
            let spelling = name.get_name()
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                semantic_position(source, callee), 329u32,
                f"Class '{spelling}' has no constructor."))
        }
        let declaration: SyntaxNode = function!.declaration.first!
        semantic_signature(analysis, declaration)?
        function = declaration.declared_symbol.parent!
    }
    if !(function!.kind is SymbolKind.Function) {
        return Result<SemanticFact>.Err(semantic_unsupported(analysis, source, callee))
    }
    if semantic_foreign(function!) && !semantic_trusted(source, node) {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 306u32, "A native call requires a trusted ffi function."))
    }
    semantic_method_access(analysis, source, scope, callee, function!)?
    let count = node.children.get_count() - 1u64
    var required = function!.parameters.get_count()
    if semantic_has_receiver(function!) {
        required -= 1u32
    }
    // Builtins consume fixed operands directly. Only a declared signature
    // can supply a missing value; never let an empty builtin reach that path.
    var complete = count == required
    if (count < required && function!.builtin is BuiltinKind.None &&
        function!.declaration.first != null && !semantic_foreign(function!)) {
        var explicit = function!.parameters.first
        if semantic_has_receiver(function!) {
            explicit = explicit!.parameter_function.next
        }
        if node.children.last!.kind is NamedArgument {
            semantic_bind_labels(analysis, source, callee.parent.next!, function!, explicit)?
        }
        complete = semantic_can_omit(function!, node, callee.parent.next, explicit)
    }
    if !complete {
        let spelling = name.get_name()
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 303u32,
            f"Function '{spelling}' expects {required} argument(s), got {count}."))
    }
    if !inferred {
        IdentifierBinding(analysis, callee, function!)
    }
    let output = function!.builtin is BuiltinKind.Print || function!.builtin is BuiltinKind.Println
    if output || function!.builtin is BuiltinKind.ToString {
        let argument: SyntaxNode = callee.parent.next!
        // Only a byte sink can consume bytes directly. to_string needs independent storage.
        var sink_type: SemanticType? = null
        if output {
            sink_type = function!.parameters.first!.semantic_type
        }
        semantic_display_value(analysis, source, scope, node, argument, sink_type)?
    } else if function!.builtin is BuiltinKind.Replace {
        // Read an existing writable slot; unlike assignment this cannot initialize it.
        let destination: SyntaxNode = callee.parent.next!
        let slot = semantic_reference(analysis, source, scope, destination, Acquisition.Ref)?
        let incoming: SyntaxNode = destination.parent.next!
        let replacement = semantic_expression(analysis, source, scope, incoming, slot.semantic_type)?
        semantic_require_type(analysis, source, incoming, slot.semantic_type, replacement.semantic_type)?
        let unknown = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
        return Result<SemanticFact>.Ok(SemanticFact(slot.semantic_type, ValueCategory.Value, unknown))
    } else if function!.builtin is BuiltinKind.Length || function!.builtin is BuiltinKind.Capacity {
        let argument: SyntaxNode = callee.parent.next!
        let fact = semantic_expression(analysis, source, scope, argument, null)?
        if !(fact.semantic_type.kind is ScalarKind.Array) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                semantic_position(source, argument), 323u32,
                "Expected an array argument."))
        }
    } else {
        return semantic_call_arguments(analysis, source, scope, callee.parent.next,
            function!, result_type!, inferred)
    }
    let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
    return Result<SemanticFact>.Ok(SemanticFact(result_type!, ValueCategory.Value, absent))
}

// Walk the contract, not the implementation: only the former has defaults.
// No nested expressions have run since the labels were bound.
func semantic_can_omit(function: SemanticSymbol, call: SyntaxNode,
    first: SyntaxNode?, explicit: SemanticSymbol?) -> bool {
    var part = function.declaration.first!.children.first
    while part != null && !(part!.kind is SyntaxKind.Parameters) {
        let child: SyntaxNode = part!
        part = child.parent.next
    }
    if part == null {
        return false
    }
    var contract = part!.children.first
    if explicit != function.parameters.first {
        let receiver: SyntaxNode = contract!
        contract = receiver.parent.next
    }
    var input: SyntaxNode? = first
    var current = explicit
    while current != null {
        let formal = current!
        let declaration: SyntaxNode = contract!
        if input != null && !(input!.kind is NamedArgument) {
            let supplied: SyntaxNode = input!
            input = supplied.parent.next
        } else if declaration.children.first == declaration.children.last {
            let use = formal.uses.first
            if use == null || use!.identifier.parent!.parent.parent != call {
                return false
            }
        }
        contract = declaration.parent.next
        current = formal.parameter_function.next
    }
    return true
}

// Only the label binds in the callee. Finish this pass before descending
// into values: a nested call can prepend another use of the same parameter.
func semantic_bind_labels(analysis: SemanticAnalysis, source: SourceFile,
    first: SyntaxNode, function: SemanticSymbol, explicit: SemanticSymbol?) -> Result<unit> {
    let call: SyntaxNode = first.parent.parent!
    let members = function.function_scope.child
    var current: SyntaxNode? = first
    while current != null {
        let input: SyntaxNode = current!
        if input.kind is NamedArgument {
            var target: SemanticSymbol? = null
            if members != null {
                target = members!.symbols.get(semantic_name(source, input))
            }
            if (target == null || target!.parameter_function.parent != function ||
                (target == function.parameters.first && target != explicit)) {
                return Result<unit>.Err(semantic_error(analysis, source,
                    input.span.start, 303u32, "Unknown argument name."))
            }
            let previous = target!.uses.first
            if previous != null && previous!.identifier.parent!.parent.parent == call {
                return Result<unit>.Err(semantic_error(analysis, source,
                    input.span.start, 302u32, "Duplicate argument."))
            }
            IdentifierBinding(analysis, input, target!)
        }
        current = input.parent.next
    }
    current = first
    var parameter = explicit
    while current != null && !(current!.kind is NamedArgument) {
        let formal = parameter!
        let use = formal.uses.first
        if use != null {
            let label: SyntaxNode = use!.identifier.parent!
            if label.parent.parent == call && label.kind is NamedArgument {
                return Result<unit>.Err(semantic_error(analysis, source,
                    label.span.start, 302u32, "Argument already supplied positionally."))
            }
        }
        parameter = formal.parameter_function.next
        current = current!.parent.next
    }
    return Result<unit>.Ok(())
}

func semantic_call_arguments(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, first: SyntaxNode?, function: SemanticSymbol,
    result_type: SemanticType, inferred: bool) -> Result<SemanticFact> {
    preserve function
    preserve scope
    var argument: SyntaxNode? = first
    // Only the outer call is deferred. Nested calls finish in the caller.
    var spawning = false
    if first != null {
        let parent = first!.parent.parent!.parent.parent
        spawning = parent != null && parent!.kind is SyntaxKind.Spawn
    }
    // Constructor self names fresh storage. A method receiver comes from
    // the callee. Neither consumes a written argument.
    var parameter: SemanticSymbol? = function.parameters.first
    if semantic_has_receiver(function) {
        parameter = parameter!.parameter_function.next
    }
    if (first != null && first!.parent.parent!.children.last!.kind is NamedArgument &&
        first!.parent.parent!.children.last!.binding.child == null) {
        semantic_bind_labels(analysis, source, first!, function, parameter)?
    }
    while argument != null {
        let input: SyntaxNode = argument!
        let named = input.kind is NamedArgument
        let value: SyntaxNode = if named { input.children.first! } else { input }
        let formal = if named { input.binding.child!.symbol.parent! } else { parameter! }
        preserve formal
        let fact = semantic_call_input(analysis, source, scope, value, formal, inferred)?
        if spawning && !(formal.acquisition is Acquisition.Value) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                value.span.start, 306u32, "A spawned call cannot borrow a caller's slot."))
        }
        if (spawning && semantic_aggregate(formal.semantic_type!.kind) &&
            !semantic_whole_aggregate(source, semantic_unwrap(value))) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                value.span.start, 306u32, "A spawned call needs an owned aggregate. Use copy."))
        }
        // Ordinary aggregate parameters borrow mutably, unlike byte output builtins.
        if (formal.acquisition is Acquisition.Value && !formal.read_only_storage &&
            semantic_aggregate(formal.semantic_type!.kind) && function.builtin is BuiltinKind.None) {
            semantic_writable(analysis, source, value, fact)?
        }
        argument = input.parent.next
        parameter = formal.parameter_function.next
    }
    let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
    let result = SemanticFact(result_type, ValueCategory.Value, absent)
    semantic_observe_view(result, function.participant_view.parent)
    return Result<SemanticFact>.Ok(result)
}

// A reference preserves storage identity. Only a value may widen.
func semantic_input(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, value: SyntaxNode, target: SemanticSymbol) -> Result<SemanticFact> {
    return semantic_call_input(analysis, source, scope, value, target, false)
}

func semantic_call_input(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, value: SyntaxNode, target: SemanticSymbol, checked: bool) -> Result<SemanticFact> {
    // Only the private delivery holder is writable, never the sender's slot.
    if target.channel_input {
        let delivery = target.semantic_type!.class_symbol.child!
        let payload = delivery.specialization.parent!.arguments[0]
        let supplied = semantic_expression(analysis, source, scope, value, payload)?
        semantic_require_type(analysis, source, value, payload, supplied.semantic_type)?
        if semantic_contents(payload, ContentQuery.UnsafeCapture, null, []) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                value.span.start, 306u32, "A channel cannot carry a nonowning handle or native pointer."))
        }
        if semantic_aggregate(payload.kind) && !semantic_whole_aggregate(source, semantic_unwrap(value)) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                value.span.start, 306u32, "A channel needs an owned aggregate. Use copy."))
        }
        return Result<SemanticFact>.Ok(supplied)
    }
    let mode = target.acquisition
    let expected = target.semantic_type!
    var fact: SemanticFact? = null
    if checked {
        fact = semantic_unwrap(value).fact
    } else {
        fact = semantic_acquire_input(analysis, source, scope, value, target, expected)?
    }
    if mode is Acquisition.Value {
        semantic_require_type(analysis, source, value, expected, fact!.semantic_type)?
    } else if fact!.semantic_type != expected {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, value), 325u32,
            "Reference storage type must match exactly."))
    }
    return Result<SemanticFact>.Ok(fact!)
}

// Only a foreign call can consume an explicit marker. It is never a value,
// including during generic inference or checking a builtin argument.
func semantic_foreign_marker(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode) -> Result<SemanticFact> {
    return Result<SemanticFact>.Err(semantic_error(analysis, source,
        node.span.start, 325u32, "Explicit ref arguments require a foreign call."))
}

// Inference has no contextual type yet, but the acquisition contract is known.
func semantic_acquire_input(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, value: SyntaxNode, target: SemanticSymbol, expected: SemanticType?) -> Result<SemanticFact> {
    let mode = semantic_acquisition(source, value)
    let required_mode = target.acquisition
    // Only marked native buffer formals require a marker. The formal, not
    // the spelling at the call site, determines the permission requested.
    if (!(required_mode is Acquisition.Value) && target.parameter_function.parent != null &&
        semantic_foreign(target.parameter_function.parent!)) {
        if (mode is Acquisition.Value || (required_mode is Acquisition.Ref && mode is Acquisition.ConstRef)) {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                value.span.start, 325u32, "Expected explicit ref argument for foreign buffer."))
        }
        let storage = semantic_acquired_node(source, value)
        if required_mode is Acquisition.Ref {
            semantic_existing_place(analysis, source, storage)?
            let selected = semantic_expression(analysis, source, scope, storage, null)?
            // Diagnose immutable foreign buffers at the storage expression
            // before the general reference check can report a different error.
            if selected.read_only_storage {
                return Result<SemanticFact>.Err(semantic_error(analysis, source,
                    storage.span.start, 308u32, "Cannot expose immutable storage to a writable foreign buffer."))
            }
            semantic_reference_access(analysis, source, storage, selected, required_mode)?
            return Result<SemanticFact>.Ok(selected)
        }
        return semantic_reference(analysis, source, scope, storage, required_mode)
    }
    if !(mode is Acquisition.Value) {
        return semantic_foreign_marker(analysis, source, value)
    }
    if required_mode is Acquisition.Ref {
        return semantic_reference(analysis, source, scope, value, required_mode)
    }
    return semantic_expression(analysis, source, scope, value, expected)
}

// Branch discovery shares the iterative expression algorithm. Returned canonical
// types are permanent; clearing node scratch does not invalidate this result.
func semantic_preview_type(source: SourceFile, scope: SemanticScope,
    table: CanonicalTypes, node: SyntaxNode) -> SemanticType? {
    semantic_discover(source, scope, table, node)
    var hint: SemanticType? = node.semantic_hint
    node.clear_scratch()
    // A standalone local initializer or branch tail has no later-use context.
    // First allow typed operands to guide normal discovery; only then default
    // an otherwise untyped integer expression, not an unknown name or type.
    var plain: SyntaxNode = semantic_unwrap(node)
    while plain.kind is SyntaxKind.Unary && semantic_text(source, plain, "copy") {
        plain = semantic_unwrap(plain.children.first!)
    }
    if hint == null {
        if (plain.kind is SyntaxKind.Integer || semantic_binary(source, plain)
            || (plain.kind is SyntaxKind.Unary
                && (semantic_text(source, plain, "-") || semantic_text(source, plain, "!-")))) {
            hint = canonical_type(table, ScalarKind.I32)
        }
    }
    return hint
}

const ARRAY_METHOD_RESERVE: [u8] = "reserve"
const ARRAY_METHOD_RESIZE: [u8] = "resize"
const ARRAY_METHOD_TRUNCATE: [u8] = "truncate"
const ARRAY_METHOD_PUSH: [u8] = "push"

// Resolve a closed operation once. The receiver is checked before the argument;
// the later borrow-effect pass must additionally validate that selection across
// argument effects. Type checking alone is not that lifetime proof.
func semantic_array_method(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode,
    callee: SyntaxNode, receiver_fact: SemanticFact) -> Result<SemanticFact> {
    let table = source.sources.parent!.types.parent!
    var operation = ArrayOperation.None
    if semantic_text(source, callee, ARRAY_METHOD_RESERVE) {
        operation = ArrayOperation.Reserve
    } else if semantic_text(source, callee, ARRAY_METHOD_RESIZE) {
        operation = ArrayOperation.Resize
    } else if semantic_text(source, callee, ARRAY_METHOD_TRUNCATE) {
        operation = ArrayOperation.Truncate
    } else if semantic_text(source, callee, ARRAY_METHOD_PUSH) {
        operation = ArrayOperation.Push
    } else {
        return Result<SemanticFact>.Err(semantic_unsupported(analysis, source, callee))
    }
    let count = node.children.get_count() - 1u64
    if count != 1u64 {
        let name = semantic_name(source, callee).get_name()
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, callee), 303u32,
            f"Array method '{name}' expects 1 argument(s), got {count}."))
    }
    let receiver: SyntaxNode = callee.children.first!
    if !(receiver_fact.semantic_type.kind is ScalarKind.Array) {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, receiver), 323u32, "Expected an array argument."))
    }
    semantic_writable(analysis, source, receiver, receiver_fact)?
    var expected = canonical_type(table, ScalarKind.U64)
    if operation is ArrayOperation.Push {
        expected = receiver_fact.semantic_type.element.parent!
    }
    let argument: SyntaxNode = callee.parent.next!
    let supplied = semantic_expression(analysis, source, scope, argument, expected)?
    semantic_require_type(analysis, source, argument, expected, supplied.semantic_type)?
    let fact = SemanticFact(canonical_type(table, ScalarKind.Unit),
        ValueCategory.Value, IntegerConstant { present: false, negative: false, magnitude: 0u64 })
    fact.array_operation = operation
    return Result<SemanticFact>.Ok(fact)
}

// Propagation forwards the error, not the success type, to the caller.
func semantic_success_type(table: CanonicalTypes, operand: SemanticType) -> SemanticType? {
    if semantic_status(operand) {
        return canonical_type(table, ScalarKind.Unit)
    }
    return semantic_result_value(operand)
}

// The lexer proved the grammar. Stop at the first overflow, even if the
// remaining spelling would exceed the range of the accumulator itself.
func semantic_format_number(source: SourceFile, var cursor: u64, end: u64) -> u64 {
    var number = 0u64
    while cursor < end {
        let digit = source.bytes[cursor]
        if digit < 48u8 || digit > 57u8 {
            return number
        }
        number = number * 10u64 + ((digit - 48u8) as u64)
        cursor += 1u64
        if number > 4294967295u64 {
            return number
        }
    }
    return number
}

// Interpret a field suffix only after its expression has a checked type.
// A to_string call has no suffix and uses the same presentation defaults.
func semantic_format_options(analysis: SemanticAnalysis, source: SourceFile,
    site: SyntaxNode, subject: SemanticType) -> Result<FormattingOptions> {
    let boolean = subject.kind is ScalarKind.Bool
    let leaf = subject.kind is ScalarKind.Unit || subject.kind is ScalarKind.NativePointer
    let text = leaf || semantic_aggregate(subject.kind) || subject.kind is ScalarKind.Class || subject.kind is ScalarKind.Nullable || boolean || subject.kind is ScalarKind.Enum || subject.kind is ScalarKind.Union
    let field = site.kind is SyntaxKind.Interpolation
    if !text && !semantic_numeric_scalar(subject.kind) {
        if field {
            return Result<FormattingOptions>.Err(semantic_error(analysis, source,
                site.span.start, 306u32, "Interpolation requires bytes, bool, an integer, or a floating-point value."))
        }
        return Result<FormattingOptions>.Err(semantic_error(analysis, source,
            site.span.start, 306u32, "Formatting requires bytes, bool, or a numeric value."))
    }
    var options = FormattingOptions { width: 0u32, precision: 0u32,
        has_precision: false, left: text, sign: 0u8, zero: false, presentation: 0u8 }
    if field && site.has_text {
        var cursor = site.text_offset
        let end = cursor + site.text_length
        let first = source.bytes[cursor]
        let aligned = first == 60u8 || first == 62u8
        if aligned {
            options.left = first == 60u8
            cursor += 1u64
        }
        if cursor < end && (source.bytes[cursor] == 43u8 || source.bytes[cursor] == 32u8) {
            options.sign = source.bytes[cursor]
            cursor += 1u64
        }
        if cursor < end && source.bytes[cursor] == 48u8 {
            options.zero = true
            cursor += 1u64
        }
        let width = semantic_format_number(source, cursor, end)
        if width > 4294967295u64 {
            return Result<FormattingOptions>.Err(semantic_error(analysis, source,
                site.span.start, 306u32, "Format width exceeds u32."))
        }
        options.width = width as u32
        if cursor < end && source.bytes[cursor] == 46u8 {
            cursor += 1u64
            let precision = semantic_format_number(source, cursor, end)
            if precision > 4294967295u64 {
                return Result<FormattingOptions>.Err(semantic_error(analysis, source,
                    site.span.start, 306u32, "Format precision exceeds u32."))
            }
            options.precision = precision as u32
            options.has_precision = true
        }
        if cursor < end {
            options.presentation = source.bytes[cursor]
        }
        if options.zero && (aligned || width == 0u64) {
            return Result<FormattingOptions>.Err(semantic_error(analysis, source,
                site.span.start, 306u32, "Zero padding requires a width and no explicit alignment."))
        }
    }
    let p = options.presentation
    let floating = semantic_float(subject.kind)
    var compatible = false
    if text {
        // Only bytes admit an explicit s. Neither text type truncates.
        compatible = (!options.has_precision && !options.zero && options.sign == 0u8 &&
            (p == 0u8 || (p == 115u8 && subject.is_byte_array())))
    } else if floating {
        // Default with precision is general, just like g.
        let general = p == 0u8 || p == 103u8
        if general && options.has_precision && options.precision == 0u32 {
            return Result<FormattingOptions>.Err(semantic_error(analysis, source,
                site.span.start, 306u32, "General float precision must be at least one."))
        }
        compatible = general || p == 102u8 || p == 101u8
    } else {
        // Decimal, hexadecimal (either case), octal or binary.
        compatible = (!options.has_precision && (p == 0u8 || p == 100u8 ||
            p == 120u8 || p == 88u8 || p == 111u8 || p == 98u8))
    }
    if !compatible {
        return Result<FormattingOptions>.Err(semantic_error(analysis, source,
            site.span.start, 306u32, "Format options are incompatible with the interpolated type."))
    }
    return Result<FormattingOptions>.Ok(options)
}

func semantic_format_acquisition(source: SourceFile, operand: SyntaxNode) -> bool {
    return (operand.kind is SyntaxKind.Unary &&
        (semantic_text(source, operand, "const") || semantic_text(source, operand, "ref")))
}

// The destination may avoid conversion, but must not influence inference.
func semantic_display_value(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    site: SyntaxNode, expression: SyntaxNode, sink_type: SemanticType?) -> Status {
    preserve scope
    if semantic_format_acquisition(source, expression) {
        if site.kind is SyntaxKind.Interpolation {
            return semantic_error(analysis, source, expression.span.start, 306u32,
                "Interpolation cannot format a reference acquisition expression.")
        }
        return semantic_error(analysis, source, expression.span.start, 306u32,
            "Formatting requires a value, not a reference acquisition.")
    }
    let fact = semantic_expression(analysis, source, scope, expression, null)?
    if fact.semantic_type == sink_type {
        return Status.ok()
    }
    let options = semantic_format_options(analysis, source, site, fact.semantic_type)?
    return semantic_bind_format(analysis, source, scope, site, fact.semantic_type, options)
}

// A null subject selects the join of already formatted pieces. Resolve
// private helpers only in the installed package, never in caller scope.
func semantic_bind_format(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    site: SyntaxNode, subject: SemanticType?, options: FormattingOptions) -> Status {
    var name = `join_fields`
    if subject != null {
        if subject!.is_byte_array() || subject!.kind is ScalarKind.Unit {
            name = `format_bytes`
        } else if subject!.kind is ScalarKind.NativePointer {
            name = `format_link`
        } else if subject!.kind is ScalarKind.Array {
            name = `format_array`
        } else if subject!.kind is ScalarKind.Struct || subject!.kind is ScalarKind.Tuple || subject!.kind is ScalarKind.Class || subject!.kind is ScalarKind.Nullable || subject!.kind is ScalarKind.Enum || subject!.kind is ScalarKind.Union {
            name = `format_record`
        } else if subject!.kind is ScalarKind.Bool {
            name = `format_bool`
        } else if subject!.kind is ScalarKind.F32 {
            name = `format_f32`
        } else if subject!.kind is ScalarKind.F64 {
            name = `format_f64`
        } else if semantic_signed(subject!.kind) {
            name = `format_signed`
        } else {
            name = `format_unsigned`
        }
    }
    if name == `format_f32` || name == `format_f64` {
        semantic_request_float_library(analysis)
    }
    // Only the installed element template converts nested handles as links.
    // User helpers named format_element still display their receiver normally.
    if subject != null && (subject!.kind is ScalarKind.Class || subject!.kind is ScalarKind.Nullable) {
        let instance = scope.instance.parent
        let group = analysis.packages.get(std.sym("std.format"))
        if instance != null && group != null {
            let element = group!.declarations.child!.symbols.get(`format_element`)
            if element != null && instance!.template.parent == element {
                name = `format_link`
            }
        }
    }
    preserve scope
    semantic_choose_format(analysis, source, scope, site, subject, options, name, false)?
    if name == `format_record` {
        let choice = site.formatting.child!
        var record = subject!
        if record.kind is ScalarKind.Nullable {
            record = record.element.parent!
        }
        var status: Status
        {
            preserve choice
            status = semantic_record_choices(analysis, source, scope, site, record, choice)
        }
        if !status.is_ok() {
            choice.destroy()
            return status
        }
    }
}

func semantic_record_choices(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    site: SyntaxNode, subject: SemanticType, choice: FormattingFact) -> Status {
    preserve scope
    let options = copy choice.options
    if subject.kind is ScalarKind.Enum {
        let declaration = subject.class_symbol.child!.declaration.first!
        for node in declaration.children() {
            if node.kind is SyntaxKind.Variant {
                let fields = node.declared_symbol.parent!.member_scope.child!
                semantic_format_fields(analysis, source, scope, site, fields, false, options)?
            }
        }
    } else if subject.kind is ScalarKind.Tuple || subject.kind is ScalarKind.Union {
        for part in subject.components() {
            semantic_choose_format(analysis, source, scope, site, part.target.parent,
                options, `format_element`, true)?
        }
    } else {
        let fields = subject.class_symbol.child!.member_scope.child!
        let links = subject.kind is ScalarKind.Class
        semantic_format_fields(analysis, source, scope, site, fields, links, options)?
    }
}

// The completed layout fixes field order. Finish each lookup before specializing
// a formatter: only the canonical type must cross that call, not a field visit.
func semantic_format_fields(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    site: SyntaxNode, fields: SemanticScope, links: bool, options: FormattingOptions) -> Status {
    preserve fields
    preserve scope
    let count = fields.fields.get_length()
    var index = 0u64
    while index < count {
        let field_type = fields.fields.get_at(index).semantic_type!
        var helper = `format_element`
        if links && (field_type.kind is ScalarKind.Class || field_type.kind is ScalarKind.Nullable) {
            helper = `format_link`
        }
        semantic_choose_format(analysis, source, scope, site, field_type, options, helper, true)?
        index += 1u64
    }
}

func semantic_choose_format(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    site: SyntaxNode, subject: SemanticType?, options: FormattingOptions, name: Sym,
    piece: bool) -> Status {
    let group = analysis.packages.get(std.sym("std.format"))
    var selected: SemanticSymbol? = null
    if group != null {
        selected = group!.declarations.child!.symbols.get(name)
    }
    if selected == null {
        if site.kind is SyntaxKind.Call {
            return semantic_error(analysis, source, site.span.start, 306u32,
                "Standard library formatting implementation is unavailable.")
        }
        return semantic_error(analysis, source, site.span.start, 306u32,
            "String formatting requires the standard-library formatter.")
    }
    var target = selected!
    let origin = target.declaring_source.parent!
    let module = origin.resident.parent
    let syntax: SyntaxNode = target.declaration.first!
    var valid = false
    if (module != null && module!.library && syntax.kind is SyntaxKind.Function &&
        !semantic_foreign(target) && !semantic_generator(origin, syntax)) {
        if name == `format_array` || name == `format_element` {
            if target.kind is SymbolKind.Template && target.binder_list().children.get_count() == 1u64 {
                var key = TypeKey { tag: 0u64, element: null, nominal: null, parts: [] }
                if name == `format_array` {
                    key.parts.push(subject!.element.parent!)
                } else {
                    key.parts.push(subject!)
                }
                let declaration = semantic_instance_declaration(analysis, source, scope, site, selected!, key)?
                target = declaration.declared_symbol.parent!
                valid = semantic_formatter_signature(analysis, target, subject)
            }
        } else if target.kind is SymbolKind.Function {
            semantic_signature(analysis, syntax)?
            target = syntax.declared_symbol.parent!
            valid = semantic_formatter_signature(analysis, target, subject)
        }
    }
    if !valid {
        let spelling = name.get_name()
        return semantic_error(analysis, source, site.span.start, 306u32,
            f"Standard-library formatting helper '{spelling}' has an incompatible signature.")
    }
    var choice: FormattingFact
    if piece {
        choice = FormattingFact(analysis, null, options)
        site.formatting.child!.pieces.append(choice)
    } else {
        choice = FormattingFact(analysis, site, options)
    }
    let attached = target.add_formatter_use(choice)
    assert(attached)
}

func semantic_formatter_signature(analysis: SemanticAnalysis, target: SemanticSymbol,
    subject: SemanticType?) -> bool {
    let table = analysis.compilation.parent!.types.parent!
    let byte = canonical_type(table, ScalarKind.U8)
    let bytes = canonical_array(byte)
    let boolean = canonical_type(table, ScalarKind.Bool)
    let width = canonical_type(table, ScalarKind.U32)
    let wide = canonical_type(table, ScalarKind.U64)
    let name = target.name
    let floating = name == `format_f32` || name == `format_f64`
    let number = floating || name == `format_signed` || name == `format_unsigned`
    var count = 3u64
    var first = boolean
    if number {
        count = 7u64
        first = wide
        if name == `format_signed` {
            first = canonical_type(table, ScalarKind.I64)
        } else if floating {
            first = subject!
        }
    } else if name == `format_link` {
        count = 4u64
    } else if name == `format_element` {
        count = 1u64
        first = subject!
    } else if name == `format_record` {
        first = canonical_array(bytes)
    } else if name == `join_fields` {
        count = 1u64
        first = canonical_array(bytes)
    } else if name == `format_bytes` {
        first = bytes
    } else if name == `format_array` {
        first = subject!
    }
    if target.semantic_type != bytes || target.parameters.get_count() != count {
        return false
    }
    var index = 0u64
    for parameter in target.parameters() {
        var expected = boolean
        if index == 0 {
            expected = first
        } else if floating && index == 1 {
            expected = byte
        } else if floating && index == 2 {
            expected = width
        } else if index == 1 {
            expected = if number { wide } else { width }
            if name == `format_link` {
                expected = bytes
            }
        } else if name == `format_link` {
            if index == 2 {
                expected = width
            }
        } else if index == 3 {
            expected = byte
        } else if index == 4 {
            expected = width
        }
        let readonly = expected.kind is ScalarKind.Array || name == `format_element`
        if (parameter.semantic_type != expected || parameter.read_only_storage != readonly ||
            !(parameter.acquisition is Acquisition.Value)) {
            return false
        }
        index += 1
    }
    return true
}
