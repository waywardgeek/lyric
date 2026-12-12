package compiler
import "common"

func CanonicalTypes.CanonicalTypes(self) {}

func semantic_type_key(kind: ScalarKind) -> TypeKey {
    match kind {
        ScalarKind.Unit => {
            return TypeKey{tag: 0u64, element: null, nominal: null}
        }
        ScalarKind.Bool => {
            return TypeKey{tag: 1u64, element: null, nominal: null}
        }
        ScalarKind.I8 => {
            return TypeKey{tag: 2u64, element: null, nominal: null}
        }
        ScalarKind.I16 => {
            return TypeKey{tag: 3u64, element: null, nominal: null}
        }
        ScalarKind.I32 => {
            return TypeKey{tag: 4u64, element: null, nominal: null}
        }
        ScalarKind.I64 => {
            return TypeKey{tag: 5u64, element: null, nominal: null}
        }
        ScalarKind.U8 => {
            return TypeKey{tag: 6u64, element: null, nominal: null}
        }
        ScalarKind.U16 => {
            return TypeKey{tag: 7u64, element: null, nominal: null}
        }
        ScalarKind.U32 => {
            return TypeKey{tag: 8u64, element: null, nominal: null}
        }
        ScalarKind.U64 => {
            return TypeKey{tag: 9u64, element: null, nominal: null}
        }
        ScalarKind.F32 => {
            return TypeKey{tag: 10u64, element: null, nominal: null}
        }
        ScalarKind.F64 => {
            return TypeKey{tag: 11u64, element: null, nominal: null}
        }
        ScalarKind.Array => {
            return TypeKey{tag: 12u64, element: null, nominal: null}
        }
        ScalarKind.Class => {
            return TypeKey{tag: 13u64, element: null, nominal: null}
        }
    }
}

pub func TypeKey.get_hash(self) -> u64 {
    if self.nominal != null {
        return self.nominal!.nominal_name!.get_hash() !* 31u64 !+ self.tag
    }
    if self.element != null {
        return self.element!.get_hash() !* 31u64 !+ self.tag
    }
    return self.tag
}
pub func SemanticType.get_hash(self) -> u64 {
    return self.hash_value
}
pub func SemanticType.key_equals(self, key: TypeKey) -> bool {
    let own_key = semantic_type_key(self.kind)
    if self.kind is ScalarKind.Class {
        return own_key.tag == key.tag && key.nominal == self && key.element == null
    }
    return (own_key.tag == key.tag && self.element.get_parent() == key.element &&
        key.nominal == null)
}

func SemanticType.SemanticType(self, table: CanonicalTypes, kind: ScalarKind,
    element: SemanticType?, nominal_name: Sym?) {
    self.kind = kind
    self.nominal_name = nominal_name
    var key = semantic_type_key(kind)
    key.element = element
    // Initialize every field before exposing self in the nominal lookup key.
    if kind is ScalarKind.Class {
        self.hash_value = nominal_name!.get_hash() !* 31u64 !+ key.tag
        key.nominal = self
    } else {
        self.hash_value = key.get_hash()
    }
    if element != null {
        element!.arrays.prepend(self)
    }
    // The factory has checked the complete key before allocating permanence.
    // Required mutation must remain outside assertions, including unsafe builds.
    let inserted = table.entries.try_insert(self, key)
    assert(inserted)
}

func canonical_type(table: CanonicalTypes, kind: ScalarKind) -> SemanticType {
    assert(!(kind is ScalarKind.Array) && !(kind is ScalarKind.Class))
    let key = semantic_type_key(kind)
    let existing = table.entries.get(key)
    if existing != null {
        return existing!
    }
    return SemanticType(table, kind, null, null)
}

func canonical_array(element: SemanticType) -> SemanticType {
    let table = element.table.get_parent()!
    var key = semantic_type_key(ScalarKind.Array)
    key.element = element
    let existing = table.entries.get(key)
    if existing != null {
        return existing!
    }
    return SemanticType(table, ScalarKind.Array, element, null)
}

func canonical_nominal(table: CanonicalTypes, declaration: const ref SyntaxNode,
    name: Sym) -> SemanticType {
    let existing = declaration.nominal_type
    if existing != null {
        return existing!
    }
    // A declaration is the uniqueness check: different declarations with the
    // same spelling deliberately allocate distinct permanent identities.
    let created = SemanticType(table, ScalarKind.Class, null, name)
    declaration.nominal_type = created
    return created
}

func SemanticFact.SemanticFact(self, semantic_type: SemanticType,
    category: ValueCategory, integer: IntegerConstant) {
    self.semantic_type = semantic_type
    self.category = category
    self.integer = copy integer
    self.read_only_storage = false
    self.array_operation = ArrayOperation.None
    self.object_operation = ObjectOperation.None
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

func semantic_can_widen(source: SemanticType, destination: SemanticType) -> bool {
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
    }
}

// Array spelling follows canonical element links; no copied spelling registry.
func semantic_type_name(semantic_type: SemanticType) -> [u8] {
    if semantic_type.kind is ScalarKind.Class {
        return semantic_type.nominal_name!.get_name()
    }
    if !(semantic_type.kind is ScalarKind.Array) {
        return semantic_scalar_name(semantic_type.kind)
    }
    var result: [u8] = []
    var current = semantic_type
    var depth = 0u64
    while current.kind is ScalarKind.Array {
        result.push(91u8)
        depth += 1u64
        current = current.element.get_parent()!
    }
    let scalar = if current.kind is ScalarKind.Class {
        current.nominal_name!.get_name()
    } else {
        semantic_scalar_name(current.kind)
    }
    for byte in scalar {
        result.push(byte)
    }
    while depth != 0u64 {
        result.push(93u8)
        depth -= 1u64
    }
    return result
}
