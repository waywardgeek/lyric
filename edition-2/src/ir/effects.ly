package compiler
import "common"

// The initial range is also the traversal's backing capture. The header
// uses it on every attempt, but only the preheader acquires it. An ordinary
// len expression just saves a number and never depends on later storage.
func ir_traversal_range(node: IrNode) -> bool {
    return (node.kind is ArrayLength && node.origin != null && node.origin!.kind is SyntaxKind.For)
}

// Follow storage, not snapshots. A parameter Borrow has no input. A local
// Borrow aliases its only input; neither case creates independent backing.
func ir_storage_root(address: IrNode, var depth: u64) -> IrNode {
    var node = address
    while true {
        if ir_crosses_backing(node) {
            depth += 1u64
        } else if !(node.kind is AddressOf || node.kind is SelectTuple || node.kind is SelectStruct || (node.kind is Borrow && node.operands.get_first() != null)) {
            return node
        }
        node = node.operands.get_first()!.definition.get_parent()!
    }
    return node
}

// Validated calls and their declarations have the same ordered parameter prefix.
func ir_actual(call: IrNode, formal: SemanticSymbol) -> IrNode {
    var parameter = call.symbol.get_parent()!.parameters.get_first()!
    var slot = call.operands.get_first()!
    while parameter != formal {
        parameter = parameter.parameter_function.get_next()!
        slot = slot.consumer.get_next()!
    }
    return slot.definition.get_parent()!
}

// Only the local walk records executed interior captures. In focused
// summary walks, invalid means a cause occurred, not that storage died.
func ir_track_selection(node: IrNode) {
    var level = 0u64
    let root = ir_storage_root(node, level)
    if level != 0u64 || root.kind is SelectField || root.kind is Local {
        root.selections.append(node)
        node.storage_seen = true
    }
}

// The sibling or loop exit can restore a selection invalidated on another
// path. Never resolve provenance of an unexecuted (possibly cyclic) draft.
func ir_restore_selection(node: IrNode, invalid: bool) {
    if node.storage_invalid == invalid { return }
    node.storage_invalid = invalid
    if !node.storage_seen { return }
    if invalid {
        node.storage_root.get_parent()!.selections.remove(node)
    } else {
        ir_track_selection(node)
    }
}

// If the miss yields the tested value unchanged, it can only yield false.
// Prove the immediate consumer from execution and operands, never source labels.
func ir_guard_pair(control: IrNode, miss: IrNode) -> bool {
    let next = control.parent.get_next()
    if next == null || !(next!.kind is If) || next!.operands.get_first()!.definition.get_parent() != control {
        return false
    }
    let exit = miss.children.get_first()!
    return (exit == miss.children.get_last() && exit.kind is Yield &&
        exit.operands.get_first()!.definition.get_parent() == control.operands.get_first()!.definition.get_parent())
}

// A condition may release iteration owners on failure. Separate the paths
// only when the condition immediately yields a branch that forwards its
// own test on both arms. No source-level assumption about other joins.
func ir_condition_gate(condition: IrNode, branch: IrNode) -> bool {
    let result = condition.children.get_last()!
    if !(branch.kind is If) || !(result.kind is Yield) || branch.parent.get_next() != result {
        return false
    }
    if result.operands.get_first()!.definition.get_parent() != branch {
        return false
    }
    let test = branch.operands.get_first()!.definition.get_parent()
    let yes = branch.children.get_first()!.children.get_last()
    let no = branch.children.get_last()!.children.get_last()
    return (yes != null && no != null && yes!.kind is Yield && no!.kind is Yield &&
        yes!.operands.get_first()!.definition.get_parent() == test &&
        no!.operands.get_first()!.definition.get_parent() == test)
}

enum IrStorageStep { Enter, Guard, ElseArm, Join, Backedge, Repeat, Leave, Mutate, Clear }

