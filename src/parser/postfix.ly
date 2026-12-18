package compiler
import "common"

const PARSE_LESS: [u8] = "<"
const PARSE_COMMA: [u8] = ","
const PARSE_DOT: [u8] = "."

// Structural wrappers have no spelling. Start with an empty span; the enclosing
// production finishes its full span once its closing syntax has been consumed.
func parse_wrapper(source: SourceFile, var state: ParseState,
    kind: SyntaxKind) -> SyntaxNode {
    return parse_wrapper_at(state.position(source), kind)
}

// Reuse the opening position when the cursor has advanced into the production.
func parse_wrapper_at(position: Position, kind: SyntaxKind) -> SyntaxNode {
    let span = Span { start: position, byte_length: 0u64 }
    return SyntaxNode(kind, span, 0u64, 0u64, false)
}

func parse_identifier(source: SourceFile, var state: ParseState) -> bool {
    if state.half_close || state.code != 0u32 {
        return false
    }
    let token = state.current(source)
    match token.kind {
        TokenKind.Identifier => {
            return true
        }
        _ => {
            return false
        }
    }
}

// Required type arguments build a detached draft. The caller decides whether
// this draft belongs to a committed type or a speculative expression suffix.
func parse_type_arguments(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = state.position(source)
    parse_expect(source, state, PARSE_LESS)?
    let arguments = parse_wrapper_at(start, SyntaxKind.TypeArguments)
    do {
        let argument = parse_binding_argument(source, state)?
        arguments.children.append(argument)
    } while parse_take(source, state, PARSE_COMMA)
    if !parse_type_close(source, state) {
        return Result<SyntaxNode>.Err(state.error_status())
    }
    parse_finish_span(source, state, arguments, start)
    return Result<SyntaxNode>.Ok(arguments)
}

// Consume the whole .identifier or leave the dot for the postfix parser.
func parse_take_member(source: SourceFile, var state: ParseState) -> Token? {
    if state.code != 0u32 || !state.at(source, PARSE_DOT) {
        return null
    }
    let member = source.tokens.get_at(state.index + 1u64)
    if !(member.kind is TokenKind.Identifier) {
        return null
    }
    state.index = state.index + 2u64
    return member
}

func parse_named_type(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = state.position(source)
    let token = state.current(source)
    parse_require_identifier(source, state, EXPECT_IDENTIFIER)?
    var result = parse_leaf(token, SyntaxKind.TypeName)
    do {
        let member = parse_take_member(source, state)
    } while member != null {
        let qualified = parse_leaf(member!, SyntaxKind.TypeMember)
        parse_finish_span(source, state, qualified, start)
        qualified.children.append(result)
        result = qualified
    }
    if state.at(source, PARSE_LESS) {
        var saved_arguments = state.checkpoint()
        match parse_type_arguments(source, state) {
            Ok(arguments) => {
                let application = parse_wrapper_at(start, SyntaxKind.TypeApplication)
                parse_finish_span(source, state, application, start)
                application.children.append(result)
                application.children.append(arguments)
                result = application
            }
            Err(status) => {
                if state.code == 203u32 {
                    return Result<SyntaxNode>.Err(status)
                }
                state.restore(saved_arguments)
            }
        }
    }
    return Result<SyntaxNode>.Ok(result)
}

// Failed generic recognition must not attach to the existing expression.
// Restoring the value checkpoint also restores a partially consumed >> token.
// Counted locals release the detached argument draft on failure.
func parse_expression_generics(source: SourceFile, var state: ParseState) -> Result<SyntaxNode?> {
    var saved = state.checkpoint()
    match parse_type_arguments(source, state) {
        Ok(arguments) => {
            if (state.at(source, PARSE_OPEN_PAREN)
                || state.at(source, PARSE_DOT)) {
                return Result<SyntaxNode?>.Ok(arguments)
            }
        }
        Err(status) => {
            if state.code == 203u32 {
                return Result<SyntaxNode?>.Err(status)
            }
        }
    }
    state.restore(saved)
    return Result<SyntaxNode?>.Ok(null)
}

