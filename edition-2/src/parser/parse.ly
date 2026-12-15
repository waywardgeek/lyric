package compiler
import "common"

const PARSE_NEWLINE: [u8] = "\n"

// Publish only a complete successful tree. The source remains live throughout
// parsing and all byte-span resolution; nodes do not retain source storage.
func parse_syntax(source: SourceFile, expression: bool) -> ParseResult {
    return parse_input(source, expression, false)
}

func parse_input(source: SourceFile, expression: bool, checking: bool) -> ParseResult {
    let old_root: SyntaxNode? = source.syntax_root.get_child()
    if old_root != null {
        source.syntax_root.remove(old_root!)
    }
    let position = Position { offset: 0u64, line: 1u64, column: 1u64 }
    var state = ParseState {
        checking: checking,
        recovering_field: false,
        index: 0u64,
        half_close: false,
        depth: 0u64,
        code: 0u32,
        error_position: copy position,
        message: [],
    }
    var root: SyntaxNode? = null
    while parse_take(source, state, PARSE_NEWLINE) {
    }
    if expression {
        match parse_expression(source, state, 1u64) {
            Ok(node) => {
                root = node
            }
            Err(status) => {}
        }
    } else {
        match parse_file(source, state) {
            Ok(node) => {
                root = node
            }
            Err(status) => {}
        }
    }
    while parse_take(source, state, PARSE_NEWLINE) {
    }
    var at_end = false
    let token = parse_current(source, state)
    match token.kind {
        TokenKind.End => {
            at_end = !state.half_close
        }
        _ => {}
    }
    if !at_end {
        parse_fail(source, state)
    }
    if state.code == 0u32 && root != null {
        if expression {
            let wrapper = syntax_wrap_child(SyntaxKind.Expression, root!)
            source.syntax_root.insert(wrapper)
        } else {
            source.syntax_root.insert(root!)
        }
    }
    return ParseResult {
        code: state.code,
        position: copy state.error_position,
        message: copy state.message,
    }
}
