package compiler
import "common"

// Only the defining Local or Borrow selects a local/parameter symbol. Loads
// and stores instead use that definition as an operand. Thus ir_users gives
// lowering the address directly without a second symbol-to-storage index.
func ir_define_storage(region: IrNode, symbol: SemanticSymbol, var owners: [IrNode]) -> Result<unit> {
    if symbol.ir_users.first != null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Duplicate IR storage definition"))
    }
    var kind = IrKind.Local
    if ir_borrowed_storage(symbol) {
        kind = IrKind.Borrow
    }
    let storage = IrNode(region.function.parent!, kind, IrRole.None,
        IrResult.Address, symbol.semantic_type, symbol.declaration.first)
    ir_select(storage, symbol)?
    return ir_complete(region, storage, owners)
}

func ir_declare_body(program: IrProgram, node: SyntaxNode) -> Result<unit> {
    let symbol = node.declared_symbol.parent!
    if (semantic_foreign(symbol) || (symbol.kind is SymbolKind.Function &&
        semantic_generator(symbol.declaring_source.parent!, node))) {
        return Result<unit>.Ok(())
    }
    ir_function(program, symbol)?
    let function: IrFunction = symbol.ir_body.child!
    let body = IrNode(function, IrKind.Region, IrRole.Body, IrResult.None, null, node)
    return ir_body(function, body)
}

func ir_declare_members(program: IrProgram, node: SyntaxNode) -> Result<unit> {
    // One destructor per symbol, but methods from every header.
    if (node.kind is SyntaxKind.Class &&
        node.declared_symbol.parent!.declaration.first == node &&
        !node.declared_symbol.parent!.permanent_class) {
        ir_declare_body(program, node)?
    }
    for part in node.children() {
        if (part.kind is SyntaxKind.Function || (part.kind is SyntaxKind.Field &&
            part.declared_symbol.parent!.function_scope.child != null)) {
            ir_declare_body(program, part)?
        }
    }
    return Result<unit>.Ok(())
}

// Establish every body before lowering any expression. Source order comes
// from syntax, not the reverse order of the source's body owners.
func ir_declare_bodies(program: IrProgram) -> Result<unit> {
    let compilation = program.analysis.parent!.compilation.parent!
    for source in compilation.source_files() {
        // Body construction keeps syntax linked but may release syntax temporaries.
        let file_root: SyntaxNode = source.syntax_root.child!
        for node in file_root.children() {
            if (node.kind is SyntaxKind.Function && node.declared_symbol.parent != null &&
                node.declared_symbol.parent!.kind is SymbolKind.Function) {
                ir_declare_body(program, node)?
            } else if ((node.kind is SyntaxKind.Class || node.kind is SyntaxKind.Struct) &&
                (node.declared_symbol.parent!.kind is SymbolKind.Class ||
                 node.declared_symbol.parent!.kind is SymbolKind.Struct)) {
                ir_declare_members(program, node)?
            }
        }
    }
    for application in program.analysis.parent!.applications() {
        for method in application.contributions() {
            if method.kind is SymbolKind.Function {
                ir_declare_body(program, method.declaration.first!)?
            }
        }
    }
    for instance in program.analysis.parent!.instances() {
        let concrete = instance.declaration.child!
        if concrete.kind is SymbolKind.Function {
            ir_declare_body(program, concrete.declaration.first!)?
        } else if concrete.kind is SymbolKind.Class || concrete.kind is SymbolKind.Struct {
            var contribution: SyntaxNode? = concrete.declaration.first
            while contribution != null {
                let root: SyntaxNode = contribution!
                ir_declare_members(program, root)?
                contribution = root.declared_symbol.next
            }
        }
    }
    return Result<unit>.Ok(())
}

// One iterative traversal for statements and expressions. A child completes
// before the next task consumes its value. Earlier inputs already belong to
// their consumer. The function arena outlives this non-destructive walk.
enum LowerStep {
    Block, InlineBlock, LeaveRestricted, ArrayLoop, AdvanceArray, Generation, InitializeParameter, FinishParameter, Statement, Expression, Capture, Assemble, Address, Input, BeginDefaults, DefaultInput, FinishDefaults, Choice, MatchStart, MatchArm, MatchBranch, ResultValue, FinishResult, FinishBinding,
    Source, Membership, Preserve, BeginStore, Receiver, FieldReceiver, SelectField, SelectInline, FieldAddress, LoadSelection, FinishStore, FinishStatement, Propagate, ReturnValue, YieldValue, Fallthrough, FinishLoop, Condition, Restore
}
class IrNode {
    // Attach a fresh If while it is still a leaf. Only the accepted arm
    // can have a different origin, as it does for a match body.
    func attach_branch(self, region: IrNode, condition: IrNode, then_site: SyntaxNode) -> Result<unit> {
        ir_operand(self, condition)?
        ir_append(region, self)?
        let function = self.function.parent!
        let yes = IrNode(function, IrKind.Region, IrRole.Then, IrResult.None, null, then_site)
        let no = IrNode(function, IrKind.Region, IrRole.Else, IrResult.None, null, self.origin)
        ir_append(self, yes)?
        return ir_append(self, no)
    }
}

struct LowerTask {
    step: LowerStep,
    region: IrNode,
    syntax: SyntaxNode,
    consumer: IrNode?,
    parameter: SemanticSymbol?,
    // Input uses this slot for position, never for cleanup depth.
    depth: u64,

    // Keep a statement match's subject in the enclosing block. Rotate rather
    // than swap so its evaluation temporaries still unwind in reverse order.
    func keep_match_subject(self, node: SyntaxNode, subject: IrNode, var owners: [IrNode]) {
        if !(self.step is LowerStep.FinishStatement) || !(self.syntax.kind is SyntaxKind.ExpressionStatement) {
            return
        }
        if self.syntax.children.first != node || len(owners) <= self.depth {
            return
        }
        var position = len(owners) - 1u64
        assert(owners[position] == subject)
        while position > self.depth {
            owners[position] = owners[position - 1u64]
            position -= 1
        }
        owners[position] = subject
        self.depth = self.depth + 1u64
    }
}

func schedule(var work: [LowerTask], step: LowerStep, region: IrNode, syntax: SyntaxNode) {
    work.push(LowerTask { step: step, region: region, syntax: syntax,
        consumer: null, parameter: null, depth: 0u64 })
}

// Push in reverse execution order. Preparation shares the block's owners:
// routing Prepare through Statement would clean them up before the link writes.
func schedule_block_work(var work: [LowerTask], region: IrNode, last: SyntaxNode?,
    tail: bool, membership: RelationshipOperation) {
    var statement = last
    if tail {
        // Capture the result before cleaning up its own temporaries.
        let item: SyntaxNode = last!
        var expression = item
        if item.kind is SyntaxKind.ExpressionStatement {
            expression = item.children.first!
        }
        schedule(work, LowerStep.Expression, region, expression)
        statement = item.parent.previous
    }
    while statement != null {
        let item: SyntaxNode = statement!
        if item.kind is SyntaxKind.Prepare {
            if membership is Add {
                schedule(work, LowerStep.Membership, region, item)
            }
            schedule_statements(work, region, item.children.first!)
        } else {
            schedule(work, LowerStep.Statement, region, item)
        }
        statement = item.parent.previous
    }
}

// Schedule in reverse for the work stack. The enclosing operation, not
// this brace, determines when preparation or iteration locals are released.
func schedule_statements(var work: [LowerTask], region: IrNode, block: SyntaxNode) {
    var next = block.children.last
    while next != null {
        let statement: SyntaxNode = next!
        schedule(work, LowerStep.Statement, region, statement)
        next = statement.parent.previous
    }
}

// A consumer can itself be producer code. Its yield and return refer to
// the lexical declaration, not necessarily the innermost open generation.
func ir_generation_site(statement: SyntaxNode) -> SyntaxNode? {
    let caller = semantic_statement_function(statement)
    if caller != null {
        let expansion = caller!.expansion.parent
        if expansion != null {
            return expansion!.site.parent
        }
    }
    return null
}

// An inner producer can still be open when its consumer returns from an
// outer producer. Match the lexical site before using either depth or scope.
func ir_leave_generation(const work: [LowerTask], const owners: [IrNode],
        region: IrNode, node: SyntaxNode, site: SyntaxNode) -> Result<unit> {
    var index = len(work)
    while index > 0u64 {
        index -= 1u64
        let task = work[index]
        if task.step is Generation && task.syntax == site {
            ir_cleanup(region, owners, task.depth, node)?
            let leave = IrNode(region.function.parent!, IrKind.Leave, IrRole.None, IrResult.None, null, node)
            ir_target(leave, task.region.parent.parent!)?
            return ir_append(region, leave)
        }
    }
    return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing generation boundary"))
}

func schedule_initialization(var work: [LowerTask], region: IrNode, symbol: SemanticSymbol,
    expression: SyntaxNode, var owners: [IrNode]) -> Result<unit> {
    ir_define_storage(region, symbol, owners)?
    let store = IrNode(region.function.parent!, IrKind.Store, IrRole.None,
        IrResult.None, null, expression)
    ir_operand(store, symbol.ir_users.first!)?
    work.push(LowerTask { step: LowerStep.FinishStore, region: region,
        syntax: expression, consumer: store, parameter: null, depth: 0u64 })
    schedule(work, LowerStep.Expression, region, expression)
    return Result<unit>.Ok(())
}

// The consumer decides whether to snapshot or forward an address. Keep the
// original argument for sibling navigation even when acquisition is grouped.
func schedule_input(var work: [LowerTask], region: IrNode, argument: SyntaxNode,
    consumer: IrNode, formal: SemanticSymbol?, position: u64) {
    var actual: SyntaxNode = argument
    var destination = formal
    if (consumer.kind is Call || consumer.kind is Spawn) && argument.kind is NamedArgument {
        actual = argument.children.first!
        destination = argument.binding.child!.symbol.parent!
    }
    work.push(LowerTask { step: LowerStep.Input, region: region,
        syntax: argument, consumer: consumer, parameter: destination, depth: position })
    if consumer.kind is NewStruct {
        if argument.kind is FieldValue || argument.kind is NamedArgument {
            actual = argument.children.first!
        }
        schedule(work, LowerStep.Expression, region, actual)
        return
    }
    if (destination != null && !(destination!.acquisition is Value) && consumer.kind is Call &&
        semantic_foreign(consumer.symbol.parent!)) {
        var storage: SyntaxNode = actual
        // Acquisition markers have no value fact; stop at the checked place.
        while storage.fact == null {
            storage = storage.children.first!
        }
        schedule_actual(work, region, storage, destination)
    } else {
        schedule_actual(work, region, actual, destination)
    }
}

func schedule_actual(var work: [LowerTask], region: IrNode, argument: SyntaxNode,
    formal: SemanticSymbol?) {
    let address = formal != null && !formal!.channel_input && (!(formal!.acquisition is Value) ||
        (formal!.semantic_type != null && (formal!.semantic_type!.kind is Tuple || formal!.semantic_type!.kind is Struct) && argument.fact!.category is Place))
    let step = if address { LowerStep.Address } else { LowerStep.Expression }
    schedule(work, step, region, argument)
}

// Forward selected storage. A computed argument already has a caller-owned
// temporary; borrow that holder rather than making another copy.
func ir_argument_address(region: IrNode, node: SyntaxNode, var value: IrNode?) -> Result<unit> {
    let argument = value!
    if !(argument.result is Address) {
        let address = IrNode(region.function.parent!, IrKind.AddressOf, IrRole.None,
            IrResult.Address, argument.semantic_type.parent, node)
        ir_operand(address, argument)?
        ir_append(region, address)?
        value = address
    }
    return Result<unit>.Ok(())
}

// Attach one evaluated argument before scheduling the next. The caller
// keeps its temporary owners through the call.
func ir_call_input(region: IrNode, consumer: IrNode, node: SyntaxNode,
    parameter: SemanticSymbol, var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    if parameter.channel_input {
        // The channel may take this delivery, never the caller's original slot.
        let delivery = parameter.semantic_type!
        let payload = delivery.class_symbol.child!.specialization.parent!.arguments[0]
        ir_wrap(region, payload, value, owners)?
        let variant = semantic_injection_variant(payload, delivery)
        if variant == null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing channel message variant"))
        }
        ir_inject_variant(region, delivery, variant!, node, value, owners)?
        ir_argument_address(region, node, value)?
        ir_operand(consumer, value!)?
    } else if (parameter.semantic_type != null && parameter.semantic_type!.kind is ScalarKind.Array &&
        semantic_foreign(consumer.symbol.parent!)) {
        // Capture backing before the next argument. Keep one operand
        // per formal; the caller still owns any computed temporary.
        ir_argument_address(region, node, value)?
        let lease = IrNode(region.function.parent!, IrKind.Borrow, IrRole.None,
            IrResult.Address, parameter.semantic_type, node)
        ir_operand(lease, value!)?
        ir_append(region, lease)?
        ir_operand(consumer, lease)?
    } else if ir_native_record_input(parameter) {
        // The next argument can mutate this record before C runs.
        if !(value!.result is Value) {
            ir_load(region, node, value!)?
            value = region.children.last!
        }
        ir_operand(consumer, value!)?
    } else if !(parameter.acquisition is Value) {
        ir_operand(consumer, value!)?
    } else if (!(consumer.kind is Spawn) && parameter.semantic_type != null &&
        semantic_aggregate(parameter.semantic_type!.kind)) {
        // Only synchronous calls may borrow the caller's aggregate holder.
        ir_argument_address(region, node, value)?
        ir_operand(consumer, value!)?
    } else if parameter.semantic_type != null {
        ir_wrap(region, parameter.semantic_type!, value, owners)?
        ir_protect(region, value, owners)?
        ir_value_input(region, consumer, value!, parameter.semantic_type!)?
    } else {
        return Result<unit>.Err(Status.error(StatusCode.Unimplemented, "Expected scalar argument"))
    }
    let input: IrOperand = consumer.operands.last!
    if input.definition.parent!.result is Address {
        input.origin = node
    }
    return Result<unit>.Ok(())
}

// Save the receiver once. Direct assignment keeps the logical Place across
// the RHS; a borrow resolves it immediately, before later effects can move it.
func schedule_field(var work: [LowerTask], region: IrNode, member: SyntaxNode) {
    schedule(work, LowerStep.SelectField, region, member)
    // A label must not turn a borrowed field receiver into a counted copy.
    let receiver = semantic_receiver(member.children.first!)
    let step = if receiver.kind is SyntaxKind.Name { LowerStep.FieldReceiver } else { LowerStep.Expression }
    schedule(work, step, region, receiver)
}

func schedule_exit(var work: [LowerTask], step: LowerStep, region: IrNode, syntax: SyntaxNode, depth: u64) {
    work.push(LowerTask { step: step, region: region, syntax: syntax,
        consumer: null, parameter: null, depth: depth })
}

func ir_lower(program: IrProgram) -> Result<unit> {
    var owners: [IrNode] = []
    ir_declare_bodies(program)?
    for function in program.functions() {
        let lowered = ir_lower_function(function, owners)
        owners.truncate(0u64)
        lowered?
    }
    return Result<unit>.Ok(())
}

// Publish a completed expression and register its cleanup together. A draft
// awaiting inputs has not executed and must not be cleaned on an earlier exit.
func ir_complete(region: IrNode, node: IrNode, var owners: [IrNode]) -> Result<unit> {
    ir_append(region, node)?
    if node.is_owner() {
        owners.push(node)
    }
    return Result<unit>.Ok(())
}

// Snapshot a borrowed descriptor at evaluation time. Fresh owners are already
// independent. A later input can mutate the source or leave the region early.
func ir_stage_copy(region: IrNode, input: IrNode, origin: SyntaxNode, var owners: [IrNode]) -> Result<unit> {
    let snapshot = IrNode(region.function.parent!, IrKind.Copy, IrRole.None,
        IrResult.Value, input.semantic_type.parent, origin)
    ir_operand(snapshot, input)?
    return ir_complete(region, snapshot, owners)
}

// Retain a counted element before its temporary container can be cleaned.
func ir_read(region: IrNode, origin: SyntaxNode, address: IrNode, var owners: [IrNode]) -> Result<unit> {
    let selected = address.semantic_type.parent!
    // Tagged values save independent active payloads, unlike borrowed records.
    if (selected.kind is Enum || selected.kind is Union) && semantic_owned_contents(selected) {
        return ir_stage_copy(region, address, origin, owners)
    }
    if !ir_counted(selected) {
        return ir_load(region, origin, address)
    }
    // A literal opposite a checked handle can only be null. No intervening
    // operation can release the selected object before the comparison.
    let parent = origin.parent.parent
    if parent != null && parent!.kind is SyntaxKind.Binary {
        let first: SyntaxNode = parent!.children.first!
        let last: SyntaxNode = parent!.children.last!
        if first.kind is SyntaxKind.Literal || last.kind is SyntaxKind.Literal {
            return ir_load(region, origin, address)
        }
    }
    let retained = IrNode(region.function.parent!, IrKind.Ref, IrRole.None, IrResult.Value, selected, origin)
    ir_operand(retained, address)?
    return ir_complete(region, retained, owners)
}

