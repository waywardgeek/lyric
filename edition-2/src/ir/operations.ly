package compiler
import "common"

// A C record parameter receives a snapshot, not a Lyric storage borrow.
func ir_native_record_input(symbol: SemanticSymbol) -> bool {
    if symbol.semantic_type == null || !(symbol.semantic_type!.kind is Struct) {
        return false
    }
    let target = symbol.parameter_function.get_parent()
    return target != null && semantic_foreign(target!)
}

func ir_borrowed_storage(symbol: SemanticSymbol) -> bool {
    if ir_native_record_input(symbol) {
        return false
    }
    return !(symbol.acquisition is Value) || (semantic_aggregate(symbol.semantic_type!.kind) && !symbol.owns_aggregate)
}

func ir_counted(t: SemanticType) -> bool {
    if t.kind is Nullable {
        return t.element.get_parent()!.class_symbol.get_child()!.counted_class
    }
    return t.kind is Class && t.class_symbol.get_child()!.counted_class
}

func ir_borrowed_participant(symbol: SemanticSymbol, function: IrFunction) -> bool {
    let syntax = symbol.declaration.get_first()
    if syntax != null {
        let declaration: SyntaxNode = syntax!
        let parent = declaration.parent.get_parent()
        // Only the visit itself borrows, never a saved copy inside the consumer.
        if (parent != null && parent!.expansion.get_child() != null &&
            parent!.children.get_first() == syntax) {
            let producer = parent!.expansion.get_child()!.producer.get_parent()!
            return producer.application.get_parent() != null
        }
        if symbol.participant_view.get_parent() == null {
            return false
        }
        let lexical = semantic_statement_function(syntax!)
        if lexical != null {
            return semantic_participant_slot(symbol, lexical!)
        }
    }
    return semantic_participant_slot(symbol, function.declaration.get_parent()!)
}

// Only transparent aliases carry a slot policy through to a new address.
// A direct participant buffer is the one exception for indexed slots.
func ir_participant_slot(address: IrNode) -> bool {
    let function = address.function.get_parent()!
    var current = address
    var indexed = false
    var remaining = function.nodes.get_count()
    while remaining != 0u32 {
        let symbol = current.symbol.get_parent()
        if (current.kind is SelectField || current.kind is Local ||
            (current.kind is Borrow && current.operands.get_count() == 0u64)) {
            if symbol == null {
                return false
            }
            if !(current.kind is SelectField) {
                return !indexed && ir_borrowed_participant(symbol!, function)
            }
            if symbol!.application.get_parent() == null {
                return false
            }
            var declaration = function.declaration.get_parent()!
            if current.origin != null {
                let lexical = semantic_statement_function(current.origin!)
                if lexical != null {
                    declaration = lexical!
                }
            }
            if indexed {
                let authority = semantic_authority(declaration)
                return (symbol!.application.get_parent() == authority.application.get_parent() &&
                    semantic_managed_buffer(symbol!))
            }
            return semantic_participant_slot(symbol!, declaration)
        }
        // Follow the base through AddressOf without mistaking a nested
        // projection or the allocation itself for a borrowed child slot.
        if current.kind is SelectIndex && !indexed && current.operands.get_count() == 2u64 {
            indexed = true
        } else if (!(current.kind is Borrow || current.kind is AddressOf) || current.operands.get_count() != 1u64) {
            return false
        }
        let input = current.operands.get_first()!.definition.get_parent()
        if input == null || input!.function.get_parent() != function {
            return false
        }
        current = input!
        remaining -= 1u32
    }
    return false
}

func ir_owning_binding(symbol: SemanticSymbol, function: IrFunction) -> bool {
    if symbol.semantic_type!.kind is Enum || symbol.semantic_type!.kind is Union {
        // Value parameters borrow the caller's protected snapshot. Local tagged
        // bindings own independently copied contents, not aggregate aliases.
        return (symbol.acquisition is Value && symbol.parameter_function.get_parent() == null &&
            semantic_owned_contents(symbol.semantic_type!))
    }
    if !ir_counted(symbol.semantic_type!) {
        return symbol.owns_aggregate && semantic_owned_contents(symbol.semantic_type!)
    }
    // External parameters borrow the caller’s snapshot. In an expansion
    // this local is the caller’s snapshot, held until generation ends.
    if !(symbol.acquisition is Value) || ir_external_parameter(symbol) {
        return false
    }
    return !ir_borrowed_participant(symbol, function)
}

func ir_owner(node: IrNode) -> bool {
    if node.kind is Local {
        let symbol = node.symbol.get_parent()
        return symbol != null && symbol!.semantic_type != null && ir_owning_binding(symbol!, node.function.get_parent()!)
    }
    if !(node.result is Value) {
        return false
    }
    if node.kind is EnumPayload || node.kind is UnionPayload {
        return semantic_owned_contents(node.semantic_type.get_parent()!)
    }
    if ir_counted(node.semantic_type.get_parent()!) {
        if node.kind is WrapNullable || node.kind is UnwrapNullable {
            let first = node.operands.get_first()
            return first != null && first!.definition.get_parent()!.kind is Move
        }
        return (node.kind is Ref || node.kind is NewObject || node.kind is Call ||
            node.kind is CallInitializer || node.kind is If || node.kind is NullHandle)
    }
    let t = node.semantic_type.get_parent()!
    if t.kind is Enum || t.kind is Union {
        return (semantic_owned_contents(t) && (node.kind is EnumValue || node.kind is UnionValue || node.kind is Copy ||
            node.kind is Call || node.kind is CallInitializer || node.kind is If))
    }
    if t.kind is Tuple || t.kind is Struct {
        return semantic_owned_contents(t) && (node.kind is NewStruct || node.kind is NewTuple || node.kind is Copy || node.kind is Call || node.kind is CallInitializer || node.kind is If)
    }
    return ir_array_temporary(node)
}

