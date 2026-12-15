package compiler
import "common"

func SemanticAnalysis.SemanticAnalysis(self, compilation: Compilation) {
    self.unevaluated = false
    self.next_loop_write = 0u64
    self.diagnostic = ParseResult {
        code: 0u32,
        position: Position { offset: 0u64, line: 1u64, column: 1u64 },
        message: "",
    }
    compilation.analysis.insert(self)
    // insert first validates the fresh-analysis precondition. A previous run's
    // scopes/bindings must already be destroyed, but its counted facts can still
    // live on syntax. Clear them before a new failure can leave stale results.
    var source: SourceFile? = compilation.source_files.get_first()
    while source != null {
        let root: SyntaxNode? = source!.syntax_root
        if root != null {
            var node: SyntaxNode = root!
            do {
                node.fact = null
                let child = node.children.get_first()
                if child != null {
                    node = child!
                } else {
                    while node != root! && node.parent.get_next() == null {
                        node = node.parent.get_parent()!
                    }
                    if node != root! {
                        node = node.parent.get_next()!
                    }
                }
            } while node != root!
        }
        source = source!.sources.get_next()
    }
}

func SemanticScope.SemanticScope(self, analysis: SemanticAnalysis, parent: SemanticScope?, owner: SemanticSymbol?) {
    analysis.scopes.prepend(self)
    if parent != null {
        let outer = parent!
        outer.nested.prepend(self)
        // Lookup does not own children. Retire every nested scope with its instance.
        let instance = outer.instance.get_parent()
        if instance != null {
            instance!.owned_scopes.append(self)
        }
        let expansion = outer.expansion.get_parent()
        if expansion != null {
            expansion!.owned_scopes.append(self)
        }
    }
    if owner != null {
        let symbol = owner!
        // Nominal declarations and enum variants own qualified namespaces;
        // callable and initializer owners instead own execution scopes.
        if (symbol.kind is SymbolKind.Class || symbol.kind is SymbolKind.Struct ||
            symbol.kind is SymbolKind.Enum || symbol.kind is SymbolKind.EnumTemplate ||
            symbol.kind is SymbolKind.Variant ||
            symbol.kind is SymbolKind.Participant || symbol.kind is SymbolKind.Namespace) {
            symbol.member_scope.insert(self)
        } else {
            symbol.function_scope.insert(self)
        }
    }
}

func SemanticSymbol.SemanticSymbol(self, scope: SemanticScope, declaration: SyntaxNode?,
    name: Sym, kind: SymbolKind, semantic_type: SemanticType?,
    mutable_binding: bool) {
    self.name = name
    self.kind = kind
    self.builtin = BuiltinKind.None
    self.semantic_type = semantic_type
    self.mutable_binding = mutable_binding
    self.signature_state = SignatureState.Pending
    self.counted_class = false
    self.acquisition = Acquisition.Value
    self.read_only_storage = false
    self.owns_aggregate = false
    // An incoming self is assigned even when its fields are not.
    self.definitely_assigned = kind is SymbolKind.Parameter
    self.possibly_assigned = self.definitely_assigned
    self.assignment_frames = []
    self.loop_frames = []
    self.output_id = 0u64
    let inserted = scope.symbols.try_insert(self, name)
    assert(inserted)
    if declaration != null {
        self.declaration.insert(declaration!)
    }
}

func IdentifierBinding.IdentifierBinding(self, identifier: SyntaxNode, symbol: SemanticSymbol) {
    // OneToOne.insert validates both empty endpoints before mutation. The new
    // binding has no symbol membership; prepend completes its second parent.
    identifier.binding.insert(self)
    symbol.uses.prepend(self)
}

pub func SemanticSymbol.get_hash(self) -> u64 {
    return self.name.get_hash()
}

pub func SemanticSymbol.key_equals(self, key: Sym) -> bool {
    return self.name.equals(key)
}

func scope_lookup(scope: SemanticScope, name: Sym) -> SemanticSymbol? {
    return scope_lookup_at(scope, name, 18446744073709551615u64)
}

func scope_lookup_at(scope: SemanticScope, name: Sym, offset: u64) -> SemanticSymbol? {
    var current: SemanticScope? = scope
    while current != null {
        let found = current!.symbols.get(name)
        if found != null {
            let symbol = found!
            var visible = true
            if symbol.kind is SymbolKind.Local {
                // A destructured leaf identifies the symbol, but visibility
                // starts only after the whole initializer, just as for a name.
                var declaration: SyntaxNode = symbol.declaration.get_child()!
                while (!(declaration.kind is SyntaxKind.Binding) &&
                    !(declaration.kind is SyntaxKind.Patterns) &&
                    // A loop binding is visible in the body, not in its own name.
                    !(declaration.parent.get_parent()!.kind is SyntaxKind.For)) {
                    declaration = declaration.parent.get_parent()!
                }
                let end = declaration.span.start.offset + declaration.span.byte_length
                visible = offset >= end
            }
            if visible {
                return symbol
            }
        }
        current = current!.lexical_parent.get_parent()
    }
    return null
}

func semantic_name(source: SourceFile, node: SyntaxNode) -> Sym {
    var spelling: [u8] = []
    spelling.reserve(node.text_length)
    var index = 0u64
    while index < node.text_length {
        spelling.push(source.bytes[node.text_offset + index])
        index += 1
    }
    return std.sym(spelling)
}

func semantic_position(source: SourceFile, node: SyntaxNode) -> Position {
    // Prefer the first text in this subtree without recursing down a long
    // spine. A textless statement such as bare return still has a source span.
    var anchor: SyntaxNode = node
    while !anchor.has_text {
        let child = anchor.children.get_first()
        if child != null {
            anchor = child!
        } else {
            while anchor != node && anchor.parent.get_next() == null {
                anchor = anchor.parent.get_parent()!
            }
            if anchor == node {
                return copy node.span.start
            }
            anchor = anchor.parent.get_next()!
        }
    }
    var position = copy anchor.span.start
    // Decode only the prefix within this production: UTF-8 byte distance is not
    // a column count. Validated CRLF is one newline, just as in source scanning.
    while position.offset < anchor.text_offset {
        let decoded = decode(source.bytes, position.offset)
        if decoded.value == 13u32 {
            position.offset = position.offset + 2u64
            position.line = position.line + 1u64
            position.column = 1u64
        } else if decoded.value == 10u32 {
            position.offset = position.offset + decoded.width
            position.line = position.line + 1u64
            position.column = 1u64
        } else {
            position.offset = position.offset + decoded.width
            position.column = position.column + 1u64
        }
    }
    return position
}

// A member scope also contains static functions, which have no hidden argument.
func semantic_has_receiver(function: SemanticSymbol) -> bool {
    let first = function.parameters.get_first()
    return (first != null && first!.name == `self` &&
        function.scope.get_parent()!.class_owner.get_parent() != null)
}

// Constructor self belongs to fresh storage, not an explicit actual argument.
// Instance-method receiver substitution is handled separately from this suffix.
func semantic_explicit_parameters(function: SemanticSymbol) -> SemanticSymbol? {
    let first = function.parameters.get_first()
    if semantic_has_receiver(function) {
        return first!.parameter_function.get_next()
    }
    return first
}
