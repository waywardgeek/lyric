// Ordered borrow checking walks the existing syntax tree, never an event graph.
// Numeric traversal phases live on nodes only during this pass. Branch/loop
// frames hold plain boolean flow values; the touched membership guarantees reset.
package compiler
import "common"

// Only borrowed formal storage participates in cross-parameter aliasing.
// Ordinary scalar parameters are independent values, unlike array descriptors.
func borrow_formal(root: const ref SyntaxNode) -> SemanticSymbol? {
    let symbol = root.declared_symbol.get_parent()
    if symbol == null {
        return null
    }
    let parameter = symbol!
    if !(parameter.kind is SymbolKind.Parameter) {
        return null
    }
    if (parameter.acquisition is Acquisition.Value &&
        !(parameter.semantic_type!.kind is ScalarKind.Array)) {
        return null
    }
    return parameter
}

func borrow_use(analysis: SemanticAnalysis, source: SourceFile,
    node: const ref SyntaxNode, site: const ref SyntaxNode,
    focus: LifetimeEffect?) -> Result<unit> {
    let selected = semantic_acquired_node(source, node)
    if !selected.lifetime_invalid {
        return Result<unit>.Ok(())
    }
    if focus != null {
        var depth = 0u64
        let root = lifetime_storage_root(source, const ref selected, ref depth)
        let used = borrow_formal(const ref root)
        // Same-formal errors are diagnosed by the subsequent local walk.
        // A summary records only uncertainty that the caller must resolve.
        if used != null && used! != focus!.parameter.get_parent()! {
            lifetime_require(focus!, used!, depth)
        }
        return Result<unit>.Ok(())
    }
    return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, site), 326u32,
            "Borrowed storage may have been invalidated."))
}

func borrow_mutate(analysis: SemanticAnalysis, source: SourceFile,
    node: const ref SyntaxNode, site: const ref SyntaxNode,
    extra_depth: u64, focus: LifetimeEffect?) -> Result<unit> {
    var depth = 0u64
    let root = lifetime_storage_root(source, const ref node, ref depth)
    depth = depth + extra_depth
    if focus != null {
        let mutated = borrow_formal(const ref root)
        if (mutated == null || mutated! != focus!.parameter.get_parent()! ||
            depth != focus!.depth) {
            return Result<unit>.Ok(())
        }
    }
    var pending = analysis.lifetime_touched.get_first()
    while pending != null {
        let selected = pending!
        // Enrollment includes control and metadata nodes so branch membership
        // is fixed. Only checked storage selections have provenance to resolve.
        var storage = selected.kind is SyntaxKind.Parameter
        if selected.kind is SyntaxKind.Index && selected.fact != null {
            storage = true
        }
        if selected.kind is SyntaxKind.Name && selected.fact != null {
            let binding = selected.binding.get_child()
            if binding != null {
                let symbol = binding!.symbol.get_parent()!
                storage = !(symbol.kind is SymbolKind.Function)
            }
        }
        if storage {
            var selected_depth = 0u64
            let selected_root = lifetime_storage_root(source, const ref selected,
                ref selected_depth)
            var overlaps = selected_root == root && selected_depth > depth
            if focus != null {
                let used = borrow_formal(const ref selected_root)
                overlaps = overlaps || (used != null &&
                    used! != focus!.parameter.get_parent()!)
            }
            if overlaps {
                if focus == null && selected.lifetime_active {
                    return Result<unit>.Err(semantic_error(analysis, source,
                        semantic_position(source, site), 324u32,
                        "Cannot modify an array while its storage is selected."))
                }
                selected.lifetime_invalid = true
            }
        }
        pending = selected.lifetime_analysis.get_next()
    }
    return Result<unit>.Ok(())
}

