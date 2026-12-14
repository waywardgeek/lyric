package compiler
import "common"

// Only the defining Local or Borrow selects a local/parameter symbol. Loads
// and stores instead use that definition as an operand. Thus ir_users gives
// lowering the address directly without a second symbol-to-storage index.
func ir_define_storage(region: IrNode, symbol: SemanticSymbol, var owners: [IrNode]) -> Result<unit> {
    if symbol.ir_users.get_first() != null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Duplicate IR storage definition"))
    }
    var kind = IrKind.Local
    if ir_borrowed_storage(symbol) {
        kind = IrKind.Borrow
    }
    let storage = IrNode(region.function.get_parent()!, kind, IrRole.None,
        IrResult.Address, symbol.semantic_type, symbol.declaration.get_child())
    ir_select(storage, symbol)?
    return ir_complete(region, storage, owners)
}

func ir_declare_body(program: IrProgram, node: SyntaxNode) -> Result<unit> {
    let symbol = node.declared_symbol.get_parent()!
    ir_function(program, symbol)?
    let function: IrFunction = symbol.ir_body.get_child()!
    let body = IrNode(function, IrKind.Region, IrRole.Body, IrResult.None, null, node)
    return ir_body(function, body)
}

// Establish every body before lowering any expression. Source order comes
// from syntax, not the reverse order of the source's body owners.
func ir_declare_bodies(program: IrProgram) -> Result<unit> {
    let compilation = program.analysis.get_parent()!.compilation.get_parent()!
    var current: SourceFile? = compilation.source_files.get_first()
    while current != null {
        let source = current!
        var declaration: SyntaxNode? = source.syntax_root!.children.get_first()
        while declaration != null {
            let node: SyntaxNode = declaration!
            declaration = node.parent.get_next()
            if (node.kind is SyntaxKind.Function && node.declared_symbol.get_parent() != null &&
                node.declared_symbol.get_parent()!.kind is SymbolKind.Function) {
                ir_declare_body(program, node)?
            } else if node.kind is SyntaxKind.Class || node.kind is SyntaxKind.Struct {
                if node.kind is SyntaxKind.Class {
                    ir_declare_body(program, node)?
                }
                var member: SyntaxNode? = node.children.get_first()
                while member != null {
                    let part: SyntaxNode = member!
                    if (part.kind is SyntaxKind.Function || (part.kind is SyntaxKind.Field &&
                        part.declared_symbol.get_parent()!.function_scope.get_child() != null)) {
                        ir_declare_body(program, part)?
                    }
                    member = part.parent.get_next()
                }
            }
        }
        current = source.sources.get_next()
    }
    var active = program.analysis.get_parent()!.applications.get_first()
    while active != null {
        let application = active!
        var entry = application.contributions.get_first()
        while entry != null {
            let method = entry!
            if method.kind is SymbolKind.Function {
                ir_declare_body(program, method.declaration.get_child()!)?
            }
            entry = method.application.get_next()
        }
        active = application.analysis.get_next()
    }
    var pending = program.analysis.get_parent()!.instances.get_first()
    while pending != null {
        let instance = pending!
        let function = instance.callable.get_child()!
        ir_declare_body(program, function.declaration.get_child()!)?
        pending = instance.discovery.get_next()
    }
    return Result<unit>.Ok(())
}

// One iterative traversal for statements and expressions. A child completes
// before the next task consumes its value. Earlier inputs already belong to
// their consumer. The function arena outlives this non-destructive walk.
enum LowerStep {
    Block, Statement, Expression, Address, Input, Choice, ResultValue, FinishResult, FinishBinding,
    Membership, BeginStore, Receiver, FieldReceiver, SelectField, SelectInline, FieldAddress, LoadSelection, FinishStore, FinishStatement, ReturnValue, YieldValue, Fallthrough, FinishLoop, Condition, Restore
}
struct LowerTask {
    step: LowerStep,
    region: IrNode,
    syntax: SyntaxNode,
    consumer: IrNode?,
    parameter: SemanticSymbol?,
    depth: u64,
}

func schedule(var work: [LowerTask], step: LowerStep, region: IrNode, syntax: SyntaxNode) {
    work.push(LowerTask { step: step, region: region, syntax: syntax,
        consumer: null, parameter: null, depth: 0u64 })
}

// The consumer decides whether to snapshot or forward an address. Keep the
// original argument for sibling navigation even when acquisition is grouped.
func schedule_input(var work: [LowerTask], region: IrNode, argument: SyntaxNode,
    consumer: IrNode, formal: SemanticSymbol?) {
    work.push(LowerTask { step: LowerStep.Input, region: region,
        syntax: argument, consumer: consumer, parameter: formal, depth: 0u64 })
    if consumer.kind is NewStruct {
        schedule(work, LowerStep.Expression, region, argument.children.get_first()!)
        return
    }
    schedule_actual(work, region, argument, formal)
}

func schedule_actual(var work: [LowerTask], region: IrNode, argument: SyntaxNode,
    formal: SemanticSymbol?) {
    let address = formal != null && (!(formal!.acquisition is Value) ||
        (formal!.semantic_type != null && (formal!.semantic_type!.kind is Tuple || formal!.semantic_type!.kind is Struct) && argument.fact!.category is Place))
    let step = if address { LowerStep.Address } else { LowerStep.Expression }
    schedule(work, step, region, argument)
}

// Save the receiver once. Direct assignment keeps the logical Place across
// the RHS; a borrow resolves it immediately, before later effects can move it.
func schedule_field(var work: [LowerTask], region: IrNode, member: SyntaxNode) {
    schedule(work, LowerStep.SelectField, region, member)
    // A label must not turn a borrowed field receiver into a counted copy.
    let receiver = semantic_receiver(member.children.get_first()!)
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
    var current = program.functions.get_first()
    while current != null {
        let function: IrFunction = current!
        let lowered = ir_lower_function(function, owners)
        owners.truncate(0u64)
        lowered?
        current = function.program.get_next()
    }
    return Result<unit>.Ok(())
}

