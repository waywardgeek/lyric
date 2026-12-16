// Class member checking. Member scopes own fields; constructor assignment facts
// are temporary extensions of those existing symbols, not instance state.
package compiler
import "common"

func semantic_constructor(function: SemanticSymbol) -> SemanticSymbol? {
    let owner = function.scope.get_parent()!.class_owner.get_parent()
    if owner != null && owner!.kind is SymbolKind.Class && function.name == owner!.name {
        return owner
    }
    return null
}

func semantic_reset_fields(owner: SemanticSymbol, entering: bool) {
    let members = owner.member_scope.get_child()!
    var index = 0u64
    while index < members.fields.get_length() {
        let field = members.fields.get_at(index)
        index += 1u64
        // Allocation supplies detached links, empty buffers and zeroed
        // relationship bookkeeping, not defaults for ordinary class fields.
        let t = field.semantic_type!
        let application = field.application.get_parent()
        let bookkeeping = (application != null && !(application!.policy is RelationshipPolicy.None) &&
            (t.kind is Bool || t.kind is Array || semantic_numeric_scalar(t.kind)))
        let initialized = (entering && (bookkeeping || semantic_managed_buffer(field) ||
            (t.kind is Nullable && semantic_managed_link(field))))
        field.definitely_assigned = initialized
        field.possibly_assigned = initialized
        field.assignment_frames.truncate(0u64)
        field.loop_frames.truncate(0u64)
    }
}

func semantic_complete_constructor(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol, site: SyntaxNode) -> Result<unit> {
    let owner = semantic_constructor(function)
    if owner == null {
        return Result<unit>.Ok(())
    }
    let members = owner!.member_scope.get_child()!
    var index = 0u64
    while index < members.fields.get_length() {
        let field = members.fields.get_at(index)
        index += 1u64
        if !field.definitely_assigned {
            let spelling = field.name.get_name()
            var message: [u8] = []
            append_text(message, "Field '")
            append_text(message, spelling)
            append_text(message, "' is not definitely initialized.")
            return Result<unit>.Err(semantic_error(analysis, source,
                semantic_position(source, site), 328u32, message))
        }
    }
    return Result<unit>.Ok(())
}

func semantic_receiver(node: SyntaxNode) -> SyntaxNode {
    var plain = semantic_unwrap(node)
    // A real field can hold another object of exactly the same class.
    while plain.kind is SyntaxKind.Member {
        let label = plain.binding.get_child()
        if label == null || !(label!.symbol.get_parent()!.kind is SymbolKind.Namespace) {
            return plain
        }
        plain = semantic_unwrap(plain.children.get_first()!)
    }
    return plain
}

func semantic_self_constructor(node: SyntaxNode) -> SemanticSymbol? {
    let plain = semantic_receiver(node)
    if plain.kind is SyntaxKind.Name {
        let binding = plain.binding.get_child()
        if binding != null {
            let symbol = binding!.symbol.get_parent()!
            let function = symbol.parameter_function.get_parent()
            if function != null {
                if function!.parameters.get_first() == symbol {
                    if semantic_constructor(function!) != null {
                        return function
                    }
                }
            }
        }
    }
    return null
}

func semantic_self_use(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode) -> Result<unit> {
    let function = semantic_self_constructor(node)
    if function == null {
        return Result<unit>.Ok(())
    }
    var selected: SyntaxNode = node
    var parent = selected.parent.get_parent()
    while (parent != null && ((parent!.kind is SyntaxKind.Group) ||
        (parent!.kind is SyntaxKind.Expression))) {
        selected = parent!
        parent = selected.parent.get_parent()
    }
    if parent != null && parent!.kind is SyntaxKind.Member {
        return Result<unit>.Ok(())
    }
    return semantic_complete_constructor(analysis, source, function!, node)
}

// An impossible position returns the arity. Bound each decimal prefix
// before consuming the next digit, even for very long selectors.
func semantic_tuple_index(source: SourceFile, node: SyntaxNode, arity: u64) -> u64 {
    var index = 0u64
    var offset = 0u64
    while offset < node.text_length {
        let digit = source.bytes[node.text_offset + offset]
        if digit < 48u8 || digit > 57u8 {
            return arity
        }
        let value = (digit - 48u8) as u64
        if (index > arity / 10u64 || (index == arity / 10u64 && value >= arity % 10u64)) {
            return arity
        }
        index = index * 10u64 + value
        offset += 1u64
    }
    return index
}

