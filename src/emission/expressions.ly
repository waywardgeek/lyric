package compiler
import "common"

// Borrow fixed C punctuation; write the two decimal positions into the caller's buffer.
const SITE_OPEN: [u8] = "(ly_site){"
const SITE_LINE: [u8] = ", UINT64_C("
const SITE_COLUMN: [u8] = "), UINT64_C("
const SITE_CLOSE: [u8] = ")}"

func emission_site(var output: [u8], source: SourceFile, node: SyntaxNode) {
    let origin = semantic_site_source(source, node)
    let position = semantic_position(origin, node)
    append_text(output, SITE_OPEN)
    // Even an empty path produces quotes. Only the first site needs both escapes.
    if len(origin.site_path) == 0u64 {
        var quoted: [u8] = []
        append_json(quoted, origin.path)
        emission_quote(origin.site_path, quoted)
    }
    append_text(output, origin.site_path)
    append_text(output, SITE_LINE)
    append_number(output, position.line)
    append_text(output, SITE_COLUMN)
    append_number(output, position.column)
    append_text(output, SITE_CLOSE)
}

// Static identities have no operands. All other methods receive a captured
// scalar or a borrowed byte descriptor, never an unevaluated expression.
func emission_primitive(var output: [u8], source: SourceFile, node: IrNode,
    operation: BuiltinKind) -> Result<unit> {
    if operation is Zero || operation is One {
        append_text(output, if operation is Zero { "0" } else { "1" })
    } else if operation is Add || operation is Mul {
        let tag = if operation is Add { IrOperator.Add } else { IrOperator.Multiply }
        return emission_numeric(output, source, node, tag)
    } else {
        let first: IrNode = node.operands.first!.definition.parent!
        let left = first.output_id
        if first.semantic_type.parent!.kind is ScalarKind.Array {
            let address = if first.uses_c_pointer() { "" } else { "&" }
            if operation is GetHash {
                append_text(output, f"ly_bytes_hash({address}t{left})")
            } else {
                let last: IrNode = node.operands.last!.definition.parent!
                let other = if last.uses_c_pointer() { "" } else { "&" }
                let helper = if operation is Equals { "ly_bytes_equal" } else { "ly_bytes_less" }
                append_text(output, f"{helper}({address}t{left}, {other}t{last.output_id})")
            }
        } else if operation is GetHash {
            append_text(output, f"(uint64_t)t{left}")
        } else {
            let right = node.operands.last!.definition.parent!.output_id
            let comparison = if operation is Equals { "==" } else { "<" }
            append_text(output, f"t{left} {comparison} t{right}")
        }
    }
    return Result<unit>.Ok(())
}

