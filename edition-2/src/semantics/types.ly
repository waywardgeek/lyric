package compiler
import "common"

func CanonicalTypes.CanonicalTypes(self) {}

func semantic_type_key(kind: ScalarKind) -> TypeKey {
    return TypeKey{tag: semantic_type_tag(kind), element: null, nominal: null, parts: []}
}

func semantic_type_tag(kind: ScalarKind) -> u64 {
    match kind {
        ScalarKind.Unit => { return 0u64 }
        ScalarKind.Bool => { return 1u64 }
        ScalarKind.I8 => { return 2u64 }
        ScalarKind.I16 => { return 3u64 }
        ScalarKind.I32 => { return 4u64 }
        ScalarKind.I64 => { return 5u64 }
        ScalarKind.U8 => { return 6u64 }
        ScalarKind.U16 => { return 7u64 }
        ScalarKind.U32 => { return 8u64 }
        ScalarKind.U64 => { return 9u64 }
        ScalarKind.F32 => { return 10u64 }
        ScalarKind.F64 => { return 11u64 }
        ScalarKind.Array => { return 12u64 }
        ScalarKind.Class => { return 13u64 }
        ScalarKind.Tuple => { return 14u64 }
        ScalarKind.Struct => { return 15u64 }
        ScalarKind.Nullable => { return 16u64 }
        ScalarKind.Enum => { return 17u64 }
        ScalarKind.Union => { return 18u64 }
        ScalarKind.Opaque => { return 19u64 }
        ScalarKind.NativePointer => { return 20u64 }
    }
}

pub func TypeKey.get_hash(self) -> u64 {
    if self.nominal != null {
        return self.nominal!.nominal_name!.get_hash() !* 31u64 !+ self.tag
    }
    if self.element != null {
        return self.element!.get_hash() !* 31u64 !+ self.tag
    }
    var hash = self.tag
    if self.tag == semantic_type_tag(ScalarKind.Union) {
        // Sum mixed hashes so permutations share a bucket, not necessarily an identity.
        for part in self.parts {
            let mixed = part.get_hash() !* 11400714819323198485u64
            hash = hash !+ (mixed ^ (mixed >> 32u64))
        }
        return hash
    }
    for part in self.parts {
        hash = hash !* 31u64 !+ part.get_hash()
    }
    return hash
}
pub func SemanticType.get_hash(self) -> u64 {
    return self.hash_value
}
pub func SemanticType.key_equals(self, key: TypeKey) -> bool {
    if (semantic_type_tag(self.kind) != key.tag || self.element.get_parent() != key.element ||
        self.components.get_length() != len(key.parts)) {
        return false
    }
    if self.nominal_name != null {
        return key.nominal == self
    }
    if self.kind is ScalarKind.Union {
        // Consume each stored alternative once. Equal lengths alone would
        // not distinguish a duplicate from a missing alternative.
        var position = 0u64
        while position < len(key.parts) {
            self.components.get_at(position).target.get_parent()!.union_member = true
            position += 1u64
        }
        var equal = key.nominal == null
        for part in key.parts {
            if !part.union_member {
                equal = false
            }
            part.union_member = false
        }
        if !equal {
            while position > 0u64 {
                position -= 1u64
                self.components.get_at(position).target.get_parent()!.union_member = false
            }
        }
        return equal
    }
    var index = 0u64
    for part in key.parts {
        let position = self.components.get_at(index)
        if position.target.get_parent() != part {
            return false
        }
        index += 1u64
    }
    return key.nominal == null
}

func SemanticType.SemanticType(self, table: CanonicalTypes, kind: ScalarKind,
    key: TypeKey, nominal_name: Sym?) {
    self.kind = kind
    self.layout_active = false
    self.union_member = false
    self.audit_union = false
    self.output_managed = false
    self.nominal_name = nominal_name
    // Initialize every field before exposing self in the nominal lookup key.
    if nominal_name != null {
        self.hash_value = nominal_name!.get_hash() !* 31u64 !+ key.tag
        key.nominal = self
    } else {
        self.hash_value = key.get_hash()
    }
    let element = key.element
    if element != null {
        element!.wrappers.prepend(self)
    }
    for part in key.parts {
        SemanticTypeComponent(self, part)
    }
    // The factory has checked the complete key before allocating permanence.
    // Required mutation must remain outside assertions, including unsafe builds.
    let inserted = table.entries.try_insert(self, key)
    assert(inserted)
}

