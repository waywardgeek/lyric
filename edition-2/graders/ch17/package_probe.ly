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
    let source = SourceFile(program, "main.ly")
    let outsider = SourceFile(other, "other.ly")
    let analysis = SemanticAnalysis(program)
    let foreign_run = SemanticAnalysis(other)
    let scope = SemanticScope(analysis, null, null, null)
    let foreign_scope = SemanticScope(foreign_run, null, null, null)
    let core = std.sym("example.core")
    let group = analysis.create_package(core)!
    let second = analysis.create_package(std.sym("example.other"))!
    observe(group.add_source(source))
    observe(group.attach_scope(scope))
    observe(source.logical_package.get_parent() == group)
    observe(group.members.get_first() == source)
    observe(scope.logical_package.get_parent() == group)
    observe(group.declarations.get_child() == scope)
    observe(group.run.get_parent() == analysis)
    println("")

    observe(group.add_source(outsider))
    observe(second.add_source(source))
    observe(second.attach_scope(foreign_scope))
    observe(second.attach_scope(scope))
    observe(analysis.remove_package(group))
    observe(analysis.create_package(core) != null)
    println("")

    observe(source.logical_package.get_parent() == group)
    observe(group.members.get_count() == 1)
    observe(outsider.logical_package.get_parent() == null)
    observe(second.members.get_first() == null)
    observe(second.declarations.get_child() == null)
    observe(foreign_scope.logical_package.get_parent() == null)
    observe(scope.logical_package.get_parent() == group)
    observe(group.run.get_parent() == analysis)
    observe(analysis.packages.get(core) == group)
    observe(analysis.packages.get_length() == 2)
    println("")

    // After each destruction inspect only live endpoints.
    group.destroy()
    observe(analysis.packages.get(core) == null)
    observe(analysis.packages.get_length() == 1)
    observe(source.logical_package.get_parent() == null)
    observe(scope.logical_package.get_parent() == null)
    observe(source.sources.get_parent() == program)
    observe(scope.analysis.get_parent() == analysis)
    println("")

    observe(second.add_source(source))
    observe(second.attach_scope(scope))
    scope.destroy()
    observe(second.declarations.get_child() == null)
    observe(analysis.scopes.get_first() == null)
    observe(source.logical_package.get_parent() == second)
    observe(second.run.get_parent() == analysis)
    println("")

    let replacement = SemanticScope(analysis, null, null, null)
    observe(second.attach_scope(replacement))
    analysis.destroy()
    observe(program.analysis.get_child() == null)
    observe(source.logical_package.get_parent() == null)
    observe(source.sources.get_parent() == program)
    observe(outsider.sources.get_parent() == other)
    observe(foreign_scope.analysis.get_parent() == foreign_run)
    println("")

    let renewed = SemanticAnalysis(program)
    let fresh = SemanticScope(renewed, null, null, null)
    let home = renewed.create_package(std.sym("main"))!
    observe(home.add_source(source))
    observe(home.attach_scope(fresh))
    source.destroy()
    observe(program.source_files.get_first() == null)
    observe(program.analysis.get_child() == null)
    observe(other.analysis.get_child() == foreign_run)
    observe(foreign_scope.analysis.get_parent() == foreign_run)
    println("")
    program.destroy()
    other.destroy()
}