// Each conversion is independently validated: its input must be a transfer
// or another observation. Execution validation rules out definition cycles.
func ir_observation(node: IrNode) -> bool {
    return (node.result is Value && (node.kind is Load ||
        ((node.kind is WrapNullable || node.kind is UnwrapNullable) && !ir_owner(node))))
}

func ir_array_temporary(node: IrNode) -> bool {
    let kind = node.kind
    return (node.result is Value && node.semantic_type.get_parent()!.kind is Array &&
        (kind is NewArray || kind is EnumPayload || kind is UnionPayload || kind is Copy || kind is Call || kind is CallInitializer || kind is If))
}

// One attachment, not every structural field, holds a counted child.
func ir_membership(declaration: SemanticSymbol) -> RelationshipOperation {
    let operation = semantic_operation(declaration)
    if operation is None || !(declaration.application.get_parent()!.policy is Refs) {
        return RelationshipOperation.None
    }
    let child = semantic_operation_child(declaration)
    if child == null || !ir_counted(child!.semantic_type!) {
        return RelationshipOperation.None
    }
    return operation
}

// Check actual execution order, not allocation order or the charge's origin.
// A nested region runs as part of its enclosing outer instruction.
func ir_valid_membership(declaration: SemanticSymbol, first: IrNode?) -> bool {
    let operation = ir_membership(declaration)
    if operation is None {
        return true
    }
    let block = semantic_body(declaration)
    var charged = false
    var cursor = first
    while cursor != null {
        let node: IrNode = cursor!
        cursor = node.parent.get_next()
        if node.kind is MembershipRetain || node.kind is MembershipRelease {
            if charged || (operation is Add) != (node.kind is MembershipRetain) {
                return false
            }
            charged = true
        } else if node.origin == block {
            if !charged {
                return false
            }
        } else {
            var site = node.origin
            while site != null && site != block && !(site!.kind is Prepare) {
                site = site!.parent.get_parent()
            }
            if site != null && site!.kind is Prepare {
                if charged {
                    return false
                }
            } else if charged != (operation is Add) {
                return false
            }
        }
    }
    return charged
}

// Check all definitions before consulting their types through operands. A
// consumer can precede its inputs in arena order, even in a valid function.
func ir_validate_operations(function: IrFunction) -> Result<unit> {
    let declaration = function.declaration.get_parent()!
    let root: IrNode = function.body.get_child()!
    var address = root.children.get_first()
    var parameter = declaration.parameters.get_first()
    while parameter != null {
        let formal: SemanticSymbol = parameter!
        if address == null || address!.symbol.get_parent() != formal || !(formal.kind is Parameter) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR parameter address"))
        }
        let storage: IrNode = address!
        address = storage.parent.get_next()
        parameter = formal.parameter_function.get_next()
    }
    if !ir_valid_membership(declaration, address) {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid membership accounting order"))
    }
    let source = declaration.declaring_source.get_parent()!
    let table = source.sources.get_parent()!.types.get_parent()!
    var cursor = function.nodes.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        let selected = node.semantic_type.get_parent()
        if node.result is None {
            if selected != null {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Unexpected IR result type"))
            }
        } else if (selected == null || selected!.table.get_parent() != table ||
            !(semantic_aggregate(selected!.kind) || selected!.kind is Enum || selected!.kind is Union || selected!.kind is Class || selected!.kind is Nullable || selected!.kind is Bool || selected!.kind is NativePointer || selected!.kind is Unit ||
            semantic_float(selected!.kind) || semantic_integer_width(selected!.kind) != 0u64)) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR result type"))
        } else if semantic_aggregate(selected!.kind) || selected!.kind is Enum || selected!.kind is Union || selected!.kind is Class || selected!.kind is Nullable {
            // Even an empty array needs the live policy of every nominal leaf.
            let program = function.program.get_parent()!
            var next = program.output_types.get_length()
            ir_nominal_component(selected!, function)?
            while next < program.output_types.get_length() {
                let record = program.output_types.get_at(next)
                next += 1u64
                if record.kind is Union && !semantic_union_storage(record) {
                    return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR union storage"))
                }
                if record.kind is Enum {
                    // Validate every alternative, not only the constructed tag.
                    // Payload scopes are the authority for field order and types.
                    let owner = record.class_symbol.get_child()!
                    for syntax in owner.declaration.get_first()!.children() {
                        if syntax.kind is SyntaxKind.Variant {
                            let variant = syntax.declared_symbol.get_parent()
                            if (variant == null || !(variant!.kind is Variant) ||
                                variant!.semantic_type != record ||
                                variant!.scope.get_parent() != owner.member_scope.get_child() ||
                                variant!.member_scope.get_child() == null) {
                                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR enum variant"))
                            }
                            let fields = variant!.member_scope.get_child()!
                            var index = 0u64
                            while index < fields.fields.get_length() {
                                let field = fields.fields.get_at(index)
                                if !(field.kind is Field) || field.semantic_type == null {
                                    return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR enum payload"))
                                }
                                ir_nominal_component(field.semantic_type!, function)?
                                index += 1u64
                            }
                        }
                    }
                } else {
                    var index = 0u64
                    while index < semantic_part_count(record) {
                        ir_nominal_component(semantic_part(record, index), function)?
                        index += 1u64
                    }
                }
            }
        }
        cursor = node.function.get_next()
    }
    cursor = function.nodes.get_first()
    while cursor != null {
        let node: IrNode = cursor!
        if node.kind is Leave {
            let target = node.target.get_parent()
            var ancestor = node.parent.get_parent()
            while ancestor != null && ancestor != target {
                ancestor = ancestor!.parent.get_parent()
            }
            if ancestor == null {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "IR leave target does not enclose leave"))
            }
        }
        if !ir_valid_operation(node, declaration) {
            if node.kind is Global {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid global IR address"))
            }
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid scalar IR operation"))
        }
        cursor = node.function.get_next()
    }
    return Result<unit>.Ok(())
}

