package compiler
import "common"

const RELATION_PARENT: [u8] = "parent"
const RELATION_CHILD: [u8] = "child"
const RELATION_DESTROY: [u8] = "destroy"

const INTERFACE_FIELD: [u8] = "field"
const INTERFACE_DESTRUCTOR: [u8] = "destructor"
const RELATION_OWNS: [u8] = "owns"
const RELATION_REFS: [u8] = "refs"

// Interface participants are names, not constrained type parameters. The tree
// uses the shared TypeParameters wrapper while the grammar stays distinct.
func parse_participants(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let result = parse_wrapper(source, state, SyntaxKind.TypeParameters)
    parse_expect(source, state, PARSE_LESS)?
    while true {
        let first = parse_current(source, state)
        let marked = parse_at(source, state, RELATION_PARENT) || parse_at(source, state, RELATION_CHILD)
        if marked {
            state.index = state.index + 1u64
        }
        let name = parse_current(source, state)
        parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
        let parameter = parse_leaf(name, SyntaxKind.TypeParameter)
        if marked {
            parameter.children.append(parse_leaf(first, SyntaxKind.Role))
            parse_finish_span(source, state, parameter, first.span.start)
        }
        result.children.append(parameter)
        if !parse_take(source, state, PARSE_COMMA) {
            break
        }
    }
    if !parse_type_close(source, state) {
        return Result<SyntaxNode>.Err(parse_error(state))
    }
    parse_finish_span(source, state, result, result.span.start)
    return Result<SyntaxNode>.Ok(result)
}

// A fragment is a function with a fixed signature, never a public overload.
// Keep the policy on the declaration for selection at binding time.
func parse_fragment(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let fragment = parse_wrapper(source, state, SyntaxKind.Function)
    state.index = state.index + 1u64
    let policy = parse_current(source, state)
    if !parse_take(source, state, RELATION_OWNS) {
        parse_expect(source, state, RELATION_REFS)?
    }
    let name = parse_current(source, state)
    parse_expect(source, state, RELATION_DESTROY)?
    fragment.children.append(parse_leaf(name, SyntaxKind.Name))
    fragment.children.append(parse_leaf(policy, SyntaxKind.RelationKind))
    let start = parse_position(source, state)
    parse_expect(source, state, PARSE_OPEN_PAREN)?
    let parameters = parse_wrapper(source, state, SyntaxKind.Parameters)
    let receiver = parse_current(source, state)
    parse_expect(source, state, FUN_SELF)?
    parameters.children.append(parse_leaf(receiver, SyntaxKind.Parameter))
    parse_expect(source, state, PARSE_CLOSE_PAREN)?
    parse_finish_span(source, state, parameters, start)
    fragment.children.append(parameters)
    let body = parse_block(source, state)?
    fragment.children.append(body)
    return Result<SyntaxNode>.Ok(fragment)
}

func parse_interface_field(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    state.index = state.index + 1u64
    let participant = parse_current(source, state)
    parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
    parse_expect(source, state, PARSE_DOT)?
    let name = parse_current(source, state)
    parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
    let result = parse_leaf(name, SyntaxKind.InterfaceField)
    result.children.append(parse_leaf(participant, SyntaxKind.Name))
    parse_expect(source, state, PARSE_COLON)?
    let field_type = parse_type(source, state, true)?
    result.children.append(field_type)
    if parse_take(source, state, DECL_EQUAL) {
        let initial = parse_expression(source, state, 1u64)?
        result.children.append(initial)
    }
    return Result<SyntaxNode>.Ok(result)
}

func parse_cleanup_template(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    state.index = state.index + 1u64
    if (!parse_at(source, state, RELATION_OWNS)
        && !parse_at(source, state, RELATION_REFS)) {
        return Result<SyntaxNode>.Err(parse_failure(source, state))
    }
    let marker = parse_current(source, state)
    state.index = state.index + 1u64
    let participant = parse_current(source, state)
    parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
    let result = parse_leaf(participant, SyntaxKind.CleanupTemplate)
    result.children.append(parse_leaf(marker, SyntaxKind.RelationKind))
    let body = parse_block(source, state)?
    result.children.append(body)
    return Result<SyntaxNode>.Ok(result)
}
