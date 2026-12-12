package compiler
import "common"

// Resolve once. Assignment syntax includes a final '=' which semantic_operator
// excludes. Logical && and || are structured control, never eager Binary tags.
func ir_operator(source: SourceFile, node: SyntaxNode) -> IrOperator {
    if semantic_operator(source, node, "+") {
        return IrOperator.Add
    }
    if semantic_operator(source, node, "-") {
        return IrOperator.Subtract
    }
    if semantic_operator(source, node, "*") {
        return IrOperator.Multiply
    }
    if semantic_operator(source, node, "/") {
        return IrOperator.Divide
    }
    if semantic_operator(source, node, "%") {
        return IrOperator.Remainder
    }
    if semantic_operator(source, node, "!+") {
        return IrOperator.WrapAdd
    }
    if semantic_operator(source, node, "!-") {
        return IrOperator.WrapSubtract
    }
    if semantic_operator(source, node, "!*") {
        return IrOperator.WrapMultiply
    }
    if semantic_operator(source, node, "<<") {
        return IrOperator.LeftShift
    }
    if semantic_operator(source, node, ">>") {
        return IrOperator.RightShift
    }
    if semantic_operator(source, node, "&") {
        return IrOperator.BitAnd
    }
    if semantic_operator(source, node, "|") {
        return IrOperator.BitOr
    }
    if semantic_operator(source, node, "^") {
        return IrOperator.BitXor
    }
    if semantic_operator(source, node, "==") {
        return IrOperator.Equal
    }
    if semantic_operator(source, node, "!=") {
        return IrOperator.NotEqual
    }
    if semantic_operator(source, node, "<") {
        return IrOperator.Less
    }
    if semantic_operator(source, node, "<=") {
        return IrOperator.LessEqual
    }
    if semantic_operator(source, node, ">") {
        return IrOperator.Greater
    }
    if semantic_operator(source, node, ">=") {
        return IrOperator.GreaterEqual
    }
    if semantic_operator(source, node, "!") {
        return IrOperator.Not
    }
    if semantic_operator(source, node, "as") {
        return IrOperator.Cast
    }
    if semantic_operator(source, node, "!as") {
        return IrOperator.WrapCast
    }
    return IrOperator.None
}

// A load is an execution event, not a deferred lookup of a mutable local.
func ir_load(region: IrNode, origin: SyntaxNode, address: IrNode) -> Result<unit> {
    let load = IrNode(region.function.get_parent()!, IrKind.Load, IrRole.None,
        IrResult.Value, address.semantic_type.get_parent()!, origin)
    ir_operand(load, address)?
    return ir_append(region, load)
}

// Conversion belongs at the consuming boundary. Attach the converted value,
// never changing the definition or type of an earlier snapshot.
func ir_value_input(region: IrNode, consumer: IrNode, value: IrNode,
    expected: SemanticType) -> Result<unit> {
    let actual = value.semantic_type.get_parent()!
    if actual == expected {
        return ir_operand(consumer, value)
    }
    if !semantic_can_widen(actual, expected) {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid implicit IR conversion"))
    }
    let conversion = IrNode(region.function.get_parent()!, IrKind.Convert, IrRole.None,
        IrResult.Value, expected, value.origin)
    conversion.operation = IrOperator.Widen
    ir_operand(conversion, value)?
    ir_append(region, conversion)?
    return ir_operand(consumer, conversion)
}