// A label changes lookup, not storage. Its checked binding is the authority
// even when the receiver is a computed handle rather than a local name.
func semantic_member(receiver: SyntaxNode, owner: SemanticSymbol, name: Sym) -> SemanticSymbol? {
    // Keep the counted syntax owner alive while following its ordinary binding.
    let plain = semantic_unwrap(receiver)
    let binding = plain.binding.get_child()
    if binding != null {
        let selected = binding!.symbol.get_parent()!
        if selected.kind is SymbolKind.Namespace {
            return selected.member_scope.get_child()!.symbols.get(name)
        }
    }
    return semantic_role_member(owner, receiver.fact!.participant_view.get_parent(), name)
}

// An inferred role may use ordinary class members. An explicit namespace
// has already selected its one scope and never falls back here.
func semantic_role_member(owner: SemanticSymbol, endpoint: ParticipantBinding?,
    name: Sym) -> SemanticSymbol? {
    let members = owner.member_scope.get_child()!
    if endpoint != null && endpoint!.label != null {
        let namespace = members.symbols.get(endpoint!.label!)!
        let member = namespace.member_scope.get_child()!.symbols.get(name)
        if member != null {
            return member
        }
    }
    return members.symbols.get(name)
}

func semantic_field(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, read_value: bool) -> Result<SemanticFact> {
    let receiver: SyntaxNode = node.children.get_first()!
    let receiver_fact = receiver.fact!
    let tuple = receiver_fact.semantic_type
    if tuple.kind is Tuple {
        let arity = tuple.components.get_length()
        let index = semantic_tuple_index(source, node, arity)
        if index >= arity {
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                semantic_position(source, node), 304u32, "Invalid tuple position."))
        }
        let position = tuple.components.get_at(index)
        let fact = SemanticFact(position.target.get_parent()!, ValueCategory.Place,
            IntegerConstant { present: false, negative: false, magnitude: 0u64 })
        fact.read_only_storage = receiver_fact.read_only_storage
        node.fact = fact
        return Result<SemanticFact>.Ok(fact)
    }
    if receiver_fact.semantic_type.kind is ScalarKind.Nullable {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, node), 304u32, "Unwrap the nullable receiver before selecting a member."))
    }
    let owner = receiver_fact.semantic_type.class_symbol.get_child()
    let name = semantic_name(source, node)
    var field: SemanticSymbol? = null
    if owner != null {
        field = semantic_member(receiver, owner!, name)
    }
    if field == null {
        let spelling = name.get_name()
        let class_name = semantic_type_name(receiver_fact.semantic_type)
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, node), 329u32,
            f"No field '{spelling}' exists on {class_name}."))
    }
    if field!.kind is SymbolKind.Namespace {
        let label = IdentifierBinding(analysis, node, field!)
        semantic_self_use(analysis, source, node)?
        let view = SemanticFact(receiver_fact.semantic_type, ValueCategory.Value,
            IntegerConstant { present: false, negative: false, magnitude: 0u64 })
        view.read_only_storage = receiver_fact.read_only_storage
        semantic_observe_view(view, field!.contributor.get_parent())
        node.fact = view
        return Result<SemanticFact>.Ok(view)
    }
    if !(field!.kind is SymbolKind.Field) {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, node), 306u32, "Methods must be called."))
    }
    // A relationship exposes scalar role links for navigation, not its
    // buffers or payloads. Write authority is checked separately below.
    if !semantic_accessible(source, field!) && !semantic_managed_handle(field!) {
        return Result<SemanticFact>.Err(semantic_error(analysis, source,
            semantic_position(source, node), 301u32, "Unavailable field."))
    }
    if read_value && semantic_self_constructor(receiver) != null {
        if !analysis.unevaluated && !field!.definitely_assigned {
            let spelling = name.get_name()
            return Result<SemanticFact>.Err(semantic_error(analysis, source,
                semantic_position(source, node), 328u32,
                f"Field '{spelling}' is not definitely initialized."))
        }
    }
    let binding = IdentifierBinding(analysis, node, field!)
    let category = if semantic_native_storage(node) { ValueCategory.Value } else { ValueCategory.Place }
    let fact = SemanticFact(field!.semantic_type!, category,
        IntegerConstant { present: false, negative: false, magnitude: 0u64 })
    semantic_observe_view(fact, field!.participant_view.get_parent())
    fact.read_only_storage = receiver_fact.read_only_storage
    if semantic_managed_link(field!) {
        let function = semantic_enclosing_function(scope)
        if function == null || semantic_authority(function!).application.get_parent() != field!.application.get_parent() {
            fact.read_only_storage = true
        }
    }
    node.fact = fact
    return Result<SemanticFact>.Ok(fact)
}
