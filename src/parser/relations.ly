package compiler
import "common"

const RELATION_WORD: [u8] = "relation"

// A role alias is syntax on one type argument, not a retained lookup table.
// Keep the type as its child so role spelling and type identity stay separate.
func parse_binding_argument(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = state.current(source).span.start
    var qualifier: SyntaxNode? = null
    if (state.at(source, RELATION_OWNS)
        || state.at(source, RELATION_REFS)) {
        let marker = state.current(source)
        state.index = state.index + 1u64
        qualifier = parse_leaf(marker, SyntaxKind.TypePrefix)
    }
    let argument = parse_type(source, state, true)?
    var result = argument
    if qualifier != null {
        qualifier!.children.append(result)
        parse_finish_span(source, state, qualifier!, start)
        result = qualifier!
    }
    if parse_take(source, state, PARSE_COLON) {
        let alias = state.current(source)
        parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
        let binding = parse_leaf(alias, SyntaxKind.RoleBinding)
        binding.children.append(result)
        result = binding
    }
    parse_finish_span(source, state, result, start)
    return Result<SyntaxNode>.Ok(result)
}

func parse_relation(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    state.index = state.index + 1u64
    let result = parse_wrapper(source, state, SyntaxKind.Impl)
    if state.at(source, PARSE_LESS) {
        let parameters = parse_type_parameters(source, state)?
        result.children.append(parameters)
    }
    let name = parse_qualified_name(source, state)?
    result.children.append(name)
    let bindings = parse_type_arguments(source, state)?
    result.children.append(bindings)
    if (state.at(source, RELATION_OWNS)
        || state.at(source, RELATION_REFS)) {
        let marker = state.current(source)
        state.index = state.index + 1u64
        result.children.append(parse_leaf(marker, SyntaxKind.RelationKind))
    }
    return Result<SyntaxNode>.Ok(result)
}
