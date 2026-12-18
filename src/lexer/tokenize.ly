package compiler
import "common"

// Ordinary delimiter bytes serve as modes. These two values are outside that
// set: expression mode suppresses newlines; text mode consumes string segments.
const INTERPOLATION: u8 = 73u8
const STRING_TEXT: u8 = 83u8
const INTERPOLATION_OPEN: [u8] = "{"
const LINE_COMMENT: [u8] = "//"
const STRING_OPEN: [u8] = "f\""
const UNTERMINATED_INTERPOLATION: [u8] = "Unterminated interpolated string."
const UNTERMINATED_EXPRESSION: [u8] = "Unterminated interpolated string."
const NEWLINE_IN_STRING: [u8] = "Newline in interpolated string."
const UNESCAPED_BRACE: [u8] = "Invalid interpolated string text."
const UNEXPECTED_CHARACTER: [u8] = "Unexpected source character U+"
const PERIOD: [u8] = "."

func lex_top(var state: LexState) -> u8 {
    if len(state.modes) == 0u64 {
        return 0u8
    }
    return state.modes[len(state.modes) - 1u64]
}

func lex_pop(var state: LexState) {
    state.modes.truncate(len(state.modes) - 1u64)
}

func lex_interpolated_text(source: SourceFile, var state: LexState) {
    let start = lex_position(state)
    state.value.truncate(0u64)
    while state.offset < len(source.bytes) {
        let scalar = lex_scalar(source, state)
        if ((scalar == 123u32 || scalar == 125u32) &&
            state.offset + 1u64 < len(source.bytes) && source.bytes[state.offset + 1u64] == scalar as u8) {
            lex_advance(source, state)
            lex_literal_scalar(source, state)
        } else if scalar == 34u32 || lex_at(source, state, INTERPOLATION_OPEN) {
            if state.offset != start.offset {
                lex_publish(source, state, TokenKind.StringText, start, true, 0u64, 0u64)
            }
            let delimiter = lex_position(state)
            state.value.truncate(0u64)
            lex_advance(source, state)
            if scalar == 34u32 {
                lex_pop(state)
                lex_publish(source, state, TokenKind.StringEnd, delimiter, false, 0u64, 0u64)
            } else {
                state.modes.push(INTERPOLATION)
                lex_publish(source, state, TokenKind.InterpStart, delimiter, false, 0u64, 0u64)
            }
            return
        } else if scalar == 10u32 || scalar == 13u32 {
            lex_fail(state, 104u32, lex_position(state), NEWLINE_IN_STRING)
            return
        } else if scalar == 125u32 {
            lex_fail(state, 104u32, lex_position(state), UNESCAPED_BRACE)
            return
        } else if scalar == 92u32 {
            lex_escape(source, state, true)
            if state.code != 0u32 {
                return
            }
        } else {
            lex_literal_scalar(source, state)
        }
    }
    lex_fail(state, 104u32, lex_position(state), UNTERMINATED_INTERPOLATION)
}

func lex_punctuation_length(source: SourceFile, var state: LexState, scalar: u32) -> u64 {
    var index = 0u64
    while index < len(PUNCTUATION) {
        if lex_at(source, state, PUNCTUATION[index]) {
            let count = len(PUNCTUATION[index])
            // !as must not consume the beginning of a longer identifier.
            if (scalar != 33u32 || count != 3u64 || source.bytes[state.offset + 1u64] != 97u8 ||
                state.offset + count == len(source.bytes) ||
                !lex_identifier_continue(decode(source.bytes, state.offset + count).value)) {
                return count
            }
        }
        index = index + 1u64
    }
    return 0u64
}

// Return whether the last published token was a dot. Trivia preserves it.
func lex_next(source: SourceFile, var state: LexState, previous_dot: bool,
    var scalars: [u32], var decomposed: [u32], var normalized: [u32]) -> bool {
    state.value.truncate(0u64)
    let top = lex_top(state)
    if top == STRING_TEXT {
        lex_interpolated_text(source, state)
        return false
    }
    let start = lex_position(state)
    let scalar = lex_scalar(source, state)
    if scalar == 32u32 || scalar == 9u32 {
        lex_advance(source, state)
        return previous_dot
    }
    if scalar == 10u32 || scalar == 13u32 {
        lex_advance(source, state)
        if top == 40u8 || top == 91u8 || top == INTERPOLATION {
            return previous_dot
        }
        lex_publish(source, state, TokenKind.Newline, start, false, 0u64, 0u64)
        return false
    }
    if lex_at(source, state, LINE_COMMENT) {
        while (state.offset < len(source.bytes) && source.bytes[state.offset] != 10u8 &&
            source.bytes[state.offset] != 13u8) {
            lex_advance(source, state)
        }
        return previous_dot
    }
    if lex_at(source, state, TRIPLE_QUOTE) {
        lex_raw(source, state)
    } else if lex_at(source, state, STRING_OPEN) {
        lex_advance(source, state)
        if lex_at(source, state, TRIPLE_QUOTE) {
            lex_fail(state, 104u32, start, TRIPLE_INTERPOLATION)
            return false
        }
        lex_advance(source, state)
        state.modes.push(STRING_TEXT)
        lex_publish(source, state, TokenKind.StringStart, start, false, 0u64, 0u64)
    } else if scalar == 34u32 || scalar == 39u32 {
        lex_literal(source, state)
    } else if scalar == 96u32 {
        lex_symbol(source, state)
    } else if lex_identifier_start(scalar) {
        lex_word(source, state, scalars, decomposed, normalized)
    } else if scalar >= 48u32 && scalar <= 57u32 {
        lex_number(source, state, previous_dot)
    } else if scalar == 58u32 && top == INTERPOLATION {
        lex_options(source, state)
    } else if scalar == 125u32 && lex_top(state) == INTERPOLATION {
        lex_advance(source, state)
        lex_pop(state)
        lex_publish(source, state, TokenKind.InterpEnd, start, false, 0u64, 0u64)
    } else {
        let count = lex_punctuation_length(source, state, scalar)
        if count == 0u64 {
            lex_fail(state, 103u32, start, UNEXPECTED_CHARACTER)
            append_scalar(state.message, scalar)
            append_text(state.message, PERIOD)
            return false
        }
        var consumed = 0u64
        while consumed < count {
            lex_advance(source, state)
            consumed = consumed + 1u64
        }
        lex_publish(source, state, TokenKind.Punctuation, start, false, 0u64, 0u64)
        if scalar == 40u32 || scalar == 91u32 || scalar == 123u32 {
            state.modes.push(scalar as u8)
        } else if ((scalar == 41u32 && top == 40u8) ||
            (scalar == 93u32 && top == 91u8) ||
            (scalar == 125u32 && top == 123u8)) {
            lex_pop(state)
        }
        return scalar == 46u32 && count == 1u64
    }
    return false
}

