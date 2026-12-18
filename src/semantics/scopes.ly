package compiler
import "common"

func SemanticAnalysis.SemanticAnalysis(self, compilation: Compilation) {
    self.unevaluated = false
    self.expanding_nominals = false
    self.relation_discovery = RelationDiscovery.Collecting
    self.next_loop_write = 0u64
    self.lifetime_notes = []
    self.diagnostic = ParseResult {
        code: 0u32,
        position: Position { offset: 0u64, line: 1u64, column: 1u64 },
        message: "",
    }
    compilation.analysis.insert(self)
    // insert first validates the fresh-analysis precondition. A previous run's
    // scopes/bindings must already be destroyed, but its counted facts can still
    // live on syntax. Clear them before a new failure can leave stale results.
    var source: SourceFile? = compilation.source_files.first
    while source != null {
        let root: SyntaxNode? = source!.syntax_root.child
        if root != null {
            var node: SyntaxNode = root!
            do {
                node.fact = null
                let child = node.children.first
                if child != null {
                    node = child!
                } else {
                    while node != root! && node.parent.next == null {
                        node = node.parent.parent!
                    }
                    if node != root! {
                        node = node.parent.next!
                    }
                }
            } while node != root!
        }
        source = source!.sources.next
    }
}

func PackageAlias.PackageAlias(self, file: SourceFile, target: SemanticPackage, name: Sym) {
    self.name = name
    let inserted = file.aliases.try_insert(self, name)
    assert(inserted)
    target.incoming_aliases.append(self)
}

pub func PackageAlias.get_hash(self) -> u64 {
    return self.name.get_hash()
}

pub func PackageAlias.key_equals(self, key: Sym) -> bool {
    return self.name == key
}

