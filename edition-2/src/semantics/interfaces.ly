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
    return Result<unit>.Err(semantic_unsupported(analysis, source, binding))
}
