package compiler
import common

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
    // Member declarations compete with siblings, not the package's class name.
    let previous = if scope.class_owner.parent != null {
        scope.symbols.get(name)
    } else {
        scope_lookup_at(null, scope, name, node.span.start.offset)
    }
    if (previous != null ||
        semantic_standard(analysis, source, name) != null) {
        let spelling = name.get_name()
        return Result<unit>.Err(semantic_error(analysis, source, semantic_position(source, node),
            302u32, f"Name '{spelling}' is already visible."))
    }
    return Result<unit>.Ok(())
}

// Resolve canonical scalar and nested array types; acquisition is separate.
// Check the real operand, but neither path contributes assignment state.
func semantic_query(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, operand: SyntaxNode) -> Result<SemanticFact> {
    preserve scope
    let previous = analysis.unevaluated
    analysis.unevaluated = true
    assignment_step(scope, AssignmentStep.Begin, true, true)
    let checked = semantic_expression(analysis, source, scope, operand, null)
    assignment_step(scope, AssignmentStep.Finish, false, false)
    analysis.unevaluated = previous
    return checked
}

create_only class SemanticType {
    func can_be_array_element(self) -> bool {
        return (semantic_numeric_scalar(self.kind) ||
            self.kind is ScalarKind.Bool || semantic_aggregate(self.kind) ||
            self.kind is ScalarKind.Class || self.kind is ScalarKind.Nullable ||
            self.kind is ScalarKind.Struct || self.kind is ScalarKind.Enum || self.kind is ScalarKind.NativePointer)
    }
}