func ir_select_struct(region: IrNode, origin: SyntaxNode, receiver: IrNode,
    field: SemanticSymbol) -> Result<unit> {
    let selection = IrNode(region.function.parent!, IrKind.SelectStruct, IrRole.None,
        IrResult.Address, field.semantic_type, origin)
    ir_select(selection, field)?
    ir_operand(selection, receiver)?
    ir_append(region, selection)?
}

// Written selectors and pattern positions use the same logical ordinal.
// Selection fixes storage; the consumer decides whether to borrow or read.
func ir_select_tuple(region: IrNode, origin: SyntaxNode, receiver: IrNode, index: u64) -> Result<unit> {
    let tuple = receiver.semantic_type.parent!
    let position = tuple.components.get_at(index)
    let selection = IrNode(region.function.parent!, IrKind.SelectTuple, IrRole.None,
        IrResult.Address, position.target.parent, origin)
    selection.literal = IrLiteral.Integer(false, index)
    ir_operand(selection, receiver)?
    return ir_append(region, selection)
}

// Named slots live in the enclosing block. Reserve them before recording
// the temporary cleanup depth, even if evaluation can exit the block early.
func ir_pattern_storage(region: IrNode, pattern: SyntaxNode, var owners: [IrNode]) -> Result<unit> {
    for part in pattern.children() {
        if part.kind is SyntaxKind.PatternTuple {
            ir_pattern_storage(region, part, owners)?
        } else if part.kind is SyntaxKind.PatternName {
            ir_define_storage(region, part.declared_symbol.parent!, owners)?
        }
    }
    return Result<unit>.Ok(())
}

// A projection identifies storage. Save its independent value before
// transferring a binding or evaluating a guard that might change the source.
func ir_pattern_value(region: IrNode, part: SyntaxNode, selection: IrNode, var owners: [IrNode]) -> Result<unit> {
    let selected = selection.semantic_type.parent!
    if semantic_aggregate(selected.kind) && semantic_owned_contents(selected) {
        return ir_stage_copy(region, selection, part, owners)
    }
    return ir_read(region, part, selection, owners)
}

// A wildcard skips its destination, never the evaluation of the snapshot.
func ir_pattern(region: IrNode, pattern: SyntaxNode, snapshot: IrNode, var owners: [IrNode]) -> Result<unit> {
    let function = region.function.parent!
    var index = 0u64
    for part in pattern.children() {
        if !(part.kind is SyntaxKind.Wildcard) {
            ir_select_tuple(region, part, snapshot, index)?
            let selection: IrNode = region.children.last!
            if part.kind is SyntaxKind.PatternTuple {
                ir_pattern(region, part, selection, owners)?
            } else {
                let symbol = part.declared_symbol.parent!
                let selected = symbol.semantic_type!
                ir_pattern_value(region, part, selection, owners)?
                if semantic_owned_contents(selected) {
                    ir_move(region, region.children.last!, part)?
                }
                let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, part)
                ir_operand(store, symbol.ir_users.first!)?
                ir_operand(store, region.children.last!)?
                ir_append(region, store)?
            }
        }
        index += 1
    }
    return Result<unit>.Ok(())
}

// Retain the already evaluated handle, not a second read of its old slot.
// For aggregate inputs this must precede evaluation of the next sibling.
func ir_retain_value(region: IrNode, input: IrNode, var owners: [IrNode]) -> Result<unit> {
    let retained = IrNode(region.function.parent!, IrKind.Ref, IrRole.None,
        IrResult.Value, input.semantic_type.parent, input.origin)
    ir_operand(retained, input)?
    return ir_complete(region, retained, owners)
}

func ir_protect(region: IrNode, var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    let input: IrNode = value!
    if input.is_observation() && ir_counted(input.semantic_type.parent!) {
        ir_retain_value(region, input, owners)?
        value = region.children.last!
    }
    return Result<unit>.Ok(())
}

// Convert the protected snapshot before any consuming move or scope cleanup.
// The subject was evaluated before this conversion. Walk down the failed
// tests, then follow region parents back up to yield the nested results.
func ir_union_widen(region: IrNode, expected: SemanticType, subject: IrNode,
    var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    let depth = len(owners)
    let actual = subject.semantic_type.parent!
    let boolean = canonical_type(actual.table.parent!, ScalarKind.Bool)
    let function = region.function.parent!
    let origin: SyntaxNode = subject.origin!
    var remaining: IrNode = region
    var index = 0u64
    while index < actual.components.get_length() {
        let part = semantic_part(actual, index)
        let destination = semantic_union_index(expected, part)
        if destination == expected.components.get_length() {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing union destination"))
        }
        var selected: IrNode = remaining
        if index + 1u64 < actual.components.get_length() {
            let test = IrNode(function, IrKind.UnionIs, IrRole.None, IrResult.Value, boolean, origin)
            test.literal = IrLiteral.Integer(false, index)
            ir_operand(test, subject)?
            ir_append(remaining, test)?
            let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, expected, origin)
            choice.attach_branch(remaining, test, origin)?
            selected = choice.children.first!
            remaining = choice.children.last!
        }
        // Only the last remaining component can reach the final Else.
        let payload = IrNode(function, IrKind.UnionPayload, IrRole.None, IrResult.Value, part, origin)
        payload.literal = IrLiteral.Integer(false, index)
        ir_operand(payload, subject)?
        ir_complete(selected, payload, owners)?
        let result = IrNode(function, IrKind.UnionValue, IrRole.None, IrResult.Value, expected, origin)
        result.literal = IrLiteral.Integer(false, destination)
        ir_operand(result, payload)?
        ir_complete_aggregate(selected, result, owners)?
        ir_yield(selected, origin, result, expected, owners, depth)?
        index += 1u64
    }
    return ir_join_alternatives(region, remaining, origin, expected, owners, depth, value)
}

func ir_join_alternatives(region: IrNode, last: IrNode, origin: SyntaxNode, expected: SemanticType,
    var owners: [IrNode], depth: u64, var value: IrNode?) -> Result<unit> {
    var remaining = last
    while remaining != region {
        let join: IrNode = remaining.parent.parent!
        remaining = join.parent.parent!
        // The joined value becomes live outside its two branches. Inner
        // joins transfer again; the outermost stays with the caller.
        if join.is_owner() {
            owners.push(join)
        }
        if remaining != region {
            ir_yield(remaining, origin, join, expected, owners, depth)?
        }
    }
    value = region.children.last!
    return Result<unit>.Ok(())
}

func ir_wrap(region: IrNode, expected: SemanticType, var value: IrNode?,
    var owners: [IrNode]) -> Result<unit> {
    if expected.kind is ScalarKind.Union {
        if value == null || value!.semantic_type.parent == expected {
            return Result<unit>.Ok(())
        }
        let actual = value!.semantic_type.parent!
        if actual.kind is ScalarKind.Union {
            return ir_union_widen(region, expected, value!, value, owners)
        }
        let index = semantic_union_injection(expected, actual)
        if index >= expected.components.get_length() {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing union alternative"))
        }
        let selected = semantic_part(expected, index)
        let site: SyntaxNode = value!.origin!
        ir_prepare_payload(region, selected, site, value, owners)?
        let injection = IrNode(region.function.parent!, IrKind.UnionValue,
            IrRole.None, IrResult.Value, expected, value!.origin!)
        injection.literal = IrLiteral.Integer(false, index)
        ir_value_input(region, injection, value!, selected)?
        return ir_finish_operation(region, injection, owners, value)
    }
    if !(expected.kind is ScalarKind.Enum) {
        return ir_wrap_nullable(region, expected, value, owners)
    }
    if value == null || value!.semantic_type.parent == expected {
        return Result<unit>.Ok(())
    }
    let variant = semantic_injection_variant(value!.semantic_type.parent!, expected)
    if variant == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing unique enum injection"))
    }
    return ir_inject_variant(region, expected, variant!, value!.origin!, value, owners)
}

// Prepare the selected payload before a later argument can change its storage.
func ir_prepare_payload(region: IrNode, payload: SemanticType, origin: SyntaxNode,
    var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    ir_wrap_nullable(region, payload, value, owners)?
    return ir_capture_input(region, payload, origin, value, owners)
}

// Capture after conversion, before a later input or array growth can change storage.
func ir_capture_input(region: IrNode, payload: SemanticType, origin: SyntaxNode,
    var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    ir_protect(region, value, owners)?
    if value!.result is Address && semantic_owned_contents(payload) {
        ir_stage_copy(region, value!, origin, owners)?
        value = region.children.last!
    }
    return Result<unit>.Ok(())
}

// A positional expression's own binding belongs to the caller. Only a
// label carries a field binding; otherwise use the written prefix position.
func ir_struct_field(record: IrNode, input: SyntaxNode, position: u64) -> SemanticSymbol {
    if input.kind is FieldValue || input.kind is NamedArgument {
        return input.binding.child!.symbol.parent!
    }
    let owner = record.semantic_type.parent!.class_symbol.child!
    return owner.member_scope.child!.fields.get_at(position)
}

func ir_component_input(region: IrNode, consumer: IrNode, node: SyntaxNode,
    position: u64, var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    let pushing = consumer.kind is ArrayPush
    let component = if consumer.kind is NewStruct {
        let field = ir_struct_field(consumer, node, position)
        field.semantic_type!
    } else if consumer.kind is EnumValue {
        let members = consumer.symbol.parent!.member_scope.child!
        members.fields.get_at(position).semantic_type!
    } else if consumer.kind is NewTuple {
        semantic_part(consumer.semantic_type.parent!, position)
    } else if pushing {
        let receiver: IrNode = consumer.operands.first!.definition.parent!
        receiver.semantic_type.parent!.element.parent!
    } else {
        consumer.semantic_type.parent!.element.parent!
    }
    ir_wrap(region, component, value, owners)?
    ir_capture_input(region, component, node, value, owners)?
    if pushing && semantic_owned_contents(component) {
        // Transfer before growth. New aggregates wait for every input to succeed.
        ir_move(region, value!, node)?
        value = region.children.last!
    }
    return ir_value_input(region, consumer, value!, component)
}

// Propagation knows the exact variant even when both payload types match.
func ir_inject_variant(region: IrNode, expected: SemanticType, variant: SemanticSymbol,
        origin: SyntaxNode, var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    let payload = variant.member_scope.child!.fields.get_at(0u64).semantic_type!
    ir_prepare_payload(region, payload, origin, value, owners)?
    // This constructor has just one input. Finish it before the caller
    // evaluates another argument that might change the source storage.
    let constructed = IrNode(region.function.parent!, IrKind.EnumValue,
        IrRole.None, IrResult.Value, expected, origin)
    ir_select(constructed, variant)?
    ir_value_input(region, constructed, value!, payload)?
    return ir_finish_operation(region, constructed, owners, value)
}

func ir_wrap_nullable(region: IrNode, expected: SemanticType, var value: IrNode?,
    var owners: [IrNode]) -> Result<unit> {
    if !(expected.kind is Nullable) || value == null || value!.semantic_type.parent == expected {
        return Result<unit>.Ok(())
    }
    let input: IrNode = value!
    let conversion = IrNode(region.function.parent!, IrKind.WrapNullable,
        IrRole.None, IrResult.Value, expected, input.origin)
    if ir_counted(expected) && input.is_owner() {
        ir_move(region, input, input.origin!)?
        value = region.children.last!
    }
    ir_operand(conversion, value!)?
    ir_complete(region, conversion, owners)?
    value = conversion
    return Result<unit>.Ok(())
}

func ir_move(region: IrNode, holder: IrNode, origin: SyntaxNode) -> Result<unit> {
    let transfer = IrNode(region.function.parent!, IrKind.Move, IrRole.None,
        IrResult.Value, holder.semantic_type.parent, origin)
    ir_operand(transfer, holder)?
    return ir_append(region, transfer)
}

func ir_release_kind(t: SemanticType) -> IrKind {
    if t.kind is Union {
        return IrKind.DropUnion
    }
    if t.kind is Enum {
        return IrKind.DropEnum
    }
    if t.kind is Tuple || t.kind is Struct { return IrKind.DropRecord }
    return if t.kind is Array { IrKind.FreeArray } else { IrKind.Unref }
}

func ir_cleanup(region: IrNode, const owners: [IrNode], depth: u64, exit_site: SyntaxNode?) -> Result<unit> {
    var cursor = len(owners)
    while cursor > depth {
        cursor = cursor - 1u64
        let holder: IrNode = owners[cursor]
        let kind = if holder.kind is IrKind.Preserve {
            IrKind.Restore
        } else {
            ir_release_kind(holder.semantic_type.parent!)
        }
        // An operation can keep a preparation local until function exit.
        // Its release runs at the exit, not at the declaration.
        var site = holder.origin
        if exit_site != null { site = exit_site }
        let release = IrNode(region.function.parent!, kind, IrRole.None,
            IrResult.None, null, site)
        ir_operand(release, holder)?
        ir_append(region, release)?
    }
    return Result<unit>.Ok(())
}

// An indexed destination already has a distinct capture instruction. A named
// alias needs one too: its declaration can precede this selection by many uses.
func ir_destination(region: IrNode, consumer: IrNode, address: IrNode, site: SyntaxNode) -> Result<unit> {
    var selected = address
    if address.kind is Borrow {
        selected = IrNode(region.function.parent!, IrKind.Borrow, IrRole.None,
            IrResult.Address, address.semantic_type.parent, site)
        ir_operand(selected, address)?
        ir_append(region, selected)?
    }
    ir_operand(consumer, selected)?
    let slot: IrOperand = consumer.operands.first!
    slot.origin = site
    return Result<unit>.Ok(())
}

// The wrapper marks the slot destroying. Only the handle survives a hook:
// the hook can relocate every field buffer, even for its own class.
func ir_cleanup_call(body: IrNode, receiver: IrNode, method: SemanticSymbol,
    unit_type: SemanticType, origin: SyntaxNode) -> Result<unit> {
    let call = IrNode(body.function.parent!, IrKind.Call, IrRole.None, IrResult.Value, unit_type, origin)
    ir_select(call, method)?
    ir_operand(call, receiver)?
    return ir_append(body, call)
}

func ir_cleanup_roles(body: IrNode, owner: SemanticSymbol, receiver: IrNode,
    unit_type: SemanticType, origin: SyntaxNode, detach: bool) -> Result<unit> {
    var current = owner.roles.first
    while current != null {
        let endpoint = current!
        if (endpoint.role is ParticipantRole.Child) == detach {
            let fragment = semantic_fragment(endpoint)
            if fragment != null {
                ir_cleanup_call(body, receiver, fragment!, unit_type, origin)?
            }
        }
        current = endpoint.concrete.next
    }
    return Result<unit>.Ok(())
}

func ir_destruction(body: IrNode, owner: SemanticSymbol, unit_type: SemanticType) -> Result<unit> {
    let function = body.function.parent!
    let origin = owner.declaration.first!
    let slot = IrNode(function, IrKind.Local, IrRole.None, IrResult.Address, owner.semantic_type, origin)
    ir_append(body, slot)?
    let receiver = IrNode(function, IrKind.Load, IrRole.None, IrResult.Value, owner.semantic_type, origin)
    ir_operand(receiver, slot)?
    ir_append(body, receiver)?
    let hook = owner.finalizer.child
    if hook != null {
        ir_cleanup_call(body, receiver, hook!, unit_type, origin)?
    }
    // Detach from all parents before draining any children, even when
    // both endpoints of a binding use this same concrete class.
    ir_cleanup_roles(body, owner, receiver, unit_type, origin, true)?
    ir_cleanup_roles(body, owner, receiver, unit_type, origin, false)?
    let members = owner.member_scope.child!
    var index = members.fields.get_length()
    while index != 0u64 {
        index -= 1u64
        let field = members.fields.get_at(index)
        // The attachment owns one reference, not one per structural link.
        if !semantic_managed_handle(field) && semantic_owned_contents(field.semantic_type!) {
            let node = field.declaration.first!
            let place = IrNode(function, IrKind.SelectField, IrRole.None, IrResult.Place,
                field.semantic_type, node)
            ir_select(place, field)?
            ir_operand(place, receiver)?
            ir_append(body, place)?
            let release = IrNode(function, ir_release_kind(field.semantic_type!),
                IrRole.None, IrResult.None, null, node)
            ir_operand(release, place)?
            ir_append(body, release)?
        }
    }
    let reclaim = IrNode(function, IrKind.ReclaimObject, IrRole.None, IrResult.None, null, origin)
    ir_select(reclaim, owner)?
    ir_operand(reclaim, slot)?
    ir_append(body, reclaim)?
    return ir_end(body, origin, IrKind.Return, null, unit_type)
}