// Publish a completed expression and register its cleanup together. A draft
// awaiting inputs has not executed and must not be cleaned on an earlier exit.
func ir_complete(region: IrNode, node: IrNode, var owners: [IrNode]) -> Result<unit> {
    ir_append(region, node)?
    if ir_owner(node) {
        owners.push(node)
    }
    return Result<unit>.Ok(())
}

// Snapshot a borrowed descriptor at evaluation time. Fresh owners are already
// independent. A later input can mutate the source or leave the region early.
func ir_stage_copy(region: IrNode, input: IrNode, origin: SyntaxNode, var owners: [IrNode]) -> Result<unit> {
    let snapshot = IrNode(region.function.get_parent()!, IrKind.Copy, IrRole.None,
        IrResult.Value, input.semantic_type.get_parent(), origin)
    ir_operand(snapshot, input)?
    return ir_complete(region, snapshot, owners)
}

// Retain a counted element before its temporary container can be cleaned.
func ir_read(region: IrNode, origin: SyntaxNode, address: IrNode, var owners: [IrNode]) -> Result<unit> {
    let selected = address.semantic_type.get_parent()!
    if !ir_counted(selected) || ir_participant_slot(address) {
        return ir_load(region, origin, address)
    }
    // A literal opposite a checked handle can only be null. No intervening
    // operation can release the selected object before the comparison.
    let parent = origin.parent.get_parent()
    if parent != null && parent!.kind is SyntaxKind.Binary {
        let first: SyntaxNode = parent!.children.get_first()!
        let last: SyntaxNode = parent!.children.get_last()!
        if first.kind is SyntaxKind.Literal || last.kind is SyntaxKind.Literal {
            return ir_load(region, origin, address)
        }
    }
    let retained = IrNode(region.function.get_parent()!, IrKind.Ref, IrRole.None, IrResult.Value, selected, origin)
    ir_operand(retained, address)?
    return ir_complete(region, retained, owners)
}

// Written selectors and pattern positions use the same logical ordinal.
// Selection fixes storage; the consumer decides whether to borrow or read.
func ir_select_tuple(region: IrNode, origin: SyntaxNode, receiver: IrNode, index: u64) -> Result<unit> {
    let tuple = receiver.semantic_type.get_parent()!
    let position = tuple.components.get_at(index)
    let selection = IrNode(region.function.get_parent()!, IrKind.SelectTuple, IrRole.None,
        IrResult.Address, position.target.get_parent(), origin)
    selection.literal = IrLiteral.Integer(false, index)
    ir_operand(selection, receiver)?
    return ir_append(region, selection)
}

// Named slots live in the enclosing block. Reserve them before recording
// the temporary cleanup depth, even if evaluation can exit the block early.
func ir_pattern_storage(region: IrNode, pattern: SyntaxNode, var owners: [IrNode]) -> Result<unit> {
    var child = pattern.children.get_first()
    while child != null {
        let part: SyntaxNode = child!
        if part.kind is SyntaxKind.PatternTuple {
            ir_pattern_storage(region, part, owners)?
        } else if part.kind is SyntaxKind.PatternName {
            ir_define_storage(region, part.declared_symbol.get_parent()!, owners)?
        }
        child = part.parent.get_next()
    }
    return Result<unit>.Ok(())
}

// A wildcard skips its destination, never the evaluation of the snapshot.
func ir_pattern(region: IrNode, pattern: SyntaxNode, snapshot: IrNode, var owners: [IrNode]) -> Result<unit> {
    let function = region.function.get_parent()!
    var child = pattern.children.get_first()
    var index = 0u64
    while child != null {
        let part: SyntaxNode = child!
        if !(part.kind is SyntaxKind.Wildcard) {
            ir_select_tuple(region, part, snapshot, index)?
            let selection: IrNode = region.children.get_last()!
            if part.kind is SyntaxKind.PatternTuple {
                ir_pattern(region, part, selection, owners)?
            } else {
                let symbol = part.declared_symbol.get_parent()!
                let selected = symbol.semantic_type!
                if semantic_aggregate(selected.kind) && semantic_owned_contents(selected) {
                    ir_stage_copy(region, selection, part, owners)?
                } else {
                    ir_read(region, part, selection, owners)?
                }
                if semantic_owned_contents(selected) {
                    ir_move(region, region.children.get_last()!, part)?
                }
                let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, part)
                ir_operand(store, symbol.ir_users.get_first()!)?
                ir_operand(store, region.children.get_last()!)?
                ir_append(region, store)?
            }
        }
        child = part.parent.get_next()
        index += 1
    }
    return Result<unit>.Ok(())
}

// Retain the already evaluated handle, not a second read of its old slot.
// For aggregate inputs this must precede evaluation of the next sibling.
func ir_protect(region: IrNode, var value: IrNode?, var owners: [IrNode]) -> Result<unit> {
    let input: IrNode = value!
    if ir_observation(input) && ir_counted(input.semantic_type.get_parent()!) {
        let retained = IrNode(region.function.get_parent()!, IrKind.Ref, IrRole.None,
            IrResult.Value, input.semantic_type.get_parent(), input.origin)
        ir_operand(retained, input)?
        ir_complete(region, retained, owners)?
        value = retained
    }
    return Result<unit>.Ok(())
}

// Convert the protected snapshot before any consuming move or scope cleanup.
func ir_wrap(region: IrNode, expected: SemanticType, var value: IrNode?,
    var owners: [IrNode]) -> Result<unit> {
    if !(expected.kind is Nullable) || value == null || value!.semantic_type.get_parent() == expected {
        return Result<unit>.Ok(())
    }
    let input: IrNode = value!
    let conversion = IrNode(region.function.get_parent()!, IrKind.WrapNullable,
        IrRole.None, IrResult.Value, expected, input.origin)
    if ir_counted(expected) && ir_owner(input) {
        ir_move(region, input, input.origin!)?
        value = region.children.get_last()!
    }
    ir_operand(conversion, value!)?
    ir_complete(region, conversion, owners)?
    value = conversion
    return Result<unit>.Ok(())
}

func ir_move(region: IrNode, holder: IrNode, origin: SyntaxNode) -> Result<unit> {
    let transfer = IrNode(region.function.get_parent()!, IrKind.Move, IrRole.None,
        IrResult.Value, holder.semantic_type.get_parent(), origin)
    ir_operand(transfer, holder)?
    return ir_append(region, transfer)
}

