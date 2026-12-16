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
    let application = analysis.applications.get_first()!
    let argument = application.arguments.get_at(2u32)
    if scalar.dependencies.get_first() != argument {
        return false
    }
    return (argument.instance.get_parent() == application &&
        argument.argument_type.get_parent() == scalar &&
        argument.argument_type.get_next() == null && argument.endpoint.get_child() == null)
}

ffi func main() {
    let types = CanonicalTypes()
    let first = Compilation(types, false, false, ClassLayout.Aos)
    let second = Compilation(types, false, false, ClassLayout.Aos)
    let a = argument_fixture(first)
    let scalar = canonical_type(types, ScalarKind.I32)
    let instance = a.applications.get_first()!
    let original = instance.arguments.get_at(2u32)
    let before = argument_intact(a, scalar)
    let removed = scalar.dependencies.try_remove(original)
    let unchanged = (before && !removed && argument_intact(a, scalar) &&
        a.applications.get_first() == instance && instance.arguments.get_at(2u32) == original)
    if !unchanged {
        println("{}")
        return
    }
    let b = argument_fixture(second)
    let newer = b.applications.get_first()!.arguments.get_at(2u32)
    let both = (newer != original && scalar.dependencies.get_first() == newer &&
        newer.argument_type.get_next() == original && original.argument_type.get_next() == null)
    // The older dependency is not the head. Inspect only surviving objects.
    first.destroy()
    let survivor = argument_intact(b, scalar)
    second.destroy()
    let retired = both && survivor && scalar.dependencies.get_first() == null
    print("{\"live-type-dependency-detach-refused-without-mutation\":")
    print(f"{unchanged}")
    print(",\"analysis-retirement-detaches-only-its-arguments\":")
    print(f"{retired}")
    println("}")
}
