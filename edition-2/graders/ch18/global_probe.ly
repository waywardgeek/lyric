package compiler
import "common"
import "source"
import "output"
import "unicode"
import "lexer"
import "syntax"
import "parser"
import "semantics"
import "ir"
import "emission"

func probe_address(owner: Compilation, path: [u8]) -> IrNode? {
    let loaded = load_program(owner, path)
    if loaded.code != 0u32 { return null }
    let analysis = SemanticAnalysis(owner)
    match semantic_check(analysis, true) {
        Err(error) => { return null }
        Ok(_) => {}
    }
    let program = analysis.ir.get_child()!
    var function = program.functions.get_first()
    while function != null {
        var node = function!.nodes.get_first()
        while node != null {
            if node!.kind is Global { return node }
            node = node!.function.get_next()
        }
        function = function!.program.get_next()
    }
    return null
}

func probe_validation(program: IrProgram) {
    match ir_validate(program) {
        Err(error) => { println(error.message()) }
        Ok(_) => { println("ok") }
    }
}

func probe_globals(address: IrNode, other: IrNode) -> Result<unit> {
    let program = address.function.get_parent()!.program.get_parent()!
    let original = address.symbol.get_parent()!
    let scope = original.scope.get_parent()!
    let entry = scope.symbols.get(`main`)!
    let flag = scope.symbols.get(`flag`)!
    probe_validation(program)
    original.ir_users.remove(address)
    probe_validation(program)
    ir_select(address, entry)?
    probe_validation(program)
    entry.ir_users.remove(address)
    ir_select(address, flag)?
    probe_validation(program)
    flag.ir_users.remove(address)

    // An occupied address would reject even a same-analysis attachment.
    let foreign = other.symbol.get_parent()!
    let first = foreign.ir_users.get_first()
    let count = foreign.ir_users.get_count()
    match ir_select(address, foreign) {
        Ok(_) => { println("attached") }
        Err(error) => {
            let unchanged = (address.symbol.get_parent() == null && foreign.ir_users.get_first() == first &&
                foreign.ir_users.get_count() == count && other.symbol.get_parent() == foreign)
            print(error.message())
            println(f":{unchanged}")
        }
    }
    ir_select(address, original)?
    probe_validation(program)
    return Result<unit>.Ok(())
}

ffi func main() {
    let types = CanonicalTypes()
    let left = Compilation(types, false, false, ClassLayout.Aos)
    let right = Compilation(types, false, false, ClassLayout.Aos)
    let address = probe_address(left, "globals.ly")!
    let other = probe_address(right, "globals.ly")!
    match probe_globals(address, other) {
        Err(error) => { println(error.message()) }
        Ok(_) => {}
    }
    right.destroy()
    left.destroy()
}