func borrow_name(analysis: SemanticAnalysis, source: SourceFile, node: const ref SyntaxNode, focus: LifetimeEffect?) -> Result<unit> {
    let binding = node.binding.get_child()
    if binding != null {
        let symbol = binding!.symbol.get_parent()!
        let declaration: SyntaxNode = symbol.declaration.get_child()!
        if symbol.kind is SymbolKind.Parameter {
            borrow_use(analysis, source, const ref declaration, const ref node, focus)?
        } else if (symbol.kind is SymbolKind.Local &&
            (!(symbol.acquisition is Acquisition.Value) ||
                (symbol.semantic_type!.kind is ScalarKind.Array && !symbol.owns_array))) {
            let initializer: SyntaxNode = declaration.children.get_last()!
            borrow_use(analysis, source, const ref initializer, const ref node, focus)?
        }
    }
    node.lifetime_invalid = false
    return Result<unit>.Ok(())
}

// Substitute one callee ordering fact through actual storage. Cross-formal
// uncertainty is exported only for this walk's focused mutation; concrete local
// overlap is checked once summaries have converged.
func borrow_ordered(analysis: SemanticAnalysis, source: SourceFile,
    mutated: const ref SyntaxNode, mutation_depth: u64,
    used: const ref SyntaxNode, use_depth: u64,
    site: const ref SyntaxNode, focus: LifetimeEffect?) -> Result<unit> {
    var changed_depth = 0u64
    let changed_root = lifetime_storage_root(source, const ref mutated, ref changed_depth)
    changed_depth = changed_depth + mutation_depth
    var selected_depth = 0u64
    let selected_root = lifetime_storage_root(source, const ref used, ref selected_depth)
    selected_depth = selected_depth + use_depth
    if focus == null {
        if changed_root == selected_root && selected_depth > changed_depth {
            return Result<unit>.Err(semantic_error(analysis, source,
            semantic_position(source, site), 326u32,
            "Borrowed storage may have been invalidated."))
        }
    } else {
        let changed_parameter = borrow_formal(const ref changed_root)
        let used_parameter = borrow_formal(const ref selected_root)
        if (changed_parameter != null && used_parameter != null &&
            changed_parameter! == focus!.parameter.get_parent()! &&
            changed_depth == focus!.depth &&
            used_parameter! != changed_parameter!) {
            lifetime_require(focus!, used_parameter!, selected_depth)
        }
    }
    return Result<unit>.Ok(())
}

func borrow_call(analysis: SemanticAnalysis, source: SourceFile,
    node: const ref SyntaxNode, focus: LifetimeEffect?) -> Result<unit> {
    let callee: SyntaxNode = node.children.get_first()!
    if !(node.fact!.array_operation is ArrayOperation.None) {
        let receiver: SyntaxNode = callee.children.get_first()!
        borrow_use(analysis, source, const ref receiver, const ref node, focus)?
        receiver.lifetime_active = false
        borrow_mutate(analysis, source, const ref receiver, const ref receiver, 0u64, focus)?
        return Result<unit>.Ok(())
    }
    let symbol = callee.binding.get_child()!.symbol.get_parent()!
    var argument: SyntaxNode? = callee.parent.get_next()
    while argument != null {
        let actual: SyntaxNode = argument!
        borrow_use(analysis, source, const ref actual, const ref actual, focus)?
        argument = actual.parent.get_next()
    }
    // Final argument uses precede effects. Post-effect argument uses would reject
    // safe use-before-growth helpers and invent a lifetime requirement.
    var parameter = symbol.parameters.get_first()
    argument = callee.parent.get_next()
    while parameter != null && argument != null {
        let formal = parameter!
        let actual: SyntaxNode = argument!
        var effect = formal.lifetime_effects.get_first()
        while effect != null {
            let mutation = effect!
            var requirement = mutation.requirements.get_first()
            while requirement != null {
                let ordered = requirement!
                var used_parameter = symbol.parameters.get_first()
                var used_argument: SyntaxNode? = callee.parent.get_next()
                while used_parameter != null && used_argument != null {
                    if used_parameter! == ordered.parameter.get_parent()! {
                        let used: SyntaxNode = used_argument!
                        borrow_ordered(analysis, source, const ref actual,
                            mutation.depth, const ref used, ordered.depth,
                            const ref node, focus)?
                        break
                    }
                    used_parameter = used_parameter!.parameter_function.get_next()
                    used_argument = used_argument!.parent.get_next()
                }
                requirement = ordered.effect.get_next()
            }
            borrow_mutate(analysis, source, const ref actual, const ref node, mutation.depth, focus)?
            effect = mutation.parameter.get_next()
        }
        parameter = formal.parameter_function.get_next()
        argument = actual.parent.get_next()
    }
    return Result<unit>.Ok(())
}

