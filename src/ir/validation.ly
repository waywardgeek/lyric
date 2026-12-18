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
        let declaration = item.class_symbol.child
        if declaration != null {
            declaration!.output_id = 0u64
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
    let analysis = program.analysis.parent
    if analysis == null || analysis!.compilation.parent == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Detached IR program"))
    }
    // Check even uncalled declarations. A deleted body cannot disappear from
    // inspection simply because no Call happens to select it.
    let compilation = analysis!.compilation.parent!
    for source in compilation.source_files() {
        for symbol in source.body_owners() {
            let body = symbol.ir_body.child
            // Source ownership also records templates and specialized enums.
            // Only executable declarations require a lowered body.
            let producer = (symbol.kind is SymbolKind.Function &&
                semantic_generator(source, symbol.declaration.first!))
            let external = semantic_foreign(symbol)
            if (producer || external || symbol.permanent_class) && body != null {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Unexpected generator, external or permanent class IR body"))
            }
            if ((symbol.kind is SymbolKind.Function || symbol.kind is SymbolKind.Class ||
                (symbol.kind is SymbolKind.Field && semantic_body(symbol) != null)) &&
                !producer && !external && !symbol.permanent_class && symbol.expansion.parent == null &&
                (body == null || body!.program.parent != program)) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR function"))
            }
        }
    }
    for function in program.functions() {
        let declaration = function.declaration.parent
        if (declaration == null || !ir_same_analysis(program, declaration!) ||
            declaration!.declaring_source.parent == null) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR body owner"))
        }
        let owner = declaration!
        if owner.kind is Class {
            if (owner.permanent_class || owner.member_scope.child == null || owner.semantic_type == null ||
                owner.nominal_type.parent != owner.semantic_type) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid destruction owner"))
            }
        } else if !(owner.kind is Function || owner.kind is Field) || owner.function_scope.child == null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR function declaration"))
        }
        ir_validate_structure(function)?
        ir_validate_operations(function)?
        if owner.kind is Class && !ir_valid_destruction(function, owner) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Incomplete destruction body"))
        }
        ir_validate_execution(function)?
    }
    return Result<unit>.Ok(())
}

// Operation checks establish arity and types, but a missing release has no
// operation to check. Match this straight-line body against the declaration.
func ir_cleanup_matches(next: IrNode?, method: SemanticSymbol, receiver: IrNode) -> bool {
    return (next != null && next!.kind is Call && next!.symbol.parent == method &&
        next!.operands.get_count() == 1u64 && next!.operands.first!.definition.parent == receiver)
}

func ir_match_cleanup_roles(owner: SemanticSymbol, receiver: IrNode, var next: IrNode?, detach: bool) -> bool {
    for endpoint in owner.roles() {
        if (endpoint.role is ParticipantRole.Child) == detach {
            let fragment = semantic_fragment(endpoint)
            if fragment != null {
                if !ir_cleanup_matches(next, fragment!, receiver) {
                    return false
                }
                let call: IrNode = next!
                next = call.parent.next
            }
        }
    }
    return true
}

