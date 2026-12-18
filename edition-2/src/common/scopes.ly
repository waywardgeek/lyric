package compiler
alias std.relations as relations

// One semantic run belongs to the compilation, sharing a global namespace across
// its sources. Scopes and symbols expire with the run; counted expression facts
// contain no handles into this graph.
// A completed analysis is frozen. Replace it as a unit; generated ownership
// retires its program and semantic declarations without a user hook.
class SemanticAnalysis {
    // First located failure of this run. The source link below supplies its path;
    // propagated Result statuses do not duplicate this message.
    diagnostic: ParseResult
    // Render before temporary IR effects retire, only for the first failure.
    lifetime_notes: [u8]
    // Checking-order sequence for deterministic loop-write diagnostics, not lookup.
    // Nested expression checks save and restore this query mode.
    unevaluated: bool
    // Only the active member walk can finish nominal requests appended at its tail.
    expanding_nominals: bool
    relation_discovery: RelationDiscovery
    next_loop_write: u64
    // Requires no attached analysis. Attaches this fresh run, then clears
    // accepted facts on surviving syntax; the caller destroys the old run first.
    func SemanticAnalysis(self, compilation: Compilation)
    // Null on duplicate; never replace an existing declaration scope.
    func create_package(self, name: Sym) -> SemanticPackage?
    // Detach only an empty package owned by this run.
    func remove_package(self, group: SemanticPackage) -> bool

    // Explicit removal cannot strand a dependency outside its run.
    func remove_formatting_fact(self, fact: FormattingFact) -> bool {
        if fact.analysis.parent != self || fact.formatter.parent != null {
            return false
        }
        self.formatting_facts.remove(fact)
        return true
    }
}

// The complete dotted spelling identifies one package per analysis. A file
// keeps its loading identity across checks, but not its package membership.
class SemanticPackage {
    name: Sym
    // Requires a fresh name. Use create_package for checked admission.
    func SemanticPackage(self, analysis: SemanticAnalysis, name: Sym)
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: Sym) -> bool
    // Attach both ends only for a vacant endpoint in the same run.
    func add_source(self, source: SourceFile) -> bool
    func attach_scope(self, scope: SemanticScope) -> bool
}
relation relations.HashIndex<SemanticAnalysis:packages, SemanticPackage:run, Sym> owns
relation relations.DoublyLinkedList<SemanticPackage:members, SourceFile:logical_package> refs
relation relations.OneToOne<SemanticPackage:declarations, SemanticScope:logical_package> refs

// Each local alias names one complete package. Either endpoint retiring
// removes the alias, even when the file survives to be checked again.
class PackageAlias {
    name: Sym
    // Requires a vacant spelling and a target in the file's analysis.
    func PackageAlias(self, file: SourceFile, target: SemanticPackage, name: Sym)
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: Sym) -> bool
}
relation relations.HashIndex<SourceFile:aliases, PackageAlias:file, Sym> owns
relation relations.DoublyLinkedList<SemanticPackage:incoming_aliases, PackageAlias:target> owns

// Analysis owns every scope; the lexical relation is navigation, not a second
// registry or ownership chain. Supply the function for a parameter scope or the
// class for a member scope, with the corresponding child slot vacant. The
// constructor attaches both owners and their backlinks. Global and block
// scopes have no symbol owner.
class SemanticScope {
    func SemanticScope(self, analysis: SemanticAnalysis?, parent: SemanticScope?, owner: SemanticSymbol?, type_owner: SemanticType?)
}

func semantic_package_storage(symbol: SemanticSymbol) -> bool
func semantic_initializer(node: SyntaxNode) -> SyntaxNode
func semantic_static_source(node: SyntaxNode) -> SourceFile

enum SymbolKind { Type; Template; Interface; Participant; Namespace; Function; Parameter; Local; Global; Constant; Class; Struct; Enum; ClassTemplate; StructTemplate; EnumTemplate; Variant; Field; }

// Access to selected storage is independent of binding mutability and ownership.
// Reference aliases remain fixed to that storage for their entire lifetime.
enum Acquisition { Value, Ref, ConstRef }
// True only for syntax that produces fresh array storage after successful
// checking. Transparent groups preserve the role; names and projections borrow.
func semantic_fresh_aggregate(source: SourceFile, node: SyntaxNode) -> bool
func semantic_acquisition(source: SourceFile, node: SyntaxNode) -> Acquisition
func semantic_acquired_node(source: SourceFile, node: SyntaxNode) -> SyntaxNode
func semantic_reference(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, mode: Acquisition) -> Result<SemanticFact>
// Requires a checked selection. Does not evaluate it again or change flow state.
func semantic_writable(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode, fact: SemanticFact) -> Result<unit>