// A focused walk tracks whether this one cause has occurred since each
// address was captured. Never chase operands of unexecuted definitions.
func ir_storage_step(function: IrFunction, step: IrStorageStep, index: u64) -> bool {
    var changed = false
    var cursor = function.captures.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        cursor = node.tracking_function.get_next()
        match step {
            Enter => {
                node.storage_frames.push(IrStorageFrame {
                    active: node.storage_active, incoming: node.storage_invalid, joined: false, backedge: false,
                    occupied: node.occupied, joined_occupied: false, back_occupied: false,
                    dead: node.object_dead, joined_dead: false, back_dead: false,
                    local_backing: node.local_backing, joined_local_backing: false, back_local_backing: false,
                    global_backing: node.global_backing, joined_global_backing: false, back_global_backing: false,
                    unavailable: node.unavailable, joined_unavailable: false, back_unavailable: false
                })
            }
            Guard => {
                // The current path is the miss, and joined describes the hit.
                // Reuse this frame: the next Else sees both, Then only the hit.
                let frame_slot = node.storage_frames[index]
                let hit = copy frame_slot
                node.storage_frames[index] = IrStorageFrame {
                    active: hit.active, incoming: node.storage_invalid || hit.joined, joined: false, backedge: false,
                    occupied: node.occupied || hit.joined_occupied, joined_occupied: false, back_occupied: false,
                    dead: node.object_dead || hit.joined_dead, joined_dead: false, back_dead: false,
                    local_backing: node.local_backing || hit.joined_local_backing, joined_local_backing: false, back_local_backing: false,
                    global_backing: node.global_backing || hit.joined_global_backing, joined_global_backing: false, back_global_backing: false,
                    unavailable: node.unavailable || hit.joined_unavailable, joined_unavailable: false, back_unavailable: false
                }
                node.object_dead = hit.joined_dead
                node.local_backing = hit.joined_local_backing
                node.global_backing = hit.joined_global_backing
                node.unavailable = hit.joined_unavailable
                node.occupied = hit.joined_occupied
                node.storage_active = hit.active
                ir_restore_selection(node, hit.joined)
            }
            ElseArm => {
                node.object_dead = node.storage_frames[index].dead
                node.local_backing = node.storage_frames[index].local_backing
                node.global_backing = node.storage_frames[index].global_backing
                node.unavailable = node.storage_frames[index].unavailable
                node.occupied = node.storage_frames[index].occupied
                node.storage_active = node.storage_frames[index].active
                ir_restore_selection(node, node.storage_frames[index].incoming)
            }
            Join => {
                if node.object_dead { node.storage_frames[index].joined_dead = true }
                if node.local_backing { node.storage_frames[index].joined_local_backing = true }
                if node.global_backing { node.storage_frames[index].joined_global_backing = true }
                if node.unavailable { node.storage_frames[index].joined_unavailable = true }
                if node.occupied { node.storage_frames[index].joined_occupied = true }
                if node.storage_invalid { node.storage_frames[index].joined = true }
            }
            Backedge => {
                if node.object_dead { node.storage_frames[index].back_dead = true }
                if node.local_backing { node.storage_frames[index].back_local_backing = true }
                if node.global_backing { node.storage_frames[index].back_global_backing = true }
                if node.unavailable { node.storage_frames[index].back_unavailable = true }
                if node.occupied { node.storage_frames[index].back_occupied = true }
                if node.storage_invalid { node.storage_frames[index].backedge = true }
            }
            Repeat => {
                if node.storage_frames[index].back_dead && !node.storage_frames[index].dead {
                    node.storage_frames[index].dead = true
                    changed = true
                }
                if node.storage_frames[index].back_local_backing && !node.storage_frames[index].local_backing {
                    node.storage_frames[index].local_backing = true
                    changed = true
                }
                if node.storage_frames[index].back_global_backing && !node.storage_frames[index].global_backing {
                    node.storage_frames[index].global_backing = true
                    changed = true
                }
                if node.storage_frames[index].back_unavailable && !node.storage_frames[index].unavailable {
                    node.storage_frames[index].unavailable = true
                    changed = true
                }
                node.object_dead = node.storage_frames[index].dead
                node.local_backing = node.storage_frames[index].local_backing
                node.global_backing = node.storage_frames[index].global_backing
                node.unavailable = node.storage_frames[index].unavailable
                if node.storage_frames[index].back_occupied && !node.storage_frames[index].occupied {
                    node.storage_frames[index].occupied = true
                    changed = true
                }
                node.occupied = node.storage_frames[index].occupied
                node.storage_active = node.storage_frames[index].active
                if node.storage_frames[index].backedge && !node.storage_frames[index].incoming {
                    node.storage_frames[index].incoming = true
                    changed = true
                }
                ir_restore_selection(node, node.storage_frames[index].incoming)
            }
            Leave => {
                node.object_dead = node.storage_frames[index].joined_dead
                node.local_backing = node.storage_frames[index].joined_local_backing
                node.global_backing = node.storage_frames[index].joined_global_backing
                node.unavailable = node.storage_frames[index].joined_unavailable
                node.occupied = node.storage_frames[index].joined_occupied
                node.storage_active = node.storage_frames[index].active
                ir_restore_selection(node, node.storage_frames[index].joined)
                node.storage_frames.truncate(index)
            }
            Mutate => {
                // Only these paths can reach a formal Borrow. Counted
                // values share the list for occupancy, not address order.
                if node.kind is Borrow || node.kind is SelectIndex || node.kind is SelectTuple || node.kind is SelectStruct {
                    node.storage_invalid = true
                }
            }
            Clear => {
                node.object_dead = false
                node.local_backing = false
                node.global_backing = false
                node.unavailable = false
                node.occupied = false
                function.captures.remove(node)
                cursor = function.captures.get_first()
                node.storage_active = false
                let root = node.storage_root.get_parent()
                if root != null { root!.selections.remove(node) }
                node.storage_seen = false
                node.storage_invalid = false
                node.storage_frames.truncate(0u64)
            }
        }
    }
    return changed
}

func ir_require_path(focus: LifetimeEffect, address: IrNode, offset: u64) {
    var depth = offset
    let root = ir_storage_root(address, depth)
    let changed = focus.storage_root.get_parent()!
    // Only a formal can acquire a different root at the next call boundary.
    if ((root.kind is Borrow || (root.kind is Global && changed.kind is Parameter)) &&
        root.symbol.get_parent() != changed) {
        lifetime_require(focus, root.symbol.get_parent()!, depth)
    }
}

func ir_mutation(function: IrFunction, address: IrNode, offset: u64,
    focus: LifetimeEffect?, call: IrNode?, imported: LifetimeEffect?) {
    var depth = offset
    let root = ir_storage_root(address, depth)
    if root.kind is SelectField {
        // Initialization of this constructor's own fresh slot cannot
        // replace a caller's payload. A different receiver still can.
        let receiver = root.operands.get_first()!.definition.get_parent()!
        let declaration = function.declaration.get_parent()!
        if declaration.kind is Function && semantic_constructor(declaration) != null && receiver.kind is Load {
            let slot = receiver.operands.get_first()!.definition.get_parent()!
            if slot == function.body.get_child()!.children.get_first() { return }
        }
    } else if !(root.kind is Borrow || root.kind is Global) {
        return
    }
    ir_export_mutation(function, root.symbol.get_parent()!, depth, LifetimeCause.Payload, focus, call, imported)
}

func ir_export_mutation(function: IrFunction, parameter: SemanticSymbol, depth: u64, cause: LifetimeCause,
    focus: LifetimeEffect?, call: IrNode?, imported: LifetimeEffect?) {
    if focus == null {
        lifetime_effect(function.declaration.get_parent()!, parameter, depth, cause)
        return
    }
    if parameter != focus!.storage_root.get_parent()! || depth != focus!.depth || !same_cause(cause, focus!.cause) { return }
    if imported != null {
        var cursor = imported!.requirements.get_first()
        while cursor != null {
            let requirement: LifetimeRequirement = cursor!
            let used = requirement.parameter.get_parent()!
            if used.kind is Global {
                if parameter.kind is Parameter {
                    lifetime_require(focus!, used, requirement.depth)
                }
            } else {
                ir_require_path(focus!, ir_actual(call!, used), requirement.depth)
            }
            cursor = requirement.effect.get_next()
        }
    }
    ir_storage_step(function, IrStorageStep.Mutate, 0u64)
}