// Transfer only an acquired copy, never the retained subject itself.
func ir_match_store(region: IrNode, part: SyntaxNode, value: IrNode) -> Result<unit> {
    var target = part.declared_symbol.parent
    if target == null {
        target = part.binding.child!.symbol.parent
    }
    let local = target!
    var incoming = value
    if value.is_owner() {
        ir_move(region, value, part)?
        incoming = region.children.last!
    }
    let store = IrNode(region.function.parent!, IrKind.Store, IrRole.None, IrResult.None, null, part)
    ir_operand(store, local.ir_users.first!)?
    ir_operand(store, incoming)?
    return ir_append(region, store)
}

// A later alternative refers to the same local that the first one declared.
func ir_whole_pattern(pattern: SyntaxNode) -> bool {
    if !(pattern.kind is SyntaxKind.PatternName) {
        return false
    }
    return (pattern.declared_symbol.parent != null ||
        pattern.binding.child!.symbol.parent!.kind is SymbolKind.Local)
}

func ir_match_component(region: IrNode, subject: IrNode, pattern: SyntaxNode,
    part: SyntaxNode, index: u64, var owners: [IrNode]) -> Result<unit> {
    if pattern.kind is SyntaxKind.PatternTuple {
        ir_select_tuple(region, part, subject, index)?
        if part.kind is SyntaxKind.PatternTuple {
            return Result<unit>.Ok(())
        }
        return ir_pattern_value(region, part, region.children.last!, owners)
    }
    let variant = pattern.binding.child!.symbol.parent!
    let field = variant.member_scope.child!.fields.get_at(index)
    let function = region.function.parent!
    let payload = IrNode(function, IrKind.EnumPayload, IrRole.None, IrResult.Value, field.semantic_type, part)
    ir_select(payload, field)?
    ir_operand(payload, subject)?
    return ir_complete(region, payload, owners)
}

// Both passes use the resolved local, including a later alternative's
// binding to the first declaration. Only the successful path extracts.
func ir_match_typed(region: IrNode, pattern: SyntaxNode, subject: IrNode,
    var owners: [IrNode], boolean: SemanticType?) -> Result<unit> {
    var target = pattern.declared_symbol.parent
    if target == null {
        target = pattern.binding.child!.symbol.parent
    }
    let selected = target!.semantic_type!
    let domain = subject.semantic_type.parent!
    let index = semantic_union_index(domain, selected)
    if index >= domain.components.get_length() {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing typed pattern alternative"))
    }
    let kind = if boolean != null { IrKind.UnionIs } else { IrKind.UnionPayload }
    let result = if boolean != null { boolean! } else { selected }
    let node = IrNode(region.function.parent!, kind, IrRole.None, IrResult.Value, result, pattern)
    node.literal = IrLiteral.Integer(false, index)
    ir_operand(node, subject)?
    return ir_complete(region, node, owners)
}

func ir_match_copy(region: IrNode, pattern: SyntaxNode, subject: IrNode, var owners: [IrNode],
    committed: bool = false) -> Result<unit> {
    if pattern.kind is SyntaxKind.PatternTyped {
        ir_match_typed(region, pattern, subject, owners, null)?
        return ir_match_store(region, pattern, region.children.last!)
    }
    if ir_whole_pattern(pattern) {
        if ir_counted(subject.semantic_type.parent!) {
            ir_retain_value(region, subject, owners)?
            return ir_match_store(region, pattern, region.children.last!)
        }
        if subject.is_owner() {
            ir_stage_copy(region, subject, pattern, owners)?
            return ir_match_store(region, pattern, region.children.last!)
        }
        return ir_match_store(region, pattern, subject)
    }
    var arguments: SyntaxNode = pattern
    if !(pattern.kind is SyntaxKind.PatternTuple) {
        if pattern.children.get_count() != 2u32 {
            return Result<unit>.Ok(())
        }
        arguments = pattern.children.last!
    }
    var index = 0u64
    for part in arguments.children() {
        if !(part.kind is SyntaxKind.Wildcard || part.kind is SyntaxKind.PatternLiteral ||
            part.kind is SyntaxKind.PatternNegative) {
            ir_match_component(region, subject, pattern, part, index, owners)?
            let payload = region.children.last!
            if ir_whole_pattern(part) {
                if committed && payload.kind is EnumPayload {
                    payload.can_take_payload = true
                }
                ir_match_store(region, part, payload)?
            } else {
                ir_match_copy(region, part, payload, owners)?
            }
        }
        index += 1
    }
    return Result<unit>.Ok(())
}

// Storage belongs to the arm. Each winning path fills it once and retires
// only its extraction temporaries before joining the single shared body.
func ir_match_slots(region: IrNode, arm: SyntaxNode, var owners: [IrNode]) -> Result<unit> {
    let bindings = arm.block_scope.parent!
    var local = bindings.symbols.get_first()
    while local != null {
        ir_define_storage(region, local!, owners)?
        local = local!.scope.get_next()
    }
    return Result<unit>.Ok(())
}

func ir_match_bind(region: IrNode, arm: SyntaxNode, subject: IrNode, var owners: [IrNode],
    boolean: SemanticType, unit_type: SemanticType, committed: bool) -> Result<unit> {
    if arm.block_scope.parent!.symbols.get_length() == 0u64 {
        return Result<unit>.Ok(())
    }
    let first: SyntaxNode = arm.children.first!.children.first!
    // A guard can fail after binding. Keep the subject intact for later arms.
    if committed && first.parent.next == null && subject.kind is Call && subject.is_owner() {
        return ir_match_copy(region, first, subject, owners, true)
    }
    return ir_match_select(region, first, subject, owners, boolean, unit_type)
}

func ir_match_select(region: IrNode, pattern: SyntaxNode, subject: IrNode, var owners: [IrNode],
    boolean: SemanticType, unit_type: SemanticType) -> Result<unit> {
    let next: SyntaxNode? = pattern.parent.next
    if next == null || ir_whole_pattern(pattern) {
        return ir_match_copy(region, pattern, subject, owners)
    }
    let function = region.function.parent!
    ir_match_test(region, pattern, subject, owners, boolean, false)?
    let test = region.children.last!
    let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, unit_type, pattern)
    choice.attach_branch(region, test, pattern)?
    let yes = choice.children.first!
    let no = choice.children.last!
    let depth = len(owners)
    ir_match_copy(yes, pattern, subject, owners)?
    ir_yield(yes, pattern, null, unit_type, owners, depth)?
    ir_match_select(no, next!, subject, owners, boolean, unit_type)?
    return ir_yield(no, pattern, null, unit_type, owners, depth)
}

// Chain conjunctions over the previous successful test. A failed parent
// tag or earlier sibling never evaluates the following extraction.
func ir_match_children(region: IrNode, pattern: SyntaxNode, subject: IrNode,
    var owners: [IrNode], boolean: SemanticType) -> Result<unit> {
    let function = region.function.parent!
    var arguments: SyntaxNode = pattern
    if !(pattern.kind is SyntaxKind.PatternTuple) {
        arguments = pattern.children.last!
    }
    var index = 0u64
    for part in arguments.children() {
        if !(part.kind is SyntaxKind.Wildcard) && !ir_whole_pattern(part) {
            let previous = region.children.last!
            let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, boolean, part)
            choice.attach_branch(region, previous, part)?
            let yes = choice.children.first!
            let no = choice.children.last!
            let depth = len(owners)
            ir_match_component(yes, subject, pattern, part, index, owners)?
            let payload = yes.children.last!
            ir_match_test(yes, part, payload, owners, boolean, false)?
            let result = yes.children.last!
            ir_yield(yes, part, result, boolean, owners, depth)?
            ir_end(no, part, IrKind.Yield, previous, boolean)?
        }
        index += 1
    }
    return Result<unit>.Ok(())
}

func ir_match_test(region: IrNode, pattern: SyntaxNode, subject: IrNode,
    var owners: [IrNode], boolean: SemanticType, alternatives: bool) -> Result<unit> {
    let function = region.function.parent!
    if pattern.kind is SyntaxKind.PatternTyped {
        return ir_match_typed(region, pattern, subject, owners, boolean)
    }
    if pattern.kind is SyntaxKind.Wildcard || ir_whole_pattern(pattern) {
        let accepted = IrNode(function, IrKind.Constant, IrRole.None, IrResult.Value, boolean, pattern)
        accepted.literal = IrLiteral.Boolean(true)
        return ir_append(region, accepted)
    }
    if pattern.kind is SyntaxKind.PatternTuple {
        let shape = IrNode(function, IrKind.Constant, IrRole.None, IrResult.Value, boolean, pattern)
        shape.literal = IrLiteral.Boolean(true)
        ir_append(region, shape)?
        ir_match_children(region, pattern, subject, owners, boolean)?
    } else if pattern.kind is SyntaxKind.PatternLiteral || pattern.kind is SyntaxKind.PatternNegative {
        let checked = pattern.fact!
        if checked.semantic_type.kind is Array {
            let source = semantic_body_source(function.declaration.parent!)
            let token = semantic_literal_token(semantic_site_source(source, pattern), pattern)
            let test = IrNode(function, IrKind.BytesEqual, IrRole.None, IrResult.Value, boolean, pattern)
            test.literal = IrLiteral.Bytes(std.sym(token.value))
            ir_operand(test, subject)?
            ir_append(region, test)?
        } else {
            if checked.semantic_type.kind is Nullable {
                let empty = IrNode(function, IrKind.NullHandle, IrRole.None, IrResult.Value, checked.semantic_type, pattern)
                ir_complete(region, empty, owners)?
            } else {
                let constant = IrNode(function, IrKind.Constant, IrRole.None, IrResult.Value, checked.semantic_type, pattern)
                if checked.integer.present {
                    constant.literal = IrLiteral.Integer(checked.integer.negative, checked.integer.magnitude)
                } else {
                    constant.literal = IrLiteral.Boolean(checked.boolean_pattern)
                }
                ir_append(region, constant)?
            }
            let literal = region.children.last!
            let equal = IrNode(function, IrKind.Binary, IrRole.None, IrResult.Value, boolean, pattern)
            equal.operation = IrOperator.Equal
            ir_operand(equal, subject)?
            ir_operand(equal, literal)?
            ir_append(region, equal)?
        }
    } else {
        let variant = pattern.binding.child!.symbol.parent!
        let test = IrNode(function, IrKind.EnumIs, IrRole.None, IrResult.Value, boolean, pattern)
        ir_select(test, variant)?
        ir_operand(test, subject)?
        ir_append(region, test)?
        if pattern.children.get_count() == 2u32 {
            ir_match_children(region, pattern, subject, owners, boolean)?
        }
    }
    let matched = region.children.last!
    let next: SyntaxNode? = pattern.parent.next
    if !alternatives || next == null {
        return Result<unit>.Ok(())
    }
    let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, boolean, pattern)
    choice.attach_branch(region, matched, pattern)?
    let yes = choice.children.first!
    let no = choice.children.last!
    ir_end(yes, pattern, IrKind.Yield, matched, boolean)?
    let depth = len(owners)
    ir_match_test(no, next!, subject, owners, boolean, true)?
    let result = no.children.last!
    return ir_yield(no, pattern, result, boolean, owners, depth)
}

// A package owns the storage. Each selection belongs to its own region,
// never to the cleanup stack or to a different function's local definitions.
func ir_global_address(region: IrNode, origin: SyntaxNode, symbol: SemanticSymbol,
    var value: IrNode?) -> Result<unit> {
    let kind = if symbol.kind is SymbolKind.Constant { IrKind.StaticConstant } else { IrKind.Global }
    let address = IrNode(region.function.parent!, kind, IrRole.None,
        IrResult.Address, symbol.semantic_type, origin)
    ir_select(address, symbol)?
    ir_append(region, address)?
    value = address
    return Result<unit>.Ok(())
}

// Assignment saves the receiver so the store can find its field again after
// the right side runs. A borrow instead needs the field address now.
func ir_lower_address(function: IrFunction, source: SourceFile, region: IrNode,
    node: SyntaxNode, var work: [LowerTask], var value: IrNode?) -> Result<unit> {
    let assignment = node.kind is SyntaxKind.Assignment
    let target = if assignment { node.children.first! } else { node }
    let place = semantic_acquired_node(source, target)
    let binding = place.binding.child
    if binding != null && semantic_package_storage(binding!.symbol.parent!) {
        return ir_global_address(region, place, binding!.symbol.parent!, value)
    }
    if place.kind is SyntaxKind.Member {
        let receiver: SyntaxNode = place.children.first!
        if receiver.fact!.semantic_type.kind is Tuple || receiver.fact!.semantic_type.kind is Struct {
            schedule(work, LowerStep.SelectInline, region, place)
            // Keep inline native projections on the original storage until the final load.
            let address = receiver.fact!.category is Place || semantic_native_storage(receiver)
            let step = if address { LowerStep.Address } else { LowerStep.Expression }
            schedule(work, step, region, receiver)
            return Result<unit>.Ok(())
        }
        if !assignment {
            schedule(work, LowerStep.FieldAddress, region, place)
        }
        schedule_field(work, region, place)
        return Result<unit>.Ok(())
    }
    if place.kind is SyntaxKind.Index {
        let kind = if semantic_native_storage(place) { IrKind.SelectNative } else { IrKind.SelectIndex }
        let selection = IrNode(function, kind, IrRole.None,
            IrResult.Address, place.fact!.semantic_type, place)
        schedule_input(work, region, place.children.first!, selection, null, 0u64)
        return Result<unit>.Ok(())
    }
    if !(place.kind is SyntaxKind.Name) {
        return Result<unit>.Err(Status.error(StatusCode.Unimplemented, "Expected named reference"))
    }
    let symbol = place.binding.child!.symbol.parent!
    value = symbol.ir_users.first!
    return Result<unit>.Ok(())
}

// Resolve one expression now or schedule its operands and completion. Only a
// completed value replaces the result slot shared with the next task.
// Each option is a constant of the corresponding checked formal's type.
func ir_format_option(region: IrNode, call: IrNode, formal: SemanticSymbol,
    literal: IrLiteral) -> Result<unit> {
    let option = IrNode(region.function.parent!, IrKind.Constant, IrRole.None,
        IrResult.Value, formal.semantic_type, call.origin)
    option.literal = literal
    ir_append(region, option)?
    ir_operand(call, option)?
}

// format_link takes an absence flag. A required link needs no field read.
func ir_required_link(region: IrNode, site: SyntaxNode, boolean: SemanticType) -> Result<unit> {
    let absent = IrNode(region.function.parent!, IrKind.Constant, IrRole.None,
        IrResult.Value, boolean, site)
    absent.literal = IrLiteral.Boolean(false)
    return ir_append(region, absent)
}

// Compare a value, not its address. The null is only read by equality;
// it never holds a reference that cleanup must release.
func ir_absence(region: IrNode, site: SyntaxNode, value: IrNode,
    boolean: SemanticType) -> Result<unit> {
    let function = region.function.parent!
    let subject = value.semantic_type.parent!
    let kind = if subject.kind is NativePointer { IrKind.NullPointer } else { IrKind.NullHandle }
    let empty = IrNode(function, kind, IrRole.None, IrResult.Value, subject, site)
    ir_append(region, empty)?
    let absent = IrNode(function, IrKind.Binary, IrRole.None, IrResult.Value, boolean, site)
    absent.operation = IrOperator.Equal
    ir_operand(absent, value)?
    ir_operand(absent, empty)?
    return ir_append(region, absent)
}

