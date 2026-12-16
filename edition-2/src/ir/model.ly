package compiler
import "common"

// Check fallible edits before allocation. Constructors then establish all
// memberships without an intervening failure that could publish half an edge.
func ir_program(analysis: SemanticAnalysis) -> Result<unit> {
    if analysis.compilation.get_parent() == null || analysis.ir.get_child() != null {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Invalid IR program owner"))
    }
    IrProgram(analysis)
    return Result<unit>.Ok(())
}

func IrProgram.IrProgram(self, analysis: SemanticAnalysis) {
    analysis.ir.insert(self)
}

func ir_same_analysis(program: IrProgram, symbol: SemanticSymbol) -> bool {
    let scope = symbol.scope.get_parent()
    return scope != null && scope!.analysis.get_parent() == program.analysis.get_parent()!
}

// A primitive signature can be referenced across analyses of the same type
// store. It cannot declare an executable body in either program.
func ir_local_or_primitive(program: IrProgram, symbol: SemanticSymbol) -> bool {
    if ir_same_analysis(program, symbol) {
        return true
    }
    let scope = symbol.scope.get_parent()
    if scope == null || !(symbol.kind is Function) {
        return false
    }
    let owner = scope!.type_owner.get_parent()
    if owner == null {
        return false
    }
    let compilation = program.analysis.get_parent()!.compilation.get_parent()!
    return owner!.table.get_parent() == compilation.types.get_parent()!
}

func ir_function(program: IrProgram, declaration: SemanticSymbol) -> Result<unit> {
    if (!(declaration.kind is Function || declaration.kind is Class ||
        (declaration.kind is Field && declaration.function_scope.get_child() != null)) ||
        declaration.ir_body.get_child() != null || !ir_same_analysis(program, declaration)) {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Invalid IR declaration"))
    }
    IrFunction(program, declaration)
    return Result<unit>.Ok(())
}

func IrFunction.IrFunction(self, program: IrProgram, declaration: SemanticSymbol) {
    self.writes_links = false
    program.functions.append(self)
    declaration.ir_body.insert(self)
}

func IrNode.IrNode(self, function: IrFunction, kind: IrKind, role: IrRole,
    result: IrResult, semantic_type: SemanticType?, origin: SyntaxNode?) {
    self.kind = kind
    self.role = role
    self.result = result
    self.literal = IrLiteral.None
    self.operation = IrOperator.None
    self.execution_available = false
    self.storage_active = false
    self.storage_seen = false
    self.storage_invalid = false
    self.occupied = false
    self.object_dead = false
    self.unavailable = false
    self.local_backing = false
    self.global_backing = false
    self.storage_frames = []
    self.output_id = 0u64
    self.origin = origin
    function.nodes.append(self)
    if semantic_type != null {
        semantic_type!.ir_nodes.append(self)
    }
}

func ir_detached(node: IrNode) -> bool {
    return node.parent.get_parent() == null && node.body_owner.get_parent() == null
}

func ir_body(function: IrFunction, root: IrNode) -> Result<unit> {
    if function.body.get_child() != null || root.function.get_parent() != function || !ir_detached(root) {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Invalid IR body attachment"))
    }
    if !(root.kind is Region) || !(root.role is Body) {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Expected body region"))
    }
    function.body.insert(root)
    return Result<unit>.Ok(())
}

func ir_append(parent: IrNode, child: IrNode) -> Result<unit> {
    if child == parent || !ir_detached(child) || child.function.get_parent() != parent.function.get_parent() {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Invalid IR child attachment"))
    }
    // A new leaf cannot contain its parent. Only moving a subtree needs a walk.
    if child.children.get_first() != null {
        var ancestor: IrNode? = parent.parent.get_parent()
        while ancestor != null {
            if ancestor == child {
                return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "IR tree cycle"))
            }
            ancestor = ancestor!.parent.get_parent()
        }
    }
    parent.children.append(child)
    return Result<unit>.Ok(())
}

// Permit assembly before nesting. Validate ancestry on the finished tree.
func ir_target(leave: IrNode, scope: IrNode) -> Result<unit> {
    if (!(leave.kind is Leave) || !(scope.kind is Scope) || leave.target.get_parent() != null ||
        leave.function.get_parent() != scope.function.get_parent()) {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Invalid IR transfer target"))
    }
    scope.transfers.prepend(leave)
    return Result<unit>.Ok(())
}

func ir_select(node: IrNode, symbol: SemanticSymbol) -> Result<unit> {
    let program = node.function.get_parent()!.program.get_parent()!
    if node.symbol.get_parent() != null || !ir_local_or_primitive(program, symbol) {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Invalid IR symbol"))
    }
    symbol.ir_users.append(node)
    return Result<unit>.Ok(())
}

func ir_input_allowed(consumer: IrNode, definition: IrNode) -> bool {
    return !(definition.result is None) && consumer.function.get_parent() == definition.function.get_parent()
}

func ir_operand(consumer: IrNode, definition: IrNode) -> Result<unit> {
    if !ir_input_allowed(consumer, definition) {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Invalid IR operand"))
    }
    IrOperand(consumer, definition)
    return Result<unit>.Ok(())
}

func IrOperand.IrOperand(self, consumer: IrNode, definition: IrNode) {
    self.origin = null
    consumer.operands.append(self)
    definition.uses.append(self)
}

func ir_redirect(operand: IrOperand, definition: IrNode) -> Result<unit> {
    if !ir_input_allowed(operand.consumer.get_parent()!, definition) {
        return Result<unit>.Err(Status.error(StatusCode.InvalidArgument, "Invalid IR replacement"))
    }
    let previous = operand.definition.get_parent()
    if previous != definition {
        if previous != null {
            previous!.uses.remove(operand)
        }
        definition.uses.append(operand)
    }
    return Result<unit>.Ok(())
}
