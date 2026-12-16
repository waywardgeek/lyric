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

// Retain counted syntax only. No symbol or instance survives retirement.
func observe_class(node: SyntaxNode) {
    let target = node.declared_symbol.parent
    if target == null { return }
    let symbol: SemanticSymbol = target!
    var header = symbol.declaration.first
    var reciprocal = true
    var contains = false
    while header != null {
        let part: SyntaxNode = header!
        reciprocal = reciprocal && part.declared_symbol.parent == symbol
        contains = contains || part == node
        header = part.declared_symbol.next
    }
    let count = symbol.declaration.get_count()
    println(f"class {symbol.name.get_name()} {count} {reciprocal} {contains}")
}

func observe_links(program: Compilation, analysis: SemanticAnalysis, roots: [SyntaxNode]) {
    var files = program.source_files.first
    while files != null {
        let source: SourceFile = files!
        let owner = source.logical_package.parent
        if owner != null {
            let scoped = owner!.declarations.child != null
            println(f"file {owner!.name.get_name()} {scoped} {source.path}")
        }
        let root: SyntaxNode = source.syntax_root.child!
        roots.push(root)
        var child = root.children.first
        while child != null {
            let node: SyntaxNode = child!
            if node.kind is SyntaxKind.Class { observe_class(node) }
            child = node.parent.next
        }
        files = source.sources.next
    }
    var pending = analysis.instances.first
    while pending != null {
        let instance: GenericSpecialization = pending!
        let concrete = instance.declaration.child
        if concrete != null {
            let symbol: SemanticSymbol = concrete!
            let contract: SyntaxNode = symbol.declaration.first!
            roots.push(contract)
            let body = symbol.implementation.child
            let separate = instance.template.parent!.implementation.child != null
            let attached = contract.declared_symbol.parent == symbol
            let linked = body != null && body!.implemented_symbol.parent == symbol
            println(f"instance {attached} {separate} {body != null} {linked}")
            if body != null { roots.push(body!) }
        }
        pending = instance.discovery.next
    }
}

func probe_syntax_detached(node: SyntaxNode) -> bool {
    if node.declared_symbol.parent != null || node.implemented_symbol.parent != null {
        return false
    }
    var child = node.children.first
    while child != null {
        let part: SyntaxNode = child!
        if !probe_syntax_detached(part) { return false }
        child = part.parent.next
    }
    return true
}

ffi func main() {
    let types = CanonicalTypes()
    let program = Compilation(types, false, false, ClassLayout.Aos)
    var path: [u8] = []
    path.resize(host_arg_size(1u64))
    let copied = host_arg_copy(1u64, ref path)
    let loaded = load_program(program, path)
    var roots: [SyntaxNode] = []
    var document: [u8] = []
    let emit = host_arg_count() > 2u64
    if loaded.code != 0u32 {
        println(f"load {loaded.code}")
    } else {
        let analysis = SemanticAnalysis(program)
        match semantic_check(analysis, emit) {
            Err(error) => { println(f"code LYC{analysis.diagnostic.code}") }
            Ok(_) => {
                println("code ok")
                if emit {
                    match emission_checked(program, document) {
                        Err(error) => { println("emission failed") }
                        Ok(_) => {}
                    }
                }
            }
        }
        observe_links(program, analysis, roots)
    }
    program.destroy()
    for root in roots {
        let unlinked = root.root_source.parent == null && probe_syntax_detached(root)
        println(f"retired {unlinked}")
    }
    println("document")
    print(document)
}
