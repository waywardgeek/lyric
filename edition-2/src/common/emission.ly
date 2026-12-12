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
func emission_constant(compilation: Compilation, spelling: Sym) -> EmissionConstant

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

// Collect interned literal payloads from checked IR before writing declarations.
func emission_prepare(compilation: Compilation)
// Declare nominal handles before storage and signatures that reference classes.
func emission_class_handle(output: ref [u8], object_class: SemanticSymbol,
    layout: ClassLayout)
// Emit layout storage and checked slot allocator after all handle declarations.
// Destruction returns slots to this pool.
func emission_class_storage(output: ref [u8], object_class: SemanticSymbol,
    layout: ClassLayout)
// The buffer is provisional until publication. Execution, labels and cleanup
// belong to the IR, not to a second stack of emission obligations.
struct EmissionState {
    output: [u8]
}

// Recheck editable IR before publication. The driver can use emission_checked
// directly after semantic_check with no intervening edits. Both leave empty
// output on failure and clear temporary labels before returning.
func emission_program(compilation: Compilation, state: ref EmissionState) -> Result<unit>
func emission_checked(compilation: Compilation, state: ref EmissionState) -> Result<unit>
func emission_site(output: ref [u8], source: SourceFile, node: SyntaxNode)
func emission_array_depth(semantic_type: SemanticType) -> u64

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
