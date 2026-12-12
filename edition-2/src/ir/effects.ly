package compiler
import "common"

// Follow storage, not snapshots. A parameter Borrow has no input. A local
// Borrow aliases its only input; neither case creates independent backing.
func ir_storage_root(address: IrNode, depth: ref u64) -> IrNode {
    var node = address
    while true {
        if node.kind is SelectIndex {
            depth += 1u64
        } else if !(node.kind is AddressOf || (node.kind is Borrow && node.operands.get_first() != null)) {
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
    let root = ir_storage_root(node, ref level)
    if level != 0u64 {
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

enum IrStorageStep { Enter, ElseArm, Join, Backedge, Repeat, Leave, Mutate, Clear }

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
                    active: node.storage_active, incoming: node.storage_invalid, joined: false, backedge: false
                })
            }
            ElseArm => {
                node.storage_active = node.storage_frames[index].active
                ir_restore_selection(node, node.storage_frames[index].incoming)
            }
            Join => {
                if node.storage_invalid { node.storage_frames[index].joined = true }
            }
            Backedge => {
                if node.storage_invalid { node.storage_frames[index].backedge = true }
            }
            Repeat => {
                node.storage_active = node.storage_frames[index].active
                if node.storage_frames[index].backedge && !node.storage_frames[index].incoming {
                    node.storage_frames[index].incoming = true
                    changed = true
                }
                ir_restore_selection(node, node.storage_frames[index].incoming)
            }
            Leave => {
                node.storage_active = node.storage_frames[index].active
                ir_restore_selection(node, node.storage_frames[index].joined)
                node.storage_frames.truncate(index)
            }
            Mutate => { node.storage_invalid = true }
            Clear => {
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
    let root = ir_storage_root(address, ref depth)
    if root.kind is Borrow && root.symbol.get_parent() != focus.storage_root.get_parent() {
        lifetime_require(focus, root.symbol.get_parent()!, depth)
    }
}

func ir_mutation(function: IrFunction, address: IrNode, offset: u64,
    focus: LifetimeEffect?, call: IrNode?, imported: LifetimeEffect?) {
    var depth = offset
    let root = ir_storage_root(address, ref depth)
    if !(root.kind is Borrow) { return }
    let parameter = root.symbol.get_parent()!
    if focus == null {
        lifetime_effect(function.declaration.get_parent()!, parameter, depth)
        return
    }
    if parameter != focus!.storage_root.get_parent()! || depth != focus!.depth { return }
    if imported != null {
        var cursor = imported!.requirements.get_first()
        while cursor != null {
            let requirement: LifetimeRequirement = cursor!
            let actual = ir_actual(call!, requirement.parameter.get_parent()!)
            ir_require_path(focus!, actual, requirement.depth)
            cursor = requirement.effect.get_next()
        }
    }
    ir_storage_step(function, IrStorageStep.Mutate, 0u64)
}

// Requirements compare the paths at the call boundary, before any outgoing
// mutation is applied. A descriptor survives changes to its own payload.
func ir_call_overlaps(call: IrNode) -> bool {
    var cursor = call.symbol.get_parent()!.storage_effects.get_first()
    while cursor != null {
        let effect: LifetimeEffect = cursor!
        cursor = effect.function.get_next()
        var pending = effect.requirements.get_first()
        if pending == null { continue }
        var depth = effect.depth
        let changed = ir_actual(call, effect.storage_root.get_parent()!)
        let root = ir_storage_root(changed, ref depth)
        while pending != null {
            let requirement: LifetimeRequirement = pending!
            let used = ir_actual(call, requirement.parameter.get_parent()!)
            var selected = requirement.depth
            if ir_storage_root(used, ref selected) == root && selected > depth {
                return true
            }
            pending = requirement.effect.get_next()
        }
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
    let source = function.declaration.get_parent()!.declaring_source.get_parent()!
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
    let root = ir_storage_root(address, ref depth)
    var cursor = root.selections.get_first()
    while cursor != null {
        let selected: IrNode = cursor!
        // Removal detaches without destruction in this fixed arena.
        cursor = selected.storage_root.get_next()
        if depth != 0u64 {
            var level = 0u64
            ir_storage_root(selected, ref level)
            if level <= depth { continue }
        }
        if selected.storage_active { return false }
        root.selections.remove(selected)
        selected.storage_invalid = true
    }
    return true
}

func ir_storage_effects(function: IrFunction, node: IrNode, focus: LifetimeEffect?, local: bool) -> Result<unit> {
    if focus != null || local {
        var cursor = node.operands.get_first()
        while cursor != null {
            let operand: IrOperand = cursor!
            let address = operand.definition.get_parent()!
            if address.storage_invalid {
                if local {
                    return ir_storage_error(function, node, operand, false)
                }
                ir_require_path(focus!, address, 0u64)
            }
            cursor = operand.consumer.get_next()
        }
        if node.result is Address {
            node.storage_active = local && ir_protected_capture(node)
            if local && !node.storage_seen && (node.kind is SelectIndex || node.kind is Borrow) {
                ir_track_selection(node)
            }
            ir_restore_selection(node, false)
        }
    }
    if local && ir_destination_use(node.kind) {
        let target: IrNode = node.operands.get_first()!.definition.get_parent()!
        target.storage_active = false
    }
    if node.kind is Call {
        if local && ir_call_overlaps(node) {
            return ir_storage_error(function, node, null, false)
        }
        var current = node.symbol.get_parent()!.storage_effects.get_first()
        while current != null {
            let effect: LifetimeEffect = current!
            let actual = ir_actual(node, effect.storage_root.get_parent()!)
            if local {
                if !ir_invalidate(actual, effect.depth) {
                    return ir_storage_error(function, node, null, true)
                }
            } else {
                ir_mutation(function, actual, effect.depth, focus, node, effect)
            }
            current = effect.function.get_next()
        }
    } else if (node.kind is FreeArray || node.kind is ArrayReserve || node.kind is ArrayResize ||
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

// Only reachable operations contribute. Both alternatives are possible; a
// yielding condition can be false. No constant-condition reasoning here.
func ir_walk_storage(function: IrFunction, focus: LifetimeEffect?, local: bool) -> Result<unit> {
    let tracking = local || focus != null
    if tracking {
        // Locals and AddressOf temporaries have independent storage. Only
        // borrows and indexed slots can trace to a foreign parameter or
        // interior selection. Include even condition definitions up front:
        // they may still be available on exit, and need the loop frame.
        var candidate = function.nodes.get_first()
        while candidate != null {
            let address: IrNode = candidate!
            if address.kind is Borrow || address.kind is SelectIndex {
                function.captures.prepend(address)
            }
            candidate = address.function.get_next()
        }
    }
    var frames: [IrLifetimeFrame] = []
    var region = function.body.get_child()!
    var cursor = region.children.get_first()
    var continuing = true
    while true {
        if cursor == null {
            if len(frames) == 0u64 {
                break
            }
            let top = len(frames) - 1u64
            let control: IrNode = frames[top].control
            if tracking && continuing {
                if control.kind is While && !(region.role is Condition) {
                    ir_storage_step(function, IrStorageStep.Backedge, top)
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
                cursor = region.children.get_first()
                continuing = true
                continue
            }
            if tracking {
                if control.kind is While && ir_storage_step(function, IrStorageStep.Repeat, top) {
                    region = control.children.get_first()!
                    cursor = region.children.get_first()
                    continuing = true
                    continue
                }
                ir_storage_step(function, IrStorageStep.Leave, top)
            }
            continuing = frames[top].continues || (control.kind is If && continuing)
            frames.truncate(top)
            region = control.parent.get_parent()!
            if continuing {
                cursor = control.parent.get_next()
            }
            continue
        }
        let node: IrNode = cursor!
        if node.kind is If || node.kind is While {
            if tracking { ir_storage_step(function, IrStorageStep.Enter, len(frames)) }
            frames.push(IrLifetimeFrame { control: node, continues: false })
            region = node.children.get_first()!
            cursor = region.children.get_first()
        } else if node.kind is Break || node.kind is Continue || node.kind is Return || node.kind is Yield {
            if node.kind is Break || node.kind is Continue {
                var index = len(frames) - 1u64
                while frames[index].control != node.target.get_parent()! {
                    index -= 1u64
                }
                if node.kind is Break {
                    frames[index].continues = true
                    if tracking { ir_storage_step(function, IrStorageStep.Join, index) }
                } else if tracking {
                    ir_storage_step(function, IrStorageStep.Backedge, index)
                }
            }
            continuing = node.kind is Yield
            cursor = null
        } else {
            ir_storage_effects(function, node, focus, local)?
            cursor = node.parent.get_next()
        }
    }
    return Result<unit>.Ok(())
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
        ir_walk_storage(body, null, false)?
        var current = declaration.storage_effects.get_first()
        while current != null {
            let effect: LifetimeEffect = current!
            let result = ir_walk_storage(body, effect, false)
            ir_storage_step(body, IrStorageStep.Clear, 0u64)
            result?
            current = effect.function.get_next()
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
        let result = ir_walk_storage(function, null, true)
        ir_storage_step(function, IrStorageStep.Clear, 0u64)
        result?
        cursor = function.program.get_next()
    }
    return Result<unit>.Ok(())
}