// The checker selected the exact signature. Both to_string and interpolation
// use this path; the one-argument join borrows its input the same way as bytes.
// A handle is not a snapshot. Capture each field before evaluating the
// next expression. The first entry supplies only the type during assembly.
// An absent receiver has no readable fields. Join the present snapshots as
// one tuple alternative, not a collection of invented default field values.
func ir_capture_display(region: IrNode, site: SyntaxNode, receiver: IrNode,
    var captures: [IrNode], var owners: [IrNode]) -> Result<unit> {
    let subject = receiver.semantic_type.parent!
    if subject.kind is Class {
        let target = site.formatting.child!.formatter.parent!
        if target.name == `format_link` {
            let boolean = target.parameters.first!.semantic_type!
            ir_required_link(region, site, boolean)?
            captures.push(region.children.last!)
            return
        }
        return ir_capture_object(region, site, receiver, captures, owners)
    }
    if !(subject.kind is Nullable || subject.kind is NativePointer) {
        return
    }
    let function = region.function.parent!
    let table = subject.table.parent!
    let boolean = canonical_type(table, ScalarKind.Bool)
    ir_absence(region, site, receiver, boolean)?
    let absent = region.children.last!
    if site.formatting.child!.pieces.first == null {
        captures.push(absent)
        return
    }
    let concrete = subject.element.parent!
    var fields = semantic_type_key(ScalarKind.Tuple)
    for field in concrete.class_symbol.child!.member_scope.child!.fields() {
        let declared = field.semantic_type!
        if declared.kind is Class || declared.kind is Nullable {
            fields.parts.push(boolean)
        } else {
            fields.parts.push(declared)
        }
    }
    let tuple = canonical_tuple(table, fields)!
    var alternatives = semantic_type_key(ScalarKind.Union)
    alternatives.parts.push(boolean)
    alternatives.parts.push(tuple)
    let snapshot = canonical_union(table, alternatives)!
    let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, snapshot, site)
    choice.attach_branch(region, absent, site)?
    let missing = choice.children.first!
    let present = choice.children.last!
    let depth = len(owners)
    var result: IrNode? = absent
    ir_wrap(missing, snapshot, result, owners)?
    ir_yield(missing, site, result, snapshot, owners, depth)?

    let handle = IrNode(function, IrKind.UnwrapNullable, IrRole.None, IrResult.Value, concrete, site)
    // As for a written postfix unwrap, transfer an owned reference. The
    // present arm releases it after capture; the absent arm has only null.
    var input = receiver
    if ir_counted(subject) && receiver.is_owner() {
        ir_move(present, receiver, site)?
        input = present.children.last!
    }
    ir_operand(handle, input)?
    ir_complete(present, handle, owners)?
    let start = len(captures)
    ir_capture_object(present, site, handle, captures, owners)?
    let saved = IrNode(function, IrKind.NewTuple, IrRole.None, IrResult.Value, tuple, site)
    var index = start
    while index < len(captures) {
        ir_operand(saved, captures[index])?
        index += 1u64
    }
    captures.truncate(start)
    ir_complete_aggregate(present, saved, owners)?
    result = saved
    ir_wrap(present, snapshot, result, owners)?
    ir_yield(present, site, result, snapshot, owners, depth)?
    if choice.is_owner() {
        owners.push(choice)
    }
    captures.push(choice)
}

func ir_capture_object(region: IrNode, site: SyntaxNode, receiver: IrNode,
    var captures: [IrNode], var owners: [IrNode]) -> Result<unit> {
    let owner = receiver.semantic_type.parent!.class_symbol.child!
    var piece = site.formatting.child!.pieces.first
    for field in owner.member_scope.child!.fields() {
        let current_piece = piece!
        preserve current_piece
        let kind = field.semantic_type!.kind
        if kind is Class {
            // A nonnullable link is present by type. Do not even materialize its address.
            let boolean = current_piece.formatter.parent!.parameters.first!.semantic_type!
            ir_required_link(region, site, boolean)?
        } else {
            let place = IrNode(region.function.parent!, IrKind.SelectField, IrRole.None,
                IrResult.Place, field.semantic_type, site)
            ir_select(place, field)?
            ir_operand(place, receiver)?
            ir_append(region, place)?
            var address: IrNode? = place
            ir_argument_address(region, site, address)?
            if kind is Nullable {
                // Snapshot absence before any later expression can release the target.
                let boolean = current_piece.formatter.parent!.parameters.first!.semantic_type!
                ir_load(region, site, address!)?
                ir_absence(region, site, region.children.last!, boolean)?
            } else if kind is Array || kind is Struct || kind is Tuple {
                ir_stage_copy(region, address!, site, owners)?
            } else {
                ir_read(region, site, address!, owners)?
            }
        }
        captures.push(region.children.last!)
        piece = current_piece.container.next
    }
}

func ir_format_captured(region: IrNode, site: SyntaxNode, captured: IrNode,
    const captures: [IrNode], var cursor: u64,
    var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let selection = site.formatting.child!
    let subject = captured.semantic_type.parent!
    if selection.formatter.parent!.name == `format_link` {
        var linked = subject
        if subject.kind is Nullable {
            linked = subject.element.parent!
        }
        let absent = captures[cursor]
        cursor += 1u64
        return ir_format_link(region, site, selection, linked, absent, owners, value)
    } else if subject.kind is Unit {
        // The original expression has already run, including any effects.
        let bytes = selection.formatter.parent!.semantic_type!
        let literal = IrNode(region.function.parent!, IrKind.NewArray, IrRole.None,
            IrResult.Value, bytes, site)
        literal.literal = IrLiteral.Bytes(std.sym("()"))
        ir_complete(region, literal, owners)?
        return ir_format_call(region, site, site.formatting.child!, literal, owners, value)
    }
    let tagged = subject.kind is Enum || subject.kind is Union
    let record = subject.kind is Struct || subject.kind is Tuple || subject.kind is Class
    if !tagged && !record && !(subject.kind is Nullable) {
        return ir_format_call(region, site, selection, captured, owners, value)
    }

    // Only one composite walk uses this selection. Restore its empty bookmark
    // before propagating a failure, even if some pieces remain unconsumed.
    if selection.pieces.first != null {
        selection.pending_piece.insert(selection.pieces.first!)
    }
    var checked: Result<unit>
    if subject.kind is Nullable {
        let snapshot = captures[cursor]
        cursor += 1u64
        checked = ir_optional_parts(region, site, subject.element.parent!, selection, snapshot, owners, value)
    } else if tagged {
        checked = ir_tagged_parts(region, site, captured, selection, owners, value)
    } else {
        checked = ir_record_parts(region, site, captured, subject, selection, captures, cursor, owners, value)
    }
    let root = site.formatting.child!
    if root.pending_piece.child != null {
        root.pending_piece.remove(root.pending_piece.child!)
    }
    checked?
    return ir_format_call(region, site, root, value!, owners, value)
}

// Removing the bookmark leaves the owning list and its successor link intact.
class FormattingFact {
    func take_piece(self) -> FormattingFact {
        let piece = self.pending_piece.child!
        self.pending_piece.remove(piece)
        if piece.container.next != null {
            self.pending_piece.insert(piece.container.next!)
        }
        return piece
    }
}

func ir_record_text(region: IrNode, parts: IrNode, text: [u8], var owners: [IrNode]) -> Result<unit> {
    let bytes = parts.semantic_type.parent!.element.parent!
    let literal = IrNode(region.function.parent!, IrKind.NewArray, IrRole.None,
        IrResult.Value, bytes, parts.origin)
    literal.literal = IrLiteral.Bytes(std.sym(text))
    ir_complete(region, literal, owners)?
    ir_operand(parts, literal)?
}

// Generate every arm, but extract payloads only below their tag test.
// Only payloads advance the root bookmark. Empty variants leave it alone.
func ir_tagged_parts(region: IrNode, site: SyntaxNode, captured: IrNode, selection: FormattingFact,
    var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let subject = captured.semantic_type.parent!
    let function = region.function.parent!
    let boolean = canonical_type(subject.table.parent!, ScalarKind.Bool)
    let result = canonical_array(selection.formatter.parent!.semantic_type!)
    let depth = len(owners)
    var remaining = region
    var count = subject.components.get_length()
    var next: SyntaxNode? = null
    if subject.kind is Enum {
        let declaration = subject.class_symbol.child!.declaration.first!
        for node in declaration.children() {
            if node.kind is SyntaxKind.Variant {
                count += 1u64
            }
        }
        next = declaration.children.first
    }
    var index = 0u64
    while index < count {
        var variant: SemanticSymbol? = null
        if subject.kind is Enum {
            while !(next!.kind is SyntaxKind.Variant) {
                next = next!.parent.next
            }
            variant = next!.declared_symbol.parent
            next = next!.parent.next
        }
        var arm = remaining
        if index + 1u64 < count {
            let kind = if variant == null { IrKind.UnionIs } else { IrKind.EnumIs }
            let test = IrNode(function, kind, IrRole.None, IrResult.Value, boolean, site)
            if variant == null {
                test.literal = IrLiteral.Integer(false, index)
            } else {
                ir_select(test, variant!)?
            }
            ir_operand(test, captured)?
            ir_append(remaining, test)?
            let branch = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, result, site)
            branch.attach_branch(remaining, test, site)?
            arm = branch.children.first!
            remaining = branch.children.last!
        }
        let parts = IrNode(function, IrKind.NewArray, IrRole.None, IrResult.Value, result, site)
        var arity = 1u64
        if variant != null {
            arity = variant!.member_scope.child!.fields.get_length()
            let name = subject.class_symbol.child!.name.get_name()
            ir_record_text(arm, parts, f"{name}.{variant!.name.get_name()}", owners)?
            if arity != 0u64 {
                ir_record_text(arm, parts, "(", owners)?
            }
        }
        var position = 0u64
        while position < arity {
            if position != 0u64 {
                ir_record_text(arm, parts, ", ", owners)?
            }
            if variant == null {
                let part = semantic_part(subject, index)
                let payload = IrNode(function, IrKind.UnionPayload, IrRole.None, IrResult.Value, part, site)
                payload.literal = IrLiteral.Integer(false, index)
                ir_operand(payload, captured)?
                ir_complete(arm, payload, owners)?
            } else {
                let field = variant!.member_scope.child!.fields.get_at(position)
                let payload = IrNode(function, IrKind.EnumPayload, IrRole.None, IrResult.Value, field.semantic_type, site)
                ir_select(payload, field)?
                ir_operand(payload, captured)?
                ir_complete(arm, payload, owners)?
            }
            let piece = site.formatting.child!.take_piece()
            ir_format_call(arm, site, piece, arm.children.last!, owners, value)?
            ir_operand(parts, value!)?
            position += 1u64
        }
        if variant != null && arity != 0u64 {
            ir_record_text(arm, parts, ")", owners)?
        }
        ir_complete_aggregate(arm, parts, owners)?
        if arm != region {
            ir_yield(arm, site, parts, result, owners, depth)?
        }
        index += 1u64
    }
    return ir_join_alternatives(region, remaining, site, result, owners, depth, value)
}

// The original object may be dead by assembly. Inspect only the saved tag
// and the tuple carried by its present alternative.
func ir_optional_parts(region: IrNode, site: SyntaxNode, concrete: SemanticType,
    selection: FormattingFact, snapshot: IrNode, var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let function = region.function.parent!
    let saved = snapshot.semantic_type.parent!
    let boolean = canonical_type(saved.table.parent!, ScalarKind.Bool)
    var absent = snapshot
    var payload_index = 0u64
    if saved.kind is Union {
        let index = semantic_union_index(saved, boolean)
        payload_index = 1u64 - index
        absent = IrNode(function, IrKind.UnionIs, IrRole.None, IrResult.Value, boolean, site)
        absent.literal = IrLiteral.Integer(false, index)
        ir_operand(absent, snapshot)?
        ir_append(region, absent)?
    }
    let parts = canonical_array(selection.formatter.parent!.semantic_type!)
    let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, parts, site)
    choice.attach_branch(region, absent, site)?
    let missing = choice.children.first!
    let present = choice.children.last!
    let depth = len(owners)
    let text = IrNode(function, IrKind.NewArray, IrRole.None, IrResult.Value, parts, site)
    ir_record_text(missing, text, "null", owners)?
    ir_complete_aggregate(missing, text, owners)?
    ir_yield(missing, site, text, parts, owners, depth)?

    var fields: [IrNode] = []
    if saved.kind is Union {
        let tuple = semantic_part(saved, payload_index)
        let payload = IrNode(function, IrKind.UnionPayload, IrRole.None, IrResult.Value, tuple, site)
        payload.literal = IrLiteral.Integer(false, payload_index)
        ir_operand(payload, snapshot)?
        ir_complete(present, payload, owners)?
        value = payload
        ir_argument_address(present, site, value)?
        let address = value!
        for part in tuple.components() {
            ir_select_tuple(present, site, address, len(fields))?
            let kind = part.target.parent!.kind
            if !(kind is Array || kind is Struct || kind is Tuple) {
                ir_read(present, site, present.children.last!, owners)?
            }
            fields.push(present.children.last!)
        }
    }
    var cursor = 0u64
    ir_record_parts(present, site, snapshot, concrete, site.formatting.child!, fields, cursor, owners, value)?
    ir_yield(present, site, value, parts, owners, depth)?
    owners.push(choice)
    value = choice
}

// Projection order is declaration order, independent of initializer order.
// The receiver is already evaluated. Only scalar projections need reading.
func ir_record_parts(region: IrNode, site: SyntaxNode, captured: IrNode, subject: SemanticType, selection: FormattingFact,
    const captures: [IrNode], var cursor: u64, var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let bytes = selection.formatter.parent!.semantic_type!
    let parts = IrNode(region.function.parent!, IrKind.NewArray, IrRole.None,
        IrResult.Value, canonical_array(bytes), site)
    let object = subject.kind is Class
    value = captured
    if !object {
        ir_argument_address(region, site, value)?
    }
    let receiver = value!
    let owner = subject.class_symbol.child
    let named = !(subject.kind is Tuple)
    var prefix = "("
    if named {
        prefix = f"{owner!.name.get_name()} {{ "
    }
    var index = 0u64
    while site.formatting.child!.pending_piece.child != null {
        var link: SemanticType? = null
        if named {
            let field = owner!.member_scope.child!.fields.get_at(index)
            ir_record_text(region, parts, f"{prefix}{field.name.get_name()}: ", owners)?
            if object {
                let declared = field.semantic_type!
                if declared.kind is Nullable {
                    link = declared.element.parent
                } else if declared.kind is Class {
                    link = declared
                }
            } else {
                ir_select_struct(region, site, receiver, field)?
            }
        } else {
            ir_record_text(region, parts, prefix, owners)?
            ir_select_tuple(region, site, receiver, index)?
        }
        if object {
            value = captures[cursor]
            cursor += 1u64
        } else {
            let projection = region.children.last!
            let kind = projection.semantic_type.parent!.kind
            if !(kind is Array || kind is Struct || kind is Tuple) {
                ir_read(region, site, projection, owners)?
            }
            value = region.children.last!
        }
        let piece = site.formatting.child!.take_piece()
        if link != null {
            ir_format_link(region, site, piece, link!, value!, owners, value)?
        } else {
            ir_format_call(region, site, piece, value!, owners, value)?
        }
        ir_operand(parts, value!)?
        prefix = ", "
        index += 1u64
    }
    if index == 0u64 && named {
        ir_record_text(region, parts, owner!.name.get_name(), owners)?
        ir_record_text(region, parts, " {}", owners)?
    } else if named {
        ir_record_text(region, parts, " }", owners)?
    } else if index == 1u64 {
        ir_record_text(region, parts, ",)", owners)?
    } else {
        ir_record_text(region, parts, ")", owners)?
    }
    ir_finish_operation(region, parts, owners, value)?
}

func ir_format_link(region: IrNode, site: SyntaxNode, selection: FormattingFact,
    linked: SemanticType, absent: IrNode, var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let display_width = selection.options.width
    let align_left = selection.options.left
    let target = selection.formatter.parent!
    let bytes = target.semantic_type!
    let function = region.function.parent!
    let call = IrNode(function, IrKind.Call, IrRole.None, IrResult.Value, bytes, site)
    ir_select(call, target)?
    ir_operand(call, absent)?
    let label = IrNode(function, IrKind.NewArray, IrRole.None, IrResult.Value, bytes, site)
    // Never pass the pointer itself to display code or load its pointee.
    let name = if linked.kind is NativePointer {
        std.sym(semantic_type_name(linked))
    } else {
        linked.class_symbol.child!.name
    }
    label.literal = IrLiteral.Bytes(name)
    ir_complete(region, label, owners)?
    value = label
    ir_argument_address(region, site, value)?
    ir_operand(call, value!)?
    let label_parameter = target.parameters.first!.parameter_function.next!
    let width = label_parameter.parameter_function.next!
    let left = width.parameter_function.next!
    ir_format_option(region, call, width, IrLiteral.Integer(false, display_width))?
    ir_format_option(region, call, left, IrLiteral.Boolean(align_left))?
    ir_finish_operation(region, call, owners, value)?
}

