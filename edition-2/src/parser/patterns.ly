package compiler
import "common"

const PATTERN_OR: [u8] = "|"
const MATCH_WORD: [u8] = "match"
const MATCH_ARROW: [u8] = "=>"
const PATTERN_MINUS: [u8] = "-"

// Pattern recursion shares the parser's resource guard. No pattern draft is
// attached to an existing tree until the complete alternative has succeeded.
func parse_pattern(source: SourceFile, var state: ParseState,
    allow_typed: bool) -> Result<SyntaxNode> {
    if !parse_enter(source, state) {
        return Result<SyntaxNode>.Err(parse_error(state))
    }
    let start = parse_current(source, state).span.start
    let result = parse_pattern_inner(source, state, allow_typed)
    state.depth = state.depth - 1u64
    let node = result?
    parse_finish_span(source, state, node, start)
    return Result<SyntaxNode>.Ok(node)
}

func parse_pattern_inner(source: SourceFile, var state: ParseState,
    allow_typed: bool) -> Result<SyntaxNode> {
    let token = parse_current(source, state)
    match token.kind {
        TokenKind.Discard => {
            state.index = state.index + 1u64
            return Result<SyntaxNode>.Ok(parse_leaf(token, SyntaxKind.Wildcard))
        }
        _ => {}
    }
    if parse_take(source, state, PARSE_OPEN_PAREN) {
        let tuple = parse_wrapper(source, state, SyntaxKind.PatternTuple)
        let first = parse_pattern(source, state, allow_typed)?
        tuple.children.append(first)
        parse_expect(source, state, PARSE_COMMA)?
        while !parse_at(source, state, PARSE_CLOSE_PAREN) {
            let child = parse_pattern(source, state, allow_typed)?
            tuple.children.append(child)
            if !parse_take(source, state, PARSE_COMMA) {
                break
            }
            if parse_at(source, state, PARSE_CLOSE_PAREN) {
                break
            }
        }
        parse_expect(source, state, PARSE_CLOSE_PAREN)?
        return Result<SyntaxNode>.Ok(tuple)
    }
    if parse_take(source, state, PATTERN_MINUS) {
        let integer = parse_current(source, state)
        match integer.kind {
            TokenKind.Integer => {}
            _ => {
                return Result<SyntaxNode>.Err(parse_failure(source, state))
            }
        }
        state.index = state.index + 1u64
        let negative = parse_leaf(token, SyntaxKind.PatternNegative)
        negative.children.append(parse_leaf(integer, SyntaxKind.Literal))
        return Result<SyntaxNode>.Ok(negative)
    }
    var literal = false
    match token.kind {
        TokenKind.Integer => {
            literal = true
        }
        TokenKind.Byte => {
            literal = true
        }
        TokenKind.Symbol => {
            literal = true
        }
        TokenKind.String => {
            // The lexer gives raw and ordinary strings the same category.
            // Triple-quote spelling distinguishes the forbidden pattern form.
            literal = true
            let start = token.span.start.offset
            if token.span.byte_length >= 3u64 {
                if (source.bytes[start] == 34u8 && source.bytes[start + 1u64] == 34u8
                    && source.bytes[start + 2u64] == 34u8) {
                    literal = false
                }
            }
        }
        _ => {}
    }
    if (parse_at(source, state, PARSE_TRUE)
        || parse_at(source, state, PARSE_FALSE)
        || parse_at(source, state, PARSE_NULL)) {
        literal = true
    }
    if literal {
        state.index = state.index + 1u64
        return Result<SyntaxNode>.Ok(parse_leaf(token, SyntaxKind.PatternLiteral))
    }
    let name = parse_qualified_name(source, state)?
    // Only match patterns own the colon. A top-level bar starts the next pattern.
    if allow_typed && name.kind is SyntaxKind.Name && parse_take(source, state, PARSE_COLON) {
        let typed = parse_wrapper(source, state, SyntaxKind.PatternTyped)
        let selected = parse_type(source, state, false)?
        typed.children.append(name)
        typed.children.append(selected)
        return Result<SyntaxNode>.Ok(typed)
    }
    let result = parse_wrapper(source, state, SyntaxKind.PatternName)
    result.children.append(name)
    let arguments_start = parse_current(source, state).span.start
    if parse_take(source, state, PARSE_OPEN_PAREN) {
        let arguments = parse_wrapper(source, state, SyntaxKind.PatternArguments)
        if !parse_at(source, state, PARSE_CLOSE_PAREN) {
            while true {
                let argument = parse_pattern(source, state, allow_typed)?
                arguments.children.append(argument)
                if !parse_take(source, state, PARSE_COMMA) {
                    break
                }
                if parse_at(source, state, PARSE_CLOSE_PAREN) {
                    break
                }
            }
        }
        parse_expect(source, state, PARSE_CLOSE_PAREN)?
        parse_finish_span(source, state, arguments, arguments_start)
        result.children.append(arguments)
    }
    return Result<SyntaxNode>.Ok(result)
}

