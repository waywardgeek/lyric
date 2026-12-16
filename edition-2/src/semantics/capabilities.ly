package compiler
import "common"

// The clone omits binders. Both constraint spellings belong to the template.
func semantic_constraints(analysis: SemanticAnalysis, source: SourceFile,
    inputs: SemanticScope, root: SyntaxNode) -> Result<unit> {
    for group in root.children() {
        if group.kind is SyntaxKind.TypeParameters || group.kind is SyntaxKind.Where {
            for node in group.children() {
                if node.kind is SyntaxKind.Capability {
                    return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
                        303u32, "Expected a constrained type parameter."))
                }
                let name = node.children.get_first()
                if name != null {
                    let subject = inputs.symbols.get(semantic_name(source, node))
                    if subject == null {
                        return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
                            303u32, "Unknown constrained type parameter."))
                    }
                    let concrete = subject!.semantic_type!
                    var supplied: SemanticType? = null
                    if root.kind is SyntaxKind.Impl {
                        supplied = concrete
                    }
                    semantic_capability(analysis, source, source, inputs, name!, concrete, supplied)?
                }
            }
        }
    }
    return Result<unit>.Ok(())
}

// The access context stays fixed even when a base lives in another package.
func semantic_capability(analysis: SemanticAnalysis, access: SourceFile, source: SourceFile,
    scope: SemanticScope, name: SyntaxNode, concrete: SemanticType, supplied: SemanticType?) -> Result<unit> {
    let found = semantic_type_symbol(analysis, source, scope, name)
    if (found == null || !(found!.kind is SymbolKind.Interface) ||
        found!.parameters.get_count() != 1u64) {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            303u32, "Expected a visible single-participant capability."))
    }
    let contract = found!
    if contract.checking_bases {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            303u32, "Circular capability inheritance."))
    }
    let role: SemanticSymbol = contract.parameters.get_first()!
    let bindings = SemanticScope(analysis, contract.scope.get_parent()!, null, null)
    let bound = SemanticSymbol(bindings, null, role.name, SymbolKind.Type, concrete, false)
    contract.checking_bases = true
    let checked = semantic_obligations(analysis, access, contract, bindings, role, concrete, supplied)
    contract.checking_bases = false
    bindings.destroy()
    return checked
}

func semantic_obligations(analysis: SemanticAnalysis, access: SourceFile, contract: SemanticSymbol,
    bindings: SemanticScope, role: SemanticSymbol, concrete: SemanticType, supplied: SemanticType?) -> Result<unit> {
    let source = contract.declaring_source.get_parent()!
    let root: SyntaxNode = contract.declaration.get_first()!
    for group in root.children() {
        if group.kind is SyntaxKind.Extends {
            for base in group.children() {
                let arguments: SyntaxNode = base.children.get_last()!
                if (!(base.kind is SyntaxKind.Capability) || base.children.get_count() != 2u64 ||
                    arguments.children.get_count() != 1u64) {
                    return Result<unit>.Err(semantic_error(analysis, source, base.span.start,
                        303u32, "A base capability needs one type argument."))
                }
                let argument = semantic_read_type(analysis, source, bindings, arguments.children.get_first()!)?
                semantic_capability(analysis, access, source, bindings, base.children.get_first()!, argument, supplied)?
            }
        }
    }
    let requirements = role.member_scope.get_child()
    if requirements != null {
        let members = requirements!
        for required in members.symbols() {
            let declaration: SyntaxNode = required.declaration.get_first()!
            if !semantic_satisfies(analysis, access, source, bindings, required, concrete, supplied)? {
                return Result<unit>.Err(semantic_error(analysis, source, declaration.span.start,
                    303u32, "Concrete type lacks a matching accessible capability method."))
            }
        }
    }
    return Result<unit>.Ok(())
}

func semantic_satisfies(analysis: SemanticAnalysis, access: SourceFile, source: SourceFile,
    bindings: SemanticScope, required: SemanticSymbol, concrete: SemanticType, supplied: SemanticType?) -> Result<bool> {
    let declaration: SyntaxNode = required.declaration.get_first()!
    if (!(required.kind is SymbolKind.Function) || semantic_body(required) != null ||
        semantic_generator(source, declaration)) {
        return Result<bool>.Ok(false)
    }
    var members = concrete.primitive_members.get_child()
    let owner = concrete.class_symbol.get_child()
    if owner != null {
        members = owner!.member_scope.get_child()
    }
    if members == null {
        return Result<bool>.Ok(false)
    }
    let candidate = members!.symbols.get(required.name)
    if candidate == null || !(candidate!.kind is SymbolKind.Function) {
        return Result<bool>.Ok(false)
    }
    let method = candidate!
    if method.builtin is BuiltinKind.None {
        let file = method.declaring_source.get_parent()!
        let syntax: SyntaxNode = method.declaration.get_first()!
        let exported = supplied == concrete && semantic_exported(method)
        if ((!exported && !semantic_accessible(access, method)) || semantic_private_method(file, syntax) ||
            semantic_generator(file, syntax)) {
            return Result<bool>.Ok(false)
        }
        semantic_signature(analysis, file, syntax)?
    }
    var unit_result = true
    for part in declaration.children() {
        if part.kind is SyntaxKind.Parameters {
            var formal = method.parameters.get_first()
            for node in part.children() {
                if formal == null {
                    return Result<bool>.Ok(false)
                }
                let parameter: SemanticSymbol = formal!
                let receiver = semantic_name(source, node) == `self`
                let first = formal == method.parameters.get_first()
                if receiver != (first && semantic_has_receiver(method)) {
                    return Result<bool>.Ok(false)
                }
                let annotation = node.children.get_first()
                if receiver {
                    // Builtin receivers have no syntax and always use implicit acquisition.
                    let declared = parameter.declaration.get_first()
                    let implicit = declared == null || declared!.children.get_count() == 0u64
                    if (annotation == null) != implicit {
                        return Result<bool>.Ok(false)
                    }
                }
                if annotation == null {
                    if !receiver || parameter.semantic_type != concrete {
                        return Result<bool>.Ok(false)
                    }
                } else {
                    let mode = semantic_acquisition(source, annotation!)
                    let expected = semantic_read_type(analysis, source, bindings,
                        semantic_parameter_type(source, annotation!))?
                    if (expected != parameter.semantic_type || !semantic_matching_mode(mode, parameter.acquisition) ||
                        semantic_read_only_parameter(source, annotation!, mode) != parameter.read_only_storage) {
                        return Result<bool>.Ok(false)
                    }
                }
                formal = parameter.parameter_function.get_next()
            }
            if formal != null {
                return Result<bool>.Ok(false)
            }
        } else if part.kind is SyntaxKind.ResultType {
            unit_result = false
            let result = semantic_read_type(analysis, source, bindings, part.children.get_first()!)?
            if method.semantic_type != result {
                return Result<bool>.Ok(false)
            }
        } else if (part != declaration.children.get_first() && !(part.kind is SyntaxKind.Visibility)) {
            return Result<bool>.Ok(false)
        }
    }
    return Result<bool>.Ok(!unit_result || method.semantic_type!.kind is ScalarKind.Unit)
}
