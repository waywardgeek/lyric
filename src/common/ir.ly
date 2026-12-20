package compiler
alias std.relations as relations

// Structured execution. A field Place resolves its storage at use, unlike an Address. Yield completes a region, not a function.
enum IrKind {
    Region, If, While, Scope, Leave, Return, Yield,
    Constant, Local, Global, StaticConstant, Borrow, AddressOf, SelectIndex, SelectNative, SelectTuple, SelectStruct, SelectField, Load, Store, Call, Spawn, CallInitializer, NewObject, DestroyObject, ReclaimObject,
    Unary, Binary, Convert, NullHandle, NullPointer, WrapNullable, UnwrapNullable,
    Copy, Move, Ref, Unref, Preserve, Restore, MembershipRetain, MembershipRelease, NewTuple, NewStruct, EnumValue, EnumIs, EnumPayload,
    UnionValue, UnionIs, UnionPayload, DropRecord, DropEnum, DropUnion, NewArray, BytesEqual, FreeArray,
    ArrayLength, ArrayCapacity, ArrayReserve, ArrayResize, ArrayTruncate, ArrayPush
}
enum IrRole { None, Body, Condition, Then, Else }
enum IrResult { None, Value, Address, Place }

// Immutable value payloads, not syntax spellings or additional IR identities.
enum IrLiteral {
    None
    Boolean(value: bool)
    Integer(negative: bool, magnitude: u64)
    Floating(value: f64)
    Bytes(spelling: Sym)
}
enum IrOperator {
    None, Widen, Cast, WrapCast, Not, Add, Subtract, Multiply, Divide, Remainder,
    WrapAdd, WrapSubtract, WrapMultiply, LeftShift, RightShift, BitAnd, BitOr,
    BitXor, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual
}

// Constructors require preflighted endpoints. Use the checked operations below
// for edits. Generated teardown removes every membership at both ends.
class IrProgram {
    func IrProgram(self, analysis: SemanticAnalysis)
}
// The declaration owner is a function for a source body and a class for its
// generated destruction body. The latter has a borrowed receiver and returns unit.
class IrFunction {
    // Active only while lowering nested nosuspend blocks.
    restricted_depth: u64
    // Temporary lifetime summary. Set once during discovery, cleared on every ir_check exit.
    writes_links: bool
    func IrFunction(self, program: IrProgram, declaration: SemanticSymbol)
}
// Per-address temporary history for open control regions. Incoming
// doubles as the growing loop header; joined collects arm or exit facts.
struct IrStorageFrame {
    active: bool,
    preservation_depth: u64,
    incoming: bool,
    joined: bool,
    backedge: bool,
    occupied: bool,
    joined_occupied: bool,
    back_occupied: bool,
    dead: u64,
    joined_dead: u64,
    back_dead: u64,
    unavailable: bool,
    joined_unavailable: bool,
    back_unavailable: bool,
    global_backing: bool,
    joined_global_backing: bool,
    back_global_backing: bool,
    local_backing: bool,
    joined_local_backing: bool,
    back_local_backing: bool,
}

class IrNode {
    kind: IrKind
    role: IrRole
    result: IrResult
    literal: IrLiteral
    operation: IrOperator
    // Temporary execution-validation extension. True only while this
    // definition is available on the path under inspection, not a liveness fact.
    execution_available: bool
    // Temporary storage walk extension. Reset on acquisition and after each
    // walk. Independent of execution availability and holder ownership.
    storage_active: bool
    storage_seen: bool
    storage_invalid: bool
    // Temporary lifetime fact on a holder root: at least one counted
    // leaf may require release. A valid descriptor can still be empty.
    occupied: bool
    // Recomputed after validation. This Unref leaves another live owner.
    nonfinal_release: bool
    // Direct binding on a committed path from a fresh enum temporary.
    can_take_payload: bool
    // Execution context, not the lexical parent of an expanded initializer.
    restricted_call: bool
    // Recomputed by ir_check on both ends of a redundant count pair.
    elide_count: bool
    // Temporary lifetime fact: an ordinary handle or saved field
    // receiver may have died, independently of address relocation.
    // Zero means live; otherwise one-based position in this walk’s death log.
    death_event: u64
    // Temporary local-check extension: active assertions for this exact binding
    // or saved preservation capture, never ownership or class-wide permission.
    preservation_depth: u64
    // Local lifetime walk: a holder may lack a readable value even
    // though its slot still exists and accepts cleanup or initialization.
    unavailable: bool
    local_backing: bool
    // Temporary possible owners of an evaluated interior selection.
    // The global fact is relative to one focused destination.
    global_backing: bool
    storage_frames: [IrStorageFrame]
    // Temporary function-local label for inspection or C. Zero between outputs.
    output_id: u64
    // Retain the actual syntax, not a cached location. The enclosing declaration
    // supplies its source. Keep accepted syntax stable for the analysis lifetime.
    origin: SyntaxNode?
    func IrNode(self, function: IrFunction, kind: IrKind, role: IrRole,
        result: IrResult, semantic_type: SemanticType?, origin: SyntaxNode?)
}
class IrOperand {
    // The argument or selection occurrence, not the definition shared by repeated arguments.
    origin: SyntaxNode?
    func IrOperand(self, consumer: IrNode, definition: IrNode)
}

