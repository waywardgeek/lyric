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

func observe_load(program: Compilation, diagnostic: Diagnostic) {
    var code: [u8] = []
    append_number(code, diagnostic.code as u64)
    println(code)
    println(diagnostic.path)
    var file = program.source_files.get_first()
    while file != null {
        let source = file!
        println(source.path)
        println(source.resident.get_parent()!.directory)
        file = source.sources.get_next()
    }
    println("modules")
    var current = program.modules.get_first()
    while current != null {
        let owner = current!
        println(owner.directory)
        if owner.library {
            println("library")
        } else {
            println("program")
        }
        current = owner.program.get_next()
    }
    println("end")
}

ffi func observe_retry(directory: [u8]) {
    let types = CanonicalTypes()
    let program = Compilation(types, false, false, ClassLayout.Aos)
    let failed = load_with_library(program, "program", directory)
    observe_load(program, failed)
    let retried = load_with_library(program, "program", "good")
    observe_load(program, retried)
    program.destroy()
}

ffi func main() {
    observe_retry("bad-parse")
    observe_retry("bad-io")
    observe_retry("program")
}
