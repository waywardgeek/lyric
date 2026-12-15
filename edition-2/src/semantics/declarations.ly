package compiler
import "common"

// Publish one located diagnostic; propagated statuses carry no second message.
func semantic_error(analysis: SemanticAnalysis, source: SourceFile,
    position: Position, code: u32, message: [u8]) -> Status {
    if analysis.diagnostic.code == 0 {
        analysis.diagnostic = ParseResult {
            code: code,
            position: position,
            message: copy message,
        }
        analysis.diagnostic_source.insert(source)
    }
    return Status.error(StatusCode.InvalidArgument, "")
}

func semantic_unique(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, name: Sym) -> Result<unit> {
    if scope_lookup_at(scope, name, node.span.start.offset) != null {
        let spelling = name.get_name()
        return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
            302u32, f"Name '{spelling}' is already visible."))
    }
    return Result<unit>.Ok(())
}

// Resolve canonical scalar and nested array types; acquisition is separate.
// Check the real operand, but neither path contributes assignment state.
func semantic_query(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, operand: SyntaxNode) -> Result<SemanticFact> {
    let previous = analysis.unevaluated
    analysis.unevaluated = true
    assignment_step(scope, AssignmentStep.Begin, true, true)
    let checked = semantic_expression(analysis, source, scope, operand, null)
    assignment_step(scope, AssignmentStep.Finish, false, false)
    analysis.unevaluated = previous
    return checked
}

