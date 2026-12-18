package compiler
import "common"

const BINARY_OPERATORS: [([u8], u64)] = [
    ("||", 1u64),
    ("&&", 2u64),
    ("==", 3u64), ("!=", 3u64),
    ("<", 4u64), (">", 4u64), ("<=", 4u64), (">=", 4u64),
    ("|", 5u64),
    ("^", 6u64),
    ("&", 7u64),
    ("<<", 8u64), (">>", 8u64),
    ("+", 9u64), ("-", 9u64), ("!+", 9u64), ("!-", 9u64),
    ("*", 10u64), ("/", 10u64), ("%", 10u64), ("!*", 10u64)
]
const PARSE_PREFIXES: [[u8]] = ["-", "!-", "!", "copy"]
const PARSE_OPEN_PAREN: [u8] = "("
const PARSE_CLOSE_PAREN: [u8] = ")"
const PARSE_TRUE: [u8] = "true"
const PARSE_FALSE: [u8] = "false"
const PARSE_NULL: [u8] = "null"

class Token {
    // The cursor has already excluded a partial >>. Compare whole spans only.
    func binary_precedence(self) -> u64 {
        let length = self.span.byte_length
        if length == 0u64 || length > 2u64 {
            return 0u64
        }
        let bytes = self.source.parent!.bytes
        let start = self.span.start.offset
        let first = bytes[start]
        // Borrow each spelling. A by-value tuple binding would copy its bytes.
        var index = 0u64
        while index < len(BINARY_OPERATORS) {
            let entry = BINARY_OPERATORS[index]
            let spelling = entry.0
            if len(spelling) == length && first == spelling[0u64] {
                if length == 1u64 || bytes[start + 1u64] == spelling[1u64] {
                    return entry.1
                }
            }
            index = index + 1u64
        }
        return 0u64
    }
}

func parse_leaf(token: Token, kind: SyntaxKind) -> SyntaxNode {
    return SyntaxNode(kind, copy token.span, token.span.start.offset,
        token.span.byte_length, true)
}

