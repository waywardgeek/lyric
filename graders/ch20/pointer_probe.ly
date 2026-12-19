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

func pointer_report(name: [u8], flag: bool) {
    print(name)
    if flag {
        println(" true")
    } else {
        println(" false")
    }
}

func pointer_fixture(program: Compilation) {
    let loaded = load_program(program, "fixture.ly")
    if loaded.code != 0u32 {
        println(loaded.path)
    }
    let analysis = SemanticAnalysis(program)
    match semantic_check(analysis, false) {
        Err(error) => { println(error.message()) }
        Ok(_) => {}
    }
}

func pointer_resource(analysis: SemanticAnalysis) -> SemanticType {
    let group = analysis.packages.get(std.sym("main"))!
    let scope = group.declarations.child!
    return scope.symbols.get(std.sym("Resource"))!.semantic_type!
}

ffi func main() {
    let types = CanonicalTypes()
    let first = Compilation(types, false, false, ClassLayout.Aos)
    let second = Compilation(types, false, false, ClassLayout.Aos)
    // Loading can retire an analysis. Read both links after the last load.
    pointer_fixture(first)
    pointer_fixture(second)
    let a = first.analysis.child!
    let b = second.analysis.child!
    let scalar = canonical_type(types, ScalarKind.I32)
    let pointer = canonical_pointer(a, scalar)!
    pointer_report("shared", canonical_pointer(b, scalar) == pointer)
    pointer_report("kind", pointer.kind is ScalarKind.NativePointer)
    pointer_report("element", pointer.element.parent == scalar)
    pointer_report("numeric", semantic_integer_width(pointer.kind) != 0u64)
    pointer_report("nested", canonical_pointer(a, pointer) != null)
    let foreign = canonical_type(CanonicalTypes(), ScalarKind.I32)
    pointer_report("foreign", canonical_pointer(a, foreign) != null)
    pointer_report("foreign-linked", foreign.wrappers.first != null)

    let resource = pointer_resource(a)
    let other = pointer_resource(b)
    let native = canonical_pointer(a, resource)!
    let length = types.entries.get_length()
    pointer_report("repeat", canonical_pointer(a, resource) == native)
    pointer_report("cross", canonical_pointer(b, resource) != null)
    pointer_report("unchanged", types.entries.get_length() == length)
    pointer_report("reverse", resource.wrappers.first == native)
    pointer_report("duplicate", native.element.next != null)
    let array = canonical_array(native)
    pointer_report("array", array.element.parent == native)
    pointer_report("array-reverse", native.wrappers.first == array)
    let replacement = canonical_pointer(b, other)!
    pointer_report("same-spelling", replacement == native)

    // Retire the declaring analysis, never the permanent components.
    first.destroy()
    assert(types.compilations.get_count() == 1)
    let survivor = types.compilations.first!
    let live = survivor.analysis.child!
    pointer_report("attached", resource.class_symbol.child != null)
    pointer_report("retired", canonical_pointer(live, resource) != null)
    pointer_report("chain", array.element.parent == native && native.element.parent == resource)
    pointer_report("survivor", canonical_pointer(live, other) == replacement)
    survivor.destroy()
    pointer_report("second-attached", other.class_symbol.child != null)
}