// Only a direct pointee may name an incomplete native type. Nested value
// positions still go through ordinary type admission.
func semantic_read_pointee(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<SemanticType> {
    if node.kind is SyntaxKind.TypeName || node.kind is SyntaxKind.TypeMember {
        let symbol = semantic_type_symbol(analysis, source, scope, node)
        if symbol != null && symbol!.kind is SymbolKind.Type {
            return Result<SemanticType>.Ok(symbol!.semantic_type!)
        }
    }
    return semantic_read_type(analysis, source, scope, node)
}

func semantic_read_type(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<SemanticType> {
    // Recursive type construction may destroy other temporary scopes. This
    // particular lookup scope must survive; safe builds enforce that promise.
    preserve scope
    if node.kind is SyntaxKind.OptionalType {
        let base = semantic_read_type(analysis, source, scope, node.children.first!)?
        if !(base.kind is ScalarKind.Class) {
            return Result<SemanticType>.Err(semantic_error(analysis, source,
                node.span.start, 304u32, "Only a class handle can be nullable."))
        }
        return Result<SemanticType>.Ok(semantic_wrapper(base, ScalarKind.Nullable))
    }
    if node.kind is SyntaxKind.TypeOf {
        if node.fact == null {
            let checked = semantic_query(analysis, source, scope, node.children.first!)?
            let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
            node.fact = SemanticFact(checked.semantic_type, ValueCategory.Value, absent)
        }
        return Result<SemanticType>.Ok(node.fact!.semantic_type)
    }
    // Parameter access is resolved before reading its value type. A reference
    // here would become part of the value, even inside an unused declaration.
    if node.kind is SyntaxKind.TypePrefix && !(semantic_acquisition(source, node) is Acquisition.Value) {
        return Result<SemanticType>.Err(semantic_stored_reference(analysis, source, semantic_position(source, node)))
    }
    if node.kind is SyntaxKind.TypeApplication {
        let base: SyntaxNode = node.children.first!
        if base.kind is SyntaxKind.TypeName && semantic_text(source, base, "ptr") {
            let parameters: SyntaxNode = base.parent.next!
            let argument: SyntaxNode = parameters.children.first!
            if argument.parent.next != null {
                return Result<SemanticType>.Err(semantic_error(analysis, source, node.span.start,
                    306u32, "Expected one native pointer pointee."))
            }
            let element = semantic_read_pointee(analysis, source, scope, argument)?
            let pointer = canonical_pointer(analysis, element)
            if pointer == null {
                return Result<SemanticType>.Err(semantic_error(analysis, source, argument.span.start,
                    306u32, "Expected a fixed-width numeric, plain-data record, or opaque pointee."))
            }
            return Result<SemanticType>.Ok(pointer!)
        }
        let template = semantic_type_symbol(analysis, source, scope, base)
        if template == null {
            return Result<SemanticType>.Err(semantic_error(analysis, source, base.span.start,
                301u32, "Unknown generic type."))
        }
        if !semantic_nominal_template(template!.kind) {
            return Result<SemanticType>.Err(semantic_error(analysis, source, base.span.start,
                303u32, "This type does not accept generic arguments."))
        }
        let arguments: SyntaxNode = base.parent.next!
        return semantic_enum_application(analysis, source, scope, node, template!, arguments)
    }
    if node.kind is SyntaxKind.TypeName || node.kind is SyntaxKind.TypeMember {
        let name = semantic_name(source, node)
        let symbol = semantic_type_symbol(analysis, source, scope, node)
        if symbol != null {
            if semantic_nominal_template(symbol!.kind) {
                return Result<SemanticType>.Err(semantic_error(analysis, source, node.span.start,
                    303u32, "Generic type requires type arguments."))
            }
            if (symbol!.kind is SymbolKind.Type || symbol!.kind is SymbolKind.Class ||
                symbol!.kind is SymbolKind.Struct || symbol!.kind is SymbolKind.Enum) {
                if symbol!.semantic_type!.kind is ScalarKind.Opaque {
                    return Result<SemanticType>.Err(semantic_error(analysis, source, node.span.start,
                        306u32, "Opaque types can only be used as pointer pointees."))
                }
                if symbol!.bound_role.parent != null && node.binding.child == null {
                    IdentifierBinding(analysis, node, symbol!)
                }
                return Result<SemanticType>.Ok(symbol!.semantic_type!)
            }
        }
        let spelling = name.get_name()
        return Result<SemanticType>.Err(semantic_error(analysis, source,
            node.span.start, 301u32, f"Unknown type '{spelling}'."))
    }
    if node.kind is SyntaxKind.TypeGroup || node.kind is SyntaxKind.UnionType {
        let first: SyntaxNode = node.children.first!
        // Only the singleton tuple carries a comma token on the group.
        if first.parent.next == null && !node.has_text {
            return semantic_read_type(analysis, source, scope, first)
        }
        let union_type = node.kind is SyntaxKind.UnionType
        var key = semantic_type_key(if union_type { ScalarKind.Union } else { ScalarKind.Tuple })
        var component_cursor: SyntaxNode? = first
        while component_cursor != null {
            let part: SyntaxNode = component_cursor!
            let component = semantic_read_type(analysis, source, scope, part)?
            key.parts.push(component)
            component_cursor = part.parent.next
        }
        let initial: SemanticType = key.parts[0]
        let table = initial.table.parent!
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
            node.children.first!)?
        if element.can_be_array_element() {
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
    if !(kind is ScalarKind.Unit) {
        semantic_primitive_members(table, semantic_type)
    }
}

// Only the two identities are static. All other signatures begin with
// implicit self; the binary methods take one more value of that same type.
func semantic_primitive_method(scope: SemanticScope, name: Sym, operation: BuiltinKind,
    result: SemanticType) {
    let method = SemanticSymbol(scope, null, name, SymbolKind.Function, result, false)
    method.builtin = operation
    // Even a receiverless identity has a complete (empty) parameter scope.
    let parameters = SemanticScope(null, scope, method, null)
    if !(operation is BuiltinKind.Zero || operation is BuiltinKind.One) {
        let owner = scope.type_owner.parent!
        semantic_builtin_parameter(method, parameters, `self`, owner)
        if !(operation is BuiltinKind.GetHash) {
            semantic_builtin_parameter(method, parameters, `other`, owner)
        }
    }
}

// Supply only a missing method. A declared member, even an inaccessible
// one, must still go through ordinary lookup and signature checks.
func semantic_default_equals(table: CanonicalTypes, owner: SemanticType, name: Sym) {
    if name != `equals` || !semantic_structural(owner.kind) || owner.primitive_members.child != null {
        return
    }
    let nominal = owner.class_symbol.child
    if nominal != null && nominal!.member_scope.child != null {
        if nominal!.member_scope.child!.symbols.get(name) != null {
            return
        }
    }
    let scope = SemanticScope(null, null, null, owner)
    semantic_primitive_method(scope, name, BuiltinKind.Equals, canonical_type(table, ScalarKind.Bool))
}

func semantic_primitive_members(table: CanonicalTypes, owner: SemanticType) {
    // Aliases and concurrent analyses share one signature per canonical type.
    if owner.primitive_members.child != null {
        return
    }
    let scope = SemanticScope(null, null, null, owner)
    let truth = canonical_type(table, ScalarKind.Bool)
    semantic_primitive_method(scope, `equals`, BuiltinKind.Equals, truth)
    if !(owner.kind is ScalarKind.F32 || owner.kind is ScalarKind.F64) {
        semantic_primitive_method(scope, `less`, BuiltinKind.Less, truth)
        semantic_primitive_method(scope, `get_hash`, BuiltinKind.GetHash, canonical_type(table, ScalarKind.U64))
    }
    if !(owner.kind is ScalarKind.Bool || owner.kind is ScalarKind.Array) {
        semantic_primitive_method(scope, `zero`, BuiltinKind.Zero, owner)
        semantic_primitive_method(scope, `one`, BuiltinKind.One, owner)
        semantic_primitive_method(scope, `add`, BuiltinKind.Add, owner)
        semantic_primitive_method(scope, `mul`, BuiltinKind.Mul, owner)
    }
}

func semantic_builtin_function(analysis: SemanticAnalysis, scope: SemanticScope,
    table: CanonicalTypes, name: Sym, parameter_type: SemanticType?, builtin: BuiltinKind) {
    let result_kind = if builtin is BuiltinKind.F32Bits {
        ScalarKind.U32
    } else if builtin is BuiltinKind.Length || builtin is BuiltinKind.Capacity || builtin is BuiltinKind.F64Bits {
        ScalarKind.U64
    } else {
        ScalarKind.Unit
    }
    let function = SemanticSymbol(scope, null, name, SymbolKind.Function,
        canonical_type(table, result_kind), false)
    function.builtin = builtin
    if builtin is BuiltinKind.ToString {
        function.semantic_type = canonical_array(canonical_type(table, ScalarKind.U8))
    }
    let parameters = SemanticScope(analysis, scope, function, null)
    if builtin is BuiltinKind.MulWideU64 {
        let word = parameter_type!
        let key = TypeKey { tag: semantic_type_tag(ScalarKind.Tuple),
            element: null, nominal: null, parts: [word, word] }
        function.semantic_type = canonical_tuple(table, key)!
        semantic_builtin_parameter(function, parameters, `left`, word)
        semantic_builtin_parameter(function, parameters, `right`, word)
    } else if builtin is BuiltinKind.Replace {
        semantic_builtin_parameter(function, parameters, `destination`, null)
        semantic_builtin_parameter(function, parameters, `value`, null)
    } else if !(builtin is BuiltinKind.Cooperate) {
        semantic_builtin_parameter(function, parameters, `value`, parameter_type)
    }
}

func semantic_builtin_parameter(function: SemanticSymbol, parameters: SemanticScope,
    name: Sym, parameter_type: SemanticType?) {
    let parameter = SemanticSymbol(parameters, null, name, SymbolKind.Parameter,
        parameter_type, false)
    parameter.definitely_assigned = true
    parameter.possibly_assigned = true
    function.parameters.append(parameter)
}

// The global namespace exists before any user declaration. Builtins use exactly
// the same scope/signature objects as user functions, not a second call checker.
func semantic_builtins(analysis: SemanticAnalysis) {
    let compilation = analysis.compilation.parent!
    let table = compilation.types.parent!
    let scope = SemanticScope(analysis, null, null, null)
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
    semantic_primitive_members(table, bytes)
    semantic_builtin_function(analysis, scope, table, `print`, bytes, BuiltinKind.Print)
    semantic_builtin_function(analysis, scope, table, `println`, bytes, BuiltinKind.Println)
    semantic_builtin_function(analysis, scope, table, `cooperate`, null, BuiltinKind.Cooperate)
    semantic_builtin_function(analysis, scope, table, `replace`, null, BuiltinKind.Replace)
    semantic_builtin_function(analysis, scope, table, `assert`, canonical_type(table, ScalarKind.Bool), BuiltinKind.Assert)
    semantic_builtin_function(analysis, scope, table, `f32_bits`, canonical_type(table, ScalarKind.F32), BuiltinKind.F32Bits)
    semantic_builtin_function(analysis, scope, table, `f64_bits`, canonical_type(table, ScalarKind.F64), BuiltinKind.F64Bits)
    semantic_builtin_function(analysis, scope, table, `mul_wide_u64`,
        canonical_type(table, ScalarKind.U64), BuiltinKind.MulWideU64)
    // Null marks an intrinsic with a specially checked argument.
    semantic_builtin_function(analysis, scope, table, `to_string`, null, BuiltinKind.ToString)
    // Normal function parameters always have a concrete type before body checking.
    semantic_builtin_function(analysis, scope, table, `len`, null, BuiltinKind.Length)
    semantic_builtin_function(analysis, scope, table, `capacity`, null, BuiltinKind.Capacity)
}

// All function names are collected before this pass: even a later function name
// is visible when rejecting a shadowing parameter. Parameters are indexed by name
// in their scope and linked in call order on their function, without duplication.
// C11 keywords beginning with underscores are already covered by the prefix rule.
func semantic_reserved_c_name(name: Sym) -> bool {
    return (name == `main` || name == `auto` || name == `break` || name == `case` ||
        name == `char` || name == `const` || name == `continue` || name == `default` ||
        name == `do` || name == `double` || name == `else` || name == `enum` ||
        name == `extern` || name == `float` || name == `for` || name == `goto` ||
        name == `if` || name == `inline` || name == `int` || name == `long` ||
        name == `register` || name == `restrict` || name == `return` || name == `short` ||
        name == `signed` || name == `sizeof` || name == `static` || name == `struct` ||
        name == `switch` || name == `typedef` || name == `union` || name == `unsigned` ||
        name == `void` || name == `volatile` || name == `while`)
}

func semantic_external_header(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode, name_node: SyntaxNode) -> Result<unit> {
    let marker: SyntaxNode = name_node.parent.next!
    let abi: SyntaxNode = marker.children.first!
    if name_node.kind is SyntaxKind.Member {
        return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
            306u32, "Foreign functions must be top-level."))
    }
    if !semantic_text(source, abi, "\"C\"") {
        return Result<unit>.Err(semantic_error(analysis, source, abi.span.start,
            306u32, "Only the C foreign ABI is supported."))
    }
    var part = marker.parent.next
    while part != null {
        let item: SyntaxNode = part!
        if item.kind is SyntaxKind.TypeParameters {
            return Result<unit>.Err(semantic_error(analysis, source, item.span.start,
                306u32, "Foreign functions cannot be generic."))
        }
        if item.kind is SyntaxKind.Block {
            return Result<unit>.Err(semantic_error(analysis, source, item.span.start,
                306u32, "Foreign functions cannot have a Lyric implementation."))
        }
        part = item.parent.next
    }
    let name = semantic_name(source, name_node)
    let bytes = name.get_name()
    for byte in bytes {
        if byte >= 128u8 {
            return Result<unit>.Err(semantic_error(analysis, source, name_node.span.start,
                306u32, "Expected a portable ASCII C identifier."))
        }
    }
    // Reserve the C implementation prefix _ and the Lyric runtime prefix ly_.
    if (bytes[0] == 95u8 || semantic_reserved_c_name(name) ||
        (len(bytes) >= 3u64 && bytes[0] == 108u8 && bytes[1] == 121u8 && bytes[2] == 95u8)) {
        return Result<unit>.Err(semantic_error(analysis, source, name_node.span.start,
            306u32, "Foreign name is reserved."))
    }
    return Result<unit>.Ok(())
}

// Only extern has an ABI child. A bodyless Lyric contract has none.
value class SyntaxNode {
    func is_external(self) -> bool {
        let name: SyntaxNode = self.children.first!
        let marker = name.parent.next
        return (marker != null && marker!.kind is SyntaxKind.Modifier &&
            marker!.children.first != null)
    }
}

func semantic_foreign(function: SemanticSymbol) -> bool {
    let node = function.declaration.first
    return (node != null && node!.kind is SyntaxKind.Function && node!.is_external())
}

// Follow the syntax being checked, not the possibly separate contract.
func semantic_trusted(source: SourceFile, site: SyntaxNode) -> bool {
    var child = site
    while child.parent.parent != null {
        let owner: SyntaxNode = child.parent.parent!
        if owner.kind is SyntaxKind.Function {
            let name: SyntaxNode = owner.children.first!
            let marker = name.parent.next
            return (child.kind is SyntaxKind.Block && marker != null &&
                marker!.kind is SyntaxKind.Modifier && semantic_text(source, marker!, "ffi"))
        }
        child = owner
    }
    return false
}

value class SyntaxNode {
    // A separate function body implements the original symbol rather than declaring another.
    func function_symbol(self) -> SemanticSymbol? {
        let declared = self.declared_symbol.parent
        if declared != null {
            return declared
        }
        return self.implemented_symbol.parent
    }
}

func semantic_statement_function(statement: SyntaxNode) -> SemanticSymbol? {
    var cursor: SyntaxNode? = statement.parent.parent
    while cursor != null {
        let node: SyntaxNode = cursor!
        if node.kind is SyntaxKind.Function {
            return node.function_symbol()
        }
        cursor = node.parent.parent
    }
    return null
}

// An expanded producer executes inside another IR function but still
// names bytes in its own body. Field defaults have no enclosing function.
func semantic_site_source(fallback: SourceFile, node: SyntaxNode) -> SourceFile {
    let owner = semantic_statement_function(node)
    if owner != null {
        return semantic_body_source(owner!)
    }
    return fallback
}

func semantic_body_source(function: SemanticSymbol) -> SourceFile {
    if function.implementation.child != null {
        return function.implementation_source.parent!
    }
    return function.declaring_source.parent!
}

func semantic_body(function: SemanticSymbol) -> SyntaxNode? {
    var syntax: SyntaxNode? = function.implementation.child
    if syntax == null {
        syntax = function.declaration.first
    }
    if function.kind is SymbolKind.Field {
        let field_type: SyntaxNode = syntax!.children.first!
        let value = field_type.parent.next
        if value != null && !(value!.kind is SyntaxKind.Visibility) {
            return value
        }
        return null
    }
    var part: SyntaxNode? = syntax!.children.first
    while part != null && !(part!.kind is SyntaxKind.Block) {
        part = part!.parent.next
    }
    return part
}

// A const modifier restricts access without turning scalar values into aliases.
func semantic_parameter_type(source: SourceFile, annotation: SyntaxNode) -> SyntaxNode {
    if annotation.kind is SyntaxKind.Modifier {
        return annotation.children.first!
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
    let global = semantic_package_scope(source)
    let name: SyntaxNode = syntax.children.first!
    var namespace: SemanticScope = global
    if name.kind is SyntaxKind.Member {
        let qualifier: SyntaxNode = name.children.first!
        if !(qualifier.kind is SyntaxKind.Name) {
            return Result<bool>.Ok(false)
        }
        let owner = global.symbols.get(semantic_name(source, qualifier))
        if owner == null || !(owner!.kind is SymbolKind.Struct || owner!.kind is SymbolKind.Class) {
            return Result<bool>.Ok(false)
        }
        namespace = owner!.member_scope.child!
    }
    let member = namespace.symbols.get(semantic_name(source, name))
    if member == null || !(member!.kind is SymbolKind.Function) {
        return Result<bool>.Ok(false)
    }
    let function = member!
    if !semantic_available(source, function) {
        return Result<bool>.Err(semantic_error(analysis, source, name.span.start,
            301u32, "The implementation must import its declaration."))
    }
    if semantic_body(function) != null {
        return Result<bool>.Ok(false)
    }
    return semantic_bind_body(analysis, source, global, function, syntax)
}

// Both parameter scopes inherit the same type bindings, not each other.
func semantic_bind_body(analysis: SemanticAnalysis, source: SourceFile,
    global: SemanticScope, function: SemanticSymbol, syntax: SyntaxNode) -> Result<bool> {
    let name: SyntaxNode = syntax.children.first!
    let producer = semantic_generator(source, syntax)
    if producer != semantic_generator(function.declaring_source.parent!, function.declaration.first!) {
        return Result<bool>.Ok(false)
    }
    let body_scope = SemanticScope(analysis, global, null, null)
    preserve function
    preserve body_scope
    var parameters_match = false
    var unit_result = true
    var next: SyntaxNode? = name.parent.next
    while next != null {
        let part: SyntaxNode = next!
        next = part.parent.next
        if part.kind is SyntaxKind.Parameters {
            var formal: SemanticSymbol? = function.parameters.first
            for node in part.children() {
                if formal == null || formal!.name != semantic_name(source, node) {
                    return Result<bool>.Ok(false)
                }
                let parameter = formal!
                preserve parameter
                let bare = node.children.first == null
                // Equal types do not make an implicit receiver an annotated one.
                if parameter.name == `self` {
                    let contract: SyntaxNode = parameter.declaration.first!
                    if (contract.children.first == null) != bare {
                        return Result<bool>.Err(semantic_error(analysis, source, node.span.start,
                            342u32, "Implementation parameter type, reference mode, or receiver status does not match its declaration."))
                    }
                }
                if bare {
                    if parameter.name != `self` || parameter.read_only_storage || !(parameter.acquisition is Acquisition.Value) {
                        return Result<bool>.Ok(false)
                    }
                } else if node.children.first == node.children.last {
                    let annotation: SyntaxNode = node.children.first!
                    let mode = semantic_acquisition(source, annotation)
                    let actual = semantic_read_type(analysis, source, body_scope.lexical_parent.parent!,
                        semantic_parameter_type(source, annotation))?
                    let readonly = semantic_read_only_parameter(source, annotation, mode)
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
                formal = parameter.parameter_function.next
            }
            parameters_match = formal == null
        } else if part.kind is SyntaxKind.ResultType {
            var annotation: SyntaxNode = part.children.first!
            if producer {
                annotation = annotation.children.first!
            }
            let result = semantic_read_type(analysis, source, body_scope, annotation)?
            if result != function.semantic_type {
                return Result<bool>.Ok(false)
            }
            unit_result = false
        } else if part.kind is SyntaxKind.Block {
            if !parameters_match || (unit_result && !(function.semantic_type!.kind is ScalarKind.Unit)) {
                return Result<bool>.Ok(false)
            }
            // Replacements follow the original tail. Stop before processing them too.
            let last_original = function.parameters.last
            var more = last_original != null
            while more {
                let original = function.parameters.first!
                more = original != last_original
                let replacement = body_scope.symbols.get(original.name)!
                function.parameters.remove(original)
                function.parameters.append(replacement)
            }
            function.function_scope.insert(body_scope)
            function.implementation.insert(syntax)
            source.implementations.prepend(function)
            return Result<bool>.Ok(true)
        } else if (!(part.kind is SyntaxKind.Visibility) &&
            !(part.kind is SyntaxKind.Modifier && semantic_text(source, part, "ffi"))) {
            return Result<bool>.Ok(false)
        }
    }
    return Result<bool>.Ok(false)
}

// Visibility may follow the initializer on an exported constant.
func semantic_initializer(node: SyntaxNode) -> SyntaxNode {
    let name: SyntaxNode = node.children.first!
    let annotation: SyntaxNode = name.parent.next!
    return annotation.parent.next!
}

func semantic_static_dependencies(analysis: SemanticAnalysis, constants: [SyntaxNode]) -> Result<unit> {
    for declaration in constants {
        let symbol = declaration.declared_symbol.parent!
        if symbol.initializer_state is Pending {
            semantic_static_path(analysis, declaration, null)?
        }
    }
    return Result<unit>.Ok(())
}

// A default uses constant data, not necessarily permanent storage. Its
// constant names have their own dependency pass; do not start it here.
func semantic_parameter_default(analysis: SemanticAnalysis, source: SourceFile,
    value: SyntaxNode, expected: SemanticType) -> Result<unit> {
    if expected.kind is Nullable && value.kind is SyntaxKind.Literal && semantic_text(source, value, "null") {
        return Result<unit>.Ok(())
    }
    if semantic_contents(expected, ContentQuery.NonStatic, null, []) {
        return Result<unit>.Err(semantic_error(analysis, source, value.span.start,
            306u32, "Parameter default requires constant data."))
    }
    return semantic_static_path(analysis, value, source)
}

func semantic_data_source(node: SyntaxNode, source: SourceFile?) -> SourceFile {
    if source != null {
        return source!
    }
    return semantic_static_source(node)
}

func semantic_static_source(node: SyntaxNode) -> SourceFile {
    var owner = node
    while !(owner.kind is SyntaxKind.Constant) {
        owner = owner.parent.parent!
    }
    return owner.declared_symbol.parent!.declaring_source.parent!
}

value class SyntaxNode {
    func is_static_literal(self, source: SourceFile?) -> bool {
        if self.kind is SyntaxKind.Unary {
            let operand = self.children.first!
            return (operand.kind is SyntaxKind.Integer || operand.kind is SyntaxKind.Float) && semantic_text(semantic_data_source(self, source), self, "-")
        }
        return (self.kind is SyntaxKind.Integer || self.kind is SyntaxKind.Byte
            || self.kind is SyntaxKind.Float || self.kind is SyntaxKind.String || self.kind is SyntaxKind.Literal)
    }
}

// A declaration below its expression on the stack marks the end of its
// dependency path. A completed declaration may occur in many other values.
func semantic_static_path(analysis: SemanticAnalysis, root: SyntaxNode, source: SourceFile?) -> Result<unit> {
    var pending: [SyntaxNode] = [root]
    while len(pending) != 0u64 {
        let node = pending[len(pending) - 1u64]
        pending.truncate(len(pending) - 1u64)
        if node.kind is SyntaxKind.Constant {
            let symbol = node.declared_symbol.parent!
            if symbol.initializer_state is Pending {
                symbol.initializer_state = SignatureState.Active
                pending.push(node)
                pending.push(semantic_initializer(node))
            } else {
                symbol.initializer_state = SignatureState.Complete
            }
        } else if node.kind is SyntaxKind.Name || node.kind is SyntaxKind.Member {
            let use = node.binding.child
            if use == null || !(use!.symbol.parent!.kind is SymbolKind.Constant) {
                return Result<unit>.Err(semantic_error(analysis, semantic_data_source(node, source),
                    node.span.start, 306u32, "Static data requires a constant name."))
            }
            let target = use!.symbol.parent!
            if target.initializer_state is Active {
                return Result<unit>.Err(semantic_error(analysis, semantic_data_source(node, source),
                    node.span.start, 306u32, "Circular constant initializer."))
            }
            if source == null && target.initializer_state is Pending {
                pending.push(target.declaration.first!)
            }
        } else if (node.kind is SyntaxKind.Record ||
            (source != null && node.kind is SyntaxKind.Call && node.children.first!.binding.child != null &&
            node.children.first!.binding.child!.symbol.parent!.kind is SymbolKind.Struct)) {
            let members = node.fact!.semantic_type.class_symbol.child!.member_scope.child!
            if node.children.get_count() != members.fields.get_length() + 1u64 {
                return Result<unit>.Err(semantic_error(analysis, semantic_data_source(node, source),
                    node.span.start, 306u32, "Static record initializers require every field explicitly."))
            }
            let name: SyntaxNode = node.children.first!
            var current = name.parent.next
            while current != null {
                let input: SyntaxNode = current!
                if input.kind is SyntaxKind.FieldValue || input.kind is SyntaxKind.NamedArgument {
                    pending.push(input.children.first!)
                } else {
                    pending.push(input)
                }
                current = input.parent.next
            }
        } else if node.kind is SyntaxKind.Array || node.kind is SyntaxKind.Tuple || node.kind is SyntaxKind.Group {
            for child in node.children() {
                pending.push(child)
            }
        } else if !node.is_static_literal(source) {
            return Result<unit>.Err(semantic_error(analysis, semantic_data_source(node, source),
                node.span.start, 306u32, "Expected static data, not a runtime expression."))
        }
    }
    return Result<unit>.Ok(())
}

// typeof can reach a later declaration before its normal binding pass.
// Resolve in the defining file. Defaultability must wait for all fields.
func semantic_global_type(analysis: SemanticAnalysis, symbol: SemanticSymbol) -> Result<unit> {
    if symbol.signature_state is SignatureState.Complete {
        return Result<unit>.Ok(())
    }
    let file = symbol.declaring_source.parent!
    let node: SyntaxNode = symbol.declaration.first!
    let name: SyntaxNode = node.children.first!
    let annotation: SyntaxNode = name.parent.next!
    var storage: SyntaxNode = annotation
    if symbol.kind is SymbolKind.Global {
        storage = annotation.children.first!
    }
    if symbol.signature_state is SignatureState.Active {
        return Result<unit>.Err(semantic_error(analysis, file, storage.span.start,
            345u32, "Circular dependency in global type."))
    }
    preserve symbol
    symbol.signature_state = SignatureState.Active
    let resolved = semantic_read_type(analysis, file, symbol.scope.parent!, storage)
    symbol.signature_state = SignatureState.Pending
    symbol.semantic_type = resolved?
    symbol.signature_state = SignatureState.Complete
    return Result<unit>.Ok(())
}

func semantic_signature(analysis: SemanticAnalysis, declaration: SyntaxNode) -> Result<unit> {
    let function = declaration.declared_symbol.parent!
    if function.signature_state is SignatureState.Complete {
        return Result<unit>.Ok(())
    }
    let source = function.declaring_source.parent!
    if function.signature_state is SignatureState.Active {
        return Result<unit>.Err(semantic_error(analysis, source, declaration.span.start,
            345u32, "Circular dependency in function signature."))
    }
    preserve function
    function.signature_state = SignatureState.Active
    let checked = semantic_complete_signature(analysis, source, declaration, function)
    function.signature_state = SignatureState.Pending
    checked?
    function.signature_state = SignatureState.Complete
    return Result<unit>.Ok(())
}

const METHOD_PRIVATE: [u8] = "private"

func semantic_private_method(source: SourceFile, declaration: SyntaxNode) -> bool {
    let marker = declaration.children.last
    return (marker != null && marker!.kind is SyntaxKind.Visibility &&
        semantic_text(source, marker!, METHOD_PRIVATE))
}

create_only class SemanticType {
    func can_be_generator_value(self) -> bool {
        if self.kind is Tuple {
            var index = 0u64
            while index < self.components.get_length() {
                let part = self.components.get_at(index).target.parent!
                if !part.can_be_generator_value() {
                    return false
                }
                index += 1u64
            }
            return true
        }
        if self.kind is Array {
            let element = self.element.parent!
            return (element.kind is ScalarKind.Bool || semantic_numeric_scalar(element.kind) ||
                (element.kind is ScalarKind.Class && semantic_has_counted(element)))
        }
        return (self.kind is ScalarKind.Bool || semantic_numeric_scalar(self.kind) ||
            self.kind is ScalarKind.Class || self.kind is ScalarKind.Nullable)
    }
}

func semantic_complete_signature(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode, function: SemanticSymbol) -> Result<unit> {
    var class_owner = function.scope.parent!.class_owner.parent
    let contributor = function.contributor.parent
    if contributor != null {
        class_owner = contributor!.concrete.parent
    }
    let external = declaration.is_external()
    if external && class_owner != null {
        return Result<unit>.Err(semantic_error(analysis, source, declaration.span.start,
            306u32, "Foreign functions must be top-level."))
    }
    let producer = semantic_generator(source, declaration)
    // A top-level implementation can arrive after this signature.
    if producer && class_owner != null && function.contributor.parent == null {
        return Result<unit>.Err(semantic_unsupported(analysis, source, declaration))
    }
    let instance_required = class_owner != null && class_owner!.kind is SymbolKind.Class
    // Qualified members do not enter lexical lookup. Method scopes see globals.
    let global = semantic_package_scope(source)
    var body_owner: SemanticSymbol? = function
    if semantic_body(function) == null {
        body_owner = null
    }
    // Input annotations see type binders, never earlier value parameters.
    var inputs = global
    if class_owner != null && class_owner!.specialization.parent != null {
        inputs = class_owner!.member_scope.child!
    }
    if contributor != null {
        inputs = function.application.parent!.aliases.child!
    }
    let instance = function.specialization.parent
    if instance != null {
        let concrete = instance!
        inputs = SemanticScope(analysis, global, null, null)
        concrete.owned_scopes.append(inputs)
        semantic_bind_arguments(concrete, source, inputs)
    }
    // Annotations can recurse. Keep the canonical type, not a saved class symbol.
    let member = class_owner != null
    let is_constructor = instance_required && function.name == class_owner!.name
    var receiver_type: SemanticType? = null
    if member {
        receiver_type = class_owner!.semantic_type
    }
    let scope = SemanticScope(analysis, inputs, body_owner, null)
    preserve function
    preserve scope
    let name_node: SyntaxNode = declaration.children.first!
    var is_final = false
    var operation = false
    var child: SyntaxNode? = name_node.parent.next
    while child != null {
        let part: SyntaxNode = child!
        if (part.kind is SyntaxKind.Parameters) {
            if instance_required && part.children.first == null {
                return Result<unit>.Err(semantic_error(analysis, source,
                    part.span.start, 306u32, "Unsupported semantic construct: Parameter."))
            }
            var parameter_node: SyntaxNode? = part.children.first
            while parameter_node != null {
                let node: SyntaxNode = parameter_node!
                let name = semantic_name(source, node)
                semantic_unique(analysis, source, scope, node, name)?
                let first_member_parameter = member && parameter_node == part.children.first
                let bare_self = name == `self` && node.children.first == null
                if first_member_parameter && (instance_required || bare_self) {
                    if !bare_self {
                        return Result<unit>.Err(semantic_error(analysis, source,
                            node.span.start, 306u32, "Unsupported semantic construct: Parameter."))
                    }
                    let receiver = SemanticSymbol(scope, node, name, SymbolKind.Parameter,
                        receiver_type!, false)
                    semantic_declare_view(receiver, function.contributor.parent)
                    function.parameters.append(receiver)
                } else {
                    if node.children.first == null {
                        return Result<unit>.Err(semantic_error(analysis, source,
                            node.span.start, 306u32, "Unsupported semantic construct: Parameter."))
                    }
                    let type_node: SyntaxNode = node.children.first!
                    let mode = semantic_acquisition(source, type_node)
                    let outer = scope.lexical_parent.parent!
                    let parameter_type = semantic_read_type(analysis, source, outer,
                        semantic_parameter_type(source, type_node))?
                    if (member && name == `self` &&
                        (!first_member_parameter || parameter_type != receiver_type!)) {
                        return Result<unit>.Err(semantic_error(analysis, source,
                            node.span.start, 304u32, "Receiver must be first and match the enclosing type."))
                    }
                    if (external && !parameter_type.is_byte_array() &&
                        (!(mode is Acquisition.Value) ||
                        !parameter_type.is_native_value())) {
                        return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
                            306u32, "Expected a fixed-width integer foreign parameter."))
                    }
                    // Aggregate inputs borrow storage throughout expansion.
                    // They need not be admissible as copied yields.
                    if (producer && !semantic_aggregate(parameter_type.kind) &&
                        (mode is Acquisition.Ref || !parameter_type.can_be_generator_value())) {
                        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
                    }
                    let parameter = SemanticSymbol(scope, node, name, SymbolKind.Parameter,
                        parameter_type, false)
                    parameter.acquisition = mode
                    let annotation = semantic_parameter_type(source, type_node)
                    semantic_declare_view(parameter, annotation.annotation_view())
                    parameter.read_only_storage = semantic_read_only_parameter(source, type_node, mode)
                    if external && parameter_type.kind is ScalarKind.Array {
                        parameter.read_only_storage = !(mode is Acquisition.Ref)
                    } else if external && parameter_type.kind is ScalarKind.Struct {
                        // C receives a snapshot and cannot write the caller's record.
                        parameter.read_only_storage = true
                    }
                    // An outside caller cannot supply a slot with structural assignment semantics.
                    if (mode is Acquisition.Ref && !parameter.read_only_storage &&
                        parameter.participant_view.parent != null && function.contributor.parent != null &&
                        !(function.contributor.parent!.application.parent!.policy is RelationshipPolicy.None) &&
                        !semantic_private_method(source, declaration)) {
                        return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
                            308u32, "A writable participant slot requires a private method."))
                    }
                    if node.children.last != node.children.first {
                        let value: SyntaxNode = node.children.last!
                        preserve parameter
                        let fact = semantic_input(analysis, source, scope.lexical_parent.parent!,
                            value, parameter)?
                        if !parameter.read_only_storage && semantic_aggregate(parameter_type.kind) {
                            semantic_writable(analysis, source, value, fact)?
                        }
                        semantic_parameter_default(analysis, source, value, parameter_type)?
                    }
                    function.parameters.append(parameter)
                }
                parameter_node = node.parent.next
            }
        } else if (part.kind is SyntaxKind.ResultType) {
            // A producer describes its element, not a first-class iterator value.
            var annotation: SyntaxNode = part.children.first!
            if producer {
                annotation = annotation.children.first!
            }
            let result_type = semantic_read_type(analysis, source, scope, annotation)?
            if (external && (producer || (!(result_type.kind is ScalarKind.Unit) &&
                !result_type.is_native_value()))) {
                return Result<unit>.Err(semantic_error(analysis, source, annotation.span.start,
                    306u32, "Expected a fixed-width integer or unit foreign result."))
            }
            let result_view = annotation.annotation_view()
            if producer && member {
                // Class identity alone loses the distinction between roles
                // in a self-relationship. Require this binding's child view.
                let parent = function.contributor.parent!
                let receiver = function.parameters.first
                if (!(parent.role is ParticipantRole.Parent) || receiver == null ||
                    receiver!.participant_view.parent != parent ||
                    result_view == null || !(result_view!.role is ParticipantRole.Child) ||
                    result_view!.application.parent != parent.application.parent ||
                    result_type != result_view!.concrete.parent!.semantic_type) {
                    return Result<unit>.Err(semantic_unsupported(analysis, source, annotation))
                }
            } else if producer && !result_type.can_be_generator_value() {
                return Result<unit>.Err(semantic_unsupported(analysis, source, annotation))
            }
            function.semantic_type = result_type
            semantic_declare_view(function, result_view)
        } else if (part.kind is SyntaxKind.Modifier &&
            (semantic_text(source, part, "ffi") || declaration.is_external())) {
            // Authority belongs to the body, not the parameter list.
        } else if part.kind is SyntaxKind.Modifier && semantic_text(source, part, "nosuspend") {
            // Check the resolved body after suspension inference, including separate bodies.
        } else if (instance_required && part.kind is SyntaxKind.Modifier
            && semantic_text(source, part, "final")) {
            if function.contributor.parent != null {
                return Result<unit>.Err(semantic_unsupported(analysis, source, part))
            }
            is_final = true
        } else if (function.contributor.parent != null && part.kind is SyntaxKind.Modifier &&
            (semantic_text(source, part, OP_ADD) || semantic_text(source, part, OP_REMOVE))) {
            operation = true
        } else if function.specialization.parent != null && part.kind is SyntaxKind.Where {
            // Check both constraint spellings on the original template below.
        } else if part.kind is SyntaxKind.RelationKind && semantic_fragment_owner(function) != null {
            // Policy selected this private body during contribution.
        } else if (!(part.kind is SyntaxKind.Block) && !(part.kind is SyntaxKind.Visibility)) {
            return Result<unit>.Err(semantic_error(analysis, source,
                part.span.start, 306u32, "Unsupported function signature."))
        }
        child = part.parent.next
    }
    if (operation && (semantic_operation_child(function) == null ||
        !(function.semantic_type!.kind is ScalarKind.Unit))) {
        return Result<unit>.Err(semantic_error(analysis, source, declaration.span.start,
            304u32, "Relationship operation requires parent self, a nonnullable child next, and unit result."))
    }
    if is_final {
        let owner = function.scope.parent!.class_owner.parent!
        if function.name == owner.name {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 333u32, "A constructor cannot be a final hook."))
        }
        if function.parameters.get_count() != 1 || !(function.semantic_type!.kind is ScalarKind.Unit) {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 333u32,
                "A final hook must take only self and return unit."))
        }
        if owner.permanent_class {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 304u32, "Permanent objects cannot have final hooks."))
        }
        if owner.finalizer.child != null {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 333u32, "A class may have only one final hook."))
        }
        // Validate all refusals before attaching the role.
        owner.finalizer.insert(function)
    } else if is_constructor {
        // Construction produces the allocated handle, not a body result.
        if !(function.semantic_type!.kind is ScalarKind.Unit) {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 327u32,
                "An infallible constructor body must return unit."))
        }
    }
    // Check the separate result while this signature is still active. A caller
    // must not consume an unchecked result while the body waits in the queue.
    if function.specialization.parent != null {
        let contract = function.specialization.parent!.template.parent!.declaration.first!
        semantic_constraints(analysis, source, scope.lexical_parent.parent!, contract)?
        let template = function.specialization.parent!.template.parent!
        let implementation = template.implementation.child
        if implementation != null {
            let file = semantic_body_source(template)
            let clone = implementation!.copy_template()
            let matched = semantic_bind_body(analysis, file, scope.lexical_parent.parent!, function, clone)?
            if !matched {
                return Result<unit>.Err(semantic_error(analysis, file, clone.span.start,
                    342u32, "Generic implementation does not match its contract."))
            }
        }
    }
    return Result<unit>.Ok(())
}

