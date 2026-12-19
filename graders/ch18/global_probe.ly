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

func prepare_globals(owner: Compilation, path: [u8]) {
    let loaded = load_program(owner, path)
    assert(loaded.code == 0u32)
    let analysis = SemanticAnalysis(owner)
    match semantic_check(analysis, true) {
        Err(error) => { println(error.message()) }
        Ok(_) => {}
    }
}

func probe_address(owner: Compilation) -> IrNode? {
    let program = owner.analysis.child!.ir.child!
    var function = program.functions.first
    while function != null {
        var node = function!.nodes.first
        while node != null {
            if node!.kind is Global { return node }
            node = node!.function.next
        }
        function = function!.program.next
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
    let program = address.function.parent!.program.parent!
    let original = address.symbol.parent!
    let scope = original.scope.parent!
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
    let foreign = other.symbol.parent!
    let first = foreign.ir_users.first
    let count = foreign.ir_users.get_count()
    match ir_select(address, foreign) {
        Ok(_) => { println("attached") }
        Err(error) => {
            let unchanged = (address.symbol.parent == null && foreign.ir_users.first == first &&
                foreign.ir_users.get_count() == count && other.symbol.parent == foreign)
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
    // Simplification can delete IR nodes. Finish both builds before lookup.
    prepare_globals(left, "globals.ly")
    prepare_globals(right, "globals.ly")
    let address = probe_address(left)!
    let other = probe_address(right)!
    match probe_globals(address, other) {
        Err(error) => { println(error.message()) }
        Ok(_) => {}
    }
    right.destroy()
    assert(types.compilations.get_count() == 1)
    types.compilations.first!.destroy()
}
