package compiler
import "common"

func ir_matches_release(actual: IrKind, t: SemanticType) -> bool {
    let expected = ir_release_kind(t)
    return ((expected is FreeArray && actual is FreeArray) ||
        (expected is Unref && actual is Unref) ||
        (expected is DropRecord && actual is DropRecord) ||
        (expected is DropEnum && actual is DropEnum) || (expected is DropUnion && actual is DropUnion))
}

func ir_clear_types(program: IrProgram) {
    var index = program.output_types.get_length()
    while index != 0u64 {
        index -= 1u64
        let item = program.output_types.get_at(index)
        if item.kind is Struct {
            let owner: SemanticSymbol = item.class_symbol.get_child()!
            owner.output_id = 0u64
        }
        item.output_managed = false
        program.output_types.remove(item)
    }
}

func ir_validate(program: IrProgram) -> Result<unit> {
    let result = ir_validate_program(program)
    ir_clear_types(program)
    return result
}

func ir_validate_program(program: IrProgram) -> Result<unit> {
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
        var selected = source.body_owners.get_first()
        while selected != null {
            let symbol: SemanticSymbol = selected!
            let body = symbol.ir_body.get_child()
            // Source ownership also records templates and specialized enums.
            // Only executable declarations require a lowered body.
            if ((symbol.kind is SymbolKind.Function || symbol.kind is SymbolKind.Class ||
                symbol.kind is SymbolKind.Field) &&
                (body == null || body!.program.get_parent() != program)) {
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
        if (declaration == null || !ir_same_analysis(program, declaration!) ||
            declaration!.declaring_source.get_parent() == null) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR body owner"))
        }
        let owner = declaration!
        if owner.kind is Class {
            if (owner.member_scope.get_child() == null || owner.semantic_type == null ||
                owner.nominal_type.get_parent() != owner.semantic_type) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid destruction owner"))
            }
        } else if !(owner.kind is Function || owner.kind is Field) || owner.function_scope.get_child() == null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR function declaration"))
        }
        ir_validate_structure(function)?
        ir_validate_operations(function)?
        if owner.kind is Class && !ir_valid_destruction(function, owner) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Incomplete destruction body"))
        }
        ir_validate_execution(function)?
        current = function.program.get_next()
    }
    return Result<unit>.Ok(())
}

// Operation checks establish arity and types, but a missing release has no
// operation to check. Match this straight-line body against the declaration.
func ir_cleanup_matches(next: IrNode?, method: SemanticSymbol, receiver: IrNode) -> bool {
    return (next != null && next!.kind is Call && next!.symbol.get_parent() == method &&
        next!.operands.get_count() == 1u64 && next!.operands.get_first()!.definition.get_parent() == receiver)
}

func ir_valid_destruction(function: IrFunction, owner: SemanticSymbol) -> bool {
    let first = function.body.get_child()!.children.get_first()
    if first == null || !(first!.kind is Local) || first!.symbol.get_parent() != null {
        return false
    }
    let slot: IrNode = first!
    let load = slot.parent.get_next()
    if load == null || !(load!.kind is Load) || load!.operands.get_first()!.definition.get_parent() != slot {
        return false
    }
    let receiver: IrNode = load!
    var next = receiver.parent.get_next()
    let hook = owner.finalizer.get_child()
    if hook != null {
        if !ir_cleanup_matches(next, hook!, receiver) {
            return false
        }
        let call: IrNode = next!
        next = call.parent.get_next()
    }
    var detach = true
    while true {
        var current = owner.roles.get_first()
        while current != null {
            let endpoint = current!
            if (endpoint.role is ParticipantRole.Child) == detach {
                let fragment = semantic_fragment(endpoint)
                if fragment != null {
                    if !ir_cleanup_matches(next, fragment!, receiver) {
                        return false
                    }
                    let call: IrNode = next!
                    next = call.parent.get_next()
                }
            }
            current = endpoint.concrete.get_next()
        }
        if !detach {
            break
        }
        detach = false
    }
    let members = owner.member_scope.get_child()!
    var index = members.fields.get_length()
    while index != 0u64 {
        index -= 1u64
        let field = members.fields.get_at(index)
        if semantic_managed_handle(field) || !semantic_owned_contents(field.semantic_type!) {
            continue
        }
        if (next == null || !(next!.kind is SelectField) || next!.symbol.get_parent() != field ||
            next!.operands.get_first()!.definition.get_parent() != receiver) {
            return false
        }
        let place: IrNode = next!
        next = place.parent.get_next()
        if (next == null || !ir_matches_release(next!.kind, field.semantic_type!) ||
            next!.operands.get_first()!.definition.get_parent() != place) {
            return false
        }
        let release: IrNode = next!
        next = release.parent.get_next()
    }
    // ReclaimObject already checks the owner and slot. No suffix can follow return.
    if next == null || !(next!.kind is ReclaimObject) {
        return false
    }
    let reclaim: IrNode = next!
    next = reclaim.parent.get_next()
    if next == null || !(next!.kind is Constant) {
        return false
    }
    let empty: IrNode = next!
    next = empty.parent.get_next()
    if next == null || !(next!.kind is Return) {
        return false
    }
    let end: IrNode = next!
    return end.parent.get_next() == null && end.operands.get_first()!.definition.get_parent() == empty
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