func semantic_read_type(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<SemanticType> {
    if node.kind is SyntaxKind.OptionalType {
        let base = semantic_read_type(analysis, source, scope, node.children.get_first()!)?
        if !(base.kind is ScalarKind.Class) {
            return Result<SemanticType>.Err(semantic_error(analysis, source,
                node.span.start, 304u32, "Only a class handle can be nullable."))
        }
        return Result<SemanticType>.Ok(semantic_wrapper(base, ScalarKind.Nullable))
    }
    if node.kind is SyntaxKind.TypeOf {
        if node.fact == null {
            let checked = semantic_query(analysis, source, scope, node.children.get_first()!)?
            let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
            node.fact = SemanticFact(checked.semantic_type, ValueCategory.Value, absent)
        }
        return Result<SemanticType>.Ok(node.fact!.semantic_type)
    }
    // Parameter access is resolved before reading its value type. A reference
    // here would become part of the value, even inside an unused declaration.
    if node.kind is SyntaxKind.TypePrefix && !(semantic_acquisition(source, node) is Acquisition.Value) {
        return Result<SemanticType>.Err(semantic_error(analysis, source,
            semantic_position(source, node), 343u32,
            "Cannot store a reference. Pass storage as a parameter or use a class for shared identity."))
    }
    if node.kind is SyntaxKind.TypeApplication {
        let base: SyntaxNode = node.children.get_first()!
        if !(base.kind is SyntaxKind.TypeName) {
            return Result<SemanticType>.Err(semantic_unsupported(analysis, source, base))
        }
        let template = scope_lookup_at(scope, semantic_name(source, base), base.span.start.offset)
        if template == null {
            return Result<SemanticType>.Err(semantic_error(analysis, source, base.span.start,
                301u32, "Unknown generic type."))
        }
        if !(template!.kind is SymbolKind.EnumTemplate) {
            return Result<SemanticType>.Err(semantic_error(analysis, source, base.span.start,
                303u32, "This type does not accept generic arguments."))
        }
        let arguments: SyntaxNode = base.parent.get_next()!
        return semantic_enum_application(analysis, source, scope, node, template!, arguments)
    }
    if (node.kind is SyntaxKind.TypeName) {
        let name = semantic_name(source, node)
        let symbol = scope_lookup_at(scope, name, node.span.start.offset)
        if symbol != null {
            if symbol!.kind is SymbolKind.EnumTemplate {
                return Result<SemanticType>.Err(semantic_error(analysis, source, node.span.start,
                    303u32, "Generic enum requires type arguments."))
            }
            if (symbol!.kind is SymbolKind.Type || symbol!.kind is SymbolKind.Class ||
                symbol!.kind is SymbolKind.Struct || symbol!.kind is SymbolKind.Enum) {
                if symbol!.bound_role.get_parent() != null && node.binding.get_child() == null {
                    IdentifierBinding(node, symbol!)
                }
                return Result<SemanticType>.Ok(symbol!.semantic_type!)
            }
        }
        let spelling = name.get_name()
        return Result<SemanticType>.Err(semantic_error(analysis, source,
            node.span.start, 301u32, f"Unknown type '{spelling}'."))
    }
    if node.kind is SyntaxKind.TypeGroup || node.kind is SyntaxKind.UnionType {
        let first: SyntaxNode = node.children.get_first()!
        // Only the singleton tuple carries a comma token on the group.
        if first.parent.get_next() == null && !node.has_text {
            return semantic_read_type(analysis, source, scope, first)
        }
        let union_type = node.kind is SyntaxKind.UnionType
        var key = semantic_type_key(if union_type { ScalarKind.Union } else { ScalarKind.Tuple })
        var child = node.children.get_first()
        while child != null {
            let part: SyntaxNode = child!
            let component = semantic_read_type(analysis, source, scope, part)?
            key.parts.push(component)
            child = part.parent.get_next()
        }
        let initial: SemanticType = key.parts[0]
        let table = initial.table.get_parent()!
        let resolved = if union_type { canonical_union(table, key) } else { canonical_tuple(table, key) }
        if resolved != null {
            let domain = resolved!
            if domain.kind is ScalarKind.Union {
                if semantic_union_problem(domain, false) != null {
                    return Result<SemanticType>.Err(semantic_unsupported(analysis, source, node))
                }
                domain.audit_union = true
            }
            return Result<SemanticType>.Ok(domain)
        }
    }
    if (node.kind is SyntaxKind.ArrayType) {
        let element = semantic_read_type(analysis, source, scope,
            node.children.get_first()!)?
        if (semantic_integer_width(element.kind) != 0u64 ||
            element.kind is ScalarKind.Bool || semantic_aggregate(element.kind) ||
            element.kind is ScalarKind.Class || element.kind is ScalarKind.Nullable ||
            element.kind is ScalarKind.Struct) {
            return Result<SemanticType>.Ok(canonical_array(element))
        }
    }
    if node.kind is SyntaxKind.FunctionType {
        return Result<SemanticType>.Err(semantic_unsupported(analysis, source, node))
    }
    return Result<SemanticType>.Err(semantic_error(analysis, source,
        node.span.start, 306u32, "Unsupported semantic type."))
}

func semantic_builtin_type(scope: SemanticScope, table: CanonicalTypes,
    name: Sym, kind: ScalarKind) {
    let semantic_type = canonical_type(table, kind)
    let symbol = SemanticSymbol(scope, null, name, SymbolKind.Type, semantic_type, false)
}

func semantic_builtin_function(analysis: SemanticAnalysis, scope: SemanticScope,
    table: CanonicalTypes, name: Sym, parameter_type: SemanticType?, builtin: BuiltinKind) {
    let result_kind = if builtin is BuiltinKind.Length || builtin is BuiltinKind.Capacity {
        ScalarKind.U64
    } else {
        ScalarKind.Unit
    }
    let function = SemanticSymbol(scope, null, name, SymbolKind.Function,
        canonical_type(table, result_kind), false)
    function.builtin = builtin
    let parameters = SemanticScope(analysis, scope, function)
    let parameter = SemanticSymbol(parameters, null, `value`, SymbolKind.Parameter,
        parameter_type, false)
    parameter.definitely_assigned = true
    parameter.possibly_assigned = true
    function.parameters.append(parameter)
}

// The global namespace exists before any user declaration. Builtins use exactly
// the same scope/signature objects as user functions, not a second call checker.
func semantic_builtins(analysis: SemanticAnalysis) {
    let compilation = analysis.compilation.get_parent()!
    let table = compilation.types.get_parent()!
    let scope = SemanticScope(analysis, null, null)
    analysis.global_scope.insert(scope)
    semantic_builtin_type(scope, table, `unit`, ScalarKind.Unit)
    semantic_builtin_type(scope, table, `bool`, ScalarKind.Bool)
    semantic_builtin_type(scope, table, `i8`, ScalarKind.I8)
    semantic_builtin_type(scope, table, `i16`, ScalarKind.I16)
    semantic_builtin_type(scope, table, `i32`, ScalarKind.I32)
    semantic_builtin_type(scope, table, `i64`, ScalarKind.I64)
    semantic_builtin_type(scope, table, `u8`, ScalarKind.U8)
    semantic_builtin_type(scope, table, `u16`, ScalarKind.U16)
    semantic_builtin_type(scope, table, `u32`, ScalarKind.U32)
    semantic_builtin_type(scope, table, `u64`, ScalarKind.U64)
    semantic_builtin_type(scope, table, `usize`, ScalarKind.U64)
    semantic_builtin_type(scope, table, `f32`, ScalarKind.F32)
    semantic_builtin_type(scope, table, `f64`, ScalarKind.F64)
    let bytes = canonical_array(canonical_type(table, ScalarKind.U8))
    let string_type = SemanticSymbol(scope, null, `string`, SymbolKind.Type, bytes, false)
    semantic_builtin_function(analysis, scope, table, `print`, bytes, BuiltinKind.Print)
    semantic_builtin_function(analysis, scope, table, `println`, bytes, BuiltinKind.Println)
    semantic_builtin_function(analysis, scope, table, `assert`, canonical_type(table, ScalarKind.Bool), BuiltinKind.Assert)
    // A null parameter type marks the intrinsic's any-array contract. Normal
    // function parameters always have a concrete type before body checking.
    semantic_builtin_function(analysis, scope, table, `len`, null, BuiltinKind.Length)
    semantic_builtin_function(analysis, scope, table, `capacity`, null, BuiltinKind.Capacity)
}

// All function names are collected before this pass: even a later function name
// is visible when rejecting a shadowing parameter. Parameters are indexed by name
// in their scope and linked in call order on their function, without duplication.
func semantic_statement_function(statement: SyntaxNode) -> SemanticSymbol? {
    var cursor: SyntaxNode? = statement.parent.get_parent()
    while cursor != null {
        let node: SyntaxNode = cursor!
        if node.kind is SyntaxKind.Function {
            // A separate body implements the original symbol rather than declaring another.
            let declared = node.declared_symbol.get_parent()
            if declared != null {
                return declared
            }
            return node.implemented_symbol.get_parent()
        }
        cursor = node.parent.get_parent()
    }
    return null
}

func semantic_body(function: SemanticSymbol) -> SyntaxNode? {
    var syntax: SyntaxNode? = function.implementation.get_child()
    if syntax == null {
        syntax = function.declaration.get_child()
    }
    if function.kind is SymbolKind.Field {
        let field_type: SyntaxNode = syntax!.children.get_first()!
        let value = field_type.parent.get_next()
        if value != null && !(value!.kind is SyntaxKind.Visibility) {
            return value
        }
        return null
    }
    var part: SyntaxNode? = syntax!.children.get_first()
    while part != null && !(part!.kind is SyntaxKind.Block) {
        part = part!.parent.get_next()
    }
    return part
}

// A const modifier restricts access without turning scalar values into aliases.
func semantic_parameter_type(source: SourceFile, annotation: SyntaxNode) -> SyntaxNode {
    if annotation.kind is SyntaxKind.Modifier {
        return annotation.children.get_first()!
    }
    return semantic_acquired_node(source, annotation)
}

func semantic_read_only_parameter(source: SourceFile, annotation: SyntaxNode, mode: Acquisition) -> bool {
    return (mode is Acquisition.ConstRef ||
        (annotation.kind is SyntaxKind.Modifier && semantic_text(source, annotation, "const")))
}

func semantic_matching_mode(left: Acquisition, right: Acquisition) -> bool {
    return ((left is Acquisition.Value && right is Acquisition.Value) ||
        (left is Acquisition.Ref && right is Acquisition.Ref) ||
        (left is Acquisition.ConstRef && right is Acquisition.ConstRef))
}

// Implementation queries bind their own parameters. Keep declaration symbols
// alive in their analysis-owned scope for the original result query.
func semantic_implementation(analysis: SemanticAnalysis, source: SourceFile,
    syntax: SyntaxNode) -> Result<bool> {
    let global = analysis.global_scope.get_child()!
    let name: SyntaxNode = syntax.children.get_first()!
    let qualifier: SyntaxNode = name.children.get_first()!
    if !(qualifier.kind is SyntaxKind.Name) {
        return Result<bool>.Ok(false)
    }
    let owner = global.symbols.get(semantic_name(source, qualifier))
    if owner == null || !(owner!.kind is SymbolKind.Struct) {
        return Result<bool>.Ok(false)
    }
    let member = owner!.member_scope.get_child()!.symbols.get(semantic_name(source, name))
    if member == null || !(member!.kind is SymbolKind.Function) {
        return Result<bool>.Ok(false)
    }
    let function = member!
    if semantic_body(function) != null {
        return Result<bool>.Ok(false)
    }
    let body_scope = SemanticScope(analysis, global, null)
    var formal: SemanticSymbol? = function.parameters.get_first()
    var unit_result = true
    var next: SyntaxNode? = name.parent.get_next()
    while next != null {
        let part: SyntaxNode = next!
        next = part.parent.get_next()
        if part.kind is SyntaxKind.Parameters {
            var input: SyntaxNode? = part.children.get_first()
            while input != null {
                let node: SyntaxNode = input!
                if formal == null || formal!.name != semantic_name(source, node) {
                    return Result<bool>.Ok(false)
                }
                let parameter = formal!
                if node.children.get_count() == 0 {
                    if parameter.name != `self` || parameter.read_only_storage || !(parameter.acquisition is Acquisition.Value) {
                        return Result<bool>.Ok(false)
                    }
                } else if node.children.get_count() == 1 {
                    let annotation: SyntaxNode = node.children.get_first()!
                    let mode = semantic_acquisition(source, annotation)
                    let actual = semantic_read_type(analysis, source, global,
                        semantic_parameter_type(source, annotation))?
                    let readonly = semantic_read_only_parameter(source, annotation, mode)
                    // Both var and legacy ref pass an address. Only var accepts a bare slot.
                    if (mode is Acquisition.Ref &&
                        semantic_parameter_modifier(parameter) != (annotation.kind is SyntaxKind.Modifier)) {
                        return Result<bool>.Ok(false)
                    }
                    if (actual != parameter.semantic_type || readonly != parameter.read_only_storage ||
                        !semantic_matching_mode(mode, parameter.acquisition)) {
                        return Result<bool>.Ok(false)
                    }
                } else {
                    return Result<bool>.Ok(false)
                }
                let local = SemanticSymbol(body_scope, node, parameter.name,
                    SymbolKind.Parameter, parameter.semantic_type, false)
                local.acquisition = parameter.acquisition
                local.read_only_storage = parameter.read_only_storage
                formal = parameter.parameter_function.get_next()
                input = node.parent.get_next()
            }
        } else if part.kind is SyntaxKind.ResultType {
            let result = semantic_read_type(analysis, source, body_scope, part.children.get_first()!)?
            if result != function.semantic_type {
                return Result<bool>.Ok(false)
            }
            unit_result = false
        } else if part.kind is SyntaxKind.Block {
            if formal != null || (unit_result && !(function.semantic_type!.kind is ScalarKind.Unit)) {
                return Result<bool>.Ok(false)
            }
            // Rotate exactly the declaration prefix, preserving parameter order.
            let count = function.parameters.get_count()
            var index = 0u32
            while index < count {
                let original = function.parameters.get_first()!
                let replacement = body_scope.symbols.get(original.name)!
                function.parameters.remove(original)
                function.parameters.append(replacement)
                index += 1u32
            }
            function.function_scope.insert(body_scope)
            function.implementation.insert(syntax)
            return Result<bool>.Ok(true)
        } else if !(part.kind is SyntaxKind.Visibility) {
            return Result<bool>.Ok(false)
        }
    }
    return Result<bool>.Ok(false)
}

func semantic_signature(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let function = declaration.declared_symbol.get_parent()!
    if function.signature_state is SignatureState.Complete {
        return Result<unit>.Ok(())
    }
    if function.signature_state is SignatureState.Active {
        return Result<unit>.Err(semantic_error(analysis, source, declaration.span.start,
            345u32, "Circular dependency in function signature."))
    }
    function.signature_state = SignatureState.Active
    let checked = semantic_complete_signature(analysis, source, declaration, function)
    function.signature_state = SignatureState.Pending
    checked?
    function.signature_state = SignatureState.Complete
    return Result<unit>.Ok(())
}

const METHOD_PRIVATE: [u8] = "private"

func semantic_private_method(source: SourceFile, declaration: SyntaxNode) -> bool {
    let marker = declaration.children.get_last()
    return (marker != null && marker!.kind is SyntaxKind.Visibility &&
        semantic_text(source, marker!, METHOD_PRIVATE))
}

func semantic_generator_value(value: SemanticType) -> bool {
    if value.kind is Tuple {
        var index = 0u64
        while index < value.components.get_length() {
            let part = value.components.get_at(index).target.get_parent()!
            if !semantic_generator_value(part) {
                return false
            }
            index += 1u64
        }
        return true
    }
    if value.kind is Array {
        let element = value.element.get_parent()!
        return (element.kind is ScalarKind.Bool || semantic_integer_width(element.kind) != 0u64 ||
            (element.kind is ScalarKind.Class && semantic_has_counted(element)))
    }
    return (value.kind is ScalarKind.Bool || semantic_integer_width(value.kind) != 0u64 ||
        value.kind is ScalarKind.Class || value.kind is ScalarKind.Nullable)
}

func semantic_complete_signature(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode, function: SemanticSymbol) -> Result<unit> {
    var class_owner = function.scope.get_parent()!.class_owner.get_parent()
    let contributor = function.contributor.get_parent()
    if contributor != null {
        class_owner = contributor!.concrete.get_parent()
    }
    let producer = semantic_generator(source, declaration)
    if producer && (class_owner != null || semantic_body(function) == null) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, declaration))
    }
    let instance_required = class_owner != null && class_owner!.kind is SymbolKind.Class
    // Qualified members do not enter lexical lookup. Method scopes see globals.
    let global = analysis.global_scope.get_child()!
    var body_owner: SemanticSymbol? = function
    if semantic_body(function) == null {
        body_owner = null
    }
    // Input annotations see type binders, never earlier value parameters.
    var inputs = global
    if contributor != null {
        inputs = function.application.get_parent()!.aliases.get_child()!
    }
    let instance = function.specialization.get_parent()
    if instance != null {
        let concrete = instance!
        inputs = SemanticScope(analysis, global, null)
        concrete.owned_scopes.append(inputs)
        semantic_bind_arguments(concrete, source, inputs)
    }
    let scope = SemanticScope(analysis, inputs, body_owner)
    let name_node: SyntaxNode = declaration.children.get_first()!
    var is_final = false
    var operation = false
    var child: SyntaxNode? = name_node.parent.get_next()
    while child != null {
        let part: SyntaxNode = child!
        if (part.kind is SyntaxKind.Parameters) {
            if instance_required && part.children.get_first() == null {
                return Result<unit>.Err(semantic_error(analysis, source,
                    part.span.start, 306u32, "Unsupported semantic construct: Parameter."))
            }
            var parameter_node: SyntaxNode? = part.children.get_first()
            while parameter_node != null {
                let node: SyntaxNode = parameter_node!
                let name = semantic_name(source, node)
                semantic_unique(analysis, source, scope, node, name)?
                let first_member_parameter = class_owner != null && parameter_node == part.children.get_first()
                if (first_member_parameter && (instance_required ||
                    (name == `self` && node.children.get_count() == 0))) {
                    if name != `self` || node.children.get_count() != 0 {
                        return Result<unit>.Err(semantic_error(analysis, source,
                            node.span.start, 306u32, "Unsupported semantic construct: Parameter."))
                    }
                    let receiver = SemanticSymbol(scope, node, name, SymbolKind.Parameter,
                        class_owner!.semantic_type, false)
                    semantic_declare_view(receiver, contributor)
                    function.parameters.append(receiver)
                } else {
                    if node.children.get_count() != 1 {
                        return Result<unit>.Err(semantic_error(analysis, source,
                            node.span.start, 306u32, "Unsupported semantic construct: Parameter."))
                    }
                    let type_node: SyntaxNode = node.children.get_first()!
                    let mode = semantic_acquisition(source, type_node)
                    let outer = inputs
                    let parameter_type = semantic_read_type(analysis, source, outer,
                        semantic_parameter_type(source, type_node))?
                    if (class_owner != null && name == `self` &&
                        (!first_member_parameter || parameter_type != class_owner!.semantic_type)) {
                        return Result<unit>.Err(semantic_error(analysis, source,
                            node.span.start, 304u32, "Receiver must be first and match the enclosing type."))
                    }
                    if producer && (mode is Acquisition.Ref || !semantic_generator_value(parameter_type)) {
                        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
                    }
                    let parameter = SemanticSymbol(scope, node, name, SymbolKind.Parameter,
                        parameter_type, false)
                    parameter.acquisition = mode
                    let annotation = semantic_parameter_type(source, type_node)
                    semantic_declare_view(parameter, semantic_annotation_view(annotation))
                    parameter.read_only_storage = semantic_read_only_parameter(source, type_node, mode)
                    // An outside caller cannot supply a slot with structural assignment semantics.
                    if (mode is Acquisition.Ref && !parameter.read_only_storage &&
                        parameter.participant_view.get_parent() != null && contributor != null &&
                        !(contributor!.application.get_parent()!.policy is RelationshipPolicy.None) &&
                        !semantic_private_method(source, declaration)) {
                        return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
                            308u32, "A writable participant slot requires a private method."))
                    }
                    function.parameters.append(parameter)
                }
                parameter_node = node.parent.get_next()
            }
        } else if (part.kind is SyntaxKind.ResultType) {
            // A producer describes its element, not a first-class iterator value.
            var annotation: SyntaxNode = part.children.get_first()!
            if producer {
                annotation = annotation.children.get_first()!
            }
            let result_type = semantic_read_type(analysis, source, scope, annotation)?
            if producer && !semantic_generator_value(result_type) {
                return Result<unit>.Err(semantic_unsupported(analysis, source, annotation))
            }
            function.semantic_type = result_type
            semantic_declare_view(function, semantic_annotation_view(annotation))
        } else if (instance_required && part.kind is SyntaxKind.Modifier
            && semantic_text(source, part, "final")) {
            if contributor != null {
                return Result<unit>.Err(semantic_unsupported(analysis, source, part))
            }
            is_final = true
        } else if (contributor != null && part.kind is SyntaxKind.Modifier &&
            (semantic_text(source, part, OP_ADD) || semantic_text(source, part, OP_REMOVE))) {
            operation = true
        } else if part.kind is SyntaxKind.RelationKind && semantic_fragment_owner(function) != null {
            // Policy selected this private body during contribution.
        } else if (!(part.kind is SyntaxKind.Block) && !(part.kind is SyntaxKind.Visibility)) {
            return Result<unit>.Err(semantic_error(analysis, source,
                part.span.start, 306u32, "Unsupported function signature."))
        }
        child = part.parent.get_next()
    }
    if (operation && (semantic_operation_child(function) == null ||
        !(function.semantic_type!.kind is ScalarKind.Unit))) {
        return Result<unit>.Err(semantic_error(analysis, source, declaration.span.start,
            304u32, "Relationship operation requires parent self, a nonnullable child next, and unit result."))
    }
    if is_final {
        let owner = class_owner!
        if function.name == owner.name {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 333u32, "A constructor cannot be a final hook."))
        }
        if function.parameters.get_count() != 1 || !(function.semantic_type!.kind is ScalarKind.Unit) {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 333u32,
                "A final hook must take only self and return unit."))
        }
        if owner.finalizer.get_child() != null {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 333u32, "A class may have only one final hook."))
        }
        // Validate all refusals before attaching the role.
        owner.finalizer.insert(function)
    } else if instance_required && function.name == class_owner!.name {
        // Construction produces the allocated handle, not a body result.
        if !(function.semantic_type!.kind is ScalarKind.Unit) {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 327u32,
                "An infallible constructor body must return unit."))
        }
    }
    return Result<unit>.Ok(())
}

