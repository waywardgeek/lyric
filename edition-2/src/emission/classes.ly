package compiler
import "common"

// Only the directory can move in AoS. In SoA keep the index, never a column
// address, across calls. Neither allocator touches spare records to link them.
func emission_class_storage(var output: [u8], object_class: SemanticSymbol,
    compilation: Compilation) {
    let id = object_class.output_id
    let members = object_class.member_scope.child!
    let aos = compilation.class_layout is ClassLayout.Aos
    let debug = compilation.debug_mode
    let preservation = object_class.needs_preservation && !compilation.unsafe_mode
    if aos && debug {
        append_text(output, f"typedef struct ly_c{id}_record *ly_c{id}_pointer;\n")
    }
    if aos {
        append_text(output, f"struct ly_c{id}_record {{\n")
        if object_class.counted_class {
            append_text(output, "    uint64_t refs;\n")
        }
        if preservation {
            append_text(output, "    unsigned char preservation;\n")
        }
        append_text(output, f"    ly_c{id} next;\n")
        if debug {
            append_text(output, "    unsigned char state;\n")
        }
    } else {
        // Free links identify physical slots, even when debug identities are wider.
        append_text(output, f"static ly_array ly_c{id}_next_free;\n")
        if preservation {
            append_text(output, f"static ly_array ly_c{id}_preservation;\n")
        }
        if object_class.counted_class {
            append_text(output, f"static ly_array ly_c{id}_references;\n")
        }
        if debug {
            append_text(output, f"static ly_array ly_c{id}_states;\n")
        }
    }
    for field in members.fields() {
        if aos {
            append_text(output, "    ")
            append_text(output, emission_storage_type(field.semantic_type!))
            append_text(output, f" f{field.output_id};\n")
        } else {
            append_text(output, f"static ly_array ly_f{field.output_id};\n")
        }
    }
    if aos {
        append_text(output, f"}};\nstatic ly_array ly_c{id}_chunks;\n")
    }
    if aos && !debug {
        append_text(output, f"static unsigned ly_c{id}_used = 64;\n")
    } else {
        append_text(output, f"static uint64_t ly_c{id}_used = 1;\n")
    }
    append_text(output, f"static ly_c{id} ly_c{id}_free;\n")
    if debug {
        emission_identity(output, id, aos)
    }
    append_text(output, f"static ly_c{id} ly_c{id}_new(ly_site site) {{\n")
    append_text(output, f"    ly_c{id} value = ly_c{id}_free;\n")
    if aos && debug {
        append_text(output, f"    if (value) {{\n        ly_c{id}_free = ly_c{id}_at(value)->next;\n    }} else {{\n")
        append_text(output, f"        value = ly_c{id}_used++;\n")
        append_text(output, f"        if ((value - 1) % 64 == 0) {{\n")
        append_text(output, f"            ly_array *chunks = &ly_c{id}_chunks;\n")
        append_text(output, f"            ly_class_reserve(chunks, chunks->length + 1, sizeof(ly_c{id}_pointer), site);\n")
        append_text(output, f"            ly_c{id}_pointer chunk = ly_array_new(64, sizeof(*chunk), site).data;\n")
        append_text(output, f"            ((ly_c{id}_pointer *)chunks->data)[chunks->length++] = chunk;\n        }}\n    }}\n")
        append_text(output, f"    *ly_c{id}_at(value) = (struct ly_c{id}_record){{.next = 0")
    } else if aos {
        append_text(output, f"    if (value) {{\n        ly_c{id}_free = value->next;\n    }} else {{\n")
        append_text(output, f"        ly_array *chunks = &ly_c{id}_chunks;\n")
        append_text(output, f"        if (ly_c{id}_used == 64) {{\n")
        append_text(output, f"            ly_class_reserve(chunks, chunks->length + 1, sizeof(ly_c{id}), site);\n")
        append_text(output, f"            ly_c{id} chunk = ly_array_new(64, sizeof(*chunk), site).data;\n")
        append_text(output, f"            ((ly_c{id} *)chunks->data)[chunks->length++] = chunk;\n")
        append_text(output, f"            ly_c{id}_used = 0;\n        }}\n")
        append_text(output, f"        value = ((ly_c{id} *)chunks->data)[chunks->length - 1] + ly_c{id}_used++;\n    }}\n")
        append_text(output, f"    *value = (struct ly_c{id}_record){{.next = 0")
    } else {
        append_text(output, f"    if (value) {{\n        ly_c{id}_free = ((uint32_t *)ly_c{id}_next_free.data)[value];\n    }} else {{\n")
        append_text(output, f"        uint64_t index = ly_c{id}_used;\n")
        append_text(output, "        if (index > UINT32_MAX) ly_fail(\"LYR007\", site, \"class allocation size overflow\");\n")
        append_text(output, f"    ly_class_reserve(&ly_c{id}_next_free, index + 1, sizeof(uint32_t), site);\n")
        if object_class.counted_class {
            append_text(output, f"    ly_class_reserve(&ly_c{id}_references, index + 1, sizeof(uint64_t), site);\n")
        }
        if debug {
            append_text(output, f"    ly_class_reserve(&ly_c{id}_states, index + 1, sizeof(unsigned char), site);\n")
        }
        if preservation {
            append_text(output, f"    ly_class_reserve(&ly_c{id}_preservation, index + 1, sizeof(unsigned char), site);\n")
        }
        emission_columns(output, members, true)
        append_text(output, f"        value = (uint32_t)index;\n        ++ly_c{id}_used;\n    }}\n")
        emission_columns(output, members, false)
        if preservation {
            append_text(output, f"    ((unsigned char *)ly_c{id}_preservation.data)[value] = 0;\n")
        }
        if object_class.counted_class {
            append_text(output, f"    ((uint64_t *)ly_c{id}_references.data)[value] = 1;\n")
        }
        if debug {
            append_text(output, f"    ((unsigned char *)ly_c{id}_states.data)[value] = 1;\n")
        }
    }
    if aos {
        if debug {
            append_text(output, ", .state = 1")
        }
        if object_class.counted_class {
            append_text(output, ", .refs = 1")
        }
        append_text(output, "};\n")
    }
    if debug {
        append_text(output, f"    ly_array *history = &ly_c{id}_identities;\n")
        append_text(output, "    uint64_t handle = history->length + 1;\n")
        append_text(output, "    ly_class_reserve(history, handle, sizeof(uint64_t), site);\n")
        append_text(output, "    ((uint64_t *)history->data)[history->length++] = value;\n    return handle;\n}\n")
    } else {
        append_text(output, "    return value;\n}\n")
    }
}

