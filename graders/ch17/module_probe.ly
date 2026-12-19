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

func observe(value: bool) {
    if value {
        print("1")
    } else {
        print("0")
    }
}

func main() {
    let types = CanonicalTypes()
    let program = Compilation(types, false, false, ClassLayout.Aos)
    let other = Compilation(types, false, false, ClassLayout.Aos)
    let common = SourceModule(program, "/program/common")
    let driver = SourceModule(program, "/program")
    let declaration = SourceFile(program, "common/api.ly")
    let caller = SourceFile(program, "main.ly")
    let outsider = SourceFile(other, "other.ly")
    observe(common.add_source(declaration))
    observe(driver.add_source(caller))
    observe(common.add_importer(caller))
    observe(declaration.resident.parent == common)
    observe(common.residents.first == declaration)
    observe(source_imports(caller, common))
    observe(common.importers.first!.importer.parent == caller)
    println("")

    observe(common.add_source(outsider))
    observe(common.add_importer(outsider))
    observe(common.add_importer(caller))
    observe(driver.remove_source(declaration))
    observe(program.remove_source(caller))
    observe(program.remove_module(common))
    println("")

    observe(outsider.resident.parent == null)
    observe(outsider.imports.first == null)
    observe(caller.resident.parent == driver)
    observe(driver.residents.first == caller)
    observe(common.residents.first == declaration)
    observe(declaration.resident.parent == common)
    observe(common.residents.get_count() == 1)
    observe(caller.imports.get_count() == 1)
    observe(common.importers.get_count() == 1)
    observe(caller.imports.first == common.importers.first)
    observe(source_imports(caller, common))
    observe(caller.sources.parent == program)
    observe(common.program.parent == program)
    println("")

    // Observe only surviving endpoints, never a reclaimed object.
    common.destroy()
    let remaining = caller.resident.parent!
    observe(program.modules.first == remaining && remaining.directory.equals("/program"))
    observe(program.modules.get_count() == 1)
    observe(caller.imports.first == null)
    observe(declaration.resident.parent == null)
    observe(declaration.sources.parent == program)
    observe(caller.sources.parent == program)
    println("")

    observe(remaining.add_importer(declaration))
    declaration.destroy()
    let resident = remaining.residents.first!
    observe(program.source_files.first == resident)
    observe(program.source_files.get_count() == 1)
    observe(remaining.importers.first == null)
    observe(resident.path.equals("main.ly") && resident.resident.parent == remaining)
    println("")

    program.destroy()
    let survivor = types.compilations.first!
    let file = survivor.source_files.first!
    observe(survivor.types.parent == types)
    observe(types.compilations.get_count() == 1)
    observe(file.path.equals("other.ly"))
    observe(file.sources.parent == survivor)
    survivor.destroy()
    observe(types.compilations.first == null)
    println("")
}
