package compiler
import "common"

// Value state for one parse. The source passed to each operation owns the token
// stream. Draft syntax nodes are counted locals, never an allocation ledger here.
// Node-producing parser operations return Result<SyntaxNode>. Ordinary callers
// propagate with ?. ParseState owns diagnostic position/message and sticky LYC203;
// propagated Status values carry only the corresponding recovery category.
// Only recovery boundaries inspect errors; depth wrappers balance before returning.
struct ParseState {
    checking: bool,
    recovering_field: bool,
    index: u64,
    half_close: bool,
    depth: u64,
    code: u32,
    error_position: Position,
    message: [u8],

    func checkpoint(self) -> ParseCheckpoint {
        return ParseCheckpoint {
            index: self.index,
            half_close: self.half_close,
            code: self.code,
            error_position: copy self.error_position,
            message: copy self.message,
        }
    }

    // Resource exhaustion must never become an ordinary failed grammar choice.
    func restore(self, var saved: ParseCheckpoint) {
        if self.code != 203u32 {
            self.index = saved.index
            self.half_close = saved.half_close
            self.code = saved.code
            self.error_position = copy saved.error_position
            self.message = copy saved.message
        }
    }

    // Detailed diagnostics stay in ParseState, including their checkpoint semantics.
    // The propagated status carries only the recovery category, never a second message.
    func error_status(self) -> Status {
        if self.code == 203u32 {
            return Status.error(StatusCode.ResourceExhausted, "")
        }
        return Status.error(StatusCode.InvalidArgument, "")
    }
}

// A checkpoint restores recognition state, not tree structure. Alternatives
// must not attach drafts to a preexisting tree before committing their choice.
struct ParseCheckpoint {
    index: u64,
    half_close: bool,
    code: u32,
    error_position: Position,
    message: [u8],
}

const PARSE_RESOURCE_MESSAGE: [u8] = "Parser nesting limit exceeded."
const PARSE_UNEXPECTED_MESSAGE: [u8] = "Unexpected syntax."
const PARSE_CLOSE: [u8] = ">"
const PARSE_DOUBLE_CLOSE: [u8] = ">>"

class Token {
    // Imports and literal patterns exclude raw triples. The lexer assigns
    // both spellings the same kind, and the shortest ordinary string is "".
    func is_ordinary_string(self) -> bool {
        if !(self.kind is TokenKind.String) {
            return false
        }
        if self.span.byte_length < 3u64 {
            return true
        }
        let start = self.span.start.offset
        let bytes = self.source.parent!.bytes
        return (bytes[start] != 34u8 || bytes[start + 1u64] != 34u8
            || bytes[start + 2u64] != 34u8)
    }
}

func parse_current(source: SourceFile, var state: ParseState) -> Token {
    return source.tokens.get_at(state.index)
}

func parse_position(source: SourceFile, var state: ParseState) -> Position {
    let token = parse_current(source, state)
    var position = copy token.span.start
    if state.half_close {
        position.offset = position.offset + 1u64
        position.column = position.column + 1u64
    }
    return position
}

// The caller has matched one contextual word. Inspect its successor without
// consuming the word or changing diagnostics when it is an ordinary name.
func parse_followed_by(source: SourceFile, var state: ParseState, const word: [u8]) -> bool {
    return !state.half_close && source.token_matches(state.index + 1u64, word)
}

func parse_at(source: SourceFile, var state: ParseState,
    const spelling: [u8]) -> bool {
    return !state.half_close && source.token_matches(state.index, spelling)
}

class SourceFile {
    // Match a physical token without allocating a spelling. The parser
    // decides whether a partly consumed >> permits a whole-token match.
    func token_matches(self, index: u64, const spelling: [u8]) -> bool {
        let token = self.tokens.get_at(index)
        // Newline category normalizes LF and CRLF without changing source spans.
        if len(spelling) == 1u64 && spelling[0u64] == 10u8 {
            match token.kind {
                TokenKind.Newline => {
                    return true
                }
                _ => {
                    return false
                }
            }
        }
        if token.span.byte_length != len(spelling) {
            return false
        }
        var offset = 0u64
        while offset < len(spelling) {
            if self.bytes[token.span.start.offset + offset] != spelling[offset] {
                return false
            }
            offset = offset + 1u64
        }
        return true
    }
}