// Zero is both the null handle and the tombstone. A history entry occupies
// eight bytes, so allocation size checks fail long before length can wrap.
func emission_identity(var output: [u8], id: u64, aos: bool) {
    append_text(output, f"static ly_array ly_c{id}_identities;\n")
    if aos {
        append_text(output, f"static ly_c{id}_pointer ly_c{id}_at(uint64_t value) {{\n")
        append_text(output, f"    ly_c{id}_pointer *chunks = ly_c{id}_chunks.data;\n")
        append_text(output, "    return chunks[(value - 1) / 64] + (value - 1) % 64;\n}\n")
    }
    let state = if aos { f"ly_c{id}_at(value)->state" } else { f"((unsigned char *)ly_c{id}_states.data)[value]" }
    append_text(output, f"static uint64_t ly_c{id}_resolve(uint64_t handle, ly_site site, const char *error) {{\n")
    append_text(output, f"    ly_array history = ly_c{id}_identities;\n")
    append_text(output, "    if (!handle || handle > history.length) ly_fail(\"LYR009\", site, error);\n")
    append_text(output, "    uint64_t value = ((uint64_t *)history.data)[handle - 1];\n")
    append_text(output, f"    if (!value || value >= ly_c{id}_used) ly_fail(\"LYR009\", site, error);\n")
    append_text(output, f"    unsigned char state = {state};\n")
    append_text(output, "    if (state != 1 && state != 2) ly_fail(\"LYR009\", site, error);\n    return value;\n}\n")
}

