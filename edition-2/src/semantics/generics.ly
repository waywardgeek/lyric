package compiler
import "common"

pub func GenericSpecialization.get_hash(self) -> u64 {
    return self.hash_value
}

pub func GenericSpecialization.key_equals(self, key: TypeKey) -> bool {
    if len(self.arguments) != len(key.parts) {
        return false
    }
    var index = 0u64
    for part in key.parts {
        if self.arguments[index] != part {
            return false
        }
        index += 1u64
    }
    return true
}

// Copy only parser data. Walk both parent chains in lockstep; neither
// recursion nor a stack of pending siblings is necessary. Omit only the
// template's own binders, not generic calls inside the copied body.
func semantic_copy_template(root: SyntaxNode) -> SyntaxNode {
    let result = SyntaxNode(root.kind, root.span, root.text_offset, root.text_length, root.has_text)
    var source = root
    var target = result
    while true {
        var next = source.children.get_first()
        while true {
            if next == null {
                if source == root {
                    return result
                }
                next = source.parent.get_next()
                source = source.parent.get_parent()!
                target = target.parent.get_parent()!
            } else if source == root && next!.kind is SyntaxKind.TypeParameters {
                let binders: SyntaxNode = next!
                next = binders.parent.get_next()
            } else {
                break
            }
        }
        source = next!
        let child = SyntaxNode(source.kind, source.span, source.text_offset, source.text_length, source.has_text)
        target.children.append(child)
        target = child
    }
    return result
}

func GenericSpecialization.GenericSpecialization(self, analysis: SemanticAnalysis, template: SemanticSymbol,
    key: TypeKey, depth: u64) {
    self.arguments = copy key.parts
    self.hash_value = key.get_hash()
    self.depth = depth
    let inserted = template.instances.try_insert(self, key)
    assert(inserted)
    analysis.instances.append(self)
    let scope = SemanticScope(analysis, null, null)
    self.private_scope.insert(scope)
    let root = semantic_copy_template(template.declaration.get_child()!)
    let function = SemanticSymbol(scope, root, template.name, SymbolKind.Function, template.semantic_type, false)
    self.callable.insert(function)
    template.declaring_source.get_parent()!.body_owners.prepend(function)
}

// Check names even when no call ever requests a concrete body. The template
// scope has no runtime parameters and is not on the concrete lookup path.
func semantic_template(analysis: SemanticAnalysis, source: SourceFile, declaration: SyntaxNode) -> Result<unit> {
    let template = declaration.declared_symbol.get_parent()!
    let scope = SemanticScope(analysis, analysis.global_scope.get_child()!, template)
    let template_name: SyntaxNode = declaration.children.get_first()!
    var current = template_name.parent.get_next()
    while current != null {
        let group: SyntaxNode = current!
        if group.kind is SyntaxKind.TypeParameters || group.kind is SyntaxKind.Parameters {
            var child = group.children.get_first()
            while child != null {
                let node: SyntaxNode = child!
                if group.kind is SyntaxKind.TypeParameters && node.children.get_count() != 0 {
                    return Result<unit>.Err(semantic_unsupported(analysis, source, node))
                }
                let name = semantic_name(source, node)
                semantic_unique(analysis, source, scope, node, name)?
                if group.kind is SyntaxKind.TypeParameters {
                    let binder = SemanticSymbol(scope, node, name, SymbolKind.Type, null, false)
                } else {
                    let annotation = node.children.get_first()
                    if annotation == null {
                        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
                    }
                    let parameter = SemanticSymbol(scope, node, name, SymbolKind.Parameter, null, false)
                    parameter.acquisition = semantic_acquisition(source, annotation!)
                    template.parameters.append(parameter)
                }
                child = node.parent.get_next()
            }
        } else if (!(group.kind is SyntaxKind.ResultType) && !(group.kind is SyntaxKind.Block) &&
            !(group.kind is SyntaxKind.Visibility)) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, group))
        }
        current = group.parent.get_next()
    }
    if semantic_body(template) == null {
        return Result<unit>.Err(semantic_unsupported(analysis, source, declaration))
    }
    return Result<unit>.Ok(())
}

func semantic_binders(template: SemanticSymbol) -> SyntaxNode {
    let name: SyntaxNode = template.declaration.get_child()!.children.get_first()!
    return name.parent.get_next()!
}

