package compiler
import "common"

func ir_member_owner(symbol: SemanticSymbol) -> SemanticSymbol? {
    let role = symbol.contributor.get_parent()
    if role != null {
        return role!.concrete.get_parent()
    }
    return symbol.scope.get_parent()!.class_owner.get_parent()
}

// Only validation is fallible. Keep every label within this non-destructive
// pass, including the identities of builtins which have no source body.
func ir_inspect(program: IrProgram, var output: [u8]) -> Result<unit> {
    output.truncate(0u64)
    ir_check(program)?
    ir_write_checked(program, output)
    return Result<unit>.Ok(())
}

func ir_write_checked(program: IrProgram, var output: [u8]) {
    var last = ir_labels(program, false)
    append_text(output, "{\"format\":\"lyric-ir-1\",\"unsafe\":")
    if program.analysis.get_parent()!.compilation.get_parent()!.unsafe_mode {
        append_text(output, "true")
    } else {
        append_text(output, "false")
    }
    append_text(output, ",\"functions\":[")
    var current = program.functions.get_first()
    while current != null {
        let function: IrFunction = current!
        let declaration = function.declaration.get_parent()!
        let source = declaration.declaring_source.get_parent()!
        let root: IrNode = function.body.get_child()!
        var owner = ir_member_owner(declaration)
        if declaration.kind is Class {
            owner = declaration
            append_text(output, "{\"kind\":\"Destruction\",\"name\":")
        } else if declaration.kind is Field {
            append_text(output, "{\"kind\":\"Initializer\",\"name\":")
        } else {
            append_text(output, "{\"kind\":\"Source\",\"name\":")
        }
        append_json(output, declaration.name.get_name())
        append_text(output, ",\"symbolId\":")
        append_number(output, declaration.output_id)
        append_text(output, ",\"ownerClass\":")
        ir_write_class(output, owner)
        // A label changes the lookup scope, not the receiver's physical owner.
        // Generated destruction borrows even without a source parameter list.
        let first = declaration.parameters.get_first()
        let instance = owner != null && first != null && first!.name == `self`
        if declaration.kind is Class || instance {
            append_text(output, ",\"borrowedReceiver\":true,\"body\":")
        } else {
            append_text(output, ",\"borrowedReceiver\":false,\"body\":")
        }
        append_number(output, root.output_id)
        append_text(output, ",\"nodes\":[")
        var item = function.nodes.get_first()
        while item != null {
            let node: IrNode = item!
            ir_write_node(output, program, source, node)
            item = node.function.get_next()
            if item != null {
                output.push(44u8)
            }
        }
        append_text(output, "]}")
        current = function.program.get_next()
        if current != null {
            output.push(44u8)
        }
    }
    append_text(output, "],\"types\":[")
    // Writing a record can append previously unseen components.
    var index = 0u64
    while index < program.output_types.get_length() {
        if index != 0u64 {
            output.push(44u8)
        }
        let item = program.output_types.get_at(index)
        // A nominal declaration need not have a body in the function list.
        // Reuse its label if present, otherwise assign one before writing it.
        let declaration = item.class_symbol.get_child()
        if declaration != null {
            ir_label(declaration!, last, false)
        }
        ir_write_type(output, program, item)
        index += 1u64
    }
    append_text(output, "]}\n")
    ir_labels(program, true)
}

func ir_write_type_id(var output: [u8], program: IrProgram, item: SemanticType?) {
    if item == null {
        append_text(output, "null")
        return
    }
    let identity: SemanticType = item!
    if identity.type_output.get_parent() == null {
        program.output_types.append(identity)
    }
    append_number(output, identity.type_output.get_index())
}

func ir_write_type(var output: [u8], program: IrProgram, item: SemanticType) {
    append_text(output, "{\"id\":")
    append_number(output, item.type_output.get_index())
    append_text(output, ",\"name\":")
    append_json(output, semantic_type_name(item))
    append_text(output, ",\"kind\":")
    if item.kind is Array {
        append_text(output, "\"Array\",\"scalar\":null")
    } else if item.kind is NativePointer {
        append_text(output, "\"NativePointer\",\"scalar\":null")
    } else if item.kind is Nullable {
        append_text(output, "\"Nullable\",\"scalar\":null")
    } else if item.kind is Tuple {
        append_text(output, "\"Tuple\",\"scalar\":null")
    } else if item.kind is Union {
        append_text(output, "\"Union\",\"scalar\":null")
    } else if item.nominal_name != null {
        append_text(output, "\"Nominal\",\"scalar\":null")
    } else {
        append_text(output, "\"Scalar\",\"scalar\":")
        ir_write_scalar(output, item.kind)
    }
    append_text(output, ",\"elementTypeId\":")
    ir_write_type_id(output, program, item.element.get_parent())
    append_text(output, ",\"classId\":")
    ir_write_nominal(output, item.class_symbol.get_child())
    append_text(output, ",\"componentTypeIds\":[")
    var index = 0u64
    while index < item.components.get_length() {
        if index != 0u64 {
            output.push(44u8)
        }
        let position = item.components.get_at(index)
        ir_write_type_id(output, program, position.target.get_parent())
        index += 1u64
    }
    append_text(output, "]}")
}

