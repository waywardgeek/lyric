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
                let expression = parse_format_operand(source, state, false)?
                let options = parse_current(source, state)
                let formatted = match options.kind {
                    TokenKind.FormatOptions => { true }
                    _ => { false }
                }
                if formatted {
                    state.index = state.index + 1u64
                }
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
                if formatted {
                    interpolation.has_text = true
                    interpolation.text_offset = options.span.start.offset + 1u64
                    interpolation.text_length = options.span.byte_length - 1u64
                }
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
    return Result<SyntaxNode>.Err(state.error_status())
}

// Checking alone recovers an acquisition at a formatting boundary for
// a precise diagnostic. No other operand gains a unary reference operator.
func parse_format_operand(source: SourceFile, var state: ParseState,
    argument: bool) -> Result<SyntaxNode> {
    if state.checking {
        let saved = state.index
        var groups = 0u64
        while parse_take(source, state, PARSE_OPEN_PAREN) {
            groups += 1u64
        }
        if (parse_at(source, state, "ref") ||
            (parse_at(source, state, "const") && parse_followed_by(source, state, "ref"))) {
            let marker = parse_argument(source, state)?
            while groups != 0u64 {
                parse_expect(source, state, PARSE_CLOSE_PAREN)?
                groups -= 1u64
            }
            return Result<SyntaxNode>.Ok(marker)
        }
        state.index = saved
    }
    if argument {
        return parse_argument(source, state)
    }
    return parse_expression(source, state, 1u64)
}
