package compiler
import "common"

const DECL_WHERE: [u8] = "where"

// Generic declarations name parameters; unlike type arguments these are not
// arbitrary types. Each optional constraint is a qualified name.
func parse_type_parameters(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    return parse_binders(source, state, true)
}

func parse_binders(source: SourceFile, var state: ParseState, constraints: bool) -> Result<SyntaxNode> {
    let start = parse_current(source, state).span.start
    parse_expect(source, state, PARSE_LESS)?
    let parameters = parse_wrapper(source, state, SyntaxKind.TypeParameters)
    while true {
        let token = parse_current(source, state)
        parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
        let parameter = parse_leaf(token, SyntaxKind.TypeParameter)
        if constraints && parse_take(source, state, PARSE_COLON) {
            let constraint = parse_qualified_name(source, state)?
            parameter.children.append(constraint)
        }
        parse_finish_span(source, state, parameter, token.span.start)
        parameters.children.append(parameter)
        if !parse_take(source, state, PARSE_COMMA) {
            break
        }
    }
    if !parse_type_close(source, state) {
        return Result<SyntaxNode>.Err(parse_failure(source, state))
    }
    parse_finish_span(source, state, parameters, start)
    return Result<SyntaxNode>.Ok(parameters)
}

// The colon alternative is speculative: restore only cursor/diagnostic values.
// No node in the already accepted tree is changed by a rejected alternative.
func parse_requirement(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_current(source, state).span.start
    let checkpoint = parse_checkpoint(state)
    if parse_identifier(source, state) {
        let token = parse_current(source, state)
        state.index = state.index + 1u64
        if parse_take(source, state, PARSE_COLON) {
            match parse_qualified_name(source, state) {
                Ok(name) => {
                    let requirement = parse_leaf(token, SyntaxKind.Requirement)
                    requirement.children.append(name)
                    parse_finish_span(source, state, requirement, start)
                    return Result<SyntaxNode>.Ok(requirement)
                }
                Err(status) => {
                    if state.code == 203u32 {
                        return Result<SyntaxNode>.Err(status)
                    }
                }
            }
        }
    }
    parse_restore(state, checkpoint)
    if state.code != 0u32 {
        return Result<SyntaxNode>.Err(parse_error(state))
    }
    let name = parse_qualified_name(source, state)?
    let capability = parse_wrapper(source, state, SyntaxKind.Capability)
    capability.children.append(name)
    if parse_at(source, state, PARSE_LESS) {
        let arguments = parse_type_arguments(source, state)?
        capability.children.append(arguments)
    }
    parse_finish_span(source, state, capability, start)
    return Result<SyntaxNode>.Ok(capability)
}

func parse_where(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_current(source, state).span.start
    parse_expect(source, state, DECL_WHERE)?
    let requirements = parse_wrapper(source, state, SyntaxKind.Where)
    while true {
        let requirement = parse_requirement(source, state)?
        requirements.children.append(requirement)
        if !parse_take(source, state, PARSE_COMMA) {
            break
        }
    }
    parse_finish_span(source, state, requirements, start)
    return Result<SyntaxNode>.Ok(requirements)
}