// Either owner can retire a body. A detached draft stays in the function arena.
relation relations.OneToOne<SemanticAnalysis:ir, IrProgram:analysis> owns
relation relations.DoublyLinkedList<IrProgram:functions, IrFunction:program> owns
// Possible sibling bodies for suspension checking. Empty without spawn.
relation relations.LinkedList<IrProgram:fiber_entries, IrFunction:fiber_program> refs
// Temporary type worklist for validation, inspection or C, never overlapping.
// Append until the pass ends. Output indices are not permanent identities.
relation relations.ArrayList<IrProgram:output_types, SemanticType:type_output> refs
relation relations.OneToOne<SemanticSymbol:ir_body, IrFunction:declaration> owns
relation relations.DoublyLinkedList<IrFunction:nodes, IrNode:function> owns
// Temporary ownership pass: destruction cancels a pending visit.
relation relations.DoublyLinkedList<IrFunction:in_flight, IrNode:pending_pass> refs
relation relations.OneToOne<IrFunction:body, IrNode:body_owner> refs
// First synchronous step toward suspension. The function already owns the instruction.
relation relations.OneToOne<IrFunction:suspension, IrNode:suspending_body> refs
relation relations.DoublyLinkedList<IrNode:children, IrNode:parent> refs
// A Leave exits its enclosing Scope. The function owns both endpoints.
relation relations.LinkedList<IrNode:transfers, IrNode:target> refs
// Temporary local lifetime analysis: a storage root has its still-valid
// interior selections. Both participants remain owned by the function.
relation relations.DoublyLinkedList<IrNode:selections, IrNode:storage_root> refs

// Temporary lifetime extension: pending frame updates and cleanup for one
// tracking walk. Membership says nothing about execution or validity.
relation relations.LinkedList<IrFunction:captures, IrNode:tracking_function> refs
relation relations.DoublyLinkedList<SemanticType:ir_nodes, IrNode:semantic_type> refs
relation relations.DoublyLinkedList<SemanticSymbol:ir_users, IrNode:symbol> refs

// Temporary lowering extension, only while arranging one record or call.
// Address provenance belongs to the occurrence, not the shared definition.
class SemanticSymbol {
    saved_argument_origin: SyntaxNode?
}

// A definition may supply more than one field. Neither end owns the other.
relation relations.LinkedList<IrNode:supplied_fields, SemanticSymbol:saved_input> refs

// Destroying a consumer removes its inputs. Destroying a producer leaves each
// ordered slot unresolved, never silently changing the consumer's arity.
relation relations.DoublyLinkedList<IrNode:operands, IrOperand:consumer> owns
relation relations.DoublyLinkedList<IrNode:uses, IrOperand:definition> refs

// On success read the new program, last function or last operand from its owner.
// Refusal changes neither endpoint. Tree removal via children.remove or
// body.remove only detaches. Destroy an operand to remove its position.
func ir_program(analysis: SemanticAnalysis) -> Result<unit>
func ir_function(program: IrProgram, declaration: SemanticSymbol) -> Result<unit>
func ir_body(function: IrFunction, root: IrNode) -> Result<unit>
func ir_append(parent: IrNode, child: IrNode) -> Result<unit>
func ir_external_parameter(symbol: SemanticSymbol) -> bool
func ir_target(leave: IrNode, scope: IrNode) -> Result<unit>
func ir_select(node: IrNode, symbol: SemanticSymbol) -> Result<unit>
func ir_operand(consumer: IrNode, definition: IrNode) -> Result<unit>
// Redirect in place, including repair of an unresolved input.
func ir_redirect(operand: IrOperand, definition: IrNode) -> Result<unit>

// First lowering pass on a fresh candidate. Establish all function identities
// and body regions. Parameter storage begins each function’s own lowering.
// Caller retires the candidate on error.
func ir_declare_bodies(program: IrProgram) -> Result<unit>
// Lower all checked bodies on a fresh candidate; never publish a partial graph.
func ir_lower(program: IrProgram) -> Result<unit>
// Validate the current fixed graph, not a cached lowering result. Does not
// replace alias-sensitive lifetime analysis. Refusal preserves the candidate.
func ir_validate(program: IrProgram) -> Result<unit>
// One nonoverlapping pass on a validated, unpublished graph. Revalidate afterward.
func ir_simplify(program: IrProgram)
// Check structure, operation contracts, execution and storage on the fixed graph.
func ir_check(program: IrProgram) -> Result<unit>
// Label a fixed program for one nonoverlapping output pass. Clear on every exit.
func ir_labels(program: IrProgram, clear: bool) -> u64
// Immediate serialization only: no edits between ir_check and this call.
func ir_write_checked(program: IrProgram, var output: [u8])
// Revalidate before serialization. On refusal output is empty; the caller
// owns the buffer and decides whether to publish it.
func ir_inspect(program: IrProgram, var output: [u8]) -> Result<unit>
