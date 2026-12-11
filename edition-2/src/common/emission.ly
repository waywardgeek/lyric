package compiler
alias std.relations as relations

// One emitted byte-string constant belongs to its compilation. The permanent
// Sym supplies exact decoded-byte identity; ordinal names its C backing array,
// not a lookup key for recovering syntax or semantic facts. Pool membership is
// stable throughout emission, so ordinals are assigned once on first encounter.
class EmissionConstant {
    spelling: Sym
    ordinal: u64

    // Requires a missing key. Registers both owning endpoints before returning.
    func EmissionConstant(self, compilation: Compilation, spelling: Sym)
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: Sym) -> bool
}

relation relations.HashIndex<Compilation:constants, EmissionConstant:compilation, Sym> owns

// Reuses an existing constant or constructs one after lookup. Decoded bytes may
// include zero; no source spelling, escaping, or Unicode normalization is used.
// The returned ordinary handle remains valid while its compilation owns it.
func emission_constant(compilation: Compilation, bytes: [u8]) -> EmissionConstant

// Formatting operations append to the caller's owning output buffer. C strings
// use fixed-width octal escapes for nonportable bytes, preserving UTF-8 and NUL.
func emission_c_type(kind: ScalarKind) -> [u8]
// Storage spelling preserves nominal identity through the per-class C typedef.
// Requires emission_prepare and an attached checked analysis.
func emission_storage_type(semantic_type: SemanticType) -> [u8]
func emission_quote(output: ref [u8], bytes: [u8])
func emission_integer(output: ref [u8], value: IntegerConstant, kind: ScalarKind)

// Append scalar/array runtime support with the compilation's check policy.
// Allocation-integrity checks remain mandatory in unsafe output.
func emission_runtime(output: ref [u8], unsafe_mode: bool)

// Requires successfully checked, unchanged syntax and tokens. Assign all user
// declaration names and collect decoded strings before writing C declarations.
func emission_prepare(compilation: Compilation)
// Declare nominal handles before storage and signatures that reference classes.
func emission_class_handle(output: ref [u8], object_class: SemanticSymbol,
    layout: ClassLayout)
// Emit layout storage and checked slot allocator after all handle declarations.
// Destruction returns slots to this pool.
func emission_class_storage(output: ref [u8], object_class: SemanticSymbol,
    layout: ClassLayout)
// Find a literal's decoded token payload by ordered source offset. The syntax
// node and token stream must come from the same successful parse.
func emission_literal(source: SourceFile, node: SyntaxNode) -> EmissionConstant

// Value-only emission state. Output owns bytes; temporary numbers name generated
// C locals and are never keys for recovering compiler objects.
// Plain cleanup records name generated storage and its permanent type. The
// type supplies array nesting and nominal leaf identity without retaining any
// disposable analysis symbol or introducing a second ownership registry.
// Names the actual owning C slot; no second handle copy is introduced.
enum EmissionStorage { Descriptor; Temporary; Binding }

struct EmissionOwner {
    temporary: u64
    semantic_type: SemanticType
    storage: EmissionStorage
}

// Value-only suffix boundaries for the nearest generated loop.
struct EmissionLoop {
    locals_start: u64
    temporaries_start: u64
}

struct EmissionState {
    output: [u8]
    next_temporary: u64
    local_owners: [EmissionOwner]
    temporary_owners: [EmissionOwner]
    loops: [EmissionLoop]
}

// Declare a zero-initialized descriptor dN and pointer tN. Register exactly one
// cleanup obligation, lexical for a binding/result slot or temporary otherwise.
func emission_array_owner(state: ref EmissionState, semantic_type: SemanticType,
    lexical: bool) -> u64
// Register an already initialized counted holder. Registration does not retain:
// its caller must supply an acquired or transferred owning value. Save a C site
// beside the holder for later release without retaining compiler model objects.
func emission_counted_owner(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, semantic_type: SemanticType, temporary: u64, lexical: bool)
// Emit reverse-order drops without changing the lists: alternate C paths still
// need those obligations. The generation scope truncates its suffix separately.
func emission_array_cleanup(state: ref EmissionState, locals_start: u64,
    temporaries_start: u64)