// All cursor movement goes through lex_advance. Tokens never own a second copy
// of source spelling; only literal payloads have independent byte storage.
func tokenize(source: SourceFile) -> LexResult {
    clear_tokens(source)
    var state = LexState {
        offset: 0u64, line: 1u64, column: 1u64,
        modes: [], value: [], code: 0u32,
        error_position: Position {offset: 0u64, line: 1u64, column: 1u64},
        message: []
    }
    // Separate storage roots allow normalize_nfc to borrow the input while
    // mutating the other two buffers. All three are reused across identifiers.
    var scalars: [u32] = []
    var decomposed: [u32] = []
    var normalized: [u32] = []
    var previous_dot = false
    while state.offset < len(source.bytes) && state.code == 0u32 {
        previous_dot = lex_next(source, state, previous_dot, scalars, decomposed, normalized)
    }
    if state.code == 0u32 && len(state.modes) != 0u64 {
        var index = len(state.modes)
        while index != 0u64 && state.code == 0u32 {
            index = index - 1u64
            if state.modes[index] == INTERPOLATION {
                lex_fail(state, 104u32, lex_position(state), UNTERMINATED_EXPRESSION)
            } else if state.modes[index] == STRING_TEXT {
                lex_fail(state, 104u32, lex_position(state), UNTERMINATED_INTERPOLATION)
            }
        }
    }
    if state.code == 0u32 {
        state.value.truncate(0u64)
        lex_publish(source, state, TokenKind.End, lex_position(state), false, 0u64, 0u64)
    }
    return LexResult {
        code: state.code,
        position: state.error_position,
        message: copy state.message
    }
}

const TRIPLE_INTERPOLATION: [u8] = "Triple interpolated strings are not supported."

// Options are ASCII. Zero is not an option byte, so it also marks EOF.
func option_byte(source: SourceFile, const state: LexState) -> u8 {
    if state.offset == len(source.bytes) {
        return 0u8
    }
    return source.bytes[state.offset]
}

// Consume a positive decimal without computing its value: bounds are semantic.
func option_decimal(source: SourceFile, var state: LexState) -> bool {
    var digit = option_byte(source, state)
    if digit < 49u8 || digit > 57u8 {
        return false
    }
    do {
        lex_advance(source, state)
        digit = option_byte(source, state)
    } while digit >= 48u8 && digit <= 57u8
    return true
}

const BAD_OPTIONS: [u8] = "Malformed interpolation format options."

// Only the outer interpolation mode enters here. Leave the closing brace
// for lex_next so an inner f-string resumes its own text mode as usual.
func lex_options(source: SourceFile, var state: LexState) {
    let start = lex_position(state)
    lex_advance(source, state)
    // Alignment < or >, sign + or space, zero, width, then .precision.
    let alignment = option_byte(source, state)
    if alignment == 60u8 || alignment == 62u8 {
        lex_advance(source, state)
    }
    let sign = option_byte(source, state)
    if sign == 43u8 || sign == 32u8 {
        lex_advance(source, state)
    }
    if option_byte(source, state) == 48u8 {
        lex_advance(source, state)
    }
    let _ = option_decimal(source, state)
    if option_byte(source, state) == 46u8 {
        lex_advance(source, state)
        if option_byte(source, state) == 48u8 {
            lex_advance(source, state)
        } else if !option_decimal(source, state) {
            lex_fail(state, 104u32, start, BAD_OPTIONS)
            return
        }
    }
    // Presentation: s d x X o b f e g.
    let kind = option_byte(source, state)
    if (kind == 115u8 || kind == 100u8 || kind == 120u8 || kind == 88u8 ||
        kind == 111u8 || kind == 98u8 || kind == 102u8 || kind == 101u8 || kind == 103u8) {
        lex_advance(source, state)
    }
    if state.offset == start.offset + 1u64 || option_byte(source, state) != 125u8 {
        lex_fail(state, 104u32, start, BAD_OPTIONS)
        return
    }
    lex_publish(source, state, TokenKind.FormatOptions, start, false, 0u64, 0u64)
}
