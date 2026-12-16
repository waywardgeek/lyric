package compiler
alias std.relations as relations

enum RelationshipPolicy { None; Owns; Refs; }
enum ParticipantRole { Plain; Parent; Child; }

// Transient lookup values. After admission the ordered endpoints are the key.
struct EndpointKey {
    concrete: SemanticType
    label: Sym?
}
struct ApplicationKey {
    policy: RelationshipPolicy
    parts: [EndpointKey]
    pub func get_hash(self) -> u64
}

// The caller resolves every argument against this analysis and checks for a
// duplicate before constructing the template and analysis co-owned instance.
class MultiClassInstantiation {
    policy: RelationshipPolicy
    hash_value: u64
    func MultiClassInstantiation(self, analysis: SemanticAnalysis,
        template: SemanticSymbol, key: ApplicationKey)
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: ApplicationKey) -> bool
}

// Write protection covers all contributed handle storage. Only scalar
// participant links borrow their targets instead of owning them.
func semantic_managed_link(field: SemanticSymbol) -> bool
func semantic_authority(function: SemanticSymbol) -> SemanticSymbol
func semantic_participant_slot(symbol: SemanticSymbol, function: SemanticSymbol) -> bool
func semantic_managed_handle(field: SemanticSymbol) -> bool
func semantic_managed_buffer(field: SemanticSymbol) -> bool

enum RelationshipOperation { None; Add; Remove; }
func semantic_operation(function: SemanticSymbol) -> RelationshipOperation

// For add/remove only: the designated child immediately follows self.
func semantic_operation_child(function: SemanticSymbol) -> SemanticSymbol?

// The selected fragment is private to the endpoint's alias scope.
func semantic_fragment(endpoint: ParticipantBinding) -> SemanticSymbol?
func semantic_fragment_owner(function: SemanticSymbol) -> SemanticSymbol?

// Position is list order, not a property of the class. One class can fill
// multiple roles. Its reciprocal link is navigation, never ownership.
class ParticipantBinding {
    role: ParticipantRole
    label: Sym?
    func ParticipantBinding(self, application: MultiClassInstantiation,
        concrete: SemanticSymbol, label: Sym?, role: ParticipantRole)
}

relation relations.HashIndex<SemanticSymbol:applications, MultiClassInstantiation:template, ApplicationKey> owns
relation relations.TailLinked<SemanticAnalysis:applications, MultiClassInstantiation:analysis> owns
relation relations.TailLinked<MultiClassInstantiation:endpoints, ParticipantBinding:application> owns
relation relations.LinkedList<SemanticSymbol:roles, ParticipantBinding:concrete> refs
// Namespace and flat member symbols also belong to their lookup scopes.
relation relations.DoublyLinkedList<MultiClassInstantiation:contributions, SemanticSymbol:application> owns
relation relations.LinkedList<ParticipantBinding:contributed, SemanticSymbol:contributor> refs
// Keep the copied root and the private annotation environment with their
// application. The alias denotes a role, not a new nominal class.
relation relations.OneToOne<MultiClassInstantiation:syntax, SyntaxNode:application> refs
relation relations.OneToOne<MultiClassInstantiation:aliases, SemanticScope:application> owns
relation relations.OneToOne<ParticipantBinding:alias_symbol, SemanticSymbol:bound_role> refs
// The contributor owns neither lookup view. A parent method can return a
// child view even when both roles have the same physical class.
relation relations.LinkedList<ParticipantBinding:declarations, SemanticSymbol:participant_view> refs
relation relations.LinkedList<ParticipantBinding:observations, SemanticFact:participant_view> refs
