package compiler
alias std.relations as relations

// Type kinds, including canonical arrays and nominal identities. Element identity lives in the
// maintained element relationship, not in a spelling or a numeric type ID.
enum ScalarKind {
    Unit; Bool; I8; I16; I32; I64; U8; U16; U32; U64; F32; F64; Array; Class; Tuple; Struct; Nullable; Enum; Union; Opaque; NativePointer
}

// Value-only lookup key, computed before allocating a permanent type. The tag
// identifies a kind; wrappers carry element identity and classes carry their own
// permanent nominal identity. Equal names never imply equal nominal types.
// This value-like temporary key cannot retain an analysis-owned symbol or syntax.
struct TypeKey {
    tag: u64,
    element: SemanticType?,
    nominal: SemanticType?,
    // Temporary component lookup input, never kept on a published type.
    parts: [SemanticType],
    pub func get_hash(self) -> u64
}

// One permanent table is constructed by the driver and shared by compilations.
// It indexes permanent identities; neither table nor types have teardown.
create_only class CanonicalTypes {
    func CanonicalTypes(self)
}
create_only class SemanticType {
    kind: ScalarKind
    // Temporary layout extension. Linked types are active or complete until
    // the declaration pass clears both the path flag and cleanup membership.
    layout_active: bool
    // Temporary union extension. Cleared before lookup and after each key comparison.
    union_member: bool
    // Only union types read by the current semantic check need an audit.
    // The permanent table also contains types from retired compilations.
    audit_union: bool
    // Temporary C emission extension. Set in inline definition order;
    // valid only until ir_clear_types detaches this record from output_types.
    output_managed: bool
    // Immutable cached hash of the complete canonical key.
    hash_value: u64
    // Permanent diagnostic spelling; identity is this type, not its name.
    nominal_name: Sym?
    // Call the canonical factories, not this constructor: lookup precedes
    // allocation. Establish all component links before table insertion.
    func SemanticType(self, table: CanonicalTypes, kind: ScalarKind,
        key: TypeKey, nominal_name: Sym?)
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: TypeKey) -> bool
}
relation relations.LinkedList<SemanticAnalysis:layout_types, SemanticType:layout_analysis> refs
relation relations.HashIndex<CanonicalTypes:entries, SemanticType:table, TypeKey> refs
relation relations.LinkedList<CanonicalTypes:compilations, Compilation:types> owns

// Lookup compares the complete key and creates exactly once on a miss.
func canonical_type(table: CanonicalTypes, kind: ScalarKind) -> SemanticType
// Canonical arrays share element identity, including string == [u8].
func canonical_pointer(analysis: SemanticAnalysis, element: SemanticType) -> SemanticType?

func canonical_array(element: SemanticType) -> SemanticType
// Reuse the identity saved on surviving declaration syntax. Only a new
// declaration allocates a nominal identity; no syntax or symbol is retained.
func canonical_nominal(table: CanonicalTypes, declaration: SyntaxNode,
    name: Sym) -> SemanticType
// Current-analysis navigation only. Symbol destruction detaches both endpoints;
// the permanent identity and declaration association remain valid.
relation relations.OneToOne<SemanticType:class_symbol, SemanticSymbol:nominal_type> refs

// At most one array and one nullable wrapper per permanent element identity.
func semantic_has_array(element: SemanticType) -> bool
relation relations.LinkedList<SemanticType:wrappers, SemanticType:element> refs
// Distinct positions can have the same target. Both relationships are permanent.
create_only class SemanticTypeComponent {
    func SemanticTypeComponent(self, container: SemanticType, target: SemanticType)
}
relation relations.ArrayList<SemanticType:components, SemanticTypeComponent:container> refs
relation relations.LinkedList<SemanticType:component_uses, SemanticTypeComponent:target> refs
func semantic_type_tag(kind: ScalarKind) -> u64
func semantic_type_key(kind: ScalarKind) -> TypeKey
// Null for a malformed key or foreign component. No permanent changes on refusal.
func canonical_tuple(table: CanonicalTypes, key: TypeKey) -> SemanticType?
func canonical_union(table: CanonicalTypes, key: TypeKey) -> SemanticType?

// Value-like integer payload: absent or a sign and a full u64 magnitude. This
// represents signed minima without overflowing an intermediate signed integer.
struct IntegerConstant {
    present: bool,
    negative: bool,
    magnitude: u64,
}
enum ValueCategory { Value; Place; }
// Checked array methods carry value-only identity, never a spelling dispatch
// in emission. None marks expressions that are not mutating array calls.
enum ArrayOperation { None; Reserve; Resize; Truncate; Push; }

