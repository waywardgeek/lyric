package compiler
import "common"

// Value-like state for one lexical operation. Modes describe delimiters, not
// model objects. Literal and normalization buffers are reused between tokens.
struct LexState {
    offset: u64,
    line: u64,
    column: u64,
    modes: [u8],
    value: [u8],
    code: u32,
    error_position: Position,
    message: [u8],

    func position(self) -> Position {
        return Position {offset: self.offset, line: self.line, column: self.column}
    }

    func current_mode(self) -> u8 {
        if len(self.modes) == 0u64 {
            return 0u8
        }
        return self.modes[len(self.modes) - 1u64]
    }

    func pop_mode(self) {
        self.modes.truncate(len(self.modes) - 1u64)
    }

    // First failure wins; callers stop scanning once code is nonzero.
    func fail(self, code: u32, position: Position,
        const message: [u8]) {
        if self.code == 0u32 {
            self.code = code
            self.error_position = position
            self.message = copy message
        }
    }
}

// Source validation precedes tokenization, so a scalar always decodes here.
// A CRLF is one logical newline but spans both original bytes.
func lex_advance(source: SourceFile, var state: LexState) {
    let scalar = decode(source.bytes, state.offset)
    state.offset = state.offset + scalar.width
    if scalar.value == 13u32 {
        state.offset = state.offset + 1u64
        state.line = state.line + 1u64
        state.column = 1u64
    } else if scalar.value == 10u32 {
        state.line = state.line + 1u64
        state.column = 1u64

    } else {
        state.column = state.column + 1u64
    }
}

func lex_at(source: SourceFile, var state: LexState, const spelling: [u8]) -> bool {
    if len(spelling) > len(source.bytes) - state.offset {
        return false
    }
    var index = 0u64
    while index < len(spelling) {
        if source.bytes[state.offset + index] != spelling[index] {
            return false
        }
        index = index + 1u64
    }
    return true
}

func lex_spells(source: SourceFile, start: u64, length: u64,
    const spelling: [u8]) -> bool {
    if length != len(spelling) {
        return false
    }
    var index = 0u64
    while index < length {
        if source.bytes[start + index] != spelling[index] {
            return false
        }
        index = index + 1u64
    }
    return true
}

func lex_identifier_start(value: u32) -> bool {
    return value == 95u32 || xid_start(value)
}
func lex_identifier_continue(value: u32) -> bool {
    return value == 95u32 || xid_continue(value)
}
func lex_digit(value: u8) -> bool {
    return value >= 48u8 && value <= 57u8
}

func lex_publish(source: SourceFile, var state: LexState, kind: TokenKind,
    start: Position, has_value: bool, suffix_offset: u64, suffix_length: u64) {
    let span = Span {start: start, byte_length: state.offset - start.offset}
    let token = Token(source, kind, span, suffix_offset, suffix_length,
        has_value, state.value)
}