func ir_effect_overlaps(call: IrNode, effect: LifetimeEffect) -> bool {
    var pending = effect.requirements.get_first()
    if pending == null { return false }
    var depth = effect.depth
    let changed = effect.storage_root.get_parent()!
    var root: IrNode? = null
    var field: SemanticSymbol? = null
    if changed.kind is Field || changed.kind is Global {
        field = changed
    } else if !(changed.kind is Class) {
        root = ir_storage_root(ir_actual(call, changed), depth)
        if root!.kind is SelectField || root!.kind is Global { field = root!.symbol.get_parent() }
    }
    while pending != null {
        let requirement: LifetimeRequirement = pending!
        pending = requirement.effect.get_next()
        let path = requirement.parameter.get_parent()!
        if path.kind is Global {
            if field == path && requirement.depth > depth { return true }
        } else if ir_actual_overlaps(call, path, requirement.depth, root, field, depth, effect) {
            return true
        }
    }
    return false
}

func ir_actual_overlaps(call: IrNode, path: SemanticSymbol, offset: u64, root: IrNode?,
    field: SemanticSymbol?, depth: u64, effect: LifetimeEffect) -> bool {
    let changed = effect.storage_root.get_parent()!
    let used = ir_actual(call, path)
    var selected = offset
    let origin = ir_storage_root(used, selected)
    if changed.kind is Class {
        if origin.kind is SelectField && (selected == 0u64 || effect.cause is Destruction) {
            let member = origin.symbol.get_parent()!
            if member.field_scope.get_parent()!.class_owner.get_parent() == changed { return true }
        }
    } else if selected > depth {
        if origin == root || (field != null && origin.symbol.get_parent() == field) {
            return true
        }
        // A transfer preserves the address but changes which global can
        // release its backing. Test this before applying the call's effects.
        if used.global_backing && field != null && field!.backing_focus {
            return true
        }
    }
    return false
}

// Requirements compare the paths at the call boundary, before any outgoing
// mutation is applied. A descriptor survives changes to its own payload.
func ir_call_overlaps(call: IrNode) -> bool {
    var cursor = call.symbol.get_parent()!.storage_effects.get_first()
    while cursor != null {
        let effect: LifetimeEffect = cursor!
        if ir_effect_overlaps(call, effect) { return true }
        cursor = effect.function.get_next()
    }
    return false
}

func ir_destination_use(kind: IrKind) -> bool {
    return (kind is Store || kind is ArrayReserve || kind is ArrayResize ||
        kind is ArrayTruncate || kind is ArrayPush)
}

// Protection spans evaluation of the remaining inputs. A capture belongs to
// the enclosing region; leaving an abandoned arm restores its entry selections.
func ir_protected_capture(node: IrNode) -> bool {
    if !(node.kind is SelectIndex || (node.kind is Borrow && node.symbol.get_parent() == null)) {
        return false
    }
    var cursor = node.uses.get_first()
    while cursor != null {
        let slot: IrOperand = cursor!
        let consumer = slot.consumer.get_parent()!
        if ir_destination_use(consumer.kind) && slot == consumer.operands.get_first() {
            return true
        }
        cursor = slot.definition.get_next()
    }
    return false
}

func ir_storage_error(function: IrFunction, node: IrNode, slot: IrOperand?, active: bool) -> Result<unit> {
    var origin = node.origin
    if slot != null && slot!.origin != null { origin = slot!.origin }
    if origin == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing storage diagnostic origin"))
    }
    // The selected operand can belong to a separate body or inlined producer.
    let body = semantic_body_source(function.declaration.get_parent()!)
    let source = semantic_site_source(body, origin!)
    let analysis = function.program.get_parent()!.analysis.get_parent()!
    let position = semantic_position(source, origin!)
    if active {
        return Result<unit>.Err(semantic_error(analysis, source, position, 324u32,
            "Cannot modify an array while its storage is selected."))
    }
    return Result<unit>.Err(semantic_error(analysis, source, position, 326u32,
        "Borrowed storage may have been invalidated."))
}

func ir_invalidate(address: IrNode, offset: u64) -> bool {
    var depth = offset
    let root = ir_storage_root(address, depth)
    if root.kind is SelectField || root.kind is Global {
        return ir_invalidate_shared(root.function.get_parent()!, root.symbol.get_parent()!, depth)
    }
    return ir_invalidate_children(root, depth)
}

// Two different selections can name the same field or global. Follow only its
// actual users; selections in other functions have no local history here.
func ir_invalidate_shared(function: IrFunction, field: SemanticSymbol, depth: u64) -> bool {
    if field.backing_focus {
        var capture = function.captures.get_first()
        while capture != null {
            let selected: IrNode = capture!
            capture = selected.tracking_function.get_next()
            if selected.global_backing && !selected.storage_invalid {
                var level = 0u64
                ir_storage_root(selected, level)
                if level > depth {
                    if selected.storage_active { return false }
                    ir_restore_selection(selected, true)
                }
            }
        }
    }
    var current = field.ir_users.get_first()
    while current != null {
        let place: IrNode = current!
        if place.function.get_parent() == function && !ir_invalidate_children(place, depth) {
            return false
        }
        current = place.symbol.get_next()
    }
    return true
}

func ir_below_depth(root: IrNode, selected: IrNode, depth: u64) -> bool {
    if depth == 0u64 && !(root.kind is SelectField || root.kind is Local) { return true }
    var level = 0u64
    ir_storage_root(selected, level)
    return level > depth
}

func ir_invalidate_children(root: IrNode, depth: u64) -> bool {
    var cursor = root.selections.get_first()
    while cursor != null {
        let selected: IrNode = cursor!
        // Removal detaches without destruction in this fixed arena.
        cursor = selected.storage_root.get_next()
        if (!(root.kind is Local) || selected.local_backing) && ir_below_depth(root, selected, depth) {
            if selected.storage_active { return false }
            root.selections.remove(selected)
            selected.storage_invalid = true
        }
    }
    return true
}

