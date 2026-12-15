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

func probe_return(scope: SemanticScope, name: Sym) -> SemanticType {
    return scope.symbols.get(name)!.semantic_type!
}

func observe_identity(flag: bool) {
    if flag {
        println("true")
    } else {
        println("false")
    }
}

ffi func main() {
    let types = CanonicalTypes()
    let program = Compilation(types, false, false, ClassLayout.Aos)
    let loaded = load_with_library(program, "program", "stdlib")
    if loaded.code != 0u32 {
        println(loaded.path)
        program.destroy()
        return
    }
    let analysis = SemanticAnalysis(program)
    match semantic_check(analysis, false) {
        Err(error) => {
            println(error.message())
            program.destroy()
            return
        }
        Ok(_) => {}
    }
    let group = analysis.packages.get(std.sym("main"))!
    let scope = group.declarations.get_child()!
    let status = probe_return(scope, std.sym("status"))
    let number = probe_return(scope, std.sym("number"))
    let done = probe_return(scope, std.sym("done"))
    let plain = probe_return(scope, std.sym("plain"))
    let box = probe_return(scope, std.sym("box"))
    observe_identity(semantic_status(status))
    observe_identity(semantic_result_value(number) == plain)
    observe_identity(semantic_result_value(done) == probe_return(scope, std.sym("plainUnit")))
    observe_identity(!semantic_status(plain) && !semantic_status(number) &&
        semantic_result_value(status) == null && semantic_result_value(box) == null)
    program.destroy()
    observe_identity(!semantic_status(status) && semantic_result_value(number) == null)
}
