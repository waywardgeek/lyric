package compiler
import common

func emission_program(compilation: Compilation, var output: [u8]) -> Result<unit> {
    output.truncate(0u64)
    let program = compilation.analysis.child!.ir.child!
    ir_check(program)?
    return emission_checked(compilation, output)
}

func emission_checked(compilation: Compilation, var output: [u8]) -> Result<unit> {
    var header: [u8] = []
    return emission_native(compilation, output, header, false)
}

func emission_native(compilation: Compilation, var output: [u8], var header: [u8], header_only: bool) -> Result<unit> {
    output.truncate(0u64)
    let program = compilation.analysis.child!.ir.child!
    ir_labels(program, false)
    emission_header(compilation, header)
    if header_only {
        ir_labels(program, true)
        return Result<unit>.Ok(())
    }
    let result = emission_translation_unit(compilation, output, header)
    ir_labels(program, true)
    // Unused globals have no IR user to clear their temporary output label.
    for binding in emission_package_storage(program) {
        binding.output_id = 0u64
    }
    match result {
        Ok(value) => { return Result<unit>.Ok(()) }
        Err(error) => {
            header.truncate(0u64)
            output.truncate(0u64)
            return Result<unit>.Err(error)
        }
    }
}

// Escape even underscore: an encoded byte never aliases literal input.
func emission_escape_name(var output: [u8], bytes: [u8]) {
    let digits = "0123456789abcdef"
    for byte in bytes {
        if ((byte >= 65u8 && byte <= 90u8) || (byte >= 97u8 && byte <= 122u8) ||
            (byte >= 48u8 && byte <= 57u8)) {
            output.push(byte)
        } else {
            output.push(95u8)
            output.push(digits[byte / 16u8])
            output.push(digits[byte % 16u8])
        }
    }
}

create_only class SemanticType {
    func c_native_type(self) -> [u8] {
        if self.kind is ScalarKind.Unit { return "void" }
        if !(self.kind is Struct || self.kind is Opaque) { return emission_c_type(self.kind) }
        let owner: SemanticSymbol = self.class_symbol.child!
        let scope = owner.scope.parent!
        let group: SemanticPackage = scope.logical_package.parent!
        var name = "ly_native_"
        emission_escape_name(name, group.name.get_name())
        append_text(name, "__")
        emission_escape_name(name, owner.name.get_name())
        return name
    }
}

// Discover the public prefix before private storage enters output_types.
// Append nested records while walking the growing list, then define leaves first.
func emission_header(compilation: Compilation, var header: [u8]) {
    header.truncate(0u64)
    append_text(header, "#ifndef LYRIC_NATIVE_H\n#define LYRIC_NATIVE_H\n#include <stdint.h>\n")
    var prototypes: [u8] = []
    emission_externals(compilation, header, prototypes)
    let program = compilation.analysis.child!.ir.child!
    var index = 0u64
    while index < program.output_types.get_length() {
        let record = program.output_types.get_at(index)
        var field = 0u64
        while field < semantic_part_count(record) {
            emission_record(program, semantic_part(record, field))
            field += 1u64
        }
        index += 1u64
    }
    var order: [SemanticType] = []
    semantic_definition_order(program, order)
    for record in order {
        let name = record.c_native_type()
        append_text(header, f"typedef struct {name} {{\n")
        var field = 0u64
        while field < semantic_part_count(record) {
            let part = semantic_part(record, field).c_native_type()
            append_text(header, f"    {part} item{field};\n")
            field += 1u64
        }
        append_text(header, f"}} {name};\n")
    }
    append_text(header, prototypes)
    append_text(header, "#endif\n")
}

// Signatures include unused imports; no Lyric IR body is created for them.
func emission_external_type(var header: [u8], t: SemanticType) -> [u8] {
    if !(t.kind is NativePointer) {
        return t.c_native_type()
    }
    let element = t.element.parent!
    let name = element.c_native_type()
    if element.kind is Opaque {
        // Keep the tag at file scope. C11 permits identical typedefs.
        append_text(header, f"typedef struct {name} {name};\n")
    }
    return f"{name} *"
}

func emission_externals(compilation: Compilation, var header: [u8], var output: [u8]) {
    let program = compilation.analysis.child!.ir.child!
    for source in compilation.source_files() {
        for symbol in source.body_owners() {
            if semantic_foreign(symbol) {
                emission_record(program, symbol.semantic_type!)
                let result = emission_external_type(header, symbol.semantic_type!)
                let name = symbol.name.get_name()
                append_text(output, f"extern {result} {name}(")
                var parameter = symbol.parameters.first
                if parameter == null {
                    append_text(output, "void")
                }
                while parameter != null {
                    let formal: SemanticSymbol = parameter!
                    if formal.semantic_type!.kind is ScalarKind.Array {
                        if formal.read_only_storage {
                            append_text(output, "const ")
                        }
                        append_text(output, "uint8_t *, uint64_t")
                    } else {
                        emission_record(program, formal.semantic_type!)
                        append_text(output, emission_external_type(header, formal.semantic_type!))
                    }
                    parameter = formal.parameter_function.next
                    if parameter != null {
                        append_text(output, ", ")
                    }
                }
                append_text(output, ");\n")
            }
        }
    }
}