// Install members after every nominal identity exists. Fields resolve types in
// globals, while their names belong only to the class's qualified namespace.
func semantic_stored_reference(analysis: SemanticAnalysis, source: SourceFile,
    position: Position) -> Status {
    return semantic_error(analysis, source, position, 343u32,
        "Cannot store a reference. Pass storage as a parameter or use a class for shared identity.")
}

func semantic_members(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode, var borrowed_source: SourceFile?, var borrowed_position: Position) -> Result<unit> {
    let symbol = declaration.declared_symbol.parent!
    let members = symbol.member_scope.child!
    let global = if symbol.specialization.parent == null {
        semantic_package_scope(source)
    } else {
        members
    }
    let record = symbol.kind is SymbolKind.Struct
    let allows_modifier = symbol.counted_class || symbol.permanent_class
    preserve members
    preserve global
    let table = analysis.compilation.parent!.types.parent!
    for node in declaration.children() {
        if node.kind is SyntaxKind.Function {
            let name_node = node.children.first!
            let name = semantic_name(source, name_node)
            semantic_unique(analysis, source, members, name_node, name)?
            let method = SemanticSymbol(members, node, name, SymbolKind.Function,
                canonical_type(table, ScalarKind.Unit), false)
            source.body_owners.prepend(method)
        } else if node.kind is SyntaxKind.Field {
            let name = semantic_name(source, node)
            semantic_unique(analysis, source, members, node, name)?
            // A forbidden reference is not an inline value: resolving its target
            // could invent a layout cycle. Use a non-ABI placeholder until the
            // signature pass or the saved storage diagnostic rejects the input.
            let annotation: SyntaxNode = node.children.first!
            let borrowed = record && !(semantic_acquisition(source, annotation) is Acquisition.Value)
            var field_type = canonical_type(table, ScalarKind.Unit)
            if !borrowed {
                field_type = semantic_read_type(analysis, source, global, annotation)?
            }
            let field = SemanticSymbol(members, node, name, SymbolKind.Field, field_type, true)
            // Keep the first location, not a symbol across later declaration passes.
            if borrowed && borrowed_source == null {
                borrowed_position = semantic_position(source, annotation)
                borrowed_source = source
            }
            // Physical order is independent of the scope used for lookup.
            members.fields.append(field)
            source.body_owners.prepend(field)
            if semantic_body(field) != null {
                if !record {
                    return Result<unit>.Err(semantic_error(analysis, source,
                        node.span.start, 306u32, "Unsupported semantic construct: Field."))
                }
                // The field owns the scope, but lookup starts outside the record.
                let initializer = SemanticScope(analysis, global, field, null)
            }
        } else if (!(node.kind is SyntaxKind.DiscardResult || node.kind is SyntaxKind.Visibility) &&
            !(node.kind is SyntaxKind.Modifier && allows_modifier)) {
            return Result<unit>.Err(semantic_error(analysis, source,
                node.span.start, 306u32, "Unsupported semantic construct: Class."))
        }
    }
    return Result<unit>.Ok(())
}

