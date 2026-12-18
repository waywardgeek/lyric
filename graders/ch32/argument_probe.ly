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

func argument_fixture(program: Compilation) -> SemanticAnalysis {
    let loaded = load_program(program, "fixture.ly")
    if loaded.code != 0u32 {
        println(loaded.path)
    }
    let analysis = SemanticAnalysis(program)
    match semantic_check(analysis, false) {
        Err(error) => { println(error.message()) }
        Ok(_) => {}
    }
    return analysis
}

// Inspect the actual third argument, not the second endpoint.
func argument_intact(analysis: SemanticAnalysis, scalar: SemanticType) -> bool {
    let application = analysis.applications.first!
    let argument = application.arguments.get_at(2u32)
    if scalar.dependencies.first != argument {
        return false
    }
    return (argument.instance.parent == application &&
        argument.argument_type.parent == scalar &&
        argument.argument_type.next == null && argument.endpoint.child == null)
}

ffi func main() {
    let types = CanonicalTypes()
    let first = Compilation(types, false, false, ClassLayout.Aos)
    let second = Compilation(types, false, false, ClassLayout.Aos)
    let a = argument_fixture(first)
    let scalar = canonical_type(types, ScalarKind.I32)
    let instance = a.applications.first!
    let original = instance.arguments.get_at(2u32)
    let before = argument_intact(a, scalar)
    let removed = scalar.dependencies.try_remove(original)
    let unchanged = (before && !removed && argument_intact(a, scalar) &&
        a.applications.first == instance && instance.arguments.get_at(2u32) == original)
    if !unchanged {
        println("{}")
        return
    }
    let b = argument_fixture(second)
    let newer = b.applications.first!.arguments.get_at(2u32)
    let both = (newer != original && scalar.dependencies.first == newer &&
        newer.argument_type.next == original && original.argument_type.next == null)
    // The older dependency is not the head. Inspect only surviving objects.
    first.destroy()
    let survivor = argument_intact(b, scalar)
    second.destroy()
    let retired = both && survivor && scalar.dependencies.first == null
    print("{\"live-type-dependency-detach-refused-without-mutation\":")
    print(f"{unchanged}")
    print(",\"analysis-retirement-detaches-only-its-arguments\":")
    print(f"{retired}")
    println("}")
}