func ir_format_call(region: IrNode, site: SyntaxNode, selection: FormattingFact, captured: IrNode,
    var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let target = selection.formatter.parent!
    let call = IrNode(region.function.parent!, IrKind.Call, IrRole.None,
        IrResult.Value, target.semantic_type, site)
    ir_select(call, target)?
    let first = target.parameters.first!
    let options = copy selection.options
    let input = first.semantic_type!
    if input.kind is ScalarKind.Array || input.kind is ScalarKind.Struct || input.kind is ScalarKind.Tuple {
        value = captured
        ir_argument_address(region, site, value)?
        ir_operand(call, value!)?
    } else {
        ir_value_input(region, call, captured, input)?
    }
    if first.parameter_function.next != null {
        var width = first.parameter_function.next!
        let floating = input.kind is ScalarKind.F32 || input.kind is ScalarKind.F64
        let numeric = floating || input.kind is ScalarKind.I64 || input.kind is ScalarKind.U64
        if numeric {
            // Before width come two presentation-specific options and the sign.
            let second = width.parameter_function.next!
            let sign = second.parameter_function.next!
            var p = options.presentation
            if floating {
                // Zero selects shortest only when precision was omitted too.
                if p == 0u8 && options.has_precision {
                    p = 103u8
                }
                let precision = if options.has_precision { options.precision } else { 6u32 }
                ir_format_option(region, call, width, IrLiteral.Integer(false, p))?
                ir_format_option(region, call, second, IrLiteral.Integer(false, precision))?
            } else {
                var radix = 10u64
                if p == 120u8 || p == 88u8 {
                    radix = 16u64
                } else if p == 111u8 {
                    radix = 8u64
                } else if p == 98u8 {
                    radix = 2u64
                }
                ir_format_option(region, call, width, IrLiteral.Integer(false, radix))?
                ir_format_option(region, call, second, IrLiteral.Boolean(p == 88u8))?
            }
            ir_format_option(region, call, sign, IrLiteral.Integer(false, options.sign))?
            width = sign.parameter_function.next!
        }
        let left = width.parameter_function.next!
        ir_format_option(region, call, width, IrLiteral.Integer(false, options.width))?
        ir_format_option(region, call, left, IrLiteral.Boolean(options.left))?
        if numeric {
            let zero = left.parameter_function.next!
            ir_format_option(region, call, zero, IrLiteral.Boolean(options.zero))?
        }
    }
    ir_finish_operation(region, call, owners, value)?
}

// Keep just one field's task pair pending. Its capture schedules the next
// field; literal text needs no evaluation before assembly.
func schedule_next_field(var work: [LowerTask], region: IrNode, start: SyntaxNode?) {
    var cursor = start
    while cursor != null {
        let segment: SyntaxNode = cursor!
        if segment.kind is SyntaxKind.Interpolation {
            schedule(work, LowerStep.Capture, region, segment)
            schedule(work, LowerStep.Expression, region, segment.children.first!)
            return
        }
        cursor = segment.parent.next
    }
}

// A display call formats immediately. Leave any enclosing interpolation's
// snapshots below depth; the owner stack keeps the bytes through output.
func ir_display_call(region: IrNode, site: SyntaxNode, var captures: [IrNode],
    var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let depth = len(captures)
    var cursor = depth
    ir_capture_display(region, site, value!, captures, owners)?
    ir_format_captured(region, site, value!, captures, cursor, owners, value)?
    captures.truncate(depth)
    let callee: SyntaxNode = site.children.first!
    let sink = callee.binding.child!.symbol.parent!
    if sink.builtin is BuiltinKind.ToString {
        return
    }
    let output = IrNode(region.function.parent!, IrKind.Call, IrRole.None,
        IrResult.Value, sink.semantic_type, site)
    ir_select(output, sink)?
    ir_argument_address(region, site, value)?
    ir_operand(output, value!)?
    return ir_finish_operation(region, output, owners, value)
}

// Only enter assembly after every field has succeeded. A nested interpolation
// consumes its own suffix of the lowering scratch stack, not the outer captures.
func ir_assemble(source: SourceFile, region: IrNode, site: SyntaxNode,
    var captures: [IrNode], depth: u64, var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let function = region.function.parent!
    let bytes = site.fact!.semantic_type
    let parts = IrNode(function, IrKind.NewArray, IrRole.None,
        IrResult.Value, canonical_array(bytes), site)
    var index = depth
    for segment in site.children() {
        if segment.kind is SyntaxKind.StringText {
            let token = semantic_literal_token(source, segment)
            let literal = IrNode(function, IrKind.NewArray, IrRole.None, IrResult.Value, bytes, segment)
            literal.literal = IrLiteral.Bytes(std.sym(token.value))
            ir_complete(region, literal, owners)?
            value = literal
        } else {
            let saved = captures[index]
            index += 1u64
            ir_format_captured(region, segment, saved, captures, index, owners, value)?
        }
        ir_operand(parts, value!)?
    }
    captures.truncate(depth)
    ir_complete_aggregate(region, parts, owners)?
    ir_format_call(region, site, site.formatting.child!, parts, owners, value)?
}

func ir_lower_expression(function: IrFunction, source: SourceFile, region: IrNode,
    node: SyntaxNode, var work: [LowerTask], var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let expression = semantic_acquired_node(source, node)
    if expression.kind is SyntaxKind.Match {
        schedule(work, LowerStep.MatchStart, region, expression)
        schedule(work, LowerStep.Expression, region, expression.children.first!)
        return
    }
    if expression.kind is SyntaxKind.MatchType {
        let arm: SyntaxNode = expression.children.get_at(expression.fact!.selected_arm)
        schedule(work, LowerStep.Block, region, arm.children.last!)
        return
    }
    if expression.kind is SyntaxKind.If || semantic_logical(source, expression) {
        schedule(work, LowerStep.Choice, region, expression)
        schedule(work, LowerStep.Expression, region, expression.children.first!)
        return
    }
    let fact = expression.fact!
    let selected = fact.semantic_type
    if !(fact.array_operation is None) {
        var method_kind = IrKind.ArrayPush
        match fact.array_operation {
            Reserve => { method_kind = IrKind.ArrayReserve }
            Resize => { method_kind = IrKind.ArrayResize }
            Truncate => { method_kind = IrKind.ArrayTruncate }
            Push => {}
            None => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing array operation")) }
        }
        let method = IrNode(function, method_kind, IrRole.None, IrResult.Value, selected, expression)
        work.push(LowerTask { step: LowerStep.Receiver, region: region,
            syntax: expression, consumer: method, parameter: null, depth: 0u64 })
        let member: SyntaxNode = expression.children.first!
        schedule(work, LowerStep.Address, region, member.children.first!)
        return
    }
    // Bare nullary variants carry the same nominal binding as calls,
    // but have no runtime receiver or payload evaluation to schedule.
    if expression.kind is SyntaxKind.Name || expression.kind is SyntaxKind.Member {
        let binding = expression.binding.child
        if binding != null && semantic_package_storage(binding!.symbol.parent!) {
            ir_global_address(region, expression, binding!.symbol.parent!, value)?
            if !semantic_aggregate(selected.kind) || !semantic_owned_contents(selected) {
                ir_read(region, expression, value!, owners)?
                value = region.children.last!
            }
            return
        }
        if binding != null && binding!.symbol.parent!.kind is SymbolKind.Variant {
            // Select the declaration before allocation; the transient
            // identifier binding is not needed across construction.
            let variant = binding!.symbol.parent!
            let constructed = IrNode(function, IrKind.EnumValue, IrRole.None,
                IrResult.Value, selected, expression)
            ir_select(constructed, variant)?
            ir_finish_operation(region, constructed, owners, value)?
            return
        }
    }
    if expression.kind is SyntaxKind.Member || expression.kind is SyntaxKind.Index {
        let receiver: SyntaxNode = expression.children.first!
        if expression.kind is SyntaxKind.Member && receiver.fact!.semantic_type.kind is Class {
            // The label has no field and acquires no extra counted holder.
            let member = expression.binding.child!.symbol.parent!
            if member.kind is SymbolKind.Namespace {
                schedule(work, LowerStep.Expression, region, receiver)
                return
            }
            let step = if selected.kind is Array { LowerStep.FieldAddress } else { LowerStep.LoadSelection }
            schedule(work, step, region, expression)
            schedule_field(work, region, expression)
            return
        }
        // A managed aggregate selection stays borrowed until the consumer
        // asks for an independent copy. A plain load would duplicate owners.
        if !semantic_aggregate(selected.kind) || !semantic_owned_contents(selected) {
            schedule(work, LowerStep.LoadSelection, region, expression)
        }
        schedule(work, LowerStep.Address, region, expression)
        return
    }
    // Enum reads already make independent values, including owned
    // payloads. Explicit copy must not copy that snapshot again.
    // Scalars and plain records also read as snapshots. Only a managed
    // aggregate needs a separate deep copy after specialization.
    if (expression.kind is SyntaxKind.Unary && semantic_text(source, expression, "copy") &&
        (!semantic_aggregate(selected.kind) || !semantic_owned_contents(selected))) {
        schedule(work, LowerStep.Expression, region, expression.children.first!)
        return
    }
    if semantic_aggregate(selected.kind) && semantic_owned_contents(selected) && expression.kind is SyntaxKind.Name {
        let symbol = expression.binding.child!.symbol.parent!
        value = symbol.ir_users.first!
        return
    }
    if selected.kind is Array && expression.kind is SyntaxKind.String {
        let token = semantic_literal_token(source, expression)
        let literal = IrNode(function, IrKind.NewArray, IrRole.None, IrResult.Value, selected, expression)
        literal.literal = IrLiteral.Bytes(std.sym(token.value))
        ir_complete(region, literal, owners)?
        value = literal
        return
    }
    if expression.kind is SyntaxKind.VariantTest {
        // Keep the counted name alive while following its owned binding.
        let variant_name: SyntaxNode = expression.children.last!
        let variant = variant_name.binding.child!.symbol.parent!
        let test = IrNode(function, IrKind.EnumIs, IrRole.None,
            IrResult.Value, selected, expression)
        ir_select(test, variant)?
        schedule_input(work, region, expression.children.first!, test, null, 0u64)
        return
    }
    if expression.kind is SyntaxKind.Postfix {
        let input: SyntaxNode = expression.children.first!
        if !(input.fact!.semantic_type.kind is Nullable) {
            schedule(work, LowerStep.Propagate, region, expression)
            schedule(work, LowerStep.Expression, region, input)
            return
        }
        let unwrap = IrNode(function, IrKind.UnwrapNullable, IrRole.None,
            IrResult.Value, selected, expression)
        schedule_input(work, region, expression.children.first!, unwrap, null, 0u64)
        return
    }
    if (selected.kind is Nullable || selected.kind is NativePointer) && expression.kind is SyntaxKind.Literal {
        let kind = if selected.kind is NativePointer { IrKind.NullPointer } else { IrKind.NullHandle }
        let empty = IrNode(function, kind, IrRole.None,
            IrResult.Value, selected, expression)
        ir_complete(region, empty, owners)?
        value = empty
        return
    }
    if ((selected.kind is Class && !(expression.kind is SyntaxKind.Name || expression.kind is SyntaxKind.Call ||
        expression.kind is SyntaxKind.Symbol)) ||
        (selected.kind is Array && !(expression.kind is SyntaxKind.Array ||
        expression.kind is SyntaxKind.Call || expression.kind is SyntaxKind.Unary))) {
        return Result<unit>.Err(Status.error(StatusCode.Unimplemented, "Expected scalar expression"))
    }
    // Known arithmetic facts can include infinity or NaN. Only source
    // literals supply finite floating constants to the C emitter.
    if expression.kind is SyntaxKind.Float {
        let constant = IrNode(function, IrKind.Constant, IrRole.None,
            IrResult.Value, selected, expression)
        constant.literal = IrLiteral.Floating(fact.floating)
        ir_append(region, constant)?
        value = constant
        return
    }
    if fact.integer.present || expression.kind is SyntaxKind.Literal || expression.kind is SyntaxKind.Unit {
        let constant = IrNode(function, IrKind.Constant, IrRole.None,
            IrResult.Value, selected, expression)
        if fact.integer.present {
            constant.literal = IrLiteral.Integer(fact.integer.negative, fact.integer.magnitude)
        } else if expression.kind is SyntaxKind.Literal {
            constant.literal = IrLiteral.Boolean(semantic_text(source, expression, "true"))
        }
        ir_append(region, constant)?
        value = constant
        return
    }
    if expression.kind is SyntaxKind.Name {
        let symbol = expression.binding.child!.symbol.parent!
        ir_read(region, expression, symbol.ir_users.first!, owners)?
        value = region.children.last!
        return
    }
    var kind = IrKind.Binary
    var argument = expression.children.first
    var target: SemanticSymbol? = null
    var formal: SemanticSymbol? = null
    if expression.kind is SyntaxKind.Array {
        kind = IrKind.NewArray
    } else if expression.kind is SyntaxKind.Tuple {
        kind = IrKind.NewTuple
    } else if (expression.kind is SyntaxKind.Record ||
        (expression.kind is SyntaxKind.Call && argument!.binding.child != null &&
        argument!.binding.child!.symbol.parent!.kind is SymbolKind.Struct)) {
        kind = IrKind.NewStruct
        let name: SyntaxNode = argument!
        argument = name.parent.next
    } else if expression.kind is SyntaxKind.Symbol {
        // No written callee: keep the first child as argument zero.
        target = expression.binding.child!.symbol.parent!
        kind = IrKind.Call
        formal = target!.parameters.first
    } else if expression.kind is SyntaxKind.Call {
        let callee: SyntaxNode = argument!
        let binding = callee.binding.child
        if binding != null && binding!.symbol.parent!.kind is SymbolKind.Variant {
            let variant = binding!.symbol.parent!
            let constructed = IrNode(function, IrKind.EnumValue, IrRole.None,
                IrResult.Value, selected, expression)
            ir_select(constructed, variant)?
            let first = callee.parent.next
            if first == null {
                ir_finish_operation(region, constructed, owners, value)?
            } else {
                schedule_input(work, region, first!, constructed, null, 0u64)
            }
            return
        }
        if callee.kind is SyntaxKind.Member {
            if fact.object_operation is Destroy {
                // Dispatch to the class body even when there is no final hook.
                let receiver: SyntaxNode = callee.children.first!
                let owner = receiver.fact!.semantic_type.class_symbol.child!
                let destroy = IrNode(function, IrKind.DestroyObject, IrRole.None,
                    IrResult.Value, selected, expression)
                ir_select(destroy, owner)?
                schedule_input(work, region, receiver, destroy, null, 0u64)
                return
            }
            let method = callee.binding.child!.symbol.parent!
            if semantic_constructor(method) == null && semantic_has_receiver(method) {
                let call = IrNode(function, IrKind.Call, IrRole.None, IrResult.Value, selected, expression)
                ir_select(call, method)?
                schedule_exit(work, LowerStep.FinishResult, region, expression, len(owners))
                // Evaluate the receiver child, but advance from the callee:
                // its next sibling is the first explicit argument.
                work.push(LowerTask { step: LowerStep.Input, region: region,
                    syntax: callee, consumer: call, parameter: method.parameters.first, depth: 0u64 })
                schedule_actual(work, region, callee.children.first!, method.parameters.first)
                return
            }
        }
        target = callee.binding.child!.symbol.parent!
        argument = callee.parent.next
        if target!.builtin is Replace {
            schedule(work, LowerStep.BeginStore, region, expression)
            schedule(work, LowerStep.Address, region, semantic_unwrap(argument!))
            return
        }
        if target!.builtin is Length || target!.builtin is Capacity {
            kind = if target!.builtin is Length { IrKind.ArrayLength } else { IrKind.ArrayCapacity }
            target = null
        } else {
            kind = IrKind.Call
            formal = target!.parameters.first
        }
    } else if expression.kind is SyntaxKind.Unary {
        kind = if semantic_aggregate(selected.kind) { IrKind.Copy } else { IrKind.Unary }
    } else if expression.kind is SyntaxKind.Cast {
        kind = IrKind.Convert
    } else if !(expression.kind is SyntaxKind.Binary) {
        return Result<unit>.Err(Status.error(StatusCode.Unimplemented, "Expected scalar operation"))
    }
    let result_type = if target != null { target!.semantic_type! } else { selected }
    let operation = IrNode(function, kind, IrRole.None, IrResult.Value, result_type, expression)
    if target != null {
        ir_select(operation, target!)?
        schedule_exit(work, LowerStep.FinishResult, region, expression, len(owners))
        let owner = semantic_constructor(target!)
        if owner != null {
            // Reserve operand zero now, but do not execute allocation yet.
            let allocation = IrNode(function, IrKind.NewObject, IrRole.None,
                IrResult.Value, selected, expression)
            ir_select(allocation, owner!)?
            ir_operand(operation, allocation)?
            let receiver: SemanticSymbol = formal!
            formal = receiver.parameter_function.next
        }
    } else if kind is Unary || kind is Binary || kind is Convert {
        operation.operation = ir_operator(source, expression)
        if operation.operation is IrOperator.None {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Unknown checked operator"))
        }
    }
    if argument == null {
        ir_finish_inputs(work, region, operation, owners, value)?
    } else {
        schedule_input(work, region, argument!, operation, formal, 0u64)
    }
}

// Initialize before the test, advance only after normal visit cleanup.
func ir_counter_store(region: IrNode, site: SyntaxNode, counter: IrNode,
    current: IrNode?) -> Result<unit> {
    let function = region.function.parent!
    let size = counter.semantic_type.parent!
    let number = IrNode(function, IrKind.Constant, IrRole.None, IrResult.Value, size, site)
    number.literal = IrLiteral.Integer(false, if current != null { 1u64 } else { 0u64 })
    ir_append(region, number)?
    if current != null {
        let next = IrNode(function, IrKind.Binary, IrRole.None, IrResult.Value, size, site)
        next.operation = IrOperator.Add
        ir_operand(next, current!)?
        ir_operand(next, number)?
        ir_append(region, next)?
    }
    let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, site)
    ir_operand(store, counter)?
    ir_operand(store, region.children.last!)?
    return ir_append(region, store)
}