func ir_leaf_class(node: IrNode) -> SemanticSymbol? {
    let selected = node.semantic_type.get_parent()
    if selected == null { return null }
    var leaf: SemanticType = selected!
    while leaf.element.get_parent() != null {
        leaf = leaf.element.get_parent()!
    }
    return leaf.class_symbol.get_child()
}

// A proper inline component cannot have its enclosing record type.
func ir_whole_slot(root: IrNode, slot: IrNode, depth: u64) -> bool {
    return depth == 0u64 && root.semantic_type.get_parent() == slot.semantic_type.get_parent()
}

func ir_occupied(node: IrNode) -> bool {
    var depth = 0u64
    return ir_storage_root(node, depth).occupied
}

// Only a whole-holder write can prove the last leaf is gone. A store
// through an index can populate the root without replacing every sibling.
func ir_occupancy(node: IrNode) {
    if node.kind is Store || node.kind is ArrayPush {
        let target = node.operands.get_first()!.definition.get_parent()!
        if !semantic_has_counted(target.semantic_type.get_parent()!) { return }
        var depth = 0u64
        let root = ir_storage_root(target, depth)
        let value = node.operands.get_last()!.definition.get_parent()!
        if node.kind is Store && ir_whole_slot(root, target, depth) {
            root.occupied = ir_occupied(value)
        } else if ir_occupied(value) {
            root.occupied = true
        }
        return
    }
    let selected = node.semantic_type.get_parent()
    if selected == null || !semantic_has_counted(selected!) { return }
    if node.kind is Local {
        let symbol = node.symbol.get_parent()
        node.occupied = symbol == null || ir_external_parameter(symbol!)
    } else if node.kind is Borrow {
        node.occupied = node.operands.get_first() == null
    } else if node.kind is NewArray || node.kind is NewTuple || node.kind is NewStruct || node.kind is EnumValue || node.kind is UnionValue {
        node.occupied = false
        var current = node.operands.get_first()
        while current != null && !node.occupied {
            let input: IrOperand = current!
            node.occupied = ir_occupied(input.definition.get_parent()!)
            current = input.consumer.get_next()
        }
    } else if node.kind is NullHandle {
        // Initialized and readable, but releasing null cannot run a hook.
        node.occupied = false
    } else if node.kind is Copy || node.kind is Move {
        let source = node.operands.get_first()!.definition.get_parent()!
        node.occupied = ir_occupied(source)
        if node.kind is Move { source.occupied = false }
    } else if node.kind is Global || node.result is Value || node.result is Place {
        // A global address, like a field, can already hold counted leaves.
        // A previous call may have populated it before this selection.
        node.occupied = true
    }
}

// The destructor keeps this exact receiver allocated until reclamation.
// Neither a field selected through it nor another local has that guarantee.
func ir_teardown_slot(function: IrFunction) -> IrNode? {
    let declaration = function.declaration.get_parent()!
    if declaration.kind is Class || semantic_fragment_owner(declaration) != null {
        return function.body.get_child()!.children.get_first()
    }
    return null
}

func ir_active_receiver(slot: IrNode?, value: IrNode) -> bool {
    return (slot != null && (value == slot ||
        (value.kind is Load && value.operands.get_first()!.definition.get_parent() == slot)))
}

// The consumer borrows the child even on a path that immediately returns.
// Crossing a cloned producer resumes the search at its expansion site, not
// inside that site's consumer. An outer visit can still be suspended there.
func ir_visiting(node: IrNode, affected: SemanticType?, binding: SyntaxNode?) -> bool {
    var current = node.origin
    while current != null {
        let child: SyntaxNode = current!
        current = child.parent.get_parent()
        if current != null {
            let parent: SyntaxNode = current!
            if parent.kind is SyntaxKind.Function {
                current = ir_generation_site(child)
            } else if parent.expansion.get_child() != null && parent.children.get_last() == child {
                let producer = parent.expansion.get_child()!.producer.get_parent()!
                if (producer.application.get_parent() != null && producer.semantic_type == affected &&
                    (binding == null || parent.children.get_first() == binding)) {
                    return true
                }
            }
        }
    }
    return false
}

// A Place captures a receiver, not a field address. Allocation can
// move the field without killing the receiver. Destruction cannot.
func ir_class_effect(function: IrFunction, node: IrNode, affected: SemanticSymbol,
    cause: LifetimeCause) -> Result<unit> {
    let destroys = cause is Destruction
    if destroys && ir_visiting(node, affected.semantic_type, null) {
        return ir_object_error(function, node)
    }
    let ends_instance = destroys && !affected.counted_class
    let receiver = ir_teardown_slot(function)
    var current = function.captures.get_first()
    while current != null {
        let holder: IrNode = current!
        current = holder.tracking_function.get_next()
        if holder.kind is SelectField {
            let owner = holder.symbol.get_parent()!.field_scope.get_parent()!.class_owner.get_parent()
            if owner == affected {
                if ends_instance { holder.object_dead = true }
                // Growth can move a descriptor, not its separately allocated
                // payload. Only follow selections made on an executed path.
                var selected = holder.selections.get_first()
                while selected != null {
                    let address: IrNode = selected!
                    selected = address.storage_root.get_next()
                    var depth = 0u64
                    ir_storage_root(address, depth)
                    if destroys || depth == 0u64 {
                        ir_restore_selection(address, true)
                    }
                }
            }
        } else if (ends_instance && !ir_active_receiver(receiver, holder) &&
            semantic_ordinary_handle(holder.semantic_type.get_parent()!, affected)) {
            holder.object_dead = true
        }
    }
    return Result<unit>.Ok(())
}

func ir_object_error(function: IrFunction, node: IrNode) -> Result<unit> {
    if node.origin == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing object diagnostic origin"))
    }
    let body = semantic_body_source(function.declaration.get_parent()!)
    let source = semantic_site_source(body, node.origin!)
    let analysis = function.program.get_parent()!.analysis.get_parent()!
    let position = semantic_position(source, node.origin!)
    return Result<unit>.Err(semantic_error(analysis, source, position, 330u32,
        "Object reference may have been invalidated."))
}