// Element representation size for the array runtime; nested elements are
// descriptors, while scalar elements use their canonical C type.
func emission_array_element_size(output: ref [u8], semantic_type: SemanticType)
// Array depth includes the outer descriptor. Store transfers fresh storage and
// clears its source, or recursively copies borrowed storage before cleanup.
func emission_array_depth(semantic_type: SemanticType) -> u64
func emission_array_index(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, receiver: u64, index: u64)
func emission_array_slot(state: ref EmissionState, semantic_type: SemanticType,
    temporary: u64, lexical: bool)
func emission_array_store(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, target: u64, value: u64, transfer: bool)
func emission_array_value(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, values: [u64], start: u64, count: u64,
    temporary: u64) -> Result<unit>
// Call expression text shared by scalar results and fresh array result slots.
func emission_call(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, values: [u64], start: u64, count: u64, temporary: u64) -> Result<unit>
// Append a C site using the shared semantic diagnostic anchor, without changing it.
func emission_site(output: ref [u8], source: SourceFile, node: SyntaxNode)
// Emission borrows a live checked source and its analysis. Expression success
// returns its emitted temporary ordinal; statement/program success returns unit.
// Unsupported lowering records LYC401 in that analysis and returns Err. Output
// may contain a prefix on failure: the caller must publish it only after success.
// Program emission resets output, temporary numbering, pool, and symbol ordinals.
// Capture the acquisition pointer pN before later operands are evaluated.
func emission_acquired_address(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, temporary: u64) -> Result<unit>
// Evaluate receiver and index once, then capture the slot before RHS effects.
// Static lifetime checking, not address capture, establishes survival.
func emission_index_address(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode) -> Result<u64>
// Emit a named place address, forwarding existing alias/array pointers.
// Projected places use emission_index_address instead.
func emission_named_address(output: ref [u8], source: SourceFile,
    node: SyntaxNode) -> Result<unit>
// Checked mutating operation: receiver and argument are emitted exactly once.
// Nested push stages its element before reserve can relocate receiver storage.
func emission_array_method(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, temporary: u64) -> Result<unit>

func emission_expression(state: ref EmissionState, source: SourceFile,
    root: SyntaxNode) -> Result<u64>
func emission_statement(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode) -> Result<unit>
func emission_program(compilation: Compilation, state: ref EmissionState) -> Result<unit>

// Emit a numeric operation on already evaluated temporary IDs, without a store.
// Assignment spelling shares the same arithmetic rules as binary expressions.
func emission_numeric(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, kind: ScalarKind, right_kind: ScalarKind,
    left: u64, right: u64, unary: bool)

// Emit a checked value conditional into an already reserved temporary number.
// The declaration is outside the arms; only a continuing arm assigns its value.
func emission_value_if(state: ref EmissionState, source: SourceFile,
    node: SyntaxNode, result: u64) -> Result<unit>

// Append a field lvalue using an already evaluated receiver handle. Ordinary
// stores invoke this after RHS evaluation; explicit acquisition invokes it now.
func emission_field_place(output: ref [u8], field: SemanticSymbol,
    receiver: u64, layout: ClassLayout)

// Define slot teardown after callable prototypes. The hook precedes field cleanup;
// SoA storage is reacquired through the handle after any user-code relocation.
func emission_class_destroy(output: ref [u8], object_class: SemanticSymbol,
    layout: ClassLayout)

// Select array ownership operations directly from the permanent leaf type.
func emission_array_operation(semantic_type: SemanticType, operation: [u8]) -> [u8]
// Emit layout-specific class leaf copy, cleanup and no-default growth rules.
func emission_class_arrays(output: ref [u8], source: SourceFile,
    object_class: SemanticSymbol)