func SemanticScope.SemanticScope(self, analysis: SemanticAnalysis?, parent: SemanticScope?, owner: SemanticSymbol?, type_owner: SemanticType?) {
    if type_owner != null {
        type_owner!.primitive_members.insert(self)
    }
    if analysis != null {
        analysis!.scopes.prepend(self)
    } else {
        // Permanent namespaces belong to types; their parameter scopes to methods.
        assert(type_owner != null || owner != null)
    }
    if parent != null {
        let outer = parent!
        outer.nested.prepend(self)
        // Lookup does not own children. Retire every nested scope with its instance.
        let instance = outer.instance.parent
        if instance != null {
            instance!.owned_scopes.append(self)
        }
        let expansion = outer.expansion.parent
        if expansion != null {
            expansion!.owned_scopes.append(self)
        }
    }
    if owner != null {
        let symbol = owner!
        // Nominal declarations and enum variants own qualified namespaces;
        // callable and initializer owners instead own execution scopes.
        if (symbol.kind is SymbolKind.Class || symbol.kind is SymbolKind.Struct ||
            symbol.kind is SymbolKind.ClassTemplate || symbol.kind is SymbolKind.StructTemplate ||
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
    self.checking_bases = false
    self.initializer_state = SignatureState.Pending
    self.counted_class = false
    self.permanent_class = false
    self.needs_preservation = false
    self.acquisition = Acquisition.Value
    self.read_only_storage = false
    self.owns_aggregate = false
    self.backing_focus = false
    self.backing_checked = false
    // An incoming self is assigned even when its fields are not.
    self.definitely_assigned = kind is SymbolKind.Parameter
    self.possibly_assigned = self.definitely_assigned
    self.assignment_frames = []
    self.loop_frames = []
    self.output_id = 0u64
    let inserted = scope.symbols.try_insert(self, name)
    assert(inserted)
    if declaration != null {
        self.declaration.append(declaration!)
    }
}

func IdentifierBinding.IdentifierBinding(self, analysis: SemanticAnalysis, identifier: SyntaxNode, symbol: SemanticSymbol) {
    // OneToOne.insert validates both empty endpoints before mutation. The new
    // binding has no symbol membership; prepend completes its second parent.
    identifier.binding.insert(self)
    symbol.uses.prepend(self)
    // Both the syntax and a primitive method can survive this analysis.
    if symbol.scope.parent!.type_owner.parent != null {
        analysis.primitive_uses.prepend(self)
    }
}

pub func SemanticSymbol.get_hash(self) -> u64 {
    return self.name.get_hash()
}

pub func SemanticSymbol.key_equals(self, key: Sym) -> bool {
    return self.name.equals(key)
}

func scope_lookup(scope: SemanticScope, name: Sym) -> SemanticSymbol? {
    return scope_lookup_at(null, scope, name, 18446744073709551615u64)
}

// Loading another file does not lend us that file's imports.
func semantic_available(source: SourceFile, symbol: SemanticSymbol) -> bool {
    if symbol.kind is SymbolKind.Class {
        return semantic_class_visible(source, symbol, false)
    }
    let owner = symbol.declaring_source.parent
    return owner != null && semantic_file_available(source, owner!)
}

// One and the same header must satisfy both availability and export.
func semantic_class_visible(source: SourceFile, symbol: SemanticSymbol, require_export: bool) -> bool {
    for header in symbol.declaration() {
        let root: SyntaxNode? = header.parent.parent
        if root != null {
            let owner = root!.root_source.parent
            if owner != null && semantic_file_available(source, owner!) {
                let last = header.children.last
                if !require_export || (last != null && last!.kind is SyntaxKind.Visibility) {
                    return true
                }
            }
        }
    }
    return false
}

func semantic_file_available(source: SourceFile, owner: SourceFile) -> bool {
    if owner == source {
        return true
    }
    let module = owner.resident.parent
    return (module != null &&
        (module!.library || source.resident.parent == module || source_imports(source, module!)))
}

// Source lookup excludes locals until their complete initializer has ended.
// A visible symbol with unknown type still prevents fallback to an outer name.
func scope_lookup_at(source: SourceFile?, scope: SemanticScope, name: Sym, offset: u64) -> SemanticSymbol? {
    var current: SemanticScope? = scope
    while current != null {
        let found = current!.symbols.get(name)
        if found != null {
            let symbol = found!
            // Methods inherit type arguments, not implicit field or method names.
            var visible = current!.class_owner.parent == null || symbol.kind is SymbolKind.Type
            if symbol.kind is SymbolKind.Local {
                // A destructured leaf identifies the symbol, but visibility
                // starts only after the whole initializer, just as for a name.
                var declaration: SyntaxNode = symbol.declaration.first!
                while (!(declaration.kind is SyntaxKind.Binding) &&
                    !(declaration.kind is SyntaxKind.Patterns) &&
                    // A loop binding is visible in the body, not in its own name.
                    !(declaration.parent.parent!.kind is SyntaxKind.For)) {
                    declaration = declaration.parent.parent!
                }
                let end = declaration.span.start.offset + declaration.span.byte_length
                visible = offset >= end
            } else if source != null && current!.logical_package.parent != null {
                visible = semantic_available(source!, symbol)
            }
            if visible {
                return symbol
            }
        }
        current = current!.lexical_parent.parent
    }
    if source != null {
        return semantic_standard(scope.analysis.parent!, source!, name)
    }
    return null
}

// Only the root package exports unqualified names. Return its actual binding.
func semantic_standard(analysis: SemanticAnalysis, source: SourceFile, name: Sym) -> SemanticSymbol? {
    let root = analysis.packages.get(std.sym("std"))
    if root != null && root != source.logical_package.parent {
        let symbol = root!.declarations.child!.symbols.get(name)
        if symbol != null && semantic_accessible(source, symbol!) {
            return symbol
        }
    }
    return null
}

// Accepted identifiers already have NFC spelling. Intern the source span once
// at the caller's name-resolution boundary, then pass the permanent key.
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
        let child = anchor.children.first
        if child != null {
            anchor = child!
        } else {
            while anchor != node && anchor.parent.next == null {
                anchor = anchor.parent.parent!
            }
            if anchor == node {
                return copy node.span.start
            }
            anchor = anchor.parent.next!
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
    let first = function.parameters.first
    return (first != null && first!.name == `self` &&
        (function.scope.parent!.class_owner.parent != null ||
        function.scope.parent!.type_owner.parent != null))
}

// Constructor self belongs to fresh storage, not an explicit actual argument.
// Instance-method receiver substitution is handled separately from this suffix.
func semantic_explicit_parameters(function: SemanticSymbol) -> SemanticSymbol? {
    let first = function.parameters.first
    if semantic_has_receiver(function) {
        return first!.parameter_function.next
    }
    return first
}

func SemanticAnalysis.create_package(self, name: Sym) -> SemanticPackage? {
    if self.packages.get(name) != null {
        return null
    }
    return SemanticPackage(self, name)
}

func SemanticAnalysis.remove_package(self, group: SemanticPackage) -> bool {
    if (group.run.parent != self || group.declarations.child != null ||
        group.members.first != null || group.incoming_aliases.first != null) {
        return false
    }
    self.packages.remove(group)
    return true
}

func SemanticPackage.SemanticPackage(self, analysis: SemanticAnalysis, name: Sym) {
    self.name = name
    let inserted = analysis.packages.try_insert(self, name)
    assert(inserted)
}

pub func SemanticPackage.get_hash(self) -> u64 {
    return self.name.get_hash()
}

pub func SemanticPackage.key_equals(self, key: Sym) -> bool {
    return self.name.equals(key)
}

func SemanticPackage.add_source(self, source: SourceFile) -> bool {
    let analysis = self.run.parent
    if analysis == null || source.logical_package.parent != null {
        return false
    }
    let program = source.sources.parent
    if program == null || program!.analysis.child != analysis {
        return false
    }
    self.members.append(source)
    return true
}

func SemanticPackage.attach_scope(self, scope: SemanticScope) -> bool {
    let analysis = self.run.parent
    if analysis == null || scope.analysis.parent != analysis {
        return false
    }
    if self.declarations.child != null || scope.logical_package.parent != null {
        return false
    }
    self.declarations.insert(scope)
    return true
}
