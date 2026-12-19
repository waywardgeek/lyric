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
    observe(source.logical_package.parent == group)
    observe(group.members.first == source)
    observe(scope.logical_package.parent == group)
    observe(group.declarations.child == scope)
    observe(group.run.parent == analysis)
    println("")

    observe(group.add_source(outsider))
    observe(second.add_source(source))
    observe(second.attach_scope(foreign_scope))
    observe(second.attach_scope(scope))
    observe(analysis.remove_package(group))
    observe(analysis.create_package(core) != null)
    println("")

    observe(source.logical_package.parent == group)
    observe(group.members.get_count() == 1)
    observe(outsider.logical_package.parent == null)
    observe(second.members.first == null)
    observe(second.declarations.child == null)
    observe(foreign_scope.logical_package.parent == null)
    observe(scope.logical_package.parent == group)
    observe(group.run.parent == analysis)
    observe(analysis.packages.get(core) == group)
    observe(analysis.packages.get_length() == 2)
    println("")

    // After each destruction inspect only live endpoints.
    group.destroy()
    observe(analysis.packages.get(core) == null)
    observe(analysis.packages.get_length() == 1)
    observe(source.logical_package.parent == null)
    observe(scope.logical_package.parent == null)
    observe(source.sources.parent == program)
    observe(scope.analysis.parent == analysis)
    println("")

    let remaining = analysis.packages.get(std.sym("example.other"))!
    observe(remaining.add_source(source))
    observe(remaining.attach_scope(scope))
    scope.destroy()
    observe(remaining.declarations.child == null)
    observe(analysis.scopes.first == null)
    observe(source.logical_package.parent == remaining)
    observe(remaining.run.parent == analysis)
    println("")

    let replacement = SemanticScope(analysis, null, null, null)
    observe(remaining.attach_scope(replacement))
    analysis.destroy()
    observe(program.analysis.child == null)
    observe(source.logical_package.parent == null)
    observe(source.sources.parent == program)
    observe(outsider.sources.parent == other)
    let live_run = other.analysis.child!
    observe(live_run.scopes.first!.analysis.parent == live_run)
    println("")

    let renewed = SemanticAnalysis(program)
    let fresh = SemanticScope(renewed, null, null, null)
    let home = renewed.create_package(std.sym("main"))!
    observe(home.add_source(source))
    observe(home.attach_scope(fresh))
    source.destroy()
    observe(program.source_files.first == null)
    observe(program.analysis.child == null)
    let survivor = other.analysis.child!
    observe(survivor.compilation.parent == other)
    observe(survivor.scopes.first!.analysis.parent == survivor)
    println("")
    program.destroy()
    types.compilations.first!.destroy()
}