// The existing output membership records which compound types are pending or
// already visited. Array indirection does not hide nominal payload dependencies.
func ir_nominal_component(component: SemanticType, function: IrFunction) -> Result<unit> {
    let leaf = semantic_array_leaf(component)
    ir_live_nominal(leaf, function)?
    if (leaf.kind is Tuple || leaf.kind is Struct || leaf.kind is Enum || leaf.kind is Union) && leaf.type_output.get_parent() == null {
        function.program.get_parent()!.output_types.append(leaf)
    }
    return Result<unit>.Ok(())
}

func ir_package_scope(analysis: SemanticAnalysis, symbol: SemanticSymbol) -> bool {
    let scope = symbol.scope.get_parent()
    if scope == null || scope!.analysis.get_parent() != analysis {
        return false
    }
    let group = scope!.logical_package.get_parent()
    return group != null && group!.run.get_parent() == analysis
}

func ir_live_nominal(leaf: SemanticType, function: IrFunction) -> Result<unit> {
    if leaf.kind is Struct || leaf.kind is Enum {
        let symbol = leaf.class_symbol.get_child()
        let program = function.program.get_parent()!
        let analysis = program.analysis.get_parent()!
        if (symbol == null ||
            !((leaf.kind is Struct && symbol!.kind is Struct) || (leaf.kind is Enum && symbol!.kind is Enum)) ||
            symbol!.semantic_type != leaf || symbol!.declaration.get_first() == null ||
            symbol!.scope.get_parent() == null || symbol!.member_scope.get_child() == null) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR nominal type"))
        }
        if !ir_package_scope(analysis, symbol!) {
            let instance = symbol!.specialization.get_parent()
            if (instance == null || instance!.discovery.get_parent() != analysis ||
                symbol!.scope.get_parent()!.instance.get_parent() != instance ||
                instance!.template.get_parent() == null ||
                (leaf.kind is Struct && !(instance!.template.get_parent()!.kind is StructTemplate)) ||
                (leaf.kind is Enum && !(instance!.template.get_parent()!.kind is EnumTemplate)) ||
                !ir_package_scope(analysis, instance!.template.get_parent()!)) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR specialized nominal type"))
            }
        }
    }
    if leaf.kind is Nullable {
        let base = leaf.element.get_parent()
        if (base == null || !(base!.kind is Class) ||
            base!.table.get_parent() != leaf.table.get_parent()) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid nullable base"))
        }
        return ir_live_nominal(base!, function)
    }
    if leaf.kind is Class {
        let owner = leaf.class_symbol.get_child()
        // Permanent classes have no teardown body to witness program ownership.
        if owner != null && owner!.permanent_class {
            if (owner!.semantic_type != leaf || owner!.ir_body.get_child() != null ||
                !ir_same_analysis(function.program.get_parent()!, owner!)) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid permanent IR class"))
            }
            return Result<unit>.Ok(())
        }
        if owner == null || owner!.ir_body.get_child() == null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Detached IR class type"))
        }
        let body: IrFunction = owner!.ir_body.get_child()!
        if body.program.get_parent() != function.program.get_parent() {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Foreign IR class type"))
        }
    }
    return Result<unit>.Ok(())
}