// Push the exit first so it runs after the block's statements. The task
// is independent of work: scheduling may move the array's storage.
func schedule_block_exit(var work: [LowerTask], const task: LowerTask, body: IrNode,
        entry_depth: u64, inline_arm: bool, tail: bool) {
    let region = task.region
    let node = task.syntax
    if inline_arm {
        var exit = LowerStep.FinishStatement
        if tail && node.semantic_continues {
            exit = LowerStep.FinishResult
        }
        schedule_exit(work, exit, region, node, entry_depth)
    } else if region == body {
        if node.semantic_continues {
            schedule(work, LowerStep.Fallthrough, region, node)
        }
    } else if !(region.role is Body) {
        var exit = LowerStep.Restore
        if node.semantic_continues {
            exit = if tail { LowerStep.YieldValue } else { LowerStep.Fallthrough }
        }
        // Guarded slots already exist on entry to the shared body.
        let depth = if task.consumer != null { task.depth } else { entry_depth }
        schedule_exit(work, exit, region, node, depth)
    }
}

func schedule_producer_input(var work: [LowerTask], region: IrNode, formal: SemanticSymbol,
    actual: SyntaxNode, var owners: [IrNode]) -> Result<unit> {
    if ir_borrowed_storage(formal) {
        work.push(LowerTask { step: LowerStep.FinishParameter, region: region,
            syntax: actual, consumer: null, parameter: formal, depth: 0u64 })
        schedule_actual(work, region, actual, formal)
    } else {
        schedule_initialization(work, region, formal, actual, owners)?
    }
    return Result<unit>.Ok(())
}

// Push in reverse execution order: written inputs use the caller's file,
// defaults the declaration's file, and the producer body the implementation's.
func schedule_generation(var work: [LowerTask], region: IrNode, node: SyntaxNode,
        depth: u64) -> Result<unit> {
    let function = region.function.parent!
    let producer = node.expansion.child!.declaration.child!
    let boundary = IrNode(function, IrKind.Scope, IrRole.None, IrResult.None, null, node)
    let inside = IrNode(function, IrKind.Region, IrRole.Body, IrResult.None, null, node)
    ir_append(region, boundary)?
    ir_append(boundary, inside)?
    schedule_exit(work, LowerStep.Generation, inside, node, depth)
    let body = semantic_body(producer)!
    schedule_statements(work, inside, body)
    schedule(work, LowerStep.Source, inside, body)
    let first = producer.parameters.first
    if first != null {
        let pattern: SyntaxNode = node.children.first!
        let iterable: SyntaxNode = pattern.parent.next!
        let call: SyntaxNode = iterable.children.first!
        let callee: SyntaxNode = call.children.first!
        let original = semantic_authority(producer)
        var written = call.children.get_count() - 1u64
        var start: SyntaxNode? = callee.parent.next
        if semantic_has_receiver(original) {
            written += 1u64
            start = callee
        }
        let count = producer.parameters.get_count() as u64
        if written < count {
            schedule_defaults(work, inside, null, producer, call.children.last!, count - written)?
        }
        if start != null {
            work.push(LowerTask { step: LowerStep.InitializeParameter, region: inside,
                syntax: start!, consumer: null, parameter: first, depth: 0u64 })
        }
    }
    return Result<unit>.Ok(())
}

// The destination is attached before evaluating the right side. Secure the
// new contents before releasing the old ones, even for self-assignment.
func ir_finish_store(region: IrNode, node: SyntaxNode, store: IrNode,
    var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    let destination: IrOperand = store.operands.first!
    let address: IrNode = destination.definition.parent!
    let expected = address.semantic_type.parent!
    ir_wrap(region, expected, value, owners)?
    if semantic_owned_contents(expected) && !address.is_participant_slot() {
        ir_protect(region, value, owners)?
        var incoming: IrNode = value!
        // Only a whole local owner can supply a global by address.
        // Its holder is distinct from the destination; Move empties it.
        let transfer = (address.kind is IrKind.Global && incoming.kind is IrKind.Local &&
            incoming.symbol.parent!.owns_aggregate)
        if incoming.result is Address && !transfer {
            ir_stage_copy(region, incoming, node, owners)?
            incoming = region.children.last!
        }
        ir_move(region, incoming, node)?
        ir_operand(store, region.children.last!)?
        if node.kind is SyntaxKind.Assignment {
            let kind = ir_release_kind(expected)
            let release = IrNode(region.function.parent!, kind, IrRole.None, IrResult.None, null, node)
            ir_operand(release, address)?
            let released: IrOperand = release.operands.first!
            released.origin = destination.origin
            ir_append(region, release)?
        }
    } else {
        ir_value_input(region, store, value!, expected)?
    }
    if store.result is Value {
        ir_complete(region, store, owners)?
        value = store
        return Result<unit>.Ok(())
    }
    return ir_append(region, store)
}

