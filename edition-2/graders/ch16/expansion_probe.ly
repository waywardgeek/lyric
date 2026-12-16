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
    let global = analysis.packages.get(std.sym("main"))!.declarations.get_child()!
    let producer = scope_lookup(global, std.sym("producer"))!
    let one: SyntaxNode = semantic_body(scope_lookup(global, std.sym("first"))!)!.children.get_first()!
    let two: SyntaxNode = semantic_body(scope_lookup(global, std.sym("second"))!)!.children.get_first()!
    let source = producer.declaring_source.get_parent()!
    let yielded: SyntaxNode = scope_lookup(global, std.sym("yielded"))!.declaration.get_first()!
    let referenced: SyntaxNode = scope_lookup(global, std.sym("referenced"))!.declaration.get_first()!
    if semantic_generator(source, yielded) {
        println("generator")
    }
    if !semantic_generator(source, referenced) {
        println("reference")
    }
    let baseline = analysis.scopes.get_count()
    let a = semantic_expand_producer(analysis, producer, one)!
    let b = semantic_expand_producer(analysis, producer, two)!
    let clone: SyntaxNode = a.declaration.get_child()!.declaration.get_first()!
    let other: SyntaxNode = b.declaration.get_child()!.declaration.get_first()!
    if clone != other && clone != producer.declaration.get_first()! {
        println("fresh")
    }
    let declaration = a.declaration.get_child()!
    let inputs = declaration.function_scope.get_child()!
    let child = SemanticScope(analysis, inputs, null, null)
    if declaration != b.declaration.get_child()! && declaration != producer {
        println("distinct-declarations")
    }
    if scope_lookup(child, producer.name) == producer {
        println("lexical-producer")
    }
    if inputs.expansion.get_parent() == a && child.expansion.get_parent() == a {
        println("scope-owners")
    }
    if one.expansion.get_child() == a && a.site.get_parent() == one {
        println("site-links")
    }
    let refused = semantic_expand_producer(analysis, producer, one)
    if refused == null && one.expansion.get_child() == a && producer.expansions.get_count() == 2u64 {
        println("atomic")
    }
    if (analysis.scopes.get_count() == baseline + 5u64 &&
        analysis.expansions.get_count() == 2u64 && clone.children.get_count() == other.children.get_count()) {
        println("unchanged")
    }
    if cascade {
        // The baseline includes the original function scope, not just the global names.
        if producer.function_scope.get_child() != null {
            println("producer-scope")
        }
        producer.destroy()
        if (one.expansion.get_child() == null && two.expansion.get_child() == null &&
            clone.declared_symbol.get_parent() == null && other.declared_symbol.get_parent() == null) {
            println("cascade")
        }
        if analysis.scopes.get_count() + 1u64 == baseline && analysis.expansions.get_count() == 0u64 {
            println("empty")
        }
        analysis.destroy()
        return Result<unit>.Ok(())
    }
    a.destroy()
    if clone.declared_symbol.get_parent() == null && one.expansion.get_child() == null && two.expansion.get_child() != null {
        println("rollback")
    }
    if (analysis.scopes.get_count() == baseline + 2u64 && analysis.expansions.get_count() == 1u64 &&
        scope_lookup(global, std.sym("producer"))!.expansions.get_first() == two.expansion.get_child()) {
        println("sibling")
    }
    analysis.destroy()
    if two.expansion.get_child() == null && other.declared_symbol.get_parent() == null {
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
            Err(status) => { println((const ref status).message()) }
        }
    }
    compilation.destroy()
}

// Only a draft tree may lose a child. Return the clone, not the site:
// the last reference to the detached site goes away at helper return.
func probe_detach_site(analysis: SemanticAnalysis, producer: SemanticSymbol, body: SyntaxNode) -> SyntaxNode {
    let site: SyntaxNode = body.children.get_first()!
    let expansion = semantic_expand_producer(analysis, producer, site)!
    let clone: SyntaxNode = expansion.declaration.get_child()!.declaration.get_first()!
    body.children.remove(site)
    if site.expansion.get_child() == expansion && body.children.get_first() == null {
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
    let global = analysis.packages.get(std.sym("main"))!.declarations.get_child()!
    let producer = scope_lookup(global, std.sym("producer"))!
    let body: SyntaxNode = semantic_body(scope_lookup(global, std.sym("first"))!)!
    let baseline = analysis.scopes.get_count()
    if draft {
        let clone = probe_detach_site(analysis, producer, body)
        if (clone.declared_symbol.get_parent() == null && analysis.expansions.get_count() == 0u64 &&
            analysis.scopes.get_count() == baseline && scope_lookup(global, std.sym("producer"))!.expansions.get_first() == null) {
            println("site-retired")
        }
    } else {
        let site: SyntaxNode = body.children.get_first()!
        let program = analysis.ir.get_child()!
        let refused = semantic_expand_producer(analysis, producer, site)
        if (refused == null && site.expansion.get_child() == null && analysis.ir.get_child() == program &&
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
            Err(status) => { println((const ref status).message()) }
        }
        if !draft {
            match probe_lifetime(compilation, false) {
                Ok(_) => { println("rechecked") }
                Err(status) => { println((const ref status).message()) }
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
