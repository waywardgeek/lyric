package std.format
import "../ryu"
alias std.ryu as ryu

func format_f32(value: f32, presentation: u8, precision: u32, sign: u8,
                width: u32, left: bool, zero: bool) -> [u8] {
    // ASCII f/e/g select precision formatting; zero selects shortest. The
    // checker admits these options before lowering calls this helper.
    var spelling: [u8] = []
    if presentation == 102u8 {
        spelling = ryu.fixed_f32(value, precision)
    } else if presentation == 101u8 {
        spelling = ryu.scientific_f32(value, precision)
    } else if presentation == 103u8 {
        spelling = ryu.general_f32(value, precision)
    } else {
        spelling = ryu.shortest_f32(value)
    }
    let bits = f32_bits(value)
    let nonfinite = (bits & 2139095040u32) == 2139095040u32
    if (sign == 0u8 || spelling[0] == 45u8) && (width as u64) <= len(spelling) {
        return spelling
    }
    return padded(spelling, sign, width, left, zero && !nonfinite)
}

func format_f64(value: f64, presentation: u8, precision: u32, sign: u8,
                width: u32, left: bool, zero: bool) -> [u8] {
    // ASCII f/e/g select precision formatting; zero selects shortest. The
    // checker admits these options before lowering calls this helper.
    var spelling: [u8] = []
    if presentation == 102u8 {
        spelling = ryu.fixed_f64(value, precision)
    } else if presentation == 101u8 {
        spelling = ryu.scientific_f64(value, precision)
    } else if presentation == 103u8 {
        spelling = ryu.general_f64(value, precision)
    } else {
        spelling = ryu.shortest_f64(value)
    }
    let bits = f64_bits(value)
    let nonfinite = (bits & 9218868437227405312u64) == 9218868437227405312u64
    if (sign == 0u8 || spelling[0] == 45u8) && (width as u64) <= len(spelling) {
        return spelling
    }
    return padded(spelling, sign, width, left, zero && !nonfinite)
}