// Install members after every nominal identity exists. Fields resolve types in
// globals, while their names belong only to the class's qualified namespace.
func semantic_members(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let symbol = declaration.declared_symbol.get_parent()!
    let members = symbol.member_scope.get_child()!
    let global = analysis.global_scope.get_child()!
    let table = analysis.compilation.get_parent()!.types.get_parent()!
    var current: SyntaxNode? = declaration.children.get_first()
    while current != null {
        let node: SyntaxNode = current!
        if node.kind is SyntaxKind.Function {
            let name_node = node.children.get_first()!
            let name = semantic_name(source, name_node)
            semantic_unique(analysis, source, members, name_node, name)?
            let method = SemanticSymbol(members, node, name, SymbolKind.Function,
                canonical_type(table, ScalarKind.Unit), false)
            source.body_owners.prepend(method)
        } else if node.kind is SyntaxKind.Field {
            let name = semantic_name(source, node)
            semantic_unique(analysis, source, members, node, name)?
            let record = symbol.kind is SymbolKind.Struct
            let field_type = semantic_read_type(analysis, source, global,
                node.children.get_first()!)?
            let field = SemanticSymbol(members, node, name, SymbolKind.Field, field_type, true)
            // Physical order is independent of the scope used for lookup.
            members.fields.append(field)
            if semantic_body(field) != null {
                if !record {
                    return Result<unit>.Err(semantic_error(analysis, source,
                        node.span.start, 306u32, "Unsupported semantic construct: Field."))
                }
                // The field owns the scope, but lookup starts outside the record.
                let initializer = SemanticScope(analysis, global, field)
                source.body_owners.prepend(field)
            }
        } else if (!(node.kind is SyntaxKind.DiscardResult) &&
            !(node.kind is SyntaxKind.Modifier && symbol.counted_class)) {
            return Result<unit>.Err(semantic_error(analysis, source,
                node.span.start, 306u32, "Unsupported semantic construct: Class."))
        }
        current = node.parent.get_next()
    }
    return Result<unit>.Ok(())
}

