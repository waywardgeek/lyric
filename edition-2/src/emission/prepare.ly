package compiler
import "common"

func emission_prepare(compilation: Compilation) {
    // Rebuild from the current graph, including literals introduced by edits.
    while compilation.constants.get_first() != null {
        compilation.constants.get_first()!.destroy()
    }
    let program = compilation.analysis.get_child()!.ir.get_child()!
    var current = program.functions.get_first()
    while current != null {
        let function: IrFunction = current!
        var item = function.nodes.get_first()
        while item != null {
            let node: IrNode = item!
            match node.literal {
                Bytes(spelling) => {
                    let constant = emission_constant(compilation, spelling)
                }
                _ => {}
            }
            item = node.function.get_next()
        }
        current = function.program.get_next()
    }
}