func canonical_type(table: CanonicalTypes, kind: ScalarKind) -> SemanticType {
    assert(!(kind is ScalarKind.Nullable) && !(kind is ScalarKind.Array) && !(kind is ScalarKind.Class) &&
        !(kind is ScalarKind.Struct) && !(kind is ScalarKind.Tuple) && !(kind is ScalarKind.Enum) &&
        !(kind is ScalarKind.Union) && !(kind is ScalarKind.Opaque) && !(kind is ScalarKind.NativePointer))
    let key = semantic_type_key(kind)
    let existing = table.entries.get(key)
    if existing != null {
        return existing!
    }
    return SemanticType(table, kind, key, null)
}

func canonical_pointer(analysis: SemanticAnalysis, element: SemanticType) -> SemanticType? {
    // Identity is permanent. Authority to use a nominal pointee comes from
    // its current declaration, even when a wrapper is already interned.
    let program = analysis.compilation.get_parent()
    if program == null || program!.types.get_parent() != element.table.get_parent() {
        return null
    }
    if element.kind is ScalarKind.Opaque || element.kind is ScalarKind.Struct {
        let declaration = element.class_symbol.get_child()
        if declaration == null {
            return null
        }
        let scope = declaration!.scope.get_parent()
        if scope == null || scope!.analysis.get_parent() != analysis {
            return null
        }
    } else if !semantic_numeric_scalar(element.kind) {
        return null
    }
    // Field compatibility is checked after all forward declarations bind.
    return semantic_wrapper(element, ScalarKind.NativePointer)
}

func canonical_array(element: SemanticType) -> SemanticType {
    return semantic_wrapper(element, ScalarKind.Array)
}

func semantic_has_array(element: SemanticType) -> bool {
    var current = element.wrappers.get_first()
    while current != null {
        if current!.kind is ScalarKind.Nullable && current!.wrappers.get_first() != null {
            // Only arrays can wrap an already nullable class.
            return true
        }
        if current!.kind is ScalarKind.Array {
            return true
        }
        current = current!.element.get_next()
    }
    return false
}

func semantic_wrapper(element: SemanticType, kind: ScalarKind) -> SemanticType {
    assert(kind is ScalarKind.Array || kind is ScalarKind.NativePointer || (kind is ScalarKind.Nullable && element.kind is ScalarKind.Class))
    let table = element.table.get_parent()!
    var key = semantic_type_key(kind)
    key.element = element
    let existing = table.entries.get(key)
    if existing != null {
        return existing!
    }
    return SemanticType(table, kind, key, null)
}

func SemanticTypeComponent.SemanticTypeComponent(self, container: SemanticType,
    target: SemanticType) {
    container.components.append(self)
    target.component_uses.prepend(self)
}

func canonical_union(table: CanonicalTypes, key: TypeKey) -> SemanticType? {
    if (key.tag != semantic_type_tag(ScalarKind.Union) || key.element != null ||
        key.nominal != null || len(key.parts) == 0u64) {
        return null
    }
    for part in key.parts {
        if part.table.get_parent() != table {
            return null
        }
    }
    // Child unions are already flat. Finish all fallible reads before
    // marking, and clear every mark before the index compares any key.
    var flat = semantic_type_key(ScalarKind.Union)
    for part in key.parts {
        if part.kind is ScalarKind.Union {
            var index = 0u64
            while index < part.components.get_length() {
                let leaf = part.components.get_at(index).target.get_parent()!
                if !leaf.union_member {
                    leaf.union_member = true
                    flat.parts.push(leaf)
                }
                index += 1u64
            }
        } else if !part.union_member {
            part.union_member = true
            flat.parts.push(part)
        }
    }
    for member in flat.parts {
        member.union_member = false
    }
    if len(flat.parts) == 1u64 {
        return flat.parts[0]
    }
    let existing = table.entries.get(flat)
    if existing != null {
        return existing
    }
    return SemanticType(table, ScalarKind.Union, flat, null)
}

func canonical_tuple(table: CanonicalTypes, key: TypeKey) -> SemanticType? {
    if (key.tag != semantic_type_tag(ScalarKind.Tuple) || key.element != null ||
        key.nominal != null || len(key.parts) == 0u64) {
        return null
    }
    for part in key.parts {
        if part.table.get_parent() != table {
            return null
        }
    }
    let existing = table.entries.get(key)
    if existing != null {
        return existing
    }
    return SemanticType(table, ScalarKind.Tuple, key, null)
}