// Installed identity, independent of user spelling or declaration storage.
enum BuiltinKind { None; Print; Println; Assert; Length; Capacity; ToString; F32Bits; F64Bits; MulWideU64; Equals; Less; GetHash; Zero; One; Add; Mul; }

// Value-only branch snapshot: no object handles or independent model lifetime.
// Each active conditional frames all prepared locals in its enclosing scopes,
// including future declarations. Those remain invisible to source lookup, and
// stable membership guarantees balanced pushes and pops on every path.
struct AssignmentFrame {
    incoming_definite: bool
    incoming_possible: bool
    guard_possible: bool
    then_definite: bool
    then_possible: bool
}

enum SignatureState { Pending; Active; Complete; }

enum AssignmentStep { Begin; Guard; Else; Finish; }

// Temporary per-symbol loop extension. Plain values, not saved symbol sets.
// One frame per enclosing loop outside this declaration's lifetime. The mandatory
// test determines definite assignment; only a backedge adds possible writes.
struct LoopFrame {
    incoming_definite: bool
    incoming_possible: bool
    condition_definite: bool
    condition_possible: bool
    has_write: bool
    write_order: u64
    write_position: Position
}
enum LoopStep { Begin; Condition; Repeat; Finish; Abort; }

// Visit the same enclosing locals on every step; Repeat, Finish and Abort pop.
// Repeat validates live writes before popping; the caller aborts on failure.
func loop_step(scope: SemanticScope, source: SourceFile, step: LoopStep) -> Result<unit>
// Record an immutable assignment in all loops enclosing this declaration.
func loop_write(analysis: SemanticAnalysis, symbol: SemanticSymbol, position: Position)


// Declaration identities are scope-owned, never reference-counted. The type is
// permanent. Assignment flags are the checker's temporary extension: initialized
// at declaration and meaningful only during this analysis's body traversal.
class SemanticSymbol {
    name: Sym
    kind: SymbolKind
    builtin: BuiltinKind
    semantic_type: SemanticType?
    mutable_binding: bool
    // True only for value-class declarations; their holders release them.
    // Temporary extension for demand-driven function signatures.
    signature_state: SignatureState
    // Temporary capability extension: true only along the active base path.
    checking_bases: bool
    // Temporary constant dependency walk, cleared even on refusal.
    initializer_state: SignatureState
    counted_class: bool
    permanent_class: bool
    // Safe runtime tracking is needed only for classes targeted by preserve.
    needs_preservation: bool
    acquisition: Acquisition
    // Borrowed aggregate locals preserve access permission from their initializer.
    // A fresh copy owns writable storage even when its input is read-only.
    read_only_storage: bool
    // Aggregate storage role fixed by the checked declaration. Borrowed names and
    // projections never become owners merely because the binding is writable.
    // Parameters remain nonowning; fresh results and empty local slots own.
    owns_aggregate: bool
    // Temporary lifetime extension: destination under examination in one local walk.
    backing_focus: bool
    // Completed a focused walk in this function; reset even on error.
    backing_checked: bool
    definitely_assigned: bool
    possibly_assigned: bool
    // Temporary extension for nested conditional checking. Empty outside the
    // active branch chain; every success/error exit pops its own frame.
    assignment_frames: [AssignmentFrame]
    // Empty outside active loops; body-local symbols have no frame for that loop.
    loop_frames: [LoopFrame]
    // Temporary document-wide label for inspection or C. Zero between outputs.
    output_id: u64

    // Registers with scope and, when present, retains the declaration through
    // its maintained relationship. The caller checks duplicate names first.
    func SemanticSymbol(self, scope: SemanticScope, declaration: SyntaxNode?,
        name: Sym, kind: SymbolKind, semantic_type: SemanticType?,
        mutable_binding: bool)
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: Sym) -> bool

    // Publish both directions only for an unattached use in this run.
    func add_formatter_use(self, fact: FormattingFact) -> bool {
        let scope = self.scope.parent
        let analysis = fact.analysis.parent
        if (scope == null || analysis == null || scope!.analysis.parent != analysis ||
            fact.formatter.parent != null) {
            return false
        }
        self.formatter_uses.prepend(fact)
        return true
    }

    // Detach without invalidating the site. Retirement instead destroys uses.
    func remove_formatter_use(self, fact: FormattingFact) -> bool {
        if fact.formatter.parent != self {
            return false
        }
        self.formatter_uses.remove(fact)
        return true
    }
}

// An identifier occurrence and its target are both prerequisites. Destroying
// either destroys the binding, detaching it from the surviving parent. A binding
// does not retain its identifier or keep its symbol/scope alive.
class IdentifierBinding {
    func IdentifierBinding(self, analysis: SemanticAnalysis, identifier: SyntaxNode, symbol: SemanticSymbol)
}

