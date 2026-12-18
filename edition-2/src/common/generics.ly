package compiler
alias std.relations as relations

// One instance per template and ordered sequence of permanent type identities.
// The template supplies the first part of the key. Only parts of TypeKey are
// populated (tag zero); never mutate the sequence after insertion.
// Specializations live for the analysis. Never remove one from a checked program.
class GenericSpecialization {
    arguments: [SemanticType]
    hash_value: u64
    depth: u64
    // Requires an admitted template, complete same-table key and prior miss.
    func GenericSpecialization(self, analysis: SemanticAnalysis, template: SemanticSymbol,
        key: TypeKey, depth: u64)
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: TypeKey) -> bool
}

// Discovery order also serves as the growing body queue. Lookup stays on
// the template. A private declaration scope keeps the concrete symbol out of lookup
// in the source program; the body must see the original template by name.
relation relations.HashIndex<SemanticSymbol:instances, GenericSpecialization:template, TypeKey> owns
relation relations.TailLinked<SemanticAnalysis:instances, GenericSpecialization:discovery> owns
relation relations.DoublyLinkedList<GenericSpecialization:owned_scopes, SemanticScope:instance> owns
relation relations.OneToOne<GenericSpecialization:declaration, SemanticSymbol:specialization> refs

// A concrete producer can be shared. Its checked local identities cannot.
// Build only through semantic_expand_producer before publishing the analysis.
class GeneratorExpansion {
    func GeneratorExpansion(self, analysis: SemanticAnalysis, producer: SemanticSymbol, site: SyntaxNode)
}

// The private declaration scope owns the fresh symbol. That symbol's
// declaration membership retains the cloned syntax, including its children.
relation relations.LinkedList<SemanticAnalysis:expansions, GeneratorExpansion:analysis> owns
relation relations.LinkedList<SemanticSymbol:expansions, GeneratorExpansion:producer> owns
// A site identifies an expansion; it does not own semantic scopes.
relation relations.OneToOne<SyntaxNode:expansion, GeneratorExpansion:site> refs
relation relations.OneToOne<GeneratorExpansion:declaration, SemanticSymbol:expansion> refs
relation relations.DoublyLinkedList<GeneratorExpansion:owned_scopes, SemanticScope:expansion> owns

// Return null without mutation for an occupied site or mismatched inputs.
func semantic_expand_producer(analysis: SemanticAnalysis, producer: SemanticSymbol,
    site: SyntaxNode) -> GeneratorExpansion?

// Classify even unused templates before resolving the yielded type.
func semantic_generator(source: SourceFile, declaration: SyntaxNode) -> bool
