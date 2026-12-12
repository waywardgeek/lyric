package compiler
import "common"

func emission_site(output: ref [u8], source: SourceFile, node: SyntaxNode) {
    let position = semantic_position(source, node)
    append_text(ref output, "(ly_site){")
    var quoted: [u8] = []
    append_json(ref quoted, source.path)
    emission_quote(ref output, quoted)
    append_text(ref output, f", UINT64_C({position.line}), UINT64_C({position.column})}}")
}

// Operands are already evaluated snapshots. Even a compound store has a
// separate numeric instruction, so no operator is recovered from source text.
func emission_numeric(state: ref EmissionState, source: SourceFile, node: IrNode) -> Result<unit> {
    let first: IrNode = node.operands.get_first()!.definition.get_parent()!
    let last: IrNode = node.operands.get_last()!.definition.get_parent()!
    let left = first.output_id
    let right = last.output_id
    let tag = node.operation
    let kind = node.semantic_type.get_parent()!.kind
    let left_kind = first.semantic_type.get_parent()!.kind
    let right_kind = last.semantic_type.get_parent()!.kind
    let unary = node.kind is Unary
    if tag is Widen || tag is Not {
        if tag is Not { state.output.push(33u8) }
        append_text(ref state.output, f"t{left}")
        return Result<unit>.Ok(())
    }
    if kind is Bool {
        // Never promote a negative operand to unsigned before choosing its sign group.
        if left_kind is Bool {
            append_text(ref state.output, f"t{left}")
        } else {
            append_text(ref state.output, "ly_compare_integer(")
            append_text(ref state.output, if semantic_signed(left_kind) { f"t{left} < 0" } else { "0" })
            append_text(ref state.output, f", (uint64_t)t{left}, ")
            append_text(ref state.output, if semantic_signed(right_kind) { f"t{right} < 0" } else { "0" })
            append_text(ref state.output, f", (uint64_t)t{right})")
        }
        match tag {
            Equal => { append_text(ref state.output, " == ") }
            NotEqual => { append_text(ref state.output, " != ") }
            Less => { append_text(ref state.output, " < ") }
            Greater => { append_text(ref state.output, " > ") }
            LessEqual => { append_text(ref state.output, " <= ") }
            GreaterEqual => { append_text(ref state.output, " >= ") }
            _ => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR comparison")) }
        }
        append_text(ref state.output, if left_kind is Bool { f"t{right}" } else { "0" })
        return Result<unit>.Ok(())
    }
    if node.origin == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing numeric site"))
    }
    let origin: SyntaxNode = node.origin!
    if node.kind is Convert {
        let value = left
        let width = semantic_integer_width(kind)
        let target_signed = semantic_signed(kind)
        let source_signed = semantic_signed(left_kind)
        let checked = tag is Cast
        if target_signed {
            append_text(ref state.output, "ly_signed_bits(")
        }
        append_text(ref state.output, f"ly_convert((uint64_t)t{value}, ")
        if source_signed {
            append_text(ref state.output, f"t{value} < 0")
        } else {
            append_text(ref state.output, "false")
        }
        append_text(ref state.output, f", {width}, ")
        append_text(ref state.output, if target_signed { "true" } else { "false" })
        append_text(ref state.output, ", ")
        append_text(ref state.output, if checked { "true" } else { "false" })
        append_text(ref state.output, ", ")
        emission_quote(ref state.output, semantic_scalar_name(kind))
        append_text(ref state.output, ", ")
        emission_site(ref state.output, source, origin)
        append_text(ref state.output, ")")
        if target_signed {
            append_text(ref state.output, f", {width})")
        }
        return Result<unit>.Ok(())
    }
    if tag is LeftShift || tag is RightShift {
        let width = semantic_integer_width(kind)
        if semantic_signed(kind) {
            append_text(ref state.output, "ly_signed_bits(")
        }
        append_text(ref state.output, f"ly_shift((uint64_t)t{left}, (uint64_t)t{right}, ")
        if semantic_signed(right_kind) {
            append_text(ref state.output, f"t{right} < 0")
        } else {
            append_text(ref state.output, "0")
        }
        let is_right = if tag is RightShift { 1 } else { 0 }
        let is_signed = if semantic_signed(kind) { 1 } else { 0 }
        append_text(ref state.output, f", {width}, {is_right}, {is_signed}, ")
        emission_site(ref state.output, source, origin)
        append_text(ref state.output, ")")
        if semantic_signed(kind) {
            append_text(ref state.output, f", {width})")
        }
    } else if (tag is WrapAdd || tag is WrapSubtract ||
               tag is WrapMultiply || tag is BitAnd ||
               tag is BitOr || tag is BitXor) {
        let width = semantic_integer_width(kind)
        var mask = 18446744073709551615u64
        if width < 64u64 {
            mask = (1u64 << width) - 1u64
        }
        // Convert before operating: unsigned arithmetic defines modulo
        // 2^64; masking then selects the actual Lyric operand width.
        if semantic_signed(kind) {
            append_text(ref state.output, "ly_signed_bits(")
        }
        append_text(ref state.output, "((")
        if unary {
            append_text(ref state.output, "UINT64_C(0)")
        } else {
            append_text(ref state.output, f"(uint64_t)t{left}")
        }
        append_text(ref state.output, " ")
        match tag {
            WrapAdd => { state.output.push(43u8) }
            WrapSubtract => { state.output.push(45u8) }
            WrapMultiply => { state.output.push(42u8) }
            BitAnd => { state.output.push(38u8) }
            BitOr => { state.output.push(124u8) }
            BitXor => { state.output.push(94u8) }
            _ => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid wrapping operation")) }
        }
        append_text(ref state.output, f" (uint64_t)t{right}) & UINT64_C({mask}))")
        if semantic_signed(kind) {
            append_text(ref state.output, f", {width})")
        }
    } else {
        let operation = if tag is Add {
            "add"
        } else if tag is Subtract {
            "sub"
        } else if tag is Divide {
            "div"
        } else if tag is Remainder {
            "rem"
        } else {
            "mul"
        }
        let division = tag is Divide || tag is Remainder
        let signed = semantic_signed(kind)
        let name = semantic_scalar_name(kind)
        if division {
            let prefix = if signed { "i" } else { "u" }
            append_text(ref state.output, f"ly_{prefix}{operation}(")
        } else {
            append_text(ref state.output, f"ly_{name}_{operation}(")
        }
        if unary {
            append_text(ref state.output, "0")
        } else {
            append_text(ref state.output, f"t{left}")
        }
        append_text(ref state.output, f", t{right}, ")
        if division {
            let width = semantic_integer_width(kind)
            var maximum = 18446744073709551615u64
            if signed {
                maximum = (1u64 << (width - 1u64)) - 1u64
                let minimum = IntegerConstant {
                    present: true, negative: true, magnitude: maximum + 1u64
                }
                emission_integer(ref state.output, minimum, kind)
                append_text(ref state.output, ", ")
            } else if width < 64u64 {
                maximum = (1u64 << width) - 1u64
            }
            let upper = IntegerConstant {
                present: true, negative: false, magnitude: maximum
            }
            emission_integer(ref state.output, upper, kind)
            append_text(ref state.output, ", ")
            emission_quote(ref state.output, name)
            append_text(ref state.output, ", ")
        }
        emission_site(ref state.output, source, origin)
        append_text(ref state.output, ")")
    }
    return Result<unit>.Ok(())
}
