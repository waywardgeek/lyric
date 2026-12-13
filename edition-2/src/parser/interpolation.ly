package compiler
import "common"

// Delimiters are lexer categories, not raw spellings: escaped braces are text,
// and nested strings are consumed recursively by the ordinary expression parser.
func parse_interpolated_string(source: SourceFile,
    var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_current(source, state)
    state.index = state.index + 1u64
    let result = parse_wrapper(source, state, SyntaxKind.InterpolatedString)
    result.span = start.span
    while state.code == 0u32 {
        let segment = parse_current(source, state)
        match segment.kind {
            TokenKind.StringText => {
                state.index = state.index + 1u64
                let text = parse_leaf(segment, SyntaxKind.StringText)
                result.children.append(text)
            }
            TokenKind.InterpStart => {
                state.index = state.index + 1u64
                let expression = parse_expression(source, state, 1u64)?
                let close = parse_current(source, state)
                match close.kind {
                    TokenKind.InterpEnd => {
                        state.index = state.index + 1u64
                    }
                    _ => {
                        return Result<SyntaxNode>.Err(parse_failure(source, state))
                    }
                }
                let interpolation = parse_wrapper(source, state,
                    SyntaxKind.Interpolation)
                interpolation.span.start = segment.span.start
                interpolation.span.byte_length = (close.span.start.offset
                    + close.span.byte_length - segment.span.start.offset)
                interpolation.children.append(expression)
                result.children.append(interpolation)
            }
            TokenKind.StringEnd => {
                state.index = state.index + 1u64
                result.span.byte_length = (segment.span.start.offset
                    + segment.span.byte_length - start.span.start.offset)
                return Result<SyntaxNode>.Ok(result)
            }
            _ => {
                return Result<SyntaxNode>.Err(parse_failure(source, state))
            }
        }
    }
    return Result<SyntaxNode>.Err(parse_error(state))
}