func canonical_nominal(table: CanonicalTypes, declaration: SyntaxNode,
    name: Sym) -> SemanticType {
    let existing = declaration.nominal_type
    if existing != null {
        return existing!
    }
    // A declaration is the uniqueness check: different declarations with the
    // same spelling deliberately allocate distinct permanent identities.
    let kind = if declaration.kind is SyntaxKind.Opaque {
        ScalarKind.Opaque
    } else if declaration.kind is SyntaxKind.Struct {
        ScalarKind.Struct
    } else if declaration.kind is SyntaxKind.Enum {
        ScalarKind.Enum
    } else {
        ScalarKind.Class
    }
    let key = semantic_type_key(kind)
    let created = SemanticType(table, kind, key, name)
    declaration.nominal_type = created
    return created
}

func SemanticFact.SemanticFact(self, semantic_type: SemanticType,
    category: ValueCategory, integer: IntegerConstant) {
    self.semantic_type = semantic_type
    self.category = category
    self.integer = copy integer
    self.floating = 0.0
    self.floating_known = false
    self.boolean_pattern = false
    self.read_only_storage = false
    self.array_operation = ArrayOperation.None
    self.object_operation = ObjectOperation.None
    self.selected_arm = 0u32
}

func semantic_array_leaf(t: SemanticType) -> SemanticType {
    var leaf = t
    while leaf.kind is Array {
        leaf = leaf.element.get_parent()!
    }
    return leaf
}

enum ContentQuery { Owned; Ordinary; Counted; Releases; CallsUser; MissingDefault; NonNative; NonStatic; DisplayFloat }

// Layout has already rejected inline cycles. Check every distinct field
// type, including unit placeholders for prohibited stored references.
func semantic_native_value(t: SemanticType) -> bool {
    if t.kind is NativePointer {
        return true
    }
    if t.kind is Struct {
        return !semantic_contents(t, ContentQuery.NonNative, null, [])
    }
    return semantic_numeric_scalar(t.kind)
}

// A tuple lacks a default if any inline component lacks one. Walk distinct
// canonical types, not every path through repeated pairs like (a, a).
func semantic_has_default(t: SemanticType) -> bool {
    return !semantic_contents(t, ContentQuery.MissingDefault, null, [])
}

