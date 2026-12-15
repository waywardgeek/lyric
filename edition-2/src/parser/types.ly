package compiler
import "common"

const TYPE_REF: [u8] = "ref"
const TYPE_CONST: [u8] = "const"
const TYPE_GEN: [u8] = "gen"
const TYPE_FN: [u8] = "fn"
const TYPE_ARROW: [u8] = "->"
const TYPE_BAR: [u8] = "|"

// Keep syntax inspection strict. Only field checking needs the obsolete
// prefix tree, including inside a tuple or array, to diagnose LYC343.
func parse_field_type(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let saved = state.recovering_field
    state.recovering_field = state.checking
    let result = parse_type(source, state, true)
    state.recovering_field = saved
    return result
}

// The recursion guard belongs to full type entries, not named-type leaves.
// Union members use a loop; nested arrays, groups, and prefixes consume depth.
func parse_type(source: SourceFile, var state: ParseState,
    allow_union: bool) -> Result<SyntaxNode> {
    if !parse_enter(source, state) {
        return Result<SyntaxNode>.Err(parse_error(state))
    }
    let result = parse_type_body(source, state, allow_union)
    state.depth = state.depth - 1u64
    return result
}

func parse_type_body(source: SourceFile, var state: ParseState,
    allow_union: bool) -> Result<SyntaxNode> {
    let start = parse_position(source, state)
    var result: SyntaxNode? = null
    if (parse_at(source, state, TYPE_GEN) || (state.recovering_field &&
        (parse_at(source, state, TYPE_REF) || parse_at(source, state, TYPE_CONST)))) {
        var saved = parse_checkpoint(state)
        let operation = parse_current(source, state)
        state.index = state.index + 1u64
        match parse_type(source, state, false) {
            Ok(operand) => {
                let prefix = parse_leaf(operation, SyntaxKind.TypePrefix)
                parse_finish_span(source, state, prefix, start)
                prefix.children.append(operand)
                result = prefix
            }
            Err(status) => {
                if state.code == 203u32 {
                    return Result<SyntaxNode>.Err(status)
                }
                parse_restore(state, saved)
            }
        }
    }
    if result == null {
        result = parse_optional_type(source, state)?
    }
    if allow_union && parse_at(source, state, TYPE_BAR) {
        let union_node = parse_wrapper(source, state, SyntaxKind.UnionType)
        union_node.children.append(result!)
        while parse_take(source, state, TYPE_BAR) {
            let member = parse_type(source, state, false)?
            union_node.children.append(member)
        }
        parse_finish_span(source, state, union_node, start)
        result = union_node
    }
    return Result<SyntaxNode>.Ok(result!)
}

// A contextual fn can also be an ordinary type name. Its failed signature
// draft is released before falling back, without changing any accepted tree.
func parse_function_type(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_position(source, state)
    parse_expect(source, state, TYPE_FN)?
    parse_expect(source, state, PARSE_OPEN_PAREN)?
    let function_type = parse_wrapper(source, state, SyntaxKind.FunctionType)
    if !parse_at(source, state, PARSE_CLOSE_PAREN) {
        do {
            let parameter = parse_type(source, state, true)?
            function_type.children.append(parameter)
        } while (parse_take(source, state, PARSE_COMMA) &&
            !parse_at(source, state, PARSE_CLOSE_PAREN))
    }
    parse_expect(source, state, PARSE_CLOSE_PAREN)?
    parse_expect(source, state, TYPE_ARROW)?
    let result_type = parse_type(source, state, true)?
    let result_wrapper = syntax_wrap_child(SyntaxKind.ResultType, result_type)
    function_type.children.append(result_wrapper)
    parse_finish_span(source, state, function_type, start)
    return Result<SyntaxNode>.Ok(function_type)
}

func parse_optional_type(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_position(source, state)
    var result: SyntaxNode? = null
    if parse_at(source, state, TYPE_FN) {
        var saved = parse_checkpoint(state)
        match parse_function_type(source, state) {
            Ok(node) => {
                result = node
            }
            Err(status) => {
                if state.code == 203u32 {
                    return Result<SyntaxNode>.Err(status)
                }
                parse_restore(state, saved)
            }
        }
    }
    if result == null {
        if parse_take(source, state, "typeof") {
            parse_expect(source, state, PARSE_OPEN_PAREN)?
            let operand = parse_expression(source, state, 1u64)?
            parse_expect(source, state, PARSE_CLOSE_PAREN)?
            let query = parse_wrapper(source, state, SyntaxKind.TypeOf)
            query.children.append(operand)
            result = query
        } else if parse_take(source, state, PARSE_OPEN_BRACKET) {
            let element = parse_type(source, state, true)?
            parse_expect(source, state, PARSE_CLOSE_BRACKET)?
            let array_type = parse_wrapper(source, state, SyntaxKind.ArrayType)
            array_type.children.append(element)
            result = array_type
        } else if parse_take(source, state, PARSE_OPEN_PAREN) {
            let group = parse_wrapper(source, state, SyntaxKind.TypeGroup)
            let first = parse_type(source, state, true)?
            group.children.append(first)
            if parse_at(source, state, PARSE_COMMA) {
                let comma_token = parse_current(source, state)
                state.index = state.index + 1u64
                if parse_at(source, state, PARSE_CLOSE_PAREN) {
                    group.has_text = true
                    group.text_offset = comma_token.span.start.offset
                    group.text_length = comma_token.span.byte_length
                } else {
                    do {
                        let member = parse_type(source, state, true)?
                        group.children.append(member)
                    } while (parse_take(source, state, PARSE_COMMA) &&
                        !parse_at(source, state, PARSE_CLOSE_PAREN))
                }
            }
            parse_expect(source, state, PARSE_CLOSE_PAREN)?
            result = group
        } else {
            result = parse_named_type(source, state)?
        }
    }
    parse_finish_span(source, state, result!, start)
    if parse_take(source, state, PARSE_QUESTION) {
        let optional = parse_wrapper(source, state, SyntaxKind.OptionalType)
        parse_finish_span(source, state, optional, start)
        optional.children.append(result!)
        result = optional
    }
    return Result<SyntaxNode>.Ok(result!)
}
