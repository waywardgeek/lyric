package compiler
import "common"

// Record and dictionary members accept a comma or a statement separator.
// Separators here divide members; they do not discard expression results.
func parse_member_separator(source: SourceFile, var state: ParseState) -> bool {
    if parse_at(source, state, PARSE_COMMA) {
        parse_take(source, state, PARSE_COMMA)
        parse_skip_separators(source, state)
        return true
    }
    if (parse_at(source, state, PARSE_NEWLINE)
        || parse_at(source, state, DECL_SEMICOLON)) {
        parse_skip_separators(source, state)
        return true
    }
    return false
}

// A failed dictionary owns only newly constructed drafts. Counted locals and
// child memberships release them without an allocation ledger or arena sweep.
func parse_dictionary(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_position(source, state)
    let result = parse_wrapper(source, state, SyntaxKind.Dictionary)
    parse_take(source, state, ST_OPEN)
    parse_skip_separators(source, state)
    if !parse_at(source, state, ST_CLOSE) {
        do {
            let key = parse_expression(source, state, 1u64)?
            parse_expect(source, state, PARSE_COLON)?
            let value = parse_expression(source, state, 1u64)?
            let entry = parse_wrapper(source, state, SyntaxKind.Entry)
            parse_finish_span(source, state, entry, key.span.start)
            entry.children.append(key)
            entry.children.append(value)
            result.children.append(entry)
        } while (parse_member_separator(source, state) &&
            !parse_at(source, state, ST_CLOSE))
    }
    parse_expect(source, state, ST_CLOSE)?
    parse_finish_span(source, state, result, start)
    return Result<SyntaxNode>.Ok(result)
}

// The caller checkpoints this entire alternative. No existing expression is
// attached until the type and all fields have been accepted.
func parse_record(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let start = parse_position(source, state)
    let result = parse_wrapper(source, state, SyntaxKind.Record)
    let name = parse_named_type(source, state)?
    parse_expect(source, state, ST_OPEN)?
    result.children.append(name)
    parse_skip_separators(source, state)
    if !parse_at(source, state, ST_CLOSE) {
        do {
            let field_token = parse_current(source, state)
            parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
            let field = parse_leaf(field_token, SyntaxKind.FieldValue)
            parse_expect(source, state, PARSE_COLON)?
            let value = parse_expression(source, state, 1u64)?
            parse_finish_span(source, state, field, field_token.span.start)
            field.children.append(value)
            result.children.append(field)
        } while (parse_member_separator(source, state) &&
            !parse_at(source, state, ST_CLOSE))
    }
    parse_expect(source, state, ST_CLOSE)?
    parse_finish_span(source, state, result, start)
    return Result<SyntaxNode>.Ok(result)
}
