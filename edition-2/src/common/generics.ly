package compiler
alias std.relations as relations

// One instance per template and ordered sequence of permanent type identities.
// The template supplies the first part of the key. Only parts of TypeKey are
// populated (tag zero); never mutate the sequence after insertion.
class GenericSpecialization {
    arguments: [SemanticType]
    hash_value: u64
    depth: u64
    // Requires an admitted template, complete same-table key and prior miss.
    func GenericSpecialization(self, analysis: SemanticAnalysis, template: SemanticSymbol,
        key: TypeKey, depth: u64)
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: TypeKey) -> bool

    // Independent retirement (including via the template) invalidates the
    // entire program, not just the concrete function about to disappear.
    final func finish(self) {
        let owner = self.discovery.get_parent()
        if owner != null && owner!.ir.get_child() != null {
            owner!.ir.get_child()!.destroy()
        }
    }
}

// Discovery order also serves as the growing body queue. Lookup stays on
// the template. A private declaration scope keeps the callable out of lookup
// in the source program; the body must see the original template by name.
relation relations.HashIndex<SemanticSymbol:instances, GenericSpecialization:template, TypeKey> owns
relation relations.TailLinked<SemanticAnalysis:instances, GenericSpecialization:discovery> owns
relation relations.DoublyLinkedList<GenericSpecialization:owned_scopes, SemanticScope:instance> owns
relation relations.OneToOne<GenericSpecialization:callable, SemanticSymbol:specialization> refs
