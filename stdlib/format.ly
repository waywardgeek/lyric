package std.format

// Remainders arrive least significant first. Append the sign last so the
// same reversal puts it at the front. Zero still produces one digit.
func digits(magnitude: u64, radix: u64, upper: bool, sign: u8) -> [u8] {
    assert(radix == 2u64 || radix == 8u64 || radix == 10u64 || radix == 16u64)
    var result: [u8] = []
    var remaining = magnitude
    do {
        let digit = (remaining % radix) as u8
        if digit < 10u8 {
            result.push(48u8 + digit)
        } else if upper {
            result.push(55u8 + digit)
        } else {
            result.push(87u8 + digit)
        }
        remaining = remaining / radix
    } while remaining != 0u64
    if sign != 0u8 {
        result.push(sign)
    }
    var low = 0u64
    var high = len(result) - 1u64
    while low < high {
        let saved = result[low]
        result[low] = result[high]
        result[high] = saved
        low += 1u64
        high -= 1u64
    }
    return result
}

func integer_digits(value: u64, radix: u64, upper: bool) -> [u8] {
    return digits(value, radix, upper, 0u8)
}

func signed_digits(value: i64, radix: u64, upper: bool) -> [u8] {
    if value < 0i64 {
        // The most negative signed integer has no positive signed opposite.
        let magnitude = ((-(value + 1i64)) as u64) + 1u64
        return digits(magnitude, radix, upper, 45u8)
    }
    return integer_digits(value as u64, radix, upper)
}

// Copy bytes, not characters. The source can contain NUL or invalid UTF-8.
func put_bytes(var output: [u8], at: u64, const value: [u8], start: u64) {
    var i = start
    var position = at
    while i < len(value) {
        output[position] = value[i]
        i += 1u64
        position += 1u64
    }
}

// Ryu supplies its own minus. Integer spellings may already include a
// requested plus or space. Only a new sign adds to the field length.
func padded(const value: [u8], requested: u8, width: u32, left: bool, zero: bool) -> [u8] {
    var sign = requested
    var start = 0u64
    if (zero || requested != 0u8) && len(value) != 0u64 {
        let first = value[0]
        if first == 45u8 || first == 43u8 || first == 32u8 {
            sign = first
            start = 1u64
        }
    }
    var length = len(value) - start
    if sign != 0u8 {
        length += 1u64
    }
    var extra = 0u64
    if (width as u64) > length {
        extra = (width as u64) - length
    }
    var result: [u8] = []
    result.resize(length + extra)
    var at = 0u64
    if !left && !zero {
        while at < extra {
            result[at] = 32u8
            at += 1u64
        }
    }
    if sign != 0u8 {
        result[at] = sign
        at += 1u64
    }
    if zero {
        let end = at + extra
        while at < end {
            result[at] = 48u8
            at += 1u64
        }
    }
    put_bytes(result, at, value, start)
    if left {
        at = length
        while at < len(result) {
            result[at] = 32u8
            at += 1u64
        }
    }
    return result
}

func pad_field(const value: [u8], width: u32, left: bool, zero: bool) -> [u8] {
    if (width as u64) <= len(value) {
        return copy value
    }
    return padded(value, 0u8, width, left, zero)
}

func format_bytes(const value: [u8], width: u32, left: bool) -> [u8] {
    return pad_field(value, width, left, false)
}

func format_bool(value: bool, width: u32, left: bool) -> [u8] {
    if value {
        return pad_field("true", width, left, false)
    }
    return pad_field("false", width, left, false)
}

func format_unsigned(value: u64, radix: u64, uppercase: bool,
    sign: u8, width: u32, left: bool, zero: bool) -> [u8] {
    var field = digits(value, radix, uppercase, sign)
    if (width as u64) <= len(field) {
        return field
    }
    return pad_field(field, width, left, zero)
}

func format_signed(value: i64, radix: u64, uppercase: bool,
    sign: u8, width: u32, left: bool, zero: bool) -> [u8] {
    // Share digit production, not a separately selected compiler entry point.
    var field = if value >= 0i64 {
        digits(value as u64, radix, uppercase, sign)
    } else {
        signed_digits(value, radix, uppercase)
    }
    if (width as u64) <= len(field) {
        return field
    }
    return pad_field(field, width, left, zero)
}

// A plain for loop would copy each row. Borrow each piece instead, and
// allocate only the independent result that outlives the caller's pieces.
func join_fields(const parts: [[u8]]) -> [u8] {
    return join_parts(parts)
}

func join_parts(const parts: [[u8]]) -> [u8] {
    var total = 0u64
    var index = 0u64
    while index < len(parts) {
        total += len(parts[index])
        index += 1u64
    }
    var result: [u8] = []
    result.resize(total)
    index = 0u64
    var position = 0u64
    while index < len(parts) {
        let piece = parts[index]
        put_bytes(result, position, piece, 0u64)
        position += len(piece)
        index += 1u64
    }
    return result
}

// Nested byte strings need visible delimiters. Escape by byte so arbitrary
// binary data cannot introduce a line break or swallow the closing quote.
func quote_bytes(const value: [u8]) -> [u8] {
    var field: [u8] = [34u8]
    for byte in value {
        if byte < 32u8 || byte > 126u8 {
            field.push(92u8)
            field.push(120u8)
            field.push(hex_digit(byte / 16u8))
            field.push(hex_digit(byte % 16u8))
        } else {
            if byte == 34u8 || byte == 92u8 {
                field.push(92u8)
            }
            field.push(byte)
        }
    }
    field.push(34u8)
    return field
}

func hex_digit(nibble: u8) -> u8 {
    if nibble < 10u8 {
        return 48u8 + nibble
    }
    return 55u8 + nibble
}

func format_element<T>(const value: T) -> [u8] {
    matchtype value {
        [u8] => { return quote_bytes(value) }
        _ => { return to_string(value) }
    }
}

// Specialization selects the element conversion. Borrow rows by index rather
// than copying each aggregate just to read it.
func format_array<T>(const values: [T], width: u32, left: bool) -> [u8] {
    var field = "["
    var index = 0u64
    while index < len(values) {
        if index != 0u64 {
            field.push(44u8)
            field.push(32u8)
        }
        let piece = format_element<T>(values[index])
        let position = len(field)
        field.resize(position + len(piece))
        put_bytes(field, position, piece, 0u64)
        index += 1u64
    }
    field.push(93u8)
    if (width as u64) <= len(field) {
        return field
    }
    return pad_field(field, width, left, false)
}

// Width applies to the complete record, never to its individual fields.
func format_record(const parts: [[u8]], width: u32, left: bool) -> [u8] {
    let field = join_parts(parts)
    if (width as u64) <= len(field) {
        return field
    }
    return pad_field(field, width, left, false)
}

// No object handle reaches the library, even for a cycle of links.
func format_link(absent: bool, const name: [u8], width: u32, left: bool) -> [u8] {
    if absent {
        return pad_field("null", width, left, false)
    }
    return pad_field(name, width, left, false)
}