func parse_fail(source: SourceFile, var state: ParseState) {
    if state.code == 0u32 {
        state.error_position = parse_position(source, state)
        state.code = 201u32
        state.message = copy PARSE_UNEXPECTED_MESSAGE
    }
}

func parse_take(source: SourceFile, var state: ParseState,
    const spelling: [u8]) -> bool {
    if state.code != 0u32 || !parse_at(source, state, spelling) {
        return false
    }
    state.index = state.index + 1u64
    return true
}

// Only type syntax can split >>. The lexer token remains unchanged, allowing a
// failed generic alternative to restore the same token as a shift operator.
func parse_type_close(source: SourceFile, var state: ParseState) -> bool {
    if state.code != 0u32 {
        return false
    }
    if state.half_close {
        state.half_close = false
        state.index = state.index + 1u64
        return true
    }
    if parse_take(source, state, PARSE_CLOSE) {
        return true
    }
    if parse_at(source, state, PARSE_DOUBLE_CLOSE) {
        state.half_close = true
        return true
    }
    parse_fail(source, state)
    return false
}

// Recursive grammar entries balance this with a decrement on every exit.
// Flat operator chains use loops and do not consume one depth slot per term.
func parse_enter(source: SourceFile, var state: ParseState) -> bool {
    if state.code != 0u32 {
        return false
    }
    if state.depth >= 128u64 {
        state.error_position = parse_position(source, state)
        state.code = 203u32
        state.message = copy PARSE_RESOURCE_MESSAGE
        return false
    }
    state.depth = state.depth + 1u64
    return true
}

func parse_is_end(source: SourceFile, var state: ParseState) -> bool {
    if state.half_close {
        return false
    }
    let token = parse_current(source, state)
    match token.kind {
        TokenKind.End => {
            return true
        }
        _ => {
            return false
        }
    }
}

const EXPECT_EXPRESSION: [u8] = "Expected an expression."
const EXPECT_IDENTIFIER: [u8] = "Expected an identifier."
const EXPECT_BLOCK_CLOSE: [u8] = "Expected '}'."

func parse_fail_message(source: SourceFile, var state: ParseState, const message: [u8]) {
    if state.code == 0u32 {
        parse_fail(source, state)
        state.message = copy message
    }
}

// Finish a production from its captured start, independently of its text anchor.
// The cursor points at the next token, whose leading whitespace is not part of
// this production. A split >> has consumed only the first closing byte.
func parse_finish_span(source: SourceFile, var state: ParseState,
    node: SyntaxNode, start: Position) {
    var end = start.offset
    if state.half_close {
        end = parse_current(source, state).span.start.offset + 1u64
    } else if state.index > 0u64 {
        let previous = source.tokens.get_at(state.index - 1u64)
        let previous_end = previous.span.start.offset + previous.span.byte_length
        if previous_end > end {
            end = previous_end
        }
    }
    node.span.start = copy start
    node.span.byte_length = end - start.offset
}

// Require and consume one identifier. Refusal leaves the cursor unchanged and
// records the caller's existing diagnostic; lookahead still uses the predicate.
func parse_require_identifier(source: SourceFile, var state: ParseState,
    const message: [u8]) -> Result<unit> {
    if !parse_identifier(source, state) {
        parse_fail_message(source, state, message)
        return Result<unit>.Err(state.error_status())
    }
    state.index = state.index + 1u64
    return Result<unit>.Ok(())
}

// Record the ordinary syntax failure and return its recovery status together.
// parse_fail preserves an earlier diagnostic, including a sticky depth failure;
// parse_error therefore retains the authoritative recovery category as well.
func parse_failure(source: SourceFile, var state: ParseState) -> Status {
    parse_fail(source, state)
    return state.error_status()
}
