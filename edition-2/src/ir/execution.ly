package compiler
import "common"

// One frame per open If or While, not one snapshot per path. For a choice,
// continues records a yielding first arm. For a loop it records an exit and
// exit_depth is the prefix guaranteed on the first such exit.
struct ExecutionFrame {
    control: IrNode,
    entry_depth: u64,
    exit_depth: u64,
    continues: bool,
}

func ir_forget(definitions: ref [IrNode], depth: u64) {
    while len(definitions) > depth {
        let last = len(definitions) - 1u64
        let node: IrNode = definitions[last]
        node.execution_available = false
        definitions.truncate(last)
    }
}

// Requires complete, locally valid scalar IR. The function arena stays fixed.
func ir_validate_execution(function: IrFunction) -> Result<unit> {
    var definitions: [IrNode] = []
    let result = ir_walk_execution(function.body.get_child()!, ref definitions)
    ir_forget(ref definitions, 0u64)
    return result
}

func ir_walk_execution(root: IrNode, definitions: ref [IrNode]) -> Result<unit> {
    var frames: [ExecutionFrame] = []
    var region = root
    var cursor = region.children.get_first()
    var finished = false
    var continuing = false
    while true {
        if !finished && cursor == null {
            // Ordinary fallthrough is only the backedge of a loop body.
            if region == root || !(region.role is Body) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR return or yield"))
            }
            finished = true
            continuing = true
        }
        var produced: IrNode? = null
        if finished {
            if region == root {
                return Result<unit>.Ok(())
            }
            let top = len(frames) - 1u64
            let frame = copy frames[top]
            let control: IrNode = frame.control
            if control.kind is If {
                ir_forget(ref definitions, frame.entry_depth)
                if region.role is Then {
                    frames[top].continues = continuing
                    region = control.children.get_last()!
                    cursor = region.children.get_first()
                    finished = false
                    continue
                }
                continuing = continuing || frame.continues
                produced = control
            } else if region.role is Condition && continuing {
                // A yielded test can be false. Keep its full prefix through
                // the body even if an earlier break shortened the exit prefix.
                if !frame.continues {
                    frames[top].exit_depth = len(definitions)
                    frames[top].continues = true
                }
                region = control.children.get_last()!
                cursor = region.children.get_first()
                finished = false
                continue
            } else {
                ir_forget(ref definitions, frame.exit_depth)
                continuing = frame.continues
            }
            frames.truncate(top)
            region = control.parent.get_parent()!
            if !continuing {
                continue
            }
            finished = false
            cursor = control.parent.get_next()
        } else {
            let node: IrNode = cursor!
            cursor = node.parent.get_next()
            var input = node.operands.get_first()
            while input != null {
                let slot: IrOperand = input!
                let definition: IrNode = slot.definition.get_parent()!
                if !definition.execution_available {
                    return Result<unit>.Err(Status.error(StatusCode.Internal, "IR definition has not executed"))
                }
                input = slot.consumer.get_next()
            }
            if node.kind is If || node.kind is While {
                frames.push(ExecutionFrame { control: node, entry_depth: len(definitions),
                    exit_depth: len(definitions), continues: false })
                region = node.children.get_first()!
                cursor = region.children.get_first()
                continue
            }
            if node.kind is Break {
                // A break in the condition can skip later definitions. Strip
                // intervening private scopes using the outermost child's entry
                // depth. Subsequent exits can only extend that same prefix.
                var depth = len(definitions)
                var index = len(frames) - 1u64
                while frames[index].control != node.target.get_parent()! {
                    depth = frames[index].entry_depth
                    index -= 1u64
                }
                if !frames[index].continues {
                    frames[index].exit_depth = depth
                    frames[index].continues = true
                }
            }
            if node.kind is Break || node.kind is Continue || node.kind is Return || node.kind is Yield {
                continuing = node.kind is Yield
                finished = true
                continue
            }
            if !(node.result is None) {
                produced = node
            }
        }
        if produced != null {
            let value: IrNode = produced!
            value.execution_available = true
            definitions.push(value)
        }
    }
}