func ir_object_input(function: IrFunction, node: IrNode, input: IrOperand) -> Result<unit> {
    let value = input.definition.get_parent()!
    let kind = value.semantic_type.get_parent()!.kind
    // A later argument can destroy a captured object even if its handle is optional.
    if value.result is Value && !(kind is Class || kind is Nullable || kind is Enum || kind is Union || semantic_aggregate(kind)) {
        return Result<unit>.Ok(())
    }
    var depth = 0u64
    let root = ir_storage_root(value, depth)
    // Empty cleanup is harmless. Whole stores initialize even through
    // aliases. An indexed store still needs its containing array.
    if !(root.kind is SelectField) && ir_whole_slot(root, value, depth) {
        if node.kind is DropRecord || node.kind is DropEnum || node.kind is DropUnion || node.kind is FreeArray || node.kind is Unref {
            if ir_owner(root) { root.unavailable = true }
            return Result<unit>.Ok(())
        }
        if node.kind is Store && input == node.operands.get_first() {
            root.unavailable = false
            root.object_dead = false
            return Result<unit>.Ok(())
        }
    }
    // An already selected element needs the transferred backing, not the
    // emptied descriptor. A new index still reads that descriptor at depth zero.
    if root.unavailable && !(root.kind is Local && depth != 0u64) {
        if root.kind is Local && root.symbol.get_parent()!.owns_aggregate {
            var origin = node.origin
            if input.origin != null { origin = input.origin }
            let body = semantic_body_source(function.declaration.get_parent()!)
            let source = semantic_site_source(body, origin!)
            let analysis = function.program.get_parent()!.analysis.get_parent()!
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, origin!), 307u32,
                "Aggregate owner was transferred and must be reinitialized before use."))
        }
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Unavailable IR holder"))
    }
    if node.kind is DestroyObject && ir_active_receiver(ir_teardown_slot(function), value) {
        let source = function.declaration.get_parent()!.declaring_source.get_parent()!
        let analysis = function.program.get_parent()!.analysis.get_parent()!
        let position = semantic_position(source, node.origin!)
        return Result<unit>.Err(semantic_error(analysis, source, position, 334u32,
            "A teardown fragment may not destroy its active receiver."))
    }
    if root.object_dead { return ir_object_error(function, node) }
    if node.kind is Move {
        root.unavailable = true
        // Restoring the holder later must not revive its old descriptor aliases.
        if root.kind is Local {
            var cursor = root.selections.get_first()
            while cursor != null {
                let selected: IrNode = cursor!
                cursor = selected.storage_root.get_next()
                if !ir_below_depth(root, selected, 0u64) {
                    ir_restore_selection(selected, true)
                }
            }
        }
    }
    return Result<unit>.Ok(())
}

func ir_object_inputs(function: IrFunction, node: IrNode) -> Result<unit> {
    for input in node.operands() {
        ir_object_input(function, node, input)?
    }
    if node.kind is Return {
        let declaration = function.declaration.get_parent()!
        if declaration.kind is Function && semantic_constructor(declaration) != null {
            let receiver = function.body.get_child()!.children.get_first()!
            if receiver.object_dead { return ir_object_error(function, node) }
        }
    }
    return Result<unit>.Ok(())
}

// Discover writes through the same call and destruction edges as storage effects.
// Only the local pass diagnoses the execution site, after summaries converge.
func ir_link_write(function: IrFunction, node: IrNode, local: bool) -> Result<unit> {
    let declaration = function.declaration.get_parent()!
    if !local {
        if !function.writes_links {
            function.writes_links = true
            lifetime_schedule_callers(declaration)
        }
    } else if !(semantic_operation(declaration) is None) {
        var current = node.origin
        while current != null {
            let site: SyntaxNode = current!
            if site.kind is Prepare {
                let source = declaration.declaring_source.get_parent()!
                let analysis = function.program.get_parent()!.analysis.get_parent()!
                let position = semantic_position(source, node.origin!)
                return Result<unit>.Err(semantic_error(analysis, source, position, 308u32,
                    "Preparation cannot modify relationship links."))
            }
            current = site.parent.get_parent()
        }
    }
    return Result<unit>.Ok(())
}

func ir_import_effects(function: IrFunction, node: IrNode, focus: LifetimeEffect?,
    local: bool, callee: SemanticSymbol?) -> Result<unit> {
    // Even a hookless destructor ends an instance. Recording the effect
    // first also subscribes this caller to later changes in that body.
    if node.kind is NewObject || (callee != null && callee!.kind is Class) {
        var affected = callee
        var cause = LifetimeCause.Destruction
        if node.kind is NewObject {
            affected = node.symbol.get_parent()
            cause = LifetimeCause.Growth
        }
        if local {
            ir_class_effect(function, node, affected!, cause)?
        } else {
            ir_export_mutation(function, affected!, 0u64, cause, focus, null, null)
        }
    }
    if callee != null {
        let body = callee!.ir_body.get_child()
        if body != null && body!.writes_links {
            ir_link_write(function, node, local)?
        }
        var current = callee!.storage_effects.get_first()
        while current != null {
            let effect: LifetimeEffect = current!
            let changed = effect.storage_root.get_parent()!
            if changed.kind is Class {
                if local {
                    ir_class_effect(function, node, changed, effect.cause)?
                } else {
                    ir_export_mutation(function, changed, 0u64, effect.cause, focus, node, effect)
                }
            } else if changed.kind is Field || changed.kind is Global {
                if local {
                    if !ir_invalidate_shared(function, changed, effect.depth) {
                        return ir_storage_error(function, node, null, true)
                    }
                } else {
                    ir_export_mutation(function, changed, effect.depth, effect.cause, focus, node, effect)
                }
            } else {
                let actual = ir_actual(node, changed)
                if semantic_has_counted(actual.semantic_type.get_parent()!) {
                    var depth = 0u64
                    let root = ir_storage_root(actual, depth)
                    root.occupied = true
                }
                if local {
                    if !ir_invalidate(actual, effect.depth) {
                        return ir_storage_error(function, node, null, true)
                    }
                } else {
                    ir_mutation(function, actual, effect.depth, focus, node, effect)
                }
            }
            current = effect.function.get_next()
        }
    }
    return Result<unit>.Ok(())
}