// A descriptor owns its backing but defaults to empty. Only the handle
// queries follow elements, which may lead back to an earlier queue entry.
func semantic_contents(t: SemanticType, query: ContentQuery, affected: SemanticSymbol?,
    classes: [SemanticSymbol]) -> bool {
    if !(t.kind is Class || t.kind is Nullable || t.kind is Enum || t.kind is Union) && !semantic_aggregate(t.kind) {
        return query is NonStatic && !semantic_numeric_scalar(t.kind) && !(t.kind is Bool)
    }
    let table = t.table.get_parent()!
    var cursor = 0u64
    var found = false
    table.query_types.append(t)
    while cursor < table.query_types.get_length() && !found {
        let current = table.query_types.get_at(cursor)
        cursor += 1u64
        if query is NonStatic && !semantic_aggregate(current.kind) {
            found = !semantic_numeric_scalar(current.kind) && !(current.kind is Bool)
        } else if query is DisplayFloat && semantic_float(current.kind) {
            found = true
        } else if query is DisplayFloat && (current.kind is Class || current.kind is Nullable) {
            // Only expand the receiver. A nested handle prints its type or null,
            // never the contents of the linked object.
            if current == t && current.kind is Class {
                let owner = current.class_symbol.get_child()!
                for field in owner.member_scope.get_child()!.fields() {
                    let part = field.semantic_type!
                    if part.query_table.get_parent() == null {
                        table.query_types.append(part)
                    }
                }
            }
        } else if query is NonNative && !(current.kind is Struct) {
            found = !semantic_numeric_scalar(current.kind)
        } else if query is NonNative && semantic_part_count(current) == 0u64 {
            found = true
        } else if query is MissingDefault && (current.kind is Class || current.kind is Union) {
            found = true
        } else if current.kind is Array || current.kind is Nullable {
            // Both default to empty. Only arrays own backing storage;
            // a present nullable handle follows its class ownership policy.
            if query is Owned && current.kind is Array {
                found = true
            } else if !(query is MissingDefault) {
                let element = current.element.get_parent()!
                if element.query_table.get_parent() == null {
                    table.query_types.append(element)
                }
            }
        } else if current.kind is Enum {
            // Only the first variant supplies an inert default. Ownership and
            // lifetime queries must still account for all possible variants.
            var selected_default = false
            let owner = current.class_symbol.get_child()!
            var variant = owner.declaration.get_first()!.children.get_first()
            while variant != null && !selected_default {
                let syntax: SyntaxNode = variant!
                if syntax.kind is SyntaxKind.Variant {
                    selected_default = query is MissingDefault
                    let fields = syntax.declared_symbol.get_parent()!.member_scope.get_child()!
                    var position = 0u64
                    while position < fields.fields.get_length() {
                        let part = fields.fields.get_at(position).semantic_type!
                        if part.query_table.get_parent() == null {
                            table.query_types.append(part)
                        }
                        position += 1u64
                    }
                }
                variant = syntax.parent.get_next()
            }
        } else if current.kind is Class {
            let owner: SemanticSymbol = current.class_symbol.get_child()!
            if query is Ordinary {
                found = !owner.counted_class && (affected == null || affected == owner)
            } else if query is CallsUser {
                // Follow generated destruction, not every class reachable by a link.
                if owner.counted_class {
                    found = owner.finalizer.get_child() != null
                    var role = owner.roles.get_first()
                    while role != null && !found {
                        let endpoint = role!
                        found = semantic_fragment(endpoint) != null
                        role = endpoint.concrete.get_next()
                    }
                    let members = owner.member_scope.get_child()!
                    var position = 0u64
                    while position < members.fields.get_length() && !found {
                        let field = members.fields.get_at(position)
                        let part = field.semantic_type!
                        if !semantic_managed_handle(field) && part.query_table.get_parent() == null {
                            table.query_types.append(part)
                        }
                        position += 1u64
                    }
                }
            } else if query is Releases {
                if owner.counted_class {
                    classes.push(owner)
                }
            } else {
                found = owner.counted_class
            }
        } else {
            var index = 0u64
            while index < semantic_part_count(current) {
                let part = semantic_part(current, index)
                if part.query_table.get_parent() == null {
                    table.query_types.append(part)
                }
                index += 1u64
            }
        }
    }
    while table.query_types.get_length() != 0u64 {
        let last = table.query_types.get_length() - 1u64
        table.query_types.remove(table.query_types.get_at(last))
    }
    return found
}

func semantic_ordinary_handle(t: SemanticType, affected: SemanticSymbol?) -> bool {
    return semantic_contents(t, ContentQuery.Ordinary, affected, [])
}

func semantic_owned_contents(t: SemanticType) -> bool {
    return semantic_contents(t, ContentQuery.Owned, null, [])
}

func semantic_drop_calls_user(t: SemanticType) -> bool {
    return semantic_contents(t, ContentQuery.CallsUser, null, [])
}

func semantic_has_counted(t: SemanticType) -> bool {
    return semantic_contents(t, ContentQuery.Counted, null, [])
}

func semantic_release_classes(t: SemanticType, classes: [SemanticSymbol]) {
    let collected = semantic_contents(t, ContentQuery.Releases, null, classes)
}

func semantic_variant_tag(variant: SemanticSymbol) -> u64 {
    let owner = variant.scope.get_parent()!.class_owner.get_parent()!
    var tag = 0u64
    for syntax in owner.declaration.get_first()!.children() {
        if syntax.kind is SyntaxKind.Variant {
            tag += 1u64
            if syntax.declared_symbol.get_parent() == variant {
                return tag
            }
        }
    }
    // Callers supply an attached variant of this nominal declaration.
    assert(false)
    return 0u64
}

func semantic_part_count(record: SemanticType) -> u64 {
    if record.kind is Struct {
        let owner = record.class_symbol.get_child()!
        return owner.member_scope.get_child()!.fields.get_length()
    }
    return record.components.get_length()
}

func semantic_part(record: SemanticType, index: u64) -> SemanticType {
    if record.kind is Struct {
        let owner = record.class_symbol.get_child()!
        let members = owner.member_scope.get_child()!
        let field = members.fields.get_at(index)
        return field.semantic_type!
    }
    let part = record.components.get_at(index)
    return part.target.get_parent()!
}

