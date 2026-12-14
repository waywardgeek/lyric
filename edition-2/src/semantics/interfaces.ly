package compiler
import "common"

// An interface declares roles, not nominal classes. Check the names once,
// even without a binding. Only the copies will have executable signatures.
func semantic_interface(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let template = declaration.declared_symbol.get_parent()!
    let roles = SemanticScope(analysis, null, template)
    let first = declaration.children.get_first()
    if first == null || !(first!.kind is SyntaxKind.TypeParameters) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, declaration))
    }
    let parameters: SyntaxNode = first!
    var cursor = parameters.children.get_first()
    while cursor != null {
        let node: SyntaxNode = cursor!
        if node.children.get_count() != 0 {
            return Result<unit>.Err(semantic_unsupported(analysis, source, node))
        }
        let name = semantic_name(source, node)
        semantic_unique(analysis, source, roles, node, name)?
        let role = SemanticSymbol(roles, node, name, SymbolKind.Participant, null, false)
        template.parameters.append(role)
        cursor = node.parent.get_next()
    }
    cursor = parameters.parent.get_next()
    while cursor != null {
        let block: SyntaxNode = cursor!
        if !(block.kind is SyntaxKind.Class) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, block))
        }
        let role = roles.symbols.get(semantic_name(source, block))
        if role == null {
            return Result<unit>.Err(semantic_error(analysis, source, block.span.start,
                301u32, "Unknown interface participant."))
        }
        if role!.member_scope.get_child() != null {
            return Result<unit>.Err(semantic_error(analysis, source, block.span.start,
                302u32, "Duplicate participant block."))
        }
        let members = SemanticScope(analysis, null, role!)
        var item = block.children.get_first()
        while item != null {
            let member: SyntaxNode = item!
            var identifier = member
            var kind = SymbolKind.Field
            if member.kind is SyntaxKind.Function {
                identifier = member.children.get_first()!
                kind = SymbolKind.Function
            } else if !(member.kind is SyntaxKind.Field) {
                return Result<unit>.Err(semantic_unsupported(analysis, source, member))
            }
            let name = semantic_name(source, identifier)
            semantic_unique(analysis, source, members, identifier, name)?
            let symbol = SemanticSymbol(members, member, name, kind, null, false)
            item = member.parent.get_next()
        }
        cursor = block.parent.get_next()
    }
    return Result<unit>.Ok(())
}

func semantic_bind_interface(analysis: SemanticAnalysis, source: SourceFile,
    binding: SyntaxNode) -> Result<unit> {
    let name: SyntaxNode = binding.children.get_first()!
    if !(name.kind is SyntaxKind.Name) || binding.children.get_count() != 2 {
        return Result<unit>.Err(semantic_unsupported(analysis, source, binding))
    }
    let global = analysis.global_scope.get_child()!
    let target = global.symbols.get(semantic_name(source, name))
    if target == null || !(target!.kind is SymbolKind.Interface) {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            301u32, "Expected a multi-class interface."))
    }
    let template = target!
    let arguments: SyntaxNode = name.parent.get_next()!
    if arguments.children.get_count() != template.parameters.get_count() {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            303u32, "Wrong number of interface participants."))
    }
    var key = ApplicationKey { parts: [] }
    var cursor = arguments.children.get_first()
    while cursor != null {
        let argument: SyntaxNode = cursor!
        var annotation = argument
        var label: Sym? = null
        if argument.kind is SyntaxKind.RoleBinding {
            label = semantic_name(source, argument)
            annotation = argument.children.get_first()!
        }
        let concrete = semantic_read_type(analysis, source, global, annotation)?
        if !(concrete.kind is ScalarKind.Class) || concrete.class_symbol.get_child() == null {
            return Result<unit>.Err(semantic_error(analysis, source, annotation.span.start,
                304u32, "A participant requires a concrete class."))
        }
        key.parts.push(EndpointKey { concrete: concrete, label: label })
        cursor = argument.parent.get_next()
    }
    if template.applications.get(key) != null {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            302u32, "Duplicate interface binding."))
    }
    var role = template.parameters.get_first()
    var position = 0u64
    var has_members = false
    for part in key.parts {
        let members = role!.member_scope.get_child()
        if part.label != null {
            semantic_claim(analysis, source, name, template, key, position, part.label!)?
        }
        if members != null && members!.symbols.get_length() != 0u64 {
            has_members = true
            if part.label == null {
                var item = members!.symbols.get_first()
                while item != null {
                    let member = item!
                    semantic_claim(analysis, source, name, template, key, position, member.name)?
                    item = member.scope.get_next()
                }
            }
        }
        role = role!.parameter_function.get_next()
        position += 1u64
    }
    if has_members {
        return Result<unit>.Err(semantic_unsupported(analysis, source, binding))
    }
    let application = MultiClassInstantiation(analysis, template, key)
    var current = application.endpoints.get_first()
    while current != null {
        let endpoint = current!
        if endpoint.label != null {
            let owner = endpoint.concrete.get_parent()!
            let members = owner.member_scope.get_child()!
            let symbol = SemanticSymbol(members, null, endpoint.label!, SymbolKind.Namespace,
                owner.semantic_type, false)
            application.contributions.append(symbol)
            endpoint.contributed.prepend(symbol)
            let placement = SemanticScope(analysis, null, symbol)
        }
        current = endpoint.application.get_next()
    }
    return Result<unit>.Ok(())
}