func ir_release_effects(function: IrFunction, node: IrNode, focus: LifetimeEffect?,
    local: bool, t: SemanticType) -> Result<unit> {
    // Importing effects can ask another contents question. Finish the
    // type walk first; no symbol can retire during this IR pass.
    var classes: [SemanticSymbol] = []
    semantic_release_classes(t, classes)
    var index = 0u64
    while index < len(classes) {
        let owner: SemanticSymbol = classes[index]
        ir_import_effects(function, node, focus, local, owner)?
        index += 1u64
    }
    return Result<unit>.Ok(())
}

func ir_link_destination(address: IrNode) -> bool {
    var depth = 0u64
    let root = ir_storage_root(address, depth)
    return root.kind is SelectField && semantic_managed_link(root.symbol.get_parent()!)
}

// Once forwarded, the callee sees a formal, not the protected field. Check
// permission where both the actual storage and the formal mode are known.
func ir_grants_link_write(node: IrNode) -> bool {
    if node.kind is Borrow && node.operands.get_first() != null {
        let alias = node.symbol.get_parent()
        if alias != null && !alias!.read_only_storage {
            return ir_link_destination(node.operands.get_first()!.definition.get_parent()!)
        }
    } else if node.kind is Call {
        let target = node.symbol.get_parent()!
        if !(target.builtin is None) {
            return false
        }
        var input = node.operands.get_first()
        var parameter = target.parameters.get_first()
        while input != null && parameter != null {
            let slot: IrOperand = input!
            let argument = slot.definition.get_parent()!
            let formal: SemanticSymbol = parameter!
            if (argument.result is Address && !formal.read_only_storage &&
                ir_link_destination(argument)) {
                return true
            }
            input = slot.consumer.get_next()
            parameter = formal.parameter_function.get_next()
        }
    } else if (node.kind is Store || node.kind is ArrayReserve || node.kind is ArrayResize ||
        node.kind is ArrayTruncate || node.kind is ArrayPush) {
        return ir_link_destination(node.operands.get_first()!.definition.get_parent()!)
    }
    return false
}

func ir_storage_effects(function: IrFunction, node: IrNode, focus: LifetimeEffect?, local: bool) -> Result<unit> {
    if focus != null || local {
        for operand in node.operands() {
            let address = operand.definition.get_parent()!
            if address.storage_invalid {
                if local {
                    return ir_storage_error(function, node, operand, false)
                }
                ir_require_path(focus!, address, 0u64)
            }
        }
        if node.result is Address || ir_traversal_range(node) {
            node.storage_active = local && ir_protected_capture(node)
            if local && !node.storage_seen && !(node.kind is Local) {
                ir_track_selection(node)
            }
            ir_restore_selection(node, false)
            if local && node.storage_seen {
                var level = 0u64
                let root = ir_storage_root(node, level)
                if root.kind is Local && level != 0u64 {
                    let base: IrNode = node.operands.get_first()!.definition.get_parent()!
                    var prior = 0u64
                    ir_storage_root(base, prior)
                    node.local_backing = prior == 0u64 || base.local_backing
                    node.global_backing = prior != 0u64 && base.global_backing
                }
            }
        }
    }
    if local {
        ir_object_inputs(function, node)?
        if ir_owner(node) {
            node.unavailable = node.kind is Local && !ir_external_parameter(node.symbol.get_parent()!)
        }
        if node.kind is Call && ir_call_overlaps(node) {
            return ir_storage_error(function, node, null, false)
        }
        if ir_destination_use(node.kind) {
            let target: IrNode = node.operands.get_first()!.definition.get_parent()!
            target.storage_active = false
        }
    }
    if local && node.kind is Store {
        let owner = ir_transfer_owner(node)
        if owner != null {
            // The previous global was released before this store. Transfer only
            // selections still reachable through the incoming local on this path.
            let target: IrNode = node.operands.get_first()!.definition.get_parent()!
            let focused = target.symbol.get_parent()!.backing_focus
            let holder: IrNode = owner!
            var cursor = holder.selections.get_first()
            while cursor != null {
                let selected: IrNode = cursor!
                cursor = selected.storage_root.get_next()
                if selected.local_backing {
                    selected.local_backing = false
                    if focused { selected.global_backing = true }
                }
            }
        }
    }
    ir_occupancy(node)
    if focus == null && (local || !function.writes_links) && ir_grants_link_write(node) {
        ir_link_write(function, node, local)?
    }
    if node.kind is Call || node.kind is CallInitializer || node.kind is DestroyObject {
        ir_import_effects(function, node, focus, local, node.symbol.get_parent())?
    } else if node.kind is NewObject {
        ir_import_effects(function, node, focus, local, null)?
    } else if node.kind is MembershipRelease {
        // The attachment, not the parameter slot, can be the last owner.
        let child = node.operands.get_first()!.definition.get_parent()!
        ir_release_effects(function, node, focus, local, child.semantic_type.get_parent()!)?
    } else if (node.kind is Unref || node.kind is DropRecord || node.kind is DropEnum || node.kind is DropUnion || node.kind is FreeArray ||
        node.kind is ArrayResize || node.kind is ArrayTruncate) {
        let holder = node.operands.get_first()!.definition.get_parent()!
        var depth = 0u64
        let root = ir_storage_root(holder, depth)
        if root.occupied {
            if (ir_whole_slot(root, holder, depth) &&
                (node.kind is DropRecord || node.kind is DropEnum || node.kind is DropUnion || node.kind is FreeArray || node.kind is Unref)) {
                root.occupied = false
            }
            ir_release_effects(function, node, focus, local, holder.semantic_type.get_parent()!)?
        }
    }
    // Establish the result after applying effects to earlier values.
    if local { node.object_dead = false }
    if (node.kind is DropRecord || node.kind is DropEnum || node.kind is DropUnion || node.kind is FreeArray || node.kind is ArrayReserve || node.kind is ArrayResize ||
        node.kind is ArrayTruncate || node.kind is ArrayPush) {
        let address = node.operands.get_first()!.definition.get_parent()!
        if local {
            if !ir_invalidate(address, 0u64) {
                return ir_storage_error(function, node, node.operands.get_first(), true)
            }
        } else {
            ir_mutation(function, address, 0u64, focus, null, null)
        }
    }
    return Result<unit>.Ok(())
}