func ir_lower_function(function: IrFunction, var owners: [IrNode]) -> Result<unit> {
    let declaration = function.declaration.parent!
    var source = semantic_body_source(declaration)
    // Defaults contain only constant data, so groups cannot nest.
    var caller_source: SourceFile? = null
    let table = source.sources.parent!.types.parent!
    let unit_type = canonical_type(table, ScalarKind.Unit)
    let boolean = canonical_type(table, ScalarKind.Bool)
    let body: IrNode = function.body.child!
    if declaration.kind is Class {
        return ir_destruction(body, declaration, unit_type)
    }
    var entry_parameter: SemanticSymbol? = declaration.parameters.first
    while entry_parameter != null {
        let formal = entry_parameter!
        ir_define_storage(body, formal, owners)?
        entry_parameter = formal.parameter_function.next
    }
    let block = semantic_body(declaration)
    var work: [LowerTask] = []
    var captures: [IrNode] = []
    if declaration.kind is Field {
        schedule(work, LowerStep.ReturnValue, body, block!)
        schedule(work, LowerStep.Expression, body, block!)
    } else {
        schedule(work, LowerStep.Block, body, block!)
    }
    let membership = ir_membership(declaration)
    var loop_depth = 0u64
    var value: IrNode? = null
    while len(work) != 0u64 {
        let top = len(work) - 1u64
        // Copy before truncation. The next push can relocate the work buffer.
        // Borrow first: the bootstrap copies the entire array for copy work[top].
        let top_slot = work[top]
        let task = copy top_slot
        work.truncate(top)
        let node: SyntaxNode = task.syntax
        let region: IrNode = task.region
        match task.step {
            Membership => {
                let child = semantic_operation_child(declaration)!
                let kind = if membership is Add { IrKind.MembershipRetain } else { IrKind.MembershipRelease }
                let account = IrNode(function, kind, IrRole.None, IrResult.None, null, node)
                ir_operand(account, child.ir_users.first!)?
                ir_append(region, account)?
            }
            LeaveRestricted => {
                function.restricted_depth = function.restricted_depth - 1u64
            }
            Block | InlineBlock => {
                // Push first so even block exit work runs under the promise.
                if node.has_text && semantic_text(source, node, "nosuspend") {
                    function.restricted_depth = function.restricted_depth + 1u64
                    schedule(work, LowerStep.LeaveRestricted, region, node)
                }
                // Only a continuing block gets a fallthrough. A value tail
                // schedules its own Yield; a loop body just repeats.
                let last = node.children.last
                var tail = false
                if node.fact != null && last != null {
                    tail = last!.kind is SyntaxKind.ExpressionStatement || last!.kind is SyntaxKind.If
                }
                // Compile-time selection and a proven final runtime arm execute
                // inline. Other runtime arms have real branch-region exits.
                let parent = node.parent.parent
                var inline_arm = task.step is LowerStep.InlineBlock
                if parent != null && parent!.kind is SyntaxKind.MatchArm {
                    inline_arm = inline_arm || parent!.parent.parent!.kind is SyntaxKind.MatchType
                }
                schedule_block_exit(work, task, body, len(owners), inline_arm, tail)
                if task.consumer != null && (inline_arm || parent!.children.get_count() == 2u32) {
                    ir_match_slots(region, parent!, owners)?
                    ir_match_bind(region, parent!, task.consumer!, owners, boolean, unit_type, true)?
                }
                // LIFO: removal runs after structural work, before final cleanup.
                if membership is Remove && node == block {
                    schedule(work, LowerStep.Membership, region, node)
                }
                schedule_block_work(work, region, last, tail, membership)
            }
            ArrayLoop => {
                // Keep the descriptor and any computed owner outside the loop.
                let array: IrNode = value!
                let size = canonical_type(table, ScalarKind.U64)
                let limit = IrNode(function, IrKind.ArrayLength, IrRole.None, IrResult.Value, size, node)
                ir_operand(limit, array)?
                ir_append(region, limit)?
                let counter = IrNode(function, IrKind.Local, IrRole.None, IrResult.Address, size, node)
                ir_append(region, counter)?
                ir_counter_store(region, node, counter, null)?
                let loop = IrNode(function, IrKind.While, IrRole.None, IrResult.None, null, node)
                ir_append(region, loop)?
                let test = IrNode(function, IrKind.Region, IrRole.Condition, IrResult.None, null, node)
                ir_append(loop, test)?
                ir_load(test, node, counter)?
                // Each visit uses the index that just passed the range test.
                let current = test.children.last!
                let less = IrNode(function, IrKind.Binary, IrRole.None, IrResult.Value, boolean, node)
                less.operation = IrOperator.Less
                ir_operand(less, current)?
                ir_operand(less, limit)?
                ir_append(test, less)?
                ir_end(test, node, IrKind.Yield, less, boolean)?

                let visit = IrNode(function, IrKind.Region, IrRole.Body, IrResult.None, null, node)
                ir_append(loop, visit)?
                let pattern: SyntaxNode = node.children.first!
                let binding = pattern.declared_symbol.parent!
                let slot = IrNode(function, IrKind.SelectIndex, IrRole.None, IrResult.Address,
                    binding.semantic_type, node)
                ir_operand(slot, array)?
                ir_operand(slot, current)?
                ir_append(visit, slot)?
                let visit_body: SyntaxNode = node.children.last!
                work.push(LowerTask { step: LowerStep.AdvanceArray, region: visit,
                    syntax: visit_body, consumer: current, parameter: null, depth: len(owners) })
                schedule(work, LowerStep.InlineBlock, visit, visit_body)
                ir_define_storage(visit, binding, owners)?
                let storage = binding.ir_users.first!
                if binding.acquisition is Ref {
                    ir_operand(storage, slot)?
                    value = null
                } else {
                    let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, pattern)
                    ir_operand(store, storage)?
                    work.push(LowerTask { step: LowerStep.FinishStore, region: visit,
                        syntax: pattern, consumer: store, parameter: null, depth: 0u64 })
                    // FinishStore copies owned contents from an address. For a
                    // plain record the load itself makes the independent value.
                    if semantic_aggregate(binding.semantic_type!.kind) && semantic_owned_contents(binding.semantic_type!) {
                        value = slot
                    } else {
                        ir_read(visit, pattern, slot, owners)?
                        value = visit.children.last
                    }
                }
            }
            AdvanceArray => {
                if node.semantic_continues {
                    ir_cleanup(region, owners, task.depth, null)?
                    // The test load names both the index and its private storage.
                    let current = task.consumer!
                    let counter = current.operands.first!.definition.parent!
                    ir_counter_store(region, node, counter, current)?
                }
                owners.truncate(task.depth)
                value = null
            }
            FinishStatement => {
                // A transfer emitted its own cleanup. Retire the construction
                // suffix only after lowering every path through the statement.
                if node.semantic_continues {
                    ir_cleanup(region, owners, task.depth, null)?
                }
                owners.truncate(task.depth)
                if node.kind is SyntaxKind.Block {
                    value = null
                }
            }
            InitializeParameter => {
                // Advance in written order before selecting a destination.
                // The first label could name the last parameter.
                var formal = task.parameter!
                let next = formal.parameter_function.next
                if next != null && node.parent.next != null {
                    work.push(LowerTask { step: LowerStep.InitializeParameter, region: region,
                        syntax: node.parent.next!, consumer: null, parameter: next, depth: 0u64 })
                }
                // For self, the callee occupies the argument position, but
                // only the receiver below its role selectors is evaluated.
                let call = node.parent.parent!
                var actual = node
                if call.children.first == node {
                    actual = semantic_receiver(node.children.first!)
                } else if node.kind is NamedArgument {
                    // The label binds to the producer; this loop owns the storage.
                    let name = node.binding.child!.symbol.parent!.name
                    formal = formal.scope.parent!.symbols.get(name)!
                    actual = node.children.first!
                }
                schedule_producer_input(work, region, formal, actual, owners)?
            }
            FinishParameter => {
                let formal = task.parameter!
                ir_argument_address(region, node, value)?
                ir_define_storage(region, formal, owners)?
                ir_operand(formal.ir_users.first!, value!)?
            }
            Source => {
                source = semantic_site_source(source, node)
            }
            Generation => {
                source = semantic_site_source(source, node)
                let producer = node.expansion.child!.declaration.child!
                if semantic_body(producer)!.semantic_continues {
                    ir_cleanup(region, owners, task.depth, null)?
                }
                owners.truncate(task.depth)
                value = null
            }
            Statement => {
                // The empty slot belongs to the block. Save the statement depth
                // after creating it, before evaluating any initializer temporary.
                if node.kind is SyntaxKind.Binding {
                    let pattern: SyntaxNode = node.children.first!
                    if pattern.kind is SyntaxKind.PatternTuple {
                        ir_pattern_storage(region, pattern, owners)?
                    } else if node.declared_symbol.parent != null {
                        let local = node.declared_symbol.parent!
                        if ir_owning_binding(local, function) {
                            ir_define_storage(region, local, owners)?
                        }
                    }
                }
                // A preservation capture belongs to the enclosing block, not
                // the statement's temporary-expression cleanup suffix.
                // InlineBlock schedules its own cleanup at the saved depth.
                if !(node.kind is SyntaxKind.Preserve) && !(node.kind is SyntaxKind.Block) {
                    schedule_exit(work, LowerStep.FinishStatement, region, node, len(owners))
                }
                match node.kind {
                    Block => { schedule(work, LowerStep.InlineBlock, region, node) }
                    DiscardResult => {}
                    Spawn => {
                        // Enqueue the resolved target, not the result of calling it.
                        let call: SyntaxNode = node.children.first!
                        let callee: SyntaxNode = call.children.first!
                        let enqueue = IrNode(function, IrKind.Spawn, IrRole.None,
                            IrResult.None, null, call)
                        let target = callee.binding.child!.symbol.parent!
                        ir_select(enqueue, target)?
                        let first = callee.parent.next
                        if first == null {
                            ir_finish_inputs(work, region, enqueue, owners, value)?
                        } else {
                            schedule_input(work, region, first!, enqueue, target.parameters.first, 0u64)
                        }
                    }
                    Preserve => {
                        schedule(work, LowerStep.Preserve, region, node)
                        schedule(work, LowerStep.Expression, region, node.children.first!)
                    }
                    ExpressionStatement => {
                        schedule(work, LowerStep.Expression, region, semantic_unwrap(node.children.first!))
                    }
                    If => { schedule(work, LowerStep.Expression, region, node) }
                    For => {
                        if node.expansion.child == null {
                            let pattern: SyntaxNode = node.children.first!
                            let iterable: SyntaxNode = pattern.parent.next!
                            schedule(work, LowerStep.ArrayLoop, region, node)
                            // Keep the evaluated receiver, not a field address
                            // that another allocation could relocate between visits.
                            let array_source = semantic_acquired_node(source, iterable.children.first!)
                            if (array_source.kind is SyntaxKind.Member &&
                                array_source.children.first!.fact!.semantic_type.kind is Class) {
                                schedule_field(work, region, array_source)
                            } else {
                                schedule(work, LowerStep.Expression, region, array_source)
                            }
                        } else {
                            schedule_generation(work, region, node, len(owners))?
                        }
                    }
                    Yield => {
                        let site: SyntaxNode = ir_generation_site(node)!
                        let pattern: SyntaxNode = site.children.first!
                        let binding = pattern.declared_symbol.parent!
                        // LIFO: bind in the producer, visit in the consumer, then resume.
                        schedule(work, LowerStep.Source, region, node)
                        schedule(work, LowerStep.InlineBlock, region, site.children.last!)
                        schedule(work, LowerStep.Source, region, site)
                        schedule_initialization(work, region, binding, node.children.first!, owners)?
                    }
                    Return => {
                        let site = ir_generation_site(node)
                        if site != null {
                            ir_leave_generation(work, owners, region, node, site!)?
                        } else {
                            let returned = node.children.first
                            schedule(work, LowerStep.ReturnValue, region, node)
                            if returned != null {
                                schedule(work, LowerStep.Expression, region, returned!)
                            } else {
                                value = null
                            }
                        }
                    }
                    Binding => {
                        let pattern: SyntaxNode = node.children.first!
                        var initializer: SyntaxNode? = pattern.parent.next
                        if initializer != null {
                            let next: SyntaxNode = initializer!
                            if next.kind is SyntaxKind.Annotation {
                                initializer = next.parent.next
                            }
                        }
                        if pattern.kind is SyntaxKind.Wildcard {
                            // FinishStatement drops the temporary; no local owns it.
                            schedule(work, LowerStep.Expression, region, initializer!)
                        } else if pattern.kind is SyntaxKind.PatternTuple {
                            schedule(work, LowerStep.FinishBinding, region, node)
                            schedule(work, LowerStep.Expression, region, initializer!)
                        } else {
                            let symbol = node.declared_symbol.parent!
                            if initializer == null {
                                if !ir_owning_binding(symbol, function) {
                                    ir_define_storage(region, symbol, owners)?
                                }
                            } else if ir_owning_binding(symbol, function) {
                                let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, node)
                                ir_operand(store, symbol.ir_users.first!)?
                                work.push(LowerTask { step: LowerStep.FinishStore, region: region,
                                    syntax: node, consumer: store, parameter: null, depth: 0u64 })
                                schedule(work, LowerStep.Expression, region, initializer!)
                            } else {
                                schedule(work, LowerStep.FinishBinding, region, node)
                                let step = if ir_borrowed_storage(symbol) { LowerStep.Address } else { LowerStep.Expression }
                                schedule(work, step, region, initializer!)
                            }
                        }
                    }
                    Assignment => {
                        schedule(work, LowerStep.BeginStore, region, node)
                        schedule(work, LowerStep.Address, region, node)
                    }
                    While => {
                        let loop = IrNode(function, IrKind.While, IrRole.None, IrResult.None, null, node)
                        ir_append(region, loop)?
                        let first: SyntaxNode = node.children.first!
                        let prefixed = first.kind is SyntaxKind.Block
                        let test: SyntaxNode = if prefixed { first.parent.next! } else { first }
                        let loop_body = test.parent.next
                        let contents: SyntaxNode = if loop_body == null { node } else { loop_body! }
                        let condition = IrNode(function, IrKind.Region, IrRole.Condition, IrResult.None, null, test)
                        let iteration = IrNode(function, IrKind.Region, IrRole.Body, IrResult.None, null, contents)
                        ir_append(loop, condition)?
                        ir_append(loop, iteration)?
                        schedule_exit(work, LowerStep.FinishLoop, iteration, contents, loop_depth)
                        loop_depth = len(owners)
                        if loop_body != null {
                            schedule(work, LowerStep.Block, iteration, contents)
                        }
                        schedule(work, LowerStep.Condition, condition, test)
                        schedule(work, LowerStep.Expression, condition, test)
                        if prefixed {
                            schedule_statements(work, condition, first)
                        }
                    }
                    default => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Unknown checked statement")) }
                }
            }
            FinishBinding => {
                let pattern: SyntaxNode = node.children.first!
                if pattern.kind is SyntaxKind.PatternTuple {
                    ir_pattern(region, pattern, value!, owners)?
                } else {
                    let symbol = node.declared_symbol.parent!
                    ir_define_storage(region, symbol, owners)?
                    if ir_borrowed_storage(symbol) {
                        ir_operand(symbol.ir_users.first!, value!)?
                    } else {
                        let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, node)
                        ir_operand(store, symbol.ir_users.first!)?
                        ir_wrap(region, symbol.semantic_type!, value, owners)?
                        ir_value_input(region, store, value!, symbol.semantic_type!)?
                        ir_append(region, store)?
                    }
                }
            }
            BeginStore => {
                // An index is fixed now. A field keeps its saved receiver, not a pointer.
                let exchange = node.kind is SyntaxKind.Call
                var target: SyntaxNode = node.children.first!
                if exchange {
                    target = semantic_unwrap(target.parent.next!)
                }
                let address: IrNode = value!
                let result = if exchange { IrResult.Value } else { IrResult.None }
                let output: SemanticType? = if exchange { address.semantic_type.parent } else { null }
                let store = IrNode(function, IrKind.Store, IrRole.None, result, output, node)
                ir_destination(region, store, address, target)?
                work.push(LowerTask { step: LowerStep.FinishStore, region: region,
                    syntax: node, consumer: store, parameter: null, depth: 0u64 })
                let rhs: SyntaxNode = node.children.last!
                if !exchange && !semantic_text(source, node, "=") {
                    ir_load(region, target, address)?
                    let combined = IrNode(function, IrKind.Binary, IrRole.None,
                        IrResult.Value, address.semantic_type.parent, node)
                    combined.operation = ir_operator(source, node)
                    ir_operand(combined, region.children.last!)?
                    work.push(LowerTask { step: LowerStep.Input, region: region,
                        syntax: rhs, consumer: combined, parameter: null, depth: 0u64 })
                }
                schedule(work, LowerStep.Expression, region, rhs)
            }
            FinishStore => {
                ir_finish_store(region, node, task.consumer!, value, owners)?
            }
            Fallthrough => {
                value = null
                let step = if region == body { LowerStep.ReturnValue } else { LowerStep.YieldValue }
                schedule_exit(work, step, region, node, task.depth)
            }
            Preserve => {
                let captured: IrNode = value!
                let assertion = IrNode(function, IrKind.Preserve, IrRole.None,
                    IrResult.Value, captured.semantic_type.parent, node)
                ir_operand(assertion, captured)?
                ir_append(region, assertion)?
                // This is a restoration obligation, never a counted owner.
                owners.push(assertion)
                value = null
            }
            Propagate => {
                ir_propagate(region, node, declaration, owners, value)?
            }
            ReturnValue => {
                if value == null && !(declaration.semantic_type!.kind is ScalarKind.Unit) {
                    ir_empty_success(region, node, declaration.semantic_type!, owners, value)?
                }
                ir_return_value(region, node, declaration, owners, value)?
            }
            Restore => { owners.truncate(task.depth) }
            Condition => {
                // Keep condition holders through the body only on the true path.
                if len(owners) > loop_depth {
                    let guard = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, boolean, node)
                    guard.attach_branch(region, value!, node)?
                    let yes = guard.children.first!
                    let no = guard.children.last!
                    ir_end(yes, node, IrKind.Yield, value, boolean)?
                    ir_cleanup(no, owners, loop_depth, null)?
                    ir_end(no, node, IrKind.Yield, value, boolean)?
                    value = guard
                }
                ir_end(region, node, IrKind.Yield, value, boolean)?
            }
            FinishLoop => {
                // An omitted body always reaches the backedge on a true test.
                if node.kind is SyntaxKind.While || node.semantic_continues {
                    ir_cleanup(region, owners, loop_depth, null)?
                }
                owners.truncate(loop_depth)
                loop_depth = task.depth
            }
            YieldValue => {
                let parent: IrNode = region.parent.parent!
                let expected = parent.semantic_type.parent!
                ir_wrap(region, expected, value, owners)?
                ir_yield(region, node, value, expected, owners, task.depth)?
            }
            FinishResult => {
                // A borrowed arm tail needs an independent snapshot before its
                // backing locals disappear. Call results are already secure.
                if node.kind is SyntaxKind.Block && value!.result is Address {
                    ir_stage_copy(region, value!, node, owners)?
                    value = region.children.last!
                }
                if node.kind is SyntaxKind.Block {
                    ir_protect(region, value, owners)?
                }
                // Exclude the result from the suffix to release. If nothing
                // else was added, the stack is already in its final state.
                let owned = value!.is_owner()
                var end = len(owners)
                if owned {
                    if end <= task.depth || owners[end - 1u64] != value {
                        return Result<unit>.Err(Status.error(StatusCode.Internal, "Expected result atop owner stack"))
                    }
                    end -= 1u64
                }
                if end != task.depth {
                    if owned {
                        owners.truncate(end)
                    }
                    ir_cleanup(region, owners, task.depth, null)?
                    owners.truncate(task.depth)
                    if owned {
                        owners.push(value!)
                    }
                }
            }
            ResultValue => {
                // An exit inside an arm must not clean a not-yet-produced result.
                value = task.consumer!
                if value!.is_owner() {
                    owners.push(value!)
                }
            }
            MatchStart => {
                // The subject snapshot remains in the existing owner stack while
                // every arm is lowered. Each branch cleans only its own suffix.
                let subject_syntax: SyntaxNode = node.children.first!
                if value!.result is Address {
                    ir_pattern_value(region, subject_syntax, value!, owners)?
                    value = region.children.last!
                }
                ir_protect(region, value, owners)?
                // A statement match keeps its subject in the enclosing block.
                // Leave other evaluation temporaries above the statement boundary.
                if len(work) != 0u64 && value!.is_owner() {
                    var finish = work[len(work) - 1u64]
                    finish.keep_match_subject(node, value!, owners)
                }
                let first: SyntaxNode = subject_syntax.parent.next!
                work.push(LowerTask { step: LowerStep.MatchArm, region: region,
                    syntax: first, consumer: value, parameter: null, depth: len(owners) })
            }
            MatchArm => {
                let subject = task.consumer!
                let arm_block: SyntaxNode = node.children.last!
                let next: SyntaxNode? = node.parent.next
                if next == null {
                    // Coverage proved that the last arm accepts every remaining
                    // subject. Only the selected arm installs its bindings.
                    work.push(LowerTask { step: LowerStep.InlineBlock, region: region,
                        syntax: arm_block, consumer: subject, parameter: null, depth: 0u64 })
                } else {
                    let patterns: SyntaxNode = node.children.first!
                    let first: SyntaxNode = patterns.children.first!
                    ir_match_test(region, first, subject, owners, boolean, true)?
                    work.push(LowerTask { step: LowerStep.MatchBranch, region: region,
                        syntax: node, consumer: subject, parameter: null, depth: len(owners) })
                    let guard: SyntaxNode = patterns.parent.next!
                    if guard.kind is SyntaxKind.Guard {
                        // Empty holders dominate both exits. Only the winning tag
                        // path fills them and evaluates the guard, once per arm.
                        let matched = region.children.last!
                        ir_match_slots(region, node, owners)?
                        let gate = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, boolean, guard)
                        gate.attach_branch(region, matched, guard)?
                        let hit = gate.children.first!
                        let miss = gate.children.last!
                        ir_end(miss, guard, IrKind.Yield, matched, boolean)?
                        schedule_exit(work, LowerStep.YieldValue, hit, guard, len(owners))
                        ir_match_bind(hit, node, subject, owners, boolean, unit_type, false)?
                        schedule(work, LowerStep.Expression, hit, guard.children.first!)
                    }
                }
            }
            MatchBranch => {
                let subject = task.consumer!
                let arm_block: SyntaxNode = node.children.last!
                let next: SyntaxNode? = node.parent.next
                let accepted = region.children.last!
                let choice = IrNode(function, IrKind.If, IrRole.None,
                    IrResult.Value, node.fact!.semantic_type, node)
                choice.attach_branch(region, accepted, arm_block)?
                let yes = choice.children.first!
                let no = choice.children.last!
                work.push(LowerTask { step: LowerStep.ResultValue, region: region,
                    syntax: node, consumer: choice, parameter: null, depth: 0u64 })
                let exit = if next!.semantic_continues { LowerStep.YieldValue } else { LowerStep.Restore }
                // Emit the rejected path's cleanup before the body pops these
                // slots from the lowering stack. The next arm starts below them.
                ir_cleanup(no, owners, task.depth, null)?
                schedule_exit(work, exit, no, next!, task.depth)
                work.push(LowerTask { step: LowerStep.MatchArm, region: no,
                    syntax: next!, consumer: subject, parameter: null, depth: task.depth })
                work.push(LowerTask { step: LowerStep.Block, region: yes,
                    syntax: arm_block, consumer: subject, parameter: null, depth: task.depth })
            }
            Choice => {
                let left: IrNode = value!
                var result_type = unit_type
                if node.fact != null {
                    result_type = node.fact!.semantic_type
                }
                let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, result_type, node)
                choice.attach_branch(region, left, node)?
                let yes = choice.children.first!
                let no = choice.children.last!
                work.push(LowerTask { step: LowerStep.ResultValue, region: region,
                    syntax: node, consumer: choice, parameter: null, depth: 0u64 })
                let first: SyntaxNode = node.children.first!
                let second: SyntaxNode = first.parent.next!
                if node.kind is SyntaxKind.Binary {
                    let conjunction = semantic_text(source, node, "&&")
                    let skipped = if conjunction { no } else { yes }
                    let evaluated = if conjunction { yes } else { no }
                    ir_end(skipped, node, IrKind.Yield, left, boolean)?
                    schedule_exit(work, LowerStep.YieldValue, evaluated, second, len(owners))
                    schedule(work, LowerStep.Expression, evaluated, second)
                } else {
                    let alternative = second.parent.next
                    if alternative == null {
                        ir_end(no, node, IrKind.Yield, null, unit_type)?
                    } else if alternative!.kind is SyntaxKind.If {
                        let exit = if alternative!.semantic_continues { LowerStep.YieldValue } else { LowerStep.Restore }
                        schedule_exit(work, exit, no, alternative!, len(owners))
                        schedule(work, LowerStep.Expression, no, alternative!)
                    } else {
                        schedule(work, LowerStep.Block, no, alternative!)
                    }
                    schedule(work, LowerStep.Block, yes, second)
                }
            }
            FieldReceiver => {
                // Field access borrows the handle, even inside its final hook.
                let symbol = node.binding.child!.symbol.parent!
                ir_load(region, node, symbol.ir_users.first!)?
                value = region.children.last!
            }
            SelectInline => {
                // Address the enclosing temporary before projecting. The field
                // borrows its storage; cleanup still belongs to the whole value.
                ir_argument_address(region, node, value)?
                let tuple = value!.semantic_type.parent!
                if tuple.kind is Struct {
                    let field = node.binding.child!.symbol.parent!
                    ir_select_struct(region, node, value!, field)?
                    value = region.children.last!
                } else {
                    let index = semantic_tuple_index(source, node, tuple.components.get_length())
                    ir_select_tuple(region, node, value!, index)?
                    value = region.children.last!
                }
            }
            SelectField => {
                let field = node.binding.child!.symbol.parent!
                let selection = IrNode(function, IrKind.SelectField, IrRole.None,
                    IrResult.Place, field.semantic_type, node)
                ir_select(selection, field)?
                ir_operand(selection, value!)?
                ir_append(region, selection)?
                value = selection
            }
            FieldAddress => {
                let address = IrNode(function, IrKind.AddressOf, IrRole.None,
                    IrResult.Address, node.fact!.semantic_type, node)
                ir_operand(address, value!)?
                ir_append(region, address)?
                value = address
            }
            Address => {
                ir_lower_address(function, source, region, node, work, value)?
            }
            Receiver => {
                // The Member's name is metadata. Its sibling is the argument.
                let method: IrNode = task.consumer!
                let member: SyntaxNode = node.children.first!
                ir_destination(region, method, value!, member.children.first!)?
                schedule_input(work, region, node.children.last!, method, null, 0u64)
            }
            LoadSelection => {
                ir_read(region, node, value!, owners)?
                value = region.children.last!
            }
            Expression => {
                if node.formatting.child == null {
                    ir_lower_expression(function, source, region, node, work, owners, value)?
                } else {
                    schedule_exit(work, LowerStep.FinishResult, region, node, len(owners))
                    if node.kind is SyntaxKind.Call {
                        schedule(work, LowerStep.Capture, region, node)
                        schedule(work, LowerStep.Expression, region, node.children.last!)
                    } else {
                        schedule_exit(work, LowerStep.Assemble, region, node, len(captures))
                        schedule_next_field(work, region, node.children.first)
                    }
                }
            }
            Capture => {
                if node.kind is SyntaxKind.Call {
                    ir_display_call(region, node, captures, owners, value)?
                } else {
                    if value!.result is Address {
                        ir_stage_copy(region, value!, node, owners)?
                        value = region.children.last!
                    }
                    captures.push(value!)
                    ir_capture_display(region, node, value!, captures, owners)?
                    schedule_next_field(work, region, node.parent.next)
                }
            }
            Assemble => {
                ir_assemble(source, region, node, captures, task.depth, owners, value)?
            }
            BeginDefaults => {
                caller_source = source
                source = task.parameter!.declaring_source.parent!
            }
            DefaultInput => {
                if task.consumer == null {
                    schedule_producer_input(work, region, task.parameter!, node, owners)?
                } else {
                    ir_call_input(region, task.consumer!, node, task.parameter!, value, owners)?
                }
            }
            FinishDefaults => {
                source = caller_source!
                caller_source = null
                if task.consumer != null {
                    let call = task.consumer!
                    ir_arrange_arguments(call, node, task.depth)?
                    ir_finish_operation(region, call, owners, value)?
                }
            }
            Input => {
                let consumer: IrNode = task.consumer!
                var formal = task.parameter
                if consumer.kind is UnwrapNullable && ir_counted(value!.semantic_type.parent!) && value!.is_owner() {
                    ir_move(region, value!, node)?
                    value = region.children.last!
                }
                if consumer.kind is IrKind.Call || consumer.kind is IrKind.Spawn {
                    let parameter: SemanticSymbol = formal!
                    let actual: SyntaxNode = if node.kind is NamedArgument { node.children.first! } else { node }
                    ir_call_input(region, consumer, actual, parameter, value, owners)?
                    formal = parameter.parameter_function.next
                } else if (consumer.kind is NewStruct || consumer.kind is NewTuple ||
                    consumer.kind is EnumValue || consumer.kind is NewArray || consumer.kind is ArrayPush) {
                    ir_component_input(region, consumer, node, task.depth, value, owners)?
                } else {
                    ir_operand(consumer, value!)?
                }
                // Cast types and tag-test names are syntax, not runtime operands.
                let next = node.parent.next
                if next != null && !(consumer.kind is IrKind.Convert || consumer.kind is IrKind.EnumIs) {
                    schedule_input(work, region, next!, consumer, formal, task.depth + 1u64)
                } else {
                    ir_finish_inputs(work, region, consumer, owners, value)?
                }
            }
        }
    }
    return Result<unit>.Ok(())
}

