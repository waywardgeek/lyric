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

func probe_load(program: Compilation, path: [u8]) {
    let result = load_program(program, path)
    println(f"R{result.code}")
    println(result.path)
    var modules = program.modules.get_first()
    while modules != null {
        let owner: SourceModule = modules!
        print("M")
        println(owner.directory)
        modules = owner.program.get_next()
    }
    var files = program.source_files.get_first()
    while files != null {
        let source: SourceFile = files!
        print("S")
        println(source.path)
        println(source.resident.get_parent()!.directory)
        var edges = source.imports.get_first()
        while edges != null {
            let edge: ModuleImport = edges!
            print("I")
            println(edge.destination.get_parent()!.directory)
            edges = edge.importer.get_next()
        }
        files = source.sources.get_next()
    }
}

ffi func main() {
    let types = CanonicalTypes()
    let program = Compilation(types, false, false, ClassLayout.Aos)
    var i = 1u64
    while i < host_arg_count() {
        var path: [u8] = []
        path.resize(host_arg_size(i))
        let copied = host_arg_copy(i, ref path)
        probe_load(program, path)
        i += 1u64
    }
    program.destroy()
}
