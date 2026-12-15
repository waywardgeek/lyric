package compiler
import "common"

const DECL_SEMICOLON: [u8] = ";"
const DECL_TYPE: [u8] = "type"
const DECL_EQUAL: [u8] = "="
const DECL_PUB: [u8] = "pub"
const DECL_PRIVATE: [u8] = "private"
const DECL_CREATE_ONLY: [u8] = "create_only"

// Newlines separate statements without changing block values. Semicolons are
// explicit syntax because later checking uses them to discard a block result.
func parse_separators(source: SourceFile, var state: ParseState,
    parent: SyntaxNode) -> bool {
    var consumed = false
    var marked = false
    while (state.code == 0u32 && !state.half_close &&
        (parse_at(source, state, PARSE_NEWLINE) || parse_at(source, state, DECL_SEMICOLON))) {
        if !marked && parse_at(source, state, DECL_SEMICOLON) {
            let token = parse_current(source, state)
            parent.children.append(parse_leaf(token, SyntaxKind.DiscardResult))
            marked = true
        }
        state.index = state.index + 1u64
        consumed = true
    }
    return consumed
}

// A declaration owns only completed detached drafts. No failed alternative
// changes an already accepted declaration or publishes a source root.
func parse_declaration(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    var visibility: SyntaxNode? = null
    if (parse_at(source, state, DECL_PUB)
        || parse_at(source, state, DECL_PRIVATE)) {
        let token = parse_current(source, state)
        state.index = state.index + 1u64
        visibility = parse_leaf(token, SyntaxKind.Visibility)
    }
    if (parse_at(source, state, FUN_WORD)
        || parse_at(source, state, FUN_SAFE)
        || parse_at(source, state, FUN_FFI)
        || parse_at(source, state, FUN_EXTERN)
        || parse_at(source, state, FUN_FINAL)) {
        let function = parse_function(source, state, FunctionContext.Top)?
        if visibility != null {
            function.children.append(visibility!)
        }
        return Result<SyntaxNode>.Ok(function)
    }
    if parse_at(source, state, RELATION_WORD) {
        if visibility != null {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        return parse_relation(source, state)
    }
    var aggregate: SyntaxNode? = null
    var aggregate_selected = true
    if parse_at(source, state, DECL_STRUCT) {
        aggregate = parse_aggregate(source, state, SyntaxKind.Struct, null)?
    } else if parse_at(source, state, DECL_CLASS) {
        aggregate = parse_aggregate(source, state, SyntaxKind.Class, null)?
    } else if parse_at(source, state, DECL_ENUM) {
        aggregate = parse_aggregate(source, state, SyntaxKind.Enum, null)?
    } else if parse_at(source, state, DECL_INTERFACE) {
        aggregate = parse_aggregate(source, state, SyntaxKind.Interface, null)?
    } else if (parse_at(source, state, DECL_VALUE)
        || parse_at(source, state, DECL_CREATE_ONLY)) {
        let marker = parse_current(source, state)
        state.index = state.index + 1u64
        if !parse_at(source, state, DECL_CLASS) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        let modifier = parse_leaf(marker, SyntaxKind.Modifier)
        aggregate = parse_aggregate(source, state, SyntaxKind.Class, modifier)?
    } else {
        aggregate_selected = false
    }
    if aggregate_selected {
        if visibility != null {
            aggregate!.children.append(visibility!)
        }
        return Result<SyntaxNode>.Ok(aggregate!)
    }
    if parse_at(source, state, DECL_IMPORT) {
        if visibility != null {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        return parse_import(source, state)
    }
    if (parse_at(source, state, DECL_PACKAGE)
        || parse_at(source, state, DECL_ALIAS)) {
        if visibility != null {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        return parse_package(source, state)
    }
    if parse_at(source, state, ST_VAR) || parse_at(source, state, DECL_CONST) {
        let global = parse_global(source, state)?
        if visibility != null {
            global.children.append(visibility!)
        }
        return Result<SyntaxNode>.Ok(global)
    }
    parse_expect(source, state, DECL_TYPE)?
    let name = parse_current(source, state)
    parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
    let declaration = parse_leaf(name, SyntaxKind.TypeAlias)
    if visibility != null {
        declaration.children.append(visibility!)
    }
    parse_expect(source, state, DECL_EQUAL)?
    let target = parse_type(source, state, true)?
    declaration.children.append(target)
    return Result<SyntaxNode>.Ok(declaration)
}

func parse_file(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let root = parse_wrapper(source, state, SyntaxKind.File)
    parse_skip_separators(source, state)
    while state.code == 0u32 && !parse_is_end(source, state) {
        // Leading separators are trivia. Only the first declaration can name the package.
        if root.children.get_first() != null && parse_at(source, state, DECL_PACKAGE) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        // Capture before dispatch so visibility and class modifiers are included.
        let declaration_start = parse_current(source, state).span.start
        let declaration = parse_declaration(source, state)?
        parse_finish_span(source, state, declaration, declaration_start)
        root.children.append(declaration)
        let separated = parse_separators(source, state, root)
        if !separated && !parse_is_end(source, state) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
    }
    // A file covers all bytes, including leading and trailing trivia.
    root.span.start.offset = 0u64
    root.span.start.line = 1u64
    root.span.start.column = 1u64
    root.span.byte_length = len(source.bytes)
    return Result<SyntaxNode>.Ok(root)
}

const DECL_IMPORT: [u8] = "import"
const DECL_PACKAGE: [u8] = "package"
const DECL_ALIAS: [u8] = "alias"
const DECL_AS: [u8] = "as"

// Keep quoted source spelling; module resolution belongs to a later stage.
func parse_import(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    state.index = state.index + 1u64
    let path = parse_current(source, state)
    match path.kind {
        TokenKind.String => { }
        _ => {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
    }
    let offset = path.span.start.offset
    if path.span.byte_length >= 3u64 {
        if (source.bytes[offset] == 34u8
            && source.bytes[offset + 1u64] == 34u8
            && source.bytes[offset + 2u64] == 34u8) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
    }
    state.index = state.index + 1u64
    let result = parse_wrapper(source, state, SyntaxKind.Import)
    result.children.append(parse_leaf(path, SyntaxKind.String))
    return Result<SyntaxNode>.Ok(result)
}

// Paths retain flat ordered names, not nested expression-member nodes.
func parse_package(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let is_alias = parse_at(source, state, DECL_ALIAS)
    state.index = state.index + 1u64
    var kind = SyntaxKind.Package
    if is_alias {
        kind = SyntaxKind.PackageAlias
    }
    let result = parse_wrapper(source, state, kind)
    do {
        let name = parse_current(source, state)
        parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
        result.children.append(parse_leaf(name, SyntaxKind.Name))
    } while parse_take(source, state, PARSE_DOT)
    if is_alias {
        parse_expect(source, state, DECL_AS)?
        let local_name = parse_current(source, state)
        parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
        result.children.append(parse_leaf(local_name, SyntaxKind.Name))
    }
    return Result<SyntaxNode>.Ok(result)
}

const DECL_CONST: [u8] = "const"

// Globals name one storage location rather than a destructuring pattern.
// Mutable storage requires a type and forbids startup work. Only constants have initializers.
func parse_global(source: SourceFile, var state: ParseState) -> Result<SyntaxNode> {
    let constant = parse_at(source, state, DECL_CONST)
    let keyword = parse_current(source, state)
    state.index = state.index + 1u64
    let kind = if constant { SyntaxKind.Constant } else { SyntaxKind.Global }
    let result = parse_leaf(keyword, kind)
    let name = parse_current(source, state)
    parse_require_identifier(source, state, PARSE_UNEXPECTED_MESSAGE)?
    result.children.append(parse_leaf(name, SyntaxKind.Name))
    parse_expect(source, state, PARSE_COLON)?
    let value_type = parse_type(source, state, true)?
    if constant {
        result.children.append(value_type)
        if !parse_take(source, state, DECL_EQUAL) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
        let value = parse_expression(source, state, 1u64)?
        result.children.append(value)
    } else {
        result.children.append(syntax_wrap_child(SyntaxKind.Annotation, value_type))
        if parse_at(source, state, DECL_EQUAL) {
            return Result<SyntaxNode>.Err(parse_failure(source, state))
        }
    }
    return Result<SyntaxNode>.Ok(result)
}