func ir_release_kind(t: SemanticType) -> IrKind {
    if t.kind is Tuple || t.kind is Struct { return IrKind.DropRecord }
    return if t.kind is Array { IrKind.FreeArray } else { IrKind.Unref }
}

func ir_cleanup(region: IrNode, const owners: [IrNode], depth: u64, exit_site: SyntaxNode?) -> Result<unit> {
    var cursor = len(owners)
    while cursor > depth {
        cursor = cursor - 1u64
        let holder: IrNode = owners[cursor]
        let kind = ir_release_kind(holder.semantic_type.get_parent()!)
        // An operation can keep a preparation local until function exit.
        // Its release runs at the exit, not at the declaration.
        var site = holder.origin
        if exit_site != null { site = exit_site }
        let release = IrNode(region.function.get_parent()!, kind, IrRole.None,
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
        selected = IrNode(region.function.get_parent()!, IrKind.Borrow, IrRole.None,
            IrResult.Address, address.semantic_type.get_parent(), site)
        ir_operand(selected, address)?
        ir_append(region, selected)?
    }
    ir_operand(consumer, selected)?
    let slot: IrOperand = consumer.operands.get_first()!
    slot.origin = site
    return Result<unit>.Ok(())
}

// The wrapper marks the slot destroying. Only the handle survives a hook:
// the hook can relocate every field buffer, even for its own class.
func ir_cleanup_call(body: IrNode, receiver: IrNode, method: SemanticSymbol,
    unit_type: SemanticType, origin: SyntaxNode) -> Result<unit> {
    let call = IrNode(body.function.get_parent()!, IrKind.Call, IrRole.None, IrResult.Value, unit_type, origin)
    ir_select(call, method)?
    ir_operand(call, receiver)?
    return ir_append(body, call)
}

func ir_destruction(body: IrNode, owner: SemanticSymbol, unit_type: SemanticType) -> Result<unit> {
    let function = body.function.get_parent()!
    let origin = owner.declaration.get_child()!
    let slot = IrNode(function, IrKind.Local, IrRole.None, IrResult.Address, owner.semantic_type, origin)
    ir_append(body, slot)?
    let receiver = IrNode(function, IrKind.Load, IrRole.None, IrResult.Value, owner.semantic_type, origin)
    ir_operand(receiver, slot)?
    ir_append(body, receiver)?
    let hook = owner.finalizer.get_child()
    if hook != null {
        ir_cleanup_call(body, receiver, hook!, unit_type, origin)?
    }
    // Detach from all parents before draining any children, even when
    // both endpoints of a binding use this same concrete class.
    var detach = true
    while true {
        var current = owner.roles.get_first()
        while current != null {
            let endpoint = current!
            if (endpoint.role is ParticipantRole.Child) == detach {
                let fragment = semantic_fragment(endpoint)
                if fragment != null {
                    ir_cleanup_call(body, receiver, fragment!, unit_type, origin)?
                }
            }
            current = endpoint.concrete.get_next()
        }
        if !detach {
            break
        }
        detach = false
    }
    let members = owner.member_scope.get_child()!
    var index = members.fields.get_length()
    while index != 0u64 {
        index -= 1u64
        let field = members.fields.get_at(index)
        // The attachment owns one reference, not one per structural link.
        if !semantic_managed_handle(field) && semantic_owned_contents(field.semantic_type!) {
            let node = field.declaration.get_child()!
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

func ir_lower_function(function: IrFunction, var owners: [IrNode]) -> Result<unit> {
    let declaration = function.declaration.get_parent()!
    let source = declaration.declaring_source.get_parent()!
    let table = source.sources.get_parent()!.types.get_parent()!
    let unit_type = canonical_type(table, ScalarKind.Unit)
    let boolean = canonical_type(table, ScalarKind.Bool)
    let body: IrNode = function.body.get_child()!
    if declaration.kind is Class {
        return ir_destruction(body, declaration, unit_type)
    }
    var entry_parameter: SemanticSymbol? = declaration.parameters.get_first()
    while entry_parameter != null {
        let formal = entry_parameter!
        ir_define_storage(body, formal, owners)?
        entry_parameter = formal.parameter_function.get_next()
    }
    let block = semantic_body(declaration)
    var work: [LowerTask] = []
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
                ir_operand(account, child.ir_users.get_first()!)?
                ir_append(region, account)?
            }
            Block => {
                // Only a continuing block gets a fallthrough. A value tail
                // schedules its own Yield; a loop body just repeats.
                let last = node.children.get_last()
                var tail = false
                if node.fact != null && last != null {
                    tail = last!.kind is SyntaxKind.ExpressionStatement || last!.kind is SyntaxKind.If
                }
                // A selected arm is inline: no runtime region or Yield. Transfers
                // already clean their owners; only retire bookkeeping afterward.
                let parent = node.parent.get_parent()
                if parent != null && parent!.kind is SyntaxKind.MatchArm {
                    var exit = LowerStep.FinishStatement
                    if tail && node.semantic_continues {
                        exit = LowerStep.FinishResult
                    }
                    schedule_exit(work, exit, region, node, len(owners))
                } else if region == body {
                    if node.semantic_continues {
                        schedule(work, LowerStep.Fallthrough, region, node)
                    }
                } else if !(region.role is Body) {
                    var exit = LowerStep.Restore
                    if node.semantic_continues {
                        exit = if tail { LowerStep.YieldValue } else { LowerStep.Fallthrough }
                    }
                    schedule_exit(work, exit, region, node, len(owners))
                }
                // LIFO: removal runs after structural work, before final cleanup.
                if membership is Remove && node == block {
                    schedule(work, LowerStep.Membership, region, node)
                }
                var statement = last
                while statement != null {
                    let item: SyntaxNode = statement!
                    if item.kind is SyntaxKind.Prepare {
                        if membership is Add {
                            schedule(work, LowerStep.Membership, region, item)
                        }
                        // No nested block exit: these owners live through structural work.
                        let preparation: SyntaxNode = item.children.get_first()!
                        var next = preparation.children.get_last()
                        while next != null {
                            let step: SyntaxNode = next!
                            schedule(work, LowerStep.Statement, region, step)
                            next = step.parent.get_previous()
                        }
                    } else if tail && item == last {
                        // Capture before any cleanup, including the tail's own temporaries.
                        var expression = item
                        if item.kind is SyntaxKind.ExpressionStatement {
                            expression = item.children.get_first()!
                        }
                        schedule(work, LowerStep.Expression, region, expression)
                    } else {
                        schedule(work, LowerStep.Statement, region, item)
                    }
                    statement = item.parent.get_previous()
                }
            }
            FinishStatement => {
                // A transfer emitted its own cleanup. Retire the construction
                // suffix only after lowering every path through the statement.
                if node.semantic_continues {
                    ir_cleanup(region, owners, task.depth, null)?
                }
                owners.truncate(task.depth)
            }
            Statement => {
                // The empty slot belongs to the block. Save the statement depth
                // after creating it, before evaluating any initializer temporary.
                if node.kind is SyntaxKind.Binding {
                    let pattern: SyntaxNode = node.children.get_first()!
                    if pattern.kind is SyntaxKind.PatternTuple {
                        ir_pattern_storage(region, pattern, owners)?
                    } else if node.declared_symbol.get_parent() != null {
                        let local = node.declared_symbol.get_parent()!
                        if ir_owning_binding(local, function) {
                            ir_define_storage(region, local, owners)?
                        }
                    }
                }
                schedule_exit(work, LowerStep.FinishStatement, region, node, len(owners))
                match node.kind {
                    DiscardResult => {}
                    ExpressionStatement => {
                        schedule(work, LowerStep.Expression, region, semantic_unwrap(node.children.get_first()!))
                    }
                    If => { schedule(work, LowerStep.Expression, region, node) }
                    Return => {
                        let returned = node.children.get_first()
                        schedule(work, LowerStep.ReturnValue, region, node)
                        if returned != null {
                            schedule(work, LowerStep.Expression, region, returned!)
                        } else {
                            value = null
                        }
                    }
                    Binding => {
                        let pattern: SyntaxNode = node.children.get_first()!
                        var initializer: SyntaxNode? = pattern.parent.get_next()
                        if initializer != null {
                            let next: SyntaxNode = initializer!
                            if next.kind is SyntaxKind.Annotation {
                                initializer = next.parent.get_next()
                            }
                        }
                        if pattern.kind is SyntaxKind.PatternTuple {
                            schedule(work, LowerStep.FinishBinding, region, node)
                            schedule(work, LowerStep.Expression, region, initializer!)
                            continue
                        }
                        let symbol = node.declared_symbol.get_parent()!
                        if initializer == null {
                            if !ir_owning_binding(symbol, function) {
                                ir_define_storage(region, symbol, owners)?
                            }
                        } else if ir_owning_binding(symbol, function) {
                            let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, node)
                            ir_operand(store, symbol.ir_users.get_first()!)?
                            work.push(LowerTask { step: LowerStep.FinishStore, region: region,
                                syntax: node, consumer: store, parameter: null, depth: 0u64 })
                            schedule(work, LowerStep.Expression, region, initializer!)
                        } else {
                            schedule(work, LowerStep.FinishBinding, region, node)
                            let step = if ir_borrowed_storage(symbol) { LowerStep.Address } else { LowerStep.Expression }
                            schedule(work, step, region, initializer!)
                        }
                    }
                    Assignment => {
                        schedule(work, LowerStep.BeginStore, region, node)
                        schedule(work, LowerStep.Address, region, node)
                    }
                    While => {
                        let loop = IrNode(function, IrKind.While, IrRole.None, IrResult.None, null, node)
                        ir_append(region, loop)?
                        let test: SyntaxNode = node.children.get_first()!
                        let contents: SyntaxNode = node.children.get_last()!
                        let condition = IrNode(function, IrKind.Region, IrRole.Condition, IrResult.None, null, test)
                        let iteration = IrNode(function, IrKind.Region, IrRole.Body, IrResult.None, null, contents)
                        ir_append(loop, condition)?
                        ir_append(loop, iteration)?
                        schedule_exit(work, LowerStep.FinishLoop, iteration, contents, loop_depth)
                        loop_depth = len(owners)
                        schedule(work, LowerStep.Block, iteration, contents)
                        schedule(work, LowerStep.Condition, condition, test)
                        schedule(work, LowerStep.Expression, condition, test)
                    }
                    Break => {
                        ir_cleanup(region, owners, loop_depth, null)?
                        ir_loop_exit(region, node, IrKind.Break)?
                    }
                    Continue => {
                        ir_cleanup(region, owners, loop_depth, null)?
                        ir_loop_exit(region, node, IrKind.Continue)?
                    }
                    default => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Unknown checked statement")) }
                }
            }
            FinishBinding => {
                let pattern: SyntaxNode = node.children.get_first()!
                if pattern.kind is SyntaxKind.PatternTuple {
                    ir_pattern(region, pattern, value!, owners)?
                    continue
                }
                let symbol = node.declared_symbol.get_parent()!
                ir_define_storage(region, symbol, owners)?
                if ir_borrowed_storage(symbol) {
                    ir_operand(symbol.ir_users.get_first()!, value!)?
                    continue
                }
                let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, node)
                ir_operand(store, symbol.ir_users.get_first()!)?
                ir_wrap(region, symbol.semantic_type!, value, owners)?
                ir_value_input(region, store, value!, symbol.semantic_type!)?
                ir_append(region, store)?
            }
            BeginStore => {
                // An index is fixed now. A field keeps its saved receiver, not a pointer.
                let target: SyntaxNode = node.children.get_first()!
                let address: IrNode = value!
                let store = IrNode(function, IrKind.Store, IrRole.None, IrResult.None, null, node)
                ir_destination(region, store, address, target)?
                work.push(LowerTask { step: LowerStep.FinishStore, region: region,
                    syntax: node, consumer: store, parameter: null, depth: 0u64 })
                let rhs: SyntaxNode = node.children.get_last()!
                if !semantic_text(source, node, "=") {
                    ir_load(region, target, address)?
                    let combined = IrNode(function, IrKind.Binary, IrRole.None,
                        IrResult.Value, address.semantic_type.get_parent(), node)
                    combined.operation = ir_operator(source, node)
                    ir_operand(combined, region.children.get_last()!)?
                    work.push(LowerTask { step: LowerStep.Input, region: region,
                        syntax: rhs, consumer: combined, parameter: null, depth: 0u64 })
                }
                schedule(work, LowerStep.Expression, region, rhs)
            }
            FinishStore => {
                let store: IrNode = task.consumer!
                let address: IrNode = store.operands.get_first()!.definition.get_parent()!
                let expected = address.semantic_type.get_parent()!
                ir_wrap(region, expected, value, owners)?
                if semantic_owned_contents(expected) && !ir_participant_slot(address) {
                    ir_protect(region, value, owners)?
                    // Even self-assignment needs the incoming contents before release.
                    var incoming: IrNode = value!
                    if incoming.result is Address {
                        ir_stage_copy(region, incoming, node, owners)?
                        incoming = region.children.get_last()!
                    }
                    ir_move(region, incoming, node)?
                    ir_operand(store, region.children.get_last()!)?
                    if node.kind is SyntaxKind.Assignment {
                        let kind = ir_release_kind(expected)
                        let release = IrNode(function, kind, IrRole.None, IrResult.None, null, node)
                        ir_operand(release, address)?
                        let released: IrOperand = release.operands.get_first()!
                        released.origin = store.operands.get_first()!.origin
                        ir_append(region, release)?
                    }
                } else {
                    ir_value_input(region, store, value!, expected)?
                }
                ir_append(region, store)?
            }
            Fallthrough => {
                value = null
                let step = if region == body { LowerStep.ReturnValue } else { LowerStep.YieldValue }
                schedule_exit(work, step, region, node, task.depth)
            }
            ReturnValue => {
                ir_wrap(region, declaration.semantic_type!, value, owners)?
                if semantic_owned_contents(declaration.semantic_type!) {
                    ir_protect(region, value, owners)?
                    if declaration.kind is Field && value!.result is Address {
                        ir_stage_copy(region, value!, node, owners)?
                        value = region.children.get_last()!
                    }
                    ir_move(region, value!, node)?
                    value = region.children.get_last()!
                }
                ir_cleanup(region, owners, 0u64, node)?
                ir_end(region, node, IrKind.Return, value, declaration.semantic_type!)?
            }
            Restore => { owners.truncate(task.depth) }
            Condition => {
                // Keep condition holders through the body only on the true path.
                if len(owners) > loop_depth {
                    let guard = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, boolean, node)
                    ir_operand(guard, value!)?
                    ir_append(region, guard)?
                    let yes = IrNode(function, IrKind.Region, IrRole.Then, IrResult.None, null, node)
                    let no = IrNode(function, IrKind.Region, IrRole.Else, IrResult.None, null, node)
                    ir_append(guard, yes)?
                    ir_append(guard, no)?
                    ir_end(yes, node, IrKind.Yield, value, boolean)?
                    ir_cleanup(no, owners, loop_depth, null)?
                    ir_end(no, node, IrKind.Yield, value, boolean)?
                    value = guard
                }
                ir_end(region, node, IrKind.Yield, value, boolean)?
            }
            FinishLoop => {
                if node.semantic_continues {
                    ir_cleanup(region, owners, loop_depth, null)?
                }
                owners.truncate(loop_depth)
                loop_depth = task.depth
            }
            YieldValue => {
                let parent: IrNode = region.parent.get_parent()!
                let expected = parent.semantic_type.get_parent()!
                ir_wrap(region, expected, value, owners)?
                if semantic_owned_contents(expected) {
                    ir_protect(region, value, owners)?
                    if value!.result is Address {
                        ir_stage_copy(region, value!, node, owners)?
                        value = region.children.get_last()!
                    }
                    ir_move(region, value!, node)?
                    value = region.children.get_last()!
                }
                ir_cleanup(region, owners, task.depth, null)?
                owners.truncate(task.depth)
                ir_end(region, node, IrKind.Yield, value, expected)?
            }
            FinishResult => {
                // A borrowed arm tail needs an independent snapshot before its
                // backing locals disappear. Call results are already secure.
                if node.kind is SyntaxKind.Block && value!.result is Address {
                    ir_stage_copy(region, value!, node, owners)?
                    value = region.children.get_last()!
                }
                if node.kind is SyntaxKind.Block {
                    ir_protect(region, value, owners)?
                }
                // Drop the suffix except for the result, which remains live.
                let owned = ir_owner(value!)
                if owned {
                    owners.truncate(len(owners) - 1u64)
                }
                ir_cleanup(region, owners, task.depth, null)?
                owners.truncate(task.depth)
                if owned {
                    owners.push(value!)
                }
            }
            ResultValue => {
                // An exit inside an arm must not clean a not-yet-produced result.
                value = task.consumer!
                if ir_owner(value!) {
                    owners.push(value!)
                }
            }
            Choice => {
                let left: IrNode = value!
                var result_type = unit_type
                if node.fact != null {
                    result_type = node.fact!.semantic_type
                }
                let choice = IrNode(function, IrKind.If, IrRole.None, IrResult.Value, result_type, node)
                ir_operand(choice, left)?
                ir_append(region, choice)?
                let yes = IrNode(function, IrKind.Region, IrRole.Then, IrResult.None, null, node)
                let no = IrNode(function, IrKind.Region, IrRole.Else, IrResult.None, null, node)
                ir_append(choice, yes)?
                ir_append(choice, no)?
                work.push(LowerTask { step: LowerStep.ResultValue, region: region,
                    syntax: node, consumer: choice, parameter: null, depth: 0u64 })
                let first: SyntaxNode = node.children.get_first()!
                let second: SyntaxNode = first.parent.get_next()!
                if node.kind is SyntaxKind.Binary {
                    let conjunction = semantic_text(source, node, "&&")
                    let skipped = if conjunction { no } else { yes }
                    let evaluated = if conjunction { yes } else { no }
                    ir_end(skipped, node, IrKind.Yield, left, boolean)?
                    schedule_exit(work, LowerStep.YieldValue, evaluated, second, len(owners))
                    schedule(work, LowerStep.Expression, evaluated, second)
                } else {
                    let alternative = second.parent.get_next()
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
                let symbol = node.binding.get_child()!.symbol.get_parent()!
                ir_load(region, node, symbol.ir_users.get_first()!)?
                value = region.children.get_last()!
            }
            SelectInline => {
                let tuple = value!.semantic_type.get_parent()!
                if tuple.kind is Struct {
                    let field = node.binding.get_child()!.symbol.get_parent()!
                    let selection = IrNode(function, IrKind.SelectStruct, IrRole.None,
                        IrResult.Address, field.semantic_type, node)
                    ir_select(selection, field)?
                    ir_operand(selection, value!)?
                    ir_append(region, selection)?
                    value = selection
                    continue
                }
                let index = semantic_tuple_index(source, node, tuple.components.get_length())
                ir_select_tuple(region, node, value!, index)?
                value = region.children.get_last()!
            }
            SelectField => {
                let field = node.binding.get_child()!.symbol.get_parent()!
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
                let assignment = node.kind is SyntaxKind.Assignment
                let target = if assignment { node.children.get_first()! } else { node }
                let place = semantic_acquired_node(source, target)
                if place.kind is SyntaxKind.Member {
                    let receiver: SyntaxNode = place.children.get_first()!
                    if receiver.fact!.semantic_type.kind is Tuple || receiver.fact!.semantic_type.kind is Struct {
                        schedule(work, LowerStep.SelectInline, region, place)
                        let step = if receiver.fact!.category is Place { LowerStep.Address } else { LowerStep.Expression }
                        schedule(work, step, region, receiver)
                        continue
                    }
                    if !assignment {
                        schedule(work, LowerStep.FieldAddress, region, place)
                    }
                    schedule_field(work, region, place)
                    continue
                }
                if place.kind is SyntaxKind.Index {
                    let selection = IrNode(function, IrKind.SelectIndex, IrRole.None,
                        IrResult.Address, place.fact!.semantic_type, place)
                    schedule_input(work, region, place.children.get_first()!, selection, null)
                    continue
                }
                if !(place.kind is SyntaxKind.Name) {
                    return Result<unit>.Err(Status.error(StatusCode.Unimplemented, "Expected named reference"))
                }
                let symbol = place.binding.get_child()!.symbol.get_parent()!
                value = symbol.ir_users.get_first()!
            }
            Receiver => {
                // The Member's name is metadata. Its sibling is the argument.
                let method: IrNode = task.consumer!
                let member: SyntaxNode = node.children.get_first()!
                ir_destination(region, method, value!, member.children.get_first()!)?
                schedule_input(work, region, node.children.get_last()!, method, null)
            }
            LoadSelection => {
                ir_read(region, node, value!, owners)?
                value = region.children.get_last()!
            }
            Expression => {
                let expression = semantic_acquired_node(source, node)
                if expression.kind is SyntaxKind.MatchType {
                    let arm: SyntaxNode = expression.children.get_at(expression.fact!.selected_arm)
                    schedule(work, LowerStep.Block, region, arm.children.get_last()!)
                    continue
                }
                if expression.kind is SyntaxKind.If || semantic_logical(source, expression) {
                    schedule(work, LowerStep.Choice, region, expression)
                    schedule(work, LowerStep.Expression, region, expression.children.get_first()!)
                    continue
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
                    let member: SyntaxNode = expression.children.get_first()!
                    schedule(work, LowerStep.Address, region, member.children.get_first()!)
                    continue
                }
                if expression.kind is SyntaxKind.Member || expression.kind is SyntaxKind.Index {
                    let receiver: SyntaxNode = expression.children.get_first()!
                    if expression.kind is SyntaxKind.Member && receiver.fact!.semantic_type.kind is Class {
                        // The label has no field and acquires no extra counted holder.
                        let member = expression.binding.get_child()!.symbol.get_parent()!
                        if member.kind is SymbolKind.Namespace {
                            schedule(work, LowerStep.Expression, region, receiver)
                            continue
                        }
                        let step = if selected.kind is Array { LowerStep.FieldAddress } else { LowerStep.LoadSelection }
                        schedule(work, step, region, expression)
                        schedule_field(work, region, expression)
                        continue
                    }
                    // A managed aggregate selection stays borrowed until the consumer
                    // asks for an independent copy. A plain load would duplicate owners.
                    if !semantic_aggregate(selected.kind) || !semantic_owned_contents(selected) {
                        schedule(work, LowerStep.LoadSelection, region, expression)
                    }
                    schedule(work, LowerStep.Address, region, expression)
                    continue
                }
                // A value read already snapshots every inline scalar component.
                if (semantic_aggregate(selected.kind) && !semantic_owned_contents(selected) && expression.kind is SyntaxKind.Unary &&
                    semantic_text(source, expression, "copy")) {
                    schedule(work, LowerStep.Expression, region, expression.children.get_first()!)
                    continue
                }
                if semantic_aggregate(selected.kind) && semantic_owned_contents(selected) && expression.kind is SyntaxKind.Name {
                    let symbol = expression.binding.get_child()!.symbol.get_parent()!
                    value = symbol.ir_users.get_first()!
                    continue
                }
                if selected.kind is Array && expression.kind is SyntaxKind.String {
                    let token = semantic_literal_token(source, expression)
                    let literal = IrNode(function, IrKind.NewArray, IrRole.None, IrResult.Value, selected, expression)
                    literal.literal = IrLiteral.Bytes(std.sym(token.value))
                    ir_complete(region, literal, owners)?
                    value = literal
                    continue
                }
                if expression.kind is SyntaxKind.Postfix {
                    let unwrap = IrNode(function, IrKind.UnwrapNullable, IrRole.None,
                        IrResult.Value, selected, expression)
                    schedule_input(work, region, expression.children.get_first()!, unwrap, null)
                    continue
                }
                if selected.kind is Nullable && expression.kind is SyntaxKind.Literal {
                    let empty = IrNode(function, IrKind.NullHandle, IrRole.None,
                        IrResult.Value, selected, expression)
                    ir_complete(region, empty, owners)?
                    value = empty
                    continue
                }
                if ((selected.kind is Class && !(expression.kind is SyntaxKind.Name || expression.kind is SyntaxKind.Call)) ||
                    (selected.kind is Array && !(expression.kind is SyntaxKind.Array ||
                    expression.kind is SyntaxKind.Call || expression.kind is SyntaxKind.Unary))) {
                    return Result<unit>.Err(Status.error(StatusCode.Unimplemented, "Expected scalar expression"))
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
                    continue
                }
                if expression.kind is SyntaxKind.Name {
                    let symbol = expression.binding.get_child()!.symbol.get_parent()!
                    ir_read(region, expression, symbol.ir_users.get_first()!, owners)?
                    value = region.children.get_last()!
                    continue
                }
                var kind = IrKind.Binary
                var argument = expression.children.get_first()
                var target: SemanticSymbol? = null
                var formal: SemanticSymbol? = null
                if expression.kind is SyntaxKind.Array {
                    kind = IrKind.NewArray
                } else if expression.kind is SyntaxKind.Tuple {
                    kind = IrKind.NewTuple
                } else if expression.kind is SyntaxKind.Record {
                    kind = IrKind.NewStruct
                    let name: SyntaxNode = argument!
                    argument = name.parent.get_next()
                } else if expression.kind is SyntaxKind.Call {
                    let callee: SyntaxNode = argument!
                    if callee.kind is SyntaxKind.Member {
                        if fact.object_operation is Destroy {
                            // Dispatch to the class body even when there is no final hook.
                            let receiver: SyntaxNode = callee.children.get_first()!
                            let owner = receiver.fact!.semantic_type.class_symbol.get_child()!
                            let destroy = IrNode(function, IrKind.DestroyObject, IrRole.None,
                                IrResult.Value, selected, expression)
                            ir_select(destroy, owner)?
                            schedule_input(work, region, receiver, destroy, null)
                            continue
                        }
                        let method = callee.binding.get_child()!.symbol.get_parent()!
                        if semantic_has_receiver(method) {
                            let call = IrNode(function, IrKind.Call, IrRole.None, IrResult.Value, selected, expression)
                            ir_select(call, method)?
                            schedule_exit(work, LowerStep.FinishResult, region, expression, len(owners))
                            // Evaluate the receiver child, but advance from the callee:
                            // its next sibling is the first explicit argument.
                            work.push(LowerTask { step: LowerStep.Input, region: region,
                                syntax: callee, consumer: call, parameter: method.parameters.get_first(), depth: 0u64 })
                            schedule_actual(work, region, callee.children.get_first()!, method.parameters.get_first())
                            continue
                        }
                    }
                    target = callee.binding.get_child()!.symbol.get_parent()!
                    argument = callee.parent.get_next()
                    if target!.builtin is Length || target!.builtin is Capacity {
                        kind = if target!.builtin is Length { IrKind.ArrayLength } else { IrKind.ArrayCapacity }
                        target = null
                    } else {
                        kind = IrKind.Call
                        formal = target!.parameters.get_first()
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
                        formal = receiver.parameter_function.get_next()
                    }
                } else if kind is Unary || kind is Binary || kind is Convert {
                    operation.operation = ir_operator(source, expression)
                    if operation.operation is IrOperator.None {
                        return Result<unit>.Err(Status.error(StatusCode.Internal, "Unknown checked operator"))
                    }
                }
                if argument == null {
                    ir_finish_operation(region, operation, owners, value)?
                } else {
                    schedule_input(work, region, argument!, operation, formal)
                }
            }
            Input => {
                let consumer: IrNode = task.consumer!
                var formal = task.parameter
                if consumer.kind is UnwrapNullable && ir_counted(value!.semantic_type.get_parent()!) && ir_owner(value!) {
                    ir_move(region, value!, node)?
                    value = region.children.get_last()!
                }
                if consumer.kind is IrKind.Call {
                    let parameter: SemanticSymbol = formal!
                    if !(parameter.acquisition is Value) {
                        ir_operand(consumer, value!)?
                    } else if parameter.semantic_type != null && semantic_aggregate(parameter.semantic_type!.kind) {
                        let argument: IrNode = value!
                        if argument.result is Address {
                            ir_operand(consumer, argument)?
                        } else {
                            let address = IrNode(function, IrKind.AddressOf, IrRole.None,
                                IrResult.Address, parameter.semantic_type, node)
                            ir_operand(address, argument)?
                            ir_append(region, address)?
                            ir_operand(consumer, address)?
                        }
                    } else if parameter.semantic_type != null {
                        ir_wrap(region, parameter.semantic_type!, value, owners)?
                        if (!ir_participant_call(function, parameter)) {
                            ir_protect(region, value, owners)?
                        }
                        ir_value_input(region, consumer, value!, parameter.semantic_type!)?
                    } else {
                        return Result<unit>.Err(Status.error(StatusCode.Unimplemented, "Expected scalar argument"))
                    }
                    let input: IrOperand = consumer.operands.get_last()!
                    if input.definition.get_parent()!.result is Address { input.origin = node }
                    formal = parameter.parameter_function.get_next()
                } else if consumer.kind is NewStruct || consumer.kind is NewTuple {
                    let record = consumer.semantic_type.get_parent()!
                    var index: u64 = consumer.operands.get_count()
                    if consumer.kind is NewStruct {
                        let field = node.binding.get_child()!.symbol.get_parent()!
                        index = field.field_scope.get_index()
                    }
                    let component = semantic_part(record, index)
                    ir_wrap(region, component, value, owners)?
                    ir_protect(region, value, owners)?
                    if value!.result is Address && semantic_owned_contents(component) {
                        ir_stage_copy(region, value!, node, owners)?
                        value = region.children.get_last()!
                    }
                    ir_value_input(region, consumer, value!, component)?
                } else if consumer.kind is NewArray || consumer.kind is ArrayPush {
                    var array = consumer.semantic_type.get_parent()!
                    if consumer.kind is ArrayPush {
                        let receiver: IrNode = consumer.operands.get_first()!.definition.get_parent()!
                        array = receiver.semantic_type.get_parent()!
                    }
                    let element = array.element.get_parent()!
                    ir_wrap(region, element, value, owners)?
                    ir_protect(region, value, owners)?
                    if value!.result is Address && semantic_owned_contents(element) {
                        ir_stage_copy(region, value!, node, owners)?
                        value = region.children.get_last()!
                    }
                    if consumer.kind is ArrayPush && semantic_owned_contents(element) {
                        // Copy a selected child before growing its containing array.
                        ir_move(region, value!, node)?
                        value = region.children.get_last()!
                    }
                    ir_value_input(region, consumer, value!, element)?
                } else {
                    ir_operand(consumer, value!)?
                }
                // The second child of a cast is type syntax, not an operand.
                let next = node.parent.get_next()
                if next != null && !(consumer.kind is IrKind.Convert) {
                    schedule_input(work, region, next!, consumer, formal)
                } else {
                    // Until the last input completes, an early exit must still
                    // clean every evaluated holder in the caller.
                    if (consumer.kind is NewTuple || (consumer.kind is NewArray &&
                        semantic_owned_contents(consumer.semantic_type.get_parent()!.element.get_parent()!))) {
                        ir_transfer_inputs(region, consumer)?
                    }
                    ir_finish_operation(region, consumer, owners, value)?
                }
            }
        }
    }
    return Result<unit>.Ok(())
}

