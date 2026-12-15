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
    observe(declaration.resident.get_parent() == common)
    observe(common.residents.get_first() == declaration)
    observe(source_imports(caller, common))
    observe(common.importers.get_first()!.importer.get_parent() == caller)
    println("")

    observe(common.add_source(outsider))
    observe(common.add_importer(outsider))
    observe(common.add_importer(caller))
    observe(driver.remove_source(declaration))
    observe(program.remove_source(caller))
    observe(program.remove_module(common))
    println("")

    observe(outsider.resident.get_parent() == null)
    observe(outsider.imports.get_first() == null)
    observe(caller.resident.get_parent() == driver)
    observe(driver.residents.get_first() == caller)
    observe(common.residents.get_first() == declaration)
    observe(declaration.resident.get_parent() == common)
    observe(common.residents.get_count() == 1)
    observe(caller.imports.get_count() == 1)
    observe(common.importers.get_count() == 1)
    observe(caller.imports.get_first() == common.importers.get_first())
    observe(source_imports(caller, common))
    observe(caller.sources.get_parent() == program)
    observe(common.program.get_parent() == program)
    println("")

    // Observe only surviving endpoints, never a reclaimed object.
    common.destroy()
    observe(program.modules.get_first() == driver)
    observe(program.modules.get_count() == 1)
    observe(caller.imports.get_first() == null)
    observe(declaration.resident.get_parent() == null)
    observe(declaration.sources.get_parent() == program)
    observe(caller.sources.get_parent() == program)
    println("")

    observe(driver.add_importer(declaration))
    declaration.destroy()
    observe(program.source_files.get_first() == caller)
    observe(program.source_files.get_count() == 1)
    observe(driver.importers.get_first() == null)
    observe(driver.residents.get_first() == caller)
    println("")

    program.destroy()
    observe(types.compilations.get_first() == other)
    observe(types.compilations.get_count() == 1)
    observe(other.source_files.get_first() == outsider)
    observe(outsider.sources.get_parent() == other)
    other.destroy()
    observe(types.compilations.get_first() == null)
    println("")
}
