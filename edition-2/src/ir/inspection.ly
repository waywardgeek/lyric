package compiler
import "common"

// Only validation is fallible. Keep every label within this non-destructive
// pass, including the identities of builtins which have no source body.
func ir_inspect(program: IrProgram, output: ref [u8]) -> Result<unit> {
    output.truncate(0u64)
    ir_check(program)?
    ir_write_checked(program, ref output)
    return Result<unit>.Ok(())
}

func ir_write_checked(program: IrProgram, output: ref [u8]) {
    var last = ir_labels(program, false)
    append_text(ref output, "{\"format\":\"lyric-ir-1\",\"unsafe\":")
    if program.analysis.get_parent()!.compilation.get_parent()!.unsafe_mode {
        append_text(ref output, "true")
    } else {
        append_text(ref output, "false")
    }
    append_text(ref output, ",\"functions\":[")
    var current = program.functions.get_first()
    while current != null {
        let function: IrFunction = current!
        let declaration = function.declaration.get_parent()!
        let source = declaration.declaring_source.get_parent()!
        let root: IrNode = function.body.get_child()!
        var owner = declaration.scope.get_parent()!.class_owner.get_parent()
        if declaration.kind is Class {
            owner = declaration
            append_text(ref output, "{\"kind\":\"Destruction\",\"name\":")
        } else if declaration.kind is Field {
            append_text(ref output, "{\"kind\":\"Initializer\",\"name\":")
        } else {
            append_text(ref output, "{\"kind\":\"Source\",\"name\":")
        }
        append_json(ref output, declaration.name.get_name())
        append_text(ref output, ",\"symbolId\":")
        append_number(ref output, declaration.output_id)
        append_text(ref output, ",\"ownerClass\":")
        ir_write_class(ref output, owner)
        if ir_borrowed_receiver(declaration) {
            append_text(ref output, ",\"borrowedReceiver\":true,\"body\":")
        } else {
            append_text(ref output, ",\"borrowedReceiver\":false,\"body\":")
        }
        append_number(ref output, root.output_id)
        append_text(ref output, ",\"nodes\":[")
        var item = function.nodes.get_first()
        while item != null {
            let node: IrNode = item!
            ir_write_node(ref output, program, source, node)
            item = node.function.get_next()
            if item != null {
                output.push(44u8)
            }
        }
        append_text(ref output, "]}")
        current = function.program.get_next()
        if current != null {
            output.push(44u8)
        }
    }
    append_text(ref output, "],\"types\":[")
    // Writing a record can append previously unseen components.
    var index = 0u64
    while index < program.output_types.get_length() {
        if index != 0u64 {
            output.push(44u8)
        }
        let item = program.output_types.get_at(index)
        // Structs have no destruction body to supply their declaration ID.
        if item.kind is Struct {
            ir_label(item.class_symbol.get_child()!, ref last, false)
        }
        ir_write_type(ref output, program, item)
        index += 1u64
    }
    append_text(ref output, "]}\n")
    ir_labels(program, true)
}

func ir_write_type_id(output: ref [u8], program: IrProgram, item: SemanticType?) {
    if item == null {
        append_text(ref output, "null")
        return
    }
    let identity: SemanticType = item!
    if identity.type_output.get_parent() == null {
        program.output_types.append(identity)
    }
    append_number(ref output, identity.type_output.get_index())
}

func ir_write_type(output: ref [u8], program: IrProgram, item: SemanticType) {
    append_text(ref output, "{\"id\":")
    append_number(ref output, item.type_output.get_index())
    append_text(ref output, ",\"name\":")
    append_json(ref output, semantic_type_name(item))
    append_text(ref output, ",\"kind\":")
    if item.kind is Array {
        append_text(ref output, "\"Array\",\"scalar\":null")
    } else if item.kind is Tuple {
        append_text(ref output, "\"Tuple\",\"scalar\":null")
    } else if item.nominal_name != null {
        append_text(ref output, "\"Nominal\",\"scalar\":null")
    } else {
        append_text(ref output, "\"Scalar\",\"scalar\":")
        ir_write_scalar(ref output, item.kind)
    }
    append_text(ref output, ",\"elementTypeId\":")
    ir_write_type_id(ref output, program, item.element.get_parent())
    append_text(ref output, ",\"classId\":")
    ir_write_nominal(ref output, item.class_symbol.get_child())
    append_text(ref output, ",\"componentTypeIds\":[")
    var index = 0u64
    while index < item.components.get_length() {
        if index != 0u64 {
            output.push(44u8)
        }
        let position = item.components.get_at(index)
        ir_write_type_id(ref output, program, position.target.get_parent())
        index += 1u64
    }
    append_text(ref output, "]}")
}