// The evaluations and conversions already ran in written order. Only now
// associate fields with saved definitions: nested constructions are finished.
func ir_arrange_fields(region: IrNode, record: IrNode, var owners: [IrNode]) -> Result<unit> {
    let syntax: SyntaxNode = record.origin!
    let name: SyntaxNode = syntax.children.get_first()!
    var current = name.parent.get_next()
    var cursor = record.operands.get_first()
    while current != null {
        let input: SyntaxNode = current!
        let field = input.binding.get_child()!.symbol.get_parent()!
        let slot: IrOperand = cursor!
        let saved: IrNode = slot.definition.get_parent()!
        saved.supplied_fields.prepend(field)
        current = input.parent.get_next()
        cursor = slot.consumer.get_next()
    }
    let owner = record.semantic_type.get_parent()!.class_symbol.get_child()!
    let members = owner.member_scope.get_child()!
    let result = ir_order_fields(region, record, members, owners)
    var index = 0u64
    while index < members.fields.get_length() {
        let field = members.fields.get_at(index)
        let saved: IrNode? = field.saved_input.get_parent()
        if saved != null {
            saved!.supplied_fields.remove(field)
        }
        index += 1u64
    }
    return result
}

// Redirecting a slot can overwrite a later source. Read from the saved
// definitions, never from an operand position that we already changed.
func ir_order_fields(region: IrNode, record: IrNode, members: SemanticScope,
    var owners: [IrNode]) -> Result<unit> {
    // All explicit inputs are saved. Fill the holes in declaration order
    // before redirecting any slots or moving any earlier owners.
    var index = 0u64
    while index < members.fields.get_length() {
        let field = members.fields.get_at(index)
        if field.saved_input.get_parent() == null {
            let call = IrNode(region.function.get_parent()!, IrKind.CallInitializer,
                IrRole.None, IrResult.Value, field.semantic_type, record.origin)
            ir_select(call, field)?
            ir_complete(region, call, owners)?
            ir_operand(record, call)?
            call.supplied_fields.prepend(field)
        }
        index += 1u64
    }
    index = 0u64
    var cursor = record.operands.get_first()
    while cursor != null {
        let slot: IrOperand = cursor!
        let field = members.fields.get_at(index)
        ir_redirect(slot, field.saved_input.get_parent()!)?
        cursor = slot.consumer.get_next()
        index += 1u64
    }
    return Result<unit>.Ok(())
}

