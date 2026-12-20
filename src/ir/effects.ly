package compiler
import "common"

// The initial range is also the traversal's backing capture. The header
// uses it on every attempt, but only the preheader acquires it. An ordinary
// len expression just saves a number and never depends on later storage.
class IrNode {
    func is_traversal_range(self) -> bool {
        return (self.kind is ArrayLength && self.origin != null && self.origin!.kind is SyntaxKind.For)
    }
}

// Follow storage, not snapshots. A parameter Borrow has no input. A local
// Borrow aliases its only input; neither case creates independent backing.
func ir_storage_root(address: IrNode, var depth: u64) -> IrNode {
    var node = address
    while true {
        if node.crosses_backing() {
            depth += 1u64
        } else if !(node.kind is AddressOf || node.kind is SelectTuple || node.kind is SelectStruct || (node.kind is Borrow && node.operands.first != null)) {
            return node
        }
        node = node.operands.first!.definition.parent!
    }
    return node
}

// Validated calls and their declarations have the same ordered parameter prefix.
func ir_actual(call: IrNode, formal: SemanticSymbol) -> IrNode {
    var parameter = call.symbol.parent!.parameters.first!
    var slot = call.operands.first!
    while parameter != formal {
        parameter = parameter.parameter_function.next!
        slot = slot.consumer.next!
    }
    return slot.definition.parent!
}

// Only the local walk records executed interior captures. In focused
// summary walks, invalid means a cause occurred, not that storage died.
class IrNode {
    func track_selection(self) {
        var level = 0u64
        let root = ir_storage_root(self, level)
        if level != 0u64 || root.kind is SelectField || root.kind is Local {
            root.selections.append(self)
            self.storage_seen = true
        }
    }
}

// The sibling or loop exit can restore a selection invalidated on another
// path. Never resolve provenance of an unexecuted (possibly cyclic) draft.
func ir_restore_selection(node: IrNode, invalid: bool) {
    if node.storage_invalid == invalid { return }
    node.storage_invalid = invalid
    if !node.storage_seen { return }
    if invalid {
        node.storage_root.parent!.selections.remove(node)
    } else {
        node.track_selection()
    }
}

// If the miss yields the tested value unchanged, it can only yield false.
// Prove the immediate consumer from execution and operands, never source labels.
func ir_guard_pair(control: IrNode, miss: IrNode) -> bool {
    let next = control.parent.next
    if next == null || !(next!.kind is If) || next!.operands.first!.definition.parent != control {
        return false
    }
    let exit = miss.children.first!
    return (exit == miss.children.last && exit.kind is Yield &&
        exit.operands.first!.definition.parent == control.operands.first!.definition.parent)
}

// A condition may release iteration owners on failure. Separate the paths
// only when the condition immediately yields a branch that forwards its
// own test on both arms. No source-level assumption about other joins.
func ir_condition_gate(condition: IrNode, branch: IrNode) -> bool {
    let result = condition.children.last!
    if !(branch.kind is If) || !(result.kind is Yield) || branch.parent.next != result {
        return false
    }
    if result.operands.first!.definition.parent != branch {
        return false
    }
    let test = branch.operands.first!.definition.parent
    let yes = branch.children.first!.children.last
    let no = branch.children.last!.children.last
    return (yes != null && no != null && yes!.kind is Yield && no!.kind is Yield &&
        yes!.operands.first!.definition.parent == test &&
        no!.operands.first!.definition.parent == test)
}

enum IrStorageStep { Enter, Guard, ElseArm, Join, Backedge, Repeat, Leave, Mutate, Clear }