func emission_float_literal(var output: [u8], value: f64, width: ScalarKind) {
    append_scientific(output, value, width)
    if width is ScalarKind.F32 {
        output.push(102u8)
    }
}

// A file-scope C initializer cannot load another const object. Follow
// checked aliases to their data, even across package boundaries.
func emission_static_value(var backing: [u8], var serial: u64,
        var output: [u8], expression: SyntaxNode) -> Result<unit> {
    var node = expression
    while node.kind is SyntaxKind.Group || node.kind is SyntaxKind.Name || node.kind is SyntaxKind.Member {
        if node.kind is SyntaxKind.Group {
            node = node.children.first!
        } else {
            let symbol = node.binding.child!.symbol.parent!
            node = semantic_initializer(symbol.declaration.first!)
        }
    }
    let fact = node.fact!
    let width = fact.semantic_type.kind
    if fact.integer.present {
        emission_integer(output, fact.integer, width)
    } else if width is ScalarKind.F32 || width is ScalarKind.F64 {
        emission_float_literal(output, fact.floating, width)
    } else if width is ScalarKind.Bool {
        let value = semantic_text(semantic_static_source(node), node, "true")
        append_text(output, if value { "true" } else { "false" })
    } else if width is ScalarKind.Array {
        // Hold the initializer locally until every backing object it names
        // has been declared. Empty descriptors have no backing at all.
        var data: [u8] = []
        var count = 0u64
        var token: Token? = null
        if node.kind is SyntaxKind.String {
            token = semantic_literal_token(semantic_static_source(node), node)
            count = len(token!.value)
        } else if node.children.first != null {
            append_text(data, "{")
            for child in node.children() {
                emission_static_value(backing, serial, data, child)?
                append_text(data, ",")
                count += 1u64
            }
            append_text(data, "}")
        }
        if count == 0u64 {
            append_text(output, "{NULL, 0, 0}")
        } else {
            let element = emission_storage_type(fact.semantic_type.element.parent!)
            serial += 1u64
            append_text(backing, f"static const {element} ly_data{serial}[{count}] = ")
            if token != null {
                // A string cannot introduce nested backing declarations.
                emission_quote(backing, token!.value)
            } else {
                append_text(backing, data)
            }
            append_text(backing, ";\n")
            append_text(output, f"{{(void *)ly_data{serial}, {count}, {count}}}")
        }
    } else if width is ScalarKind.Tuple {
        append_text(output, "{")
        for part in node.children() {
            emission_static_value(backing, serial, output, part)?
            append_text(output, ",")
        }
        append_text(output, "}")
    } else if width is ScalarKind.Struct {
        let members = fact.semantic_type.class_symbol.child!.member_scope.child!
        append_text(output, "{")
        if members.fields.get_length() == 0u64 {
            append_text(output, "0")
        }
        let name: SyntaxNode = node.children.first!
        var candidate: SyntaxNode? = name.parent.next
        for field in members.fields() {
            // Follow written order while it agrees with layout. Static records
            // supply every field exactly once, so a restart must find it.
            if candidate == null || candidate!.binding.child!.symbol.parent! != field {
                candidate = name.parent.next
                while candidate!.binding.child!.symbol.parent! != field {
                    candidate = candidate!.parent.next
                }
            }
            let input: SyntaxNode = candidate!
            emission_static_value(backing, serial, output, input.children.first!)?
            candidate = input.parent.next
            append_text(output, ",")
        }
        append_text(output, "}")
    } else {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid static initializer"))
    }
    return Result<unit>.Ok(())
}

