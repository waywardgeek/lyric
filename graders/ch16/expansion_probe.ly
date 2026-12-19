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

func probe_parse(compilation: Compilation, text: [u8]) -> bool {
    let source = SourceFile(compilation, "expansion.ly")
    source.bytes = copy text
    let scan = source.scan(false)
    if scan.code != 0u32 {
        return false
    }
    let tokens = tokenize(source)
    if tokens.code != 0u32 {
        return false
    }
    let parsed = parse_syntax(source, false)
    return parsed.code == 0u32
}

func exercise(compilation: Compilation, cascade: bool) -> Result<unit> {
    let analysis = SemanticAnalysis(compilation)
    semantic_declarations(analysis)?
    let global = analysis.packages.get(std.sym("main"))!.declarations.child!
    let producer = scope_lookup(global, std.sym("producer"))!
    let one: SyntaxNode = semantic_body(scope_lookup(global, std.sym("first"))!)!.children.first!
    let two: SyntaxNode = semantic_body(scope_lookup(global, std.sym("second"))!)!.children.first!
    let source = producer.declaring_source.parent!
    let yielded: SyntaxNode = scope_lookup(global, std.sym("yielded"))!.declaration.first!
    let referenced: SyntaxNode = scope_lookup(global, std.sym("referenced"))!.declaration.first!
    if semantic_generator(source, yielded) {
        println("generator")
    }
    if !semantic_generator(source, referenced) {
        println("reference")
    }
    let baseline = analysis.scopes.get_count()
    let a = semantic_expand_producer(analysis, producer, one)!
    let b = semantic_expand_producer(analysis, producer, two)!
    let clone: SyntaxNode = a.declaration.child!.declaration.first!
    let other: SyntaxNode = b.declaration.child!.declaration.first!
    if clone != other && clone != producer.declaration.first! {
        println("fresh")
    }
    let declaration = a.declaration.child!
    let inputs = declaration.function_scope.child!
    let child = SemanticScope(analysis, inputs, null, null)
    if declaration != b.declaration.child! && declaration != producer {
        println("distinct-declarations")
    }
    if scope_lookup(child, producer.name) == producer {
        println("lexical-producer")
    }
    if inputs.expansion.parent == a && child.expansion.parent == a {
        println("scope-owners")
    }
    if one.expansion.child == a && a.site.parent == one {
        println("site-links")
    }
    let refused = semantic_expand_producer(analysis, producer, one)
    if refused == null && one.expansion.child == a && producer.expansions.get_count() == 2u64 {
        println("atomic")
    }
    if (analysis.scopes.get_count() == baseline + 5u64 &&
        analysis.expansions.get_count() == 2u64 && clone.children.get_count() == other.children.get_count()) {
        println("unchanged")
    }
    if cascade {
        // The baseline includes the original function scope, not just the global names.
        if producer.function_scope.child != null {
            println("producer-scope")
        }
        producer.destroy()
        if (one.expansion.child == null && two.expansion.child == null &&
            clone.declared_symbol.parent == null && other.declared_symbol.parent == null) {
            println("cascade")
        }
        if analysis.scopes.get_count() + 1u64 == baseline && analysis.expansions.get_count() == 0u64 {
            println("empty")
        }
        analysis.destroy()
        return Result<unit>.Ok(())
    }
    a.destroy()
    if clone.declared_symbol.parent == null && one.expansion.child == null && two.expansion.child != null {
        println("rollback")
    }
    let remaining_scope = analysis.packages.get(std.sym("main"))!.declarations.child!
    if (analysis.scopes.get_count() == baseline + 2u64 && analysis.expansions.get_count() == 1u64 &&
        scope_lookup(remaining_scope, std.sym("producer"))!.expansions.first == two.expansion.child) {
        println("sibling")
    }
    analysis.destroy()
    if two.expansion.child == null && other.declared_symbol.parent == null {
        println("retired")
    }
    return Result<unit>.Ok(())
}

func fixture(cascade: bool) {
    let compilation = Compilation(CanonicalTypes(), false, false, ClassLayout.Aos)
    let text = "func producer() -> u32 { return 3u32 }\nfunc first<T>() { for value in producer() { print(\"unused\") } }\nfunc second<T>() { for value in producer() { print(\"unused\") } }\nfunc yielded<T>() -> gen T { yield 0 }\nfunc referenced<T>() -> [T] { return [] }\nfunc main() {}\n"
    if probe_parse(compilation, text) {
        match exercise(compilation, cascade) {
            Ok(_) => {}
            Err(status) => { println(status.message()) }
        }
    }
    compilation.destroy()
}

// Only a draft tree may lose a child. Return the clone, not the site:
// the last reference to the detached site goes away at helper return.
func probe_detach_site(analysis: SemanticAnalysis, producer: SemanticSymbol, body: SyntaxNode) -> SyntaxNode {
    let site: SyntaxNode = body.children.first!
    let expansion = semantic_expand_producer(analysis, producer, site)!
    let clone: SyntaxNode = expansion.declaration.child!.declaration.first!
    body.children.remove(site)
    if site.expansion.child == expansion && body.children.first == null {
        println("held-site")
    }
    return clone
}

func probe_lifetime(compilation: Compilation, draft: bool) -> Result<unit> {
    let analysis = SemanticAnalysis(compilation)
    if draft {
        semantic_declarations(analysis)?
    } else {
        semantic_check(analysis, true)?
    }
    let global = analysis.packages.get(std.sym("main"))!.declarations.child!
    let producer = scope_lookup(global, std.sym("producer"))!
    let body: SyntaxNode = semantic_body(scope_lookup(global, std.sym("first"))!)!
    let baseline = analysis.scopes.get_count()
    if draft {
        let clone = probe_detach_site(analysis, producer, body)
        // Only inspect the damaged draft to verify detach, then discard it.
        let remaining = analysis.expansions.first
        if remaining != null && analysis.expansions.get_count() == 1u64 {
            let expansion: GeneratorExpansion = remaining!
            if (expansion.site.parent == null && expansion.producer.parent == producer &&
                producer.expansions.first == expansion && analysis.scopes.get_count() > baseline &&
                clone.declared_symbol.parent != null &&
                expansion.declaration.child == clone.declared_symbol.parent) {
                println("site-detached")
            }
        }
        analysis.destroy()
        if clone.declared_symbol.parent == null {
            println("draft-retired")
        }
        return Result<unit>.Ok(())
    } else {
        let site: SyntaxNode = body.children.first!
        let program = analysis.ir.child!
        let refused = semantic_expand_producer(analysis, producer, site)
        if (refused == null && site.expansion.child == null && analysis.ir.child == program &&
            analysis.scopes.get_count() == baseline && analysis.expansions.get_count() == 0u64) {
            println("frozen")
        }
    }
    analysis.destroy()
    return Result<unit>.Ok(())
}

func probe_boundary(draft: bool) {
    let compilation = Compilation(CanonicalTypes(), false, false, ClassLayout.Aos)
    let text = "func producer() -> u32 { return 3u32 }\nfunc first<T>() { for value in producer() {} }\nfunc main() {}\n"
    if probe_parse(compilation, text) {
        match probe_lifetime(compilation, draft) {
            Ok(_) => {}
            Err(status) => { println(status.message()) }
        }
        if !draft {
            match probe_lifetime(compilation, false) {
                Ok(_) => { println("rechecked") }
                Err(status) => { println(status.message()) }
            }
        }
    }
    compilation.destroy()
}

func main() {
    fixture(false)
    fixture(true)
    probe_boundary(true)
    probe_boundary(false)
}