// Test the physical field, not its private spelling. Nullable wraps a class.
class SemanticScope {
    func has_status_layout(self) -> bool {
        if self.fields.get_length() != 1u64 {
            return false
        }
        let field = self.fields.get_at(0u64).semantic_type!
        if !(field.kind is Nullable) {
            return false
        }
        let target = field.element.parent!
        return target.class_symbol.child!.counted_class
    }
}

// Only variants consume tags. Check concrete field types after substitution.
func semantic_result_layout(declaration: SyntaxNode, success: SemanticType) -> bool {
    var count = 0
    for node in declaration.children() {
        if node.kind is SyntaxKind.Variant {
            let variant = node.declared_symbol.parent!
            let members = variant.member_scope.child!
            if members.fields.get_length() != 1u64 {
                return false
            }
            let field = members.fields.get_at(0u64).semantic_type!
            if count == 0 {
                if variant.name != std.sym("Ok") || field != success {
                    return false
                }
            } else if count != 1 || variant.name != std.sym("Err") || !semantic_status(field) {
                return false
            }
            count += 1
        }
    }
    return count == 2
}

// Variants belong only to the enum namespace. Payload fields belong to the
// variant namespace and retain declaration order in the ordinary field relation.
func semantic_declare_variant(analysis: SemanticAnalysis, source: SourceFile,
    owner: SemanticSymbol, members: SemanticScope, inputs: SemanticScope,
    node: SyntaxNode) -> Result<unit> {
    let name = semantic_name(source, node)
    // The template already checked the qualified names. Its concrete
    // scope also sees globals for type resolution, not for redeclaration.
    if owner.specialization.parent == null {
        semantic_unique(analysis, source, members, node, name)?
    }
    let variant = SemanticSymbol(members, node, name, SymbolKind.Variant,
        owner.semantic_type, false)
    let fields = SemanticScope(analysis, null, variant, null)
    let payload = node.children.first
    if payload == null {
        return Result<unit>.Ok(())
    }
    let concrete = owner.kind is SymbolKind.Enum
    preserve fields
    preserve inputs
    for field in payload!.children() {
        let field_name = semantic_name(source, field)
        semantic_unique(analysis, source, fields, field, field_name)?
        var field_type: SemanticType? = null
        if concrete {
            field_type = semantic_read_type(analysis, source, inputs, field.children.first!)?
        }
        let symbol = SemanticSymbol(fields, field, field_name, SymbolKind.Field,
            field_type, false)
        fields.fields.append(symbol)
    }
    return Result<unit>.Ok(())
}