// Variants belong only to the enum namespace. Payload fields belong to the
// variant namespace and retain declaration order in the ordinary field relation.
func semantic_declare_variant(analysis: SemanticAnalysis, source: SourceFile,
    owner: SemanticSymbol, members: SemanticScope, inputs: SemanticScope,
    node: SyntaxNode) -> Result<unit> {
    let name = semantic_name(source, node)
    // The template already checked the qualified names. Its concrete
    // scope also sees globals for type resolution, not for redeclaration.
    if owner.specialization.get_parent() == null {
        semantic_unique(analysis, source, members, node, name)?
    }
    let variant = SemanticSymbol(members, node, name, SymbolKind.Variant,
        owner.semantic_type, false)
    let fields = SemanticScope(analysis, null, variant)
    let payload = node.children.get_first()
    if payload == null {
        return Result<unit>.Ok(())
    }
    var field_node = payload!.children.get_first()
    while field_node != null {
        let field: SyntaxNode = field_node!
        let field_name = semantic_name(source, field)
        semantic_unique(analysis, source, fields, field, field_name)?
        var field_type: SemanticType? = null
        if owner.kind is SymbolKind.Enum {
            field_type = semantic_read_type(analysis, source, inputs, field.children.get_first()!)?
        }
        let symbol = SemanticSymbol(fields, field, field_name, SymbolKind.Field,
            field_type, false)
        fields.fields.append(symbol)
        field_node = field.parent.get_next()
    }
    return Result<unit>.Ok(())
}