relation relations.OneToOne<Compilation:analysis, SemanticAnalysis:compilation> owns
relation relations.LinkedList<SemanticAnalysis:scopes, SemanticScope:analysis> owns
// The type survives analysis retirement; generated scope teardown detaches it.
relation relations.OneToOne<SemanticType:primitive_members, SemanticScope:type_owner> owns
// Scopes owns lifetime; this distinct role identifies the global namespace.
relation relations.OneToOne<SemanticAnalysis:global_scope, SemanticScope:global_analysis> refs
relation relations.OneToOne<SemanticAnalysis:entry, SemanticSymbol:entry_analysis> refs
relation relations.OneToOne<SemanticAnalysis:diagnostic_source, SourceFile:diagnostic_analysis> refs
// The scope index owns parameter symbols. This ordered view preserves argument
// position without duplicating symbols or relying on hash iteration order.
relation relations.TailLinked<SemanticSymbol:parameters, SemanticSymbol:parameter_function> refs
relation relations.LinkedList<SemanticScope:nested, SemanticScope:lexical_parent> refs
relation relations.HashIndex<SemanticScope:symbols, SemanticSymbol:scope, Sym> owns
// Physical field order, frozen before body checking. The lookup scope owns
// each symbol and can differ from the physical scope for labeled members.
relation relations.ArrayList<SemanticScope:fields, SemanticSymbol:field_scope> refs
relation relations.OneToOne<SemanticSymbol:function_scope, SemanticScope:function> owns
// Nominal declarations own their qualified namespaces; enum variants own their
// payload-field namespaces through the same relationship. Method parameter scopes
// link lexically to globals, so bare fields and variants never enter lexical lookup.
relation relations.OneToOne<SemanticSymbol:member_scope, SemanticScope:class_owner> owns
// The member scope owns this method; the class only designates its validated hook.
// Deleting either symbol automatically detaches this nonowning role.
relation relations.OneToOne<SemanticSymbol:finalizer, SemanticSymbol:finalizer_owner> refs
// Analysis owns the scope. This membership retains its counted block; the
// structural block-to-scope backlink does not retain the ordinary scope.
relation relations.OneToOne<SemanticScope:block, SyntaxNode:block_scope> refs
relation relations.TailLinked<SemanticSymbol:declaration, SyntaxNode:declared_symbol> refs
// A qualified implementation supplies syntax, never a second callable.
relation relations.OneToOne<SemanticSymbol:implementation, SyntaxNode:implemented_symbol> refs
// Resolve the nearest function, including a separately implemented method.
func semantic_native_storage(node: SyntaxNode) -> bool
func semantic_foreign(function: SemanticSymbol) -> bool
func semantic_statement_function(statement: SyntaxNode) -> SemanticSymbol?
func semantic_body(function: SemanticSymbol) -> SyntaxNode?
func semantic_body_source(function: SemanticSymbol) -> SourceFile
func semantic_site_source(fallback: SourceFile, node: SyntaxNode) -> SourceFile
relation relations.OneToOne<SyntaxNode:binding, IdentifierBinding:identifier> owns
// A shared builtin can lose an older analysis’s uses from the middle.
relation relations.DoublyLinkedList<SemanticSymbol:uses, IdentifierBinding:symbol> owns
relation relations.LinkedList<SemanticAnalysis:primitive_uses, IdentifierBinding:analysis> owns

// Search each scope's owned name index, nearest scope first. No temporary map
// or copied symbol collection is needed for lexical lookup.
func scope_lookup(scope: SemanticScope, name: Sym) -> SemanticSymbol?
// Source lookup excludes locals until their complete initializer has ended.
// A visible symbol with unknown type still prevents fallback to an outer name.
func scope_lookup_at(source: SourceFile?, scope: SemanticScope, name: Sym, offset: u64) -> SemanticSymbol?
// Accepted identifiers already have NFC spelling. Intern the source span once
// at the caller's name-resolution boundary, then pass the permanent key.
func semantic_name(source: SourceFile, node: SyntaxNode) -> Sym

// Reuse a block's real scope and prepare immediate local identities exactly once.
// This does not publish types, diagnostics, use bindings or assignment effects.
func semantic_prepare_block(analysis: SemanticAnalysis, source: SourceFile,
    parent: SemanticScope, block: SyntaxNode) -> SemanticScope


// Run once on a fresh analysis after every source has an accepted syntax root.
// Collect all names before signatures; failure leaves partial scope-owned objects
// for normal analysis cleanup and records the first located diagnostic.
func semantic_declarations(analysis: SemanticAnalysis) -> Result<unit>
func semantic_read_type(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode) -> Result<SemanticType>
// Reject an already-visible name in source order. Prepared locals may already
// exist, but this declaration stays invisible until its initializer ends.
// Global declarations perform this check before construction.
func semantic_unique(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, name: Sym) -> Result<unit>
// Record only the first failure. Status propagation carries no duplicate message.
func semantic_error(analysis: SemanticAnalysis, source: SourceFile,
    position: Position, code: u32, message: [u8]) -> Status

