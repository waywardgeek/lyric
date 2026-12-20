package compiler
import "common"

const FUN_WORD: [u8] = "func"
const FUN_SAFE: [u8] = "safe"
const FUN_FFI: [u8] = "ffi"
const FUN_EXTERN: [u8] = "extern"
const FUN_FINAL: [u8] = "final"
const FUN_SELF: [u8] = "self"

// ForeignBorrow qualifies the entire parameter type, not any nested type.
func parse_parameter_type(source: SourceFile, var state: ParseState,
    external: bool) -> Result<SyntaxNode> {
    if (!external || (!state.at(source, TYPE_CONST) &&
        !state.at(source, TYPE_REF))) {
        return parse_type(source, state, true)
    }
    let start = state.position(source)
    let first = state.current(source)
    let read_only = parse_take(source, state, TYPE_CONST)
    let ref_start = state.position(source)
    let marker = state.current(source)
    parse_expect(source, state, TYPE_REF)?
    let operand = parse_type(source, state, true)?
    let borrow = parse_leaf(marker, SyntaxKind.TypePrefix)
    parse_finish_span(source, state, borrow, ref_start)
    borrow.children.append(operand)
    if !read_only {
        return Result<SyntaxNode>.Ok(borrow)
    }
    let prefix = parse_leaf(first, SyntaxKind.TypePrefix)
    parse_finish_span(source, state, prefix, start)
    prefix.children.append(borrow)
    return Result<SyntaxNode>.Ok(prefix)
}

enum FunctionContext { Top; Member; Operation }

// Signature children follow source grammar order. The function draft retains
// its completed signature and body; only the file root publishes it afterward.
func parse_function(source: SourceFile, var state: ParseState,
    context: FunctionContext) -> Result<SyntaxNode> {
    let operation = context is Operation
    let start = state.position(source)
    let function = parse_wrapper(source, state, SyntaxKind.Function)
    var modifier: SyntaxNode? = null
    let external = state.at(source, FUN_EXTERN)
    let safe_function = state.at(source, FUN_SAFE)
    if (operation || safe_function
        || state.at(source, FUN_FFI)
        || external
        || state.at(source, "nosuspend")
        || state.at(source, FUN_FINAL)) {
        let token = state.current(source)
        modifier = parse_leaf(token, SyntaxKind.Modifier)
        state.index = state.index + 1u64
        // Retain the ABI on its modifier; recognition does not authorize a native call.
        if external {
            let abi = state.current(source)
            match abi.kind {
                TokenKind.String => { }
                _ => {
                    return Result<SyntaxNode>.Err(parse_failure(source, state))
                }
            }
            modifier!.children.append(parse_leaf(abi, SyntaxKind.String))
            state.index = state.index + 1u64
        }
    }
    // Only a top-level foreign prefix can introduce an incomplete type.
    // Keep the name first and the ABI on the modifier, as for functions.
    if external && context is Top && parse_take(source, state, "opaque") {
        let identifier = state.current(source)
        parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
        function.kind = SyntaxKind.Opaque
        function.children.append(parse_leaf(identifier, SyntaxKind.Name))
        function.children.append(modifier!)
        parse_finish_span(source, state, function, start)
        return Result<SyntaxNode>.Ok(function)
    }
    parse_expect(source, state, FUN_WORD)?
    let name = parse_qualified_name(source, state)?
    function.children.append(name)
    if modifier != null {
        function.children.append(modifier!)
    }
    if !operation && state.at(source, PARSE_LESS) {
        let generics = parse_type_parameters(source, state)?
        function.children.append(generics)
    }
    let parameters_start = state.position(source)
    parse_expect(source, state, PARSE_OPEN_PAREN)?
    let parameters = parse_wrapper(source, state, SyntaxKind.Parameters)
    if !state.at(source, PARSE_CLOSE_PAREN) {
        do {
            let parameter_start = state.position(source)
            var access: SyntaxNode? = null
            let writable = state.at(source, ST_VAR)
            if !external && (writable || state.at(source, TYPE_CONST)) {
                access = parse_leaf(state.current(source), SyntaxKind.Modifier)
                state.index = state.index + 1u64
            }
            let token = state.current(source)
            let self_parameter = !external && state.at(source, FUN_SELF)
            if !self_parameter && !parse_identifier(source, state) {
                return Result<SyntaxNode>.Err(parse_failure(source, state))
            }
            state.index = state.index + 1u64
            let parameter = parse_leaf(token, SyntaxKind.Parameter)
            if access != null || !self_parameter || state.at(source, PARSE_COLON) {
                parse_expect(source, state, PARSE_COLON)?
                let annotation = parse_parameter_type(source, state, external)?
                if access != null {
                    let parameter_access: SyntaxNode = access!
                    parameter_access.children.append(annotation)
                    parse_finish_span(source, state, parameter_access, parameter_start)
                    parameter.children.append(parameter_access)
                } else {
                    parameter.children.append(annotation)
                }
                // The default belongs to the parameter, not its access modifier.
                if (!external && !self_parameter && !writable &&
                    parse_take(source, state, DECL_EQUAL)) {
                    let initializer = parse_expression(source, state, 1u64)?
                    parameter.children.append(initializer)
                }
            }
            parse_finish_span(source, state, parameter, parameter_start)
            parameters.children.append(parameter)
        } while (parse_take(source, state, PARSE_COMMA) &&
            !state.at(source, PARSE_CLOSE_PAREN))
    }
    parse_expect(source, state, PARSE_CLOSE_PAREN)?
    parse_finish_span(source, state, parameters, parameters_start)
    function.children.append(parameters)
    if parse_take(source, state, TYPE_ARROW) {
        if safe_function && state.at(source, TYPE_GEN) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        let annotation = parse_type(source, state, true)?
        let result = syntax_wrap_child(SyntaxKind.ResultType, annotation)
        function.children.append(result)
    }
    if !operation && state.at(source, DECL_WHERE) {
        let requirements = parse_where(source, state)?
        function.children.append(requirements)
    }
    if state.at(source, ST_OPEN) {
        let body = parse_block(source, state)?
        function.children.append(body)
    }
    parse_finish_span(source, state, function, start)
    return Result<SyntaxNode>.Ok(function)
}