func semantic_aggregate(kind: ScalarKind) -> bool {
    return kind is ScalarKind.Array || kind is ScalarKind.Tuple || kind is ScalarKind.Struct
}

func semantic_integer_width(kind: ScalarKind) -> u64 {
    if kind is ScalarKind.I8 || kind is ScalarKind.U8 {
        return 8u64
    }
    if kind is ScalarKind.I16 || kind is ScalarKind.U16 {
        return 16u64
    }
    if kind is ScalarKind.I32 || kind is ScalarKind.U32 {
        return 32u64
    }
    if kind is ScalarKind.I64 || kind is ScalarKind.U64 {
        return 64u64
    }
    return 0u64
}

func semantic_signed(kind: ScalarKind) -> bool {
    return (kind is ScalarKind.I8 || kind is ScalarKind.I16 ||
        kind is ScalarKind.I32 || kind is ScalarKind.I64)
}

func semantic_float(kind: ScalarKind) -> bool {
    return kind is ScalarKind.F32 || kind is ScalarKind.F64
}

func semantic_represents(kind: ScalarKind, value: IntegerConstant) -> bool {
    if !value.present {
        return false
    }
    let width = semantic_integer_width(kind)
    if width == 0u64 {
        return false
    }
    if semantic_signed(kind) {
        let sign_magnitude = 1u64 << (width - 1u64)
        if value.negative {
            return value.magnitude <= sign_magnitude
        }
        return value.magnitude < sign_magnitude
    }
    if value.negative && value.magnitude != 0u64 {
        return false
    }
    // Every stored magnitude fits u64. Avoid an invalid shift by 64.
    if width == 64u64 {
        return true
    }
    return value.magnitude < (1u64 << width)
}

func semantic_same_class(left: SemanticType, right: SemanticType) -> bool {
    let base = if left.kind is ScalarKind.Nullable {
        left.element.get_parent()!
    } else {
        left
    }
    if !(base.kind is ScalarKind.Class) {
        return false
    }
    return right == base || (right.kind is ScalarKind.Nullable && right.element.get_parent() == base)
}

// Injection is not arithmetic widening. An exact candidate and a nullable
// candidate compete on equal terms; a second match makes the choice ambiguous.
// The component count is the past-the-end position, never a tag.
func semantic_union_index(domain: SemanticType, selected: SemanticType) -> u64 {
    var index = 0u64
    while index < domain.components.get_length() {
        if domain.components.get_at(index).target.get_parent() == selected {
            return index
        }
        index += 1u64
    }
    return index
}

func semantic_payload_accepts(payload: SemanticType, actual: SemanticType) -> bool {
    return (payload == actual || (payload.kind is ScalarKind.Nullable &&
        payload.element.get_parent() == actual))
}

// Unlike subset widening, even an exact candidate can be ambiguous.
func semantic_union_injection(domain: SemanticType, actual: SemanticType) -> u64 {
    let count = domain.components.get_length()
    var selected = count
    var index = 0u64
    while index < count {
        if semantic_payload_accepts(semantic_part(domain, index), actual) {
            if selected != count {
                return count
            }
            selected = index
        }
        index += 1u64
    }
    return selected
}

// Return the offending type. On the first read only tuple components
// are necessarily available. The completed pass also follows struct fields.
// Enum declarations independently check every variant, including unused ones.
func semantic_union_problem(domain: SemanticType, completed: bool) -> SemanticType? {
    let table = domain.table.get_parent()!
    var problem: SemanticType? = null
    table.query_types.append(domain)
    var cursor = 0u64
    while cursor < table.query_types.get_length() && problem == null {
        let current = table.query_types.get_at(cursor)
        cursor += 1u64
        if current.kind is Tuple || current.kind is Union || current.kind is Struct {
            if current.kind is Struct && completed {
                let owner = current.class_symbol.get_child()
                if owner == null || owner!.member_scope.get_child() == null {
                    problem = current
                }
            }
            if problem == null && (completed || !(current.kind is Struct)) {
                var index = 0u64
                while index < semantic_part_count(current) {
                    let part = semantic_part(current, index)
                    if part.query_table.get_parent() == null {
                        table.query_types.append(part)
                    }
                    index += 1u64
                }
            }
        } else if current.kind is Class || current.kind is Nullable {
            let base = if current.kind is Nullable { current.element.get_parent()! } else { current }
            let declaration = base.class_symbol.get_child()
            if declaration == null || !declaration!.counted_class {
                problem = base
            }
        } else if !(current.kind is Unit || current.kind is Enum) {
            var leaf = current
            if current.kind is Array {
                leaf = current.element.get_parent()!
            }
            if !(leaf.kind is Bool) && !semantic_numeric_scalar(leaf.kind) {
                problem = current
            }
        }
    }
    while table.query_types.get_length() != 0u64 {
        let last = table.query_types.get_length() - 1u64
        table.query_types.remove(table.query_types.get_at(last))
    }
    return problem
}

