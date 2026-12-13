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
    let result = SyntaxNode(root.kind, copy root.span, root.text_offset, root.text_length, root.has_text)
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
        let child = SyntaxNode(source.kind, copy source.span, source.text_offset, source.text_length, source.has_text)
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
    self.owned_scopes.append(scope)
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
    // Only the checking phase may attach new call bindings. Published IR
    // describes a frozen analysis, even if the requested key already exists.
    if (!(template.kind is SymbolKind.Template) || analysis.ir.get_child() != null ||
        scope.analysis.get_parent() != analysis || template.function_scope.get_child() == null) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, callee))
    }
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
        let requester = scope.instance.get_parent()
        if requester != null {
            depth = requester!.depth + 1u64
        }
        if depth > 1024u64 {
            return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
                344u32, "Generic discovery depth exceeds 1024."))
        }
        let instance = GenericSpecialization(analysis, template, key, depth)
        found = instance
    }
    let concrete = found!.callable.get_child()!
    semantic_signature(analysis, template.declaring_source.get_parent()!, concrete.declaration.get_child()!)?
    IdentifierBinding(callee, concrete)
    return Result<unit>.Ok(())
}

// A pending comparison owns no binding. Syntax and canonical type trees
// stay fixed while we descend; no expression is checked during this walk.
struct TypeComparison {
    pattern: SyntaxNode
    actual: SemanticType
}

func semantic_match_shape(source: SourceFile, scope: SemanticScope,
    pattern: SyntaxNode, actual: SemanticType, exact: bool) -> bool {
    var work = [TypeComparison { pattern: pattern, actual: actual }]
    while len(work) != 0u64 {
        let top = len(work) - 1u64
        let node: SyntaxNode = work[top].pattern
        let value = work[top].actual
        work.truncate(top)
        if exact && node.fact != null {
            if node.fact!.semantic_type != value {
                return false
            }
        } else if node.kind is SyntaxKind.TypeName {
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
        if !semantic_match_shape(origin, variables, pattern, actual, false) {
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

// Pattern syntax has parser-bounded depth. Resolve every concrete leaf,
// including those in shapes that cannot match and arms after a wildcard.
func semantic_pattern_types(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, variables: SemanticScope, node: SyntaxNode) -> Result<unit> {
    if node.kind is SyntaxKind.ArrayType || node.kind is SyntaxKind.TypeGroup {
        var child = node.children.get_first()
        while child != null {
            let part: SyntaxNode = child!
            semantic_pattern_types(analysis, source, scope, variables, part)?
            child = part.parent.get_next()
        }
    } else if !(node.kind is SyntaxKind.Wildcard) {
        if node.kind is SyntaxKind.TypeName && variables.symbols.get(semantic_name(source, node)) != null {
            return Result<unit>.Ok(())
        }
        let concrete = semantic_read_type(analysis, source, scope, node)?
        let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
        node.fact = SemanticFact(concrete, ValueCategory.Value, absent)
    }
    return Result<unit>.Ok(())
}

func semantic_match_type(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, function: SemanticSymbol?, node: SyntaxNode,
    expected: SemanticType?, value_mode: bool) -> Result<bool> {
    let first: SyntaxNode = node.children.get_first()!
    var subject: SyntaxNode = first
    var position = 1u32
    let variables = SemanticScope(analysis, scope, null)
    if first.kind is SyntaxKind.TypeParameters {
        var child = first.children.get_first()
        while child != null {
            let declaration: SyntaxNode = child!
            let name = semantic_name(source, declaration)
            semantic_unique(analysis, source, variables, declaration, name)?
            let variable = SemanticSymbol(variables, declaration, name, SymbolKind.Type, null, false)
            child = declaration.parent.get_next()
        }
        subject = first.parent.get_next()!
        position += 1u32
    }
    let queried = semantic_query(analysis, source, scope, subject)?
    var current = subject.parent.get_next()
    while current != null {
        let arm: SyntaxNode = current!
        if !(arm.kind is SyntaxKind.MatchArm) || arm.children.get_count() != 2u32 {
            return Result<bool>.Err(semantic_unsupported(analysis, source, arm))
        }
        semantic_pattern_types(analysis, source, scope, variables, arm.children.get_first()!)?
        current = arm.parent.get_next()
    }
    current = subject.parent.get_next()
    while current != null {
        let arm: SyntaxNode = current!
        let pattern = arm.children.get_first()!
        let matched = pattern.kind is SyntaxKind.Wildcard || semantic_match_shape(source,
            variables, pattern, queried.semantic_type, true)
        // The header is not a lexical parent. Publish just this arm's bindings
        // and clear scratch before any selected expression can be checked.
        var parent = scope
        if matched && first.kind is SyntaxKind.TypeParameters {
            parent = SemanticScope(analysis, scope, null)
        }
        var entry = variables.symbols.get_first()
        while entry != null {
            let binder = entry!
            if matched && binder.semantic_type != null {
                let local = SemanticSymbol(parent, null, binder.name, SymbolKind.Type, binder.semantic_type, false)
            }
            binder.semantic_type = null
            entry = binder.scope.get_next()
        }
        if matched {
            let block = arm.children.get_last()!
            if !(block.kind is SyntaxKind.Block) {
                return Result<bool>.Err(semantic_unsupported(analysis, source, arm))
            }
            let continues = semantic_block(analysis, source, parent, function, block, expected, value_mode)?
            let table = analysis.compilation.get_parent()!.types.get_parent()!
            var result = canonical_type(table, ScalarKind.Unit)
            if value_mode && continues {
                result = block.fact!.semantic_type
            }
            let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
            let fact = SemanticFact(result, ValueCategory.Value, absent)
            fact.selected_arm = position
            node.fact = fact
            node.semantic_continues = continues
            return Result<bool>.Ok(continues)
        }
        current = arm.parent.get_next()
        position += 1u32
    }
    return Result<bool>.Err(semantic_error(analysis, source, semantic_position(source, node),
        346u32, "No matching type arm."))
}
