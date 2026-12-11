// Scratch state for structured borrow traversal. Acquisition and mutation update
// the existing syntax node's flag; branch joins never construct flow-state sets.
package compiler
import "common"

func lifetime_track(analysis: SemanticAnalysis, node: const ref SyntaxNode) {
    let owner = node.lifetime_analysis.get_parent()
    if owner != null {
        assert(owner == analysis)
        return
    }
    assert(!node.lifetime_invalid)
    assert(!node.lifetime_object_invalid)
    assert(!node.lifetime_occupied)
    assert(!node.lifetime_temporary)
    assert(len(node.lifetime_branches) == 0u64)
    assert(len(node.lifetime_loops) == 0u64)
    analysis.lifetime_touched.prepend(node)
}

func lifetime_branch(analysis: SemanticAnalysis, step: LifetimeBranchStep,
    then_continues: bool, else_continues: bool) {
    var entry = analysis.lifetime_touched.get_first()
    while entry != null {
        let node = entry!
        match step {
            Begin => {
                node.lifetime_branches.push(LifetimeBranchFrame {
                    incoming_invalid: node.lifetime_invalid,
                    then_invalid: false,
                    incoming_object_invalid: node.lifetime_object_invalid,
                    incoming_occupied: node.lifetime_occupied,
                    incoming_temporary: node.lifetime_temporary,
                    then_object_invalid: false,
                    then_occupied: false,
                    then_temporary: false
                })
            }
            Else => {
                let index = len(node.lifetime_branches) - 1u64
                node.lifetime_branches[index].then_invalid = node.lifetime_invalid
                node.lifetime_branches[index].then_object_invalid = node.lifetime_object_invalid
                node.lifetime_branches[index].then_occupied = node.lifetime_occupied
                node.lifetime_branches[index].then_temporary = node.lifetime_temporary
                node.lifetime_invalid = node.lifetime_branches[index].incoming_invalid
                node.lifetime_object_invalid = node.lifetime_branches[index].incoming_object_invalid
                node.lifetime_occupied = node.lifetime_branches[index].incoming_occupied
                node.lifetime_temporary = node.lifetime_branches[index].incoming_temporary
            }
            Finish => {
                let index = len(node.lifetime_branches) - 1u64
                let frame = copy node.lifetime_branches[index]
                if then_continues && else_continues {
                    node.lifetime_invalid = frame.then_invalid || node.lifetime_invalid
                    node.lifetime_object_invalid = frame.then_object_invalid || node.lifetime_object_invalid
                    node.lifetime_occupied = frame.then_occupied || node.lifetime_occupied
                    node.lifetime_temporary = frame.then_temporary || node.lifetime_temporary
                } else if then_continues {
                    node.lifetime_invalid = frame.then_invalid
                    node.lifetime_object_invalid = frame.then_object_invalid
                    node.lifetime_occupied = frame.then_occupied
                    node.lifetime_temporary = frame.then_temporary
                } else if !else_continues {
                    node.lifetime_invalid = frame.incoming_invalid
                    node.lifetime_object_invalid = frame.incoming_object_invalid
                    node.lifetime_occupied = frame.incoming_occupied
                    node.lifetime_temporary = frame.incoming_temporary
                }
                node.lifetime_branches.truncate(index)
            }
        }
        entry = node.lifetime_analysis.get_next()
    }
}

func lifetime_clear(analysis: SemanticAnalysis) {
    while analysis.lifetime_touched.get_first() != null {
        let node = analysis.lifetime_touched.get_first()!
        analysis.lifetime_touched.remove(node)
        node.lifetime_phase = 0u8
        node.lifetime_then = false
        node.lifetime_active = false
        node.lifetime_invalid = false
        node.lifetime_object_invalid = false
        node.lifetime_occupied = false
        node.lifetime_temporary = false
        node.lifetime_branches.truncate(0u64)
        node.lifetime_loops.truncate(0u64)
    }
}