// Operands are already evaluated snapshots. Even a compound store has a
// separate numeric instruction, so no operator is recovered from source text.
func emission_numeric(var output: [u8], source: SourceFile, node: IrNode, tag: IrOperator) -> Result<unit> {
    let first: IrNode = node.operands.first!.definition.parent!
    let last: IrNode = node.operands.last!.definition.parent!
    let left = first.output_id
    let right = last.output_id
    let kind = node.semantic_type.parent!.kind
    let left_kind = first.semantic_type.parent!.kind
    let right_kind = last.semantic_type.parent!.kind
    let unary = node.kind is Unary
    if (tag is Widen || tag is Not ||
        tag is Cast && (semantic_float(left_kind) || semantic_float(kind))) {
        if tag is Not { output.push(33u8) }
        append_text(output, f"t{left}")
        return Result<unit>.Ok(())
    }
    if kind is Bool {
        // Never promote a negative operand to unsigned before choosing its sign group.
        let direct = semantic_float(left_kind) || left_kind is Bool || left_kind is Class || left_kind is Nullable
        if direct {
            append_text(output, f"t{left}")
        } else {
            append_text(output, "ly_compare_integer(")
            append_text(output, if semantic_signed(left_kind) { f"t{left} < 0" } else { "0" })
            append_text(output, f", (uint64_t)t{left}, ")
            append_text(output, if semantic_signed(right_kind) { f"t{right} < 0" } else { "0" })
            append_text(output, f", (uint64_t)t{right})")
        }
        match tag {
            Equal => { append_text(output, " == ") }
            NotEqual => { append_text(output, " != ") }
            Less => { append_text(output, " < ") }
            Greater => { append_text(output, " > ") }
            LessEqual => { append_text(output, " <= ") }
            GreaterEqual => { append_text(output, " >= ") }
            _ => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR comparison")) }
        }
        append_text(output, if direct { f"t{right}" } else { "0" })
        return Result<unit>.Ok(())
    }
    if semantic_float(kind) && !(node.kind is Convert) {
        if unary {
            append_text(output, f"-t{left}")
        } else {
            match tag {
                Add => { append_text(output, f"t{left} + t{right}") }
                Subtract => { append_text(output, f"t{left} - t{right}") }
                Multiply => { append_text(output, f"t{left} * t{right}") }
                Divide => { append_text(output, f"t{left} / t{right}") }
                _ => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid float operation")) }
            }
        }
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
            append_text(output, "ly_signed_bits(")
        }
        append_text(output, f"ly_convert((uint64_t)t{value}, ")
        if source_signed {
            append_text(output, f"t{value} < 0")
        } else {
            append_text(output, "false")
        }
        append_text(output, f", {width}, ")
        append_text(output, if target_signed { "true" } else { "false" })
        append_text(output, ", ")
        append_text(output, if checked { "true" } else { "false" })
        append_text(output, ", ")
        emission_quote(output, semantic_scalar_name(kind))
        append_text(output, ", ")
        emission_site(output, source, origin)
        append_text(output, ")")
        if target_signed {
            append_text(output, f", {width})")
        }
        return Result<unit>.Ok(())
    }
    if tag is LeftShift || tag is RightShift {
        let width = semantic_integer_width(kind)
        if semantic_signed(kind) {
            append_text(output, "ly_signed_bits(")
        }
        append_text(output, f"ly_shift((uint64_t)t{left}, (uint64_t)t{right}, ")
        if semantic_signed(right_kind) {
            append_text(output, f"t{right} < 0")
        } else {
            append_text(output, "0")
        }
        let is_right = if tag is RightShift { 1 } else { 0 }
        let is_signed = if semantic_signed(kind) { 1 } else { 0 }
        append_text(output, f", {width}, {is_right}, {is_signed}, ")
        emission_site(output, source, origin)
        append_text(output, ")")
        if semantic_signed(kind) {
            append_text(output, f", {width})")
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
            append_text(output, "ly_signed_bits(")
        }
        append_text(output, "((")
        if unary {
            append_text(output, "UINT64_C(0)")
        } else {
            append_text(output, f"(uint64_t)t{left}")
        }
        append_text(output, " ")
        match tag {
            WrapAdd => { output.push(43u8) }
            WrapSubtract => { output.push(45u8) }
            WrapMultiply => { output.push(42u8) }
            BitAnd => { output.push(38u8) }
            BitOr => { output.push(124u8) }
            BitXor => { output.push(94u8) }
            _ => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid wrapping operation")) }
        }
        append_text(output, f" (uint64_t)t{right}) & UINT64_C({mask}))")
        if semantic_signed(kind) {
            append_text(output, f", {width})")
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
            append_text(output, f"ly_{prefix}{operation}(")
        } else {
            append_text(output, f"ly_{name}_{operation}(")
        }
        if unary {
            append_text(output, "0")
        } else {
            append_text(output, f"t{left}")
        }
        append_text(output, f", t{right}, ")
        if division {
            let width = semantic_integer_width(kind)
            var maximum = 18446744073709551615u64
            if signed {
                maximum = (1u64 << (width - 1u64)) - 1u64
                let minimum = IntegerConstant {
                    present: true, negative: true, magnitude: maximum + 1u64
                }
                emission_integer(output, minimum, kind)
                append_text(output, ", ")
            } else if width < 64u64 {
                maximum = (1u64 << width) - 1u64
            }
            let upper = IntegerConstant {
                present: true, negative: false, magnitude: maximum
            }
            emission_integer(output, upper, kind)
            append_text(output, ", ")
            emission_quote(output, name)
            append_text(output, ", ")
        }
        emission_site(output, source, origin)
        append_text(output, ")")
    }
    return Result<unit>.Ok(())
}