func emission_translation_unit(compilation: Compilation, var output: [u8], header: [u8]) -> Result<unit> {
    let shared = compilation.analysis.child!.ir.child!.output_types.get_length()
    append_text(output, header)
    let needs_worker = emission_prepare(compilation)
    if compilation.optimization == 0 || compilation.debug_mode {
        append_text(output, "#define LY_TRACE 1\n")
    } else {
        append_text(output, "#define LY_TRACE 0\n")
    }
    emission_runtime(output, compilation.unsafe_mode)
    // A tag first introduced inside a C prototype belongs to that prototype.
    // Give private opaque types file scope even without a public ABI declaration.
    for source in compilation.source_files() {
        for owner in source.body_owners() {
            if owner.declaration.first!.kind is SyntaxKind.Opaque {
                let name = owner.semantic_type!.c_native_type()
                append_text(output, f"struct {name};\n")
            }
        }
    }
    for item in compilation.constants() {
        let bytes = item.spelling.get_name()
        append_text(output, f"static const unsigned char c{item.ordinal}[] = ")
        emission_quote(output, bytes)
        append_text(output, ";\n")
    }
    // Two passes: every signature precedes every body, including forward calls.
    let analysis = compilation.analysis.child!
    let entry = analysis.entry.child!
    let program = analysis.ir.child!
    // Records can embed handles; class storage can embed records.
    for owner in emission_classes(program) {
        let id = owner.output_id
        if compilation.debug_mode {
            append_text(output, f"typedef uint64_t ly_c{id};\n")
        } else if compilation.class_layout is ClassLayout.Aos {
            append_text(output, f"typedef struct ly_c{id}_record *ly_c{id};\n")
        } else {
            append_text(output, f"typedef uint32_t ly_c{id};\n")
        }
    }
    emission_records(program, output, shared)
    var serial = 0u64
    for binding in emission_package_storage(program) {
        let storage = emission_storage_type(binding.semantic_type!)
        if binding.kind is SymbolKind.Constant {
            var initializer: [u8] = []
            let expression = semantic_initializer(binding.declaration.first!)
            emission_static_value(output, serial, initializer, expression)?
            append_text(output, f"static const {storage} g{binding.output_id} = ")
            append_text(output, initializer)
            append_text(output, ";\n")
        } else {
            append_text(output, f"static {storage} g{binding.output_id};\n")
        }
    }
    for owner in emission_classes(program) {
        emission_class_storage(output, owner, compilation)
        emission_class_lifetime(output, owner, compilation)
    }
    emission_record_helpers(program, output)
    if needs_worker {
        let group = analysis.packages.get(std.sym("std.fibers"))
        if group == null {
            return Result<unit>.Err(Status.error(StatusCode.NotFound, "Missing std.fibers"))
        }
        let scope = group!.declarations.child!
        let start = scope.symbols.get(`start_worker`)
        let enqueue = scope.symbols.get(`enqueue`)
        let take = scope.symbols.get(`take_context`)
        let advance = scope.symbols.get(`next_entry`)
        let finish = scope.symbols.get(`finish_worker`)
        let descriptor = scope.symbols.get(`FiberEntry`)
        if start == null || enqueue == null || take == null || advance == null || finish == null || descriptor == null {
            return Result<unit>.Err(Status.error(StatusCode.NotFound, "Incomplete std.fibers"))
        }
        let tag = descriptor!.semantic_type!.c_native_type()
        append_text(output, f"typedef struct {tag} ly_fiber_entry;\n")
        append_text(output, f"struct {tag} ")
        append_text(output, "{ ly_unit (*run)(void); size_t stack_bytes; void (*invoke)(ly_fiber_entry *); };\n")
        append_text(output, "#define LYRIC_FIBER_ENTRY 1\n#include \"lyric_fiber.h\"\n")
        append_text(output, f"#define ly_start_worker f{start!.output_id}\n")
        append_text(output, f"#define ly_enqueue f{enqueue!.output_id}\n")
        append_text(output, f"#define ly_take_context f{take!.output_id}\n")
        append_text(output, f"#define ly_next_entry f{advance!.output_id}\n")
        append_text(output, f"#define ly_finish_worker f{finish!.output_id}\n")
    }
    var pass = 0u64
    while pass < 2u64 {
        for body_ir in program.functions() {
            emission_function(output, body_ir, entry, pass == 0u64)?
        }
        if needs_worker && pass == 0u64 {
            // All callees are declared. Emit once per target, not per use.
            for body_ir in program.functions() {
                let target = body_ir.declaration.parent!
                if target.parameters.first != null {
                    var use = target.ir_users.first
                    while use != null && !(use!.kind is Spawn) {
                        use = use!.symbol.next
                    }
                    if use != null {
                        emission_spawn_record(output, target)
                    }
                }
            }
        }
        pass += 1u64
    }

    append_text(output, "int main(void) {\n    ly_init(ly_entry_site);\n")
    // Program-lived slots start inert. Returning from entry does not drop them.
    for binding in emission_package_storage(program) {
        if binding.kind is SymbolKind.Global {
            let initial = binding.semantic_type!.c_default()
            append_text(output, f"    g{binding.output_id} = {initial};\n")
        }
    }
    if needs_worker {
        // Keep the scheduler on the OS stack. Only the initial invocation
        // gets the larger stack, even if a program also spawns main.
        append_text(output, "    static ly_fiber_entry initial = { ")
        append_text(output, f"f{entry.output_id}")
        append_text(output, ", 8 * 1024 * 1024, NULL };\n")
        append_text(output, "    ly_fiber_entry *current = &initial;\n")
        append_text(output, "    ly_start_worker(current);\n")
        append_text(output, "    do {\n")
        append_text(output, "        void *saved = ly_take_context();\n")
        append_text(output, "        void *suspended = ly_run_fiber(current, saved, ly_entry_site);\n")
        append_text(output, "        current = ly_next_entry(suspended);\n")
        append_text(output, "    } while (current != NULL);\n")
        append_text(output, "    if (!ly_finish_worker()) {\n")
        append_text(output, "        ly_fail(\"LYR018\", ly_entry_site, \"deadlock: all remaining fibers are waiting\");\n")
        append_text(output, "    }\n")
    } else {
        append_text(output, f"    f{entry.output_id}();\n")
    }
    append_text(output, "    return 0;\n}\n")
    return Result<unit>.Ok(())
}