// No reservation table: existing names are in the concrete scope. Earlier
// roles in this same request have not been published, so consult their
// declared names only when they share this concrete class.
func semantic_claim(analysis: SemanticAnalysis, source: SourceFile, binding: SyntaxNode,
    template: SemanticSymbol, key: ApplicationKey, position: u64, name: Sym) -> Result<unit> {
    let concrete = key.parts[position].concrete
    let members = concrete.class_symbol.get_child()!.member_scope.get_child()!
    semantic_unique(analysis, source, members, binding, name)?
    var role = template.parameters.get_first()
    var index = 0u64
    while index < position {
        let prior = key.parts[index]
        if prior.concrete == concrete {
            let inventory = role!.member_scope.get_child()
            if (prior.label == name || (prior.label == null && inventory != null &&
                inventory!.symbols.get(name) != null)) {
                return Result<unit>.Err(semantic_error(analysis, source, binding.span.start,
                    302u32, "Conflicting participant contributions."))
            }
        }
        role = role!.parameter_function.get_next()
        index += 1u64
    }
    return Result<unit>.Ok(())
}

pub func ApplicationKey.get_hash(self) -> u64 {
    var hash = 0u64
    for part in self.parts {
        hash = hash !* 31u64 !+ part.concrete.get_hash()
        hash = hash !* 31u64
        if part.label != null {
            hash = hash !+ part.label!.get_hash()
        }
    }
    return hash
}

pub func MultiClassInstantiation.get_hash(self) -> u64 {
    return self.hash_value
}

pub func MultiClassInstantiation.key_equals(self, key: ApplicationKey) -> bool {
    var current = self.endpoints.get_first()
    for part in key.parts {
        if current == null {
            return false
        }
        let endpoint = current!
        if (endpoint.concrete.get_parent()!.semantic_type != part.concrete ||
            endpoint.label != part.label) {
            return false
        }
        current = endpoint.application.get_next()
    }
    return current == null
}

func MultiClassInstantiation.MultiClassInstantiation(self, analysis: SemanticAnalysis,
    template: SemanticSymbol, key: ApplicationKey) {
    self.hash_value = key.get_hash()
    for part in key.parts {
        let endpoint = ParticipantBinding(self, part.concrete.class_symbol.get_child()!, part.label)
    }
    let inserted = template.applications.try_insert(self, key)
    assert(inserted)
    analysis.applications.append(self)
}

func ParticipantBinding.ParticipantBinding(self, application: MultiClassInstantiation,
    concrete: SemanticSymbol, label: Sym?) {
    self.label = label
    application.endpoints.append(self)
    concrete.roles.prepend(self)
}
