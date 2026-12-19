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

// Names are fixed ASCII labels. Report observations; Python owns the verdicts.
func observe(name: [u8], value: bool) {
    print("{\"name\":\"")
    print(name)
    print("\",\"value\":")
    if value {
        println("true}")
    } else {
        println("false}")
    }
}

func probe_union(table: CanonicalTypes, parts: [SemanticType]) -> SemanticType? {
    var key = semantic_type_key(ScalarKind.Union)
    for part in parts {
        key.parts.push(part)
    }
    return canonical_union(table, key)
}

func probe_tuple(table: CanonicalTypes, first: SemanticType, second: SemanticType) -> SemanticType {
    var key = semantic_type_key(ScalarKind.Tuple)
    key.parts.push(first)
    key.parts.push(second)
    return canonical_tuple(table, key)!
}

func probe_types(table: CanonicalTypes) {
    let integer = canonical_type(table, ScalarKind.I32)
    let boolean = canonical_type(table, ScalarKind.Bool)
    let bytes = canonical_array(canonical_type(table, ScalarKind.U8))
    let domain = probe_union(table, [integer, boolean])!
    observe("union.kind", domain.kind is ScalarKind.Union)
    observe("union.default", semantic_has_default(domain))
    let containing = probe_tuple(table, domain, integer)
    observe("tuple.default", semantic_has_default(containing))
    observe("array.default", semantic_has_default(canonical_array(containing)))
    observe("identity.reorder", probe_union(table, [boolean, integer]) == domain)
    observe("identity.flatten", probe_union(table, [domain, integer, boolean]) == domain)
    observe("identity.singleton", probe_union(table, [integer, integer]) == integer)
    let wider = probe_union(table, [bytes, domain])!
    observe("identity.nested", probe_union(table, [boolean, bytes, integer]) == wider)
    println(f"{{\"name\":\"wider.components\",\"value\":{wider.components.get_length()}}}")
    let pair = probe_tuple(table, integer, boolean)
    observe("identity.tuple-order", pair == probe_tuple(table, boolean, integer))
    let foreign = canonical_type(CanonicalTypes(), ScalarKind.Bool)
    let count = table.entries.get_length()
    let uses = integer.component_uses.get_count()
    let empty: [SemanticType] = []
    observe("Empty union must reject.", probe_union(table, empty) == null)
    observe("Foreign alternative must reject.", probe_union(table, [integer, foreign]) == null)
    observe("refusal.table", table.entries.get_length() == count)
    observe("refusal.local", integer.component_uses.get_count() == uses)
    observe("refusal.foreign", foreign.component_uses.first == null)
    observe("identity.after-refusal", probe_union(table, [integer, boolean]) == domain)
}