func semantic_union_storage(domain: SemanticType) -> bool {
    if !(domain.kind is ScalarKind.Union) || domain.components.get_length() < 2u64 {
        return false
    }
    return semantic_union_problem(domain, true) == null
}

func semantic_variant_arity(declaration: SyntaxNode) -> u64 {
    let payload = declaration.children.get_first()
    return if payload == null { 0u64 } else { payload!.children.get_count() }
}

func semantic_injection_variant(actual: SemanticType, expected: SemanticType) -> SemanticSymbol? {
    if !(expected.kind is ScalarKind.Enum) || actual == expected {
        return null
    }
    let owner = expected.class_symbol.get_child()!
    var selected: SemanticSymbol? = null
    for syntax in owner.declaration.get_first()!.children() {
        if syntax.kind is SyntaxKind.Variant && semantic_variant_arity(syntax) == 1u64 {
            // During typeof even a later candidate may still be unresolved.
            // Until every eligible type is known we cannot establish uniqueness.
            let resolved = syntax.declared_symbol.get_parent()
            if resolved == null {
                return null
            }
            let variant = resolved!
            let fields = variant.member_scope.get_child()!
            if fields.fields.get_length() != 1u64 {
                return null
            }
            let payload = fields.fields.get_at(0u64).semantic_type!
            if semantic_payload_accepts(payload, actual) {
                if selected != null {
                    return null
                }
                selected = variant
            }
        }
    }
    return selected
}

func semantic_can_widen(source: SemanticType, destination: SemanticType) -> bool {
    if source.kind is ScalarKind.Class && destination.kind is ScalarKind.Nullable {
        return destination.element.get_parent() == source
    }
    if source == destination {
        return true
    }
    let source_width = semantic_integer_width(source.kind)
    let destination_width = semantic_integer_width(destination.kind)
    if source_width != 0u64 && destination_width != 0u64 {
        let source_signed = semantic_signed(source.kind)
        let destination_signed = semantic_signed(destination.kind)
        if source_signed == destination_signed {
            return source_width <= destination_width
        }
        // Signed values include negatives; an unsigned destination cannot
        // contain them. A signed destination needs one additional sign bit.
        return !source_signed && destination_signed && source_width < destination_width
    }
    return source.kind is ScalarKind.F32 && destination.kind is ScalarKind.F64
}

func semantic_arithmetic_type(left: SemanticType, right: SemanticType) -> SemanticType? {
    let integers = (semantic_integer_width(left.kind) != 0u64 &&
        semantic_integer_width(right.kind) != 0u64)
    let floats = semantic_float(left.kind) && semantic_float(right.kind)
    if !integers && !floats {
        return null
    }
    if semantic_can_widen(left, right) {
        return right
    }
    if semantic_can_widen(right, left) {
        return left
    }
    return null
}

func semantic_scalar_name(kind: ScalarKind) -> [u8] {
    return match kind {
        Unit => { "unit" }
        Bool => { "bool" }
        I8 => { "i8" }
        I16 => { "i16" }
        I32 => { "i32" }
        I64 => { "i64" }
        U8 => { "u8" }
        U16 => { "u16" }
        U32 => { "u32" }
        U64 => { "u64" }
        F32 => { "f32" }
        F64 => { "f64" }
        Array => { "array" }
        Class => { "class" }
        Struct => { "struct" }
        Tuple => { "tuple" }
        Nullable => { "nullable" }
        Enum => { "enum" }
        Union => { "union" }
        Opaque => { "opaque" }
        NativePointer => { "ptr" }
    }
}