func ir_valid_operation(node: IrNode, declaration: SemanticSymbol) -> bool {
    let kind = node.kind
    let selected = node.semantic_type.get_parent()
    if (selected != null && selected!.kind is Array &&
        !(ir_array_temporary(node) || kind is Borrow || kind is AddressOf || kind is Local || kind is Global || kind is StaticConstant ||
            kind is Move ||
            kind is SelectNative || kind is SelectIndex || kind is SelectTuple || kind is SelectStruct || kind is SelectField)) {
        return false
    }
    let symbol = node.symbol.get_parent()
    let count = node.operands.get_count()
    let indexed_union = kind is UnionValue || kind is UnionIs || kind is UnionPayload
    if !(kind is Constant || kind is NewArray || kind is BytesEqual || kind is SelectTuple || indexed_union) && !(node.literal is None) {
        return false
    }
    if !(kind is Unary || kind is Binary || kind is Convert) && !(node.operation is None) {
        return false
    }
    if kind is MembershipRetain || kind is MembershipRelease {
        let function = node.function.get_parent()!
        if (!(node.result is None) || symbol != null || count != 1u64 ||
            node.parent.get_parent() != function.body.get_child() || ir_membership(declaration) is None) {
            return false
        }
        let child = semantic_operation_child(declaration)!
        return node.operands.get_first()!.definition.get_parent() == child.ir_users.get_first()
    }
    if kind is Global || kind is StaticConstant {
        let program = node.function.get_parent()!.program.get_parent()!
        let analysis = program.analysis.get_parent()
        return (count == 0u64 && node.result is Address && selected != null &&
            symbol != null && symbol!.semantic_type == selected &&
            ((kind is Global && symbol!.kind is SymbolKind.Global) ||
             (kind is StaticConstant && symbol!.kind is SymbolKind.Constant && symbol!.read_only_storage)) &&
            analysis != null && ir_package_scope(analysis!, symbol!))
    }
    if kind is Local && symbol == null {
        // A traversal counter is private IR storage, not a source binding.
        if selected != null && selected!.kind is ScalarKind.U64 {
            let site = node.origin
            return (count == 0u64 && node.result is Address && site != null &&
                site!.kind is SyntaxKind.For && site!.expansion.get_child() == null)
        }
        return (declaration.kind is Class && count == 0u64 && node.result is Address &&
            selected == declaration.semantic_type &&
            node == node.function.get_parent()!.body.get_child()!.children.get_first())
    }
    if kind is NewObject {
        if (count != 0u64 || !(node.result is Value) || symbol == null ||
            !(symbol!.kind is Class) || symbol!.nominal_type.get_parent() != selected) {
            return false
        }
        // Do not publish an allocation without its initialization. The call
        // checks the reverse direction, including its actual receiver.
        let next = node.parent.get_next()
        if next == null || !(next!.kind is Call) {
            return false
        }
        let call: IrNode = next!
        let target = call.symbol.get_parent()
        return target != null && target!.kind is Function && semantic_constructor(target!) == symbol
    }
    if kind is DestroyObject {
        if (symbol == null || !(symbol!.kind is Class) || symbol!.counted_class ||
            count != 1u64 || !(node.result is Value && selected!.kind is Unit)) {
            return false
        }
        let receiver: IrNode = node.operands.get_first()!.definition.get_parent()!
        return receiver.result is Value && receiver.semantic_type.get_parent() == symbol!.nominal_type.get_parent()
    }
    if kind is ReclaimObject {
        return (declaration.kind is Class && symbol == declaration && node.result is None &&
            count == 1u64 && node.operands.get_first()!.definition.get_parent() ==
                node.function.get_parent()!.body.get_child()!.children.get_first())
    }
    if kind is SelectField || kind is SelectStruct {
        if (symbol == null || !(symbol!.kind is Field) || selected != symbol!.semantic_type ||
            count != 1u64) {
            return false
        }
        let receiver: IrNode = node.operands.get_first()!.definition.get_parent()!
        let physical = symbol!.field_scope.get_parent()
        if physical == null { return false }
        let owner = physical!.class_owner.get_parent()
        if kind is SelectStruct {
            return (owner != null && owner!.kind is Struct && node.result is Address &&
                symbol!.field_scope.get_parent() == owner!.member_scope.get_child() &&
                (receiver.result is Value || receiver.result is Address) &&
                receiver.semantic_type.get_parent() == owner!.nominal_type.get_parent())
        }
        return (node.result is Place && receiver.result is Value && owner != null && owner!.kind is Class &&
            receiver.semantic_type.get_parent() == owner!.nominal_type.get_parent())
    }
    if kind is Borrow && symbol == null {
        if count != 1u64 || !(node.result is Address) { return false }
        let captured: IrNode = node.operands.get_first()!.definition.get_parent()!
        return captured.result is Address && captured.semantic_type.get_parent() == selected
    }
    if kind is CallInitializer {
        if (symbol == null || !(symbol!.kind is Field) || symbol!.semantic_type != selected ||
            count != 0u64 || !(node.result is Value)) {
            return false
        }
        let body = symbol!.ir_body.get_child()
        return body != null && body!.program.get_parent() == node.function.get_parent()!.program.get_parent()
    }
    if kind is Call || kind is Local || kind is Borrow {
        if symbol == null || symbol!.semantic_type != selected {
            return false
        }
        if kind is Call {
            if !(node.result is Value) || !ir_valid_call(node, symbol!) {
                return false
            }
            let target: SemanticSymbol = symbol!
            var hook_owner = target.finalizer_owner.get_parent()
            if hook_owner == null {
                hook_owner = semantic_fragment_owner(target)
            }
            if hook_owner != null {
                return hook_owner == declaration
            }
            // Constructor effects assume self cannot alias an older object.
            if semantic_constructor(target) != null {
                let previous = node.parent.get_previous()
                return (previous != null && previous!.kind is NewObject && count != 0u64 &&
                    node.operands.get_first()!.definition.get_parent() == previous)
            }
            return true
        }
        return node.result is Address && ir_valid_storage(node, symbol!, declaration)
    }
    if kind is EnumPayload {
        if (symbol == null || !(symbol!.kind is SymbolKind.Field) ||
            selected == null || selected != symbol!.semantic_type ||
            !(node.result is Value) || count != 1u64) {
            return false
        }
        let fields = symbol!.field_scope.get_parent()
        if fields == null || fields != symbol!.scope.get_parent() {
            return false
        }
        let variant = fields!.class_owner.get_parent()
        let subject: IrNode = node.operands.get_first()!.definition.get_parent()!
        let nominal = subject.semantic_type.get_parent()
        return (subject.result is Value && nominal != null && nominal!.kind is Enum &&
            variant != null && variant!.kind is SymbolKind.Variant && variant!.semantic_type == nominal &&
            variant!.scope.get_parent()!.class_owner.get_parent() == nominal!.class_symbol.get_child())
    }
    if kind is EnumIs {
        if (symbol == null || !(symbol!.kind is SymbolKind.Variant) ||
            selected == null || !(selected!.kind is Bool) ||
            !(node.result is Value) || count != 1u64) {
            return false
        }
        let subject: IrNode = node.operands.get_first()!.definition.get_parent()!
        let nominal = subject.semantic_type.get_parent()
        return (subject.result is Value && nominal != null && nominal!.kind is Enum &&
            symbol!.semantic_type == nominal &&
            symbol!.scope.get_parent()!.class_owner.get_parent() == nominal!.class_symbol.get_child())
    }
    if kind is EnumValue {
        if (symbol == null || !(symbol!.kind is SymbolKind.Variant) ||
            selected == null || !(selected!.kind is Enum) || !(node.result is Value) ||
            symbol!.semantic_type != selected ||
            symbol!.scope.get_parent()!.class_owner.get_parent() != selected!.class_symbol.get_child()) {
            return false
        }
        // Persistent payloads cannot hide nonowning ordinary handles. Owned
        // payloads are admitted below only through explicit transfer operands.
        if semantic_ordinary_handle(selected!, null) {
            return false
        }
        let fields = symbol!.member_scope.get_child()!
        if count != fields.fields.get_length() {
            return false
        }
        var position = 0u64
        for slot in node.operands() {
            let item: IrNode = slot.definition.get_parent()!
            let component = fields.fields.get_at(position).semantic_type!
            if (!(item.result is Value) || item.semantic_type.get_parent() != component ||
                (semantic_owned_contents(component) && !(item.kind is Move))) {
                return false
            }
            position += 1u64
        }
        return true
    }
    if symbol != null {
        return false
    }
    if kind is Leave {
        return count == 0u64 && node.result is None
    }
    if kind is Region || kind is While || kind is Scope {
        return count == 0u64 && node.result is None
    }
    if kind is Constant {
        return count == 0u64 && node.result is Value && ir_valid_constant(node.literal, selected!.kind)
    }
    if kind is NewStruct || kind is NewTuple {
        let record: SemanticType = selected!
        if (!(node.result is Value) || (kind is NewTuple && !(record.kind is Tuple)) ||
            (kind is NewStruct && !(record.kind is Struct)) || count != semantic_part_count(record)) {
            return false
        }
        var index = 0u64
        for slot in node.operands() {
            let item: IrNode = slot.definition.get_parent()!
            let component = semantic_part(record, index)
            if (!(item.result is Value) || item.semantic_type.get_parent() != component ||
                (semantic_owned_contents(item.semantic_type.get_parent()!) && !(item.kind is Move))) {
                return false
            }
            index += 1u64
        }
        return true
    }
    if kind is BytesEqual {
        if !(node.result is Value && selected!.kind is ScalarKind.Bool && node.literal is Bytes && count == 1u64) {
            return false
        }
        let array = node.operands.get_first()!.definition.get_parent()!
        let array_type = array.semantic_type.get_parent()!
        return (array.result is Value && !(array.kind is Move) && array_type.kind is ScalarKind.Array &&
            array_type.element.get_parent()!.kind is ScalarKind.U8)
    }
    if kind is NewArray {
        if !(node.result is Value && selected!.kind is Array) {
            return false
        }
        let element = selected!.element.get_parent()!
        if !(node.literal is None) {
            return node.literal is Bytes && element.kind is ScalarKind.U8 && count == 0u64
        }
        for slot in node.operands() {
            let item: IrNode = slot.definition.get_parent()!
            if (!(item.result is Value) || item.semantic_type.get_parent() != element ||
                (semantic_owned_contents(element) && !(item.kind is Move))) {
                return false
            }
        }
        return true
    }
    if kind is NullPointer {
        return count == 0u64 && node.result is Value && selected != null && selected!.kind is NativePointer
    }
    if kind is NullHandle {
        return count == 0u64 && node.result is Value && selected != null && selected!.kind is Nullable
    }
    let mutation = kind is ArrayPush || kind is ArrayReserve || kind is ArrayResize || kind is ArrayTruncate
    let pair = mutation || kind is Store || kind is Binary || kind is SelectNative || kind is SelectIndex
    if count != (if pair { 2u64 } else { 1u64 }) {
        return false
    }
    let first: IrOperand = node.operands.get_first()!
    let input: IrNode = first.definition.get_parent()!
    let source = input.semantic_type.get_parent()!
    if indexed_union {
        if selected == null || !(node.result is Value && input.result is Value) || symbol != null {
            return false
        }
        let domain = if kind is UnionValue { selected! } else { source }
        match node.literal {
            Integer(negative, index) => {
                if !(domain.kind is Union) || negative || index >= domain.components.get_length() {
                    return false
                }
                let part = domain.components.get_at(index).target.get_parent()
                if kind is UnionValue {
                    return source == part && (!semantic_owned_contents(source) || input.kind is Move)
                }
                if kind is UnionIs {
                    return selected!.kind is Bool
                }
                return selected == part
            }
            default => { return false }
        }
    }
    if kind is WrapNullable || kind is UnwrapNullable {
        if (!(node.result is Value) || selected == null || !(input.result is Value) ||
            (ir_counted(source) && !(input.kind is Move || ir_observation(input)))) {
            return false
        }
        if kind is WrapNullable {
            return selected!.kind is Nullable && selected!.element.get_parent() == source
        }
        return source.kind is Nullable && source.element.get_parent() == selected
    }
    if kind is SelectTuple {
        if !(node.result is Address && source.kind is Tuple && (input.result is Address || input.result is Value)) {
            return false
        }
        match node.literal {
            Integer(negative, index) => {
                if negative || index >= source.components.get_length() {
                    return false
                }
                let position = source.components.get_at(index)
                return selected == position.target.get_parent()
            }
            default => { return false }
        }
    }
    if kind is AddressOf {
        return node.result is Address && selected == source && (input.result is Place || ir_array_temporary(input) || ((source.kind is Tuple || source.kind is Struct) && input.result is Value))
    }
    // Resolve a deferred field slot at the operation, not across intervening calls.
    let slot = input.result is Address || (input.kind is SelectField && input.result is Place)
    if kind is Ref {
        return (ir_counted(source) && (slot || ir_observation(input) || (input.result is Value && ir_owner(input))) &&
            node.result is Value && selected == source)
    }
    if kind is Unref {
        // Release an owner or replace a writable slot, never borrowed self.
        return (ir_counted(source) && node.result is None &&
            (ir_owner(input) || (!(input.kind is Local) && slot && !ir_participant_slot(input) && ir_writable(input))))
    }
    if kind is Move {
        if (!(node.result is Value) || source != selected || !ir_owner(input) ||
            node.uses.get_count() != 1u64) {
            return false
        }
        let use: IrOperand = node.uses.get_first()!
        let sink: IrNode = use.consumer.get_parent()!
        if sink.kind is WrapNullable || sink.kind is UnwrapNullable {
            return ir_counted(source)
        }
        return sink.kind is Call || sink.kind is EnumValue || sink.kind is UnionValue || sink.kind is NewTuple || sink.kind is NewStruct || sink.kind is NewArray || sink.kind is Return || sink.kind is Yield || ((sink.kind is Store || sink.kind is ArrayPush) && sink.operands.get_last() == use)
    }
    let record_source = source.kind is Tuple || source.kind is Struct
    let tagged_source = source.kind is Enum || source.kind is Union
    if kind is DropRecord || kind is DropEnum || kind is DropUnion || (kind is Copy && (record_source || tagged_source)) {
        if ((!(record_source || tagged_source)) || !semantic_owned_contents(source) ||
            !(input.result is Address || input.result is Place || ir_owner(input))) {
            return false
        }
        if kind is DropRecord || kind is DropEnum || kind is DropUnion {
            return (node.result is None && (ir_owner(input) || ir_writable(input)) &&
                ((kind is DropRecord && record_source) || (kind is DropEnum && source.kind is Enum) ||
                 (kind is DropUnion && source.kind is Union)))
        }
        return node.result is Value && selected == source
    }
    if kind is FreeArray || kind is Copy || kind is ArrayLength || kind is ArrayCapacity {
        if !(source.kind is Array) || !(input.result is Address || input.result is Place || ir_array_temporary(input)) {
            return false
        }
        if kind is FreeArray {
            // Read-only visit copies still own their backing and must release it.
            return node.result is None && (ir_owner(input) || ir_writable(input))
        }
        if kind is Copy {
            return node.result is Value && selected == source
        }
        return node.result is Value && selected!.kind is ScalarKind.U64
    }
    if kind is Load {
        if (semantic_aggregate(source.kind) || tagged_source) && semantic_owned_contents(source) {
            return false
        }
        return (input.result is Address || input.result is Place) && node.result is Value && selected == source
    }
    if pair {
        let last: IrOperand = node.operands.get_last()!
        let right: IrNode = last.definition.get_parent()!
        if !(right.result is Value) {
            return false
        }
        let other = right.semantic_type.get_parent()!
        if mutation {
            if !(node.result is Value && selected!.kind is Unit && input.result is Address && source.kind is Array &&
                ir_writable(input)) {
                return false
            }
            if kind is ArrayPush {
                return other == source.element.get_parent() && (!semantic_owned_contents(other) || right.kind is Move)
            }
            return semantic_integer_width(other.kind) != 0u64
        }
        if kind is SelectNative {
            return (node.result is Address && source.kind is NativePointer &&
                input.result is Value && right.result is Value && selected == source.element.get_parent() &&
                !(selected!.kind is Opaque) && semantic_integer_width(other.kind) != 0u64)
        }
        if kind is SelectIndex {
            return (node.result is Address && source.kind is Array &&
                (input.result is Address || input.result is Place || ir_array_temporary(input)) &&
                selected == source.element.get_parent() && semantic_integer_width(other.kind) != 0u64)
        }
        if kind is Store {
            return (node.result is None && (input.result is Address || input.result is Place) && source == other &&
                (input.kind is Local || ir_writable(input)) &&
                ((semantic_owned_contents(source) && !ir_participant_slot(input)) == (right.kind is Move)))
        }
        return (node.result is Value && input.result is Value &&
            ir_valid_binary(node.operation, source, other, selected!))
    }
    if !(input.result is Value) {
        return false
    }
    if kind is Return {
        if declaration.kind is Class {
            return node.result is None && source.kind is Unit
        }
        return (node.result is None && source == declaration.semantic_type &&
            (!semantic_owned_contents(source) || input.kind is Move))
    }
    if kind is Yield {
        let region: IrNode = node.parent.get_parent()!
        if !(node.result is None) || region.role is Body {
            return false
        }
        if region.role is Condition {
            return source.kind is Bool
        }
        let choice: IrNode = region.parent.get_parent()!
        return source == choice.semantic_type.get_parent() && (!semantic_owned_contents(source) || input.kind is Move)
    }
    if !(node.result is Value) {
        return false
    }
    if kind is If {
        return source.kind is Bool
    }
    let tag = node.operation
    if kind is Unary && selected == source {
        if tag is Not {
            return source.kind is Bool
        }
        if semantic_float(source.kind) {
            return tag is Subtract
        }
        return (tag is Subtract || tag is WrapSubtract) && semantic_integer_width(source.kind) != 0u64
    }
    if kind is Convert {
        if tag is Widen {
            return !(selected!.kind is Nullable) && semantic_can_widen(source, selected!)
        }
        if tag is Cast {
            return ((semantic_float(source.kind) || semantic_integer_width(source.kind) != 0u64) &&
                (semantic_float(selected!.kind) || semantic_integer_width(selected!.kind) != 0u64))
        }
        return (tag is WrapCast && semantic_integer_width(source.kind) != 0u64 &&
            semantic_integer_width(selected!.kind) != 0u64)
    }
    return false
}

