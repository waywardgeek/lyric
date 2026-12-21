package compiler
import common

// A C record parameter receives a snapshot, not a Lyric storage borrow.
func ir_native_record_input(symbol: SemanticSymbol) -> bool {
    if symbol.semantic_type == null || !(symbol.semantic_type!.kind is Struct) {
        return false
    }
    let target = symbol.parameter_function.parent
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
        return t.element.parent!.class_symbol.child!.counted_class
    }
    return t.kind is Class && t.class_symbol.child!.counted_class
}

// Only transparent aliases carry a slot policy through to a new address.
// A direct participant buffer is the one exception for indexed slots.
class IrNode {
    func is_participant_slot(self) -> bool {
        let function = self.function.parent!
        var current = self
        var indexed = false
        // Spend one function node per step to bound cycles without a preliminary count.
        var budget = function.nodes.first
        while budget != null {
            let base = current.operands.first
            let symbol = current.symbol.parent
            if (current.kind is SelectField || current.kind is Local ||
                (current.kind is Borrow && base == null)) {
                if symbol == null {
                    return false
                }
                if !(current.kind is SelectField) {
                    // A writable formal aliases the structural slot, not a copy.
                    return (!indexed && current.kind is Borrow && symbol!.kind is Parameter &&
                        semantic_participant_slot(symbol!, function.declaration.parent!))
                }
                if symbol!.application.parent == null {
                    return false
                }
                var declaration = function.declaration.parent!
                if current.origin != null {
                    let lexical = semantic_statement_function(current.origin!)
                    if lexical != null {
                        declaration = lexical!
                    }
                }
                if indexed {
                    let authority = semantic_authority(declaration)
                    return (symbol!.application.parent == authority.application.parent &&
                        semantic_managed_buffer(symbol!))
                }
                return semantic_participant_slot(symbol!, declaration)
            }
            // Follow the base through AddressOf without mistaking a nested
            // projection or the allocation itself for a borrowed child slot.
            if base == null {
                return false
            }
            let last = current.operands.last
            if current.kind is SelectIndex {
                if indexed || base == last || base!.consumer.next != last {
                    return false
                }
                indexed = true
            } else if (!(current.kind is Borrow || current.kind is AddressOf) || base != last) {
                return false
            }
            let input = base!.definition.parent
            if input == null || input!.function.parent != function {
                return false
            }
            current = input!
            budget = budget!.function.next
        }
        return false
    }
}

