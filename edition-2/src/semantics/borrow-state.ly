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
                    then_invalid: false
                })
            }
            Else => {
                let index = len(node.lifetime_branches) - 1u64
                node.lifetime_branches[index].then_invalid = node.lifetime_invalid
                node.lifetime_invalid = node.lifetime_branches[index].incoming_invalid
            }
            Finish => {
                let index = len(node.lifetime_branches) - 1u64
                let frame = copy node.lifetime_branches[index]
                if then_continues && else_continues {
                    node.lifetime_invalid = frame.then_invalid || node.lifetime_invalid
                } else if then_continues {
                    node.lifetime_invalid = frame.then_invalid
                } else if !else_continues {
                    node.lifetime_invalid = frame.incoming_invalid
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
                    changed: false
                })
            }
            Condition => {
                let index = len(node.lifetime_loops) - 1u64
                node.lifetime_loops[index].normal_invalid = node.lifetime_invalid
            }
            Backedge => {
                let index = len(node.lifetime_loops) - 1u64
                if node.lifetime_invalid && !node.lifetime_loops[index].header_invalid {
                    node.lifetime_loops[index].header_invalid = true
                    node.lifetime_loops[index].changed = true
                }
            }
            Break => {
                let index = len(node.lifetime_loops) - 1u64
                if node.lifetime_invalid {
                    node.lifetime_loops[index].break_invalid = true
                }
            }
            Repeat => {
                let index = len(node.lifetime_loops) - 1u64
                changed = changed || node.lifetime_loops[index].changed
                node.lifetime_loops[index].changed = false
                node.lifetime_invalid = node.lifetime_loops[index].header_invalid
            }
            Finish => {
                let index = len(node.lifetime_loops) - 1u64
                let frame = copy node.lifetime_loops[index]
                node.lifetime_invalid = frame.normal_invalid || frame.break_invalid
                node.lifetime_loops.truncate(index)
            }
            Abort => {
                let index = len(node.lifetime_loops) - 1u64
                node.lifetime_invalid = node.lifetime_loops[index].incoming_invalid
                node.lifetime_loops.truncate(index)
            }
        }
        entry = node.lifetime_analysis.get_next()
    }
    return changed
}