// Resolve payload types in globals after all nominal shells have been installed.
func semantic_enum_members(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let owner = declaration.declared_symbol.get_parent()!
    let members = owner.member_scope.get_child()!
    let global = analysis.global_scope.get_child()!
    var inputs: SemanticScope = global
    if owner.specialization.get_parent() != null {
        inputs = members
    }
    var has_variant = false
    var current = declaration.children.get_first()
    while current != null {
        let node: SyntaxNode = current!
        current = node.parent.get_next()
        // Validate even unused headers. Type names share the variant namespace,
        // but unlike variants must not shadow a visible type or function.
        if node.kind is SyntaxKind.TypeParameters {
            var parameter = node.children.get_first()
            while parameter != null {
                let binder: SyntaxNode = parameter!
                if binder.children.get_count() != 0 {
                    return Result<unit>.Err(semantic_unsupported(analysis, source, binder))
                }
                let key = semantic_name(source, binder)
                semantic_unique(analysis, source, global, binder, key)?
                semantic_unique(analysis, source, members, binder, key)?
                let binding = SemanticSymbol(members, binder, key, SymbolKind.Type, null, false)
                parameter = binder.parent.get_next()
            }
        } else if node.kind is SyntaxKind.Variant {
            has_variant = true
            semantic_declare_variant(analysis, source, owner, members, inputs, node)?
        } else if !(node.kind is SyntaxKind.DiscardResult) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, node))
        }
    }
    // An internal empty cleanup tag is not a source alternative. A nominal
    // enum must declare at least one value, even when no constructor is used.
    if !has_variant {
        return Result<unit>.Err(semantic_error(analysis, source,
            declaration.span.start, 304u32, "An enum must declare at least one variant."))
    }
    return Result<unit>.Ok(())
}

