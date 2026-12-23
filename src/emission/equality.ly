package compiler
import common

// Compare selected C places, never source expressions. Record calls break
// recursion through array descriptors. Don't shortcut aliased NaN values.
func emission_compare(var output: [u8], part: SemanticType, left: [u8], right: [u8], depth: u64) {
    if part.kind is Array {
        let element = part.element.parent!
        if !left.equals(right) {
            append_text(output, f"if (equal) equal = {left}.length == {right}.length;\n")
        }
        if element.kind is U8 {
            append_text(output, f"if (equal && {left}.length) equal = !memcmp({left}.data, {right}.data, {left}.length);\n")
        } else {
            let item = emission_storage_type(element)
            let index = f"i{depth}"
            append_text(output, f"for (uint64_t {index}=0; equal && {index} < {left}.length; ++{index}) {{\n")
            emission_compare(output, element, f"(({item} *){left}.data)[{index}]",
                f"(({item} *){right}.data)[{index}]", depth + 1u64)
            append_text(output, "}\n")
        }
    } else if semantic_structural(part.kind) {
        let name = emission_storage_type(part)
        append_text(output, f"if (equal) equal = {name}_equal(&{left}, &{right});\n")
    } else if !(part.kind is Unit) {
        append_text(output, f"if (equal) equal = {left} == {right};\n")
    }
}

func emission_record_equality(var output: [u8], record: SemanticType) {
    let name = emission_storage_type(record)
    append_text(output, f"static inline bool {name}_equal(const {name} *a, const {name} *b) {{\n")
    append_text(output, "bool equal = true;\n")
    if record.kind is Union || record.kind is Enum {
        append_text(output, "if (a->tag != b->tag) return false;\nswitch (a->tag) {\n")
        emission_tagged_cases(output, record, false, true)
        append_text(output, "default: return false;\n}\n")
    } else {
        var field = 0u64
        while field < semantic_part_count(record) {
            emission_compare(output, semantic_part(record, field), f"a->item{field}", f"b->item{field}", 0u64)
            field += 1u64
        }
    }
    append_text(output, "return equal;\n}\n")
}
