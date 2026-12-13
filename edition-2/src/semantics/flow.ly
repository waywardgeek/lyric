// Conditional assignment state lives on locals and active constructor fields.
// Index traversal changes payload only; branch-local scopes are never included.
// Constructor members join flow snapshots without becoming lexical names.
package compiler
import "common"

// Lexical scopes track local bindings. A constructor also tracks every
// physical field, including those looked up inside a role namespace.
func assignment_first(owner: SemanticScope) -> SemanticSymbol? {
    if owner.class_owner.get_parent() == null {
        return owner.symbols.get_first()
    }
    if owner.fields.get_length() == 0u64 {
        return null
    }
    return owner.fields.get_at(0u64)
}

func assignment_next(owner: SemanticScope, symbol: SemanticSymbol) -> SemanticSymbol? {
    if owner.class_owner.get_parent() == null {
        return symbol.scope.get_next()
    }
    let next = symbol.field_scope.get_index() + 1u64
    if next == owner.fields.get_length() {
        return null
    }
    return owner.fields.get_at(next)
}

func assignment_step(scope: SemanticScope, step: AssignmentStep,
                     then_continues: bool, else_continues: bool) {
    // Exclude globals: unrelated function/type declarations cannot carry local
    // assignment state and must not add scanning work to every branch stage.
    let global = scope.analysis.get_parent()!.global_scope.get_child()!
    var current: SemanticScope? = scope
    while current != null && current != global {
        let owner = current!
        var entry: SemanticSymbol? = assignment_first(owner)
        while entry != null {
            let symbol = entry!
            // Parameters are immutable and assigned on entry in Chapter 4.
            // Select by stable kind, never by mutable assignment flags, so all
            // stages visit exactly the locals whose frames were pushed.
            if symbol.kind is SymbolKind.Local || symbol.kind is SymbolKind.Field {
                match step {
                    Begin => {
                        symbol.assignment_frames.push(AssignmentFrame {
                            incoming_definite: symbol.definitely_assigned,
                            incoming_possible: symbol.possibly_assigned,
                            then_definite: false,
                            then_possible: false
                        })
                    }
                    Else => {
                        let index = len(symbol.assignment_frames) - 1
                        symbol.assignment_frames[index].then_definite = symbol.definitely_assigned
                        symbol.assignment_frames[index].then_possible = symbol.possibly_assigned
                        symbol.definitely_assigned = symbol.assignment_frames[index].incoming_definite
                        symbol.possibly_assigned = symbol.assignment_frames[index].incoming_possible
                    }
                    Finish => {
                        let index = len(symbol.assignment_frames) - 1
                        // Copy plain values before truncating their storage.
                        let frame = copy symbol.assignment_frames[index]
                        if then_continues && else_continues {
                            symbol.definitely_assigned = (frame.then_definite && symbol.definitely_assigned)
                            symbol.possibly_assigned = (frame.then_possible || symbol.possibly_assigned)
                        } else if then_continues {
                            symbol.definitely_assigned = frame.then_definite
                            symbol.possibly_assigned = frame.then_possible
                        } else if !else_continues {
                            // Also used on errors: restore incoming facts before
                            // propagating failure, regardless of the active arm.
                            symbol.definitely_assigned = frame.incoming_definite
                            symbol.possibly_assigned = frame.incoming_possible
                        }
                        symbol.assignment_frames.truncate(index)
                    }
                }
            }
            entry = assignment_next(owner, symbol)
        }
        current = assignment_parent(owner)
    }
}

// An immutable store may be repeated by any enclosing loop whose entry already
// contained this symbol. New body locals have no frame for that loop.
func loop_write(analysis: SemanticAnalysis, symbol: SemanticSymbol, position: Position) {
    if analysis.unevaluated || symbol.mutable_binding || len(symbol.loop_frames) == 0u64 {
        return
    }
    let order = analysis.next_loop_write
    analysis.next_loop_write = order + 1u64
    var index = 0u64
    while index < len(symbol.loop_frames) {
        if !symbol.loop_frames[index].has_write {
            symbol.loop_frames[index].has_write = true
            symbol.loop_frames[index].write_order = order
            symbol.loop_frames[index].write_position = position
        }
        index = index + 1u64
    }
}