// Check the header once, even when no application requests the type.
func semantic_nominal_header(analysis: SemanticAnalysis, source: SourceFile,
    members: SemanticScope, node: SyntaxNode) -> Result<unit> {
    let global = semantic_package_scope(source)
    for binder in node.children() {
        if binder.children.get_count() != 0 {
            return Result<unit>.Err(semantic_unsupported(analysis, source, binder))
        }
        let key = semantic_name(source, binder)
        semantic_unique(analysis, source, global, binder, key)?
        semantic_unique(analysis, source, members, binder, key)?
        let binding = SemanticSymbol(members, binder, key, SymbolKind.Type, null, false)
    }
    return Result<unit>.Ok(())
}

// Resolve payload types in globals after all nominal shells have been installed.
func semantic_enum_members(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let owner = declaration.declared_symbol.parent!
    let members = owner.member_scope.child!
    let inputs = if owner.specialization.parent == null {
        semantic_package_scope(source)
    } else {
        members
    }
    preserve owner
    preserve members
    preserve inputs
    var has_variant = false
    for node in declaration.children() {
        // Validate even unused headers. Type names share the variant namespace,
        // but unlike variants must not shadow a visible type or function.
        if node.kind is SyntaxKind.TypeParameters {
            semantic_nominal_header(analysis, source, members, node)?
        } else if node.kind is SyntaxKind.Variant {
            has_variant = true
            semantic_declare_variant(analysis, source, owner, members, inputs, node)?
        } else if !(node.kind is SyntaxKind.DiscardResult || node.kind is SyntaxKind.Visibility) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, node))
        }
    }
    if owner.specialization.parent != null {
        let success = semantic_result_value(owner.semantic_type!)
        if success != null && !semantic_result_layout(declaration, success!) {
            return Result<unit>.Err(semantic_error(analysis, source,
                declaration.span.start, 304u32,
                "Standard-library Result requires ordered Ok(T) and Err(Status) payloads."))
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
        let owner = current.class_symbol.child!
        for syntax in owner.declaration.first!.children() {
            if syntax.kind is SyntaxKind.Variant {
                let fields = syntax.declared_symbol.parent!.member_scope.child!
                var position = fields.fields.get_length()
                while position != 0u64 {
                    position -= 1u64
                    let field = fields.fields.get_at(position)
                    work.push(LayoutStep{target:field.semantic_type!, leaving:false})
                }
            }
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
            if current.layout_analysis.parent == null {
                analysis.layout_types.prepend(current)
                current.layout_active = true
                work.push(LayoutStep{target:current, leaving:true})
                semantic_layout_children(current, work)
            }
        }
    }
    return true
}

