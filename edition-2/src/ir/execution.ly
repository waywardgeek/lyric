package compiler
import "common"

// One frame per open control, not one snapshot per path. For a choice,
// continues records a yielding first arm. For a loop it records an exit and
// exit_depth is the prefix guaranteed on the first such exit.
struct ExecutionFrame {
    control: IrNode,
    entry_depth: u64,
    exit_depth: u64,
    continues: bool,
    // Pending moves in the enclosing region, and total at control entry.
    outer: u64,
    inherited: u64,
    undo: u64,
    split: u64,
}

func ir_forget(var definitions: [IrNode], depth: u64) {
    while len(definitions) > depth {
        let last = len(definitions) - 1u64
        let node: IrNode = definitions[last]
        node.execution_available = false
        definitions.truncate(last)
    }
}

// Each Move has exactly one use. Two yielding arms therefore cannot both
// consume the same inherited Move. Restore the entry counts for their union;
// if only one arm yields, keep only its decrements. Log just cross-region
// decrements, never a snapshot of the pending transfers.
func ir_restore_moves(var frames: [ExecutionFrame], undo: [u64], start: u64) {
    var i = start
    while i < len(undo) {
        frames[undo[i]].outer = frames[undo[i]].outer + 1u64
        i += 1u64
    }
}

// Requires complete, locally valid IR. The function arena stays fixed.
func ir_validate_execution(function: IrFunction) -> Result<unit> {
    var definitions: [IrNode] = []
    let result = ir_walk_execution(function.body.get_child()!, definitions)
    ir_forget(definitions, 0u64)
    return result
}

func ir_walk_execution(root: IrNode, var definitions: [IrNode]) -> Result<unit> {
    var frames: [ExecutionFrame] = []
    var undo: [u64] = []
    var pending = 0u64
    var local = 0u64
    var region = root
    var cursor = region.children.get_first()
    var finished = false
    var continuing = false
    while true {
        if !finished && cursor == null {
            // Loop backedges and natural scope exits preserve the incoming moves.
            if region == root || !(region.role is Body) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR return or yield"))
            }
            if local != 0u64 || pending != frames[len(frames) - 1u64].inherited {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "IR body changes transfers"))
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
            // Borrow first: the bootstrap copies the entire array for copy frames[top].
            let top_slot = frames[top]
            let frame = copy top_slot
            let control: IrNode = frame.control
            if control.kind is If {
                ir_forget(definitions, frame.entry_depth)
                if region.role is Then {
                    ir_restore_moves(frames, undo, frame.undo)
                    if !continuing {
                        undo.truncate(frame.undo)
                    }
                    frames[top].split = len(undo)
                    frames[top].continues = continuing
                    pending = frame.inherited
                    local = 0u64
                    region = control.children.get_last()!
                    cursor = region.children.get_first()
                    finished = false
                } else {
                    if frame.continues || !continuing {
                        ir_restore_moves(frames, undo, frame.split)
                        pending = frame.inherited
                        if frame.continues && !continuing {
                            undo.truncate(frame.split)
                            var replay = frame.undo
                            while replay < frame.split {
                                frames[undo[replay]].outer = frames[undo[replay]].outer - 1u64
                                pending -= 1u64
                                replay += 1u64
                            }
                        } else {
                            undo.truncate(frame.undo)
                        }
                    }
                    continuing = continuing || frame.continues
                    produced = control
                }
            } else if region.role is Condition && continuing {
                if pending != frame.inherited {
                    return Result<unit>.Err(Status.error(StatusCode.Internal, "IR test consumes outer transfer"))
                }
                // The test can fail. Its definitions also reach the body.
                frames[top].exit_depth = len(definitions)
                frames[top].continues = true
                region = control.children.get_last()!
                cursor = region.children.get_first()
                finished = false
            } else {
                ir_restore_moves(frames, undo, frame.undo)
                undo.truncate(frame.undo)
                pending = frame.inherited
                ir_forget(definitions, frame.exit_depth)
                continuing = frame.continues || (control.kind is Scope && continuing)
            }
            // Switching to the second child keeps the frame open. Only a
            // completed control can publish a result in the parent region.
            if finished {
                local = frames[top].outer
                // Only changes to still-open ancestors need further restoration.
                var read = frame.undo
                var write = read
                while read < len(undo) {
                    if undo[read] < top {
                        undo[write] = undo[read]
                        write += 1u64
                    }
                    read += 1u64
                }
                undo.truncate(write)
                frames.truncate(top)
                region = control.parent.get_parent()!
                if continuing {
                    finished = false
                    cursor = control.parent.get_next()
                }
            }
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
                if definition.kind is Move {
                    let owner = definition.parent.get_parent()!
                    if owner == region {
                        local -= 1u64
                    } else {
                        var depth = len(frames)
                        while depth > 0u64 && frames[depth - 1u64].control.parent.get_parent() != owner {
                            depth -= 1u64
                        }
                        if depth == 0u64 {
                            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR transfer frame"))
                        }
                        depth -= 1u64
                        frames[depth].outer = frames[depth].outer - 1u64
                        undo.push(depth)
                    }
                    pending -= 1u64
                }
                input = slot.consumer.get_next()
            }
            if node.kind is If || node.kind is While || node.kind is Scope {
                frames.push(ExecutionFrame { control: node, entry_depth: len(definitions),
                    exit_depth: len(definitions), continues: false,
                    outer: local, inherited: pending, undo: len(undo), split: len(undo) })
                local = 0u64
                region = node.children.get_first()!
                cursor = region.children.get_first()
            } else {
                if node.kind is Move {
                    local += 1u64
                    pending += 1u64
                }
                if (node.kind is Return && pending != 0u64) || (node.kind is Yield && local != 0u64) {
                    return Result<unit>.Err(Status.error(StatusCode.Internal, "IR exit abandons transfer"))
                }
                if node.kind is Leave {
                    // Nested regions save their parent's local count in outer.
                    // No move from inside the scope may substitute for one
                    // inherited at entry, even if the totals match.
                    let target = node.target.get_parent()!
                    var depth = len(frames) - 1u64
                    while frames[depth].control != target {
                        if frames[depth].outer != 0u64 {
                            return Result<unit>.Err(Status.error(StatusCode.Internal, "IR leave abandons transfer"))
                        }
                        depth -= 1u64
                    }
                    if local != 0u64 || pending != frames[depth].inherited {
                        return Result<unit>.Err(Status.error(StatusCode.Internal, "IR leave changes transfers"))
                    }
                    frames[depth].continues = true
                    continuing = false
                    finished = true
                } else if node.kind is Return || node.kind is Yield {
                    continuing = node.kind is Yield
                    finished = true
                } else if !(node.result is None) {
                    produced = node
                }
            }
        }
        if !finished && produced != null {
            let value: IrNode = produced!
            value.execution_available = true
            definitions.push(value)
        }
    }
}