// Primary alternatives build detached counted drafts. Rejected speculative
// alternatives restore the cursor before the next grammar choice.
func parse_primary(source: SourceFile, var state: ParseState, header: bool) -> Result<SyntaxNode> {
    if !header && parse_at(source, state, ST_OPEN) {
        return parse_dictionary(source, state)
    }
    if parse_at(source, state, FUN_SELF) {
        let self_token = parse_current(source, state)
        state.index = state.index + 1u64
        return Result<SyntaxNode>.Ok(parse_leaf(self_token, SyntaxKind.Name))
    }
    if parse_at(source, state, ST_IF) {
        return parse_if(source, state)
    }
    if parse_at(source, state, "matchtype") {
        return parse_match_type(source, state)
    }
    if parse_at(source, state, MATCH_WORD) {
        return parse_match(source, state)
    }
    let token = parse_current(source, state)
    match token.kind {
        TokenKind.StringStart => {
            return parse_interpolated_string(source, state)
        }
        _ => {}
    }
    if parse_at(source, state, PARSE_OPEN_PAREN) {
        let checkpoint = state.checkpoint()
        match parse_closure(source, state) {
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
    if parse_take(source, state, PARSE_OPEN_PAREN) {
        if parse_take(source, state, PARSE_CLOSE_PAREN) {
            let unit_node = parse_wrapper(source, state, SyntaxKind.Unit)
            parse_finish_span(source, state, unit_node, token.span.start)
            return Result<SyntaxNode>.Ok(unit_node)
        }
        let inner = parse_expression(source, state, 1u64)?
        if parse_take(source, state, PARSE_COMMA) {
            let tuple = parse_wrapper(source, state, SyntaxKind.Tuple)
            tuple.children.append(inner)
            if !parse_at(source, state, PARSE_CLOSE_PAREN) {
                do {
                    let element = parse_expression(source, state, 1u64)?
                    tuple.children.append(element)
                } while (parse_take(source, state, PARSE_COMMA) &&
                    !parse_at(source, state, PARSE_CLOSE_PAREN))
            }
            parse_expect(source, state, PARSE_CLOSE_PAREN)?
            parse_finish_span(source, state, tuple, token.span.start)
            return Result<SyntaxNode>.Ok(tuple)
        }
        parse_expect(source, state, PARSE_CLOSE_PAREN)?
        let group = parse_wrapper(source, state, SyntaxKind.Group)
        group.children.append(inner)
        parse_finish_span(source, state, group, token.span.start)
        return Result<SyntaxNode>.Ok(group)
    }
    if parse_take(source, state, PARSE_OPEN_BRACKET) {
        let array = parse_wrapper(source, state, SyntaxKind.Array)
        if !parse_at(source, state, PARSE_CLOSE_BRACKET) {
            do {
                let element = parse_expression(source, state, 1u64)?
                array.children.append(element)
            } while (parse_take(source, state, PARSE_COMMA) &&
                !parse_at(source, state, PARSE_CLOSE_BRACKET))
        }
        parse_expect(source, state, PARSE_CLOSE_BRACKET)?
        parse_finish_span(source, state, array, token.span.start)
        return Result<SyntaxNode>.Ok(array)
    }
    if !header && parse_identifier(source, state) {
        let checkpoint = state.checkpoint()
        match parse_record(source, state) {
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
    var kind = SyntaxKind.Literal
    var accepted = false
    match token.kind {
        TokenKind.Identifier => {
            kind = SyntaxKind.Name
            accepted = true
        }
        TokenKind.Integer => {
            kind = SyntaxKind.Integer
            accepted = true
        }
        TokenKind.Float => {
            kind = SyntaxKind.Float
            accepted = true
        }
        TokenKind.String => {
            kind = SyntaxKind.String
            accepted = true
        }
        TokenKind.Byte => {
            kind = SyntaxKind.Byte
            accepted = true
        }
        TokenKind.Symbol => {
            kind = SyntaxKind.Symbol
            accepted = true
        }
        _ => {}
    }
    if (parse_at(source, state, PARSE_TRUE)
        || parse_at(source, state, PARSE_FALSE)
        || parse_at(source, state, PARSE_NULL)) {
        accepted = true
    }
    if !accepted || state.half_close {
        parse_fail_message(source, state, EXPECT_EXPRESSION)
        return Result<SyntaxNode>.Err(state.error_status())
    }
    state.index = state.index + 1u64
    let node = parse_leaf(token, kind)
    match kind {
        SyntaxKind.Symbol => {
            // Keep source spelling; later constant construction decodes the child.
            node.children.append(parse_leaf(token, SyntaxKind.String))
        }
        _ => {}
    }
    return Result<SyntaxNode>.Ok(node)
}

func parse_prefix(source: SourceFile, var state: ParseState, header: bool) -> Result<SyntaxNode> {
    var index = 0u64
    while index < len(PARSE_PREFIXES) {
        if parse_at(source, state, PARSE_PREFIXES[index]) {
            if !parse_enter(source, state) {
                return Result<SyntaxNode>.Err(state.error_status())
            }
            let operation = parse_current(source, state)
            state.index = state.index + 1u64
            let operand_result = parse_prefix(source, state, header)
            state.depth = state.depth - 1u64
            let operand = operand_result?
            let node = parse_leaf(operation, SyntaxKind.Unary)
            node.children.append(operand)
            node.span.byte_length = (operand.span.start.offset
                + operand.span.byte_length - node.span.start.offset)
            return Result<SyntaxNode>.Ok(node)
        }
        index = index + 1u64
    }
    return parse_postfix(source, state, header)
}

// Increasing the right threshold makes equal-precedence operators left
// associative. Each successful iteration replaces a counted local holder;
// the new node's membership already retains the previous left subtree.
func parse_expression(source: SourceFile, var state: ParseState,
    minimum: u64) -> Result<SyntaxNode> {
    return parse_expression_context(source, state, minimum, false)
}

// Header parsing leaves a following brace for the control-flow body.
// The wrapper owns the depth balance. The fold may propagate with ? freely.
func parse_expression_context(source: SourceFile, var state: ParseState,
    minimum: u64, header: bool) -> Result<SyntaxNode> {
    if !parse_enter(source, state) {
        return Result<SyntaxNode>.Err(state.error_status())
    }
    let result = parse_expression_body(source, state, minimum, header)
    state.depth = state.depth - 1u64
    return result
}

func parse_expression_body(source: SourceFile, var state: ParseState,
    minimum: u64, header: bool) -> Result<SyntaxNode> {
    var left = parse_prefix(source, state, header)?
    while state.code == 0u32 && !state.half_close {
        let operation = parse_current(source, state)
        let precedence = operation.binary_precedence()
        if precedence < minimum {
            return Result<SyntaxNode>.Ok(left)
        }
        state.index = state.index + 1u64
        let right = parse_expression_context(source, state, precedence + 1u64, header)?
        let node = parse_leaf(operation, SyntaxKind.Binary)
        node.span.start = copy left.span.start
        node.span.byte_length = (right.span.start.offset
            + right.span.byte_length - node.span.start.offset)
        node.children.append(left)
        node.children.append(right)
        left = node
    }
    return Result<SyntaxNode>.Ok(left)
}