// Each pending tuple position tells us which sibling comes next. A null
// entry closes an array. Shared component types have no unique way back.
// A null entry closes an array. A tuple resumes at its next component,
// or closes too, possibly finishing several enclosing types at once.
func semantic_next_name_part(var pending: [SemanticTypeComponent?], var result: [u8]) -> SemanticType? {
    while len(pending) != 0u64 {
        let top = len(pending) - 1u64
        let entry = pending[top]
        pending.truncate(top)
        if entry == null {
            result.push(93u8)
        } else {
            let position: SemanticTypeComponent = entry!
            let parent = position.container.get_parent()!
            let next = position.container.get_index() + 1u64
            if next < parent.components.get_length() {
                result.push(44u8)
                result.push(32u8)
                let sibling = parent.components.get_at(next)
                pending.push(sibling)
                return sibling.target.get_parent()
            }
            if next == 1u64 {
                result.push(44u8)
            }
            result.push(41u8)
        }
    }
    return null
}

func semantic_type_name(semantic_type: SemanticType) -> [u8] {
    if semantic_type.nominal_name != null {
        return semantic_type.nominal_name!.get_name()
    }
    if !(semantic_type.kind is ScalarKind.Array || semantic_type.kind is ScalarKind.Tuple ||
        semantic_type.kind is ScalarKind.Nullable || semantic_type.kind is ScalarKind.NativePointer) {
        return semantic_scalar_name(semantic_type.kind)
    }
    var result: [u8] = []
    var pending: [SemanticTypeComponent?] = []
    var cursor: SemanticType? = semantic_type
    while cursor != null {
        let current = cursor!
        if current.kind is ScalarKind.Array {
            result.push(91u8)
            pending.push(null)
            cursor = current.element.get_parent()!
        } else if current.kind is ScalarKind.Tuple {
            result.push(40u8)
            let first = current.components.get_at(0u64)
            pending.push(first)
            cursor = first.target.get_parent()!
        } else {
            // Supported pointees are named or integral, never another wrapper.
            let name = if current.kind is ScalarKind.NativePointer {
                let element = current.element.get_parent()!
                var spelling = "ptr<"
                let inner = if element.nominal_name != null {
                    element.nominal_name!.get_name()
                } else {
                    semantic_scalar_name(element.kind)
                }
                for byte in inner {
                    spelling.push(byte)
                }
                spelling.push(62u8)
                spelling
            } else if current.kind is ScalarKind.Nullable {
                var spelling = current.element.get_parent()!.nominal_name!.get_name()
                spelling.push(63u8)
                spelling
            } else if current.nominal_name != null {
                current.nominal_name!.get_name()
            } else {
                semantic_scalar_name(current.kind)
            }
            for byte in name {
                result.push(byte)
            }
            cursor = semantic_next_name_part(pending, result)
        }
    }
    return result
}

// Package scopes own unique bindings. Follow that ownership rather than
// running caller-relative lookup (which behaves differently inside std).
func semantic_library_binding(symbol: SemanticSymbol, name: Sym) -> bool {
    if symbol.name != name {
        return false
    }
    let scope = symbol.scope.get_parent()
    if scope == null {
        return false
    }
    let group = scope!.logical_package.get_parent()
    if group == null || group!.name != std.sym("std") {
        return false
    }
    let source = symbol.declaring_source.get_parent()
    if source == null {
        return false
    }
    let module = source!.resident.get_parent()
    let last = symbol.declaration.get_first()!.children.get_last()
    return (module != null && module!.library &&
        last != null && last!.kind is SyntaxKind.Visibility)
}

func semantic_status(value: SemanticType) -> bool {
    if !(value.kind is Struct) {
        return false
    }
    let symbol = value.class_symbol.get_child()
    return symbol != null && semantic_library_binding(symbol!, std.sym("Status"))
}

func semantic_result_value(value: SemanticType) -> SemanticType? {
    if !(value.kind is Enum) {
        return null
    }
    let symbol = value.class_symbol.get_child()
    if symbol == null {
        return null
    }
    let instance = symbol!.specialization.get_parent()
    if instance == null || len(instance!.arguments) != 1 {
        return null
    }
    let template = instance!.template.get_parent()
    if template == null || !semantic_library_binding(template!, std.sym("Result")) {
        return null
    }
    return instance!.arguments[0]
}

// Storage and fixed C signatures share these widths, not their operators.
func semantic_numeric_scalar(kind: ScalarKind) -> bool {
    return semantic_integer_width(kind) != 0u64 || semantic_float(kind)
}