// A focused walk tracks whether this one cause has occurred since each
// address was captured. Never chase operands of unexecuted definitions.
func ir_storage_step(function: IrFunction, step: IrStorageStep, index: u64) -> bool {
    var changed = false
    var cursor = function.captures.first
    while cursor != null {
        let node: IrNode = cursor!
        cursor = node.tracking_function.next
        match step {
            Enter => {
                node.storage_frames.push(IrStorageFrame {
                    preservation_depth: node.preservation_depth,
                    active: node.storage_active, incoming: node.storage_invalid, joined: false, backedge: false,
                    occupied: node.occupied, joined_occupied: false, back_occupied: false,
                    dead: node.death_event, joined_dead: 0u64, back_dead: 0u64,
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
                    preservation_depth: hit.preservation_depth,
                    active: hit.active, incoming: node.storage_invalid || hit.joined, joined: false, backedge: false,
                    occupied: node.occupied || hit.joined_occupied, joined_occupied: false, back_occupied: false,
                    dead: if node.death_event != 0u64 { node.death_event } else { hit.joined_dead }, joined_dead: 0u64, back_dead: 0u64,
                    local_backing: node.local_backing || hit.joined_local_backing, joined_local_backing: false, back_local_backing: false,
                    global_backing: node.global_backing || hit.joined_global_backing, joined_global_backing: false, back_global_backing: false,
                    unavailable: node.unavailable || hit.joined_unavailable, joined_unavailable: false, back_unavailable: false
                }
                node.preservation_depth = hit.preservation_depth
                node.death_event = hit.joined_dead
                node.local_backing = hit.joined_local_backing
                node.global_backing = hit.joined_global_backing
                node.unavailable = hit.joined_unavailable
                node.occupied = hit.joined_occupied
                node.storage_active = hit.active
                ir_restore_selection(node, hit.joined)
            }
            ElseArm => {
                node.preservation_depth = node.storage_frames[index].preservation_depth
                node.death_event = node.storage_frames[index].dead
                node.local_backing = node.storage_frames[index].local_backing
                node.global_backing = node.storage_frames[index].global_backing
                node.unavailable = node.storage_frames[index].unavailable
                node.occupied = node.storage_frames[index].occupied
                node.storage_active = node.storage_frames[index].active
                ir_restore_selection(node, node.storage_frames[index].incoming)
            }
            Join => {
                if node.death_event != 0u64 && node.storage_frames[index].joined_dead == 0u64 {
                    node.storage_frames[index].joined_dead = node.death_event
                }
                if node.local_backing { node.storage_frames[index].joined_local_backing = true }
                if node.global_backing { node.storage_frames[index].joined_global_backing = true }
                if node.unavailable { node.storage_frames[index].joined_unavailable = true }
                if node.occupied { node.storage_frames[index].joined_occupied = true }
                if node.storage_invalid { node.storage_frames[index].joined = true }
            }
            Backedge => {
                if node.death_event != 0u64 && node.storage_frames[index].back_dead == 0u64 {
                    node.storage_frames[index].back_dead = node.death_event
                }
                if node.local_backing { node.storage_frames[index].back_local_backing = true }
                if node.global_backing { node.storage_frames[index].back_global_backing = true }
                if node.unavailable { node.storage_frames[index].back_unavailable = true }
                if node.occupied { node.storage_frames[index].back_occupied = true }
                if node.storage_invalid { node.storage_frames[index].backedge = true }
            }
            Repeat => {
                node.preservation_depth = node.storage_frames[index].preservation_depth
                if node.storage_frames[index].back_dead != 0u64 && node.storage_frames[index].dead == 0u64 {
                    node.storage_frames[index].dead = node.storage_frames[index].back_dead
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
                node.death_event = node.storage_frames[index].dead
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
                // Preservation is lexically balanced by generated cleanup. A
                // terminal arm must not clear the enclosing assertion elsewhere.
                node.preservation_depth = node.storage_frames[index].preservation_depth
                node.death_event = node.storage_frames[index].joined_dead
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
                node.preservation_depth = 0u64
                node.death_event = 0u64
                node.local_backing = false
                node.global_backing = false
                node.unavailable = false
                node.occupied = false
                function.captures.remove(node)
                cursor = function.captures.first
                node.storage_active = false
                let root = node.storage_root.parent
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
    let changed = focus.storage_root.parent!
    // Only a formal can acquire a different root at the next call boundary.
    if ((root.kind is Borrow || (root.kind is Global && changed.kind is Parameter)) &&
        root.symbol.parent != changed) {
        lifetime_require(focus, root.symbol.parent!, depth)
    }
}

func ir_mutation(function: IrFunction, address: IrNode, offset: u64,
    focus: LifetimeEffect?, call: IrNode?, imported: LifetimeEffect?) {
    var depth = offset
    let root = ir_storage_root(address, depth)
    if root.kind is SelectField {
        // Initialization of this constructor's own fresh slot cannot
        // replace a caller's payload. A different receiver still can.
        let receiver = root.operands.first!.definition.parent!
        let declaration = function.declaration.parent!
        if declaration.kind is Function && semantic_constructor(declaration) != null && receiver.kind is Load {
            let slot = receiver.operands.first!.definition.parent!
            if slot == function.body.child!.children.first { return }
        }
    } else if !(root.kind is Borrow || root.kind is Global) {
        return
    }
    ir_export_mutation(function, root.symbol.parent!, depth, LifetimeCause.Payload, focus, call, imported)
}

func ir_export_mutation(function: IrFunction, parameter: SemanticSymbol, depth: u64, cause: LifetimeCause,
    focus: LifetimeEffect?, call: IrNode?, imported: LifetimeEffect?) {
    if focus == null {
        let effect = lifetime_effect(function.declaration.parent!, parameter, depth, cause)
        // Keep the first derivation. Replacing it on rediscovery could
        // introduce a cycle through a recursive caller.
        if cause is Destruction && effect.instruction.parent == null {
            call!.explained_effects.append(effect)
            if imported != null {
                imported!.explanations.append(effect)
            }
        }
        return
    }
    if parameter != focus!.storage_root.parent! || depth != focus!.depth || !same_cause(cause, focus!.cause) { return }
    if imported != null {
        var cursor = imported!.requirements.first
        while cursor != null {
            let requirement: LifetimeRequirement = cursor!
            let used = requirement.parameter.parent!
            if used.kind is Global {
                if parameter.kind is Parameter {
                    lifetime_require(focus!, used, requirement.depth)
                }
            } else if !(call!.kind is Call && call!.symbol.parent!.builtin is Cooperate) {
                // The shared mutation still applies, but a sibling's private
                // formal has no corresponding operand at the suspension site.
                ir_require_path(focus!, ir_actual(call!, used), requirement.depth)
            }
            cursor = requirement.effect.next
        }
    }
    ir_storage_step(function, IrStorageStep.Mutate, 0u64)
}

func ir_effect_overlaps(call: IrNode, effect: LifetimeEffect) -> bool {
    var pending = effect.requirements.first
    if pending == null { return false }
    var depth = effect.depth
    let changed = effect.storage_root.parent!
    var root: IrNode? = null
    var field: SemanticSymbol? = null
    if changed.kind is Field || changed.kind is Global {
        field = changed
    } else if !(changed.kind is Class) {
        root = ir_storage_root(ir_actual(call, changed), depth)
        if root!.kind is SelectField || root!.kind is Global { field = root!.symbol.parent }
    }
    while pending != null {
        let requirement: LifetimeRequirement = pending!
        pending = requirement.effect.next
        let path = requirement.parameter.parent!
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
    let changed = effect.storage_root.parent!
    let used = ir_actual(call, path)
    var selected = offset
    let origin = ir_storage_root(used, selected)
    if changed.kind is Class {
        if origin.kind is SelectField && (selected == 0u64 || effect.cause is Destruction) {
            let member = origin.symbol.parent!
            if member.field_scope.parent!.class_owner.parent == changed { return true }
        }
    } else if selected > depth {
        if origin == root || (field != null && origin.symbol.parent == field) {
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
class IrNode {
    func has_storage_conflict(self) -> bool {
        var cursor = self.symbol.parent!.storage_effects.first
        while cursor != null {
            let effect: LifetimeEffect = cursor!
            if ir_effect_overlaps(self, effect) { return true }
            cursor = effect.function.next
        }
        return false
    }
}

func ir_destination_use(kind: IrKind) -> bool {
    return (kind is Store || kind is ArrayReserve || kind is ArrayResize ||
        kind is ArrayTruncate || kind is ArrayPush)
}

// Protection spans evaluation of the remaining inputs. A capture belongs to
// the enclosing region; leaving an abandoned arm restores its entry selections.
class IrNode {
    func is_protected_capture(self) -> bool {
        if !(self.kind is SelectIndex || (self.kind is Borrow && self.symbol.parent == null)) {
            return false
        }
        var cursor = self.uses.first
        while cursor != null {
            let slot: IrOperand = cursor!
            let consumer = slot.consumer.parent!
            if ir_destination_use(consumer.kind) && slot == consumer.operands.first {
                return true
            }
            cursor = slot.definition.next
        }
        return false
    }
}

func ir_storage_error(function: IrFunction, node: IrNode, slot: IrOperand?, active: bool) -> Result<unit> {
    var origin = node.origin
    if slot != null && slot!.origin != null { origin = slot!.origin }
    if origin == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing storage diagnostic origin"))
    }
    // The selected operand can belong to a separate body or inlined producer.
    let body = semantic_body_source(function.declaration.parent!)
    let source = semantic_site_source(body, origin!)
    let analysis = function.program.parent!.analysis.parent!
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
        return ir_invalidate_shared(root.function.parent!, root.symbol.parent!, depth)
    }
    return ir_invalidate_children(root, depth)
}

// Two different selections can name the same field or global. Follow only its
// actual users; selections in other functions have no local history here.
func ir_invalidate_shared(function: IrFunction, field: SemanticSymbol, depth: u64) -> bool {
    if field.backing_focus {
        var capture = function.captures.first
        while capture != null {
            let selected: IrNode = capture!
            capture = selected.tracking_function.next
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
    var current = field.ir_users.first
    while current != null {
        let place: IrNode = current!
        if place.function.parent == function && !ir_invalidate_children(place, depth) {
            return false
        }
        current = place.symbol.next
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
    var cursor = root.selections.first
    while cursor != null {
        let selected: IrNode = cursor!
        // Removal detaches without destruction in this fixed arena.
        cursor = selected.storage_root.next
        if (!(root.kind is Local) || selected.local_backing) && ir_below_depth(root, selected, depth) {
            if selected.storage_active { return false }
            root.selections.remove(selected)
            selected.storage_invalid = true
        }
    }
    return true
}

class IrNode {
    func leaf_class(self) -> SemanticSymbol? {
        let selected = self.semantic_type.parent
        if selected == null { return null }
        var leaf: SemanticType = selected!
        while leaf.element.parent != null {
            leaf = leaf.element.parent!
        }
        return leaf.class_symbol.child
    }
}

// A proper inline component cannot have its enclosing record type.
func ir_whole_slot(root: IrNode, slot: IrNode, depth: u64) -> bool {
    return depth == 0u64 && root.semantic_type.parent == slot.semantic_type.parent
}

class IrNode {
    func storage_is_occupied(self) -> bool {
        var depth = 0u64
        return ir_storage_root(self, depth).occupied
    }

    // Only a whole-holder write can prove the last leaf is gone. A store
    // through an index can populate the root without replacing every sibling.
    func update_occupancy(self) {
        if self.kind is Store || self.kind is ArrayPush {
            let target = self.operands.first!.definition.parent!
            if !semantic_has_counted(target.semantic_type.parent!) { return }
            var depth = 0u64
            let root = ir_storage_root(target, depth)
            let value = self.operands.last!.definition.parent!
            // An exchange owns the previous contents, even when installing null.
            if self.kind is Store && self.result is Value {
                self.occupied = root.occupied
            }
            if self.kind is Store && ir_whole_slot(root, target, depth) {
                root.occupied = value.storage_is_occupied()
            } else if value.storage_is_occupied() {
                root.occupied = true
            }
            return
        }
        let selected = self.semantic_type.parent
        if selected == null || !semantic_has_counted(selected!) { return }
        if self.kind is Local {
            let symbol = self.symbol.parent
            self.occupied = symbol == null || ir_external_parameter(symbol!)
        } else if self.kind is Borrow {
            self.occupied = self.operands.first == null
        } else if self.kind is NewArray || self.kind is NewTuple || self.kind is NewStruct || self.kind is EnumValue || self.kind is UnionValue {
            self.occupied = false
            var current = self.operands.first
            while current != null && !self.occupied {
                let input: IrOperand = current!
                self.occupied = input.definition.parent!.storage_is_occupied()
                current = input.consumer.next
            }
        } else if self.kind is NullHandle {
            // Initialized and readable, but releasing null cannot run a hook.
            self.occupied = false
        } else if self.kind is Copy || self.kind is Move {
            let source = self.operands.first!.definition.parent!
            self.occupied = source.storage_is_occupied()
            if self.kind is Move { source.occupied = false }
        } else if self.kind is Global || self.result is Value || self.result is Place {
            // A global address, like a field, can already hold counted leaves.
            // A previous call may have populated it before this selection.
            self.occupied = true
        }
    }
}

// The destructor keeps this exact receiver allocated until reclamation.
// Neither a field selected through it nor another local has that guarantee.
func ir_teardown_slot(function: IrFunction) -> IrNode? {
    let declaration = function.declaration.parent!
    if declaration.kind is Class || semantic_fragment_owner(declaration) != null {
        return function.body.child!.children.first
    }
    return null
}

func ir_active_receiver(slot: IrNode?, value: IrNode) -> bool {
    return (slot != null && (value == slot ||
        (value.kind is Load && value.operands.first!.definition.parent == slot)))
}

// The consumer borrows the child even on a path that immediately returns.
// Crossing a cloned producer resumes the search at its expansion site, not
// inside that site's consumer. An outer visit can still be suspended there.
// Exit cleanup uses the return or propagation site for diagnostics. By the
// time reverse cleanup reaches the receiver, this producer and its consumer
// have unwound. Require the exact actual and no continuation back to either.
func ir_leaving_receiver(node: IrNode, site: SyntaxNode) -> bool {
    if !(node.kind is Unref) {
        return false
    }
    let holder = node.operands.first!.definition.parent!
    let pattern: SyntaxNode = site.children.first!
    let iterable: SyntaxNode = pattern.parent.next!
    let call: SyntaxNode = iterable.children.first!
    let callee: SyntaxNode = call.children.first!
    if callee.children.first == null || holder.origin != semantic_receiver(callee.children.first!) {
        return false
    }
    var current = node.parent.next
    while current != null {
        let step: IrNode = current!
        let kind = step.kind
        if kind is Return {
            return true
        }
        if !(kind is Unref || kind is FreeArray || kind is DropRecord || kind is DropEnum || kind is DropUnion) {
            return false
        }
        current = step.parent.next
    }
    return false
}

func ir_visiting(node: IrNode, affected: SemanticType?) -> bool {
    var current = node.origin
    while current != null {
        let child: SyntaxNode = current!
        current = child.parent.parent
        if current != null {
            let parent: SyntaxNode = current!
            if parent.kind is SyntaxKind.Function {
                current = ir_generation_site(child)
            } else if parent.expansion.child != null && parent.children.last == child {
                let producer = parent.expansion.child!.producer.parent!
                if (producer.application.parent != null && producer.semantic_type == affected &&
                    !ir_leaving_receiver(node, parent)) {
                    return true
                }
            }
        }
    }
    return false
}

// A Place captures a receiver, not a field address. Allocation can
// move the field without killing the receiver. Destruction cannot.
// Scratch for one non-destructive walk, like IrLifetimeFrame. Share an
// event among all the holders first invalidated by that class effect.
struct IrDeath {
    instruction: IrNode,
    affected: SemanticSymbol,
    via: LifetimeEffect?,
}

func ir_class_effect(function: IrFunction, node: IrNode, affected: SemanticSymbol,
    cause: LifetimeCause, via: LifetimeEffect?, deaths: [IrDeath]) -> Result<unit> {
    let destroys = cause is Destruction
    if destroys && !affected.counted_class && ir_visiting(node, affected.semantic_type) {
        let event = IrDeath { instruction: node, affected: affected, via: via }
        return ir_object_error(function, node, event, true)
    }
    var event_index = 0u64
    let ends_instance = destroys && !affected.counted_class
    let receiver = ir_teardown_slot(function)
    var current = function.captures.first
    while current != null {
        let holder: IrNode = current!
        current = holder.tracking_function.next
        var invalidated = false
        if holder.kind is SelectField {
            let owner = holder.symbol.parent!.field_scope.parent!.class_owner.parent
            if owner == affected {
                if ends_instance { invalidated = true }
                // Growth can move a descriptor, not its separately allocated
                // payload. Only follow selections made on an executed path.
                var selected = holder.selections.first
                while selected != null {
                    let address: IrNode = selected!
                    selected = address.storage_root.next
                    var depth = 0u64
                    ir_storage_root(address, depth)
                    if destroys || depth == 0u64 {
                        ir_restore_selection(address, true)
                    }
                }
            }
        } else if (ends_instance && holder.preservation_depth == 0u64 && !ir_active_receiver(receiver, holder) &&
            semantic_ordinary_handle(holder.semantic_type.parent!, affected)) {
            invalidated = true
        }
        if invalidated && holder.death_event == 0u64 {
            if event_index == 0u64 {
                deaths.push(IrDeath { instruction: node, affected: affected, via: via })
                event_index = len(deaths)
            }
            holder.death_event = event_index
        }
    }
    return Result<unit>.Ok(())
}

// Render before ir_check retires the summaries. Generated instructions may
// lack a source span; identify the enclosing teardown even in that case.
func ir_death_step(var text: [u8], step: IrNode, target: SemanticSymbol) {
    let owner = step.function.parent!.declaration.parent!
    append_text(text, "  note: ")
    if step.origin != null {
        let source = semantic_site_source(semantic_body_source(owner), step.origin!)
        let position = semantic_position(source, step.origin!)
        append_json(text, source.path)
        append_text(text, ":")
        append_number(text, position.line)
        append_text(text, ":")
        append_number(text, position.column)
        append_text(text, ": ")
    }
    if owner.kind is Class {
        append_text(text, "generated teardown of ")
    }
    append_text(text, owner.name.get_name())
    if step.kind is DestroyObject {
        append_text(text, " may destroy ")
    } else if step.kind is Call || step.kind is CallInitializer {
        append_text(text, " calls ")
    } else if step.kind is MembershipRelease {
        append_text(text, " releases a membership of ")
    } else if step.kind is Unref {
        append_text(text, " may release the last reference to ")
    } else {
        append_text(text, " may release during aggregate cleanup: ")
    }
    append_text(text, target.name.get_name())
    append_text(text, "\n")
}

func ir_death_notes(var text: [u8], event: IrDeath, visiting: bool) {
    text.truncate(0u64)
    append_text(text, "  note: possible destruction of an instance of ")
    append_text(text, event.affected.name.get_name())
    if visiting {
        append_text(text, " during an active visit\n")
    } else {
        append_text(text, " may invalidate this saved reference\n")
    }
    var step = event.instruction
    var cursor = event.via
    while cursor != null {
        let effect: LifetimeEffect = cursor!
        ir_death_step(text, step, effect.function.parent!)
        step = effect.instruction.parent!
        cursor = effect.via.parent
    }
    ir_death_step(text, step, event.affected)
}

func ir_object_error(function: IrFunction, node: IrNode, event: IrDeath, visiting: bool) -> Result<unit> {
    if node.origin == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing object diagnostic origin"))
    }
    let body = semantic_body_source(function.declaration.parent!)
    let source = semantic_site_source(body, node.origin!)
    let analysis = function.program.parent!.analysis.parent!
    let position = semantic_position(source, node.origin!)
    ir_death_notes(analysis.lifetime_notes, event, visiting)
    return Result<unit>.Err(semantic_error(analysis, source, position, 330u32,
        "Object reference may have been invalidated."))
}

func ir_object_input(function: IrFunction, node: IrNode, input: IrOperand, deaths: [IrDeath]) -> Result<unit> {
    let value = input.definition.parent!
    let kind = value.semantic_type.parent!.kind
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
            if root.is_owner() { root.unavailable = true }
            return Result<unit>.Ok(())
        }
        if node.kind is Store && input == node.operands.first {
            root.unavailable = false
            root.death_event = 0u64
            return Result<unit>.Ok(())
        }
    }
    // An already selected element needs the transferred backing, not the
    // emptied descriptor. A new index still reads that descriptor at depth zero.
    if root.unavailable && !(root.kind is Local && depth != 0u64) {
        if root.kind is Local && root.symbol.parent!.owns_aggregate {
            var origin = node.origin
            if input.origin != null { origin = input.origin }
            let body = semantic_body_source(function.declaration.parent!)
            let source = semantic_site_source(body, origin!)
            let analysis = function.program.parent!.analysis.parent!
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, origin!), 307u32,
                "Aggregate owner was transferred and must be reinitialized before use."))
        }
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Unavailable IR holder"))
    }
    if node.kind is DestroyObject && ir_active_receiver(ir_teardown_slot(function), value) {
        let source = function.declaration.parent!.declaring_source.parent!
        let analysis = function.program.parent!.analysis.parent!
        let position = semantic_position(source, node.origin!)
        return Result<unit>.Err(semantic_error(analysis, source, position, 334u32,
            "A teardown fragment may not destroy its active receiver."))
    }
    if root.death_event != 0u64 {
        return ir_object_error(function, node, deaths[root.death_event - 1u64], false)
    }
    if node.kind is Move {
        root.unavailable = true
        // Restoring the holder later must not revive its old descriptor aliases.
        if root.kind is Local {
            var cursor = root.selections.first
            while cursor != null {
                let selected: IrNode = cursor!
                cursor = selected.storage_root.next
                if !ir_below_depth(root, selected, 0u64) {
                    ir_restore_selection(selected, true)
                }
            }
        }
    }
    return Result<unit>.Ok(())
}

func ir_object_inputs(function: IrFunction, node: IrNode, deaths: [IrDeath]) -> Result<unit> {
    for input in node.operands() {
        ir_object_input(function, node, input, deaths)?
    }
    if node.kind is Return {
        let declaration = function.declaration.parent!
        if declaration.kind is Function && semantic_constructor(declaration) != null {
            let receiver = function.body.child!.children.first!
            if receiver.death_event != 0u64 {
                return ir_object_error(function, node, deaths[receiver.death_event - 1u64], false)
            }
        }
    }
    return Result<unit>.Ok(())
}

// Discover writes through the same call and destruction edges as storage effects.
// Only the local pass diagnoses the execution site, after summaries converge.
func ir_link_write(function: IrFunction, node: IrNode, local: bool) -> Result<unit> {
    let declaration = function.declaration.parent!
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
                let source = declaration.declaring_source.parent!
                let analysis = function.program.parent!.analysis.parent!
                let position = semantic_position(source, node.origin!)
                return Result<unit>.Err(semantic_error(analysis, source, position, 308u32,
                    "Preparation cannot modify relationship links."))
            }
            current = site.parent.parent
        }
    }
    return Result<unit>.Ok(())
}

func ir_import_effects(function: IrFunction, node: IrNode, focus: LifetimeEffect?,
    local: bool, callee: SemanticSymbol?, deaths: [IrDeath]) -> Result<unit> {
    // Even a hookless destructor ends an instance. Recording the effect
    // first also subscribes this caller to later changes in that body.
    if node.kind is NewObject || (callee != null && callee!.kind is Class) {
        var affected = callee
        var cause = LifetimeCause.Destruction
        if node.kind is NewObject {
            affected = node.symbol.parent
            cause = LifetimeCause.Growth
        }
        if local {
            ir_class_effect(function, node, affected!, cause, null, deaths)?
        } else {
            ir_export_mutation(function, affected!, 0u64, cause, focus, node, null)
        }
    }
    if callee != null {
        let body = callee!.ir_body.child
        if body != null && body!.writes_links {
            ir_link_write(function, node, local)?
        }
        var current = callee!.storage_effects.first
        while current != null {
            let effect: LifetimeEffect = current!
            let changed = effect.storage_root.parent!
            if changed.kind is Class {
                if local {
                    ir_class_effect(function, node, changed, effect.cause, effect, deaths)?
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
            } else if !(node.kind is Call && node.symbol.parent!.builtin is Cooperate) {
                // A sibling's formal belongs to its own argument record. Only
                // ordinary calls map formal effects back to caller storage.
                let actual = ir_actual(node, changed)
                if semantic_has_counted(actual.semantic_type.parent!) {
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
            current = effect.function.next
        }
    }
    return Result<unit>.Ok(())
}

func ir_release_effects(function: IrFunction, node: IrNode, focus: LifetimeEffect?,
    local: bool, t: SemanticType, deaths: [IrDeath]) -> Result<unit> {
    // Importing effects can ask another contents question. Finish the
    // type walk first; no symbol can retire during this IR pass.
    var classes: [SemanticSymbol] = []
    semantic_release_classes(t, classes)
    var index = 0u64
    while index < len(classes) {
        let owner: SemanticSymbol = classes[index]
        ir_import_effects(function, node, focus, local, owner, deaths)?
        index += 1u64
    }
    return Result<unit>.Ok(())
}

class IrNode {
    func is_link_destination(self) -> bool {
        var depth = 0u64
        let root = ir_storage_root(self, depth)
        return root.kind is SelectField && semantic_managed_link(root.symbol.parent!)
    }

    // Once forwarded, the callee sees a formal, not the protected field. Check
    // permission where both the actual storage and the formal mode are known.
    func grants_link_write(self) -> bool {
        if self.kind is Borrow && self.operands.first != null {
            let alias = self.symbol.parent
            if alias != null && !alias!.read_only_storage {
                return self.operands.first!.definition.parent!.is_link_destination()
            }
        } else if self.kind is Call {
            let target = self.symbol.parent!
            if !(target.builtin is None) {
                return false
            }
            var input = self.operands.first
            var parameter = target.parameters.first
            while input != null && parameter != null {
                let slot: IrOperand = input!
                let argument = slot.definition.parent!
                let formal: SemanticSymbol = parameter!
                if (argument.result is Address && !formal.read_only_storage &&
                    argument.is_link_destination()) {
                    return true
                }
                input = slot.consumer.next
                parameter = formal.parameter_function.next
            }
        } else if (self.kind is Store || self.kind is ArrayReserve || self.kind is ArrayResize ||
            self.kind is ArrayTruncate || self.kind is ArrayPush) {
            return self.operands.first!.definition.parent!.is_link_destination()
        }
        return false
    }
}

func ir_storage_effects(function: IrFunction, node: IrNode, focus: LifetimeEffect?, local: bool, deaths: [IrDeath]) -> Result<unit> {
    if focus != null || local {
        for operand in node.operands() {
            let address = operand.definition.parent!
            if address.storage_invalid {
                if local {
                    return ir_storage_error(function, node, operand, false)
                }
                ir_require_path(focus!, address, 0u64)
            }
        }
        if node.result is Address || node.is_traversal_range() {
            node.storage_active = local && node.is_protected_capture()
            if local && !node.storage_seen && !(node.kind is Local) {
                node.track_selection()
            }
            ir_restore_selection(node, false)
            if local && node.storage_seen {
                var level = 0u64
                let root = ir_storage_root(node, level)
                if root.kind is Local && level != 0u64 {
                    let base: IrNode = node.operands.first!.definition.parent!
                    var prior = 0u64
                    ir_storage_root(base, prior)
                    node.local_backing = prior == 0u64 || base.local_backing
                    node.global_backing = prior != 0u64 && base.global_backing
                }
            }
        }
    }
    if local {
        ir_object_inputs(function, node, deaths)?
        // Entry checks the existing value before asserting anything. Restore
        // consumes the saved identity at its exact reverse-cleanup position.
        if node.kind is Preserve {
            let captured = node.operands.first!.definition.parent!
            let binding = captured.operands.first!.definition.parent!
            binding.preservation_depth = binding.preservation_depth + 1u64
            node.preservation_depth = 1u64
        } else if node.kind is Restore {
            let assertion = node.operands.first!.definition.parent!
            let captured = assertion.operands.first!.definition.parent!
            let binding = captured.operands.first!.definition.parent!
            binding.preservation_depth = binding.preservation_depth - 1u64
            assertion.preservation_depth = 0u64
        }
        if node.is_owner() {
            node.unavailable = node.kind is Local && !ir_external_parameter(node.symbol.parent!)
        }
        if node.kind is Call && node.has_storage_conflict() {
            return ir_storage_error(function, node, null, false)
        }
        if ir_destination_use(node.kind) {
            let target: IrNode = node.operands.first!.definition.parent!
            target.storage_active = false
        }
    }
    if local && node.kind is Store {
        let owner = node.transfer_owner()
        if owner != null {
            // The previous global was released before this store. Transfer only
            // selections still reachable through the incoming local on this path.
            let target: IrNode = node.operands.first!.definition.parent!
            let focused = target.symbol.parent!.backing_focus
            let holder: IrNode = owner!
            var cursor = holder.selections.first
            while cursor != null {
                let selected: IrNode = cursor!
                cursor = selected.storage_root.next
                if selected.local_backing {
                    selected.local_backing = false
                    if focused { selected.global_backing = true }
                }
            }
        }
    }
    node.update_occupancy()
    if focus == null && (local || !function.writes_links) && node.grants_link_write() {
        ir_link_write(function, node, local)?
    }
    if node.kind is Call || node.kind is CallInitializer || node.kind is DestroyObject {
        if node.symbol.parent!.builtin is Cooperate {
            for sibling in function.program.parent!.fiber_entries() {
                ir_import_effects(function, node, focus, local, sibling.declaration.parent, deaths)?
            }
        } else {
            ir_import_effects(function, node, focus, local, node.symbol.parent, deaths)?
        }
    } else if node.kind is NewObject {
        ir_import_effects(function, node, focus, local, null, deaths)?
    } else if node.kind is MembershipRelease {
        // The attachment, not the parameter slot, can be the last owner.
        let child = node.operands.first!.definition.parent!
        ir_release_effects(function, node, focus, local, child.semantic_type.parent!, deaths)?
    } else if (node.kind is Unref || node.kind is DropRecord || node.kind is DropEnum || node.kind is DropUnion || node.kind is FreeArray ||
        node.kind is ArrayResize || node.kind is ArrayTruncate) {
        let holder = node.operands.first!.definition.parent!
        var depth = 0u64
        let root = ir_storage_root(holder, depth)
        if root.occupied {
            if (ir_whole_slot(root, holder, depth) &&
                (node.kind is DropRecord || node.kind is DropEnum || node.kind is DropUnion || node.kind is FreeArray || node.kind is Unref)) {
                root.occupied = false
            }
            if !(node.kind is Unref && node.nonfinal_release) {
                ir_release_effects(function, node, focus, local, holder.semantic_type.parent!, deaths)?
            }
        }
    }
    // Establish the result after applying effects to earlier values.
    if local { node.death_event = 0u64 }
    if (node.kind is DropRecord || node.kind is DropEnum || node.kind is DropUnion || node.kind is FreeArray || node.kind is ArrayReserve || node.kind is ArrayResize ||
        node.kind is ArrayTruncate || node.kind is ArrayPush) {
        let address = node.operands.first!.definition.parent!
        if local {
            if !ir_invalidate(address, 0u64) {
                return ir_storage_error(function, node, node.operands.first, true)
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
        let branch = control.parent.next!
        frames[top] = IrLifetimeFrame { control: branch, continues: false }
        region = branch.children.first!
        return region.children.first
    }
    if tracking && continuing {
        if control.kind is While && !(region.role is Condition) {
            ir_storage_step(function, IrStorageStep.Backedge, top)
        } else if (region.role is Else && top > 0u64 && frames[top - 1u64].control.kind is While &&
            ir_condition_gate(frames[top - 1u64].control.children.first!, control)) {
            // Save failure directly at loop exit. Leave restores only success.
            ir_storage_step(function, IrStorageStep.Join, top - 1u64)
        } else if region.role is Condition {
            let gate = region.children.last!.operands.first!.definition.parent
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
        region = control.children.last!
        continuing = true
        return region.children.first
    }
    if tracking {
        if control.kind is While && ir_storage_step(function, IrStorageStep.Repeat, top) {
            region = control.children.first!
            continuing = true
            return region.children.first
        }
        ir_storage_step(function, IrStorageStep.Leave, top)
    }
    if control.kind is If {
        control.death_event = 0u64
        control.unavailable = false
        control.update_occupancy()
    }
    continuing = frames[top].continues || (!(control.kind is While) && continuing)
    frames.truncate(top)
    region = control.parent.parent!
    if continuing {
        return control.parent.next
    }
    return null
}

// Only reachable operations contribute. Both alternatives are possible; a
// yielding condition can be false. No constant-condition reasoning here.
func ir_walk_storage(function: IrFunction, focus: LifetimeEffect?, local: bool) -> Result<unit> {
    // Include condition definitions up front: they can still be available
    // on exit and need the same frame depth as earlier captures.
    var candidate = function.nodes.first
    while candidate != null {
        let address: IrNode = candidate!
        let leaf = address.leaf_class()
        let selected = address.semantic_type.parent
        var needed = selected != null && semantic_has_counted(selected!)
        if local || focus != null {
            needed = needed || address.is_traversal_range() || address.kind is Borrow || address.kind is SelectIndex || address.kind is SelectTuple || address.kind is SelectStruct
        }
        if local {
            needed = (needed || address.is_owner() || leaf != null || address.kind is SelectField ||
                address.kind is AddressOf || (selected != null && semantic_aggregate(selected!.kind) &&
                semantic_ordinary_handle(selected!, null)))
        }
        if needed { function.captures.prepend(address) }
        candidate = address.function.next
    }
    let tracking = function.captures.first != null
    var deaths: [IrDeath] = []
    var frames: [IrLifetimeFrame] = []
    var region = function.body.child!
    var cursor = region.children.first
    var continuing = true
    while cursor != null || len(frames) != 0u64 {
        if cursor == null {
            cursor = ir_finish_region(function, tracking, frames, region, continuing)
        } else {
            let node: IrNode = cursor!
            if node.kind is If || node.kind is While || node.kind is Scope {
                if tracking { ir_storage_step(function, IrStorageStep.Enter, len(frames)) }
                frames.push(IrLifetimeFrame { control: node, continues: false })
                region = node.children.first!
                cursor = region.children.first
            } else if node.kind is Leave {
                // Join here, before intermediate frames restore their own exits.
                let target = node.target.parent!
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
                ir_storage_effects(function, node, focus, local, deaths)?
                continuing = node.kind is Yield
                cursor = null
            } else {
                ir_storage_effects(function, node, focus, local, deaths)?
                cursor = node.parent.next
            }
        }
    }
    return Result<unit>.Ok(())
}

// A deferred overlap needs a borrowed formal on at least one side.
// Without one, keep the discovered effects but skip per-effect walks.
func ir_has_borrowed_formal(declaration: SemanticSymbol) -> bool {
    var parameter = declaration.parameters.first
    while parameter != null {
        let formal: SemanticSymbol = parameter!
        if ir_borrowed_storage(formal) { return true }
        parameter = formal.parameter_function.next
    }
    return false
}

// Requires validated execution and fresh summaries. Removing before the walk
// lets newly discovered recursive effects schedule another visit.
func ir_discover_storage(program: IrProgram) -> Result<unit> {
    let analysis = program.analysis.parent!
    var cursor = program.functions.first
    while cursor != null {
        let function: IrFunction = cursor!
        lifetime_schedule(function.declaration.parent!)
        cursor = function.program.next
    }
    while analysis.lifetime_pending.first != null {
        let declaration = analysis.lifetime_pending.first!
        analysis.lifetime_pending.remove(declaration)
        let body = declaration.ir_body.child!
        let discovery = ir_walk_storage(body, null, false)
        ir_storage_step(body, IrStorageStep.Clear, 0u64)
        discovery?
        var current = declaration.storage_effects.first
        if current != null && ir_has_borrowed_formal(declaration) {
            while current != null {
                let effect: LifetimeEffect = current!
                let result = ir_walk_storage(body, effect, false)
                ir_storage_step(body, IrStorageStep.Clear, 0u64)
                result?
                current = effect.function.next
            }
        }
    }
    return Result<unit>.Ok(())
}

// A retained copy adds one to a known live count. Follow the actual Move
// into the local, not a name or type match. Reject ambiguous initializations.
class IrNode {
    func copy_source(self) -> IrNode? {
        if !self.is_stable_snapshot() {
            return null
        }
        var source: IrNode? = null
        for slot in self.uses() {
            let use = slot.consumer.parent!
            if use.kind is Store {
                if source != null || use.operands.first != slot {
                    return null
                }
                let transfer = use.operands.last!.definition.parent!
                if !(transfer.kind is Move) {
                    return null
                }
                source = transfer.operands.first!.definition.parent
            }
        }
        return source
    }
}

// The caller protects this exact object through every exit. Follow temporary
// holders, not the fields they select. A Move may only feed a single nullable
// conversion; a store or return needs the original independent reference.
func ir_parameter_temporary(capture: IrNode, mark: bool) -> bool {
    var holder = capture
    while true {
        var converted: IrNode? = null
        for slot in holder.uses() {
            let use = slot.consumer.parent!
            if use.kind is Move {
                if converted != null || use.uses.first == null || use.uses.first != use.uses.last {
                    return false
                }
                let conversion: IrNode = use.uses.first!.consumer.parent!
                if !(conversion.kind is WrapNullable || conversion.kind is UnwrapNullable) {
                    return false
                }
                converted = conversion
            } else if use.kind is Unref {
                if mark {
                    use.elide_count = true
                    use.nonfinal_release = true
                }
            } else if !(use.kind is Call || use.kind is SelectField || use.kind is Binary) {
                return false
            }
        }
        if converted == null {
            return true
        }
        holder = converted!
    }
    return false
}

// Only the validated constructor receives a fresh object. Follow the exact
// receiver slot; a load of another object of the same class is not self.
func ir_self_field(place: IrNode, receiver: IrNode) -> bool {
    if !(place.kind is SelectField) {
        return false
    }
    let base = place.operands.first!.definition.parent!
    return base.kind is Load && base.operands.first!.definition.parent == receiver
}

// Prove emptiness, not merely absence of definite assignment. Reject joins,
// calls and aliases rather than trying to reconstruct a field's history.
class IrNode {
    func releases_empty_field(self) -> bool {
        let field = self.operands.first!.definition.parent!
        if !(field.kind is SelectField) {
            return false
        }
        if self.parent.parent == null {
            return false
        }
        let body = self.parent.parent!
        let function = body.body_owner.parent
        if function == null {
            return false
        }
        let declaration = function!.declaration.parent!
        if !(declaration.kind is Function) || semantic_constructor(declaration) == null {
            return false
        }
        let receiver = body.children.first!
        if !ir_self_field(field, receiver) || self.parent.next == null {
            return false
        }
        let store: IrNode = self.parent.next!
        if !(store.kind is Store) || store.operands.first!.definition.parent != field {
            return false
        }
        for step in body.children() {
            if step == self {
                self.elide_count = true
                return true
            }
            let kind = step.kind
            if kind is Store {
                let target = step.operands.first!.definition.parent!
                if !ir_self_field(target, receiver) || target.symbol.parent == field.symbol.parent {
                    return false
                }
                if target.semantic_type.parent!.kind is Array {
                    let transfer = step.operands.last!.definition.parent!
                    if !(transfer.kind is Move) || !(transfer.operands.first!.definition.parent!.kind is NewArray) {
                        return false
                    }
                }
            } else if kind is FreeArray {
                let buffer = step.operands.first!.definition.parent!
                if !(buffer.kind is NewArray) && !ir_self_field(buffer, receiver) {
                    return false
                }
            } else if kind is NewArray {
                if step.operands.first != null {
                    return false
                }
            } else if !(kind is Local || kind is Load || kind is SelectField || kind is Constant || kind is EnumValue || kind is Ref || kind is Move || kind is NullHandle) {
                return false
            }
        }
        return false
    }

    func proves_nonfinal_release(self) -> bool {
        let holder = self.operands.first!.definition.parent!
        var retained = holder
        if holder.kind is Local {
            let copied = holder.copy_source()
            if copied == null {
                return false
            }
            retained = copied!
        } else if holder.kind is WrapNullable {
            // Widening moves the retained handle, not the caller's protection.
            let transfer = holder.operands.first!.definition.parent!
            if !(transfer.kind is Move) {
                return false
            }
            retained = transfer.operands.first!.definition.parent!
        }
        if !(retained.kind is Ref) {
            return false
        }
        let source = retained.operands.first!.definition.parent!
        if !source.is_stable_snapshot() || source == holder {
            return false
        }
        if holder.kind is WrapNullable {
            return ir_external_parameter(source.symbol.parent!)
        }
        // A direct capture of a caller-protected parameter can be cleaned up
        // on a nested return. It needs no ordering proof against local drops.
        if retained.parent.parent != self.parent.parent {
            return holder == retained && ir_external_parameter(source.symbol.parent!)
        }
        // Caller protection lasts through all local cleanup. Otherwise require
        // the protecting local's own release later in this cleanup sequence.
        if ir_external_parameter(source.symbol.parent!) {
            return true
        }
        var initialized = false
        var cleanup: IrNode? = null
        for slot in source.uses() {
            let use = slot.consumer.parent!
            if use.kind is Unref {
                if cleanup != null {
                    return false
                }
                cleanup = use
            } else if use.kind is Store {
                if initialized || use.operands.first != slot {
                    return false
                }
                initialized = true
            } else if !(use.kind is Load || use.kind is Ref) {
                return false
            }
        }
        if !initialized {
            return false
        }
        var cursor = self.parent.next
        while cursor != null && cursor!.kind is Unref {
            if cursor == cleanup {
                return true
            }
            let step: IrNode = cursor!
            cursor = step.parent.next
        }
        return false
    }
}

// Summaries belong to this check, not to a later edit of the program.
// Destroying an effect removes its requirements and both symbol memberships.
func ir_check(program: IrProgram) -> Result<unit> {
    ir_validate(program)?
    for body in program.functions() {
        for instruction in body.nodes() {
            instruction.elide_count = false
        }
    }
    for body in program.functions() {
        for instruction in body.nodes() {
            if instruction.kind is Unref {
                instruction.nonfinal_release = instruction.elide_count || instruction.releases_empty_field() || instruction.proves_nonfinal_release()
            } else if instruction.kind is Ref {
                let source = instruction.operands.first!.definition.parent!
                // Check all paths before marking any cleanup, including those
                // on early exits and those of emptied move sources.
                if source.is_stable_snapshot() && ir_external_parameter(source.symbol.parent!) && ir_parameter_temporary(instruction, false) {
                    instruction.elide_count = ir_parameter_temporary(instruction, true)
                }
            }
        }
    }
    let result = ir_check_storage(program)
    let analysis = program.analysis.parent!
    while analysis.lifetime_pending.first != null {
        analysis.lifetime_pending.remove(analysis.lifetime_pending.first!)
    }
    var cursor = program.functions.first
    while cursor != null {
        let function: IrFunction = cursor!
        let declaration = function.declaration.parent!
        function.writes_links = false
        while declaration.storage_effects.first != null {
            declaration.storage_effects.first!.destroy()
        }
        cursor = function.program.next
    }
    return result
}

// Walk backwards only along synchronous uses. Each first witness points
// toward an earlier discovery, even inside a recursive group.
func ir_restricted_error(function: IrFunction, call: IrNode, root: SemanticSymbol) -> Result<unit> {
    let declaration = function.declaration.parent!
    var path = "Cannot suspend in nosuspend: "
    append_text(path, declaration.name.get_name())
    var step = call.symbol.parent!
    append_text(path, " -> ")
    append_text(path, step.name.get_name())
    while step != root {
        step = step.ir_body.child!.suspension.child!.symbol.parent!
        append_text(path, " -> ")
        append_text(path, step.name.get_name())
    }
    let origin = call.origin!
    let source = semantic_site_source(semantic_body_source(declaration), origin)
    let analysis = function.program.parent!.analysis.parent!
    return Result<unit>.Err(semantic_error(analysis, source, semantic_position(source, origin), 343u32, path))
}

func ir_check_suspension(program: IrProgram) -> Result<unit> {
    let analysis = program.analysis.parent!
    let root = analysis.global_scope.child!.symbols.get(`cooperate`)!
    if root.ir_users.first == null {
        return Result<unit>.Ok(())
    }
    // Spawned inputs have independent storage. Only shared
    // effects cross this boundary; there is no argument mapping at a yield.
    for function in program.functions() {
        for use in function.declaration.parent!.ir_users() {
            if use.kind is Spawn && function.fiber_program.parent == null {
                program.fiber_entries.prepend(function)
            }
        }
    }
    if program.fiber_entries.first != null && analysis.entry.child != null {
        let initial = analysis.entry.child!.ir_body.child!
        if initial.fiber_program.parent == null {
            program.fiber_entries.prepend(initial)
        }
    }
    var pending: [SemanticSymbol] = [root]
    var index = 0u64
    while index < len(pending) {
        let target = pending[index]
        index += 1u64
        for call in target.ir_users() {
            let caller = call.function.parent!
            if call.kind is Call || call.kind is CallInitializer {
                // Every restricted site matters, even when another call already
                // established this caller's suspension effect.
                if call.restricted_call {
                    return ir_restricted_error(caller, call, root)
                }
                if caller.suspension.child == null {
                    caller.suspension.insert(call)
                    pending.push(caller.declaration.parent!)
                }
            }
        }
    }
    for function in program.functions() {
        if function.suspension.child != null {
            let symbol = function.declaration.parent!
            for part in symbol.declaration.first!.children() {
                if (part.kind is SyntaxKind.Modifier &&
                    semantic_text(symbol.declaring_source.parent!, part, "nosuspend")) {
                    return ir_restricted_error(function, function.suspension.child!, root)
                }
            }
        }
        let hook = function.declaration.parent!.finalizer.child
        if hook != null && hook!.ir_body.child != null && hook!.ir_body.child!.suspension.child != null {
            let declaration = hook!
            var path = "A final hook cannot suspend: final"
            var step = declaration
            while step != root {
                let witness = step.ir_body.child!.suspension.child!
                step = witness.symbol.parent!
                append_text(path, " -> ")
                append_text(path, step.name.get_name())
            }
            let source = declaration.declaring_source.parent!
            let position = semantic_position(source, declaration.declaration.first!)
            return Result<unit>.Err(semantic_error(analysis, source, position, 343u32, path))
        }
    }
    return Result<unit>.Ok(())
}

func ir_check_storage(program: IrProgram) -> Result<unit> {
    ir_check_suspension(program)?
    ir_discover_storage(program)?
    var cursor = program.functions.first
    while cursor != null {
        let function: IrFunction = cursor!
        // Diagnose an illegal hook before its effects can cause a secondary
        // invalid-receiver error in generated cleanup.
        let owner = function.declaration.parent!
        let hook = owner.finalizer.child
        if hook != null {
            let declaration: SemanticSymbol = hook!
            var current = declaration.storage_effects.first
            while current != null {
                let effect: LifetimeEffect = current!
                if effect.cause is Destruction && effect.storage_root.parent == owner {
                    let source = declaration.declaring_source.parent!
                    let position = semantic_position(source, declaration.declaration.first!)
                    let analysis = program.analysis.parent!
                    return Result<unit>.Err(semantic_error(analysis, source, position, 334u32,
                        "A final hook may not transitively destroy its own class."))
                }
                current = effect.function.next
            }
        }
        ir_local_storage(function)?
        cursor = function.program.next
    }
    return Result<unit>.Ok(())
}

// A consuming global assignment has an explicit Move feeding the Store.
class IrNode {
    func transfer_owner(self) -> IrNode? {
        if !(self.kind is Store) { return null }
        let target: IrNode = self.operands.first!.definition.parent!
        if !(target.kind is Global) { return null }
        let incoming: IrNode = self.operands.last!.definition.parent!
        if !(incoming.kind is Move) { return null }
        let holder: IrNode = incoming.operands.first!.definition.parent!
        if holder.kind is Local { return holder }
        return null
    }
}

// A branch may leave a selection dependent on more than one destination.
// Ask one destination at a time so joins and loop headers need only two bits.
func ir_local_storage(function: IrFunction) -> Result<unit> {
    var checked = false
    var cursor = function.nodes.first
    while cursor != null {
        let store: IrNode = cursor!
        cursor = store.function.next
        if store.transfer_owner() != null {
            if !checked && !ir_has_interior(function) {
                return ir_check_storage_once(function)
            }
            let target: IrNode = store.operands.first!.definition.parent!
            let symbol = target.symbol.parent!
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
    var cursor = function.nodes.first
    while cursor != null {
        let node: IrNode = cursor!
        if node.crosses_backing() {
            return true
        }
        cursor = node.function.next
    }
    return false
}

class IrNode {
    func crosses_backing(self) -> bool {
        if self.kind is Borrow {
            return self.is_buffer_lease()
        }
        return self.kind is SelectIndex || self.is_traversal_range()
    }
}

// Every destination has a Global address in the same fixed arena. A linear
// sweep avoids a separate visited list and does not follow unexecuted operands.
func ir_clear_destinations(function: IrFunction) {
    var cursor = function.nodes.first
    while cursor != null {
        let node: IrNode = cursor!
        cursor = node.function.next
        if node.kind is Global {
            let symbol = node.symbol.parent!
            symbol.backing_checked = false
        }
    }
}