// The descriptor is the first member, so its address also identifies the
// enclosing record. Only this typed runner interprets the remaining fields.
func emission_spawn_record(var output: [u8], target: SemanticSymbol) {
    let id = target.output_id
    append_text(output, f"typedef struct ly_job{id} {{\n")
    append_text(output, "    ly_fiber_entry entry;\n    ly_site site;\n")
    var parts: [SemanticType] = []
    var index = 0u64
    for formal in target.parameters() {
        parts.push(formal.semantic_type!)
        let storage = emission_storage_type(formal.semantic_type!)
        append_text(output, f"    {storage} arg{index};\n")
        index += 1u64
    }
    append_text(output, f"}} ly_job{id};\n")
    append_text(output, f"static void ly_invoke{id}(ly_fiber_entry *entry) {{\n")
    append_text(output, f"    ly_job{id} *job = (ly_job{id} *)entry;\n")
    append_text(output, "    ly_site site = job->site;\n    (void)site;\n")
    append_text(output, f"    f{id}(")
    index = 0u64
    for formal in target.parameters() {
        if index != 0u64 {
            append_text(output, ", ")
        }
        if formal.ir_users.first!.kind is Borrow {
            output.push(38u8)
        }
        append_text(output, f"job->arg{index}")
        index += 1u64
    }
    append_text(output, ");\n")
    // Drop the current contents, including any replacement made by the body.
    while index != 0u64 {
        index -= 1u64
        let part = parts[index]
        if part.needs_managed_copy() {
            emission_drop_managed_part(output, part, f"job->arg{index}")
        }
    }
    append_text(output, "    free(job);\n}\n")
}

func emission_function(var output: [u8], body_ir: IrFunction, entry: SemanticSymbol,
                       prototype: bool) -> Result<unit> {
    let function = body_ir.declaration.parent!
    let source = function.declaring_source.parent!
    let node = function.declaration.first!
    if prototype && function == entry {
        append_text(output, "static const ly_site ly_entry_site = ")
        emission_site(output, source, node)
        append_text(output, ";\n")
    }
    if function.kind is Class {
        // The lifetime helper already emitted the prototype. The first
        // Local is the incoming unnamed receiver, not an empty slot.
        if prototype {
            return Result<unit>.Ok(())
        }
        let root: IrNode = body_ir.body.child!
        let receiver = root.children.first!.output_id
        let id = function.output_id
        append_text(output, f"static ly_unit f{id}(ly_c{id} t{receiver}, ly_site site")
    } else {
        let c_type = emission_storage_type(function.semantic_type!)
        append_text(output, f"static {c_type} f{function.output_id}(")
        var parameter: SemanticSymbol? = function.parameters.first
        while parameter != null {
            let symbol = parameter!
            let parameter_type = emission_storage_type(symbol.semantic_type!)
            if parameter != function.parameters.first {
                append_text(output, ", ")
            }
            if symbol.needs_c_const_pointee() {
                append_text(output, "const ")
            }
            append_text(output, parameter_type)
            // The validated storage definition selects the calling convention.
            let storage: IrNode = symbol.ir_users.first!
            if storage.kind is IrKind.Borrow {
                append_text(output, " *")
            }
            append_text(output, f" t{storage.output_id}")
            parameter = symbol.parameter_function.next
        }
        if function.parameters.first == null {
            append_text(output, "void")
        }
    }
    if prototype {
        append_text(output, ");\n")
    } else {
        append_text(output, ") {\n#if LY_TRACE\n    ly_frame frame = {")
        var quoted_name: [u8] = []
        append_json(quoted_name, function.name.get_name())
        emission_quote(output, quoted_name)
        append_text(output, ", ly_current_frame};\n    ly_current_frame = &frame;\n#endif\n")
        // The prototype names the contract, but checked operation offsets
        // belong to the implementation, possibly in another module.
        emission_body(output, semantic_body_source(function), body_ir)?
        append_text(output, "}\n")
    }
    return Result<unit>.Ok(())
}