// A descriptor or handle has fixed size. Only embedded records contribute
// dependencies, and only a return to the active path proves infinite size.
struct LayoutStep {
    target: SemanticType,
    leaving: bool
}

func semantic_layout_children(current: SemanticType, work: [LayoutStep]) {
    if current.kind is Enum {
        // Every alternative occupies inline storage, even if it is never selected.
        let owner = current.class_symbol.get_child()!
        var variant = owner.declaration.get_child()!.children.get_first()
        while variant != null {
            let syntax: SyntaxNode = variant!
            if syntax.kind is SyntaxKind.Variant {
                let fields = syntax.declared_symbol.get_parent()!.member_scope.get_child()!
                var position = fields.fields.get_length()
                while position != 0u64 {
                    position -= 1u64
                    let field = fields.fields.get_at(position)
                    work.push(LayoutStep{target:field.semantic_type!, leaving:false})
                }
            }
            variant = syntax.parent.get_next()
        }
    } else {
        var index = semantic_part_count(current)
        while index != 0u64 {
            index -= 1u64
            let child = semantic_part(current, index)
            work.push(LayoutStep{target:child, leaving:false})
        }
    }
}

func semantic_finite(analysis: SemanticAnalysis, root: SemanticType,
    work: [LayoutStep], order: [SemanticType], collect: bool) -> bool {
    work.push(LayoutStep{target:root, leaving:false})
    while len(work) != 0u64 {
        let top = len(work) - 1u64
        let step = work[top]
        let current: SemanticType = step.target
        let leaving = step.leaving
        work.truncate(top)
        if leaving {
            current.layout_active = false
            if collect {
                order.push(current)
            }
        } else if (current.kind is Struct || current.kind is Tuple ||
            current.kind is Enum || current.kind is Union) {
            // Active nodes are already linked too. Check the path first.
            if current.layout_active {
                return false
            }
            if current.layout_analysis.get_parent() == null {
                analysis.layout_types.prepend(current)
                current.layout_active = true
                work.push(LayoutStep{target:current, leaving:true})
                semantic_layout_children(current, work)
            }
        }
    }
    return true
}

func semantic_layouts(analysis: SemanticAnalysis) -> Result<unit> {
    let result = semantic_check_layouts(analysis)
    semantic_clear_layout(analysis)
    return result
}

func semantic_check_layouts(analysis: SemanticAnalysis) -> Result<unit> {
    var work: [LayoutStep] = []
    var unused: [SemanticType] = []
    var source = analysis.compilation.get_parent()!.source_files.get_first()
    while source != null {
        let file = source!
        source = file.sources.get_next()
        var declaration: SyntaxNode? = file.syntax_root!.children.get_first()
        while declaration != null {
            let node: SyntaxNode = declaration!
            declaration = node.parent.get_next()
            // Only now are all forward-declared record fields available.
            if node.kind is SyntaxKind.Class {
                let members = node.declared_symbol.get_parent()!.member_scope.get_child()!
                var index = 0u64
                while index < members.fields.get_length() {
                    let member = members.fields.get_at(index)
                    index += 1u64
                    let field = member.declaration.get_child()!
                    let leaf = semantic_array_leaf(member.semantic_type!)
                    let record = leaf.kind is Tuple || leaf.kind is Struct
                    if semantic_ordinary_handle(leaf, null) && !semantic_managed_handle(member) {
                        return Result<unit>.Err(semantic_error(analysis, file,
                            field.span.start, 304u32, "Unmanaged ordinary handles cannot be stored in fields."))
                    }
                    let handle = (member.semantic_type == leaf && (leaf.kind is Class || leaf.kind is Nullable))
                    if (!record && !handle && !(leaf.kind is Bool) && semantic_integer_width(leaf.kind) == 0u64) {
                        return Result<unit>.Err(semantic_error(analysis, file,
                            field.span.start, 306u32, "Unsupported semantic construct: Field."))
                    }
                }
            } else if node.kind is SyntaxKind.Struct || node.kind is SyntaxKind.Enum {
                let symbol: SemanticSymbol = node.declared_symbol.get_parent()!
                if !(symbol.kind is SymbolKind.EnumTemplate) {
                    if !semantic_finite(analysis, symbol.semantic_type!, work, unused, false) {
                        let message = if node.kind is SyntaxKind.Enum {
                            "Enum has infinite inline layout."
                        } else {
                            "Struct has infinite inline layout."
                        }
                        return Result<unit>.Err(semantic_error(analysis, file,
                            node.span.start, 341u32, message))
                    }
                    // Admission follows completed fields, not constructor use. A
                    // forward record or inactive variant must not hide a nonowning
                    // ordinary handle in persistent tagged storage.
                    if node.kind is SyntaxKind.Enum && semantic_ordinary_handle(symbol.semantic_type!, null) {
                        return Result<unit>.Err(semantic_error(analysis, file,
                            node.span.start, 306u32,
                            "Ordinary handles cannot be stored in enum payloads."))
                    }
                }
            }
        }
    }
    return Result<unit>.Ok(())
}