// Each named writable borrow proves its own input. Follow only anonymous
// captures and projections here. Other operations may not yet have passed
// arity checking; reject missing inputs and cycles without trusting execution.
func ir_writable(address: IrNode) -> bool {
    var current = address
    var remaining = address.function.get_parent()!.nodes.get_count()
    while remaining != 0u32 {
        let symbol = current.symbol.get_parent()
        if current.kind is Global || current.kind is Local || current.kind is Borrow && symbol != null {
            return symbol != null && !symbol!.read_only_storage && !semantic_single_assignment(symbol!)
        }
        if !(current.kind is Borrow || current.kind is SelectIndex || current.kind is SelectTuple || current.kind is SelectStruct) {
            return current.kind is SelectNative || current.kind is SelectField || current.kind is AddressOf || ir_array_temporary(current)
        }
        let first = current.operands.get_first()
        if first == null {
            return false
        }
        current = first!.definition.get_parent()!
        remaining -= 1u32
    }
    return false
}

// Only an emitted function receives its parameters already initialized.
// An expanded producer has a signature too, but its inputs are local stores.
func ir_external_parameter(symbol: SemanticSymbol) -> bool {
    let function = symbol.parameter_function.get_parent()
    return function != null && function!.expansion.get_parent() == null
}

func ir_valid_storage(node: IrNode, symbol: SemanticSymbol, declaration: SemanticSymbol) -> bool {
    if symbol.ir_users.get_first() != node || symbol.ir_users.get_last() != node {
        return false
    }
    let borrowed = ir_borrowed_storage(symbol)
    if borrowed != (node.kind is Borrow) {
        return false
    }
    let count = node.operands.get_count()
    if symbol.kind is Parameter && ir_external_parameter(symbol) {
        return count == 0u64 && symbol.parameter_function.get_parent() == declaration
    }
    if (!(symbol.kind is Local) && !(symbol.kind is Parameter)) || count != (if borrowed { 1u64 } else { 0u64 }) {
        return false
    }
    if borrowed {
        let address: IrNode = node.operands.get_first()!.definition.get_parent()!
        if (!(address.result is Address) || address.semantic_type.get_parent() != symbol.semantic_type ||
            (!symbol.read_only_storage && !ir_writable(address))) {
            return false
        }
    }
    var scope = symbol.scope.get_parent()
    while scope != null && scope!.function.get_parent() == null {
        scope = scope!.lexical_parent.get_parent()
    }
    if scope == null {
        return false
    }
    let owner = scope!.function.get_parent()!
    if symbol.kind is Parameter && symbol.parameter_function.get_parent() != owner {
        return false
    }
    let expansion = owner.expansion.get_parent()
    if expansion == null {
        return owner == declaration
    }
    var parent = node.parent.get_parent()
    while parent != null {
        if parent!.kind is Scope && parent!.origin == expansion!.site.get_parent() {
            return true
        }
        parent = parent!.parent.get_parent()
    }
    return false
}

