package compiler
import "common"

// Preparation establishes identities, not successful checking. Populate all
// immediate locals before branch frames can enumerate this scope, so frame
// push/pop membership remains stable even for declarations later in the block.
func semantic_prepare_block(analysis: SemanticAnalysis, source: SourceFile,
    parent: SemanticScope, block: const ref SyntaxNode) -> SemanticScope {
    let existing = block.block_scope.get_parent()
    if existing != null {
        return existing!
    }
    let scope = SemanticScope(analysis, parent, null)
    scope.block.insert(block)
    var current = block.children.get_first()
    while current != null {
        let node: SyntaxNode = current!
        current = node.parent.get_next()
        if !(node.kind is SyntaxKind.Binding) {
            continue
        }
        let pattern = node.children.get_first()
        if pattern == null {
            continue
        }
        if !(pattern!.kind is SyntaxKind.PatternName) || pattern!.children.get_count() != 1u64 {
            continue
        }
        let name_node: SyntaxNode = pattern!.children.get_first()!
        if !(name_node.kind is SyntaxKind.Name) {
            continue
        }
        let name = semantic_name(source, name_node)
        // Keep only the first declaration for a same-scope name. The ordinary
        // source-order uniqueness check diagnoses later duplicates, without
        // discovery either emitting an early error or borrowing their type.
        if scope.symbols.get(name) == null {
            SemanticSymbol(scope, node, name, SymbolKind.Local, null,
                semantic_text(source, node, "var"))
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
    let scope = semantic_prepare_block(analysis, source, parent, const ref branch)
    let unit_type = canonical_type(table, ScalarKind.Unit)
    var current: SyntaxNode? = branch.children.get_first()
    while current != null {
        let statement: SyntaxNode = current!
        current = statement.parent.get_next()
        if statement.kind is SyntaxKind.Binding {
            let symbol: SemanticSymbol? = statement.declared_symbol.get_parent()
            if symbol == null {
                // A duplicate or unsupported pattern is diagnosed by checking.
                continue
            }
            let pattern: SyntaxNode = statement.children.get_first()!
            var value: SyntaxNode? = pattern.parent.get_next()
            var hint: SemanticType? = null
            if value != null && value!.kind is SyntaxKind.Annotation {
                let annotation: SyntaxNode = value!
                let type_node = semantic_acquired_node(source, annotation.children.get_first()!)
                if type_node.kind is SyntaxKind.TypeName {
                    let name = semantic_name(source, type_node)
                    let type_symbol = scope_lookup_at(scope, name, type_node.span.start.offset)
                    if type_symbol != null && type_symbol!.kind is SymbolKind.Type {
                        hint = type_symbol!.semantic_type
                    }
                }
                value = annotation.parent.get_next()
            } else if value != null {
                let initializer: SyntaxNode = value!
                hint = semantic_preview_type(source, scope, table, initializer)
            }
            symbol!.semantic_type = hint
        } else if (statement.kind is SyntaxKind.Return
            || statement.kind is SyntaxKind.Break || statement.kind is SyntaxKind.Continue) {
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
