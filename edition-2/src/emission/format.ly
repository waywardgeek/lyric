package compiler
import "common"

func emission_c_type(kind: ScalarKind) -> [u8] {
    return match kind {
        Unit => { "ly_unit" }
        Bool => { "bool" }
        I8 => { "int8_t" }
        I16 => { "int16_t" }
        I32 => { "int32_t" }
        I64 => { "int64_t" }
        U8 => { "uint8_t" }
        U16 => { "uint16_t" }
        U32 => { "uint32_t" }
        U64 => { "uint64_t" }
        F32 => { "float" }
        F64 => { "double" }
        Array => { "ly_array" }
        // These representations need a complete type, not just its kind.
        Enum | Union | Opaque | NativePointer => {
            assert(false)
            ""
        }
        Tuple => {
            assert(false)
            ""
        }
        Struct => {
            assert(false)
            ""
        }
        Class => {
            assert(false)
            ""
        }
        Nullable => {
            assert(false)
            ""
        }
    }
}

// Class typedefs choose a layout-specific handle representation. Their names
// use the existing emission ordinal, not a second type-number registry.
func emission_storage_type(semantic_type: SemanticType) -> [u8] {
    if semantic_type.kind is NativePointer {
        let element = semantic_type.element.get_parent()!
        if element.kind is Opaque {
            let name = emission_native_type(element)
            return f"struct {name} *"
        }
        let base = emission_storage_type(element)
        return f"{base} *"
    }
    if semantic_type.kind is Tuple || semantic_type.kind is Struct || semantic_type.kind is Enum || semantic_type.kind is Union {
        return f"ly_t{semantic_type.type_output.get_index()}"
    }
    if semantic_type.kind is ScalarKind.Class || semantic_type.kind is ScalarKind.Nullable {
        let base = if semantic_type.kind is ScalarKind.Nullable {
            semantic_type.element.get_parent()!
        } else {
            semantic_type
        }
        let symbol = base.class_symbol.get_child()!
        return f"ly_c{symbol.output_id}"
    }
    return emission_c_type(semantic_type.kind)
}

func emission_quote(var output: [u8], bytes: [u8]) {
    output.push(34u8)
    for byte in bytes {
        if byte == 34u8 || byte == 92u8 {
            output.push(92u8)
            output.push(byte)
        } else if byte >= 32u8 && byte <= 126u8 && byte != 63u8 {
            output.push(byte)
        } else {
            // Exactly three octal digits prevent the following source byte from
            // extending this escape. High UTF-8 bytes are emitted byte-for-byte.
            output.push(92u8)
            output.push(48u8 + (byte >> 6u8))
            output.push(48u8 + ((byte >> 3u8) & 7u8))
            output.push(48u8 + (byte & 7u8))
        }
    }
    output.push(34u8)
}

func emission_integer(var output: [u8], value: IntegerConstant, kind: ScalarKind) {
    assert(value.present)
    if semantic_signed(kind) {
        if value.negative && value.magnitude == 9223372036854775808u64 {
            // The positive magnitude cannot be a signed C integer constant.
            append_text(output, "(-INT64_C(9223372036854775807) - INT64_C(1))")
        } else {
            if value.negative {
                append_text(output, "(-INT64_C(")
            } else {
                append_text(output, "INT64_C(")
            }
            append_number(output, value.magnitude)
            if value.negative {
                append_text(output, "))")
            } else {
                output.push(41u8)
            }
        }
    } else {
        append_text(output, "UINT64_C(")
        append_number(output, value.magnitude)
        output.push(41u8)
    }
}