func ir_write_scalar(var output: [u8], kind: ScalarKind) {
    match kind {
        ScalarKind.Unit => { append_text(output, "\"Unit\"") }
        ScalarKind.Bool => { append_text(output, "\"Bool\"") }
        ScalarKind.I8 => { append_text(output, "\"I8\"") }
        ScalarKind.I16 => { append_text(output, "\"I16\"") }
        ScalarKind.I32 => { append_text(output, "\"I32\"") }
        ScalarKind.I64 => { append_text(output, "\"I64\"") }
        ScalarKind.U8 => { append_text(output, "\"U8\"") }
        ScalarKind.U16 => { append_text(output, "\"U16\"") }
        ScalarKind.U32 => { append_text(output, "\"U32\"") }
        ScalarKind.U64 => { append_text(output, "\"U64\"") }
        ScalarKind.F32 => { append_text(output, "\"F32\"") }
        ScalarKind.F64 => { append_text(output, "\"F64\"") }
        ScalarKind.Array => { assert(false) }
        ScalarKind.Class => { assert(false) }
        ScalarKind.Nullable => { assert(false) }
        ScalarKind.Struct => { assert(false) }
        ScalarKind.Tuple => { assert(false) }
        ScalarKind.Enum => { assert(false) }
        ScalarKind.Union => { assert(false) }
        ScalarKind.Opaque => { assert(false) }
        ScalarKind.NativePointer => { assert(false) }
    }
}

// Arena order gives deterministic labels, not execution order. A Call may
// give a declaration its label before we reach that function's body.
func ir_label(symbol: SemanticSymbol, var last: u64, clear: bool) {
    if clear {
        symbol.output_id = 0u64
    } else if symbol.output_id == 0u64 {
        last = last + 1u64
        symbol.output_id = last
    }
}

func ir_label_fields(owner: SemanticSymbol, var last: u64, clear: bool) {
    let members = owner.member_scope.get_child()!
    var slot = 0u64
    while slot < members.fields.get_length() {
        ir_label(members.fields.get_at(slot), last, clear)
        slot += 1u64
    }
}

func ir_labels(program: IrProgram, clear: bool) -> u64 {
    if clear {
        ir_clear_types(program)
    }
    var last = 0u64
    for function in program.functions() {
        let owner = function.declaration.get_parent()!
        ir_label(owner, last, clear)
        // Layout includes unused fields too. Give each its own spelling.
        if owner.kind is Class {
            ir_label_fields(owner, last, clear)
        }
        var number = 0u64
        for node in function.nodes() {
            if !clear {
                number = number + 1u64
            }
            node.output_id = number
            let symbol = node.symbol.get_parent()
            if symbol != null {
                ir_label(symbol!, last, clear)
            }
        }
    }
    // No teardown function visits permanent classes. Include even unused fields.
    let compilation = program.analysis.get_parent()!.compilation.get_parent()!
    for source in compilation.source_files() {
        for owner in source.body_owners() {
            if owner.kind is Class && owner.permanent_class {
                ir_label(owner, last, clear)
                ir_label_fields(owner, last, clear)
            }
        }
    }
    return last
}

func ir_write_class(var output: [u8], owner: SemanticSymbol?) {
    // Both kinds of nominal declaration own member scopes, but only classes
    // have an object identity and a destruction body.
    if owner != null && owner!.kind is SymbolKind.Class {
        ir_write_nominal(output, owner)
    } else {
        append_text(output, "null")
    }
}

func ir_write_nominal(var output: [u8], owner: SemanticSymbol?) {
    if owner == null {
        append_text(output, "null")
    } else {
        append_number(output, owner!.output_id)
    }
}