// Signatures and bodies can discover instances after the original layout pass.
// Check them together so common inline dependencies are visited only once.
func semantic_instance_layouts(analysis: SemanticAnalysis) -> Result<unit> {
    var work: [LayoutStep] = []
    var unused: [SemanticType] = []
    var pending = analysis.instances.get_first()
    while pending != null {
        let instance = pending!
        pending = instance.discovery.get_next()
        let concrete = instance.declaration.get_child()!
        if concrete.kind is SymbolKind.Enum {
            let source = concrete.declaring_source.get_parent()!
            let root = concrete.declaration.get_child()!
            if !semantic_finite(analysis, concrete.semantic_type!, work, unused, false) {
                semantic_clear_layout(analysis)
                return Result<unit>.Err(semantic_error(analysis, source, root.span.start,
                    341u32, "Enum has infinite inline layout."))
            }
            if semantic_ordinary_handle(concrete.semantic_type!, null) {
                semantic_clear_layout(analysis)
                return Result<unit>.Err(semantic_error(analysis, source, root.span.start,
                    306u32, "Ordinary handles cannot be stored in enum payloads."))
            }
        }
    }
    semantic_clear_layout(analysis)
    return Result<unit>.Ok(())
}

// The published program already has finite layout. Discovery includes array
// elements; only inline dependencies must precede a record's definition.
func semantic_definition_order(program: IrProgram, order: [SemanticType]) {
    let analysis = program.analysis.get_parent()!
    var work: [LayoutStep] = []
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        let finite = semantic_finite(analysis, record, work, order, true)
        assert(finite)
        index += 1u64
    }
    semantic_clear_layout(analysis)
}

func semantic_clear_layout(analysis: SemanticAnalysis) {
    // Permanent types outlive this analysis, including a failed analysis.
    while analysis.layout_types.get_first() != null {
        let current: SemanticType = analysis.layout_types.get_first()!
        current.layout_active = false
        analysis.layout_types.remove(current)
    }
}

// Publish names before resolving fields or bodies. Qualified method names
// require an existing owner and are resolved in the following pass.
func semantic_declare_shell(analysis: SemanticAnalysis, file: SourceFile,
    global: SemanticScope, table: CanonicalTypes, node: SyntaxNode) -> Result<unit> {
    if node.kind is SyntaxKind.DiscardResult || node.kind is SyntaxKind.Impl {
        return Result<unit>.Ok(())
    }
    if node.kind is SyntaxKind.Class || node.kind is SyntaxKind.Struct || node.kind is SyntaxKind.Enum {
        let name = semantic_name(file, node)
        semantic_unique(analysis, file, global, node, name)?
        let header = node.children.get_first()
        if (node.kind is SyntaxKind.Enum && header != null &&
            header!.kind is SyntaxKind.TypeParameters) {
            let template = SemanticSymbol(global, node, name, SymbolKind.EnumTemplate, null, false)
            file.body_owners.prepend(template)
            let namespace = SemanticScope(analysis, null, template)
            return Result<unit>.Ok(())
        }
        let nominal = canonical_nominal(table, node, name)
        let kind = if node.kind is SyntaxKind.Struct {
            SymbolKind.Struct
        } else if node.kind is SyntaxKind.Enum {
            SymbolKind.Enum
        } else {
            SymbolKind.Class
        }
        let symbol = SemanticSymbol(global, node, name, kind, nominal, false)
        // Earlier fields may need the ownership policy of this class.
        let first = node.children.get_first()
        if kind is SymbolKind.Class && first != null && first!.kind is SyntaxKind.Modifier {
            symbol.counted_class = semantic_text(file, first!, "value")
        }
        nominal.class_symbol.insert(symbol)
        if kind is SymbolKind.Class {
            file.body_owners.prepend(symbol)
        }
        // The isolated qualified namespace is also owned by analysis;
        // destruction of either prerequisite detaches the other owner.
        let members = SemanticScope(analysis, null, symbol)
        return Result<unit>.Ok(())
    }
    if node.kind is SyntaxKind.Interface {
        let name = semantic_name(file, node)
        semantic_unique(analysis, file, global, node, name)?
        let template = SemanticSymbol(global, node, name, SymbolKind.Interface, null, false)
        file.body_owners.prepend(template)
        return Result<unit>.Ok(())
    }
    if !(node.kind is SyntaxKind.Function) {
        return Result<unit>.Err(semantic_error(analysis, file,
            semantic_position(file, node), 306u32,
            "Unsupported top-level semantic construct."))
    }
    let name_node: SyntaxNode = node.children.get_first()!
    if name_node.kind is SyntaxKind.Member {
        return Result<unit>.Ok(())
    }
    if !(name_node.kind is SyntaxKind.Name) {
        return Result<unit>.Err(semantic_error(analysis, file,
            name_node.span.start, 306u32, "Unsupported function name."))
    }
    let name = semantic_name(file, name_node)
    semantic_unique(analysis, file, global, name_node, name)?
    var function_kind = SymbolKind.Function
    let next = name_node.parent.get_next()
    if next != null && next!.kind is SyntaxKind.TypeParameters {
        function_kind = SymbolKind.Template
    }
    let function = SemanticSymbol(global, node, name, function_kind,
        canonical_type(table, ScalarKind.Unit), false)
    file.body_owners.prepend(function)
    return Result<unit>.Ok(())
}