// New indices need capacity; both new and recycled slots need clean storage.
func emission_columns(var output: [u8], members: SemanticScope, reserve: bool) {
    for field in members.fields() {
        let name = emission_storage_type(field.semantic_type!)
        let id = field.output_id
        if reserve {
            append_text(output, f"        ly_class_reserve(&ly_f{id}, index + 1, sizeof({name}), site);\n")
        } else {
            append_text(output, f"    (({name} *)ly_f{id}.data)[value] = ({name}){{0}};\n")
        }
    }
}

// Only a saved handle crosses the call to the IR destruction body. Spell the
// metadata selection again on reclamation: a hook can grow its own class.
func emission_class_lifetime(var output: [u8], owner: SemanticSymbol, compilation: Compilation) {
    if owner.permanent_class {
        return
    }
    let id = owner.output_id
    let debug = compilation.debug_mode
    let aos = compilation.class_layout is Aos
    let preservation = owner.needs_preservation && !compilation.unsafe_mode
    let physical = if debug { "position" } else { "value" }
    let record = if debug { f"ly_c{id}_at(position)" } else { "value" }
    // Emit lvalues, never addresses cached across a hook that may grow a column.
    let count_slot = if aos { f"{record}->refs" } else { f"((uint64_t *)ly_c{id}_references.data)[{physical}]" }
    let state = if aos { f"{record}->state" } else { f"((unsigned char *)ly_c{id}_states.data)[{physical}]" }
    let link = if aos { f"{record}->next" } else { f"((uint32_t *)ly_c{id}_next_free.data)[{physical}]" }
    let protection = if aos { f"{record}->preservation" } else { f"((unsigned char *)ly_c{id}_preservation.data)[{physical}]" }
    // Each invocation saves a byte, not a pointer into relocatable metadata.
    // Re-resolve the captured identity on restoration after arbitrary calls.
    if preservation {
        append_text(output, f"static unsigned char ly_c{id}_preserve(ly_c{id} value, ly_site site) {{\n")
        if debug {
            append_text(output, f"    uint64_t position = ly_c{id}_resolve(value, site, \"invalid preservation\");\n")
        }
        append_text(output, f"    unsigned char saved = {protection};\n")
        append_text(output, "    if (saved == 2) ly_fail(\"LYR016\", site, \"cannot preserve a destroying object\");\n")
        append_text(output, f"    {protection} = 1;\n    return saved;\n}}\n")
        append_text(output, f"static void ly_c{id}_restore(ly_c{id} value, unsigned char saved, ly_site site) {{\n")
        if debug {
            append_text(output, f"    uint64_t position = ly_c{id}_resolve(value, site, \"invalid preservation restore\");\n")
        }
        append_text(output, f"    {protection} = saved;\n}}\n")
    }
    append_text(output, f"static ly_unit f{id}(ly_c{id}, ly_site);\n")
    if debug || !owner.counted_class {
        append_text(output, f"static ly_unit ly_c{id}_destroy(ly_c{id} value, ly_site site) {{\n")
        if debug {
            append_text(output, f"    uint64_t position = ly_c{id}_resolve(value, site, \"invalid object destruction\");\n")
            append_text(output, f"    if ({state} != 1) ly_fail(\"LYR009\", site, \"invalid object destruction\");\n")
            append_text(output, f"    {state} = 2;\n")
        }
        if preservation {
            append_text(output, f"    if ({protection} == 1) ly_fail(\"LYR016\", site, \"cannot destroy a preserved object\");\n")
            append_text(output, f"    {protection} = 2;\n")
        }
        append_text(output, f"    return f{id}(value, site);\n}}\n")
    }
    if owner.counted_class {
        append_text(output, f"static ly_c{id} ly_c{id}_retain(ly_c{id} value, ly_site site) {{\n")
        if debug {
            append_text(output, f"    uint64_t position = ly_c{id}_resolve(value, site, \"invalid object retain\");\n")
            append_text(output, f"    if (!{count_slot}) ly_fail(\"LYR009\", site, \"empty object reference count\");\n")
        }
        append_text(output, f"#if LY_SAFE\n    if ({count_slot} == UINT64_MAX) {{\n")
        append_text(output, "        ly_fail(\"LYR012\", site, \"object reference count overflow\");\n    }\n#endif\n")
        append_text(output, f"    ++{count_slot};\n    return value;\n}}\n")
        // Both paths empty the holder and tolerate null. Only a potentially
        // final release dispatches destruction. Debug checks the static proof.
        var prologue: [u8] = []
        append_text(prologue, f"    ly_c{id} value = *holder;\n    *holder = 0;\n    if (!value) return;\n")
        if debug {
            append_text(prologue, f"    uint64_t position = ly_c{id}_resolve(value, site, \"invalid object release\");\n")
            append_text(prologue, f"    if (!{count_slot}) ly_fail(\"LYR009\", site, \"empty object reference count\");\n")
        }
        append_text(output, f"static inline void ly_c{id}_decrement(ly_c{id} *holder, ly_site site) {{\n")
        append_text(output, prologue)
        if debug {
            append_text(output, f"    if ({count_slot} == 1) ly_fail(\"LYR009\", site, \"missing surviving owner\");\n")
        }
        append_text(output, f"    --{count_slot};\n}}\n")
        append_text(output, f"static void ly_c{id}_release(ly_c{id} *holder, ly_site site) {{\n")
        append_text(output, prologue)
        append_text(output, f"    if (--{count_slot}) return;\n")
        // A temporary retain during teardown balances against the hold, not zero.
        append_text(output, f"    {count_slot} = 1;\n")
        if debug {
            append_text(output, f"    (void)ly_c{id}_destroy(value, site);\n}}\n")
        } else {
            append_text(output, f"    (void)f{id}(value, site);\n}}\n")
        }
        let nominal: SemanticType = owner.nominal_type.parent!
        if semantic_has_array(nominal) {
            emission_managed_arrays(output, nominal)
        }
    }
    append_text(output, f"static void ly_c{id}_reclaim(ly_c{id} value, ly_site site) {{\n")
    if debug {
        append_text(output, f"    uint64_t position = ly_c{id}_resolve(value, site, \"invalid object reclamation\");\n")
        append_text(output, f"    if ({state} != 2) ly_fail(\"LYR009\", site, \"invalid object reclamation\");\n")
        if owner.counted_class {
            append_text(output, f"    if ({count_slot} != 1) ly_fail(\"LYR009\", site, \"unbalanced destruction references\");\n")
        }
        append_text(output, f"    {state} = 0;\n")
        append_text(output, f"    ((uint64_t *)ly_c{id}_identities.data)[value - 1] = 0;\n")
    }
    append_text(output, f"    {link} = ly_c{id}_free;\n    ly_c{id}_free = {physical};\n}}\n")
}

