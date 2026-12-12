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

enum IrStorageStep { Enter, ElseArm, Join, Backedge, Repeat, Leave, Mutate, Clear }

// A focused walk tracks whether this one cause has occurred since each
// address was captured. Never chase operands of unexecuted definitions.
func ir_storage_step(function: IrFunction, step: IrStorageStep, index: u64) -> bool {
    var changed = false
    var cursor = function.nodes.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        cursor = node.function.get_next()
        if !(node.result is Address) { continue }
        match step {
            Enter => {
                node.storage_frames.push(IrStorageFrame {
                    incoming: node.storage_invalid, joined: false, backedge: false
                })
            }
            ElseArm => { node.storage_invalid = node.storage_frames[index].incoming }
            Join => {
                if node.storage_invalid { node.storage_frames[index].joined = true }
            }
            Backedge => {
                if node.storage_invalid { node.storage_frames[index].backedge = true }
            }
            Repeat => {
                if node.storage_frames[index].backedge && !node.storage_frames[index].incoming {
                    node.storage_frames[index].incoming = true
                    changed = true
                }
                node.storage_invalid = node.storage_frames[index].incoming
            }
            Leave => {
                node.storage_invalid = node.storage_frames[index].joined
                node.storage_frames.truncate(index)
            }
            Mutate => { node.storage_invalid = true }
            Clear => {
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

func ir_storage_effects(function: IrFunction, node: IrNode, focus: LifetimeEffect?) {
    if focus != null {
        // All arguments are used before applying any callee mutation. A
        // fresh capture must first validate the address it was derived from.
        var cursor = node.operands.get_first()
        while cursor != null {
            let operand: IrOperand = cursor!
            let address = operand.definition.get_parent()!
            if address.storage_invalid { ir_require_path(focus!, address, 0u64) }
            cursor = operand.consumer.get_next()
        }
        if node.result is Address { node.storage_invalid = false }
    }
    if node.kind is Call {
        var current = node.symbol.get_parent()!.storage_effects.get_first()
        while current != null {
            let effect: LifetimeEffect = current!
            let actual = ir_actual(node, effect.storage_root.get_parent()!)
            ir_mutation(function, actual, effect.depth, focus, node, effect)
            current = effect.function.get_next()
        }
    } else if (node.kind is FreeArray || node.kind is ArrayReserve || node.kind is ArrayResize ||
        node.kind is ArrayTruncate || node.kind is ArrayPush) {
        let address = node.operands.get_first()!.definition.get_parent()!
        ir_mutation(function, address, 0u64, focus, null, null)
    }
}

struct IrLifetimeFrame {
    control: IrNode,
    continues: bool,
}

// Only reachable operations contribute. Both alternatives are possible; a
// yielding condition can be false. No constant-condition reasoning here.
func ir_walk_storage(function: IrFunction, focus: LifetimeEffect?) {
    var frames: [IrLifetimeFrame] = []
    var region = function.body.get_child()!
    var cursor = region.children.get_first()
    var continuing = true
    while true {
        if cursor == null {
            if len(frames) == 0u64 {
                return
            }
            let top = len(frames) - 1u64
            let control: IrNode = frames[top].control
            if focus != null && continuing {
                if control.kind is While && !(region.role is Condition) {
                    ir_storage_step(function, IrStorageStep.Backedge, top)
                } else {
                    ir_storage_step(function, IrStorageStep.Join, top)
                }
            }
            if region.role is Then || (region.role is Condition && continuing) {
                if region.role is Then && focus != null {
                    ir_storage_step(function, IrStorageStep.ElseArm, top)
                }
                frames[top].continues = continuing
                region = control.children.get_last()!
                cursor = region.children.get_first()
                continuing = true
                continue
            }
            if focus != null {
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
            if focus != null { ir_storage_step(function, IrStorageStep.Enter, len(frames)) }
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
                    if focus != null { ir_storage_step(function, IrStorageStep.Join, index) }
                } else if focus != null {
                    ir_storage_step(function, IrStorageStep.Backedge, index)
                }
            }
            continuing = node.kind is Yield
            cursor = null
        } else {
            ir_storage_effects(function, node, focus)
            cursor = node.parent.get_next()
        }
    }
}

// Requires validated execution and fresh summaries. Removing before the walk
// lets newly discovered recursive effects schedule another visit.
func ir_discover_storage(program: IrProgram) {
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
        ir_walk_storage(body, null)
        var current = declaration.storage_effects.get_first()
        while current != null {
            let effect: LifetimeEffect = current!
            ir_walk_storage(body, effect)
            ir_storage_step(body, IrStorageStep.Clear, 0u64)
            current = effect.function.get_next()
        }
    }
}