func ir_write_node(var output: [u8], program: IrProgram, source: SourceFile, node: IrNode) {
    append_text(output, "{\"id\":")
    append_number(output, node.output_id)
    append_text(output, ",\"kind\":")
    match node.kind {
        Region => { append_text(output, "\"Region\"") }
        If => { append_text(output, "\"If\"") }
        While => { append_text(output, "\"While\"") }
        Scope => { append_text(output, "\"Scope\"") }
        Leave => { append_text(output, "\"Leave\"") }
        Return => { append_text(output, "\"Return\"") }
        Yield => { append_text(output, "\"Yield\"") }
        Constant => { append_text(output, "\"Constant\"") }
        Local => { append_text(output, "\"Local\"") }
        StaticConstant => { append_text(output, "\"StaticConstant\"") }
        Global => { append_text(output, "\"Global\"") }
        Borrow => { append_text(output, "\"Borrow\"") }
        AddressOf => { append_text(output, "\"AddressOf\"") }
        SelectStruct => { append_text(output, "\"SelectStruct\"") }
        SelectTuple => { append_text(output, "\"SelectTuple\"") }
        SelectIndex => { append_text(output, "\"SelectIndex\"") }
        SelectNative => { append_text(output, "\"SelectNative\"") }
        Load => { append_text(output, "\"Load\"") }
        Store => { append_text(output, "\"Store\"") }
        CallInitializer => { append_text(output, "\"CallInitializer\"") }
        Call => { append_text(output, "\"Call\"") }
        Unary => { append_text(output, "\"Unary\"") }
        Binary => { append_text(output, "\"Binary\"") }
        Convert => { append_text(output, "\"Convert\"") }
        NullHandle => { append_text(output, "\"NullHandle\"") }
        NullPointer => { append_text(output, "\"NullPointer\"") }
        WrapNullable => { append_text(output, "\"WrapNullable\"") }
        UnwrapNullable => { append_text(output, "\"UnwrapNullable\"") }
        Copy => { append_text(output, "\"Copy\"") }
        Move => { append_text(output, "\"Move\"") }
        Ref => { append_text(output, "\"Ref\"") }
        Unref => { append_text(output, "\"Unref\"") }
        MembershipRetain => { append_text(output, "\"MembershipRetain\"") }
        MembershipRelease => { append_text(output, "\"MembershipRelease\"") }
        NewStruct => { append_text(output, "\"NewStruct\"") }
        NewTuple => { append_text(output, "\"NewTuple\"") }
        EnumValue => { append_text(output, "\"EnumValue\"") }
        EnumPayload => { append_text(output, "\"EnumPayload\"") }
        UnionValue => { append_text(output, "\"UnionValue\"") }
        UnionIs => { append_text(output, "\"UnionIs\"") }
        UnionPayload => { append_text(output, "\"UnionPayload\"") }
        EnumIs => { append_text(output, "\"EnumIs\"") }
        BytesEqual => { append_text(output, "\"BytesEqual\"") }
        NewArray => { append_text(output, "\"NewArray\"") }
        DropRecord => { append_text(output, "\"DropRecord\"") }
        DropUnion => { append_text(output, "\"DropUnion\"") }
        DropEnum => { append_text(output, "\"DropEnum\"") }
        FreeArray => { append_text(output, "\"FreeArray\"") }
        ArrayLength => { append_text(output, "\"ArrayLength\"") }
        ArrayCapacity => { append_text(output, "\"ArrayCapacity\"") }
        ArrayReserve => { append_text(output, "\"ArrayReserve\"") }
        ArrayResize => { append_text(output, "\"ArrayResize\"") }
        ArrayTruncate => { append_text(output, "\"ArrayTruncate\"") }
        ArrayPush => { append_text(output, "\"ArrayPush\"") }
        SelectField => { append_text(output, "\"SelectField\"") }
        NewObject => { append_text(output, "\"NewObject\"") }
        DestroyObject => { append_text(output, "\"DestroyObject\"") }
        ReclaimObject => { append_text(output, "\"ReclaimObject\"") }
    }
    append_text(output, ",\"role\":")
    match node.role {
        None => { append_text(output, "\"None\"") }
        Body => { append_text(output, "\"Body\"") }
        Condition => { append_text(output, "\"Condition\"") }
        Then => { append_text(output, "\"Then\"") }
        Else => { append_text(output, "\"Else\"") }
    }
    append_text(output, ",\"result\":")
    match node.result {
        None => { append_text(output, "\"None\"") }
        Value => { append_text(output, "\"Value\"") }
        Address => { append_text(output, "\"Address\"") }
        Place => { append_text(output, "\"Place\"") }
    }
    append_text(output, ",\"operator\":")
    match node.operation {
        None => { append_text(output, "null") }
        Widen => { append_text(output, "\"widen\"") }
        Cast => { append_text(output, "\"as\"") }
        WrapCast => { append_text(output, "\"!as\"") }
        Not => { append_text(output, "\"!\"") }
        Add => { append_text(output, "\"+\"") }
        Subtract => { append_text(output, "\"-\"") }
        Multiply => { append_text(output, "\"*\"") }
        Divide => { append_text(output, "\"/\"") }
        Remainder => { append_text(output, "\"%\"") }
        WrapAdd => { append_text(output, "\"!+\"") }
        WrapSubtract => { append_text(output, "\"!-\"") }
        WrapMultiply => { append_text(output, "\"!*\"") }
        LeftShift => { append_text(output, "\"<<\"") }
        RightShift => { append_text(output, "\">>\"") }
        BitAnd => { append_text(output, "\"&\"") }
        BitOr => { append_text(output, "\"|\"") }
        BitXor => { append_text(output, "\"^\"") }
        Equal => { append_text(output, "\"==\"") }
        NotEqual => { append_text(output, "\"!=\"") }
        Less => { append_text(output, "\"<\"") }
        LessEqual => { append_text(output, "\"<=\"") }
        Greater => { append_text(output, "\">\"") }
        GreaterEqual => { append_text(output, "\">=\"") }
    }
    let selected_type = node.semantic_type.get_parent()
    append_text(output, ",\"typeId\":")
    ir_write_type_id(output, program, selected_type)
    append_text(output, ",\"type\":")
    if selected_type == null {
        append_text(output, "null")
    } else {
        append_json(output, semantic_type_name(selected_type!))
    }
    append_text(output, ",\"symbol\":")
    let symbol = node.symbol.get_parent()
    if symbol == null {
        append_text(output, "null,\"symbolId\":null")
    } else {
        let selected: SemanticSymbol = symbol!
        append_json(output, selected.name.get_name())
        append_text(output, ",\"symbolId\":")
        append_number(output, selected.output_id)
    }
    // The selected member's owner and the result's leaf class are independent.
    var owner: SemanticSymbol? = null
    if symbol != null {
        owner = ir_member_owner(symbol!)
    }
    append_text(output, ",\"ownerClass\":")
    ir_write_class(output, owner)
    var nominal: SemanticSymbol? = null
    if selected_type != null {
        var leaf: SemanticType = selected_type!
        while leaf.element.get_parent() != null {
            leaf = leaf.element.get_parent()!
        }
        if leaf.kind is Class {
            nominal = leaf.class_symbol.get_child()
        }
    }
    append_text(output, ",\"classId\":")
    ir_write_class(output, nominal)
    if nominal != null && nominal!.counted_class {
        append_text(output, ",\"counted\":true,\"offset\":")
    } else {
        append_text(output, ",\"counted\":false,\"offset\":")
    }
    if node.origin == null {
        append_text(output, "-1")
    } else {
        let position = semantic_position(source, node.origin!)
        append_number(output, position.offset)
    }
    append_text(output, ",\"target\":")
    let target = node.target.get_parent()
    if target == null {
        append_text(output, "null")
    } else {
        append_number(output, target!.output_id)
    }
    append_text(output, ",\"literal\":")
    var payload: [u8] = []
    match node.literal {
        Bytes(spelling) => {
            append_text(output, "null")
            payload = spelling.get_name()
        }
        None => { append_text(output, "null") }
        Boolean(value) => {
            if value {
                append_text(output, "\"true\"")
            } else {
                append_text(output, "\"false\"")
            }
        }
        Floating(value) => {
            output.push(34u8)
            append_scientific(output, value, node.semantic_type.get_parent()!.kind)
            output.push(34u8)
        }
        Integer(negative, magnitude) => {
            output.push(34u8)
            if negative {
                output.push(45u8)
            }
            append_number(output, magnitude)
            output.push(34u8)
        }
    }
    append_text(output, ",\"bytes\":[")
    var index = 0u64
    while index < len(payload) {
        if index != 0u64 {
            output.push(44u8)
        }
        append_number(output, payload[index] as u64)
        index = index + 1u64
    }
    append_text(output, "],\"children\":[")
    var child = node.children.get_first()
    while child != null {
        let nested: IrNode = child!
        append_number(output, nested.output_id)
        child = nested.parent.get_next()
        if child != null {
            output.push(44u8)
        }
    }
    append_text(output, "],\"operands\":[")
    var input = node.operands.get_first()
    while input != null {
        let operand: IrOperand = input!
        append_number(output, operand.definition.get_parent()!.output_id)
        input = operand.consumer.get_next()
        if input != null {
            output.push(44u8)
        }
    }
    append_text(output, "]}")
}