struct IrLifetimeFrame {
    control: IrNode,
    continues: bool,
}

// A null successor finishes the current region, not necessarily the walk.
// Keep the frame while switching children or repeating a loop. Pop it only
// after merging every path that reaches the parent.
func ir_finish_region(function: IrFunction, tracking: bool, var frames: [IrLifetimeFrame],
    var region: IrNode, var continuing: bool) -> IrNode? {
    let top = len(frames) - 1u64
    let control: IrNode = frames[top].control
    if (tracking && continuing && frames[top].continues && region.role is Else &&
        ir_guard_pair(control, region)) {
        ir_storage_step(function, IrStorageStep.Guard, top)
        let branch = control.parent.get_next()!
        frames[top] = IrLifetimeFrame { control: branch, continues: false }
        region = branch.children.get_first()!
        return region.children.get_first()
    }
    if tracking && continuing {
        if control.kind is While && !(region.role is Condition) {
            ir_storage_step(function, IrStorageStep.Backedge, top)
        } else if (region.role is Else && top > 0u64 && frames[top - 1u64].control.kind is While &&
            ir_condition_gate(frames[top - 1u64].control.children.get_first()!, control)) {
            // Save failure directly at loop exit. Leave restores only success.
            ir_storage_step(function, IrStorageStep.Join, top - 1u64)
        } else if region.role is Condition {
            let gate = region.children.get_last()!.operands.get_first()!.definition.get_parent()
            if gate == null || !ir_condition_gate(region, gate!) {
                ir_storage_step(function, IrStorageStep.Join, top)
            }
        } else {
            ir_storage_step(function, IrStorageStep.Join, top)
        }
    }
    if region.role is Then || (region.role is Condition && continuing) {
        if region.role is Then && tracking {
            ir_storage_step(function, IrStorageStep.ElseArm, top)
        }
        frames[top].continues = continuing
        region = control.children.get_last()!
        continuing = true
        return region.children.get_first()
    }
    if tracking {
        if control.kind is While && ir_storage_step(function, IrStorageStep.Repeat, top) {
            region = control.children.get_first()!
            continuing = true
            return region.children.get_first()
        }
        ir_storage_step(function, IrStorageStep.Leave, top)
    }
    if control.kind is If {
        control.object_dead = false
        control.unavailable = false
        ir_occupancy(control)
    }
    continuing = frames[top].continues || (!(control.kind is While) && continuing)
    frames.truncate(top)
    region = control.parent.get_parent()!
    if continuing {
        return control.parent.get_next()
    }
    return null
}

// Only reachable operations contribute. Both alternatives are possible; a
// yielding condition can be false. No constant-condition reasoning here.
func ir_walk_storage(function: IrFunction, focus: LifetimeEffect?, local: bool) -> Result<unit> {
    // Include condition definitions up front: they can still be available
    // on exit and need the same frame depth as earlier captures.
    var candidate = function.nodes.get_first()
    while candidate != null {
        let address: IrNode = candidate!
        let leaf = ir_leaf_class(address)
        let selected = address.semantic_type.get_parent()
        var needed = selected != null && semantic_has_counted(selected!)
        if local || focus != null {
            needed = needed || ir_traversal_range(address) || address.kind is Borrow || address.kind is SelectIndex || address.kind is SelectTuple || address.kind is SelectStruct
        }
        if local {
            needed = (needed || ir_owner(address) || leaf != null || address.kind is SelectField ||
                address.kind is AddressOf || (selected != null && semantic_aggregate(selected!.kind) &&
                semantic_ordinary_handle(selected!, null)))
        }
        if needed { function.captures.prepend(address) }
        candidate = address.function.get_next()
    }
    let tracking = function.captures.get_first() != null
    var frames: [IrLifetimeFrame] = []
    var region = function.body.get_child()!
    var cursor = region.children.get_first()
    var continuing = true
    while cursor != null || len(frames) != 0u64 {
        if cursor == null {
            cursor = ir_finish_region(function, tracking, frames, region, continuing)
        } else {
            let node: IrNode = cursor!
            if node.kind is If || node.kind is While || node.kind is Scope {
                if tracking { ir_storage_step(function, IrStorageStep.Enter, len(frames)) }
                frames.push(IrLifetimeFrame { control: node, continues: false })
                region = node.children.get_first()!
                cursor = region.children.get_first()
            } else if node.kind is Leave {
                // Join here, before intermediate frames restore their own exits.
                let target = node.target.get_parent()!
                var depth = len(frames) - 1u64
                while frames[depth].control != target {
                    depth -= 1u64
                }
                if tracking {
                    ir_storage_step(function, IrStorageStep.Join, depth)
                }
                frames[depth].continues = true
                continuing = false
                cursor = null
            } else if node.kind is Return || node.kind is Yield {
                // Transfers consume saved operands after cleanup, including addresses.
                ir_storage_effects(function, node, focus, local)?
                continuing = node.kind is Yield
                cursor = null
            } else {
                ir_storage_effects(function, node, focus, local)?
                cursor = node.parent.get_next()
            }
        }
    }
    return Result<unit>.Ok(())
}

