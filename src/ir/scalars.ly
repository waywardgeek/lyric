package compiler
import "common"

// Borrow static spellings instead of allocating a string for each comparison.
const IR_OP_ADD: [u8] = "+"
const IR_OP_SUBTRACT: [u8] = "-"
const IR_OP_MULTIPLY: [u8] = "*"
const IR_OP_DIVIDE: [u8] = "/"
const IR_OP_REMAINDER: [u8] = "%"
const IR_OP_WRAP_ADD: [u8] = "!+"
const IR_OP_WRAP_SUBTRACT: [u8] = "!-"
const IR_OP_WRAP_MULTIPLY: [u8] = "!*"
const IR_OP_LEFT_SHIFT: [u8] = "<<"
const IR_OP_RIGHT_SHIFT: [u8] = ">>"
const IR_OP_BIT_AND: [u8] = "&"
const IR_OP_BIT_OR: [u8] = "|"
const IR_OP_BIT_XOR: [u8] = "^"
const IR_OP_EQUAL: [u8] = "=="
const IR_OP_NOT_EQUAL: [u8] = "!="
const IR_OP_LESS: [u8] = "<"
const IR_OP_LESS_EQUAL: [u8] = "<="
const IR_OP_GREATER: [u8] = ">"
const IR_OP_GREATER_EQUAL: [u8] = ">="
const IR_OP_NOT: [u8] = "!"
const IR_OP_CAST: [u8] = "as"
const IR_OP_WRAP_CAST: [u8] = "!as"

// Resolve once. Assignment syntax includes a final '=' which semantic_operator
// excludes. Logical && and || are structured control, never eager Binary tags.
func ir_operator(source: SourceFile, node: SyntaxNode) -> IrOperator {
    if semantic_operator(source, node, IR_OP_ADD) {
        return IrOperator.Add
    }
    if semantic_operator(source, node, IR_OP_SUBTRACT) {
        return IrOperator.Subtract
    }
    if semantic_operator(source, node, IR_OP_MULTIPLY) {
        return IrOperator.Multiply
    }
    if semantic_operator(source, node, IR_OP_DIVIDE) {
        return IrOperator.Divide
    }
    if semantic_operator(source, node, IR_OP_REMAINDER) {
        return IrOperator.Remainder
    }
    if semantic_operator(source, node, IR_OP_WRAP_ADD) {
        return IrOperator.WrapAdd
    }
    if semantic_operator(source, node, IR_OP_WRAP_SUBTRACT) {
        return IrOperator.WrapSubtract
    }
    if semantic_operator(source, node, IR_OP_WRAP_MULTIPLY) {
        return IrOperator.WrapMultiply
    }
    if semantic_operator(source, node, IR_OP_LEFT_SHIFT) {
        return IrOperator.LeftShift
    }
    if semantic_operator(source, node, IR_OP_RIGHT_SHIFT) {
        return IrOperator.RightShift
    }
    if semantic_operator(source, node, IR_OP_BIT_AND) {
        return IrOperator.BitAnd
    }
    if semantic_operator(source, node, IR_OP_BIT_OR) {
        return IrOperator.BitOr
    }
    if semantic_operator(source, node, IR_OP_BIT_XOR) {
        return IrOperator.BitXor
    }
    if semantic_operator(source, node, IR_OP_EQUAL) {
        return IrOperator.Equal
    }
    if semantic_operator(source, node, IR_OP_NOT_EQUAL) {
        return IrOperator.NotEqual
    }
    if semantic_operator(source, node, IR_OP_LESS) {
        return IrOperator.Less
    }
    if semantic_operator(source, node, IR_OP_LESS_EQUAL) {
        return IrOperator.LessEqual
    }
    if semantic_operator(source, node, IR_OP_GREATER) {
        return IrOperator.Greater
    }
    if semantic_operator(source, node, IR_OP_GREATER_EQUAL) {
        return IrOperator.GreaterEqual
    }
    if semantic_operator(source, node, IR_OP_NOT) {
        return IrOperator.Not
    }
    if semantic_operator(source, node, IR_OP_CAST) {
        return IrOperator.Cast
    }
    if semantic_operator(source, node, IR_OP_WRAP_CAST) {
        return IrOperator.WrapCast
    }
    return IrOperator.None
}

// A load is an execution event, not a deferred lookup of a mutable local.
func ir_load(region: IrNode, origin: SyntaxNode, address: IrNode) -> Result<unit> {
    let load = IrNode(region.function.parent!, IrKind.Load, IrRole.None,
        IrResult.Value, address.semantic_type.parent!, origin)
    ir_operand(load, address)?
    return ir_append(region, load)
}

// Conversion belongs at the consuming boundary. Attach the converted value,
// never changing the definition or type of an earlier snapshot.
func ir_value_input(region: IrNode, consumer: IrNode, value: IrNode,
    expected: SemanticType) -> Result<unit> {
    let actual = value.semantic_type.parent!
    if actual == expected {
        return ir_operand(consumer, value)
    }
    if !semantic_can_widen(actual, expected) {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid implicit IR conversion"))
    }
    let conversion = IrNode(region.function.parent!, IrKind.Convert, IrRole.None,
        IrResult.Value, expected, value.origin)
    conversion.operation = IrOperator.Widen
    ir_operand(conversion, value)?
    ir_append(region, conversion)?
    return ir_operand(consumer, conversion)
}