func ir_participant_call(call: IrNode, formal: SemanticSymbol, argument: IrNode) -> bool {
    // The visit already forbids destruction through later arguments and the
    // call. Only the child itself has this protection, not a projected field.
    if argument.kind is Load && argument.operands.get_count() == 1u64 {
        let address = argument.operands.get_first()!.definition.get_parent()
        if address != null && address!.kind is Local && address!.symbol.get_parent() != null {
            let binding = address!.symbol.get_parent()!.declaration.get_first()
            if binding != null && ir_visiting(call, formal.semantic_type, binding) {
                return true
            }
        }
    }
    let caller = call.function.get_parent()!
    let target = formal.parameter_function.get_parent()!
    return (caller.declaration.get_parent()!.application.get_parent() == target.application.get_parent() &&
        semantic_participant_slot(formal, target))
}

// A plain descriptor address would not protect backing across later inputs.
func ir_buffer_lease(node: IrNode) -> bool {
    if (!(node.kind is Borrow) || node.symbol.get_parent() != null ||
        node.uses.get_count() != 1u64 || !(node.semantic_type.get_parent()!.kind is ScalarKind.Array)) {
        return false
    }
    let use: IrOperand = node.uses.get_first()!
    let call: IrNode = use.consumer.get_parent()!
    return call.kind is Call && semantic_foreign(call.symbol.get_parent()!)
}