func ir_write_scalar(output: ref [u8], kind: ScalarKind) {
    match kind {
        ScalarKind.Unit => { append_text(ref output, "\"Unit\"") }
        ScalarKind.Bool => { append_text(ref output, "\"Bool\"") }
        ScalarKind.I8 => { append_text(ref output, "\"I8\"") }
        ScalarKind.I16 => { append_text(ref output, "\"I16\"") }
        ScalarKind.I32 => { append_text(ref output, "\"I32\"") }
        ScalarKind.I64 => { append_text(ref output, "\"I64\"") }
        ScalarKind.U8 => { append_text(ref output, "\"U8\"") }
        ScalarKind.U16 => { append_text(ref output, "\"U16\"") }
        ScalarKind.U32 => { append_text(ref output, "\"U32\"") }
        ScalarKind.U64 => { append_text(ref output, "\"U64\"") }
        ScalarKind.F32 => { append_text(ref output, "\"F32\"") }
        ScalarKind.F64 => { append_text(ref output, "\"F64\"") }
        ScalarKind.Array => { assert(false) }
        ScalarKind.Class => { assert(false) }
        ScalarKind.Struct => { assert(false) }
        ScalarKind.Tuple => { assert(false) }
    }
}

// Arena order gives deterministic labels, not execution order. A Call may
// give a declaration its label before we reach that function's body.
func ir_label(symbol: SemanticSymbol, last: ref u64, clear: bool) {
    if clear {
        symbol.output_id = 0u64
    } else if symbol.output_id == 0u64 {
        last = last + 1u64
        symbol.output_id = last
    }
}

func ir_labels(program: IrProgram, clear: bool) -> u64 {
    if clear {
        ir_clear_types(program)
    }
    var last = 0u64
    var current = program.functions.get_first()
    while current != null {
        let function: IrFunction = current!
        let owner = function.declaration.get_parent()!
        ir_label(owner, ref last, clear)
        // Layout includes unused fields too. Give each its own spelling.
        if owner.kind is Class {
            let declaration: SyntaxNode = owner.declaration.get_child()!
            var member = declaration.children.get_first()
            while member != null {
                let child: SyntaxNode = member!
                member = child.parent.get_next()
                if child.kind is Field {
                    ir_label(child.declared_symbol.get_parent()!, ref last, clear)
                }
            }
        }
        var number = 0u64
        var item = function.nodes.get_first()
        while item != null {
            let node: IrNode = item!
            if !clear {
                number = number + 1u64
            }
            node.output_id = number
            let symbol = node.symbol.get_parent()
            if symbol != null {
                ir_label(symbol!, ref last, clear)
            }
            item = node.function.get_next()
        }
        current = function.program.get_next()
    }
    return last
}

func ir_write_class(output: ref [u8], owner: SemanticSymbol?) {
    // Both kinds of nominal declaration own member scopes, but only classes
    // have an object identity and a destruction body.
    if owner != null && owner!.kind is SymbolKind.Class {
        ir_write_nominal(ref output, owner)
    } else {
        append_text(ref output, "null")
    }
}

func ir_write_nominal(output: ref [u8], owner: SemanticSymbol?) {
    if owner == null {
        append_text(ref output, "null")
    } else {
        append_number(ref output, owner!.output_id)
    }
}