// All enrolled nodes participate, including currently valid borrows. Thus an
// acquisition can clear its flag without losing its enclosing loop history.
func lifetime_loop(analysis: SemanticAnalysis, step: LifetimeLoopStep) -> bool {
    var changed = false
    var entry = analysis.lifetime_touched.get_first()
    while entry != null {
        let node = entry!
        match step {
            Begin => {
                node.lifetime_loops.push(LifetimeLoopFrame {
                    incoming_invalid: node.lifetime_invalid,
                    header_invalid: node.lifetime_invalid,
                    normal_invalid: false,
                    break_invalid: false,
                    incoming_object_invalid: node.lifetime_object_invalid,
                    incoming_occupied: node.lifetime_occupied,
                    incoming_temporary: node.lifetime_temporary,
                    header_object_invalid: node.lifetime_object_invalid,
                    header_occupied: node.lifetime_occupied,
                    header_temporary: node.lifetime_temporary,
                    normal_object_invalid: false,
                    normal_occupied: false,
                    normal_temporary: false,
                    break_object_invalid: false,
                    break_occupied: false,
                    break_temporary: false,
                    changed: false
                })
            }
            Condition => {
                let index = len(node.lifetime_loops) - 1u64
                node.lifetime_loops[index].normal_invalid = node.lifetime_invalid
                node.lifetime_loops[index].normal_object_invalid = node.lifetime_object_invalid
                node.lifetime_loops[index].normal_occupied = node.lifetime_occupied
                node.lifetime_loops[index].normal_temporary = node.lifetime_temporary
            }
            Backedge => {
                let index = len(node.lifetime_loops) - 1u64
                if node.lifetime_invalid && !node.lifetime_loops[index].header_invalid {
                    node.lifetime_loops[index].header_invalid = true
                    node.lifetime_loops[index].changed = true
                }
                if node.lifetime_object_invalid && !node.lifetime_loops[index].header_object_invalid {
                    node.lifetime_loops[index].header_object_invalid = true
                    node.lifetime_loops[index].changed = true
                }
                if node.lifetime_occupied && !node.lifetime_loops[index].header_occupied {
                    node.lifetime_loops[index].header_occupied = true
                    node.lifetime_loops[index].changed = true
                }
                if node.lifetime_temporary && !node.lifetime_loops[index].header_temporary {
                    node.lifetime_loops[index].header_temporary = true
                    node.lifetime_loops[index].changed = true
                }
            }
            Break => {
                let index = len(node.lifetime_loops) - 1u64
                if node.lifetime_invalid {
                    node.lifetime_loops[index].break_invalid = true
                }
                if node.lifetime_object_invalid {
                    node.lifetime_loops[index].break_object_invalid = true
                }
                if node.lifetime_occupied {
                    node.lifetime_loops[index].break_occupied = true
                }
                if node.lifetime_temporary {
                    node.lifetime_loops[index].break_temporary = true
                }
            }
            Repeat => {
                let index = len(node.lifetime_loops) - 1u64
                changed = changed || node.lifetime_loops[index].changed
                node.lifetime_loops[index].changed = false
                node.lifetime_invalid = node.lifetime_loops[index].header_invalid
                node.lifetime_object_invalid = node.lifetime_loops[index].header_object_invalid
                node.lifetime_occupied = node.lifetime_loops[index].header_occupied
                node.lifetime_temporary = node.lifetime_loops[index].header_temporary
            }
            Finish => {
                let index = len(node.lifetime_loops) - 1u64
                let frame = copy node.lifetime_loops[index]
                node.lifetime_invalid = frame.normal_invalid || frame.break_invalid
                node.lifetime_object_invalid = frame.normal_object_invalid || frame.break_object_invalid
                node.lifetime_occupied = frame.normal_occupied || frame.break_occupied
                node.lifetime_temporary = frame.normal_temporary || frame.break_temporary
                node.lifetime_loops.truncate(index)
            }
            Abort => {
                let index = len(node.lifetime_loops) - 1u64
                node.lifetime_invalid = node.lifetime_loops[index].incoming_invalid
                node.lifetime_object_invalid = node.lifetime_loops[index].incoming_object_invalid
                node.lifetime_occupied = node.lifetime_loops[index].incoming_occupied
                node.lifetime_temporary = node.lifetime_loops[index].incoming_temporary
                node.lifetime_loops.truncate(index)
            }
        }
        entry = node.lifetime_analysis.get_next()
    }
    return changed
}