func ir_valid_call(node: IrNode, target: SemanticSymbol) -> bool {
    let function: IrFunction = node.function.get_parent()!
    if (!(target.kind is Function) || !ir_local_or_primitive(function.program.get_parent()!, target)) {
        return false
    }
    // An import has a checked parameter list, but no implementation scope or body.
    if (!semantic_foreign(target) && (target.function_scope.get_child() == null ||
        (target.builtin is None && target.ir_body.get_child() == null))) {
        return false
    }
    var input = node.operands.get_first()
    var parameter = target.parameters.get_first()
    while input != null && parameter != null {
        let slot: IrOperand = input!
        let argument: IrNode = slot.definition.get_parent()!
        let formal: SemanticSymbol = parameter!
        if argument.semantic_type.get_parent() != formal.semantic_type {
            return false
        }
        // A call observes protected handles without taking their ownership.
        if argument.kind is Move {
            return false
        }
        if (ir_counted(formal.semantic_type!) && !ir_borrowed_storage(formal) && !ir_owner(argument) &&
            !(ir_observation(argument) && ir_participant_call(node, formal, argument))) {
            // Generated teardown loads self under the runtime destruction hold.
            if (!(argument.kind is Load) || (target.finalizer_owner.get_parent() == null &&
                semantic_fragment_owner(target) == null)) {
                return false
            }
        }
        if (formal.semantic_type!.kind is ScalarKind.Array && semantic_foreign(target) &&
            !ir_buffer_lease(argument)) {
            return false
        }
        // A Place resolves at use. A borrowed argument must already be fixed.
        if ir_borrowed_storage(formal) {
            if !(argument.result is Address) {
                return false
            }
        } else if !(argument.result is Value) {
            return false
        }
        if (argument.result is Address && target.builtin is None &&
            !formal.read_only_storage && !ir_writable(argument)) {
            return false
        }
        input = slot.consumer.get_next()
        parameter = formal.parameter_function.get_next()
    }
    return input == null && parameter == null
}