// Check all contributions once, using the declaring file of the actual field.
func semantic_class_storage(analysis: SemanticAnalysis, owner: SemanticSymbol) -> Result<unit> {
    let members = owner.member_scope.child!
    var index = 0u64
    while index < members.fields.get_length() {
        let member = members.fields.get_at(index)
        index += 1u64
        let file = member.declaring_source.parent!
        let field = member.declaration.first!
        let leaf = semantic_array_leaf(member.semantic_type!)
        let record = leaf.kind is Tuple || leaf.kind is Struct || leaf.kind is Enum
        let handle = leaf.kind is Class || leaf.kind is Nullable
        if !semantic_managed_buffer(member) {
            if handle && member.semantic_type != leaf && member.application.parent != null {
                return Result<unit>.Err(semantic_error(analysis, file,
                    field.span.start, 306u32, "Expected a direct participant buffer."))
            }
            if semantic_ordinary_handle(leaf, null) && !semantic_managed_handle(member) {
                return Result<unit>.Err(semantic_error(analysis, file,
                    field.span.start, 304u32, "Unmanaged ordinary handles cannot be stored in fields."))
            }
            // An array owns its slots, not the permanent objects named by them.
            var allowed_handle = handle && member.semantic_type == leaf
            if handle && !allowed_handle {
                var target = leaf
                if leaf.kind is Nullable {
                    target = leaf.element.parent!
                }
                allowed_handle = target.class_symbol.child!.permanent_class
            }
            if (!record && !allowed_handle && !(leaf.kind is Bool) &&
                    !(leaf.kind is NativePointer) && !semantic_numeric_scalar(leaf.kind)) {
                return Result<unit>.Err(semantic_error(analysis, file,
                    field.span.start, 306u32, "Unsupported semantic construct: Field."))
            }
        }
    }
    return Result<unit>.Ok(())
}

func semantic_layouts(analysis: SemanticAnalysis) -> Result<unit> {
    let result = semantic_check_layouts(analysis)
    semantic_clear_layout(analysis)
    return result
}

