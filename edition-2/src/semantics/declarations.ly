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
func semantic_read_type(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<SemanticType> {
    if (node.kind is SyntaxKind.TypeName) {
        let name = semantic_name(source, node)
        let symbol = scope_lookup_at(scope, name, node.span.start.offset)
        if symbol != null {
            if (symbol!.kind is SymbolKind.Type || symbol!.kind is SymbolKind.Class) {
                return Result<SemanticType>.Ok(symbol!.semantic_type!)
            }
        }
        let spelling = name.get_name()
        return Result<SemanticType>.Err(semantic_error(analysis, source,
            node.span.start, 301u32, f"Unknown type '{spelling}'."))
    }
    if (node.kind is SyntaxKind.ArrayType) {
        let element = semantic_read_type(analysis, source, scope,
            node.children.get_first()!)?
        if (semantic_integer_width(element.kind) != 0u64 ||
            element.kind is ScalarKind.Bool || element.kind is ScalarKind.Array ||
            element.kind is ScalarKind.Class) {
            let compilation = analysis.compilation.get_parent()!
            let table = compilation.types.get_parent()!
            return Result<SemanticType>.Ok(canonical_array(table, element))
        }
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
    let parameters = SemanticScope(analysis, scope)
    function.function_scope.insert(parameters)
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
    let scope = SemanticScope(analysis, null)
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
    let bytes = canonical_array(table, canonical_type(table, ScalarKind.U8))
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
func semantic_signature(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let function = declaration.declared_symbol.get_parent()!
    let scope = SemanticScope(analysis, analysis.global_scope.get_child()!)
    function.function_scope.insert(scope)
    let name_node: SyntaxNode = declaration.children.get_first()!
    var child: SyntaxNode? = name_node.parent.get_next()
    while child != null {
        let part: SyntaxNode = child!
        if (part.kind is SyntaxKind.Parameters) {
            var parameter_node: SyntaxNode? = part.children.get_first()
            while parameter_node != null {
                let node: SyntaxNode = parameter_node!
                let name = semantic_name(source, node)
                semantic_unique(analysis, source, scope, node, name)?
                if node.children.get_count() != 1 {
                    return Result<unit>.Err(semantic_error(analysis, source,
                        node.span.start, 306u32, "Unsupported semantic construct: Parameter."))
                }
                let type_node: SyntaxNode = node.children.get_first()!
                let mode = semantic_acquisition(source, type_node)
                let parameter_type = semantic_read_type(analysis, source, scope,
                    semantic_acquired_node(source, type_node))?
                let parameter = SemanticSymbol(scope, node, name, SymbolKind.Parameter,
                    parameter_type, false)
                parameter.acquisition = mode
                parameter.read_only_storage = mode is Acquisition.ConstRef
                parameter.definitely_assigned = true
                parameter.possibly_assigned = true
                function.parameters.append(parameter)
                parameter_node = node.parent.get_next()
            }
        } else if (part.kind is SyntaxKind.ResultType) {
            function.semantic_type = semantic_read_type(analysis, source, scope,
                part.children.get_first()!)?
        } else if !(part.kind is SyntaxKind.Block) && !(part.kind is SyntaxKind.Visibility) {
            return Result<unit>.Err(semantic_error(analysis, source,
                part.span.start, 306u32, "Unsupported function signature."))
        }
        child = part.parent.get_next()
    }
    return Result<unit>.Ok(())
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
            if node.kind is SyntaxKind.DiscardResult {
                declaration = node.parent.get_next()
                continue
            }
            if node.kind is SyntaxKind.Class {
                return Result<unit>.Err(semantic_error(analysis, file,
                    semantic_position(file, node), 306u32, "Unsupported semantic construct: Class."))
            }
            if !(node.kind is SyntaxKind.Function) {
                return Result<unit>.Err(semantic_error(analysis, file,
                    semantic_position(file, node), 306u32,
                    "Unsupported top-level semantic construct."))
            }
            let name_node = node.children.get_first()!
            if !(name_node.kind is SyntaxKind.Name) {
                return Result<unit>.Err(semantic_error(analysis, file,
                    name_node.span.start, 306u32, "Unsupported function name."))
            }
            let name = semantic_name(file, name_node)
            semantic_unique(analysis, file, global, name_node, name)?
            let function = SemanticSymbol(global, node, name, SymbolKind.Function,
                canonical_type(table, ScalarKind.Unit), false)
            file.semantic_functions.prepend(function)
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
            if !(node.kind is SyntaxKind.DiscardResult) {
                semantic_signature(analysis, file, node)?
            }
            declaration = node.parent.get_next()
        }
        source = file.sources.get_next()
    }
    return Result<unit>.Ok(())
}