func ir_valid_constant(literal: IrLiteral, kind: ScalarKind) -> bool {
    match literal {
        Bytes(spelling) => { return false }
        None => { return kind is Unit }
        Boolean(value) => { return kind is Bool }
        Floating(value) => {
            // The wide payload must already be rounded at the declared width.
            if !semantic_float(kind) || value - value != 0.0 {
                return false
            }
            return kind is F64 || (value as f32) == value
        }
        Integer(negative, magnitude) => {
            return semantic_represents(kind, IntegerConstant {
                present: true, negative: negative, magnitude: magnitude })
        }
    }
}

func ir_valid_binary(tag: IrOperator, left: SemanticType, right: SemanticType, result: SemanticType) -> bool {
    let integers = semantic_integer_width(left.kind) != 0u64 && semantic_integer_width(right.kind) != 0u64
    if semantic_float(left.kind) && semantic_float(right.kind) {
        if tag is Add || tag is Subtract || tag is Multiply || tag is Divide {
            return semantic_arithmetic_type(left, right) == result
        }
        return (result.kind is Bool && (tag is Equal || tag is NotEqual ||
            tag is Less || tag is LessEqual || tag is Greater || tag is GreaterEqual))
    }
    if tag is Equal || tag is NotEqual {
        return (result.kind is Bool && (integers || ((left.kind is Bool || left.kind is NativePointer) && right == left) ||
            semantic_same_class(left, right)))
    }
    if !integers {
        return false
    }
    if tag is Less || tag is LessEqual || tag is Greater || tag is GreaterEqual {
        return result.kind is Bool
    }
    if tag is LeftShift || tag is RightShift {
        return result == left
    }
    if (tag is Add || tag is Subtract || tag is Multiply || tag is Divide || tag is Remainder ||
        tag is WrapAdd || tag is WrapSubtract || tag is WrapMultiply ||
        tag is BitAnd || tag is BitOr || tag is BitXor) {
        return semantic_arithmetic_type(left, right) == result
    }
    return false
}

// Only storage can supply a Load. Count comparison operands, not consumers:
// the same holder can occur twice. Stop at the first possible effect, even
// after the last observation: the holder could delay a finalizer until cleanup.
func ir_simplify_ref(holder: IrNode) {
    let source = holder.operands.get_first()!.definition.get_parent()!
    if source.result is Value {
        return
    }
    var remaining = holder.uses.get_count()
    var cursor = holder.parent.get_next()
    while cursor != null {
        let step: IrNode = cursor!
        if step.kind is Unref {
            if remaining == 1u32 && step.operands.get_first()!.definition.get_parent() == holder {
                // Preserve the definition and all observation links in place.
                holder.kind = IrKind.Load
                step.destroy()
            }
            return
        }
        if step.kind is Binary {
            if step.operands.get_first()!.definition.get_parent() == holder {
                remaining -= 1u32
            }
            if step.operands.get_last()!.definition.get_parent() == holder {
                remaining -= 1u32
            }
        } else if !(step.kind is Load || step.kind is Constant || step.kind is NullHandle) {
            return
        }
        cursor = step.parent.get_next()
    }
}

func ir_simplify(program: IrProgram) {
    for function in program.functions() {
        for node in function.nodes() {
            function.in_flight.append(node)
        }
        // Never carry a successor across a rewrite that may delete it.
        while function.in_flight.get_first() != null {
            let pending = function.in_flight.get_first()!
            function.in_flight.remove(pending)
            if pending.kind is Ref {
                ir_simplify_ref(pending)
            }
        }
    }
}
