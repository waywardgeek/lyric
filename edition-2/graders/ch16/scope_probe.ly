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
    let source = SourceFile(compilation, "scope.ly")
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

func report(name: [u8], result: Result<unit>) {
    print(name)
    print(":")
    match result {
        Ok(_) => { println("ok") }
        Err(status) => { println((const ref status).message()) }
    }
}

func emit_case(compilation: Compilation, program: IrProgram, name: [u8]) -> Result<unit> {
    ir_check(program)?
    var document: [u8] = []
    emission_checked(compilation, document)?
    print(name)
    println(":ok")
    println("BEGIN C")
    println(document)
    println("END C")
    return Result<unit>.Ok(())
}

// Each original condition is just a constant and its Yield. The function
// owns both, so removing the region alone would leave detached instructions.
func make_scope(body: IrNode) -> Result<unit> {
    var cursor = body.children.get_first()
    while cursor != null && !(cursor!.kind is While) {
        let current: IrNode = cursor!
        cursor = current.parent.get_next()
    }
    let scope = cursor!
    let condition = scope.children.get_first()!
    while condition.children.get_last() != null {
        condition.children.get_last()!.destroy()
    }
    condition.destroy()
    scope.kind = IrKind.Scope
    let leave = IrNode(scope.function.get_parent()!, IrKind.Leave, IrRole.None, IrResult.None, null, scope.origin)
    ir_append(scope.children.get_first()!, leave)?
    return ir_target(leave, scope)
}

func find_instruction(body: IrNode, kind: IrKind) -> IrNode {
    var cursor = body.children.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        if ((kind is Scope && node.kind is Scope) || (kind is Move && node.kind is Move) ||
            (kind is Constant && node.kind is Constant) || (kind is Binary && node.kind is Binary)) {
            return node
        }
        cursor = node.parent.get_next()
    }
    return cursor!
}

func exercise(compilation: Compilation) -> Result<unit> {
    let analysis = SemanticAnalysis(compilation)
    semantic_check(analysis, true)?
    let program = analysis.ir.get_child()!
    let function = program.functions.get_first()!
    let root = function.body.get_child()!
    make_scope(root)?
    let outer = find_instruction(root, IrKind.Scope)
    let middle = outer.children.get_first()!
    make_scope(middle)?
    let inner = find_instruction(middle, IrKind.Scope)
    let body = inner.children.get_first()!
    emit_case(compilation, program, "nested")?
    let leave = inner.transfers.get_first()!
    inner.transfers.remove(leave)
    ir_target(leave, outer)?
    emit_case(compilation, program, "outer-exit")?
    leave.destroy()
    outer.transfers.get_first()!.destroy()
    emit_case(compilation, program, "fallthrough")?

    let invalid = IrNode(function, IrKind.Return, IrRole.None, IrResult.None, null, inner.origin)
    report("refused-return", ir_target(invalid, inner))
    if invalid.target.get_parent() == null && inner.transfers.get_first() == null {
        println("refusal-unchanged:true")
    }
    invalid.destroy()
    let bad = IrNode(function, IrKind.Leave, IrRole.None, IrResult.None, null, outer.origin)
    ir_append(middle, bad)?
    ir_target(bad, inner)?
    report("nonancestor", ir_validate(program))
    bad.destroy()
    report("restored", ir_validate(program))

    // Substitute the private 3u32 for a comparison operand outside the scope.
    let hidden = find_instruction(body, IrKind.Constant)
    let use = find_instruction(root, IrKind.Binary).operands.get_first()!
    let saved = use.definition.get_parent()!
    ir_redirect(use, hidden)?
    report("private-value", ir_validate(program))
    ir_redirect(use, saved)?
    report("restored-again", ir_validate(program))

    // Interrupt the real payload initialization. Retain the unique use edge:
    // the destination store exists but is unreachable after the leave.
    let transfer = find_instruction(root, IrKind.Move)
    let store = transfer.parent.get_next()!
    let previous = transfer.parent.get_previous()!
    let early = IrNode(function, IrKind.Leave, IrRole.None, IrResult.None, null, inner.origin)
    root.children.remove(transfer)
    root.children.remove(store)
    ir_append(body, transfer)?
    ir_append(body, early)?
    ir_append(body, store)?
    ir_target(early, inner)?
    report("pending-structure", ir_validate_structure(function))
    report("pending-operations", ir_validate_operations(function))
    report("pending-transfer", ir_validate_execution(function))
    early.destroy()
    body.children.remove(transfer)
    body.children.remove(store)
    root.children.insert_after(transfer, previous)
    root.children.insert_after(store, transfer)
    report("pending-restored", ir_check(program))

    let doomed = IrNode(function, IrKind.Scope, IrRole.None, IrResult.None, null, outer.origin)
    let incoming = IrNode(function, IrKind.Leave, IrRole.None, IrResult.None, null, outer.origin)
    ir_target(incoming, doomed)?
    doomed.destroy()
    if incoming.target.get_parent() == null {
        println("destroy-detaches:true")
    }
    incoming.destroy()
    return Result<unit>.Ok(())
}

func main() {
    let compilation = Compilation(CanonicalTypes(), false, false, ClassLayout.Aos)
    let text = "    func main() {\n        var payload = \"owned\"\n        var answer = 1u32\n        while false {\n            answer = 2u32\n            while false {\n                answer = 3u32\n            }\n            answer = 4u32\n        }\n        if answer == 4u32 { print(\"4\") } else if answer == 3u32 { print(\"3\") } else { print(\"wrong\") }\n    }\n"
    if probe_parse(compilation, text) {
        match exercise(compilation) {
            Ok(_) => {}
            Err(status) => { println((const ref status).message()) }
        }
    }
    compilation.destroy()
}
