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

func ir_export_mutation(function: SemanticSymbol, address: IrNode, offset: u64) {
    var depth = offset
    let root = ir_storage_root(address, ref depth)
    if root.kind is Borrow {
        lifetime_effect(function, root.symbol.get_parent()!, depth)
    }
}

func ir_storage_effects(function: SemanticSymbol, node: IrNode) {
    if node.kind is Call {
        var current = node.symbol.get_parent()!.storage_effects.get_first()
        while current != null {
            let effect: LifetimeEffect = current!
            let actual = ir_actual(node, effect.storage_root.get_parent()!)
            ir_export_mutation(function, actual, effect.depth)
            current = effect.function.get_next()
        }
    } else if (node.kind is FreeArray || node.kind is ArrayReserve || node.kind is ArrayResize ||
        node.kind is ArrayTruncate || node.kind is ArrayPush) {
        // Replacement releases old contents before Store. Normal cleanup of
        // an owning local has no formal root and exports nothing.
        ir_export_mutation(function, node.operands.get_first()!.definition.get_parent()!, 0u64)
    }
}

struct IrLifetimeFrame {
    control: IrNode,
    continues: bool,
}

// Only reachable operations contribute. Both alternatives are possible; a
// yielding condition can be false. No constant-condition reasoning here.
func ir_walk_storage(function: IrFunction) {
    let declaration = function.declaration.get_parent()!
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
            if region.role is Then || (region.role is Condition && continuing) {
                frames[top].continues = continuing
                region = control.children.get_last()!
                cursor = region.children.get_first()
                continuing = true
                continue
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
            frames.push(IrLifetimeFrame { control: node, continues: false })
            region = node.children.get_first()!
            cursor = region.children.get_first()
        } else if node.kind is Break || node.kind is Continue || node.kind is Return || node.kind is Yield {
            if node.kind is Break {
                var index = len(frames) - 1u64
                while frames[index].control != node.target.get_parent()! {
                    index -= 1u64
                }
                frames[index].continues = true
            }
            continuing = node.kind is Yield
            cursor = null
        } else {
            ir_storage_effects(declaration, node)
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
        ir_walk_storage(declaration.ir_body.get_child()!)
    }
}