// Explicit object operations are distinct from array backing mutations.
enum ObjectOperation { None; Destroy; }

// A computed result, retained directly by checking locals and accepted syntax.
// Fields are initialized together and not mutated after publication. Permanent
// type handles need no retention. Symbol resolution is a separate binding, not
// a field that could outlive an ordinary scope-owned declaration.
value class SemanticFact {
    semantic_type: SemanticType
    category: ValueCategory
    integer: IntegerConstant
    // Diagnostic knowledge, not permission to fold the expression.
    floating: f64
    floating_known: bool
    // Checked truth value for a boolean pattern literal.
    boolean_pattern: bool
    // Selected storage permission, independent of type and ownership.
    read_only_storage: bool
    array_operation: ArrayOperation
    // Resolved object intrinsic; never retains an analysis-owned symbol.
    object_operation: ObjectOperation
    // Zero-based child position for MatchType, otherwise unused.
    selected_arm: u32
    func SemanticFact(self, semantic_type: SemanticType,
        category: ValueCategory, integer: IntegerConstant)
}

// A fixed scalar binding cannot supply a writable alias.
func semantic_single_assignment(symbol: SemanticSymbol) -> bool

// Scalar queries derive from the canonical kind; no cached duplicate metadata.
// Width returns zero for nonintegers. Range checks reject nonintegers.
// Aggregate parameters borrow storage, even when no contents need cleanup.
func semantic_aggregate(kind: ScalarKind) -> bool
func semantic_structural(kind: ScalarKind) -> bool
func semantic_array_leaf(t: SemanticType) -> SemanticType
func semantic_has_default(t: SemanticType) -> bool
func semantic_ordinary_handle(t: SemanticType, affected: SemanticSymbol?) -> bool
func semantic_owned_contents(t: SemanticType) -> bool
func semantic_has_counted(t: SemanticType) -> bool
// Can releasing an owner reach a final hook or relationship fragment?
func semantic_drop_calls_user(t: SemanticType) -> bool
func semantic_release_classes(t: SemanticType, classes: [SemanticSymbol])

// Temporary work queue for a single non-reentrant type query. The table
// retains its capacity; no query retains membership after returning.
relation relations.ArrayList<CanonicalTypes:query_types, SemanticType:query_table> refs
// Positions are permanent for tuples and declaration-owned for structs.
// Derive the nonzero runtime tag from the variant's live declaration order.
// Zero is reserved for cleanup-empty storage, never a source-level default.
func semantic_variant_tag(variant: SemanticSymbol) -> u64
func semantic_part_count(record: SemanticType) -> u64
func semantic_part(record: SemanticType, index: u64) -> SemanticType
func semantic_definition_order(program: IrProgram, order: [SemanticType])
func semantic_tuple_index(source: SourceFile, node: SyntaxNode, arity: u64) -> u64
func semantic_integer_width(kind: ScalarKind) -> u64
func semantic_signed(kind: ScalarKind) -> bool
func semantic_float(kind: ScalarKind) -> bool
func semantic_represents(kind: ScalarKind, value: IntegerConstant) -> bool
func semantic_same_class(left: SemanticType, right: SemanticType) -> bool
// Widening is lossless for every value, not just a particular literal.
func semantic_union_index(domain: SemanticType, selected: SemanticType) -> u64
// Returns the component count for no candidate or ambiguous injection.
func semantic_union_injection(domain: SemanticType, actual: SemanticType) -> u64
func semantic_union_storage(domain: SemanticType) -> bool
func semantic_injection_variant(actual: SemanticType, expected: SemanticType) -> SemanticSymbol?
func semantic_can_widen(source: SemanticType, destination: SemanticType) -> bool
// Choose an operand type that contains the other; never invent a third type.
func semantic_arithmetic_type(left: SemanticType, right: SemanticType) -> SemanticType?

// Stable diagnostic spelling of a canonical scalar type.
func semantic_scalar_name(kind: ScalarKind) -> [u8]
func semantic_type_name(semantic_type: SemanticType) -> [u8]

