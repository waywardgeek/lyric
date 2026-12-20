package compiler
import "common"

const RELATION_PREPARE: [u8] = "prepare"

const ST_OPEN: [u8] = "{"
const ST_CLOSE: [u8] = "}"
const ST_LET: [u8] = "let"
const ST_VAR: [u8] = "var"
const ST_IF: [u8] = "if"
const ST_ELSE: [u8] = "else"
const ST_DO: [u8] = "do"
const ST_WHILE: [u8] = "while"
const ST_FOR: [u8] = "for"
const ST_IN: [u8] = "in"
const ST_RETURN: [u8] = "return"
const ST_YIELD: [u8] = "yield"
const ST_PRESERVE: [u8] = "preserve"
const ST_SPAWN: [u8] = "spawn"
const ST_ASSIGNMENTS: [[u8]] = ["=", "+=", "-=", "*=", "/=", "!+=", "!-=", "!*="]
const ST_DISCARD: [u8] = "_"

func parse_expect(source: SourceFile, var state: ParseState,
    const spelling: [u8]) -> Result<unit> {
    if parse_take(source, state, spelling) {
        return Result<unit>.Ok(())
    }
    return Result<unit>.Err(parse_failure(source, state))
}

// Separator runs have one discard marker at most, anchored at their first
// semicolon. Leading separators have no preceding value to discard.
func parse_skip_separators(source: SourceFile, var state: ParseState) {
    while (parse_take(source, state, PARSE_NEWLINE)
        || parse_take(source, state, DECL_SEMICOLON)) {
    }
}


func parse_binding(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let keyword = state.current(source)
    state.index = state.index + 1u64
    let binding = parse_leaf(keyword, SyntaxKind.Binding)
    let pattern = parse_pattern(source, state, false)?
    binding.children.append(pattern)
    if parse_take(source, state, PARSE_COLON) {
        let annotation = parse_type(source, state, true)?
        let wrapper = syntax_wrap_child(SyntaxKind.Annotation, annotation)
        binding.children.append(wrapper)
    }
    if parse_take(source, state, DECL_EQUAL) {
        let initializer = parse_expression(source, state, 1u64)?
        binding.children.append(initializer)
    }
    return Result<SyntaxNode>.Ok(binding)
}

func parse_block(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    if !parse_enter(source, state) {
        return Result<SyntaxNode>.Err(state.error_status())
    }
    // Capture rather than propagate: rejected block alternatives must balance depth.
    let result = parse_block_body(source, state)
    state.depth = state.depth - 1u64
    return result
}

func parse_block_body(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let block = parse_wrapper(source, state, SyntaxKind.Block)
    parse_expect(source, state, ST_OPEN)?
    parse_skip_separators(source, state)
    while !state.at(source, ST_CLOSE) {
        match state.current(source).kind {
            TokenKind.End => {
                parse_fail_message(source, state, EXPECT_BLOCK_CLOSE)
                return Result<SyntaxNode>.Err(state.error_status())
            }
            _ => {}
        }
        let statement = parse_statement(source, state)?
        block.children.append(statement)
        if !state.at(source, ST_CLOSE) {
            if !parse_separators(source, state, block) {
                return Result<SyntaxNode>.Err(parse_failure(source, state))
            }
        }
    }
    parse_expect(source, state, ST_CLOSE)?
    parse_finish_span(source, state, block, block.span.start)
    return Result<SyntaxNode>.Ok(block)
}

func parse_if(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = state.current(source).span.start
    parse_expect(source, state, ST_IF)?
    let result = parse_wrapper(source, state, SyntaxKind.If)
    let condition = parse_expression_context(source, state, 1u64, true)?
    let body = parse_block(source, state)?
    result.children.append(condition)
    result.children.append(body)
    let before_else = state.checkpoint()
    while parse_take(source, state, PARSE_NEWLINE) {
    }
    if parse_take(source, state, ST_ELSE) {
        var alternative: SyntaxNode? = null
        if state.at(source, ST_IF) {
            // Re-enter through expressions to bound an else-if chain as well.
            alternative = parse_expression(source, state, 1u64)?
        } else {
            alternative = parse_block(source, state)?
        }
        result.children.append(alternative!)
    } else {
        state.restore(before_else)
    }
    parse_finish_span(source, state, result, start)
    return Result<SyntaxNode>.Ok(result)
}

// Finalize at the statement boundary, before the block consumes separators.
// A failed body propagates without publishing a partial statement.
func parse_statement(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = state.current(source).span.start
    let node = parse_statement_body(source, state)?
    parse_finish_span(source, state, node, start)
    return Result<SyntaxNode>.Ok(node)
}

