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
    // Independent buffers for one scan. NFC reads scalars while growing both outputs.
    scalars: [u32],
    decomposed: [u32],
    normalized: [u32],
    code: u32,
    error_position: Position,
    message: [u8],

    func position(const self: LexState) -> Position {
        return Position {offset: self.offset, line: self.line, column: self.column}
    }

    func current_mode(const self: LexState) -> u8 {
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

class SourceFile {
    // The lexer supplies a byte offset in the source, including end of input.
    func starts_with_at(self, start: u64, const spelling: [u8]) -> bool {
        if len(spelling) > len(self.bytes) - start {
            return false
        }
        var index = 0u64
        while index < len(spelling) {
            if self.bytes[start + index] != spelling[index] {
                return false
            }
            index = index + 1u64
        }
        return true
    }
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

func lex_publish(source: SourceFile, const state: LexState, kind: TokenKind,
    start: Position, has_value: bool, suffix_offset: u64, suffix_length: u64) {
    let span = Span {start: start, byte_length: state.offset - start.offset}
    let token = Token(source, kind, span, suffix_offset, suffix_length,
        has_value, state.value)
}
