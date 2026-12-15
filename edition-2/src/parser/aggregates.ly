package compiler
import "common"

const RELATION_PARTIAL: [u8] = "partial"
const RELATION_ADD: [u8] = "add"
const RELATION_REMOVE: [u8] = "remove"

const DECL_STRUCT: [u8] = "struct"
const DECL_CLASS: [u8] = "class"
const DECL_ENUM: [u8] = "enum"
const DECL_INTERFACE: [u8] = "interface"
const DECL_VALUE: [u8] = "value"
const DECL_EXTENDS: [u8] = "extends"

// An enum payload has named fields, unlike an ordinary tuple type. Keep this
// distinction in the tree so later checking need not reconstruct source syntax.
func parse_variant(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let token = parse_current(source, state)
    parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
    let variant = parse_leaf(token, SyntaxKind.Variant)
    let fields_start = parse_current(source, state).span.start
    if parse_take(source, state, PARSE_OPEN_PAREN) {
        let fields = parse_wrapper(source, state, SyntaxKind.VariantFields)
        if !parse_at(source, state, PARSE_CLOSE_PAREN) {
            do {
                let field_token = parse_current(source, state)
                parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
                let field = parse_leaf(field_token, SyntaxKind.VariantField)
                parse_expect(source, state, PARSE_COLON)?
                // Unused enum templates need not resolve payloads. Never recover
                // an obsolete borrow here: it could escape semantic checking.
                let field_type = parse_type(source, state, true)?
                field.children.append(field_type)
                parse_finish_span(source, state, field, field_token.span.start)
                fields.children.append(field)
            } while (parse_take(source, state, PARSE_COMMA) &&
                !parse_at(source, state, PARSE_CLOSE_PAREN))
        }
        parse_expect(source, state, PARSE_CLOSE_PAREN)?
        parse_finish_span(source, state, fields, fields_start)
        variant.children.append(fields)
    }
    parse_finish_span(source, state, variant, token.span.start)
    return Result<SyntaxNode>.Ok(variant)
}

// The declaration draft owns only completed members. Failure releases the draft
// and its counted memberships; no published source root is changed.
func parse_aggregate(source: SourceFile, var state: ParseState,
    kind: SyntaxKind, modifier: SyntaxNode?) -> Result<SyntaxNode> {
    let is_interface = kind is SyntaxKind.Interface
    state.index = state.index + 1u64
    let name_token = parse_current(source, state)
    parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
    let declaration = parse_leaf(name_token, kind)
    if modifier != null {
        declaration.children.append(modifier!)
    }
    if parse_at(source, state, PARSE_LESS) {
        var generics: SyntaxNode? = null
        if is_interface {
            generics = parse_participants(source, state)?
        } else {
            generics = parse_type_parameters(source, state)?
        }
        declaration.children.append(generics!)
    }
    let bases_start = parse_current(source, state).span.start
    if is_interface && parse_take(source, state, DECL_EXTENDS) {
        let bases = parse_wrapper(source, state, SyntaxKind.Extends)
        do {
            let base = parse_requirement(source, state)?
            bases.children.append(base)
        } while parse_take(source, state, PARSE_COMMA)
        parse_finish_span(source, state, bases, bases_start)
        declaration.children.append(bases)
    }
    if parse_at(source, state, DECL_WHERE) {
        let requirements = parse_where(source, state)?
        declaration.children.append(requirements)
    }
    return parse_aggregate_body(source, state, declaration, false)
}

// Participant blocks share class members, but not a class's generic header.
func parse_aggregate_body(source: SourceFile, var state: ParseState,
    declaration: SyntaxNode, in_participant: bool) -> Result<SyntaxNode> {
    let is_enum = declaration.kind is SyntaxKind.Enum
    let is_interface = declaration.kind is SyntaxKind.Interface
    parse_expect(source, state, ST_OPEN)?
    parse_skip_separators(source, state)
    while !parse_at(source, state, ST_CLOSE) {
        let member_start = parse_current(source, state).span.start
        var visibility: SyntaxNode? = null
        if !is_enum && (parse_at(source, state, DECL_PUB)
            || parse_at(source, state, DECL_PRIVATE)) {
            let marker = parse_current(source, state)
            state.index = state.index + 1u64
            visibility = parse_leaf(marker, SyntaxKind.Visibility)
        }
        var member: SyntaxNode? = null
        if is_enum {
            member = parse_variant(source, state)?
        } else if is_interface && parse_at(source, state, DECL_CLASS) {
            state.index = state.index + 1u64
            let name = parse_current(source, state)
            parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
            let participant = parse_leaf(name, SyntaxKind.Class)
            member = parse_aggregate_body(source, state, participant, true)?
        } else if is_interface && parse_at(source, state, INTERFACE_FIELD) {
            member = parse_interface_field(source, state)?
        } else if is_interface && parse_at(source, state, INTERFACE_DESTRUCTOR) {
            member = parse_cleanup_template(source, state)?
        } else if (in_participant && visibility == null
            && parse_at(source, state, RELATION_PARTIAL)
            && !parse_followed_by(source, state, PARSE_COLON)) {
            member = parse_fragment(source, state)?
        } else if in_participant && (parse_at(source, state, RELATION_ADD) ||
            parse_at(source, state, RELATION_REMOVE)) && parse_followed_by(source, state, FUN_WORD) {
            member = parse_function(source, state, FunctionContext.Operation)?
        } else if parse_function_ahead(source, state) {
            if is_interface && !parse_at(source, state, FUN_WORD) {
                return Result<SyntaxNode>.Err(parse_failure(source, state))
            }
            member = parse_function(source, state, FunctionContext.Member)?
        } else if !is_interface && parse_identifier(source, state) {
            let field_token = parse_current(source, state)
            state.index = state.index + 1u64
            let field = parse_leaf(field_token, SyntaxKind.Field)
            parse_expect(source, state, PARSE_COLON)?
            let field_type = parse_field_type(source, state)?
            field.children.append(field_type)
            if parse_take(source, state, DECL_EQUAL) {
                let initializer = parse_expression(source, state, 1u64)?
                field.children.append(initializer)
            }
            member = field
        } else {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        if visibility != null {
            member!.children.append(visibility!)
        }
        parse_finish_span(source, state, member!, member_start)
        declaration.children.append(member!)
        if is_interface {
            parse_skip_separators(source, state)
        } else {
            let separated = parse_member_separator(source, state)
            if !separated && !is_enum && !parse_at(source, state, ST_CLOSE) {
                return Result<SyntaxNode>.Err(parse_failure(source, state))
            }
        }
    }
    parse_expect(source, state, ST_CLOSE)?
    return Result<SyntaxNode>.Ok(declaration)
}