// Return the first textual anchor in this subtree, or source beginning if none.
// Source validation and parser spans guarantee scalar-aligned offsets.
func semantic_position(source: SourceFile, node: SyntaxNode) -> Position

// Walk visible local symbols without changing index membership.
// Begin pushes incoming state. Else saves then and restores incoming state.
// Finish merges continuing arms and pops; false/false restores incoming state,
// including on failure. Every Begin requires Finish even when an arm fails.
func assignment_step(scope: SemanticScope, step: AssignmentStep,
                     then_continues: bool, else_continues: bool)

// Value-only type-discovery result. Unknown type and noncontinuation are distinct:
// an unknown continuing arm still participates in the later checked join.
struct SemanticPreview {
    semantic_type: SemanticType?
    continues: bool
}

// Discover a provisional type without facts, bindings, assignment, or diagnostics.
// All expression scratch touched by this operation is cleared before returning.
func semantic_preview_type(source: SourceFile, scope: SemanticScope,
    table: CanonicalTypes, node: SyntaxNode) -> SemanticType?
func semantic_preview_if(source: SourceFile, scope: SemanticScope,
    table: CanonicalTypes, node: SyntaxNode) -> SemanticPreview

// Check a value conditional using the containing function reached through scope
// relationships. Assignment snapshots are balanced on every success/error path.
func semantic_value_choice(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, expected: SemanticType?) -> Result<SemanticFact>

// Parentheses/expression wrappers do not change whether a discarded if transfers.
func semantic_unwrap(node: SyntaxNode) -> SyntaxNode
// Strip groups and checked namespace labels, never a physical field.
func semantic_receiver(node: SyntaxNode) -> SyntaxNode

// User arguments omit the implicit receiver of a class function. The ordered
// parameter relationship remains authoritative for signatures and substitutions.
func semantic_has_receiver(function: SemanticSymbol) -> bool
func semantic_explicit_parameters(function: SemanticSymbol) -> SemanticSymbol?

// Constructor identity follows function -> member scope -> class, never spelling
// lookup in another namespace. Null denotes an ordinary function or method.
func semantic_constructor(function: SemanticSymbol) -> SemanticSymbol?
// Reset temporary field assignment facts and frames before/after constructor checking.
func semantic_reset_fields(owner: SemanticSymbol, entering: bool)
// Check constructor completion in declaration order; ordinary functions are no-ops.
func semantic_complete_constructor(analysis: SemanticAnalysis, source: SourceFile,
    function: SemanticSymbol, site: SyntaxNode) -> Result<unit>

// Identify the actual constructor receiver, not an alias or a similarly named local.
func semantic_self_constructor(node: SyntaxNode) -> SemanticSymbol?
// Resolve an already evaluated receiver. Read mode additionally checks self-field initialization.
func semantic_field(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode, read_value: bool) -> Result<SemanticFact>
// Whole-self uses require completion; direct field selections check individual fields instead.
func semantic_self_use(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode) -> Result<unit>

// Permanent types lose their nominal declaration when analysis retires.
func semantic_status(value: SemanticType) -> bool
// Return the canonical success type only for a live standard Result instance.
func semantic_result_value(value: SemanticType) -> SemanticType?

// A selection belongs to one syntax site, not the value knowledge shared
// through grouping. Removing its target explicitly permits rebinding;
// retiring the target instead invalidates every still-dependent selection.
class FormattingFact {
    options: FormattingOptions

    func FormattingFact(self, analysis: SemanticAnalysis, site: SyntaxNode?,
        options: FormattingOptions) {
        self.options = options
        analysis.formatting_facts.prepend(self)
        if site != null {
            site!.formatting.insert(self)
        }
    }
}

relation relations.DoublyLinkedList<SemanticAnalysis:formatting_facts, FormattingFact:analysis> owns
// A component has no separate source expression. Its containing choice owns
// it in projection order, alongside the analysis and selected specialization.
relation relations.DoublyLinkedList<FormattingFact:pieces, FormattingFact:container> owns
// Temporary lowering extension: next unconsumed payload, one walk per root.
relation relations.OneToOne<FormattingFact:pending_piece, FormattingFact:walking> refs
relation relations.OneToOne<SyntaxNode:formatting, FormattingFact:site> owns
relation relations.DoublyLinkedList<SemanticSymbol:formatter_uses, FormattingFact:formatter> owns