func ir_owning_binding(symbol: SemanticSymbol, function: IrFunction) -> bool {
    if symbol.semantic_type!.kind is Enum || symbol.semantic_type!.kind is Union {
        // Value parameters borrow the caller's protected snapshot. Local tagged
        // bindings own independently copied contents, not aggregate aliases.
        return (symbol.acquisition is Value && symbol.parameter_function.parent == null &&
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
    return true
}

class IrNode {
    func is_owner(self) -> bool {
        if self.kind is Local {
            let symbol = self.symbol.parent
            return symbol != null && symbol!.semantic_type != null && ir_owning_binding(symbol!, self.function.parent!)
        }
        if !(self.result is Value) {
            return false
        }
        // A value-producing store transfers the previous contents to its result.
        if self.kind is Store || self.kind is EnumPayload || self.kind is UnionPayload {
            return semantic_owned_contents(self.semantic_type.parent!)
        }
        if ir_counted(self.semantic_type.parent!) {
            if self.kind is WrapNullable || self.kind is UnwrapNullable {
                let first = self.operands.first
                return first != null && first!.definition.parent!.kind is Move
            }
            return (self.kind is Ref || self.kind is NewObject || self.kind is Call ||
                self.kind is CallInitializer || self.kind is If || self.kind is NullHandle)
        }
        let t = self.semantic_type.parent!
        if t.kind is Enum || t.kind is Union {
            return (semantic_owned_contents(t) && (self.kind is EnumValue || self.kind is UnionValue || self.kind is Copy ||
                self.kind is Call || self.kind is CallInitializer || self.kind is If))
        }
        if t.kind is Tuple || t.kind is Struct {
            return semantic_owned_contents(t) && (self.kind is NewStruct || self.kind is NewTuple || self.kind is Copy || self.kind is Call || self.kind is CallInitializer || self.kind is If)
        }
        return self.is_array_temporary()
    }

    // Each conversion is independently validated: its input must be a transfer
    // or another observation. Execution validation rules out definition cycles.
    func is_observation(self) -> bool {
        return (self.result is Value && (self.kind is Load ||
            ((self.kind is WrapNullable || self.kind is UnwrapNullable) && !self.is_owner())))
    }

    func is_array_temporary(self) -> bool {
        let kind = self.kind
        return (self.result is Value && self.semantic_type.parent!.kind is Array &&
            (kind is Store || kind is NewArray || kind is EnumPayload || kind is UnionPayload || kind is Copy || kind is Call || kind is CallInitializer || kind is If))
    }
}

// One attachment, not every structural field, holds a counted child.
func ir_membership(declaration: SemanticSymbol) -> RelationshipOperation {
    let operation = semantic_operation(declaration)
    if operation is None || !(declaration.application.parent!.policy is Refs) {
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
        cursor = node.parent.next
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
                site = site!.parent.parent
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
    let declaration = function.declaration.parent!
    let root: IrNode = function.body.child!
    var address = root.children.first
    var parameter = declaration.parameters.first
    while parameter != null {
        let formal: SemanticSymbol = parameter!
        if address == null || address!.symbol.parent != formal || !(formal.kind is Parameter) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing IR parameter address"))
        }
        let storage: IrNode = address!
        address = storage.parent.next
        parameter = formal.parameter_function.next
    }
    if !ir_valid_membership(declaration, address) {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid membership accounting order"))
    }
    let source = declaration.declaring_source.parent!
    let table = source.sources.parent!.types.parent!
    var cursor = function.nodes.first
    while cursor != null {
        let node: IrNode = cursor!
        let selected = node.semantic_type.parent
        if node.result is None {
            if selected != null {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Unexpected IR result type"))
            }
        } else if (selected == null || selected!.table.parent != table ||
            !(semantic_aggregate(selected!.kind) || selected!.kind is Enum || selected!.kind is Union || selected!.kind is Class || selected!.kind is Nullable || selected!.kind is Bool || selected!.kind is NativePointer || selected!.kind is Unit ||
            semantic_float(selected!.kind) || semantic_integer_width(selected!.kind) != 0u64)) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR result type"))
        } else if semantic_aggregate(selected!.kind) || selected!.kind is Enum || selected!.kind is Union || selected!.kind is Class || selected!.kind is Nullable {
            // Even an empty array needs the live policy of every nominal leaf.
            let program = function.program.parent!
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
                    let owner = record.class_symbol.child!
                    for syntax in owner.declaration.first!.children() {
                        if syntax.kind is SyntaxKind.Variant {
                            let variant = syntax.declared_symbol.parent
                            if (variant == null || !(variant!.kind is Variant) ||
                                variant!.semantic_type != record ||
                                variant!.scope.parent != owner.member_scope.child ||
                                variant!.member_scope.child == null) {
                                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR enum variant"))
                            }
                            let fields = variant!.member_scope.child!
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
        cursor = node.function.next
    }
    cursor = function.nodes.first
    while cursor != null {
        let node: IrNode = cursor!
        if node.kind is Leave {
            let target = node.target.parent
            var ancestor = node.parent.parent
            while ancestor != null && ancestor != target {
                ancestor = ancestor!.parent.parent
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
        cursor = node.function.next
    }
    return Result<unit>.Ok(())
}

// The existing output membership records which compound types are pending or
// already visited. Array indirection does not hide nominal payload dependencies.
func ir_nominal_component(component: SemanticType, function: IrFunction) -> Result<unit> {
    let leaf = semantic_array_leaf(component)
    ir_live_nominal(leaf, function)?
    if (leaf.kind is Tuple || leaf.kind is Struct || leaf.kind is Enum || leaf.kind is Union) && leaf.type_output.parent == null {
        function.program.parent!.output_types.append(leaf)
    }
    return Result<unit>.Ok(())
}

func ir_package_scope(analysis: SemanticAnalysis, symbol: SemanticSymbol) -> bool {
    let scope = symbol.scope.parent
    if scope == null || scope!.analysis.parent != analysis {
        return false
    }
    let group = scope!.logical_package.parent
    return group != null && group!.run.parent == analysis
}

func ir_live_nominal(leaf: SemanticType, function: IrFunction) -> Result<unit> {
    if leaf.kind is Struct || leaf.kind is Enum {
        let symbol = leaf.class_symbol.child
        let program = function.program.parent!
        let analysis = program.analysis.parent!
        if (symbol == null ||
            !((leaf.kind is Struct && symbol!.kind is Struct) || (leaf.kind is Enum && symbol!.kind is Enum)) ||
            symbol!.semantic_type != leaf || symbol!.declaration.first == null ||
            symbol!.scope.parent == null || symbol!.member_scope.child == null) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR nominal type"))
        }
        if !ir_package_scope(analysis, symbol!) {
            let instance = symbol!.specialization.parent
            if (instance == null || instance!.discovery.parent != analysis ||
                symbol!.scope.parent!.instance.parent != instance ||
                instance!.template.parent == null ||
                (leaf.kind is Struct && !(instance!.template.parent!.kind is StructTemplate)) ||
                (leaf.kind is Enum && !(instance!.template.parent!.kind is EnumTemplate)) ||
                !ir_package_scope(analysis, instance!.template.parent!)) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid IR specialized nominal type"))
            }
        }
    }
    if leaf.kind is Nullable {
        let base = leaf.element.parent
        if (base == null || !(base!.kind is Class) ||
            base!.table.parent != leaf.table.parent) {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid nullable base"))
        }
        return ir_live_nominal(base!, function)
    }
    if leaf.kind is Class {
        let owner = leaf.class_symbol.child
        // Permanent classes have no teardown body to witness program ownership.
        if owner != null && owner!.permanent_class {
            if (owner!.semantic_type != leaf || owner!.ir_body.child != null ||
                !ir_same_analysis(function.program.parent!, owner!)) {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid permanent IR class"))
            }
            return Result<unit>.Ok(())
        }
        if owner == null || owner!.ir_body.child == null {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Detached IR class type"))
        }
        let body: IrFunction = owner!.ir_body.child!
        if body.program.parent != function.program.parent {
            return Result<unit>.Err(Status.error(StatusCode.Internal, "Foreign IR class type"))
        }
    }
    return Result<unit>.Ok(())
}

class IrNode {
    // Validation cannot assume a well-formed selector or a connected target.
    func indexed_component(self, domain: SemanticType) -> SemanticType? {
        match self.literal {
            Integer(negative, index) => {
                if negative || index >= domain.components.get_length() {
                    return null
                }
                return domain.components.get_at(index).target.parent
            }
            default => { return null }
        }
    }
}

func ir_valid_operation(node: IrNode, declaration: SemanticSymbol) -> bool {
    let kind = node.kind
    let selected = node.semantic_type.parent
    if (selected != null && selected!.kind is Array &&
        !(node.is_array_temporary() || kind is Borrow || kind is AddressOf || kind is Local || kind is Global || kind is StaticConstant ||
            kind is Move ||
            kind is SelectNative || kind is SelectIndex || kind is SelectTuple || kind is SelectStruct || kind is SelectField)) {
        return false
    }
    let symbol = node.symbol.parent
    // Operand slots form a linked list. Check fixed shapes at the ends;
    // check variable shapes as we visit their values.
    let head = node.operands.first
    let empty = head == null
    let single = !empty && head == node.operands.last
    let indexed_union = kind is UnionValue || kind is UnionIs || kind is UnionPayload
    if !(kind is Constant || kind is NewArray || kind is BytesEqual || kind is SelectTuple || indexed_union) && !(node.literal is None) {
        return false
    }
    if !(kind is Unary || kind is Binary || kind is Convert) && !(node.operation is None) {
        return false
    }
    if kind is MembershipRetain || kind is MembershipRelease {
        let function = node.function.parent!
        if (!(node.result is None) || symbol != null || !single ||
            node.parent.parent != function.body.child || ir_membership(declaration) is None) {
            return false
        }
        let child = semantic_operation_child(declaration)!
        return head!.definition.parent == child.ir_users.first
    }
    if kind is Global || kind is StaticConstant {
        let program = node.function.parent!.program.parent!
        let analysis = program.analysis.parent
        return (empty && node.result is Address && selected != null &&
            symbol != null && symbol!.semantic_type == selected &&
            ((kind is Global && symbol!.kind is SymbolKind.Global) ||
             (kind is StaticConstant && symbol!.kind is SymbolKind.Constant && symbol!.read_only_storage)) &&
            analysis != null && ir_package_scope(analysis!, symbol!))
    }
    if kind is Local && symbol == null {
        // A traversal counter is private IR storage, not a source binding.
        if selected != null && selected!.kind is ScalarKind.U64 {
            let site = node.origin
            return (empty && node.result is Address && site != null &&
                site!.kind is SyntaxKind.For && site!.expansion.child == null)
        }
        return (declaration.kind is Class && empty && node.result is Address &&
            selected == declaration.semantic_type &&
            node == node.function.parent!.body.child!.children.first)
    }
    if kind is NewObject {
        if (!empty || !(node.result is Value) || symbol == null ||
            !(symbol!.kind is Class) || symbol!.nominal_type.parent != selected) {
            return false
        }
        // Do not publish an allocation without its initialization. The call
        // checks the reverse direction, including its actual receiver.
        let next = node.parent.next
        if next == null || !(next!.kind is Call) {
            return false
        }
        let call: IrNode = next!
        let target = call.symbol.parent
        return target != null && target!.kind is Function && semantic_constructor(target!) == symbol
    }
    if kind is DestroyObject {
        if (symbol == null || !(symbol!.kind is Class) || symbol!.counted_class ||
            !single || !(node.result is Value && selected!.kind is Unit)) {
            return false
        }
        let receiver: IrNode = head!.definition.parent!
        return receiver.result is Value && receiver.semantic_type.parent == symbol!.nominal_type.parent
    }
    if kind is ReclaimObject {
        return (declaration.kind is Class && symbol == declaration && node.result is None &&
            single && head!.definition.parent ==
                node.function.parent!.body.child!.children.first)
    }
    if kind is SelectField || kind is SelectStruct {
        if (symbol == null || !(symbol!.kind is Field) || selected != symbol!.semantic_type ||
            !single) {
            return false
        }
        let receiver: IrNode = head!.definition.parent!
        let physical = symbol!.field_scope.parent
        if physical == null { return false }
        let owner = physical!.class_owner.parent
        if kind is SelectStruct {
            return (owner != null && owner!.kind is Struct && node.result is Address &&
                symbol!.field_scope.parent == owner!.member_scope.child &&
                (receiver.result is Value || receiver.result is Address) &&
                receiver.semantic_type.parent == owner!.nominal_type.parent)
        }
        return (node.result is Place && receiver.result is Value && owner != null && owner!.kind is Class &&
            receiver.semantic_type.parent == owner!.nominal_type.parent)
    }
    if kind is Borrow && symbol == null {
        if !single || !(node.result is Address) { return false }
        let captured: IrNode = head!.definition.parent!
        return captured.result is Address && captured.semantic_type.parent == selected
    }
    if kind is CallInitializer {
        if (symbol == null || !(symbol!.kind is Field) || symbol!.semantic_type != selected ||
            !empty || !(node.result is Value)) {
            return false
        }
        let body = symbol!.ir_body.child
        return body != null && body!.program.parent == node.function.parent!.program.parent
    }
    if kind is Spawn {
        if (!(node.result is None) || selected != null || symbol == null) {
            return false
        }
        let target: SemanticSymbol = symbol!
        if (!(target.kind is Function) || target.semantic_type == null ||
            !(target.semantic_type!.kind is ScalarKind.Unit) ||
            target.ir_body.child == null || target.finalizer_owner.parent != null) {
            return false
        }
        // A queued invocation takes values, never a caller's address.
        // Managed values cross this boundary exactly once by move.
        var parameter = target.parameters.first
        for slot in node.operands() {
            if parameter == null {
                return false
            }
            let formal: SemanticSymbol = parameter!
            let argument: IrNode = slot.definition.parent!
            if (formal.acquisition is Ref || !(argument.result is Value) ||
                argument.semantic_type.parent != formal.semantic_type) {
                return false
            }
            let moved = argument.kind is Move
            if moved != semantic_owned_contents(formal.semantic_type!) {
                return false
            }
            parameter = formal.parameter_function.next
        }
        return (parameter == null && target.ir_body.child!.program.parent == node.function.parent!.program.parent &&
            semantic_fragment_owner(target) == null && semantic_constructor(target) == null)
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
            var hook_owner = target.finalizer_owner.parent
            if hook_owner == null {
                hook_owner = semantic_fragment_owner(target)
            }
            if hook_owner != null {
                return hook_owner == declaration
            }
            // Constructor effects assume self cannot alias an older object.
            if semantic_constructor(target) != null {
                let previous = node.parent.previous
                return (previous != null && previous!.kind is NewObject && !empty &&
                    head!.definition.parent == previous)
            }
            return true
        }
        return node.result is Address && ir_valid_storage(node, symbol!, declaration)
    }
    if kind is EnumPayload {
        if (symbol == null || !(symbol!.kind is SymbolKind.Field) ||
            selected == null || selected != symbol!.semantic_type ||
            !(node.result is Value) || !single) {
            return false
        }
        let fields = symbol!.field_scope.parent
        if fields == null || fields != symbol!.scope.parent {
            return false
        }
        let variant = fields!.class_owner.parent
        let subject: IrNode = head!.definition.parent!
        let nominal = subject.semantic_type.parent
        return (subject.result is Value && nominal != null && nominal!.kind is Enum &&
            variant != null && variant!.kind is SymbolKind.Variant && variant!.semantic_type == nominal &&
            variant!.scope.parent!.class_owner.parent == nominal!.class_symbol.child)
    }
    if kind is EnumIs {
        if (symbol == null || !(symbol!.kind is SymbolKind.Variant) ||
            selected == null || !(selected!.kind is Bool) ||
            !(node.result is Value) || !single) {
            return false
        }
        let subject: IrNode = head!.definition.parent!
        let nominal = subject.semantic_type.parent
        return (subject.result is Value && nominal != null && nominal!.kind is Enum &&
            symbol!.semantic_type == nominal &&
            symbol!.scope.parent!.class_owner.parent == nominal!.class_symbol.child)
    }
    if kind is EnumValue {
        if (symbol == null || !(symbol!.kind is SymbolKind.Variant) ||
            selected == null || !(selected!.kind is Enum) || !(node.result is Value) ||
            symbol!.semantic_type != selected ||
            symbol!.scope.parent!.class_owner.parent != selected!.class_symbol.child) {
            return false
        }
        // Persistent payloads cannot hide nonowning ordinary handles. Owned
        // payloads are admitted below only through explicit transfer operands.
        if semantic_ordinary_handle(selected!, null) {
            return false
        }
        let fields = symbol!.member_scope.child!
        let field_count = fields.fields.get_length()
        var position = 0u64
        for slot in node.operands() {
            if position >= field_count {
                return false
            }
            let item: IrNode = slot.definition.parent!
            let component = fields.fields.get_at(position).semantic_type!
            if (!(item.result is Value) || item.semantic_type.parent != component ||
                (semantic_owned_contents(component) && !(item.kind is Move))) {
                return false
            }
            position += 1u64
        }
        return position == field_count
    }
    if symbol != null {
        return false
    }
    if kind is Leave {
        return empty && node.result is None
    }
    if kind is Region || kind is While || kind is Scope {
        return empty && node.result is None
    }
    if kind is Constant {
        return empty && node.result is Value && ir_valid_constant(node.literal, selected!.kind)
    }
    if kind is NewStruct || kind is NewTuple {
        let record: SemanticType = selected!
        if (!(node.result is Value) || (kind is NewTuple && !(record.kind is Tuple)) ||
            (kind is NewStruct && !(record.kind is Struct))) {
            return false
        }
        let part_count = semantic_part_count(record)
        var index = 0u64
        for slot in node.operands() {
            if index >= part_count {
                return false
            }
            let item: IrNode = slot.definition.parent!
            let component = semantic_part(record, index)
            if (!(item.result is Value) || item.semantic_type.parent != component ||
                (semantic_owned_contents(item.semantic_type.parent!) && !(item.kind is Move))) {
                return false
            }
            index += 1u64
        }
        return index == part_count
    }
    if kind is BytesEqual {
        if !(node.result is Value && selected!.kind is ScalarKind.Bool && node.literal is Bytes && single) {
            return false
        }
        let array = head!.definition.parent!
        let array_type = array.semantic_type.parent!
        return (array.result is Value && !(array.kind is Move) && array_type.kind is ScalarKind.Array &&
            array_type.element.parent!.kind is ScalarKind.U8)
    }
    if kind is NewArray {
        if !(node.result is Value && selected!.kind is Array) {
            return false
        }
        let element = selected!.element.parent!
        if !(node.literal is None) {
            return node.literal is Bytes && element.kind is ScalarKind.U8 && empty
        }
        for slot in node.operands() {
            let item: IrNode = slot.definition.parent!
            if (!(item.result is Value) || item.semantic_type.parent != element ||
                (semantic_owned_contents(element) && !(item.kind is Move))) {
                return false
            }
        }
        return true
    }
    if kind is NullPointer {
        return empty && node.result is Value && selected != null && selected!.kind is NativePointer
    }
    if kind is NullHandle {
        return empty && node.result is Value && selected != null && selected!.kind is Nullable
    }
    let mutation = kind is ArrayPush || kind is ArrayReserve || kind is ArrayResize || kind is ArrayTruncate
    let pair = mutation || kind is Store || kind is Binary || kind is SelectNative || kind is SelectIndex
    if pair {
        if empty || single || head!.consumer.next != node.operands.last {
            return false
        }
    } else if !single {
        return false
    }
    let first: IrOperand = head!
    let input: IrNode = first.definition.parent!
    let source = input.semantic_type.parent!
    if indexed_union {
        if selected == null || !(node.result is Value && input.result is Value) || symbol != null {
            return false
        }
        let domain = if kind is UnionValue { selected! } else { source }
        if !(domain.kind is Union) {
            return false
        }
        let part = node.indexed_component(domain)
        if part == null {
            return false
        }
        if kind is UnionValue {
            return source == part && (!semantic_owned_contents(source) || input.kind is Move)
        }
        if kind is UnionIs {
            return selected!.kind is Bool
        }
        return selected == part
    }
    if kind is WrapNullable || kind is UnwrapNullable {
        if (!(node.result is Value) || selected == null || !(input.result is Value) ||
            (ir_counted(source) && !(input.kind is Move || input.is_observation()))) {
            return false
        }
        if kind is WrapNullable {
            return selected!.kind is Nullable && selected!.element.parent == source
        }
        return source.kind is Nullable && source.element.parent == selected
    }
    if kind is SelectTuple {
        if !(node.result is Address && source.kind is Tuple && (input.result is Address || input.result is Value)) {
            return false
        }
        return selected != null && selected == node.indexed_component(source)
    }
    if kind is AddressOf {
        // Channel sends lend the freshly constructed delivery, not its payload.
        let delivery = input.kind is EnumValue && source.kind is Enum
        return (node.result is Address && selected == source &&
            (input.result is Place || input.is_array_temporary() ||
            ((source.kind is Tuple || source.kind is Struct || delivery) && input.result is Value)))
    }
    // Resolve a deferred field slot at the operation, not across intervening calls.
    let slot = input.result is Address || (input.kind is SelectField && input.result is Place)
    if kind is Preserve {
        if !(input.kind is Load) || input.operands.first == null {
            return false
        }
        let binding = input.operands.first!.definition.parent!
        if !(binding.kind is Local) || binding.symbol.parent == null {
            return false
        }
        let preserved_symbol = binding.symbol.parent!
        return (source.kind is Class && semantic_ordinary_handle(source, null) &&
            !preserved_symbol.mutable_binding && preserved_symbol.acquisition is Acquisition.Value &&
            (preserved_symbol.kind is SymbolKind.Local || preserved_symbol.kind is SymbolKind.Parameter) &&
            input.result is Value && node.result is Value && selected == source)
    }
    if kind is Restore {
        return (input.kind is Preserve && source.kind is Class &&
            node.result is None && selected == null)
    }
    if kind is Ref {
        return (ir_counted(source) && (slot || input.is_observation() || (input.result is Value && input.is_owner())) &&
            node.result is Value && selected == source)
    }
    if kind is Unref {
        // Release an owner or replace a writable slot, never borrowed self.
        return (ir_counted(source) && node.result is None &&
            (input.is_owner() || (!(input.kind is Local) && slot && !input.is_participant_slot() && input.is_writable())))
    }
    if kind is Move {
        if (!(node.result is Value) || source != selected || !input.is_owner() ||
            !node.has_single_use()) {
            return false
        }
        let use: IrOperand = node.uses.first!
        return use.matches_move_shape(source)
    }
    let record_source = source.kind is Tuple || source.kind is Struct
    let tagged_source = source.kind is Enum || source.kind is Union
    if kind is DropRecord || kind is DropEnum || kind is DropUnion || (kind is Copy && (record_source || tagged_source)) {
        if ((!(record_source || tagged_source)) || !semantic_owned_contents(source) ||
            !(input.result is Address || input.result is Place || input.is_owner())) {
            return false
        }
        if kind is DropRecord || kind is DropEnum || kind is DropUnion {
            return (node.result is None && (input.is_owner() || input.is_writable()) &&
                ((kind is DropRecord && record_source) || (kind is DropEnum && source.kind is Enum) ||
                 (kind is DropUnion && source.kind is Union)))
        }
        return node.result is Value && selected == source
    }
    if kind is FreeArray || kind is Copy || kind is ArrayLength || kind is ArrayCapacity {
        if !(source.kind is Array) || !(input.result is Address || input.result is Place || input.is_array_temporary()) {
            return false
        }
        if kind is FreeArray {
            // Read-only visit copies still own their backing and must release it.
            return node.result is None && (input.is_owner() || input.is_writable())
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
        let last: IrOperand = node.operands.last!
        let right: IrNode = last.definition.parent!
        // Structural equality reads selected storage without taking ownership.
        if kind is Binary && semantic_structural(source.kind) {
            return (node.result is Value &&
                (input.result is Value || input.result is Address || input.result is Place) &&
                (right.result is Value || right.result is Address || right.result is Place) &&
                ir_valid_binary(node.operation, source, right.semantic_type.parent!, selected!))
        }
        if !(right.result is Value) {
            return false
        }
        let other = right.semantic_type.parent!
        if mutation {
            if !(node.result is Value && selected!.kind is Unit && input.result is Address && source.kind is Array &&
                input.is_writable()) {
                return false
            }
            if kind is ArrayPush {
                return other == source.element.parent && (!semantic_owned_contents(other) || right.kind is Move)
            }
            return semantic_integer_width(other.kind) != 0u64
        }
        if kind is SelectNative {
            return (node.result is Address && source.kind is NativePointer &&
                input.result is Value && right.result is Value && selected == source.element.parent &&
                !(selected!.kind is Opaque) && semantic_integer_width(other.kind) != 0u64)
        }
        if kind is SelectIndex {
            return (node.result is Address && source.kind is Array &&
                (input.result is Address || input.result is Place || input.is_array_temporary()) &&
                selected == source.element.parent && semantic_integer_width(other.kind) != 0u64)
        }
        if kind is Store {
            let exchange = (node.result is Value && selected == source && !input.is_participant_slot())
            return ((node.result is None || exchange) && (input.result is Address || input.result is Place) && source == other &&
                (input.kind is Local || input.is_writable()) &&
                ((semantic_owned_contents(source) && !input.is_participant_slot()) == (right.kind is Move)))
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
        let region: IrNode = node.parent.parent!
        if !(node.result is None) || region.role is Body {
            return false
        }
        if region.role is Condition {
            return source.kind is Bool
        }
        let choice: IrNode = region.parent.parent!
        return source == choice.semantic_type.parent && (!semantic_owned_contents(source) || input.kind is Move)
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
class IrNode {
    func is_writable(self) -> bool {
        var current = self
        // Spend one function node per step to bound cycles without a preliminary count.
        var budget = self.function.parent!.nodes.first
        while budget != null {
            let symbol = current.symbol.parent
            if current.kind is Global || current.kind is Local || current.kind is Borrow && symbol != null {
                return symbol != null && !symbol!.read_only_storage && !semantic_single_assignment(symbol!)
            }
            if !(current.kind is Borrow || current.kind is SelectIndex || current.kind is SelectTuple || current.kind is SelectStruct) {
                return current.kind is SelectNative || current.kind is SelectField || current.kind is AddressOf || current.is_array_temporary()
            }
            let first = current.operands.first
            if first == null {
                return false
            }
            current = first!.definition.parent!
            budget = budget!.function.next
        }
        return false
    }
}

// Only an emitted function receives its parameters already initialized.
// An expanded producer has a signature too, but its inputs are local stores.
func ir_external_parameter(symbol: SemanticSymbol) -> bool {
    let function = symbol.parameter_function.parent
    return function != null && function!.expansion.parent == null
}

func ir_valid_storage(node: IrNode, symbol: SemanticSymbol, declaration: SemanticSymbol) -> bool {
    if symbol.ir_users.first != node || symbol.ir_users.last != node {
        return false
    }
    let borrowed = ir_borrowed_storage(symbol)
    if borrowed != (node.kind is Borrow) {
        return false
    }
    let input = node.operands.first
    if symbol.kind is Parameter && ir_external_parameter(symbol) {
        return input == null && symbol.parameter_function.parent == declaration
    }
    if !(symbol.kind is Local) && !(symbol.kind is Parameter) {
        return false
    }
    if borrowed {
        if input == null || input != node.operands.last {
            return false
        }
        let address: IrNode = input!.definition.parent!
        if (!(address.result is Address) || address.semantic_type.parent != symbol.semantic_type ||
            (!symbol.read_only_storage && !address.is_writable())) {
            return false
        }
    } else if input != null {
        return false
    }
    var scope = symbol.scope.parent
    while scope != null && scope!.function.parent == null {
        scope = scope!.lexical_parent.parent
    }
    if scope == null {
        return false
    }
    let owner = scope!.function.parent!
    if symbol.kind is Parameter && symbol.parameter_function.parent != owner {
        return false
    }
    let expansion = owner.expansion.parent
    if expansion == null {
        return owner == declaration
    }
    var parent = node.parent.parent
    while parent != null {
        if parent!.kind is Scope && parent!.origin == expansion!.site.parent {
            return true
        }
        parent = parent!.parent.parent
    }
    return false
}

class IrOperand {
    func matches_move_shape(self, source: SemanticType) -> bool {
        let sink: IrNode = self.consumer.parent!
        if sink.kind is WrapNullable || sink.kind is UnwrapNullable {
            return ir_counted(source)
        }
        if sink.kind is Store || sink.kind is ArrayPush {
            return sink.operands.last == self
        }
        // The consumer checks the contract: ordinary calls reject moved
        // arguments, while spawn requires a move for each owned value.
        return (sink.kind is Call || sink.kind is Spawn ||
            sink.kind is EnumValue || sink.kind is UnionValue ||
            sink.kind is NewTuple || sink.kind is NewStruct || sink.kind is NewArray ||
            sink.kind is Return || sink.kind is Yield)
    }
}

class IrNode {
    // Two operand slots on one consumer are still two uses.
    func has_single_use(self) -> bool {
        let first = self.uses.first
        return first != null && first == self.uses.last
    }

    // A plain descriptor address would not protect backing across later inputs.
    func is_buffer_lease(self) -> bool {
        if (!(self.kind is Borrow) || self.symbol.parent != null ||
            !self.has_single_use() || !(self.semantic_type.parent!.kind is ScalarKind.Array)) {
            return false
        }
        let use: IrOperand = self.uses.first!
        let call: IrNode = use.consumer.parent!
        return call.kind is Call && semantic_foreign(call.symbol.parent!)
    }

    // A counted value local owns its handle, or borrows the caller's protected
    // snapshot for the whole invocation. Never follow aliases or projections.
    func is_stable_snapshot(self) -> bool {
        if !(self.kind is Local) || self.symbol.parent == null {
            return false
        }
        let symbol = self.symbol.parent!
        return !symbol.mutable_binding && symbol.acquisition is Value
    }
}

func ir_valid_call(node: IrNode, target: SemanticSymbol) -> bool {
    let function: IrFunction = node.function.parent!
    if (!(target.kind is Function) || !ir_local_or_primitive(function.program.parent!, target)) {
        return false
    }
    // An import has a checked parameter list, but no implementation scope or body.
    let foreign_call = semantic_foreign(target)
    if (!foreign_call && (target.function_scope.child == null ||
        (target.builtin is None && target.ir_body.child == null))) {
        return false
    }
    var input = node.operands.first
    var parameter = target.parameters.first
    while input != null && parameter != null {
        let slot: IrOperand = input!
        let argument: IrNode = slot.definition.parent!
        let formal: SemanticSymbol = parameter!
        if argument.semantic_type.parent != formal.semantic_type {
            return false
        }
        // A call observes protected handles without taking their ownership.
        if argument.kind is Move {
            return false
        }
        let borrowed = ir_borrowed_storage(formal)
        if (ir_counted(formal.semantic_type!) && !borrowed && !argument.is_owner() &&
            !(argument.kind is Load && argument.operands.first != null &&
                argument.operands.first!.definition.parent!.is_stable_snapshot())) {
            // Generated teardown loads self under the runtime destruction hold.
            if (!(argument.kind is Load) || (target.finalizer_owner.parent == null &&
                semantic_fragment_owner(target) == null)) {
                return false
            }
        }
        if (formal.semantic_type!.kind is ScalarKind.Array && foreign_call &&
            !argument.is_buffer_lease()) {
            return false
        }
        // A Place resolves at use. A borrowed argument must already be fixed.
        if borrowed {
            if !(argument.result is Address) {
                return false
            }
        } else if !(argument.result is Value) {
            return false
        }
        if (argument.result is Address && target.builtin is None &&
            !formal.read_only_storage && !argument.is_writable()) {
            return false
        }
        input = slot.consumer.next
        parameter = formal.parameter_function.next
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
        return (result.kind is Bool && (integers || ((left.kind is Bool || left.kind is NativePointer ||
            semantic_structural(left.kind)) && right == left) ||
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

// Only storage can supply a Load. Count operands, not consumers: the same
// holder can occur twice. Calls observe, never consume, their value inputs.
// Only a stable binding survives arbitrary call effects and sibling releases.
// Keep checking through cleanup: even an unused holder can delay a finalizer.
class IrNode {
    func simplify_ref(self) -> bool {
        let source = self.operands.first!.definition.parent!
        if source.result is Value {
            return false
        }
        let stable = source.is_stable_snapshot()
        var remaining = self.uses.get_count()
        var cursor = self.parent.next
        while cursor != null {
            let step: IrNode = cursor!
            if step.kind is Unref {
                let released = step.operands.first!.definition.parent!
                if released == self {
                    if remaining == 1u32 {
                        // Preserve the definition and all observation links in place.
                        self.kind = IrKind.Load
                        step.destroy()
                        return true
                    }
                    return false
                }
                if !stable || released == source {
                    return false
                }
            } else if step.kind is Binary || (stable && step.kind is Call) {
                for slot in step.operands() {
                    if slot.definition.parent == self {
                        remaining -= 1u32
                    }
                }
            } else if step.kind is Call && remaining == 1u32 {
                // The comparison already consumed the handle. The built-in
                // assertion only checks its Boolean result or traps.
                let target = step.symbol.parent
                if target == null || !(target!.builtin is Assert) {
                    return false
                }
            } else if stable && (step.kind is NewArray || step.kind is AddressOf || step.kind is FreeArray) {
                // A sibling byte literal owns bytes, never the protected handle.
                // Keep its allocation, address and cleanup in execution order.
                var literal = step
                if !(step.kind is NewArray) {
                    literal = step.operands.first!.definition.parent!
                }
                if !(literal.kind is NewArray && literal.literal is Bytes) {
                    return false
                }
            } else if !(step.kind is Load || step.kind is Constant || step.kind is NullHandle ||
                (stable && step.kind is Ref)) {
                return false
            }
            cursor = step.parent.next
        }
        return false
    }
}

func ir_simplify(program: IrProgram) {
    for function in program.functions() {
        // Simplifying a later argument can expose an earlier pair. Each
        // successful rewrite consumes a Ref and never introduces another.
        var changed = true
        while changed {
            changed = false
            for node in function.nodes() {
                if node.kind is Ref {
                    function.in_flight.append(node)
                }
            }
            // Never carry a successor across a rewrite that may delete it.
            while function.in_flight.first != null {
                let pending = function.in_flight.first!
                function.in_flight.remove(pending)
                // The rewrite may destroy a node. Use its result, not a saved handle.
                if pending.simplify_ref() {
                    changed = true
                }
            }
        }
    }
}