// Selection is semantic. Even unselected blocks must parse completely.
func parse_match_type(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_current(source, state).span.start
    state.index = state.index + 1u64
    let result = parse_wrapper(source, state, SyntaxKind.MatchType)
    if parse_at(source, state, PARSE_LESS) {
        let binders = parse_binders(source, state, false)?
        result.children.append(binders)
    }
    let subject = parse_expression_context(source, state, 1u64, true)?
    result.children.append(subject)
    parse_expect(source, state, ST_OPEN)?
    parse_skip_separators(source, state)
    while !parse_at(source, state, ST_CLOSE) {
        let arm = parse_wrapper(source, state, SyntaxKind.MatchArm)
        let token = parse_current(source, state)
        if parse_take(source, state, "_") {
            arm.children.append(parse_leaf(token, SyntaxKind.Wildcard))
        } else {
            let pattern = parse_type(source, state, true)?
            arm.children.append(pattern)
        }
        parse_expect(source, state, MATCH_ARROW)?
        let body = parse_block(source, state)?
        arm.children.append(body)
        parse_finish_span(source, state, arm, arm.span.start)
        result.children.append(arm)
        let boundary = state.index
        parse_skip_separators(source, state)
        if state.index == boundary && !parse_at(source, state, ST_CLOSE) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
    }
    parse_expect(source, state, ST_CLOSE)?
    parse_finish_span(source, state, result, start)
    return Result<SyntaxNode>.Ok(result)
}

func parse_match(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_current(source, state).span.start
    state.index = state.index + 1u64
    let result = parse_wrapper(source, state, SyntaxKind.Match)
    let scrutinee = parse_expression_context(source, state, 1u64, true)?
    result.children.append(scrutinee)
    parse_expect(source, state, ST_OPEN)?
    parse_skip_separators(source, state)
    while !parse_at(source, state, ST_CLOSE) {
        let arm = parse_wrapper(source, state, SyntaxKind.MatchArm)
        let alternatives = parse_wrapper(source, state, SyntaxKind.Patterns)
        while true {
            let pattern = parse_pattern(source, state, true)?
            alternatives.children.append(pattern)
            if !parse_take(source, state, PATTERN_OR) {
                break
            }
        }
        parse_finish_span(source, state, alternatives, alternatives.span.start)
        arm.children.append(alternatives)
        let guard_start = parse_current(source, state).span.start
        if parse_take(source, state, ST_IF) {
            let condition = parse_expression(source, state, 1u64)?
            let guard = parse_wrapper(source, state, SyntaxKind.Guard)
            guard.children.append(condition)
            parse_finish_span(source, state, guard, guard_start)
            arm.children.append(guard)
        }
        parse_expect(source, state, MATCH_ARROW)?
        var body: SyntaxNode? = null
        if parse_at(source, state, ST_OPEN) {
            body = parse_block(source, state)?
        } else {
            body = parse_expression(source, state, 1u64)?
        }
        arm.children.append(body!)
        parse_finish_span(source, state, arm, arm.span.start)
        result.children.append(arm)
        if parse_take(source, state, PARSE_COMMA) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        parse_skip_separators(source, state)
    }
    parse_expect(source, state, ST_CLOSE)?
    parse_finish_span(source, state, result, start)
    return Result<SyntaxNode>.Ok(result)
}
