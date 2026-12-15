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

func pad_field(const value: [u8], width: u32, left: bool, zero: bool) -> [u8] {
    let size = width as u64
    if size <= len(value) {
        return copy value
    }
    var result: [u8] = []
    result.resize(size)
    let extra = size - len(value)
    var first = 0u64
    var fill = 32u8
    if zero {
        fill = 48u8
        if len(value) != 0u64 {
            let sign = value[0]
            if sign == 45u8 || sign == 43u8 || sign == 32u8 {
                result[0] = sign
                first = 1u64
            }
        }
    }
    var pad = first
    if left {
        pad = len(value)
    }
    var i = 0u64
    while i < extra {
        result[pad + i] = fill
        i += 1u64
    }
    if left {
        put_bytes(result, 0u64, value, 0u64)
    } else {
        put_bytes(result, extra + first, value, first)
    }
    return result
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