// Reuse before charging discovery depth. Only the current lexical function
// can be the requester; the global scope and ordinary declarations start at zero.
func semantic_specialize(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol, key: TypeKey) -> Result<unit> {
    if (template.scope.get_parent() != analysis.global_scope.get_child() ||
        len(key.parts) != semantic_binders(template).children.get_count()) {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            303u32, "Incorrect generic argument count."))
    }
    let table = analysis.compilation.get_parent()!.types.get_parent()!
    for part in key.parts {
        if part.table.get_parent() != table {
            return Result<unit>.Err(semantic_unsupported(analysis, source, callee))
        }
    }
    var found = template.instances.get(key)
    if found == null {
        var depth = 0u64
        var outer: SemanticScope? = scope
        while outer != null {
            let level = outer!
            let owner = level.function.get_parent()
            if owner != null {
                let requester = owner!.specialization.get_parent()
                if requester != null {
                    depth = requester!.depth + 1u64
                }
                break
            }
            outer = level.lexical_parent.get_parent()
        }
        if depth > 1024u64 {
            return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
                344u32, "Generic discovery depth exceeds 1024."))
        }
        let instance = GenericSpecialization(analysis, template, key, depth)
        let concrete = instance.callable.get_child()!
        semantic_signature(analysis, template.declaring_source.get_parent()!, concrete.declaration.get_child()!)?
        found = instance
    }
    IdentifierBinding(callee, found!.callable.get_child()!)
    return Result<unit>.Ok(())
}

// A pending comparison owns no binding. Syntax and canonical type trees
// stay fixed while we descend; no expression is checked during this walk.
struct TypeComparison {
    pattern: SyntaxNode
    actual: SemanticType
}

func semantic_infer_shape(source: SourceFile, scope: SemanticScope,
    pattern: SyntaxNode, actual: SemanticType) -> bool {
    var work = [TypeComparison { pattern: pattern, actual: actual }]
    while len(work) != 0u64 {
        let top = len(work) - 1u64
        let node: SyntaxNode = work[top].pattern
        let value = work[top].actual
        work.truncate(top)
        if node.kind is SyntaxKind.TypeName {
            let binder = scope.symbols.get(semantic_name(source, node))
            if binder != null && binder!.kind is SymbolKind.Type {
                if binder!.semantic_type != null && binder!.semantic_type != value {
                    return false
                }
                binder!.semantic_type = value
            }
        } else if node.kind is SyntaxKind.ArrayType {
            if !(value.kind is ScalarKind.Array) {
                return false
            }
            work.push(TypeComparison { pattern: node.children.get_first()!, actual: value.element.get_parent()! })
        } else if node.kind is SyntaxKind.TypeGroup {
            let first: SyntaxNode = node.children.get_first()!
            if first.parent.get_next() == null && !node.has_text {
                work.push(TypeComparison { pattern: first, actual: value })
                continue
            }
            if (!(value.kind is ScalarKind.Tuple) ||
                value.components.get_length() != node.children.get_count()) {
                return false
            }
            var child: SyntaxNode? = first
            var index = 0u64
            while child != null {
                let part: SyntaxNode = child!
                let component = value.components.get_at(index)
                work.push(TypeComparison { pattern: part, actual: component.target.get_parent()! })
                index += 1u64
                child = part.parent.get_next()
            }
        }
    }
    return true
}

func semantic_infer(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol) -> Result<unit> {
    let call = callee.parent.get_parent()!
    if call.children.get_count() - 1u64 != template.parameters.get_count() {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            303u32, "Incorrect argument count."))
    }
    // Nested calls can use this very template. Finish all acquisitions before
    // borrowing its type symbols for a non-reentrant structural comparison.
    var argument = callee.parent.get_next()
    var parameter = template.parameters.get_first()
    while argument != null {
        let value: SyntaxNode = argument!
        let acquired = semantic_acquire_input(analysis, source, scope, value, parameter!, null)?
        argument = value.parent.get_next()
        parameter = parameter!.parameter_function.get_next()
    }
    let origin = template.declaring_source.get_parent()!
    let variables = template.function_scope.get_child()!
    argument = callee.parent.get_next()
    parameter = template.parameters.get_first()
    while argument != null {
        let value: SyntaxNode = argument!
        let annotation = parameter!.declaration.get_child()!.children.get_first()!
        let pattern = semantic_parameter_type(origin, annotation)
        let actual = semantic_unwrap(value).fact!.semantic_type
        if !semantic_infer_shape(origin, variables, pattern, actual) {
            break
        }
        argument = value.parent.get_next()
        parameter = parameter!.parameter_function.get_next()
    }
    // Collect in declaration order and clear even a partially matched shape.
    var key = TypeKey { tag: 0u64, element: null, nominal: null, parts: [] }
    var current = semantic_binders(template).children.get_first()
    while current != null {
        let node: SyntaxNode = current!
        let binder = node.declared_symbol.get_parent()!
        if binder.semantic_type != null {
            key.parts.push(binder.semantic_type!)
            binder.semantic_type = null
        }
        current = node.parent.get_next()
    }
    if argument != null {
        return Result<unit>.Err(semantic_error(analysis, source, argument!.span.start,
            304u32, "Argument conflicts with generic parameter shape."))
    }
    return semantic_specialize(analysis, source, scope, callee, template, key)
}