func semantic_check_layouts(analysis: SemanticAnalysis) -> Result<unit> {
    var work: [LayoutStep] = []
    var unused: [SemanticType] = []
    var source = analysis.compilation.parent!.source_files.first
    while source != null {
        let file = source!
        source = file.sources.next
        var declaration: SyntaxNode? = file.syntax_root.child!.children.first
        while declaration != null {
            let node: SyntaxNode = declaration!
            declaration = node.parent.next
            // Only now are all forward-declared record fields available.
            if node.kind is SyntaxKind.Class && node.declared_symbol.parent!.kind is SymbolKind.Class {
                let owner = node.declared_symbol.parent!
                if owner.declaration.first == node {
                    semantic_class_storage(analysis, owner)?
                }
            } else if node.kind is SyntaxKind.Struct || node.kind is SyntaxKind.Enum {
                let symbol: SemanticSymbol = node.declared_symbol.parent!
                if symbol.kind is SymbolKind.Struct || symbol.kind is SymbolKind.Enum {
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
    // Even a class storage error must release marks left by earlier records.
    let result = semantic_check_instance_layouts(analysis)
    semantic_clear_layout(analysis)
    return result
}

func semantic_check_instance_layouts(analysis: SemanticAnalysis) -> Result<unit> {
    var work: [LayoutStep] = []
    var unused: [SemanticType] = []
    var pending = analysis.instances.first
    while pending != null {
        let instance = pending!
        pending = instance.discovery.next
        let concrete = instance.declaration.child!
        if concrete.kind is SymbolKind.Class {
            semantic_class_storage(analysis, concrete)?
        } else if concrete.kind is SymbolKind.Enum || concrete.kind is SymbolKind.Struct {
            let source = concrete.declaring_source.parent!
            let root = concrete.declaration.first!
            if !semantic_finite(analysis, concrete.semantic_type!, work, unused, false) {
                let message = if concrete.kind is SymbolKind.Struct {
                    "Struct has infinite inline layout."
                } else {
                    "Enum has infinite inline layout."
                }
                return Result<unit>.Err(semantic_error(analysis, source, root.span.start, 341u32, message))
            }
            if concrete.kind is SymbolKind.Enum && semantic_ordinary_handle(concrete.semantic_type!, null) {
                return Result<unit>.Err(semantic_error(analysis, source, root.span.start,
                    306u32, "Ordinary handles cannot be stored in enum payloads."))
            }
        }
    }
    return Result<unit>.Ok(())
}

// The published program already has finite layout. Discovery includes array
// elements; only inline dependencies must precede a record's definition.
func semantic_definition_order(program: IrProgram, order: [SemanticType]) {
    let analysis = program.analysis.parent!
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
    while analysis.layout_types.first != null {
        let current: SemanticType = analysis.layout_types.first!
        current.layout_active = false
        analysis.layout_types.remove(current)
    }
}

// Publish names before resolving fields or bodies. Qualified method names
// require an existing owner and are resolved in the following pass.
func semantic_declare_shell(analysis: SemanticAnalysis, file: SourceFile,
    global: SemanticScope, table: CanonicalTypes, node: SyntaxNode) -> Result<unit> {
    if (node.kind is SyntaxKind.DiscardResult || node.kind is SyntaxKind.Impl ||
        node.kind is SyntaxKind.Import) {
        return Result<unit>.Ok(())
    }
    if node.kind is SyntaxKind.Opaque {
        let first: SyntaxNode = node.children.first!
        let marker: SyntaxNode = first.parent.next!
        let abi = marker.children.first!
        if !semantic_text(file, abi, "\"C\"") {
            return Result<unit>.Err(semantic_error(analysis, file, abi.span.start,
                306u32, "Only the C foreign ABI is supported."))
        }
        let name = semantic_name(file, first)
        semantic_unique(analysis, file, global, node, name)?
        let nominal = canonical_nominal(table, node, name)
        let symbol = SemanticSymbol(global, node, name, SymbolKind.Type, nominal, false)
        nominal.class_symbol.insert(symbol)
        file.body_owners.prepend(symbol)
        return Result<unit>.Ok(())
    }
    if node.kind is SyntaxKind.Global || node.kind is SyntaxKind.Constant {
        // Claim the package name now. Inline fields may still be unknown.
        let name = semantic_name(file, node.children.first!)
        semantic_unique(analysis, file, global, node, name)?
        let mutable = node.kind is SyntaxKind.Global
        let kind = if mutable { SymbolKind.Global } else { SymbolKind.Constant }
        let symbol = SemanticSymbol(global, node, name, kind, null, mutable)
        if !mutable {
            symbol.read_only_storage = true
            symbol.definitely_assigned = true
            symbol.possibly_assigned = true
        }
        file.body_owners.prepend(symbol)
        return Result<unit>.Ok(())
    }
    if node.kind is SyntaxKind.Class || node.kind is SyntaxKind.Struct || node.kind is SyntaxKind.Enum {
        let name = semantic_name(file, node)
        let header = node.children.first
        let counted = (node.kind is SyntaxKind.Class && header != null &&
            header!.kind is SyntaxKind.Modifier && semantic_text(file, header!, "value"))
        let permanent = (header != null && header!.kind is SyntaxKind.Modifier &&
            semantic_text(file, header!, "create_only"))
        if node.kind is SyntaxKind.Class {
            let previous = global.symbols.get(name)
            if previous != null && (previous!.kind is SymbolKind.Class ||
                previous!.kind is SymbolKind.ClassTemplate) {
                // Only a current top-level header in this package can contribute.
                // Refuse before publishing either endpoint or collecting members.
                if (previous!.counted_class != counted || previous!.permanent_class != permanent ||
                    !semantic_same_parameters(previous!, file, node) ||
                    node.declared_symbol.parent != null ||
                    global.analysis.parent != analysis || file.sources.parent == null ||
                    file.sources.parent != analysis.compilation.parent ||
                    global.logical_package.parent == null ||
                    global.logical_package.parent != file.logical_package.parent ||
                    node.parent.parent == null || node.parent.parent != file.syntax_root.child) {
                    return Result<unit>.Err(semantic_error(analysis, file, node.span.start,
                        302u32, "Conflicting class declaration."))
                }
                previous!.declaration.append(node)
                return Result<unit>.Ok(())
            }
        }
        semantic_unique(analysis, file, global, node, name)?
        if node.nominal_parameters() != null {
            let template_kind = if node.kind is SyntaxKind.Struct {
                SymbolKind.StructTemplate
            } else if node.kind is SyntaxKind.Class {
                SymbolKind.ClassTemplate
            } else {
                SymbolKind.EnumTemplate
            }
            let template = SemanticSymbol(global, node, name, template_kind, null, false)
            template.counted_class = counted
            template.permanent_class = permanent
            file.body_owners.prepend(template)
            let namespace = SemanticScope(analysis, null, template, null)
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
        symbol.counted_class = counted
        symbol.permanent_class = permanent
        nominal.class_symbol.insert(symbol)
        // Visibility needs the declaring file even for types without executable bodies.
        file.body_owners.prepend(symbol)
        // The isolated qualified namespace is also owned by analysis;
        // destruction of either prerequisite detaches the other owner.
        let members = SemanticScope(analysis, null, symbol, null)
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
    let name_node: SyntaxNode = node.children.first!
    if node.is_external() {
        semantic_external_header(analysis, file, node, name_node)?
    }
    if name_node.kind is SyntaxKind.Member {
        return Result<unit>.Ok(())
    }
    if !(name_node.kind is SyntaxKind.Name) {
        return Result<unit>.Err(semantic_error(analysis, file,
            name_node.span.start, 306u32, "Unsupported function name."))
    }
    let name = semantic_name(file, name_node)
    let previous = global.symbols.get(name)
    if (previous != null && previous!.kind is SymbolKind.Template &&
        previous!.declaration.first!.is_contract() && !node.is_contract()) {
        return semantic_template_body(analysis, file, previous!, node)
    }
    if (previous != null && previous!.kind is SymbolKind.Function &&
        semantic_body(previous!) == null && !semantic_foreign(previous!) && !node.is_contract()) {
        // Leave every candidate body unbound until signatures are complete.
        return Result<unit>.Ok(())
    }
    semantic_unique(analysis, file, global, name_node, name)?
    var function_kind = SymbolKind.Function
    var next = name_node.parent.next
    if next != null && next!.kind is SyntaxKind.Modifier {
        let marker: SyntaxNode = next!
        next = marker.parent.next
    }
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
class SemanticSymbol {
    func has_single_yield(self) -> bool {
        let body = semantic_body(self)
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
            cursor = part.children.first
            while cursor == null && part != body! {
                cursor = part.parent.next
                part = part.parent.parent!
            }
        }
        return found
    }
}

func semantic_package_scope(source: SourceFile) -> SemanticScope {
    return source.logical_package.parent!.declarations.child!
}

func semantic_package_name(source: SourceFile) -> Sym {
    let header = source.syntax_root.child!.children.first
    if header == null || !(header!.kind is SyntaxKind.Package) {
        return std.sym("main")
    }
    return semantic_package_path(source, header!, null)
}

func semantic_append_name(source: SourceFile, var text: [u8], component: SyntaxNode) {
    if len(text) != 0u64 {
        text.push(46u8) // Dot between package components, excluding trivia.
    }
    var index = 0u64
    while index < component.text_length {
        text.push(source.bytes[component.text_offset + index])
        index += 1
    }
}

// Headers and aliases have flat children. Exclude the alias's local name.
func semantic_package_path(source: SourceFile, header: SyntaxNode, stop: SyntaxNode?) -> Sym {
    var text: [u8] = []
    var part: SyntaxNode? = header.children.first
    while part != stop {
        let component: SyntaxNode = part!
        semantic_append_name(source, text, component)
        part = component.parent.next
    }
    return std.sym(text)
}

func semantic_alias(analysis: SemanticAnalysis, file: SourceFile, node: SyntaxNode) -> Result<unit> {
    let local: SyntaxNode = node.children.last!
    let name = semantic_name(file, local)
    if file.aliases.get(name) != null {
        return Result<unit>.Err(semantic_error(analysis, file, local.span.start,
            302u32, "Duplicate package alias."))
    }
    // A single identifier can conflict only with the first component.
    for group in analysis.packages() {
        let member: SourceFile = group.members.first!
        let header = member.syntax_root.child!.children.first
        if (group.name == name || (header != null && header!.kind is SyntaxKind.Package &&
            semantic_name(member, header!.children.first!) == name)) {
            return Result<unit>.Err(semantic_error(analysis, file, local.span.start,
                302u32, "Package alias conflicts with a package qualifier."))
        }
    }
    let target = semantic_named_package(analysis, semantic_package_path(file, node, local))
    if target == null {
        return Result<unit>.Err(semantic_error(analysis, file, node.span.start,
            301u32, "Unknown package in alias."))
    }
    let binding = PackageAlias(file, target!, name)
    return Result<unit>.Ok(())
}

// A dotted package competes with a lexical receiver at its first name.
value class SyntaxNode {
    func qualifier_base(self) -> SyntaxNode {
        var part: SyntaxNode = self
        while part.kind is SyntaxKind.TypeMember || part.kind is SyntaxKind.Member {
            part = part.children.first!
        }
        return part
    }
}

// Installed packages are visible without a user import. Only the deferred
// package can request another attempt. An alias never supplies a source path.
func semantic_named_package(analysis: SemanticAnalysis, name: Sym) -> SemanticPackage? {
    let group = analysis.packages.get(name)
    if group == null && name == std.sym("std.ryu") {
        semantic_request_float_library(analysis)
    }
    return group
}

func semantic_request_float_library(analysis: SemanticAnalysis) {
    let compilation = analysis.compilation.parent!
    if compilation.float_library is FloatLibrary.Deferred {
        compilation.float_library = FloatLibrary.Requested
    }
}

// A qualifier is a nested member chain. Ascend from the first identifier
// to the requested prefix, never through the final declaration name.
func semantic_qualifier(analysis: SemanticAnalysis, source: SourceFile,
    prefix: SyntaxNode) -> SemanticPackage? {
    if prefix.kind is SyntaxKind.TypeName || prefix.kind is SyntaxKind.Name {
        let name = semantic_name(source, prefix)
        let binding = source.aliases.get(name)
        if binding != null {
            return binding!.target.parent
        }
        return analysis.packages.get(name)
    }
    var part = prefix.qualifier_base()
    if !(part.kind is SyntaxKind.TypeName || part.kind is SyntaxKind.Name) {
        return null
    }
    var text: [u8] = []
    while part != prefix {
        semantic_append_name(source, text, part)
        part = part.parent.parent!
    }
    semantic_append_name(source, text, prefix)
    return semantic_named_package(analysis, std.sym(text))
}

func semantic_type_symbol(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> SemanticSymbol? {
    let name = semantic_name(source, node)
    if node.kind is SyntaxKind.TypeName || node.kind is SyntaxKind.Name {
        return scope_lookup_at(source, scope, name, node.span.start.offset)
    }
    let group = semantic_qualifier(analysis, source, node.children.first!)
    if group == null {
        return null
    }
    return semantic_package_member(source, group!, name)
}

func semantic_package_member(source: SourceFile, group: SemanticPackage, name: Sym) -> SemanticSymbol? {
    let symbol = group.declarations.child!.symbols.get(name)
    if symbol == null || !semantic_accessible(source, symbol!) {
        return null
    }
    return symbol
}

// A bridge can expose a value without exposing the file declaring a member.
func semantic_accessible(source: SourceFile, symbol: SemanticSymbol) -> bool {
    if symbol.kind is SymbolKind.Class {
        let scope = symbol.scope.parent!
        return semantic_class_visible(source, symbol,
            scope.logical_package.parent != source.logical_package.parent)
    }
    if !semantic_available(source, symbol) {
        return false
    }
    let owner = symbol.declaring_source.parent!
    if owner.logical_package.parent == source.logical_package.parent {
        return true
    }
    return symbol.is_exported()
}

class SemanticSymbol {
    func is_exported(self) -> bool {
        let last = self.declaration.first!.children.last
        return last != null && last!.kind is SyntaxKind.Visibility
    }
}

// Only an unqualified bodyless function reserves a package name. A qualified
// definition implements a member, whose contract lives inside its owner.
value class SyntaxNode {
    func is_contract(self) -> bool {
        if (!(self.kind is SyntaxKind.Function) || !(self.children.first!.kind is SyntaxKind.Name) ||
            self.is_external()) {
            return false
        }
        for child in self.children() {
            if child.kind is SyntaxKind.Block {
                return false
            }
        }
        return true
    }
}

func semantic_declarations(analysis: SemanticAnalysis) -> Result<unit> {
    var borrowed_source: SourceFile? = null
    var borrowed_position = Position { offset: 0u64, line: 1u64, column: 1u64 }
    semantic_builtins(analysis)
    let compilation = analysis.compilation.parent!
    let table = compilation.types.parent!
    var source: SourceFile? = compilation.source_files.first
    while source != null {
        let file = source!
        let header = file.syntax_root.child!.children.first
        let module = file.resident.parent
        if (header != null && header!.kind is SyntaxKind.Package &&
            (module == null || !module!.library)) {
            let component: SyntaxNode = header!.children.first!
            if semantic_text(file, component, "std") {
                return Result<unit>.Err(semantic_error(analysis, file, component.span.start,
                    302u32, "The std package family is reserved for the standard library."))
            }
        }
        let name = semantic_package_name(file)
        var group: SemanticPackage? = analysis.packages.get(name)
        if group == null {
            group = analysis.create_package(name)!
            let scope = SemanticScope(analysis, analysis.global_scope.child!, null, null)
            let attached = group!.attach_scope(scope)
            assert(attached)
        }
        let added = group!.add_source(file)
        assert(added)
        // Collect contracts before any definitions, even in earlier files.
        // Shells can release syntax elsewhere, but never splice this child list.
        for contract in file.syntax_root.child!.children() {
            if contract.is_contract() {
                semantic_declare_shell(analysis, file, semantic_package_scope(file), table, contract)?
            }
        }
        source = file.sources.next
    }
    // Package lookup is unordered. Collect shells in discovery order instead.
    source = compilation.source_files.first
    while source != null {
        let file = source!
        for node in file.syntax_root.child!.children() {
            // Contracts were preclaimed before ordinary library exports existed.
            if node.is_contract() {
                let claimed = node.declared_symbol.parent!
                if semantic_standard(analysis, file, claimed.name) != null {
                    return Result<unit>.Err(semantic_error(analysis, file, semantic_position(file, node),
                        302u32, "Declaration shadows a public standard-library name."))
                }
            } else if node.kind is SyntaxKind.PackageAlias {
                semantic_alias(analysis, file, node)?
            } else if !(node.kind is SyntaxKind.Package) && node.declared_symbol.parent == null {
                semantic_declare_shell(analysis, file, semantic_package_scope(file), table, node)?
            }
        }
        source = file.sources.next
    }
    source = compilation.source_files.first
    while source != null {
        let file = source!
        for node in file.syntax_root.child!.children() {
            if node.kind is SyntaxKind.Class || node.kind is SyntaxKind.Struct {
                let parameters = node.nominal_parameters()
                let owner = node.declared_symbol.parent!
                if parameters == null {
                    semantic_members(analysis, file, node, borrowed_source, borrowed_position)?
                } else if owner.declaration.first == node {
                    semantic_nominal_header(analysis, file, owner.member_scope.child!, parameters!)?
                }
            } else if node.kind is SyntaxKind.Enum {
                semantic_enum_members(analysis, file, node)?
            } else if node.kind is SyntaxKind.Interface {
                semantic_interface(analysis, file, node)?
            }
            // A wrong-kind public Status never enters the struct binder.
            // Check here, after collecting fields but before checking bodies.
            let declared = node.declared_symbol.parent
            if declared != null && semantic_library_binding(declared!, std.sym("Status")) {
                let symbol = declared!
                if !(symbol.kind is Struct && symbol.member_scope.child!.has_status_layout()) {
                    return Result<unit>.Err(semantic_error(analysis, file,
                        node.span.start, 304u32,
                        "Standard-library Status requires one nullable counted-class field."))
                }
            }
        }
        source = file.sources.next
    }
    // Bind only after all ordinary member scopes and role inventories exist.
    source = compilation.source_files.first
    while source != null {
        let file = source!
        for node in file.syntax_root.child!.children() {
            if node.kind is SyntaxKind.Impl {
                semantic_relation(analysis, file, node)?
            } else if node.kind is SyntaxKind.Constant {
                semantic_global_type(analysis, node.declared_symbol.parent!)?
            } else if node.kind is SyntaxKind.Global {
                semantic_global_type(analysis, node.declared_symbol.parent!)?
                let symbol: SemanticSymbol = node.declared_symbol.parent!
                if !semantic_has_default(symbol.semantic_type!) {
                    let name: SyntaxNode = node.children.first!
                    let annotation: SyntaxNode = name.parent.next!
                    let storage: SyntaxNode = annotation.children.first!
                    return Result<unit>.Err(semantic_error(analysis, file, storage.span.start,
                        304u32, "Global storage requires a type with an inert default value."))
                }
                symbol.definitely_assigned = true
                symbol.possibly_assigned = true
            }
        }
        source = file.sources.next
    }
    analysis.relation_discovery = RelationDiscovery.Ready
    semantic_discover_relations(analysis, analysis.instances.first)?
    semantic_layouts(analysis)?
    source = compilation.source_files.first
    while source != null {
        let file = source!
        for node in file.syntax_root.child!.children() {
            if node.kind is SyntaxKind.Constant {
                let binding = node.declared_symbol.parent!
                if semantic_contents(binding.semantic_type!, ContentQuery.NonStatic, null, []) {
                    return Result<unit>.Err(semantic_error(analysis, file, node.span.start,
                        306u32, "This static initializer type is not implemented."))
                }
            } else if ((node.kind is SyntaxKind.Class || node.kind is SyntaxKind.Struct) &&
                node.nominal_parameters() == null) {
                for part in node.children() {
                    if part.kind is SyntaxKind.Function {
                        semantic_signature(analysis, part)?
                    }
                }
            } else if node.kind is SyntaxKind.Function && node.declared_symbol.parent != null {
                if node.declared_symbol.parent!.kind is SymbolKind.Template {
                    semantic_template(analysis, file, node)?
                } else {
                    semantic_signature(analysis, node)?
                }
            }
        }
        source = file.sources.next
    }
    var active = analysis.applications.first
    while active != null {
        var application = active!
        var entry = application.contributions.first
        while entry != null {
            let method = entry!
            if method.kind is SymbolKind.Function {
                let declaration: SyntaxNode = method.declaration.first!
                semantic_signature(analysis, declaration)?
                // Resolution can add contributions. Read the successor afterwards.
                let resolved: SemanticSymbol = declaration.declared_symbol.parent!
                application = resolved.application.parent!
                entry = resolved.application.next
            } else {
                entry = method.application.next
            }
        }
        active = application.analysis.next
    }
    // No recovered record may reach body checking, even if never used.
    if borrowed_source != null {
        return Result<unit>.Err(semantic_stored_reference(analysis, borrowed_source!, borrowed_position))
    }
    // Resolve each initializer in its own file, never in an importing scope.
    // Later expressions may invalidate ordinary handles. Keep the declarations.
    var constants: [SyntaxNode] = []
    source = compilation.source_files.first
    while source != null {
        let file = source!
        for node in file.syntax_root.child!.children() {
            if node.kind is SyntaxKind.Constant {
                let symbol = node.declared_symbol.parent!
                let expression = semantic_initializer(node)
                let expected = symbol.semantic_type!
                let fact = semantic_expression(analysis, file, symbol.scope.parent!, expression, expected)?
                semantic_require_type(analysis, file, expression, expected, fact.semantic_type)?
                constants.push(node)
            }
        }
        source = file.sources.next
    }
    let checked = semantic_static_dependencies(analysis, constants)
    for declaration in constants {
        declaration.declared_symbol.parent!.initializer_state = SignatureState.Pending
    }
    checked?
    // A qualified definition can precede its declaration in source order.
    source = compilation.source_files.first
    while source != null {
        let file = source!
        for node in file.syntax_root.child!.children() {
            if node.kind is SyntaxKind.Function && node.function_symbol() == null {
                let matched = semantic_implementation(analysis, file, node)?
                if !matched {
                    return Result<unit>.Err(semantic_error(analysis, file,
                        node.span.start, 342u32, "Expected one matching implementation."))
                }
            }
            // Count the definition once, even for an unused template. A
            // separate header has no yield and may precede its implementation.
            if node.kind is SyntaxKind.Function && semantic_generator(file, node) {
                let last = node.children.last
                if last != null && last!.kind is SyntaxKind.Block {
                    // Matching above may have just attached this body.
                    let producer = node.function_symbol()
                    if !producer!.has_single_yield() {
                        let contract = producer!.declaration.first!
                        let origin = producer!.declaring_source.parent!
                        return Result<unit>.Err(semantic_error(analysis, origin, contract.span.start,
                            306u32, "A generator requires exactly one syntactic yield."))
                    }
                }
            }
        }
        source = file.sources.next
    }
    return Result<unit>.Ok(())
}