// Only aggregate construction consumes the saved inputs. Calls observe them.
func ir_transfer_inputs(region: IrNode, consumer: IrNode) -> Result<unit> {
    var cursor = consumer.operands.get_first()
    while cursor != null {
        let slot: IrOperand = cursor!
        cursor = slot.consumer.get_next()
        let holder: IrNode = slot.definition.get_parent()!
        if !semantic_owned_contents(holder.semantic_type.get_parent()!) {
            continue
        }
        ir_move(region, holder, holder.origin!)?
        ir_redirect(slot, region.children.get_last()!)?
    }
    return Result<unit>.Ok(())
}

// Both empty and nonempty argument lists finish here. Only a
// constructor receives a still-detached allocation as its first operand.
func ir_finish_operation(region: IrNode, operation: IrNode, var owners: [IrNode],
    var value: IrNode?) -> Result<unit> {
    if operation.kind is NewStruct {
        ir_arrange_fields(region, operation, owners)?
        ir_transfer_inputs(region, operation)?
    }
    if operation.kind is Call && operation.operands.get_first() != null {
        let first: IrNode = operation.operands.get_first()!.definition.get_parent()!
        if first.kind is NewObject && first.parent.get_parent() == null {
            ir_complete(region, first, owners)?
            ir_append(region, operation)?
            value = first
            return Result<unit>.Ok(())
        }
    }
    ir_complete(region, operation, owners)?
    value = operation
    return Result<unit>.Ok(())
}

func ir_loop_exit(region: IrNode, node: SyntaxNode, kind: IrKind) -> Result<unit> {
    var loop: IrNode = region
    while !(loop.kind is IrKind.While) {
        loop = loop.parent.get_parent()!
    }
    let transfer = IrNode(region.function.get_parent()!, kind, IrRole.None, IrResult.None, null, node)
    ir_target(transfer, loop)?
    return ir_append(region, transfer)
}

func ir_end(region: IrNode, origin: SyntaxNode, kind: IrKind, value: IrNode?,
    expected: SemanticType) -> Result<unit> {
    let function = region.function.get_parent()!
    let end = IrNode(function, kind, IrRole.None, IrResult.None, null, origin)
    if expected.kind is Unit && (value == null || value!.semantic_type.get_parent() != expected) {
        // A statement arm executes its last expression but yields unit.
        let empty = IrNode(function, IrKind.Constant, IrRole.None, IrResult.Value, expected, origin)
        ir_append(region, empty)?
        ir_operand(end, empty)?
    } else {
        ir_value_input(region, end, value!, expected)?
    }
    return ir_append(region, end)
}