func emission_managed_arrays(var output: [u8], leaf: SemanticType) {
    let name = emission_storage_type(leaf)
    let acquire = if leaf.kind is Class { "retain" } else { "copy" }
    let discard = if leaf.kind is Class { "release" } else { "drop" }
    // A full drop is resize to zero. Hide the removed suffix before any hook.
    let policy = if leaf.kind is Class { "bool nullable, " } else { "" }
    let forward = if leaf.kind is Class { "nullable, " } else { "" }
    let guard = if leaf.kind is Class { "nullable && !value ? 0 : " } else { "" }
    append_text(output, f"static ly_array {name}_array_copy(ly_array source, unsigned depth, {policy}ly_site site) {{\n")
    append_text(output, f"    size_t stride = depth > 1 ? sizeof(ly_array) : sizeof({name});\n")
    append_text(output, f"    ly_array result = ly_array_new(source.length, stride, site);\n")
    append_text(output, f"    for (uint64_t i = 0; i < source.length; ++i) {{\n")
    append_text(output, f"        if (depth > 1) {{\n")
    append_text(output, f"            ly_array child = ((ly_array *)source.data)[i];\n")
    append_text(output, f"            ((ly_array *)result.data)[i] = {name}_array_copy(child, depth - 1, {forward}site);\n")
    append_text(output, f"        }} else {{\n")
    append_text(output, f"            {name} value = (({name} *)source.data)[i];\n")
    append_text(output, f"            (({name} *)result.data)[i] = {guard}{name}_{acquire}(value, site);\n")
    append_text(output, f"        }}\n")
    append_text(output, f"        ++result.length;\n")
    append_text(output, f"    }}\n")
    append_text(output, f"    return result;\n")
    append_text(output, f"}}\n")
    append_text(output, f"static void {name}_array_resize(ly_array *array, uint64_t length,\n")
    append_text(output, f"    unsigned depth, bool truncate_only, ly_site site) {{\n")
    append_text(output, f"    if (length > array->length) {{\n")
    append_text(output, f"        ly_array_resize(array, length, depth, sizeof({name}), truncate_only, site);\n")
    append_text(output, f"        return;\n")
    append_text(output, f"    }}\n")
    // A final hook can reserve the live array through a relationship. Move
    // the suffix out of its reach before any releases. Spare slots no longer
    // own their bytes. A full disposal already owns the detached allocation.
    append_text(output, f"    ly_array old = *array;\n")
    append_text(output, f"    if (length == 0 && !truncate_only) {{\n")
    append_text(output, f"        *array = (ly_array){{0}};\n")
    append_text(output, f"    }} else {{\n")
    let callbacks = semantic_drop_calls_user(leaf)
    if callbacks {
        append_text(output, f"        if (length == old.length) {{\n")
        append_text(output, f"            return;\n")
        append_text(output, f"        }}\n")
        append_text(output, f"        size_t stride = depth > 1 ? sizeof(ly_array) : sizeof({name});\n")
        append_text(output, f"        uint64_t removed = old.length - length;\n")
        append_text(output, f"        old = ly_array_new(removed, stride, site);\n")
        append_text(output, f"        memcpy(old.data, (unsigned char *)array->data + length * stride, removed * stride);\n")
        append_text(output, f"        old.length = removed;\n")
    }
    append_text(output, f"        array->length = length;\n")
    append_text(output, f"    }}\n")
    if callbacks {
        append_text(output, f"    while (old.length != 0) {{\n")
    } else {
        append_text(output, f"    while (old.length > length) {{\n")
    }
    append_text(output, f"        uint64_t i = --old.length;\n")
    append_text(output, f"        if (depth > 1) {{\n")
    append_text(output, f"            {name}_array_resize(&((ly_array *)old.data)[i], 0, depth - 1, false, site);\n")
    append_text(output, f"        }} else {{\n")
    append_text(output, f"            {name}_{discard}(&(({name} *)old.data)[i], site);\n")
    append_text(output, f"        }}\n")
    append_text(output, f"    }}\n")
    if callbacks {
        append_text(output, f"    free(old.data);\n")
    } else {
        append_text(output, f"    if (length == 0 && !truncate_only) {{\n")
        append_text(output, f"        free(old.data);\n")
        append_text(output, f"    }}\n")
    }
    append_text(output, f"}}\n")
}