// Both an empty list and the last written input arrive here. The receiver,
// if present, already contributes one formal and one operand.
func ir_finish_inputs(var work: [LowerTask], region: IrNode, operation: IrNode,
    var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    if operation.kind is IrKind.Call || operation.kind is IrKind.Spawn {
        let target = operation.symbol.parent!
        let count = target.parameters.get_count() as u64
        let written = operation.operands.get_count()
        let site: SyntaxNode = operation.origin!
        let last: SyntaxNode = site.children.last!
        if written < count {
            return schedule_defaults(work, region, operation, target, last, count - written)
        }
        if last.kind is NamedArgument {
            ir_arrange_arguments(operation, last, 0u64)?
        }
    }
    return ir_finish_operation(region, operation, owners, value)
}

// The stack runs backwards. Push the missing tail from the last parameter
// toward the positional prefix. A label marks its destination only until
// scheduling ends; no expression runs with marks installed.
func schedule_defaults(var work: [LowerTask], region: IrNode, call: IrNode?,
    destination: SemanticSymbol, last: SyntaxNode, missing: u64) -> Result<unit> {
    let target = semantic_authority(destination)
    let declaration: SyntaxNode = target.declaration.first!
    var part: SyntaxNode? = declaration.children.first
    while part != null && !(part!.kind is SyntaxKind.Parameters) {
        let child: SyntaxNode = part!
        part = child.parent.next
    }
    let parameters: SyntaxNode = part!
    work.push(LowerTask { step: LowerStep.FinishDefaults, region: region,
        syntax: last, consumer: call, parameter: null, depth: missing })
    var current: SyntaxNode? = last
    var tail = missing
    while current != null && current!.kind is NamedArgument {
        let label: SyntaxNode = current!
        let formal = label.binding.child!.symbol.parent!
        formal.saved_argument_origin = label
        tail += 1u64
        current = label.parent.previous
    }
    var contract: SyntaxNode? = parameters.children.last
    while tail != 0u64 {
        let parameter: SyntaxNode = contract!
        let name = parameter.declared_symbol.parent!.name
        let formal = target.function_scope.child!.symbols.get(name)!
        if formal.saved_argument_origin == null {
            let expression: SyntaxNode = parameter.children.last!
            if call == null {
                // The declaration supplies the expression, the loop owns the slot.
                let local = destination.function_scope.child!.symbols.get(name)!
                work.push(LowerTask { step: LowerStep.DefaultInput, region: region,
                    syntax: expression, consumer: null, parameter: local, depth: 0u64 })
            } else {
                work.push(LowerTask { step: LowerStep.DefaultInput, region: region,
                    syntax: expression, consumer: call, parameter: formal, depth: 0u64 })
                schedule_actual(work, region, expression, formal)
            }
        } else {
            formal.saved_argument_origin = null
        }
        contract = parameter.parent.previous
        tail -= 1u64
    }
    work.push(LowerTask { step: LowerStep.BeginDefaults, region: region,
        syntax: last, consumer: call, parameter: target, depth: 0u64 })
    return Result<unit>.Ok(())
}

// Appended defaults are in declaration order. Step over them to reach
// the named suffix, then pair them with the holes left by the labels.
func ir_arrange_arguments(call: IrNode, last: SyntaxNode, missing: u64) -> Result<unit> {
    var current: SyntaxNode? = last
    var cursor = call.operands.last
    var defaults: IrOperand? = null
    var prefix = call.operands.get_count() - missing
    var remaining = missing
    while remaining != 0u64 {
        let slot: IrOperand = cursor!
        defaults = slot
        cursor = slot.consumer.previous
        remaining -= 1u64
    }
    while current != null && current!.kind is NamedArgument {
        let label: SyntaxNode = current!
        let formal = label.binding.child!.symbol.parent!
        let slot: IrOperand = cursor!
        slot.definition.parent!.supplied_fields.prepend(formal)
        formal.saved_argument_origin = slot.origin
        current = label.parent.previous
        cursor = slot.consumer.previous
        prefix -= 1u64
    }
    if missing != 0u64 {
        for formal in call.symbol.parent!.parameters() {
            if prefix != 0u64 {
                prefix -= 1u64
            } else if formal.saved_input.parent == null {
                let slot: IrOperand = defaults!
                slot.definition.parent!.supplied_fields.prepend(formal)
                formal.saved_argument_origin = slot.origin
                defaults = slot.consumer.next
            }
        }
    }
    // Preserve both definitions and address origins across swaps.
    // A failed redirect stops writes, but never stops unlinking.
    var result = Result<unit>.Ok(())
    cursor = call.operands.first
    for formal in call.symbol.parent!.parameters() {
        let slot: IrOperand = cursor!
        let saved: IrNode? = formal.saved_input.parent
        if saved != null {
            if result is Ok {
                result = ir_redirect(slot, saved!)
                if result is Ok {
                    slot.origin = formal.saved_argument_origin
                }
            }
            formal.saved_argument_origin = null
            saved!.supplied_fields.remove(formal)
        }
        cursor = slot.consumer.next
    }
    return result
}

// The evaluations and conversions already ran in written order. Only now
// associate fields with saved definitions: nested constructions are finished.
func ir_arrange_fields(region: IrNode, record: IrNode, var owners: [IrNode]) -> Result<unit> {
    let syntax: SyntaxNode = record.origin!
    let name: SyntaxNode = syntax.children.first!
    var current = name.parent.next
    var cursor = record.operands.first
    var position = 0u64
    while current != null {
        let input: SyntaxNode = current!
        let field = ir_struct_field(record, input, position)
        position += 1u64
        let slot: IrOperand = cursor!
        let saved: IrNode = slot.definition.parent!
        saved.supplied_fields.prepend(field)
        current = input.parent.next
        cursor = slot.consumer.next
    }
    let owner = record.semantic_type.parent!.class_symbol.child!
    let members = owner.member_scope.child!
    var result = ir_fill_defaults(region, record, members, owners)
    // A redirect can overwrite a later source. Use each saved definition
    // once, and keep clearing links even after the first failure.
    cursor = record.operands.first
    for field in members.fields() {
        let saved: IrNode? = field.saved_input.parent
        if result is Ok {
            let slot: IrOperand = cursor!
            result = ir_redirect(slot, saved!)
            cursor = slot.consumer.next
        }
        if saved != null {
            saved!.supplied_fields.remove(field)
        }
    }
    return result
}

func ir_fill_defaults(region: IrNode, record: IrNode, members: SemanticScope,
    var owners: [IrNode]) -> Result<unit> {
    // All explicit inputs are saved. Fill the holes in declaration order
    // before redirecting any slots or moving any earlier owners.
    for field in members.fields() {
        if field.saved_input.parent == null {
            let call = IrNode(region.function.parent!, IrKind.CallInitializer,
                IrRole.None, IrResult.Value, field.semantic_type, record.origin)
            ir_select(call, field)?
            ir_complete(region, call, owners)?
            ir_operand(record, call)?
            call.supplied_fields.prepend(field)
        }
    }
    return Result<unit>.Ok(())
}

// Only aggregate construction consumes the saved inputs. Calls observe them.
func ir_complete_aggregate(region: IrNode, consumer: IrNode, var owners: [IrNode]) -> Result<unit> {
    for slot in consumer.operands() {
        let holder: IrNode = slot.definition.parent!
        if semantic_owned_contents(holder.semantic_type.parent!) {
            ir_move(region, holder, holder.origin!)?
            ir_redirect(slot, region.children.last!)?
        }
    }
    return ir_complete(region, consumer, owners)
}

// Both empty and nonempty argument lists finish here. Only a
// constructor receives a still-detached allocation as its first operand.
func ir_finish_operation(region: IrNode, operation: IrNode, var owners: [IrNode],
    var value: IrNode?) -> Result<unit> {
    // A queued call consumes prepared inputs only after every default succeeds.
    if operation.kind is Spawn {
        value = null
        return ir_complete_aggregate(region, operation, owners)
    }
    if operation.kind is NewStruct {
        ir_arrange_fields(region, operation, owners)?
    }
    if operation.kind is Call && operation.operands.first != null {
        let first: IrNode = operation.operands.first!.definition.parent!
        if first.kind is NewObject && first.parent.parent == null {
            ir_complete(region, first, owners)?
            ir_append(region, operation)?
            value = first
            return Result<unit>.Ok(())
        }
    }
    // Until every input and default succeeds, an early exit must still
    // clean the evaluated holders in the caller. Calls only borrow them.
    if (operation.kind is NewStruct || operation.kind is NewTuple || operation.kind is EnumValue ||
        operation.kind is UnionValue || (operation.kind is NewArray &&
        semantic_owned_contents(operation.semantic_type.parent!.element.parent!))) {
        ir_complete_aggregate(region, operation, owners)?
    } else {
        ir_complete(region, operation, owners)?
    }
    value = operation
    return Result<unit>.Ok(())
}

// Move before cleaning this branch. An empty moved holder is safe to drop.
func ir_yield(region: IrNode, node: SyntaxNode, input: IrNode?, expected: SemanticType,
    var owners: [IrNode], depth: u64) -> Result<unit> {
    var value = input
    if semantic_owned_contents(expected) {
        ir_protect(region, value, owners)?
        if value!.result is Address {
            ir_stage_copy(region, value!, node, owners)?
            value = region.children.last!
        }
        ir_move(region, value!, node)?
        value = region.children.last!
    }
    ir_cleanup(region, owners, depth, null)?
    owners.truncate(depth)
    return ir_end(region, node, IrKind.Yield, value, expected)
}

func ir_end(region: IrNode, origin: SyntaxNode, kind: IrKind, value: IrNode?,
    expected: SemanticType) -> Result<unit> {
    let function = region.function.parent!
    let end = IrNode(function, kind, IrRole.None, IrResult.None, null, origin)
    if expected.kind is Unit && (value == null || value!.semantic_type.parent != expected) {
        // A statement arm executes its last expression but yields unit.
        let empty = IrNode(function, IrKind.Constant, IrRole.None, IrResult.Value, expected, origin)
        ir_append(region, empty)?
        ir_operand(end, empty)?
    } else {
        ir_value_input(region, end, value!, expected)?
    }
    return ir_append(region, end)
}

// Bare return and function fallthrough share the ordinary outgoing Move.
func ir_empty_success(region: IrNode, origin: SyntaxNode, expected: SemanticType,
        var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let function = region.function.parent!
    let success = semantic_result_value(expected)
    if success != null {
        // Unit uniquely selects Ok in the ordinary enum injection that follows.
        let empty = IrNode(function, IrKind.Constant, IrRole.None, IrResult.Value, success!, origin)
        ir_append(region, empty)?
        value = empty
        return Result<unit>.Ok(())
    }
    let owner = expected.class_symbol.child!
    let field = owner.member_scope.child!.fields.get_at(0u64)
    let handle = IrNode(function, IrKind.NullHandle, IrRole.None, IrResult.Value, field.semantic_type!, origin)
    ir_complete(region, handle, owners)?
    // Even a null counted handle is an owning input to the record.
    let record = IrNode(function, IrKind.NewStruct, IrRole.None, IrResult.Value, expected, origin)
    ir_operand(record, handle)?
    // Already in physical order: there is no source initializer to arrange.
    ir_complete_aggregate(region, record, owners)?
    value = record
    return Result<unit>.Ok(())
}

// Secure the outgoing owner before releasing anything it could depend on.
func ir_return_value(region: IrNode, node: SyntaxNode, declaration: SemanticSymbol,
        var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let expected = declaration.semantic_type!
    ir_wrap(region, expected, value, owners)?
    if semantic_owned_contents(expected) {
        ir_protect(region, value, owners)?
        if declaration.kind is Field && value!.result is Address {
            ir_stage_copy(region, value!, node, owners)?
            value = region.children.last!
        }
        ir_move(region, value!, node)?
        value = region.children.last!
    }
    ir_cleanup(region, owners, 0u64, node)?
    ir_end(region, node, IrKind.Return, value, expected)?
    return Result<unit>.Ok(())
}

// Variant names are contractual; payload names are not.
func ir_result_variant(selected: SemanticType, name: Sym) -> SemanticSymbol {
    let owner = selected.class_symbol.child!
    return owner.member_scope.child!.symbols.get(name)!
}

func ir_result_payload(region: IrNode, origin: SyntaxNode, subject: IrNode,
        variant: SemanticSymbol, var owners: [IrNode]) -> Result<unit> {
    let field = variant.member_scope.child!.fields.get_at(0u64)
    let payload = IrNode(region.function.parent!, IrKind.EnumPayload,
        IrRole.None, IrResult.Value, field.semantic_type, origin)
    ir_select(payload, field)?
    ir_operand(payload, subject)?
    return ir_complete(region, payload, owners)
}

// The operand is already evaluated. Only the successful edge rejoins.
func ir_propagate(region: IrNode, node: SyntaxNode, declaration: SemanticSymbol,
        var owners: [IrNode], var value: IrNode?) -> Result<unit> {
    let function = region.function.parent!
    let subject: IrNode = value!
    let actual = subject.semantic_type.parent!
    let selected = node.fact!.semantic_type
    let boolean = canonical_type(actual.table.parent!, ScalarKind.Bool)
    let status = semantic_status(actual)
    if status {
        let owner = actual.class_symbol.child!
        let field = owner.member_scope.child!.fields.get_at(0u64)
        let address = IrNode(function, IrKind.SelectStruct, IrRole.None, IrResult.Address, field.semantic_type, node)
        ir_select(address, field)?
        ir_operand(address, subject)?
        ir_append(region, address)?
        // No intervening operation can release the handle before comparison.
        ir_load(region, node, address)?
        ir_absence(region, node, region.children.last!, boolean)?
    } else {
        let test = IrNode(function, IrKind.EnumIs, IrRole.None, IrResult.Value, boolean, node)
        ir_select(test, ir_result_variant(actual, std.sym("Ok")))?
        ir_operand(test, subject)?
        ir_append(region, test)?
    }
    let condition = region.children.last!
    let depth = len(owners)
    let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, selected, node)
    choice.attach_branch(region, condition, node)?
    let success = choice.children.first!
    let failure = choice.children.last!
    if status {
        let unit_value = IrNode(function, IrKind.Constant, IrRole.None, IrResult.Value, selected, node)
        ir_append(success, unit_value)?
    } else {
        ir_result_payload(success, node, subject, condition.symbol.parent!, owners)?
    }
    ir_yield(success, node, success.children.last, selected, owners, depth)?
    if !status {
        ir_result_payload(failure, node, subject, ir_result_variant(actual, std.sym("Err")), owners)?
        value = failure.children.last
    } else if subject.kind is Call {
        // Only the failure edge consumes this fresh result, and it never rejoins.
        value = subject
    } else {
        ir_stage_copy(failure, subject, node, owners)?
        value = failure.children.last
    }
    let expected = declaration.semantic_type!
    if !semantic_status(expected) {
        // Result<Status> has two compatible variants. Failure always selects Err.
        ir_inject_variant(failure, expected, ir_result_variant(expected, std.sym("Err")), node, value, owners)?
    }
    ir_return_value(failure, node, declaration, owners, value)?
    owners.truncate(depth)
    if choice.is_owner() {
        owners.push(choice)
    }
    value = choice
    return Result<unit>.Ok(())
}