// Count sites, not visits. A loop can reach a single yield many times.
// Stay inside this body even when its declaration has a following sibling.
func semantic_single_yield(function: SemanticSymbol) -> bool {
    let body = semantic_body(function)
    if body == null {
        return false
    }
    var found = false
    var cursor: SyntaxNode? = body
    while cursor != null {
        var part: SyntaxNode = cursor!
        if part.kind is SyntaxKind.Yield {
            if found {
                return false
            }
            found = true
        }
        cursor = part.children.get_first()
        while cursor == null && part != body! {
            cursor = part.parent.get_next()
            part = part.parent.get_parent()!
        }
    }
    return found
}

func semantic_declarations(analysis: SemanticAnalysis) -> Result<unit> {
    semantic_builtins(analysis)
    let compilation = analysis.compilation.get_parent()!
    let global = analysis.global_scope.get_child()!
    let table = compilation.types.get_parent()!
    var source: SourceFile? = compilation.source_files.get_first()
    while source != null {
        let file = source!
        var declaration: SyntaxNode? = file.syntax_root!.children.get_first()
        while declaration != null {
            let node: SyntaxNode = declaration!
            semantic_declare_shell(analysis, file, global, table, node)?
            declaration = node.parent.get_next()
        }
        source = file.sources.get_next()
    }
    source = compilation.source_files.get_first()
    while source != null {
        let file = source!
        var declaration: SyntaxNode? = file.syntax_root!.children.get_first()
        while declaration != null {
            let node: SyntaxNode = declaration!
            if node.kind is SyntaxKind.Class || node.kind is SyntaxKind.Struct {
                semantic_members(analysis, file, node)?
            } else if node.kind is SyntaxKind.Enum {
                semantic_enum_members(analysis, file, node)?
            } else if node.kind is SyntaxKind.Interface {
                semantic_interface(analysis, file, node)?
            }
            declaration = node.parent.get_next()
        }
        source = file.sources.get_next()
    }
    // Bind only after all ordinary member scopes and role inventories exist.
    source = compilation.source_files.get_first()
    while source != null {
        let file = source!
        var binding = file.syntax_root!.children.get_first()
        while binding != null {
            let node: SyntaxNode = binding!
            if node.kind is SyntaxKind.Impl {
                semantic_bind_interface(analysis, file, node)?
            }
            binding = node.parent.get_next()
        }
        source = file.sources.get_next()
    }
    semantic_layouts(analysis)?
    source = compilation.source_files.get_first()
    while source != null {
        let file = source!
        var declaration: SyntaxNode? = file.syntax_root!.children.get_first()
        while declaration != null {
            let node: SyntaxNode = declaration!
            if node.kind is SyntaxKind.Class || node.kind is SyntaxKind.Struct {
                var member: SyntaxNode? = node.children.get_first()
                while member != null {
                    let part: SyntaxNode = member!
                    if part.kind is SyntaxKind.Function {
                        semantic_signature(analysis, file, part)?
                    }
                    member = part.parent.get_next()
                }
            } else if node.kind is SyntaxKind.Function && node.declared_symbol.get_parent() != null {
                // Even unused templates must have exactly one syntactic yield.
                if semantic_generator(file, node) && !semantic_single_yield(node.declared_symbol.get_parent()!) {
                    return Result<unit>.Err(semantic_error(analysis, file, node.span.start,
                        306u32, "A generator requires exactly one syntactic yield."))
                }
                if node.declared_symbol.get_parent()!.kind is SymbolKind.Template {
                    semantic_template(analysis, file, node)?
                } else {
                    semantic_signature(analysis, file, node)?
                }
            }
            declaration = node.parent.get_next()
        }
        source = file.sources.get_next()
    }
    var active = analysis.applications.get_first()
    while active != null {
        let application = active!
        var entry = application.contributions.get_first()
        while entry != null {
            let method = entry!
            if method.kind is SymbolKind.Function {
                semantic_signature(analysis, method.declaring_source.get_parent()!, method.declaration.get_child()!)?
            }
            entry = method.application.get_next()
        }
        active = application.analysis.get_next()
    }
    // A qualified definition can precede its declaration in source order.
    source = compilation.source_files.get_first()
    while source != null {
        let file = source!
        var item: SyntaxNode? = file.syntax_root!.children.get_first()
        while item != null {
            let node: SyntaxNode = item!
            if node.kind is SyntaxKind.Function && node.declared_symbol.get_parent() == null {
                let matched = semantic_implementation(analysis, file, node)?
                if !matched {
                    return Result<unit>.Err(semantic_error(analysis, file,
                        node.span.start, 342u32, "Expected one matching struct method implementation."))
                }
            }
            item = node.parent.get_next()
        }
        source = file.sources.get_next()
    }
    return Result<unit>.Ok(())
}