func ir_valid_destruction(function: IrFunction, owner: SemanticSymbol) -> bool {
    let first = function.body.child!.children.first
    if first == null || !(first!.kind is Local) || first!.symbol.parent != null {
        return false
    }
    let slot: IrNode = first!
    let load = slot.parent.next
    if load == null || !(load!.kind is Load) || load!.operands.first!.definition.parent != slot {
        return false
    }
    let receiver: IrNode = load!
    var next = receiver.parent.next
    let hook = owner.finalizer.child
    if hook != null {
        if !ir_cleanup_matches(next, hook!, receiver) {
            return false
        }
        let call: IrNode = next!
        next = call.parent.next
    }
    // Detach as child before cleaning up the remaining roles.
    if !ir_match_cleanup_roles(owner, receiver, next, true) {
        return false
    }
    if !ir_match_cleanup_roles(owner, receiver, next, false) {
        return false
    }
    let members = owner.member_scope.child!
    var index = members.fields.get_length()
    while index != 0u64 {
        index -= 1u64
        let field = members.fields.get_at(index)
        if !semantic_managed_handle(field) && semantic_owned_contents(field.semantic_type!) {
            if (next == null || !(next!.kind is SelectField) || next!.symbol.parent != field ||
                next!.operands.first!.definition.parent != receiver) {
                return false
            }
            let place: IrNode = next!
            next = place.parent.next
            if (next == null || !ir_matches_release(next!.kind, field.semantic_type!) ||
                next!.operands.first!.definition.parent != place) {
                return false
            }
            let release: IrNode = next!
            next = release.parent.next
        }
    }
    // ReclaimObject already checks the owner and slot. No suffix can follow return.
    if next == null || !(next!.kind is ReclaimObject) {
        return false
    }
    let reclaim: IrNode = next!
    next = reclaim.parent.next
    if next == null || !(next!.kind is Constant) {
        return false
    }
    let empty: IrNode = next!
    next = empty.parent.next
    if next == null || !(next!.kind is Return) {
        return false
    }
    let end: IrNode = next!
    return end.parent.next == null && end.operands.first!.definition.parent == empty
}

func ir_validate_structure(function: IrFunction) -> Result<unit> {
    let body = function.body.child
    if body == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR body"))
    }
    let root: IrNode = body!
    if (root.parent.parent != null || root.body_owner.parent != function ||
        !(root.kind is Region && root.role is Body)) {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR body"))
    }
    // A maintained child has exactly one parent. Starting at a parentless
    // root, no child can occur twice. Count the walk to exclude detached drafts.
    var visited = 0u64
    var node: IrNode = root
    do {
        if node.function.parent != function || !node.has_valid_shape() {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR operation placement"))
        }
        let target = node.target.parent
        if node.kind is Leave {
            if target == null || !(target!.kind is Scope) || target!.function.parent != function {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR leave target"))
            }
        } else if target != null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Unexpected IR transfer"))
        }
        for transfer in node.transfers() {
            if (!(node.kind is Scope) || !(transfer.kind is Leave) || transfer.target.parent != node ||
                transfer.function.parent != function) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid reverse IR transfer"))
            }
        }
        visited += 1u64
        for slot in node.operands() {
            let producer = slot.definition.parent
            if slot.consumer.parent != node || producer == null || !ir_input_allowed(node, producer!) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Unresolved or foreign IR operand"))
            }
        }
        var use = node.uses.first
        while use != null {
            let slot: IrOperand = use!
            let consumer = slot.consumer.parent
            if slot.definition.parent != node || consumer == null || consumer!.function.parent != function {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid reverse IR use"))
            }
            use = slot.definition.next
        }
        let first = node.children.first
        if first != null {
            node = first!
        } else {
            while node != root && node.parent.next == null {
                node = node.parent.parent!
            }
            if node != root {
                node = node.parent.next!
            }
        }
    } while node != root
    if visited != function.nodes.get_count() {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Detached IR draft"))
    }
    return Result<unit>.Ok(())
}

class IrNode {
    func has_valid_shape(self) -> bool {
        let parent = self.parent.parent
        if self.kind is Region {
            return parent == null || parent!.kind is If || parent!.kind is While || parent!.kind is Scope
        }
        if parent == null || !(parent!.kind is Region) || !(self.role is None) || self.body_owner.parent != null {
            return false
        }
        if self.kind is Scope {
            let child = self.children.first
            if child == null || child != self.children.last {
                return false
            }
            let body: IrNode = child!
            return body.kind is Region && body.role is Body && body.body_owner.parent == null
        }
        if !(self.kind is If || self.kind is While) {
            return self.children.first == null
        }
        let head = self.children.first
        let tail = self.children.last
        if head == null || tail == null || head == tail {
            return false
        }
        let first: IrNode = head!
        let last: IrNode = tail!
        if first.parent.next != last {
            return false
        }
        if !(first.kind is Region && last.kind is Region) || first.body_owner.parent != null || last.body_owner.parent != null {
            return false
        }
        if self.kind is If {
            return first.role is Then && last.role is Else
        }
        return first.role is Condition && last.role is Body
    }
}
