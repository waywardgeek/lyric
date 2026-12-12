package compiler
import "common"

func ir_validate(program: IrProgram) -> Result<unit> {
    let analysis = program.analysis.get_parent()
    if analysis == null || analysis!.compilation.get_parent() == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Detached IR program"))
    }
    // Check even uncalled declarations. A deleted body cannot disappear from
    // inspection simply because no Call happens to select it.
    let compilation = analysis!.compilation.get_parent()!
    var file = compilation.source_files.get_first()
    while file != null {
        let source: SourceFile = file!
        var selected = source.semantic_functions.get_first()
        while selected != null {
            let symbol: SemanticSymbol = selected!
            let body = symbol.ir_body.get_child()
            if body == null || body!.program.get_parent() != program {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR function"))
            }
            selected = symbol.declaring_source.get_next()
        }
        file = source.sources.get_next()
    }
    var current = program.functions.get_first()
    while current != null {
        let function: IrFunction = current!
        let declaration = function.declaration.get_parent()
        if (declaration == null || !(declaration!.kind is Function) || !ir_same_analysis(program, declaration!) ||
            declaration!.declaring_source.get_parent() == null || declaration!.function_scope.get_child() == null) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR function declaration"))
        }
        ir_validate_structure(function)?
        ir_validate_operations(function)?
        ir_validate_execution(function)?
        current = function.program.get_next()
    }
    return Result<unit>.Ok(())
}

func ir_validate_structure(function: IrFunction) -> Result<unit> {
    let body = function.body.get_child()
    if body == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR body"))
    }
    let root: IrNode = body!
    if (root.parent.get_parent() != null || root.body_owner.get_parent() != function ||
        !(root.kind is Region && root.role is Body)) {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR body"))
    }
    // A maintained child has exactly one parent. Starting at a parentless
    // root, no child can occur twice. Count the walk to exclude detached drafts.
    var visited = 0u64
    var node: IrNode = root
    while true {
        if node.function.get_parent() != function || !ir_valid_shape(node) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR operation placement"))
        }
        visited += 1u64
        var input = node.operands.get_first()
        while input != null {
            let slot: IrOperand = input!
            let producer = slot.definition.get_parent()
            if slot.consumer.get_parent() != node || producer == null || !ir_input_allowed(node, producer!) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Unresolved or foreign IR operand"))
            }
            input = slot.consumer.get_next()
        }
        var use = node.uses.get_first()
        while use != null {
            let slot: IrOperand = use!
            let consumer = slot.consumer.get_parent()
            if slot.definition.get_parent() != node || consumer == null || consumer!.function.get_parent() != function {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid reverse IR use"))
            }
            use = slot.definition.get_next()
        }
        let first = node.children.get_first()
        if first != null {
            node = first!
            continue
        }
        while node != root && node.parent.get_next() == null {
            node = node.parent.get_parent()!
        }
        if node == root {
            break
        }
        node = node.parent.get_next()!
    }
    if visited != function.nodes.get_count() {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Detached IR draft"))
    }
    return Result<unit>.Ok(())
}

func ir_valid_shape(node: IrNode) -> bool {
    let target = node.target.get_parent()
    if node.kind is Break || node.kind is Continue {
        if target == null || !(target!.kind is While) {
            return false
        }
        var enclosing = node.parent.get_parent()
        while enclosing != null && enclosing != target {
            let ancestor: IrNode = enclosing!
            enclosing = ancestor.parent.get_parent()
        }
        if enclosing == null {
            return false
        }
    } else if target != null {
        return false
    }
    let parent = node.parent.get_parent()
    if node.kind is Region {
        return parent == null || parent!.kind is If || parent!.kind is While
    }
    if parent == null || !(parent!.kind is Region) || !(node.role is None) || node.body_owner.get_parent() != null {
        return false
    }
    if !(node.kind is If || node.kind is While) {
        return node.children.get_first() == null
    }
    if node.children.get_count() != 2u64 {
        return false
    }
    let first: IrNode = node.children.get_first()!
    let last: IrNode = node.children.get_last()!
    if !(first.kind is Region && last.kind is Region) || first.body_owner.get_parent() != null || last.body_owner.get_parent() != null {
        return false
    }
    if node.kind is If {
        return first.role is Then && last.role is Else
    }
    return first.role is Condition && last.role is Body
}