func probe_parse(compilation: Compilation, text: [u8]) -> bool {
    let source = SourceFile(compilation, "union-contract.ly")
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

func probe_check(compilation: Compilation) -> bool {
    let analysis = SemanticAnalysis(compilation)
    return semantic_check(analysis, true) is Ok
}

func probe_retirement(table: CanonicalTypes) {
    let text = "enum Color { Red; Blue }\nfunc main() { let item:Color|bool = Color.Red }"
    let first = Compilation(table, false, false, ClassLayout.Aos)
    let parsed = probe_parse(first, text)
    let checked = probe_check(first)
    observe("first.ready", parsed && checked)
    let root: SyntaxNode = first.source_files.first!.syntax_root.child!
    let syntax: SyntaxNode = root.children.first!
    let color = syntax.nominal_type!
    let boolean = canonical_type(table, ScalarKind.Bool)
    let domain = probe_union(table, [color, boolean])!
    let unrelated = probe_union(table, [boolean, canonical_type(table, ScalarKind.I32)])!
    let index = semantic_union_index(domain, color)
    let link = domain.components.get_at(index)
    observe("first.live", color.class_symbol.child != null)
    first.analysis.child!.destroy()
    // Only inspect surviving endpoints. Never read a saved symbol after teardown.
    observe("retire.detached", color.class_symbol.child == null)
    observe("retire.occurrence", domain.components.get_at(index) == link)
    observe("retire.container", link.container.parent == domain)
    observe("retire.target", link.target.parent == color)
    observe("retire.reverse", color.component_uses.first == link)
    observe("retire.unrelated", probe_union(table, [canonical_type(table, ScalarKind.I32), boolean]) == unrelated)
    let again = probe_check(first)
    observe("recheck.ready", again)
    observe("recheck.identity", syntax.nominal_type == color)
    observe("recheck.live", color.class_symbol.child != null)
    observe("recheck.union", probe_union(table, [boolean, syntax.nominal_type!]) == domain)
    first.destroy()
    let second = Compilation(table, false, false, ClassLayout.Aos)
    let fresh = probe_parse(second, text)
    let valid = probe_check(second)
    observe("fresh.ready", fresh && valid)
    let new_root: SyntaxNode = second.source_files.first!.syntax_root.child!
    let replacement = new_root.children.first!.nominal_type!
    observe("fresh.identity", replacement == color)
    observe("fresh.union", probe_union(table, [replacement, boolean]) == domain)
    observe("fresh.live", replacement.class_symbol.child != null)
    observe("fresh.old-link", color.class_symbol.child != null)
    second.destroy()
}

// Only the operation validator's own refusal counts. Never emit damaged IR.
func observe_operation(name: [u8], program: IrProgram) {
    match ir_validate(program) {
        Ok(_) => { observe(name, false) }
        Err(status) => {
            let internal = status.code() is Internal
            observe(name, internal)
            print("{\"name\":\"")
            print(name)
            print(" message\",\"value\":\"")
            print(status.message())
            println("\"}")
        }
    }
}

func probe_invalid(program: IrProgram, function: IrFunction, name: [u8], kind: IrKind,
        negative: bool, index: u64, output: SemanticType?) -> Result<unit> {
    // Each trial destroys an instruction. Find the fixture's sole construction
    // afresh before inserting another, without using the simplifier's worklist.
    var construction: IrNode? = null
    for node in function.nodes() {
        if node.kind is UnionValue {
            assert(construction == null)
            construction = node
        }
    }
    let value = construction!
    let input = if kind is UnionValue {
        value.operands.first!.definition.parent!
    } else {
        value
    }
    let result = if kind is DropUnion { IrResult.None } else { IrResult.Value }
    let invalid = IrNode(function, kind, IrRole.None, result, output, value.origin)
    if !(kind is DropUnion) {
        invalid.literal = IrLiteral.Integer(negative, index)
    }
    value.parent.parent!.children.insert_after(invalid, value)
    IrOperand(invalid, input)
    observe_operation(name, program)
    invalid.destroy()
    return ir_validate(program)
}

func probe_scalar(table: CanonicalTypes, program: IrProgram, value: IrNode) -> Result<unit> {
    let function = value.function.parent!
    let domain = value.semantic_type.parent!
    let integer = canonical_type(table, ScalarKind.I32)
    let boolean = canonical_type(table, ScalarKind.Bool)
    let index = semantic_union_index(domain, integer)
    let other = semantic_union_index(domain, boolean)
    probe_invalid(program, function, "Negative union index must reject.",
        IrKind.UnionPayload, true, 1u64, integer)?
    probe_invalid(program, function, "Past-end union index must reject.",
        IrKind.UnionPayload, false, domain.components.get_length(), integer)?
    probe_invalid(program, function, "Extraction type must match alternative.",
        IrKind.UnionPayload, false, index, boolean)?
    probe_invalid(program, function, "Tag test must return bool.",
        IrKind.UnionIs, false, index, integer)?
    probe_invalid(program, function, "Construction payload must match alternative.",
        IrKind.UnionValue, false, other, domain)?
    return probe_invalid(program, function, "Scalar union drop must reject.",
        IrKind.DropUnion, false, 0u64, null)
}

func probe_owned(program: IrProgram, value: IrNode) -> Result<unit> {
    let operand = value.operands.first!
    let transfer = operand.definition.parent!
    observe("owned.input-kind", transfer.kind is Move)
    let original = transfer.operands.first!.definition.parent!
    ir_redirect(operand, original)?
    observe_operation("Owned union construction without transfer must reject.", program)
    ir_redirect(operand, transfer)?
    return ir_validate(program)
}

func probe_program(table: CanonicalTypes, text: [u8], owned: bool) {
    let compilation = Compilation(table, false, false, ClassLayout.Aos)
    let parsed = probe_parse(compilation, text)
    let checked = probe_check(compilation)
    let program = compilation.analysis.child!.ir.child!
    let lowered = ir_validate(program) is Ok
    var construction: IrNode? = null
    var cleanup = false
    var function = program.functions.first
    while function != null {
        var node = function!.nodes.first
        while node != null {
            if node!.kind is UnionValue {
                construction = node
            }
            if node!.kind is DropUnion {
                cleanup = true
            }
            node = node!.function.next
        }
        function = function!.program.next
    }
    if owned {
        observe("owned.parse", parsed)
        observe("owned.check", checked)
        observe("owned.lower", lowered)
        observe("owned.construction-kind", construction != null)
        observe("owned.cleanup-present", cleanup)
        observe("owned.repaired", probe_owned(program, construction!) is Ok)
    } else {
        observe("ir.parse", parsed)
        observe("ir.check", checked)
        observe("ir.lower", lowered)
        observe("ir.construction-kind", construction != null)
        observe("ir.repaired", probe_scalar(table, program, construction!) is Ok)
    }
    compilation.destroy()
}

ffi func main() {
    let table = CanonicalTypes()
    probe_types(table)
    probe_retirement(table)
    probe_program(table, "func main() { let item:i32|bool = 42; match item { number:i32 => { assert(number==42) }; flag:bool => { assert(flag) } } }", false)
    probe_program(table, "func main() { let item:[u8]|bool = \"abc\"; match item { bytes:[u8] => { print(bytes) }; flag:bool => {} } }", true)
}