func ir_write_node(output: ref [u8], program: IrProgram, source: SourceFile, node: IrNode) {
    append_text(ref output, "{\"id\":")
    append_number(ref output, node.output_id)
    append_text(ref output, ",\"kind\":")
    match node.kind {
        Region => { append_text(ref output, "\"Region\"") }
        If => { append_text(ref output, "\"If\"") }
        While => { append_text(ref output, "\"While\"") }
        Break => { append_text(ref output, "\"Break\"") }
        Continue => { append_text(ref output, "\"Continue\"") }
        Return => { append_text(ref output, "\"Return\"") }
        Yield => { append_text(ref output, "\"Yield\"") }
        Constant => { append_text(ref output, "\"Constant\"") }
        Local => { append_text(ref output, "\"Local\"") }
        Borrow => { append_text(ref output, "\"Borrow\"") }
        AddressOf => { append_text(ref output, "\"AddressOf\"") }
        SelectStruct => { append_text(ref output, "\"SelectStruct\"") }
        SelectTuple => { append_text(ref output, "\"SelectTuple\"") }
        SelectIndex => { append_text(ref output, "\"SelectIndex\"") }
        Load => { append_text(ref output, "\"Load\"") }
        Store => { append_text(ref output, "\"Store\"") }
        CallInitializer => { append_text(ref output, "\"CallInitializer\"") }
        Call => { append_text(ref output, "\"Call\"") }
        Unary => { append_text(ref output, "\"Unary\"") }
        Binary => { append_text(ref output, "\"Binary\"") }
        Convert => { append_text(ref output, "\"Convert\"") }
        Copy => { append_text(ref output, "\"Copy\"") }
        Move => { append_text(ref output, "\"Move\"") }
        Ref => { append_text(ref output, "\"Ref\"") }
        Unref => { append_text(ref output, "\"Unref\"") }
        NewStruct => { append_text(ref output, "\"NewStruct\"") }
        NewTuple => { append_text(ref output, "\"NewTuple\"") }
        NewArray => { append_text(ref output, "\"NewArray\"") }
        DropRecord => { append_text(ref output, "\"DropRecord\"") }
        FreeArray => { append_text(ref output, "\"FreeArray\"") }
        ArrayLength => { append_text(ref output, "\"ArrayLength\"") }
        ArrayCapacity => { append_text(ref output, "\"ArrayCapacity\"") }
        ArrayReserve => { append_text(ref output, "\"ArrayReserve\"") }
        ArrayResize => { append_text(ref output, "\"ArrayResize\"") }
        ArrayTruncate => { append_text(ref output, "\"ArrayTruncate\"") }
        ArrayPush => { append_text(ref output, "\"ArrayPush\"") }
        SelectField => { append_text(ref output, "\"SelectField\"") }
        NewObject => { append_text(ref output, "\"NewObject\"") }
        DestroyObject => { append_text(ref output, "\"DestroyObject\"") }
        ReclaimObject => { append_text(ref output, "\"ReclaimObject\"") }
    }
    append_text(ref output, ",\"role\":")
    match node.role {
        None => { append_text(ref output, "\"None\"") }
        Body => { append_text(ref output, "\"Body\"") }
        Condition => { append_text(ref output, "\"Condition\"") }
        Then => { append_text(ref output, "\"Then\"") }
        Else => { append_text(ref output, "\"Else\"") }
    }
    append_text(ref output, ",\"result\":")
    match node.result {
        None => { append_text(ref output, "\"None\"") }
        Value => { append_text(ref output, "\"Value\"") }
        Address => { append_text(ref output, "\"Address\"") }
        Place => { append_text(ref output, "\"Place\"") }
    }
    append_text(ref output, ",\"operator\":")
    match node.operation {
        None => { append_text(ref output, "null") }
        Widen => { append_text(ref output, "\"widen\"") }
        Cast => { append_text(ref output, "\"as\"") }
        WrapCast => { append_text(ref output, "\"!as\"") }
        Not => { append_text(ref output, "\"!\"") }
        Add => { append_text(ref output, "\"+\"") }
        Subtract => { append_text(ref output, "\"-\"") }
        Multiply => { append_text(ref output, "\"*\"") }
        Divide => { append_text(ref output, "\"/\"") }
        Remainder => { append_text(ref output, "\"%\"") }
        WrapAdd => { append_text(ref output, "\"!+\"") }
        WrapSubtract => { append_text(ref output, "\"!-\"") }
        WrapMultiply => { append_text(ref output, "\"!*\"") }
        LeftShift => { append_text(ref output, "\"<<\"") }
        RightShift => { append_text(ref output, "\">>\"") }
        BitAnd => { append_text(ref output, "\"&\"") }
        BitOr => { append_text(ref output, "\"|\"") }
        BitXor => { append_text(ref output, "\"^\"") }
        Equal => { append_text(ref output, "\"==\"") }
        NotEqual => { append_text(ref output, "\"!=\"") }
        Less => { append_text(ref output, "\"<\"") }
        LessEqual => { append_text(ref output, "\"<=\"") }
        Greater => { append_text(ref output, "\">\"") }
        GreaterEqual => { append_text(ref output, "\">=\"") }
    }
    let selected_type = node.semantic_type.get_parent()
    append_text(ref output, ",\"typeId\":")
    ir_write_type_id(ref output, program, selected_type)
    append_text(ref output, ",\"type\":")
    if selected_type == null {
        append_text(ref output, "null")
    } else {
        append_json(ref output, semantic_type_name(selected_type!))
    }
    append_text(ref output, ",\"symbol\":")
    let symbol = node.symbol.get_parent()
    if symbol == null {
        append_text(ref output, "null,\"symbolId\":null")
    } else {
        let selected: SemanticSymbol = symbol!
        append_json(ref output, selected.name.get_name())
        append_text(ref output, ",\"symbolId\":")
        append_number(ref output, selected.output_id)
    }
    // The selected member's owner and the result's leaf class are independent.
    var owner: SemanticSymbol? = null
    if symbol != null {
        owner = symbol!.scope.get_parent()!.class_owner.get_parent()
    }
    append_text(ref output, ",\"ownerClass\":")
    ir_write_class(ref output, owner)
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
    append_text(ref output, ",\"classId\":")
    ir_write_class(ref output, nominal)
    if nominal != null && nominal!.counted_class {
        append_text(ref output, ",\"counted\":true,\"offset\":")
    } else {
        append_text(ref output, ",\"counted\":false,\"offset\":")
    }
    if node.origin == null {
        append_text(ref output, "-1")
    } else {
        let position = semantic_position(source, node.origin!)
        append_number(ref output, position.offset)
    }
    append_text(ref output, ",\"target\":")
    let loop = node.target.get_parent()
    if loop == null {
        append_text(ref output, "null")
    } else {
        append_number(ref output, loop!.output_id)
    }
    append_text(ref output, ",\"literal\":")
    var payload: [u8] = []
    match node.literal {
        Bytes(spelling) => {
            append_text(ref output, "null")
            payload = spelling.get_name()
        }
        None => { append_text(ref output, "null") }
        Boolean(value) => {
            if value {
                append_text(ref output, "\"true\"")
            } else {
                append_text(ref output, "\"false\"")
            }
        }
        Integer(negative, magnitude) => {
            output.push(34u8)
            if negative {
                output.push(45u8)
            }
            append_number(ref output, magnitude)
            output.push(34u8)
        }
    }
    append_text(ref output, ",\"bytes\":[")
    var index = 0u64
    while index < len(payload) {
        if index != 0u64 {
            output.push(44u8)
        }
        append_number(ref output, payload[index] as u64)
        index = index + 1u64
    }
    append_text(ref output, "],\"children\":[")
    var child = node.children.get_first()
    while child != null {
        let nested: IrNode = child!
        append_number(ref output, nested.output_id)
        child = nested.parent.get_next()
        if child != null {
            output.push(44u8)
        }
    }
    append_text(ref output, "],\"operands\":[")
    var input = node.operands.get_first()
    while input != null {
        let operand: IrOperand = input!
        append_number(ref output, operand.definition.get_parent()!.output_id)
        input = operand.consumer.get_next()
        if input != null {
            output.push(44u8)
        }
    }
    append_text(ref output, "]}")
}
