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
        Err(status) => { println(status.message()) }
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
    var cursor = body.children.first
    while cursor != null && !(cursor!.kind is While) {
        let current: IrNode = cursor!
        cursor = current.parent.next
    }
    let scope = cursor!
    let function = scope.function.parent!
    assert(function.in_flight.first == null)
    let condition = scope.children.first!
    // Queue users before definitions. Finish the rewrite before deleting
    // any instruction so no saved region crosses a destruction boundary.
    while condition.children.last != null {
        let instruction = condition.children.last!
        condition.children.remove(instruction)
        function.in_flight.append(instruction)
    }
    scope.children.remove(condition)
    function.in_flight.append(condition)
    scope.kind = IrKind.Scope
    let leave = IrNode(function, IrKind.Leave, IrRole.None, IrResult.None, null, scope.origin)
    var result = ir_append(scope.children.first!, leave)
    if result is Ok {
        result = ir_target(leave, scope)
    }
    while function.in_flight.first != null {
        let pending = function.in_flight.first!
        function.in_flight.remove(pending)
        pending.destroy()
    }
    return result
}

func find_instruction(body: IrNode, kind: IrKind) -> IrNode {
    var cursor = body.children.first
    while cursor != null {
        let node: IrNode = cursor!
        if ((kind is Scope && node.kind is Scope) || (kind is Move && node.kind is Move) ||
            (kind is Constant && node.kind is Constant) || (kind is Binary && node.kind is Binary)) {
            return node
        }
        cursor = node.parent.next
    }
    return cursor!
}

func exercise(compilation: Compilation) -> Result<unit> {
    let analysis = SemanticAnalysis(compilation)
    semantic_check(analysis, true)?
    let program = analysis.ir.child!
    let function = program.functions.first!
    // Each rewrite destroys the old condition. Start again at the function.
    make_scope(function.body.child!)?
    make_scope(find_instruction(function.body.child!, IrKind.Scope).children.first!)?
    let outer = find_instruction(function.body.child!, IrKind.Scope)
    let inner = find_instruction(outer.children.first!, IrKind.Scope)
    emit_case(compilation, program, "nested")?
    let leave = inner.transfers.first!
    inner.transfers.remove(leave)
    ir_target(leave, outer)?
    emit_case(compilation, program, "outer-exit")?
    leave.destroy()
    find_instruction(function.body.child!, IrKind.Scope).transfers.first!.destroy()
    emit_case(compilation, program, "fallthrough")?

    let enclosing = find_instruction(function.body.child!, IrKind.Scope)
    let target = find_instruction(enclosing.children.first!, IrKind.Scope)
    let invalid = IrNode(function, IrKind.Return, IrRole.None, IrResult.None, null, target.origin)
    report("refused-return", ir_target(invalid, target))
    if invalid.target.parent == null && target.transfers.first == null {
        println("refusal-unchanged:true")
    }
    invalid.destroy()
    let parent = find_instruction(function.body.child!, IrKind.Scope)
    let middle = parent.children.first!
    let bad = IrNode(function, IrKind.Leave, IrRole.None, IrResult.None, null, parent.origin)
    ir_append(middle, bad)?
    ir_target(bad, find_instruction(middle, IrKind.Scope))?
    report("nonancestor", ir_validate(program))
    bad.destroy()
    report("restored", ir_validate(program))

    // Substitute the private 3u32 for a comparison operand outside the scope.
    let root = function.body.child!
    let outside = find_instruction(root, IrKind.Scope)
    let inside = find_instruction(outside.children.first!, IrKind.Scope)
    let body = inside.children.first!
    let hidden = find_instruction(body, IrKind.Constant)
    let use = find_instruction(root, IrKind.Binary).operands.first!
    let saved = use.definition.parent!
    ir_redirect(use, hidden)?
    report("private-value", ir_validate(program))
    ir_redirect(use, saved)?
    report("restored-again", ir_validate(program))

    // Interrupt the real payload initialization. Retain the unique use edge:
    // the destination store exists but is unreachable after the leave.
    let transfer = find_instruction(root, IrKind.Move)
    let store = transfer.parent.next!
    let previous = transfer.parent.previous!
    let early = IrNode(function, IrKind.Leave, IrRole.None, IrResult.None, null, inside.origin)
    root.children.remove(transfer)
    root.children.remove(store)
    ir_append(body, transfer)?
    ir_append(body, early)?
    ir_append(body, store)?
    ir_target(early, inside)?
    report("pending-structure", ir_validate_structure(function))
    report("pending-operations", ir_validate_operations(function))
    report("pending-transfer", ir_validate_execution(function))
    body.children.remove(transfer)
    body.children.remove(store)
    root.children.insert_after(transfer, previous)
    root.children.insert_after(store, transfer)
    early.destroy()
    report("pending-restored", ir_check(program))

    let origin = find_instruction(function.body.child!, IrKind.Scope).origin
    let doomed = IrNode(function, IrKind.Scope, IrRole.None, IrResult.None, null, origin)
    let incoming = IrNode(function, IrKind.Leave, IrRole.None, IrResult.None, null, origin)
    ir_target(incoming, doomed)?
    // Observe the surviving leave through a link independent of its target.
    assert(function.in_flight.first == null)
    function.in_flight.append(incoming)
    doomed.destroy()
    let survivor = function.in_flight.first!
    function.in_flight.remove(survivor)
    if survivor.target.parent == null {
        println("destroy-detaches:true")
    }
    survivor.destroy()
    return Result<unit>.Ok(())
}

func main() {
    let compilation = Compilation(CanonicalTypes(), false, false, ClassLayout.Aos)
    let text = "    func main() {\n        var payload = \"owned\"\n        var answer = 1u32\n        while false {\n            answer = 2u32\n            while false {\n                answer = 3u32\n            }\n            answer = 4u32\n        }\n        if answer == 4u32 { print(\"4\") } else if answer == 3u32 { print(\"3\") } else { print(\"wrong\") }\n    }\n"
    if probe_parse(compilation, text) {
        match exercise(compilation) {
            Ok(_) => {}
            Err(status) => { println(status.message()) }
        }
    }
    compilation.destroy()
}