// A field Place has no C temporary. Only its receiver was evaluated earlier.
func emission_place(source: SourceFile, node: IrNode) -> [u8] {
    let id = node.output_id
    if node.kind is SelectField {
        let receiver: IrNode = node.operands.first!.definition.parent!
        let field = node.symbol.parent!.output_id
        let compilation = source.sources.parent!
        let aos = compilation.class_layout is Aos
        var place = f"t{receiver.output_id}"
        if compilation.debug_mode {
            let owner = receiver.semantic_type.parent!.class_symbol.child!.output_id
            var site: [u8] = []
            if node.origin != null {
                emission_site(site, source, node.origin!)
            } else {
                append_text(site, "site")
            }
            place = f"ly_c{owner}_resolve({place}, {site}, \"invalid object access\")"
            if aos {
                place = f"ly_c{owner}_at({place})"
            }
        }
        if aos {
            return f"{place}->f{field}"
        }
        let c_type = emission_storage_type(node.semantic_type.parent!)
        return f"(({c_type} *)ly_f{field}.data)[{place}]"
    }
    if emission_pointer(node) {
        return f"(*t{id})"
    }
    return f"t{id}"
}

func emission_object(var output: [u8], source: SourceFile, node: IrNode) -> Result<unit> {
    let kind = node.kind
    let id = node.output_id
    if kind is ReclaimObject {
        let owner = node.symbol.parent!.output_id
        let slot = node.operands.first!.definition.parent!.output_id
        append_text(output, f"ly_c{owner}_reclaim(t{slot}, site);\n")
        return Result<unit>.Ok(())
    }
    if node.origin == null {
        return Result<unit>.Err(Status.error(StatusCode.Internal, "Missing object operation site"))
    }
    if kind is NewObject {
        let owner = node.symbol.parent!.output_id
        append_text(output, f"t{id} = ly_c{owner}_new(")
    } else {
        let input: IrNode = node.operands.first!.definition.parent!
        let t = input.semantic_type.parent!
        let nominal = if t.kind is Nullable { t.element.parent! } else { t }
        let owner = nominal.class_symbol.child!.output_id
        let place = emission_place(source, input)
        if kind is Preserve || kind is Restore {
            if kind is Preserve {
                append_text(output, f"t{id} = {place};\n")
            }
            if !source.sources.parent!.unsafe_mode {
                if kind is Preserve {
                    append_text(output, f"t{id}_saved = ly_c{owner}_preserve(t{id}, ")
                } else {
                    append_text(output, f"ly_c{owner}_restore({place}, t{input.output_id}_saved, ")
                }
                emission_site(output, source, node.origin!)
                append_text(output, ");\n")
            }
            return Result<unit>.Ok(())
        } else if kind is DestroyObject {
            append_text(output, f"t{id} = ly_c{owner}_destroy({place}, ")
        } else if kind is MembershipRetain {
            append_text(output, f"ly_c{owner}_retain({place}, ")
        } else if kind is MembershipRelease {
            // Release empties its argument. The parameter is only borrowed.
            append_text(output, f"ly_c{owner} membership{id} = {place};\n")
            append_text(output, f"ly_c{owner}_release(&membership{id}, ")
        } else if node.elide_count {
            if kind is Ref {
                append_text(output, f"t{id} = {place};\n")
            } else if !(input.kind is SelectField) {
                append_text(output, f"{place} = 0;\n")
            }
            return Result<unit>.Ok(())
        } else if kind is Ref {
            if t.kind is Nullable {
                append_text(output, f"t{id} = {place};\nif (t{id}) ly_c{owner}_retain(t{id}, ")
            } else {
                append_text(output, f"t{id} = ly_c{owner}_retain({place}, ")
            }
        } else {
            if node.nonfinal_release {
                append_text(output, f"ly_c{owner}_decrement(&{place}, ")
            } else {
                append_text(output, f"ly_c{owner}_release(&{place}, ")
            }
        }
    }
    emission_site(output, source, node.origin!)
    append_text(output, ");\n")
    return Result<unit>.Ok(())
}