// Preserve the pointee qualifier through local aliases as well as formals.
// Aggregate permission follows IR projections, including separately stored payloads.
class SemanticSymbol {
    func needs_c_const_pointee(self) -> bool {
        return (self.acquisition is Acquisition.ConstRef) && !semantic_aggregate(self.semantic_type!.kind)
    }
}

func emission_local(var output: [u8], node: IrNode) {
    if node.result is None || node.kind is SelectField {
        return
    }
    // Only the destructor receiver already has an incoming C declaration.
    if (node.kind is Local && node.symbol.parent == null &&
        node.semantic_type.parent!.kind is Class) {
        return
    }
    let symbol = node.symbol.parent
    if symbol != null && ir_external_parameter(symbol!) {
        return
    }
    if node.kind is IrKind.Borrow && symbol != null && symbol!.needs_c_const_pointee() {
        append_text(output, "const ")
    }
    let c_type = emission_storage_type(node.semantic_type.parent!)
    let pointer = if node.uses_c_pointer() { "*" } else { "" }
    append_text(output, f"{c_type} {pointer}t{node.output_id};\n")
}

// The arena determines declaration scope only. Order is the structured tree;
// parent and next-sibling navigation supply the return path without a work list.
func emission_body(var output: [u8], source: SourceFile, function: IrFunction) -> Result<unit> {
    append_text(output, "/* Body emitted from validated structured IR. */\n")
    var cursor = function.nodes.first
    while cursor != null {
        emission_local(output, cursor!)
        if cursor!.kind is Preserve && !source.sources.parent!.unsafe_mode {
            append_text(output, f"unsigned char t{cursor!.output_id}_saved;\n")
        }
        cursor = cursor!.function.next
    }
    cursor = function.body.child
    while cursor != null {
        let current = cursor!
        emission_instruction(output, source, current)?
        cursor = current.children.first
        if cursor == null {
            cursor = emission_close_regions(output, current)
        }
    }
    return Result<unit>.Ok(())
}

// Close each completed control before visiting its sibling or leaving its parent.
func emission_close_regions(var output: [u8], leaf: IrNode) -> IrNode? {
    var cursor: IrNode? = leaf
    while cursor != null {
        let current = cursor!
        if current.kind is If || current.kind is Scope {
            append_text(output, f"}}\ndone{current.output_id}: ;\n")
        } else if current.kind is While {
            append_text(output, f"goto test{current.output_id};\ndone{current.output_id}: ;\n")
        }
        let sibling = current.parent.next
        if sibling != null {
            return sibling
        }
        cursor = current.parent.parent
    }
    return null
}

// Validation ties the result type to the selected component or variant field.
func emission_payload(var output: [u8], source: SourceFile, node: IrNode,
    subject: IrNode, tag: u64, index: u64) {
    let id = node.output_id
    let payload = node.semantic_type.parent!
    let managed = payload.needs_managed_copy()
    let check_tag = !source.sources.parent!.unsafe_mode
    var site: [u8] = []
    // Even unchecked extraction may need a site for allocation or retention.
    if check_tag || managed {
        emission_site(site, source, node.origin!)
    }
    if node.kind is EnumPayload {
        if check_tag {
            append_text(output, f"if (t{subject.output_id}.tag != {tag}) ly_fail(\"LYR014\", {site}, \"wrong enum variant\");\n")
        }
        append_text(output, f"t{id} = t{subject.output_id}.payload.v{tag}.f{index};\n")
    } else {
        if check_tag {
            append_text(output, f"if (t{subject.output_id}.tag != {tag}) ly_fail(\"LYR014\", {site}, \"wrong union alternative\");\n")
        }
        append_text(output, f"t{id} = t{subject.output_id}.payload.f{index};\n")
    }
    // Preserve copy capacity. Managed elements need recursive normalization
    // or retain/release timing, so leave them on the ordinary copy path.
    if node.can_take_payload && payload.kind is Array && !payload.element.parent!.needs_managed_copy() {
        append_text(output, f"t{id}.capacity = t{id}.length;\n")
        append_text(output, f"t{subject.output_id}.payload.v{tag}.f{index} = (ly_array)")
        append_text(output, "{0};\n")
    } else if managed {
        emission_copy_managed_part(output, payload, f"t{id}", site)
    }
}