// Validate before popping anything so an error can restore every entry state.
// HashIndex traversal is unordered: checking-order numbers select the same first
// offending write regardless of slot order. They are not object identities.
func loop_validate(scope: SemanticScope, source: SourceFile) -> Result<unit> {
    let analysis = scope.analysis.get_parent()!
    let global = analysis.global_scope.get_child()!
    var current: SemanticScope? = scope
    var name: Sym? = null
    var order = 0u64
    var position = Position { offset: 0u64, line: 1u64, column: 1u64 }
    while current != null && current != global {
        let owner = current!
        var entry = assignment_first(owner)
        while entry != null {
            let symbol = entry!
            if symbol.kind is SymbolKind.Local || symbol.kind is SymbolKind.Field {
                let index = len(symbol.loop_frames) - 1u64
                let frame = symbol.loop_frames[index]
                if (frame.has_write && frame.back_possible &&
                    (name == null || frame.write_order < order)) {
                    name = symbol.name
                    order = frame.write_order
                    position = frame.write_position
                }
            }
            entry = assignment_next(owner, symbol)
        }
        current = assignment_parent(owner)
    }
    if name != null {
        let spelling = name!.get_name()
        return Result<unit>.Err(semantic_error(analysis, source, position, 314u32,
            f"Loop may assign immutable binding '{spelling}' again."))
    }
    return Result<unit>.Ok(())
}

func loop_step(scope: SemanticScope, source: SourceFile, step: LoopStep) -> Result<unit> {
    if step is LoopStep.Finish {
        let validation = loop_validate(scope, source)
        match validation {
            Err(error) => {
                loop_step(scope, source, LoopStep.Abort)?
                return Result<unit>.Err(error)
            }
            Ok(_) => {}
        }
    }
    let global = scope.analysis.get_parent()!.global_scope.get_child()!
    var current: SemanticScope? = scope
    while current != null && current != global {
        let owner = current!
        var entry = assignment_first(owner)
        while entry != null {
            let symbol = entry!
            if symbol.kind is SymbolKind.Local || symbol.kind is SymbolKind.Field {
                if step is LoopStep.Begin {
                    symbol.loop_frames.push(LoopFrame {
                        incoming_definite: symbol.definitely_assigned,
                        incoming_possible: symbol.possibly_assigned,
                        condition_definite: false,
                        condition_possible: false,
                        back_possible: false,
                        has_break: false,
                        break_definite: true,
                        break_possible: false,
                        has_write: false,
                        write_order: 0u64,
                        write_position: Position { offset: 0u64, line: 1u64, column: 1u64 }
                    })
                } else {
                    let index = len(symbol.loop_frames) - 1u64
                    match step {
                        Condition => {
                            symbol.loop_frames[index].condition_definite = symbol.definitely_assigned
                            symbol.loop_frames[index].condition_possible = symbol.possibly_assigned
                        }
                        Back => {
                            symbol.loop_frames[index].back_possible = (
                                symbol.loop_frames[index].back_possible || symbol.possibly_assigned)
                        }
                        Break => {
                            symbol.loop_frames[index].has_break = true
                            symbol.loop_frames[index].break_definite = (
                                symbol.loop_frames[index].break_definite && symbol.definitely_assigned)
                            symbol.loop_frames[index].break_possible = (
                                symbol.loop_frames[index].break_possible || symbol.possibly_assigned)
                        }
                        Finish => {
                            let frame = copy symbol.loop_frames[index]
                            symbol.definitely_assigned = (frame.condition_definite &&
                                (!frame.has_break || frame.break_definite))
                            symbol.possibly_assigned = (frame.condition_possible ||
                                frame.back_possible || frame.break_possible)
                            symbol.loop_frames.truncate(index)
                        }
                        Abort => {
                            let frame = copy symbol.loop_frames[index]
                            symbol.definitely_assigned = frame.incoming_definite
                            symbol.possibly_assigned = frame.incoming_possible
                            symbol.loop_frames.truncate(index)
                        }
                        Begin => {}
                    }
                }
            }
            entry = assignment_next(owner, symbol)
        }
        current = assignment_parent(owner)
    }
    return Result<unit>.Ok(())
}

// Flow snapshots include constructor fields without making them lexical names.
// The isolated member scope has no lexical parent, so this detour visits it once.
func assignment_parent(scope: SemanticScope) -> SemanticScope? {
    let function = scope.function.get_parent()
    if function != null {
        let owner = semantic_constructor(function!)
        if owner != null {
            return owner!.member_scope.get_child()
        }
    }
    return scope.lexical_parent.get_parent()
}