// The sole cursor follows maintained parent/sibling links. Control nodes keep
// their phase while a child executes; no stack of node handles is constructed.
func borrow_walk(analysis: SemanticAnalysis, source: SourceFile,
    root: const ref SyntaxNode, focus: LifetimeEffect?) -> Result<unit> {
    var node: SyntaxNode = root
    var completed: SyntaxNode = root
    var entering = true
    var continues = true
    while true {
        var descend: SyntaxNode? = null
        var complete = false
        if entering {
            node.lifetime_phase = 0u8
            continues = true
            if node.kind is SyntaxKind.Name {
                borrow_name(analysis, source, const ref node, focus)?
                complete = true
            } else if node.kind is SyntaxKind.If {
                node.lifetime_phase = 1u8
                descend = node.children.get_first()
            } else if node.kind is SyntaxKind.While {
                lifetime_loop(analysis, LifetimeLoopStep.Begin)
                node.lifetime_phase = 1u8
                descend = node.children.get_first()
            } else if node.kind is SyntaxKind.Break || node.kind is SyntaxKind.Continue {
                if node.kind is SyntaxKind.Break {
                    lifetime_loop(analysis, LifetimeLoopStep.Break)
                } else {
                    lifetime_loop(analysis, LifetimeLoopStep.Backedge)
                }
                continues = false
                complete = true
            } else if node.kind is SyntaxKind.Binding {
                let pattern: SyntaxNode = node.children.get_first()!
                var initializer: SyntaxNode? = pattern.parent.get_next()
                if initializer != null && initializer!.kind is SyntaxKind.Annotation {
                    initializer = initializer!.parent.get_next()
                }
                descend = initializer
                complete = descend == null
            } else if node.kind is SyntaxKind.Call {
                let callee: SyntaxNode = node.children.get_first()!
                if !(node.fact!.array_operation is ArrayOperation.None) {
                    descend = callee.children.get_first()
                    node.lifetime_phase = 1u8
                } else {
                    let symbol = callee.binding.get_child()!.symbol.get_parent()!
                    if (source.sources.get_parent()!.unsafe_mode &&
                        symbol.builtin is BuiltinKind.Assert) {
                        complete = true
                    } else {
                        descend = callee.parent.get_next()
                        if descend == null {
                            borrow_call(analysis, source, const ref node, focus)?
                            complete = true
                        }
                    }
                }
            } else if node.kind is SyntaxKind.DiscardResult {
                complete = true
            } else {
                descend = node.children.get_first()
                complete = descend == null
                if complete && node.kind is SyntaxKind.Return {
                    continues = false
                }
            }
        } else if node.kind is SyntaxKind.If {
            let condition: SyntaxNode = node.children.get_first()!
            let then_node: SyntaxNode = condition.parent.get_next()!
            if node.lifetime_phase == 1u8 {
                if continues {
                    borrow_use(analysis, source, const ref condition, const ref condition, focus)?
                    lifetime_branch(analysis, LifetimeBranchStep.Begin, false, false)
                    node.lifetime_phase = 2u8
                    descend = then_node
                } else {
                    complete = true
                }
            } else if node.lifetime_phase == 2u8 {
                node.lifetime_then = continues
                lifetime_branch(analysis, LifetimeBranchStep.Else, false, false)
                node.lifetime_phase = 3u8
                descend = then_node.parent.get_next()
                if descend == null {
                    lifetime_branch(analysis, LifetimeBranchStep.Finish,
                        node.lifetime_then, true)
                    continues = true
                    complete = true
                }
            } else {
                lifetime_branch(analysis, LifetimeBranchStep.Finish,
                    node.lifetime_then, continues)
                continues = node.lifetime_then || continues
                complete = true
            }
        } else if node.kind is SyntaxKind.While {
            let condition: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 1u8 && continues {
                borrow_use(analysis, source, const ref condition, const ref condition, focus)?
                lifetime_loop(analysis, LifetimeLoopStep.Condition)
                node.lifetime_phase = 2u8
                descend = condition.parent.get_next()
            } else {
                if node.lifetime_phase == 2u8 && continues {
                    lifetime_loop(analysis, LifetimeLoopStep.Backedge)
                }
                let changed = lifetime_loop(analysis, LifetimeLoopStep.Repeat)
                if changed {
                    node.lifetime_phase = 1u8
                    descend = condition
                } else {
                    lifetime_loop(analysis, LifetimeLoopStep.Finish)
                    continues = true
                    complete = true
                }
            }
        } else if !continues {
            // A transferred RHS cannot perform its pending store or method.
            // Protection is an evaluation obligation, not a lexical lock.
            if node.kind is SyntaxKind.Assignment || node.kind is SyntaxKind.Index {
                let selected: SyntaxNode = node.children.get_first()!
                selected.lifetime_active = false
            } else if (node.kind is SyntaxKind.Call &&
                !(node.fact!.array_operation is ArrayOperation.None)) {
                let member: SyntaxNode = node.children.get_first()!
                let selected: SyntaxNode = member.children.get_first()!
                selected.lifetime_active = false
            }
            // Logical operators have an outstanding skipped-path join even when
            // their evaluated right side transfers control.
            if node.kind is SyntaxKind.Binary && node.lifetime_phase == 1u8 {
                lifetime_branch(analysis, LifetimeBranchStep.Else, false, false)
                lifetime_branch(analysis, LifetimeBranchStep.Finish, false, true)
                continues = true
            }
            complete = true
        } else if node.kind is SyntaxKind.Assignment {
            let target: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 0u8 {
                target.lifetime_active = true
                node.lifetime_phase = 1u8
                descend = target.parent.get_next()
            } else {
                borrow_use(analysis, source, const ref target, const ref target, focus)?
                target.lifetime_active = false
                if target.fact!.semantic_type.kind is ScalarKind.Array {
                    borrow_mutate(analysis, source, const ref target, const ref target, 0u64, focus)?
                }
                complete = true
            }
        } else if node.kind is SyntaxKind.Call {
            let callee: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 1u8 {
                let receiver: SyntaxNode = callee.children.get_first()!
                receiver.lifetime_active = true
                node.lifetime_phase = 2u8
                descend = callee.parent.get_next()
            } else {
                // The completed child may be a method receiver beneath Member;
                // method phase 2 always completes its sole explicit argument.
                if node.lifetime_phase == 2u8 {
                    borrow_call(analysis, source, const ref node, focus)?
                    complete = true
                } else {
                    descend = completed.parent.get_next()
                    if descend == null {
                        borrow_call(analysis, source, const ref node, focus)?
                        complete = true
                    }
                }
            }
        } else if node.kind is SyntaxKind.Index {
            let receiver: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 0u8 {
                // The receiver must survive index evaluation, but a read is not
                // an active store/method target. Check staleness after the index.
                node.lifetime_phase = 1u8
                descend = receiver.parent.get_next()
            } else {
                borrow_use(analysis, source, const ref receiver, const ref node, focus)?
                node.lifetime_invalid = false
                complete = true
            }
        } else if node.kind is SyntaxKind.Binary && semantic_logical(source, node) {
            let left: SyntaxNode = node.children.get_first()!
            if node.lifetime_phase == 0u8 {
                borrow_use(analysis, source, const ref left, const ref left, focus)?
                lifetime_branch(analysis, LifetimeBranchStep.Begin, false, false)
                node.lifetime_phase = 1u8
                descend = left.parent.get_next()
            } else {
                lifetime_branch(analysis, LifetimeBranchStep.Else, false, false)
                lifetime_branch(analysis, LifetimeBranchStep.Finish, true, true)
                complete = true
            }
        } else if (node.kind is SyntaxKind.Binding ||
            node.kind is SyntaxKind.Cast || node.kind is SyntaxKind.Return) {
            if node.kind is SyntaxKind.Return {
                continues = false
            }
            complete = true
        } else {
            descend = completed.parent.get_next()
            complete = descend == null
        }
        if descend != null {
            node = descend!
            entering = true
        } else if complete {
            completed = node
            if node == root {
                break
            }
            let parent: SyntaxNode = node.parent.get_parent()!
            // A method receiver's syntactic Member parent is metadata, not an
            // evaluated expression; return directly to the call continuation.
            if parent.kind is SyntaxKind.Member {
                node = parent.parent.get_parent()!
            } else {
                node = parent
            }
            entering = false
        }
    }
    return Result<unit>.Ok(())
}