// Check a lexer-validated integer spelling without publishing a node fact.
// location may be the enclosing minus node, so signed minima are checked whole.
// Explicit suffix wins over integer context; otherwise the default is i32.
func semantic_integer(analysis: SemanticAnalysis, source: SourceFile,
    location: SyntaxNode, literal: SyntaxNode, negative: bool,
    expected: SemanticType?) -> Result<SemanticFact>

// Short-circuit binary operators; both operands are checked as bool.
func semantic_logical(source: SourceFile, node: SyntaxNode) -> bool
// Recognize comparison spelling without copying source bytes.
func semantic_comparison(source: SourceFile, node: SyntaxNode) -> bool
// Shifts preserve the left type and independently check the integer count.
func semantic_shift(source: SourceFile, node: SyntaxNode) -> bool
// Checked casts reject out-of-range constants; wrapping casts retain low bits.
// The operand has already been checked independently of the target context.
func semantic_cast_fact(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode, operand: SemanticFact, target: SemanticType) -> Result<SemanticFact>

// Semantic checks and IR lowering borrow these spellings. Each decides which
// operators apply; neither needs a writable copy of the bytes.
const SCALAR_OP_ADD: [u8] = "+"
const SCALAR_OP_SUBTRACT: [u8] = "-"
const SCALAR_OP_MULTIPLY: [u8] = "*"
const SCALAR_OP_DIVIDE: [u8] = "/"
const SCALAR_OP_REMAINDER: [u8] = "%"
const SCALAR_OP_WRAP_ADD: [u8] = "!+"
const SCALAR_OP_WRAP_SUBTRACT: [u8] = "!-"
const SCALAR_OP_WRAP_MULTIPLY: [u8] = "!*"
const SCALAR_OP_LEFT_SHIFT: [u8] = "<<"
const SCALAR_OP_RIGHT_SHIFT: [u8] = ">>"
const SCALAR_OP_BIT_AND: [u8] = "&"
const SCALAR_OP_BIT_OR: [u8] = "|"
const SCALAR_OP_BIT_XOR: [u8] = "^"
const SCALAR_OP_EQUAL: [u8] = "=="
const SCALAR_OP_NOT_EQUAL: [u8] = "!="
const SCALAR_OP_LESS: [u8] = "<"
const SCALAR_OP_LESS_EQUAL: [u8] = "<="
const SCALAR_OP_GREATER: [u8] = ">"
const SCALAR_OP_GREATER_EQUAL: [u8] = ">="
const SCALAR_OP_CAST: [u8] = "as"
const SCALAR_OP_WRAP_CAST: [u8] = "!as"

// Match an arithmetic operator, excluding the final '=' on Assignment syntax.
// Reads the source span without copying spelling or changing the syntax tree.
func semantic_operator(source: SourceFile, node: SyntaxNode, const text: [u8]) -> bool
// Combine checked binary operands. Arithmetic constants must fit their selected
// type; comparisons return bool without an integer constant payload.
func semantic_binary_fact(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode, left: SemanticFact, right: SemanticFact) -> Result<SemanticFact>

// Check one expression subtree, preserving source order and clearing traversal
// scratch on every exit. Successful nodes retain their completed facts.
func semantic_expression(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, root: SyntaxNode, expected: SemanticType?) -> Result<SemanticFact>
func semantic_require_type(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode, expected: SemanticType, actual: SemanticType) -> Result<unit>
// Compare a source anchor without copying its spelling.
func semantic_literal_token(source: SourceFile, node: SyntaxNode) -> Token

func semantic_text(source: SourceFile, node: SyntaxNode, const text: [u8]) -> bool
// Suffix-only discovery; unsuffixed integers return no hint and are not checked.
func semantic_integer_hint(table: CanonicalTypes, source: SourceFile,
    node: SyntaxNode) -> SemanticType?

// Unsupported parsed forms remain explicit errors at their first text anchor.
func semantic_unsupported(analysis: SemanticAnalysis, source: SourceFile,
    node: SyntaxNode) -> Status

// Check signatures then bodies in a fresh compilation-owned analysis. Executable
// mode additionally requires main(); library mode has no entry-point requirement.
// Failure records one located diagnostic; success emits nothing.
func semantic_check(analysis: SemanticAnalysis, executable: bool) -> Result<unit>

// Value-like metadata for a checked conversion. Width zero means absent;
// precision zero, unlike width, can be supplied explicitly.
struct FormattingOptions {
    width: u32
    precision: u32
    has_precision: bool
    left: bool
    sign: u8
    zero: bool
    presentation: u8
}