// A closure is an ordered-choice alternative before grouped expressions.
// The caller restores cursor/diagnostics if this complete signature fails.
func parse_closure(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = state.position(source)
    let closure = parse_wrapper(source, state, SyntaxKind.Closure)
    parse_expect(source, state, PARSE_OPEN_PAREN)?
    let parameters = parse_wrapper(source, state, SyntaxKind.Parameters)
    if !state.at(source, PARSE_CLOSE_PAREN) {
        do {
            let parameter_token = state.current(source)
            parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
            let parameter = parse_leaf(parameter_token, SyntaxKind.Parameter)
            parse_expect(source, state, PARSE_COLON)?
            let parameter_type = parse_type(source, state, true)?
            parameter.children.append(parameter_type)
            parse_finish_span(source, state, parameter, parameter.span.start)
            parameters.children.append(parameter)
        } while (parse_take(source, state, PARSE_COMMA) &&
            !state.at(source, PARSE_CLOSE_PAREN))
    }
    parse_expect(source, state, PARSE_CLOSE_PAREN)?
    parse_finish_span(source, state, parameters, start)
    parse_expect(source, state, TYPE_ARROW)?
    let result_type = parse_type(source, state, true)?
    let result = syntax_wrap_child(SyntaxKind.ResultType, result_type)
    let body = parse_block(source, state)?
    closure.children.append(parameters)
    closure.children.append(result)
    closure.children.append(body)
    parse_finish_span(source, state, closure, start)
    return Result<SyntaxNode>.Ok(closure)
}

// Contextual modifiers remain field names unless followed by the hard keyword.
func parse_function_ahead(source: SourceFile, var state: ParseState) -> bool {
    if state.at(source, FUN_WORD) {
        return true
    }
    if state.at(source, FUN_EXTERN) {
        return !state.followed_by(source, PARSE_COLON)
    }
    if (!state.at(source, FUN_SAFE)
        && !state.at(source, FUN_FFI)
        && !state.at(source, "nosuspend")
        && !state.at(source, FUN_FINAL)) {
        return false
    }
    let saved = state.checkpoint()
    state.index = state.index + 1u64
    let found = state.at(source, FUN_WORD)
    state.restore(saved)
    return found
}
