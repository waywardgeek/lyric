package compiler
import "common"

const KEYWORDS: [[u8]] = [
    "func", "class", "struct", "enum", "interface", "relation", "destructor",
    "import", "impl", "as", "is", "type", "typeof", "where", "owns", "refs", "ref", "self",
    "from", "true", "false", "null", "pub", "let", "var", "if", "else", "for",
    "in", "do", "while", "match", "matchtype", "return", "break", "continue", "copy", "yield", "extends",
]
const SUFFIXES: [[u8]] = [
    "u16", "u32", "u64", "i16", "i32", "i64", "f32", "f64", "u8", "i8",
]
// Longest match first. !as additionally requires an identifier boundary.
const PUNCTUATION: [[u8]] = [
    "!+=", "!-=", "!*=", "<->", "!as", "=>", "->", "!+", "!-", "!*",
    "==", "!=", "<=", ">=", "&&", "||", "<<", ">>", "+=", "-=", "*=", "/=",
    "+", "-", "*", "/", "%", "&", "|", "^", "!", "~", "<", ">",
    "=", ".", ",", ";", ":", "?", "(", ")", "[", "]", "{", "}",
]
const NUMBER_ERROR: [u8] = "Malformed numeric literal."
const NFC_PREFIX: [u8] = "Identifier is not NFC; use "

// Encode an already validated Unicode scalar. This is also used by escapes;
// unlike append_scalar in output, it writes UTF-8 bytes, not U+XXXX notation.
func lex_utf8(var output: [u8], scalar: u32) {
    if scalar < 128u32 {
        output.push(scalar as u8)
    } else if scalar < 2048u32 {
        output.push((192u32 | (scalar >> 6u32)) as u8)
        output.push((128u32 | (scalar & 63u32)) as u8)
    } else if scalar < 65536u32 {
        output.push((224u32 | (scalar >> 12u32)) as u8)
        output.push((128u32 | ((scalar >> 6u32) & 63u32)) as u8)
        output.push((128u32 | (scalar & 63u32)) as u8)
    } else {
        output.push((240u32 | (scalar >> 18u32)) as u8)
        output.push((128u32 | ((scalar >> 12u32) & 63u32)) as u8)
        output.push((128u32 | ((scalar >> 6u32) & 63u32)) as u8)
        output.push((128u32 | (scalar & 63u32)) as u8)
    }
}

func lex_word(source: SourceFile, var state: LexState) {
    let start = state.position()
    state.scalars.truncate(0u64)
    do {
        let scalar = lex_scalar(source, state)
    } while state.offset < len(source.bytes) && lex_identifier_continue(scalar) {
        state.scalars.push(scalar)
        lex_advance(source, state)
    }
    // In validated UTF-8, one byte per scalar proves the entire word is ASCII.
    // Otherwise normalize the whole word: a mark can compose with an ASCII base.
    let length = state.offset - start.offset
    if length != len(state.scalars) {
        normalize_nfc(state.scalars, state.decomposed, state.normalized)
        var same = len(state.scalars) == len(state.normalized)
        var index = 0u64
        while same && index < len(state.scalars) {
            same = state.scalars[index] == state.normalized[index]
            index = index + 1u64
        }
        if !same {
            state.value.truncate(0u64)
            index = 0u64
            while index < len(state.normalized) {
                lex_utf8(state.value, state.normalized[index])
                index = index + 1u64
            }
            state.message.truncate(0u64)
            append_text(state.message, NFC_PREFIX)
            append_json(state.message, state.value)
            state.message.push(46u8)
            state.code = 101u32
            state.error_position = start
            return
        }
    }
    var kind = TokenKind.Identifier
    if state.offset == start.offset + 1u64 && source.bytes[start.offset] == 95u8 {
        kind = TokenKind.Discard
    }
    var index = 0u64
    while (index < len(KEYWORDS) &&
        (length != len(KEYWORDS[index]) || !source.starts_with_at(start.offset, KEYWORDS[index]))) {
        index = index + 1u64
    }
    if index < len(KEYWORDS) {
        kind = TokenKind.Keyword
    }
    state.value.truncate(0u64)
    lex_publish(source, state, kind, start, false, 0u64, 0u64)
}

// A run starts on a digit; underscores are admitted only between two digits.
func lex_digits(source: SourceFile, var state: LexState) -> bool {
    var previous_digit = false
    while state.offset < len(source.bytes) {
        let byte = source.bytes[state.offset]
        if lex_digit(byte) {
            previous_digit = true
            lex_advance(source, state)
        } else if byte == 95u8 {
            if !previous_digit || state.offset + 1u64 == len(source.bytes) {
                return false
            }
            if !lex_digit(source.bytes[state.offset + 1u64]) {
                return false
            }
            previous_digit = false
            lex_advance(source, state)
        } else {
            return previous_digit
        }
    }
    return previous_digit
}

func lex_number(source: SourceFile, var state: LexState, tuple_index: bool) {
    let start = state.position()
    if !lex_digits(source, state) {
        state.fail(102u32, start, NUMBER_ERROR)
        return
    }
    var fraction = false
    if !tuple_index && state.offset + 1u64 < len(source.bytes) {
        if source.bytes[state.offset] == 46u8 && lex_digit(source.bytes[state.offset + 1u64]) {
            fraction = true
            lex_advance(source, state)
            if !lex_digits(source, state) {
                state.fail(102u32, start, NUMBER_ERROR)
                return
            }
        }
    }
    let suffix_start = state.offset
    var suffix_length = 0u64
    var index = 0u64
    while index < len(SUFFIXES) && suffix_length == 0u64 {
        if source.starts_with_at(state.offset, SUFFIXES[index]) {
            let end = state.offset + len(SUFFIXES[index])
            var boundary = end == len(source.bytes)
            if !boundary {
                boundary = !lex_identifier_continue(decode(source.bytes, end).value)
            }
            if boundary {
                if fraction && SUFFIXES[index][0u64] != 102u8 {
                    state.fail(102u32, start, FRACTION_SUFFIX_ERROR)
                    return
                }
                suffix_length = len(SUFFIXES[index])
                while state.offset < end {
                    lex_advance(source, state)
                }
            }
        }
        index = index + 1u64
    }
    if state.offset < len(source.bytes) {
        if lex_identifier_continue(decode(source.bytes, state.offset).value) {
            state.fail(102u32, start, NUMBER_ERROR)
            return
        }
    }
    state.value.truncate(0u64)
    if tuple_index {
        if suffix_length != 0u64 {
            state.fail(102u32, start, NUMBER_ERROR)
            return
        }
        var digit_offset = start.offset
        while digit_offset < state.offset {
            if source.bytes[digit_offset] == 95u8 {
                state.fail(102u32, start, NUMBER_ERROR)
                return
            }
            digit_offset = digit_offset + 1u64
        }
    }
    var kind = TokenKind.Integer
    if fraction || (suffix_length != 0u64 && source.bytes[suffix_start] == 102u8) {
        kind = TokenKind.Float
    }
    if tuple_index {
        kind = TokenKind.TupleIndex
    }
    lex_publish(source, state, kind, start, false, suffix_start, suffix_length)
}

const FRACTION_SUFFIX_ERROR: [u8] = "Malformed numeric literal."
