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


func report_use(name: [u8], value: bool) {
    print("{\"name\":\"")
    print(name)
    print("\",\"value\":")
    if value {
        println("true}")
    } else {
        println("false}")
    }
}

ffi func main() {
    let types = CanonicalTypes()
    let first = Compilation(types, false, false, ClassLayout.Aos)
    let second = Compilation(types, false, false, ClassLayout.Aos)
    let analysis = SemanticAnalysis(first)
    let other = SemanticAnalysis(second)
    let scope = SemanticScope(analysis, null, null, null)
    let name = std.sym("formatter")
    let formatter = SemanticSymbol(scope, null, name, SymbolKind.Function, null, false)
    let start = Position { offset: 0u64, line: 1u64, column: 1u64 }
    let span = Span { start: start, byte_length: 0u64 }
    let site = SyntaxNode(SyntaxKind.String, span, 0u64, 0u64, false)
    let foreign_site = SyntaxNode(SyntaxKind.String, span, 0u64, 0u64, false)
    let options = FormattingOptions { width: 0u32, precision: 0u32,
        has_precision: false, left: false, sign: 0u8, zero: false, presentation: 0u8 }
    // Read the maintained links after both calls have cleaned up their inputs.
    FormattingFact(analysis, site, options)
    FormattingFact(other, foreign_site, options)
    let fact = site.formatting.child!
    let foreign_fact = foreign_site.formatting.child!
    let attached = formatter.add_formatter_use(fact)
    let stranded = analysis.remove_formatting_fact(fact)
    report_use("attached", attached && !stranded && fact.analysis.parent == analysis &&
        fact.formatter.parent == formatter && formatter.formatter_uses.get_count() == 1 &&
        formatter.formatter_uses.first == fact)
    let crossed = formatter.add_formatter_use(foreign_fact)
    report_use("cross_analysis_atomic", !crossed && foreign_fact.formatter.parent == null &&
        formatter.formatter_uses.get_count() == 1 && formatter.formatter_uses.first == fact)
    let repeated = formatter.add_formatter_use(fact)
    report_use("duplicate_atomic", !repeated && fact.formatter.parent == formatter &&
        formatter.formatter_uses.get_count() == 1 && formatter.formatter_uses.first == fact)
    let removed = formatter.remove_formatter_use(fact)
    report_use("detached", removed && site.formatting.child == fact &&
        fact.formatter.parent == null && formatter.formatter_uses.get_count() == 0)

    // Only surviving parents can testify after either cascade.
    let restored = formatter.add_formatter_use(fact)
    fact.destroy()
    report_use("fact_destroy_detaches", restored && formatter.formatter_uses.get_count() == 0 &&
        site.formatting.child == null && analysis.formatting_facts.get_count() == 0)
    FormattingFact(analysis, site, options)
    let replacement = site.formatting.child!
    let selected = formatter.add_formatter_use(replacement)
    formatter.destroy()
    // A symbol can own a function scope. Reacquire the sole enclosing scope.
    report_use("formatter_destroy_invalidates", selected && analysis.scopes.get_count() == 1 &&
        analysis.scopes.first!.symbols.get(name) == null &&
        site.formatting.child == null && analysis.formatting_facts.get_count() == 0)
    second.destroy()
    assert(types.compilations.get_count() == 1)
    types.compilations.first!.destroy()
}