func parse_postfix(source: SourceFile, var state: ParseState, header: bool) -> Result<SyntaxNode> {
    let start = state.position(source)
    let formatting = state.checking && state.at(source, "to_string")
    var expression = parse_primary(source, state, header)?
    while state.code == 0u32 {
        if state.at(source, PARSE_LESS) {
            let arguments = parse_expression_generics(source, state)?
            if arguments != null {
                let generic = parse_wrapper_at(start, SyntaxKind.Generic)
                parse_finish_span(source, state, generic, start)
                generic.children.append(expression)
                generic.children.append(arguments!)
                expression = generic
            }
        }
        if state.code != 0u32 {
            return Result<SyntaxNode>.Err(state.error_status())
        }
        if parse_take(source, state, PARSE_OPEN_PAREN) {
            let call = parse_wrapper_at(start, SyntaxKind.Call)
            call.children.append(expression)
            if !state.at(source, PARSE_CLOSE_PAREN) {
                var named_tail = false
                do {
                    // A label belongs to this call, not to the operand grammar.
                    let named = (parse_identifier(source, state) &&
                        state.followed_by(source, PARSE_COLON))
                    if named_tail && !named {
                        return Result<SyntaxNode>.Err(parse_failure(source, state))
                    }
                    let label = state.current(source)
                    if named {
                        named_tail = true
                        state.index = state.index + 2u64
                    }
                    let argument = if formatting && expression.kind is SyntaxKind.Name {
                        parse_format_operand(source, state, true)?
                    } else {
                        parse_argument(source, state)?
                    }
                    if named {
                        let input = parse_leaf(label, SyntaxKind.NamedArgument)
                        input.children.append(argument)
                        parse_finish_span(source, state, input, label.span.start)
                        call.children.append(input)
                    } else {
                        call.children.append(argument)
                    }
                } while (parse_take(source, state, PARSE_COMMA) &&
                    !state.at(source, PARSE_CLOSE_PAREN))
            }
            parse_expect(source, state, PARSE_CLOSE_PAREN)?
            expression = call
        } else if parse_take(source, state, PARSE_DOT) {
            let member = state.current(source)
            var accepted = parse_identifier(source, state)
            match member.kind {
                TokenKind.TupleIndex => {
                    accepted = true
                }
                _ => {}
            }
            if !accepted {
                return Result<SyntaxNode>.Err(parse_failure(source, state))
            }
            state.index = state.index + 1u64
            let access = parse_leaf(member, SyntaxKind.Member)
            access.children.append(expression)
            expression = access
        } else if (state.at(source, PARSE_BANG)
            || state.at(source, PARSE_QUESTION)) {
            let operation = state.current(source)
            state.index = state.index + 1u64
            let postfix = parse_leaf(operation, SyntaxKind.Postfix)
            postfix.children.append(expression)
            expression = postfix
        } else if (state.at(source, PARSE_AS)
            || state.at(source, PARSE_WRAP_AS)) {
            let operation = state.current(source)
            state.index = state.index + 1u64
            let target = parse_type(source, state, false)?
            let cast = parse_leaf(operation, SyntaxKind.Cast)
            cast.children.append(expression)
            cast.children.append(target)
            expression = cast
        } else if parse_take(source, state, PARSE_OPEN_BRACKET) {
            var lower: SyntaxNode? = null
            if !state.at(source, PARSE_COLON) {
                lower = parse_expression(source, state, 1u64)?
            }
            if parse_take(source, state, PARSE_COLON) {
                let slice = parse_wrapper_at(start, SyntaxKind.Slice)
                slice.children.append(expression)
                let low = parse_wrapper(source, state, SyntaxKind.LowerBound)
                if lower != null {
                    low.span = copy lower!.span
                    low.children.append(lower!)
                }
                slice.children.append(low)
                let high = parse_wrapper(source, state, SyntaxKind.UpperBound)
                if !state.at(source, PARSE_CLOSE_BRACKET) {
                    let upper = parse_expression(source, state, 1u64)?
                    high.span = copy upper.span
                    high.children.append(upper)
                }
                slice.children.append(high)
                expression = slice
            } else {
                let index = parse_wrapper_at(start, SyntaxKind.Index)
                index.children.append(expression)
                index.children.append(lower!)
                expression = index
            }
            parse_expect(source, state, PARSE_CLOSE_BRACKET)?
        } else if parse_take(source, state, PARSE_IS) {
            let name = parse_qualified_name(source, state)?
            let test = parse_wrapper_at(start, SyntaxKind.VariantTest)
            test.children.append(expression)
            test.children.append(name)
            expression = test
        } else {
            return Result<SyntaxNode>.Ok(expression)
        }
        parse_finish_span(source, state, expression, start)
    }
    return Result<SyntaxNode>.Ok(expression)
}

const PARSE_BANG: [u8] = "!"
const PARSE_QUESTION: [u8] = "?"
const PARSE_AS: [u8] = "as"
const PARSE_WRAP_AS: [u8] = "!as"
const PARSE_OPEN_BRACKET: [u8] = "["
const PARSE_CLOSE_BRACKET: [u8] = "]"
const PARSE_COLON: [u8] = ":"
const PARSE_IS: [u8] = "is"

// A variant's qualified name stops before a tuple selector. Leave that dot
// untouched so the enclosing postfix loop can consume it on the test result.
func parse_qualified_name(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = state.position(source)
    let token = state.current(source)
    parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
    var result = parse_leaf(token, SyntaxKind.Name)
    // Type arguments belong to the preceding component, which may itself
    // be qualified. Commit them only before a dot, not at the final name.
    do {
        if state.at(source, PARSE_LESS) {
            var before = state.checkpoint()
            let arguments = parse_expression_generics(source, state)?
            if arguments != null && state.at(source, PARSE_DOT) {
                let generic = parse_wrapper_at(start, SyntaxKind.Generic)
                parse_finish_span(source, state, generic, start)
                generic.children.append(result)
                generic.children.append(arguments!)
                result = generic
            } else {
                state.restore(before)
            }
        }
        let member = parse_take_member(source, state)
    } while member != null {
        let access = parse_leaf(member!, SyntaxKind.Member)
        parse_finish_span(source, state, access, start)
        access.children.append(result)
        result = access
    }
    return Result<SyntaxNode>.Ok(result)
}

// Foreign markers belong to the entire argument. Resolution decides whether
// the selected declaration permits one. A lone const remains an identifier.
func parse_argument(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let readonly = (state.at(source, "const") &&
        state.followed_by(source, "ref"))
    if !readonly && !state.at(source, "ref") {
        return parse_expression(source, state, 1u64)
    }
    let first = state.current(source)
    if readonly {
        state.index = state.index + 1u64
    }
    let marker = parse_leaf(state.current(source), SyntaxKind.Unary)
    state.index = state.index + 1u64
    let operand = parse_expression(source, state, 1u64)?
    marker.children.append(operand)
    let end = operand.span.start.offset + operand.span.byte_length
    marker.span.byte_length = end - marker.span.start.offset
    if !readonly {
        return Result<SyntaxNode>.Ok(marker)
    }
    let outer = parse_leaf(first, SyntaxKind.Unary)
    outer.children.append(marker)
    outer.span.byte_length = end - outer.span.start.offset
    return Result<SyntaxNode>.Ok(outer)
}