func parse_statement_body(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    if state.at(source, "nosuspend") && state.followed_by(source, ST_OPEN) {
        let token = state.current(source)
        state.index = state.index + 1u64
        let block = parse_block(source, state)?
        block.has_text = true
        block.text_offset = token.span.start.offset
        block.text_length = token.span.byte_length
        return Result<SyntaxNode>.Ok(block)
    }
    if state.at(source, RELATION_PREPARE) && state.followed_by(source, ST_OPEN) {
        let preparation = parse_wrapper(source, state, SyntaxKind.Prepare)
        state.index = state.index + 1u64
        let body = parse_block(source, state)?
        preparation.children.append(body)
        return Result<SyntaxNode>.Ok(preparation)
    }
    // A brace statement prefers a block. A colon can reject that choice and
    // allow a dictionary expression, without mutating any preexisting tree.
    if state.at(source, ST_OPEN) {
        let checkpoint = state.checkpoint()
        match parse_block(source, state) {
            Ok(node) => {
                return Result<SyntaxNode>.Ok(node)
            }
            Err(status) => {
                if state.code == 203u32 {
                    return Result<SyntaxNode>.Err(status)
                }
                state.restore(checkpoint)
            }
        }
    }
    if (state.at(source, ST_VAR)
        || state.at(source, ST_LET)) {
        return parse_binding(source, state)
    }
    if state.at(source, ST_IF) {
        return parse_expression(source, state, 1u64)
    }
    let prefixed = parse_take(source, state, ST_DO)
    if prefixed || parse_take(source, state, ST_WHILE) {
        let loop = parse_wrapper(source, state, SyntaxKind.While)
        if prefixed {
            let prefix = parse_block(source, state)?
            loop.children.append(prefix)
            parse_expect(source, state, ST_WHILE)?
        }
        let condition = parse_expression_context(source, state, 1u64, true)?
        loop.children.append(condition)
        if !prefixed || state.at(source, ST_OPEN) {
            let body = parse_block(source, state)?
            loop.children.append(body)
        }
        return Result<SyntaxNode>.Ok(loop)
    }
    if parse_take(source, state, ST_FOR) {
        let marker = state.current(source)
        let by_reference = parse_take(source, state, TYPE_REF)
        // Choose the representation before construction: exactly one For node.
        let loop = if by_reference {
            parse_leaf(marker, SyntaxKind.For)
        } else {
            parse_wrapper(source, state, SyntaxKind.For)
        }
        let pattern = parse_pattern(source, state, false)?
        loop.children.append(pattern)
        if parse_take(source, state, PARSE_COMMA) {
            let iteration_index_token = state.current(source)
            parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
            loop.children.append(parse_leaf(iteration_index_token,
                SyntaxKind.IterationIndex))
        }
        parse_expect(source, state, ST_IN)?
        let value = parse_expression_context(source, state, 1u64, true)?
        let iterable = syntax_wrap_child(SyntaxKind.Iterable, value)
        let body = parse_block(source, state)?
        loop.children.append(iterable)
        loop.children.append(body)
        return Result<SyntaxNode>.Ok(loop)
    }
    // Calls named preserve or spawn remain ordinary calls.
    // Looking at the next token also prevents crossing a newline boundary.
    let spawning = state.at(source, ST_SPAWN)
    if spawning || state.at(source, ST_PRESERVE) {
        let saved = state.index
        let keyword = state.current(source)
        state.index = saved + 1u64
        if parse_identifier(source, state) {
            if spawning {
                let call = parse_expression(source, state, 1u64)?
                if !(call.kind is SyntaxKind.Call) {
                    parse_fail_message(source, state, "expected a call after spawn")
                    return Result<SyntaxNode>.Err(state.error_status())
                }
                let result = parse_leaf(keyword, SyntaxKind.Spawn)
                result.children.append(call)
                return Result<SyntaxNode>.Ok(result)
            }
            let target = state.current(source)
            parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
            let statement = parse_leaf(keyword, SyntaxKind.Preserve)
            statement.children.append(parse_leaf(target, SyntaxKind.Name))
            return Result<SyntaxNode>.Ok(statement)
        }
        state.index = saved
    }
    if (state.at(source, ST_RETURN)
        || state.at(source, ST_YIELD)) {
        let token = state.current(source)
        var kind = SyntaxKind.Return
        if state.at(source, ST_YIELD) {
            kind = SyntaxKind.Yield
        }
        state.index = state.index + 1u64
        let result = parse_wrapper(source, state, kind)
        if (!state.at(source, DECL_SEMICOLON)
            && !state.at(source, PARSE_NEWLINE)
            && !state.at(source, ST_CLOSE)
            && !parse_is_end(source, state)) {
            let value = parse_expression(source, state, 1u64)?
            result.children.append(value)
        }
        return Result<SyntaxNode>.Ok(result)
    }
    let expression = parse_expression(source, state, 1u64)?
    var index = 0u64
    while index < len(ST_ASSIGNMENTS) {
        let operator_token = state.current(source)
        if parse_take(source, state, ST_ASSIGNMENTS[index]) {
            let value = parse_expression(source, state, 1u64)?
            let assignment = parse_leaf(operator_token, SyntaxKind.Assignment)
            assignment.children.append(expression)
            assignment.children.append(value)
            return Result<SyntaxNode>.Ok(assignment)
        }
        index = index + 1u64
    }
    let statement = syntax_wrap_child(SyntaxKind.ExpressionStatement, expression)
    return Result<SyntaxNode>.Ok(statement)
}