func emission_instruction(var output: [u8], source: SourceFile, node: IrNode) -> Result<unit> {
    let kind = node.kind
    let id = node.output_id
    if kind is Region {
        if node.role is Else {
            append_text(output, "} else {\n")
        } else if node.role is Body && node.parent.parent != null {
            let loop: IrNode = node.parent.parent!
            if loop.kind is While {
                append_text(output, f"body{loop.output_id}: ;\n")
            }
        }
    } else if kind is Scope {
        append_text(output, "{\n")
    } else if kind is Leave {
        let target = node.target.parent!
        append_text(output, f"goto done{target.output_id};\n")
    } else if kind is While {
        append_text(output, f"test{id}: ;\n")
    } else if kind is StaticConstant {
        // Only the internal pointer loses its qualifier, never the storage.
        let binding = node.symbol.parent!
        let storage = emission_storage_type(binding.semantic_type!)
        append_text(output, f"t{id} = ({storage} *)&g{binding.output_id};\n")
    } else if kind is Global {
        let binding = node.symbol.parent!
        append_text(output, f"t{id} = &g{binding.output_id};\n")
    } else if kind is Local {
        let symbol = node.symbol.parent
        if symbol == null || ir_external_parameter(symbol!) {
            return Result<unit>.Ok(())
        }
        if node.semantic_type.parent!.kind is Class {
            append_text(output, f"t{id} = 0;\n")
        } else if semantic_owned_contents(node.semantic_type.parent!) {
            let name = emission_storage_type(node.semantic_type.parent!)
            append_text(output, f"t{id} = ({name}){{0}};\n")
        }
    } else if kind is SelectField {
        // The receiver is already saved. Resolve the field at the use.
        return Result<unit>.Ok(())
    } else if kind is NewObject || kind is DestroyObject || kind is ReclaimObject || kind is Ref || kind is Unref || kind is Preserve || kind is Restore || kind is MembershipRetain || kind is MembershipRelease {
        return emission_object(output, source, node)
    } else if kind is NullPointer {
        append_text(output, f"t{id} = NULL;\n")
    } else if kind is NullHandle {
        append_text(output, f"t{id} = 0;\n")
    } else if kind is WrapNullable || kind is UnwrapNullable {
        let saved = node.operands.first!.definition.parent!.output_id
        if kind is UnwrapNullable && !source.sources.parent!.unsafe_mode {
            append_text(output, f"if (!t{saved}) ly_fail(\"LYR013\", ")
            emission_site(output, source, node.origin!)
            append_text(output, ", \"null handle unwrap\");\n")
        }
        append_text(output, f"t{id} = t{saved};\n")
    } else if kind is Constant {
        append_text(output, f"t{id} = ")
        match node.literal {
            None => { append_text(output, "(ly_unit){0}") }
            Floating(value) => {
                let width = node.semantic_type.parent!.kind
                emission_float_literal(output, value, width)
            }
            Boolean(value) => { append_text(output, if value { "true" } else { "false" }) }
            Integer(negative, magnitude) => {
                let number = IntegerConstant { present: true, negative: negative, magnitude: magnitude }
                emission_integer(output, number, node.semantic_type.parent!.kind)
            }
            Bytes(spelling) => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Invalid constant")) }
        }
        append_text(output, ";\n")
    } else if kind is SelectStruct {
        let receiver: IrNode = node.operands.first!.definition.parent!
        let place = emission_place(source, receiver)
        let field = node.symbol.parent!
        let index = field.field_scope.get_index()
        append_text(output, f"t{id} = &({place}).item{index};\n")
    } else if kind is SelectTuple {
        let receiver: IrNode = node.operands.first!.definition.parent!
        let place = emission_place(source, receiver)
        match node.literal {
            Integer(negative, index) => {
                append_text(output, f"t{id} = &({place}).item{index};\n")
            }
            default => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing tuple position")) }
        }
    } else if kind is UnionValue || kind is UnionIs || kind is UnionPayload {
        let item: IrNode = node.operands.first!.definition.parent!
        match node.literal {
            Integer(negative, index) => {
                // IR indexes canonical components from zero. A C holder with
                // tag zero is empty, never the first source alternative.
                let tag = index + 1u64
                if kind is UnionValue {
                    append_text(output, f"t{id}.payload.f{index} = t{item.output_id};\n")
                    append_text(output, f"t{id}.tag = {tag};\n")
                } else if kind is UnionIs {
                    append_text(output, f"t{id} = t{item.output_id}.tag == {tag};\n")
                } else {
                    emission_payload(output, source, node, item, tag, index)
                }
            }
            default => { return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing union position")) }
        }
    } else if kind is EnumPayload {
        let subject: IrNode = node.operands.first!.definition.parent!
        let field = node.symbol.parent!
        let variant = field.field_scope.parent!.class_owner.parent!
        let tag = semantic_variant_tag(variant)
        let index = field.field_scope.get_index()
        emission_payload(output, source, node, subject, tag, index)
    } else if kind is EnumIs {
        let subject: IrNode = node.operands.first!.definition.parent!
        let tag = semantic_variant_tag(node.symbol.parent!)
        append_text(output, f"t{id} = t{subject.output_id}.tag == {tag};\n")
    } else if kind is EnumValue {
        let variant = node.symbol.parent!
        let tag = semantic_variant_tag(variant)
        // Both implicit injection and explicit Err arrive here. The validated
        // Status has one nullable counted handle; null would mean success.
        if (tag == 2 && !source.sources.parent!.unsafe_mode &&
            semantic_result_value(node.semantic_type.parent!) != null) {
            let status: IrNode = node.operands.first!.definition.parent!
            var site: [u8] = []
            emission_site(site, source, node.origin!)
            append_text(output, f"if (!t{status.output_id}.item0) ly_fail(\"LYR015\", {site}, \"Result.Err requires a non-OK status\");\n")
        }
        // Inputs already ran in source order. Initialize the payload before
        // publishing its tag; zero remains the internal empty-holder state.
        var position = 0u64
        for slot in node.operands() {
            let item: IrNode = slot.definition.parent!
            append_text(output, f"t{id}.payload.v{tag}.f{position} = t{item.output_id};\n")
            position += 1u64
        }
        append_text(output, f"t{id}.tag = {tag};\n")
    } else if kind is NewStruct || kind is NewTuple {
        if node.operands.first == null {
            append_text(output, f"t{id}.unused = 0;\n")
        }
        // All component expressions have already executed in source order.
        var index = 0u64
        for slot in node.operands() {
            let item: IrNode = slot.definition.parent!
            append_text(output, f"t{id}.item{index} = t{item.output_id};\n")
            index += 1u64
        }
    } else if kind is Spawn {
        let target = node.symbol.parent!
        if node.operands.first == null {
            append_text(output, "{ static ly_fiber_entry job = { ")
            append_text(output, f"f{target.output_id}")
            append_text(output, ", 1024 * 1024, NULL }; ly_enqueue(&job); }\n")
        } else {
            let code = target.output_id
            append_text(output, "{ ly_site site = ")
            emission_site(output, source, node.origin!)
            append_text(output, f";\n    ly_job{code} *job = malloc(sizeof *job);\n")
            append_text(output, "    if (!job) ly_fail(\"LYR008\", site, \"cannot allocate fiber arguments\");\n")
            append_text(output, f"    job->entry = (ly_fiber_entry){{NULL, 1024 * 1024, ly_invoke{code}}};\n")
            append_text(output, "    job->site = site;\n")
            var index = 0u64
            for slot in node.operands() {
                let argument = slot.definition.parent!
                append_text(output, f"    job->arg{index} = t{argument.output_id};\n")
                index += 1u64
            }
            append_text(output, "    ly_enqueue(&job->entry);\n}\n")
        }
    } else if kind is Call || kind is CallInitializer {
        let target = node.symbol.parent!
        if target.builtin is Cooperate {
            append_text(output, "ly_cooperate(")
            emission_site(output, source, node.origin!)
            append_text(output, f");\n    t{id} = (ly_unit){{0}};\n")
            return Result<unit>.Ok(())
        }
        if target.builtin is MulWideU64 {
            // Argument instructions already ran in source order. Fill the tuple in place.
            let first = node.operands.first!
            let left: IrNode = first.definition.parent!
            let right: IrNode = node.operands.last!.definition.parent!
            append_text(output, f"ly_mul_wide_u64(t{left.output_id}, t{right.output_id}, &t{id}.item0, &t{id}.item1);\n")
            return Result<unit>.Ok(())
        }
        if target.builtin is Equals {
            let left: IrNode = node.operands.first!.definition.parent!
            if semantic_structural(left.semantic_type.parent!.kind) {
                let right: IrNode = node.operands.last!.definition.parent!
                append_text(output, "{ bool equal = true;\n")
                emission_compare(output, left.semantic_type.parent!, emission_place(source, left),
                    emission_place(source, right), 0u64)
                append_text(output, f"t{id} = equal; }}\n")
                return Result<unit>.Ok(())
            }
        }
        let external = semantic_foreign(target)
        let no_value = external && target.semantic_type!.kind is ScalarKind.Unit
        if !no_value {
            append_text(output, f"t{id} = ")
        }
        if target.scope.parent!.type_owner.parent != null {
            emission_primitive(output, source, node, target.builtin)?
            append_text(output, ";\n")
            return Result<unit>.Ok(())
        }
        if target.builtin is None {
            if external {
                append_text(output, target.name.get_name())
                append_text(output, "(")
            } else {
                append_text(output, f"f{target.output_id}(")
            }
            for slot in node.operands() {
                let argument: IrNode = slot.definition.parent!
                if slot != node.operands.first {
                    append_text(output, ", ")
                }
                if external {
                    let place = emission_place(source, argument)
                    if argument.semantic_type.parent!.kind is ScalarKind.Array {
                        append_text(output, f"({place}).data, ({place}).length")
                    } else {
                        append_text(output, place)
                    }
                } else {
                    if argument.kind is Local {
                        output.push(38u8)
                    }
                    append_text(output, f"t{argument.output_id}")
                }
            }
        } else {
            if node.origin == null {
                return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing builtin call site"))
            }
            let argument: IrNode = node.operands.first!.definition.parent!
            if target.builtin is F32Bits || target.builtin is F64Bits {
                let helper = if target.builtin is F32Bits { "ly_f32_bits" } else { "ly_f64_bits" }
                append_text(output, f"{helper}(t{argument.output_id}, ")
            } else if target.builtin is Assert {
                append_text(output, f"ly_assert(t{argument.output_id}, ")
            } else {
                let address = if argument.uses_c_pointer() { "" } else { "&" }
                let newline = if target.builtin is Println { "true" } else { "false" }
                append_text(output, f"ly_print({address}t{argument.output_id}, {newline}, ")
            }
            emission_site(output, source, node.origin!)
        }
        append_text(output, ");\n")
        if no_value {
            append_text(output, f"t{id} = (ly_unit){{0}};\n")
        }
    } else if kind is Unary || kind is Binary || kind is Convert {
        let destination = node.semantic_type.parent!.kind
        let input: IrNode = node.operands.first!.definition.parent!
        if kind is Binary && semantic_structural(input.semantic_type.parent!.kind) {
            let other = node.operands.last!.definition.parent!
            append_text(output, "{ bool equal = true;\n")
            emission_compare(output, input.semantic_type.parent!, emission_place(source, input),
                emission_place(source, other), 0u64)
            let invert = if node.operation is NotEqual { "!" } else { "" }
            append_text(output, f"t{id} = {invert}equal; }}\n")
        } else if (kind is Convert && semantic_float(input.semantic_type.parent!.kind) &&
            semantic_integer_width(destination) != 0u64 && !source.sources.parent!.unsafe_mode) {
            // Check the truncated value, never a rounded integer maximum.
            let width = semantic_integer_width(destination)
            let signed = semantic_signed(destination)
            let power = if signed { width - 1u64 } else { width }
            let lower = if signed { f"-0x1p{power}" } else { "0.0" }
            append_text(output, f"double whole{id} = trunc((double)t{input.output_id});\n")
            append_text(output, f"if (!(whole{id} >= {lower} && whole{id} < 0x1p{power}))\n")
            append_text(output, "        ly_conversion(")
            emission_quote(output, semantic_scalar_name(destination))
            append_text(output, ", ")
            emission_site(output, source, node.origin!)
            append_text(output, f");\nt{id} = whole{id};\n")
        } else {
            append_text(output, f"t{id} = ")
            emission_numeric(output, source, node, node.operation)?
            append_text(output, ";\n")
        }
    } else if (kind is If || kind is Return || kind is Yield || kind is Store ||
        kind is Load || kind is AddressOf || kind is Borrow) {
        // A parameter Borrow already is the incoming pointer.
        if node.operands.first == null {
            return Result<unit>.Ok(())
        }
        let input: IrNode = node.operands.first!.definition.parent!
        let value = input.output_id
        if kind is If {
            append_text(output, f"if (t{value}) {{\n")
        } else if kind is Return {
            append_text(output, f"\n#if LY_TRACE\nly_current_frame = frame.previous;\n#endif\nreturn t{value};\n")
        } else if kind is Yield {
            let region: IrNode = node.parent.parent!
            let owner = region.parent.parent!.output_id
            if region.role is Condition {
                append_text(output, f"if (t{value}) goto body{owner};\ngoto done{owner};\n")
            } else {
                append_text(output, f"t{owner} = t{value};\ngoto done{owner};\n")
            }
        } else if kind is AddressOf || kind is Borrow {
            let selected = emission_place(source, input)
            append_text(output, f"t{id} = &{selected};\n")
        } else {
            let selected = emission_place(source, input)
            if kind is Store {
                // The incoming value is secure. Transfer the old owner without a drop.
                if node.result is Value {
                    append_text(output, f"t{id} = {selected};\n")
                }
                let right = node.operands.last!.definition.parent!.output_id
                append_text(output, f"{selected} = t{right};\n")
            } else {
                append_text(output, f"t{id} = {selected};\n")
            }
        }
    } else {
        return emission_array(output, source, node)
    }
    return Result<unit>.Ok(())
}
