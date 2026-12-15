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

func report_scan(result: Diagnostic) {
    println(result.path)
    println(f"{result.code} {result.offset} {result.line} {result.column}")
}

func main() {
    let types = CanonicalTypes()
    let program = Compilation(types, false, false, ClassLayout.Aos)
    let good = SourceFile(program, "common/good.ly")
    let bad = SourceFile(program, "parser/first.ly")
    let later = SourceFile(program, "checker/second.ly")
    bad.bytes = [255u8]
    later.bytes = [10u8, 255u8]
    let valid = good.scan(false)
    let first = bad.scan(false)
    let second = later.scan(false)
    program.destroy()
    // Only the three independent results survive the source graph.
    println(f"{valid.code}")
    report_scan(first)
    report_scan(second)
}