// A deferred overlap needs a borrowed formal on at least one side.
// Without one, keep the discovered effects but skip per-effect walks.
func ir_has_borrowed_formal(declaration: SemanticSymbol) -> bool {
    var parameter = declaration.parameters.get_first()
    while parameter != null {
        let formal: SemanticSymbol = parameter!
        if ir_borrowed_storage(formal) { return true }
        parameter = formal.parameter_function.get_next()
    }
    return false
}

// Requires validated execution and fresh summaries. Removing before the walk
// lets newly discovered recursive effects schedule another visit.
func ir_discover_storage(program: IrProgram) -> Result<unit> {
    let analysis = program.analysis.get_parent()!
    var cursor = program.functions.get_first()
    while cursor != null {
        let function: IrFunction = cursor!
        lifetime_schedule(function.declaration.get_parent()!)
        cursor = function.program.get_next()
    }
    while analysis.lifetime_pending.get_first() != null {
        let declaration = analysis.lifetime_pending.get_first()!
        analysis.lifetime_pending.remove(declaration)
        let body = declaration.ir_body.get_child()!
        let discovery = ir_walk_storage(body, null, false)
        ir_storage_step(body, IrStorageStep.Clear, 0u64)
        discovery?
        var current = declaration.storage_effects.get_first()
        if current != null && ir_has_borrowed_formal(declaration) {
            while current != null {
                let effect: LifetimeEffect = current!
                let result = ir_walk_storage(body, effect, false)
                ir_storage_step(body, IrStorageStep.Clear, 0u64)
                result?
                current = effect.function.get_next()
            }
        }
    }
    return Result<unit>.Ok(())
}

// Summaries belong to this check, not to a later edit of the program.
// Destroying an effect removes its requirements and both symbol memberships.
func ir_check(program: IrProgram) -> Result<unit> {
    ir_validate(program)?
    let result = ir_check_storage(program)
    let analysis = program.analysis.get_parent()!
    while analysis.lifetime_pending.get_first() != null {
        analysis.lifetime_pending.remove(analysis.lifetime_pending.get_first()!)
    }
    var cursor = program.functions.get_first()
    while cursor != null {
        let function: IrFunction = cursor!
        let declaration = function.declaration.get_parent()!
        function.writes_links = false
        while declaration.storage_effects.get_first() != null {
            declaration.storage_effects.get_first()!.destroy()
        }
        cursor = function.program.get_next()
    }
    return result
}

func ir_check_storage(program: IrProgram) -> Result<unit> {
    ir_discover_storage(program)?
    var cursor = program.functions.get_first()
    while cursor != null {
        let function: IrFunction = cursor!
        // Diagnose an illegal hook before its effects can cause a secondary
        // invalid-receiver error in generated cleanup.
        let owner = function.declaration.get_parent()!
        let hook = owner.finalizer.get_child()
        if hook != null {
            let declaration: SemanticSymbol = hook!
            var current = declaration.storage_effects.get_first()
            while current != null {
                let effect: LifetimeEffect = current!
                if effect.cause is Destruction && effect.storage_root.get_parent() == owner {
                    let source = declaration.declaring_source.get_parent()!
                    let position = semantic_position(source, declaration.declaration.get_first()!)
                    let analysis = program.analysis.get_parent()!
                    return Result<unit>.Err(semantic_error(analysis, source, position, 334u32,
                        "A final hook may not transitively destroy its own class."))
                }
                current = effect.function.get_next()
            }
        }
        ir_local_storage(function)?
        cursor = function.program.get_next()
    }
    return Result<unit>.Ok(())
}

// A consuming global assignment has an explicit Move feeding the Store.
func ir_transfer_owner(store: IrNode) -> IrNode? {
    if !(store.kind is Store) { return null }
    let target: IrNode = store.operands.get_first()!.definition.get_parent()!
    if !(target.kind is Global) { return null }
    let incoming: IrNode = store.operands.get_last()!.definition.get_parent()!
    if !(incoming.kind is Move) { return null }
    let holder: IrNode = incoming.operands.get_first()!.definition.get_parent()!
    if holder.kind is Local { return holder }
    return null
}

// A branch may leave a selection dependent on more than one destination.
// Ask one destination at a time so joins and loop headers need only two bits.
func ir_local_storage(function: IrFunction) -> Result<unit> {
    var checked = false
    var cursor = function.nodes.get_first()
    while cursor != null {
        let store: IrNode = cursor!
        cursor = store.function.get_next()
        if ir_transfer_owner(store) != null {
            if !checked && !ir_has_interior(function) {
                return ir_check_storage_once(function)
            }
            let target: IrNode = store.operands.get_first()!.definition.get_parent()!
            let symbol = target.symbol.get_parent()!
            if !symbol.backing_checked {
                symbol.backing_focus = true
                let result = ir_check_storage_once(function)
                symbol.backing_focus = false
                if result is Err {
                    ir_clear_destinations(function)
                    return result
                }
                symbol.backing_checked = true
                checked = true
            }
        }
    }
    if checked {
        ir_clear_destinations(function)
        return Result<unit>.Ok(())
    }
    return ir_check_storage_once(function)
}

func ir_check_storage_once(function: IrFunction) -> Result<unit> {
    let result = ir_walk_storage(function, null, true)
    ir_storage_step(function, IrStorageStep.Clear, 0u64)
    return result
}

// Only a crossing into backing storage can outlive its original descriptor.
// Inspect the entire arena: node order need not be execution order.
func ir_has_interior(function: IrFunction) -> bool {
    var cursor = function.nodes.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        if ir_crosses_backing(node) {
            return true
        }
        cursor = node.function.get_next()
    }
    return false
}

func ir_crosses_backing(node: IrNode) -> bool {
    if node.kind is Borrow {
        return ir_buffer_lease(node)
    }
    return node.kind is SelectIndex || ir_traversal_range(node)
}

// Every destination has a Global address in the same fixed arena. A linear
// sweep avoids a separate visited list and does not follow unexecuted operands.
func ir_clear_destinations(function: IrFunction) {
    var cursor = function.nodes.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        cursor = node.function.get_next()
        if node.kind is Global {
            let symbol = node.symbol.get_parent()!
            symbol.backing_checked = false
        }
    }
}