// Every mode enrolls before branches and clears after capturing the result.
// No summary traversal shares scratch with another invocation.
func borrow_function(analysis: SemanticAnalysis, function: SemanticSymbol,
    focus: LifetimeEffect?) -> Result<unit> {
    let file = function.declaring_source.get_parent()!
    let declaration: SyntaxNode = function.declaration.get_child()!
    var node: SyntaxNode = declaration
    while true {
        lifetime_track(analysis, const ref node)
        let first = node.children.get_first()
        if first != null {
            node = first!
            continue
        }
        while node != declaration && node.parent.get_next() == null {
            node = node.parent.get_parent()!
        }
        if node == declaration { break }
        node = node.parent.get_next()!
    }
    let body: SyntaxNode = declaration.children.get_last()!
    let result = borrow_walk(analysis, file, const ref body, focus)
    lifetime_clear(analysis)
    return result
}

func lifetime_check_borrows(analysis: SemanticAnalysis) -> Result<unit> {
    let compilation = analysis.compilation.get_parent()!
    var source: SourceFile? = compilation.source_files.get_first()
    while source != null {
        let file: SourceFile = source!
        var function: SemanticSymbol? = file.semantic_functions.get_first()
        while function != null {
            let symbol = function!
            lifetime_schedule(symbol)
            function = symbol.declaring_source.get_next()
        }
        source = file.sources.get_next()
    }
    // Mutation effects already converged. New ordered requirements alone notify
    // affected callers; removing first permits recursive self-rescheduling.
    while analysis.lifetime_pending.get_first() != null {
        let function = analysis.lifetime_pending.get_first()!
        analysis.lifetime_pending.remove(function)
        var parameter = function.parameters.get_first()
        while parameter != null {
            let formal = parameter!
            var effect = formal.lifetime_effects.get_first()
            while effect != null {
                let mutation = effect!
                borrow_function(analysis, function, mutation)?
                effect = mutation.parameter.get_next()
            }
            parameter = formal.parameter_function.get_next()
        }
    }
    source = compilation.source_files.get_first()
    while source != null {
        let file: SourceFile = source!
        var function: SemanticSymbol? = file.semantic_functions.get_first()
        while function != null {
            let symbol = function!
            borrow_function(analysis, symbol, null)?
            function = symbol.declaring_source.get_next()
        }
        source = file.sources.get_next()
    }
    return Result<unit>.Ok(())
}
