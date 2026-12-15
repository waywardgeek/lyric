package compiler
import "common"

// Parser depth bounds this walk. Only the first occurrence gets a link;
// checking reports duplicates after the initializer has been checked.
func semantic_prepare_pattern(source: SourceFile, scope: SemanticScope,
    pattern: SyntaxNode, declaration: SyntaxNode, mutable_binding: bool) {
    if pattern.kind is SyntaxKind.PatternTuple {
        var child = pattern.children.get_first()
        while child != null {
            let part: SyntaxNode = child!
            semantic_prepare_pattern(source, scope, part, part, mutable_binding)
            child = part.parent.get_next()
        }
    } else if pattern.kind is SyntaxKind.PatternName && pattern.children.get_count() == 1u64 {
        let leaf: SyntaxNode = pattern.children.get_first()!
        if leaf.kind is SyntaxKind.Name {
            let name = semantic_name(source, leaf)
            if scope.symbols.get(name) == null {
                SemanticSymbol(scope, declaration, name, SymbolKind.Local, null, mutable_binding)
            }
        }
    }
}

// Preparation establishes identities, not successful checking. Populate all
// immediate locals before branch frames can enumerate this scope, so frame
// push/pop membership remains stable even for declarations later in the block.
func semantic_prepare_block(analysis: SemanticAnalysis, source: SourceFile,
    parent: SemanticScope, block: SyntaxNode) -> SemanticScope {
    let existing = block.block_scope.get_parent()
    if existing != null {
        return existing!
    }
    let scope = SemanticScope(analysis, parent, null)
    scope.block.insert(block)
    // Preparation and structural work share one declaration inventory.
    var current = block.children.get_first()
    var resume: SyntaxNode? = null
    if current != null && current!.kind is SyntaxKind.Prepare {
        let prepare: SyntaxNode = current!
        resume = prepare.parent.get_next()
        let body: SyntaxNode = prepare.children.get_first()!
        current = body.children.get_first()
    }
    while current != null || resume != null {
        if current == null {
            current = resume
            resume = null
        }
        let node: SyntaxNode = current!
        current = node.parent.get_next()
        if node.kind is SyntaxKind.Binding {
            // A plain name declares the statement's one symbol. Each nested
            // name needs a distinct declaration endpoint on its own leaf.
            let pattern: SyntaxNode = node.children.get_first()!
            semantic_prepare_pattern(source, scope, pattern, node, semantic_text(source, node, "var"))
        }
    }
    return scope
}

// Preview is not checking. It reuses real scopes and declaration identities but
// does not set assignment flags, create use bindings, or publish expression facts.
// Source-position lookup keeps prepared future locals outside their visibility.
func semantic_preview_branch(source: SourceFile, parent: SemanticScope,
    table: CanonicalTypes, branch: SyntaxNode) -> SemanticPreview {
    if branch.kind is SyntaxKind.If {
        return semantic_preview_if(source, parent, table, branch)
    }
    let analysis = parent.analysis.get_parent()!
    let scope = semantic_prepare_block(analysis, source, parent, branch)
    let unit_type = canonical_type(table, ScalarKind.Unit)
    var current: SyntaxNode? = branch.children.get_first()
    while current != null {
        let statement: SyntaxNode = current!
        current = statement.parent.get_next()
        if statement.kind is SyntaxKind.Binding {
            let symbol: SemanticSymbol? = statement.declared_symbol.get_parent()
            // Checking diagnoses duplicates and unsupported patterns.
            if symbol != null {
                let pattern: SyntaxNode = statement.children.get_first()!
                let value: SyntaxNode? = pattern.parent.get_next()
                var hint: SemanticType? = null
                if value != null && value!.kind is SyntaxKind.Annotation {
                    let annotation: SyntaxNode = value!
                    // Preserve the indexed element width before the destination can widen it.
                    var type_node: SyntaxNode = semantic_acquired_node(source, annotation.children.get_first()!)
                    var depth = 0u64
                    while type_node.kind is SyntaxKind.ArrayType {
                        depth += 1u64
                        type_node = type_node.children.get_first()!
                    }
                    if type_node.kind is SyntaxKind.TypeName {
                        let name = semantic_name(source, type_node)
                        let type_symbol = scope_lookup_at(source, scope, name, type_node.span.start.offset)
                        if type_symbol != null && type_symbol!.kind is SymbolKind.Type {
                            hint = type_symbol!.semantic_type
                        }
                    }
                    while hint != null && depth != 0u64 {
                        let element = hint!
                        if semantic_array_element(element) {
                            hint = canonical_array(element)
                        } else {
                            hint = null
                        }
                        depth -= 1u64
                    }
                } else if value != null {
                    let initializer: SyntaxNode = value!
                    hint = semantic_preview_type(source, scope, table, initializer)
                }
                symbol!.semantic_type = hint
            }
        } else if statement.kind is SyntaxKind.Return {
            return SemanticPreview{semantic_type: null, continues: false}
        } else {
            var expression: SyntaxNode? = null
            if statement.kind is SyntaxKind.ExpressionStatement {
                expression = statement.children.get_first()
            } else if statement.kind is SyntaxKind.If {
                expression = statement
            }
            if expression != null {
                let node: SyntaxNode = semantic_unwrap(expression!)
                var hint: SemanticType? = null
                if node.kind is SyntaxKind.If {
                    let preview = semantic_preview_if(source, scope, table, node)
                    if !preview.continues {
                        return preview
                    }
                    hint = preview.semantic_type
                } else if current == null {
                    hint = semantic_preview_type(source, scope, table, node)
                }
                if current == null {
                    return SemanticPreview{semantic_type: hint, continues: true}
                }
            }
        }
    }
    return SemanticPreview{semantic_type: unit_type, continues: true}
}

func semantic_preview_if(source: SourceFile, scope: SemanticScope,
    table: CanonicalTypes, node: SyntaxNode) -> SemanticPreview {
    let condition: SyntaxNode = node.children.get_first()!
    let then_arm: SyntaxNode = condition.parent.get_next()!
    let left = semantic_preview_branch(source, scope, table, then_arm)
    let alternative: SyntaxNode? = then_arm.parent.get_next()
    var right = SemanticPreview{
        semantic_type: canonical_type(table, ScalarKind.Unit), continues: true}
    if alternative != null {
        right = semantic_preview_branch(source, scope, table, alternative!)
    }
    if !left.continues {
        return right
    }
    if !right.continues {
        return left
    }
    if left.semantic_type == right.semantic_type {
        return left
    }
    if left.semantic_type == null || right.semantic_type == null {
        return SemanticPreview{semantic_type: null, continues: true}
    }
    let left_type = left.semantic_type!
    let right_type = right.semantic_type!
    let hint = semantic_arithmetic_type(left_type, right_type)
    return SemanticPreview{semantic_type: hint, continues: true}
}
