package compiler
import common
import source
import output
import unicode
import lexer
import syntax
import parser
import semantics
import ir
import emission

// Fixed diagnostic fragments are immutable borrowed storage.
const coordinate_separator: [u8] = ":"
const malformed_message: [u8] = ": error LYC001: Malformed UTF-8 sequence."
const carriage_message: [u8] = ": error LYC003: Lone U+000D; use LF or CRLF."
const forbidden_message: [u8] = ": error LYC002: Forbidden source character U+"
const property_prefix: [u8] = " ("
const control_property: [u8] = "General_Category=Cc"
const ignorable_property: [u8] = "Default_Ignorable_Code_Point"
const property_suffix: [u8] = ")."
const byte_prefix: [u8] = " (byte "
const diagnostic_suffix: [u8] = ")\n"

// Byte equality for command-line options; no allocation or character normalization.
func same_bytes(left: [u8], right: [u8]) -> bool {
    if len(left) != len(right) {
        return false
    }
    var index = 0u64
    while index < len(left) {
        if left[index] != right[index] {
            return false
        }
        index = index + 1u64
    }
    return true
}

// The driver alone chooses process status and command-line behavior.
// Keep the two argument orders together: native input first, inspection input last.
func driver_usage(descriptor: u32) -> bool {
    var text: [u8] = "usage: lyric INPUT [OPTIONS] [-o OUTPUT]\n"
    append_text(text, "       lyric (--check | --check-library | --inspect-ir) [OPTIONS] INPUT\n")
    append_text(text, "       lyric --emit-c [OPTIONS] [--header-out FILE] INPUT\n")
    append_text(text, "       lyric --emit-c-header [OPTIONS] INPUT\n")
    append_text(text, "For an executable, put INPUT first. Pass each operand separately, without '='.\n")
    append_text(text, "  --bind FROM NAME TO    In source directory FROM, let NAME select source directory TO.\n")
    append_text(text, "Example: lyric main.ly --bind . json ./json --bind ./json utf8 ./utf8\n")
    append_text(text, "Checks and builds: --unsafe. Builds: --soa | --aos, --debug.\n")
    append_text(text, "Executable or C: -O0 through -O3. Executable only: --c-source FILE, --c-library FILE, -I DIR, -L DIR, -l NAME.\n")
    append_text(text, "Other modes: --parse, --parse-expression, --inspect-source, --inspect-unicode,\n")
    append_text(text, "  --inspect-tokens, --inspect-expression, --inspect-syntax (each takes FILE), --unicode-version, --help.\n")
    return write_bytes(descriptor, text)
}

ffi func main() {
    let count = host_arg_count()
    var option: [u8] = []
    if count > 1u64 {
        option.resize(host_arg_size(1u64))
        let copied = host_arg_copy(1u64, ref option)
        if copied != 0 {
            let status = host_status(1)
            return
        }
    }
    if count == 2u64 && same_bytes(option, "--help") {
        if !driver_usage(1u32) {
            let status = host_status(1)
        }
        return
    }
    if count == 2u64 && same_bytes(option, "--unicode-version") {
        let written = write_bytes(1u32, "16.0.0\n")
        if !written {
            let status = host_status(1)
        }
        return
    }
    let unicode_mode = same_bytes(option, "--inspect-unicode")
    let token_mode = same_bytes(option, "--inspect-tokens")
    let inspect_expression = same_bytes(option, "--inspect-expression")
    let expression_mode = inspect_expression || same_bytes(option, "--parse-expression")
    let inspect_file = same_bytes(option, "--inspect-syntax")
    let ir_mode = same_bytes(option, "--inspect-ir")
    let library_mode = ir_mode || same_bytes(option, "--check-library")
    let native_mode = len(option) != 0u64 && option[0] != 45u8
    let header_only = same_bytes(option, "--emit-c-header")
    let c_mode = same_bytes(option, "--emit-c")
    let emit_mode = native_mode || header_only || c_mode
    let check_mode = emit_mode || library_mode || same_bytes(option, "--check")
    let parser_mode = expression_mode || inspect_file || same_bytes(option, "--parse") || check_mode
    var unsafe_mode = false
    var debug_mode = false
    var optimization = -1
    var class_layout = ClassLayout.Soa
    var layout_seen = false
    var valid_policy = true
    var path_index = 2u64
    // Inspection reserves the last argument for the source. Native mode
    // already has its input in argv[1] and consumes all remaining options.
    var destination: [u8] = []
    // Preserve order within each group. Archive resolution needs objects first.
    var inputs: [u8] = []
    var libraries: [u8] = []
    var roots: [RootInput] = []
    var limit = count
    if !native_mode && count > 0u64 {
        limit -= 1u64
    }
    while check_mode && path_index < limit {
        var policy: [u8] = []
        policy.resize(host_arg_size(path_index))
        let copied = host_arg_copy(path_index, ref policy)
        if copied != 0 {
            let status = host_status(1)
            return
        }
        if same_bytes(policy, "--bind") {
            // Check and emission modes reserve the last argument for the input.
            if path_index + 3u64 >= limit {
                let written = write_bytes(2u32, "error: --bind FROM NAME TO needs the importing directory, local name and target directory.\nExample: --bind . json ./json\n")
                let status = host_status(2)
                return
            }
            var origin: [u8] = []
            path_index += 1u64
            origin.resize(host_arg_size(path_index))
            let received_origin = host_arg_copy(path_index, ref origin)
            if received_origin != 0 || len(origin) == 0u64 {
                valid_policy = false
            }
            var binding: [u8] = []
            var external_root: [u8] = []
            path_index += 1u64
            binding.resize(host_arg_size(path_index))
            let received_name = host_arg_copy(path_index, ref binding)
            path_index += 1u64
            external_root.resize(host_arg_size(path_index))
            let received_path = host_arg_copy(path_index, ref external_root)
            if received_name != 0 || received_path != 0 || len(binding) == 0u64 || len(external_root) == 0u64 {
                valid_policy = false
            }
            roots.push(RootInput(copy origin, copy binding, copy external_root))
        } else if (len(destination) == 0u64 && path_index + 1u64 < limit &&
                   ((native_mode && same_bytes(policy, "-o")) ||
                    (c_mode && same_bytes(policy, "--header-out")))) {
            path_index += 1u64
            destination.resize(host_arg_size(path_index))
            let named = host_arg_copy(path_index, ref destination)
            if named != 0 || len(destination) == 0u64 {
                valid_policy = false
            }
        } else if (native_mode && path_index + 1u64 < limit &&
            (same_bytes(policy, "--c-source") || same_bytes(policy, "--c-library") ||
             same_bytes(policy, "-I") || same_bytes(policy, "-L") || same_bytes(policy, "-l"))) {
            path_index += 1u64
            var operand: [u8] = []
            operand.resize(host_arg_size(path_index))
            let received = host_arg_copy(path_index, ref operand)
            if received != 0 || len(operand) == 0u64 {
                valid_policy = false
            } else if same_bytes(policy, "--c-source") || same_bytes(policy, "-I") {
                append_native_argument(inputs, policy, operand)
            } else {
                append_native_argument(libraries, policy, operand)
            }
        } else if (emit_mode && !header_only && optimization < 0 && len(policy) == 3u64 &&
            policy[0] == 45u8 && policy[1] == 79u8 && policy[2] >= 48u8 && policy[2] <= 51u8) {
            // Exactly one ASCII -O0 through -O3, including an explicit default.
            optimization = (policy[2] - 48u8) as i32
        } else if same_bytes(policy, "--unsafe") && !unsafe_mode {
            unsafe_mode = true
        } else if emit_mode && !debug_mode && same_bytes(policy, "--debug") {
            debug_mode = true
        } else if emit_mode && !layout_seen && same_bytes(policy, "--soa") {
            layout_seen = true
        } else if emit_mode && !layout_seen && same_bytes(policy, "--aos") {
            class_layout = ClassLayout.Aos
            layout_seen = true
        } else {
            valid_policy = false
        }
        path_index = path_index + 1u64
    }
    if optimization < 0 {
        optimization = 0
    }
    let known_mode = same_bytes(option, "--inspect-source") || unicode_mode || token_mode || parser_mode
    if !valid_policy || (!native_mode && (!known_mode || count != path_index + 1u64)) {
        let written = driver_usage(2u32)
        let status = host_status(2)
        return
    }
    if !native_mode {
        option.resize(host_arg_size(path_index))
        let copied = host_arg_copy(path_index, ref option)
        if copied != 0 {
            let status = host_status(1)
            return
        }
    }
    let path = option
    let types = CanonicalTypes()
    for ref specification in roots {
        // Scan once before any path lookup. Never register the argument as
        // a source of the application, even when the float pass retries.
        let probe = Compilation(types, unsafe_mode, debug_mode, class_layout)
        let accepted = valid_root_name(probe, specification.name)
        probe.destroy()
        if !accepted {
            let written = write_bytes(2u32, "error: --bind FROM NAME TO requires a single identifier for NAME.\n")
            let status = host_status(2)
            return
        }
    }
    let compilation = Compilation(types, unsafe_mode, debug_mode, class_layout)
    compilation.optimization = optimization
    if check_mode {
        if native_mode {
            inputs.push(45u8)
            inputs.push(79u8)
            inputs.push(48u8 + (optimization as u8))
            inputs.push(0u8)
        }
        for byte in libraries {
            inputs.push(byte)
        }
        var success = compile_input(compilation, path, library_mode, ir_mode, emit_mode, header_only, native_mode, destination, inputs, roots)
        let retry = !success && compilation.float_library is FloatLibrary.Requested
        compilation.destroy()
        // Never add sources beneath an analysis. Rebuild both library and
        // user roots with one discovery index before checking again.
        if retry {
            let expanded = Compilation(types, unsafe_mode, debug_mode, class_layout)
            expanded.optimization = optimization
            expanded.float_library = FloatLibrary.Included
            success = compile_input(expanded, path, library_mode, ir_mode, emit_mode, header_only, native_mode, destination, inputs, roots)
            expanded.destroy()
        }
        if !success {
            let status = host_status(1)
        }
        return
    }
    let source = SourceFile(compilation, path)
    if !source.load() {
        let written = write_bytes(2u32, "error LYC004: Cannot read source file.\n")
        compilation.destroy()
        let status = host_status(1)
        return
    }
    if unicode_mode {
        if !source.inspect_unicode(false) {
            let written = write_bytes(2u32, "error LYC005: Invalid Unicode inspection data.\n")
            compilation.destroy()
            let status = host_status(1)
            return
        }
        let emitted = source.inspect_unicode(true)
        compilation.destroy()
        if !emitted {
            let status = host_status(1)
        }
        return
    }
    // Validation must finish before the first output byte is published.
    let diagnostic = source.scan(false)
    if diagnostic.code != 0u32 {
        report_input(diagnostic)
        compilation.destroy()
        let status = host_status(1)
        return
    }
    if token_mode || parser_mode {
        let result = tokenize(source)
        if result.code != 0u32 {
            report_location(path, result.position, result.code, result.message)
            compilation.destroy()
            let status = host_status(1)
            return
        }
        if parser_mode {
            let parsed = parse_input(source, expression_mode, false)
            if parsed.code != 0u32 {
                report_location(path, parsed.position, parsed.code, parsed.message)
                compilation.destroy()
                let status = host_status(1)
                return
            }
            var emitted = true
            if inspect_expression || inspect_file {
                emitted = inspect_syntax(source, true)
            }
            compilation.destroy()
            if !emitted {
                let status = host_status(1)
            }
            return
        }
        let written = inspect_tokens(source)
        compilation.destroy()
        if !written {
            let status = host_status(1)
        }
        return
    }
    let emitted = source.scan(true)
    let failed = emitted.code != 0u32
    compilation.destroy()
    if failed {
        let status = host_status(1)
    }
}

const lexer_error_prefix: [u8] = ": error LYC"
const lexer_error_separator: [u8] = ": "

// Suggest a binding only when resolution stayed in the importing tree.
func report_import_failure(diagnostic: Diagnostic) {
    var output: [u8] = []
    append_json(output, diagnostic.import_site)
    append_text(output, coordinate_separator)
    append_number(output, diagnostic.line)
    append_text(output, coordinate_separator)
    append_number(output, diagnostic.column)
    if diagnostic.code == 4u32 {
        append_text(output, ": error LYC004: Cannot resolve import ")
    } else {
        append_text(output, ": error LYC009: Cannot resolve import ")
    }
    append_json(output, diagnostic.message)
    append_text(output, ".\n  Tried module directory ")
    append_json(output, diagnostic.path)
    if len(diagnostic.unbound_root) != 0u64 {
        append_text(output, "\n  If external, supply --bind ")
        append_json(output, diagnostic.unbound_root)
        output.push(32u8)
        var index = 0u64
        while index < len(diagnostic.message) && diagnostic.message[index] != 46u8 {
            output.push(diagnostic.message[index])
            index += 1u64
        }
        append_text(output, " PATH.")
    } else {
        append_text(output, "\n  Check the existing binding and the module path.")
    }
    output.push(10u8)
    let sent = write_bytes(2u32, output)
}

// Source inspection and module discovery share the exact scanner diagnostics.
func report_input(diagnostic: Diagnostic) {
    if len(diagnostic.import_site) != 0u64 {
        report_import_failure(diagnostic)
        return
    }
    if diagnostic.code == 4u32 || diagnostic.code == 8u32 || diagnostic.code == 9u32 {
        var detail: [u8] = []
        if diagnostic.code == 4u32 {
            append_text(detail, "error LYC004: ")
            if len(diagnostic.message) != 0u64 {
                append_text(detail, diagnostic.message)
            } else {
                append_text(detail, "Cannot read source file or module directory")
            }
            detail.push(32u8)
        } else if diagnostic.code == 8u32 {
            append_text(detail, "error LYC008: Root binding conflicts with local directory ")
        } else {
            append_text(detail, "error LYC009: Cannot load external source root or module ")
        }
        append_json(detail, diagnostic.path)
        detail.push(10u8)
        let sent = write_bytes(2u32, detail)
        return
    }
    if diagnostic.code > 4u32 {
        let position = Position {
            offset: diagnostic.offset,
            line: diagnostic.line,
            column: diagnostic.column,
        }
        report_location(diagnostic.path, position, diagnostic.code, diagnostic.message)
        return
    }
    var message: [u8] = []
    append_json(message, diagnostic.path)
    append_text(message, coordinate_separator)
    append_number(message, diagnostic.line)
    append_text(message, coordinate_separator)
    append_number(message, diagnostic.column)
    if diagnostic.code == 1u32 {
        append_text(message, malformed_message)
    } else if diagnostic.code == 3u32 {
        append_text(message, carriage_message)
    } else {
        append_text(message, forbidden_message)
        append_scalar(message, diagnostic.scalar)
        append_text(message, property_prefix)
        let scalar = diagnostic.scalar
        if scalar < 32u32 || (scalar >= 127u32 && scalar <= 159u32) {
            append_text(message, control_property)
        } else {
            append_text(message, ignorable_property)
        }
        append_text(message, property_suffix)
    }
    append_text(message, byte_prefix)
    append_number(message, diagnostic.offset)
    append_text(message, diagnostic_suffix)
    let written = write_bytes(2u32, message)
}

func report_location(path: [u8], position: Position, code: u32, detail: [u8]) {
    var message: [u8] = []
    append_json(message, path)
    append_text(message, coordinate_separator)
    append_number(message, position.line)
    append_text(message, coordinate_separator)
    append_number(message, position.column)
    append_text(message, lexer_error_prefix)
    append_number(message, code as u64)
    append_text(message, lexer_error_separator)
    append_text(message, detail)
    append_text(message, byte_prefix)
    append_number(message, position.offset)
    append_text(message, diagnostic_suffix)
    let written = write_bytes(2u32, message)
}

// The source link is valid until the caller retires this compilation.
func report_analysis(analysis: SemanticAnalysis, fallback: [u8]) {
    let diagnostic = analysis.diagnostic
    if diagnostic.code == 0u32 {
        let written = write_bytes(2u32, fallback)
        return
    }
    let file = analysis.diagnostic_source.child
    if file == null {
        report_location("<program>", diagnostic.position, diagnostic.code, diagnostic.message)
    } else {
        report_location(file!.path, diagnostic.position, diagnostic.code, diagnostic.message)
    }
    if diagnostic.code == 330u32 && len(analysis.lifetime_notes) != 0u64 {
        let written = write_bytes(2u32, analysis.lifetime_notes)
    }
}

// Only semantic modes discover imports. IR inspection does not require an entry.
ffi func compile_input(compilation: Compilation, path: [u8], library_mode: bool,
    ir_mode: bool, emit_mode: bool, header_only: bool, native_mode: bool, destination: [u8], inputs: [u8],
    roots: [RootInput]) -> bool {
    var library: [u8] = []
    var count = 0i64
    while count == 0i64 {
        library.resize(len(library) * 2 + 256)
        count = host_executable(ref library)
    }
    if count > 0i64 {
        library.truncate(count as u64)
        while len(library) > 0 && library[len(library) - 1] != 47u8 {
            library.truncate(len(library) - 1)
        }
        for byte in "stdlib" {
            library.push(byte)
        }
        library.push(0u8)
    }
    if count < 0i64 || host_path_kind(library) != 1 {
        let written = write_bytes(2u32, "error LYC007: Standard library directory is missing beside the compiler.\n")
        return false
    }
    library.truncate(len(library) - 1)
    let loaded = load_bound_program(compilation, path, library, roots)
    if loaded.code != 0u32 {
        report_input(loaded)
        return false
    }
    let analysis = SemanticAnalysis(compilation)
    match semantic_check(analysis, !library_mode) {
        Ok(value) => {}
        Err(error) => {
            if compilation.float_library is FloatLibrary.Requested {
                return false
            }
            let reason = error.message()
            report_analysis(analysis, f"error: IR construction or validation failed: {reason}\n")
            return false
        }
    }
    var header: [u8] = []
    var document: [u8] = []
    if ir_mode {
        ir_write_checked(analysis.ir.child!, document)
    } else if emit_mode {
        match emission_native(compilation, document, header, header_only) {
            Ok(ignored) => {}
            Err(error) => {
                report_analysis(analysis, "error: C emission failed.\n")
                return false
            }
        }
    } else {
        return true
    }
    if native_mode {
        if len(destination) == 0u64 {
            destination = default_executable(path, compilation.directory_input)
        }
        let result = publish_executable(compilation, destination, document, header, library, inputs)
        if result == -2 {
            let written = write_bytes(2u32, "error LYC006: Cannot clean up temporary files.\n")
        } else if result != 0 {
            let written = write_bytes(2u32, "error LYC006: Cannot produce executable.\n")
        }
        return result == 0
    }
    if header_only {
        return write_bytes(1u32, header)
    }
    // Publish the matching header before sending any C to stdout.
    if len(destination) != 0u64 && !save_native_header(destination, header) {
        let written = write_bytes(2u32, "error LYC006: Cannot write native header.\n")
        return false
    }
    return write_bytes(1u32, document)
}

func save_native_header(const path: [u8], const bytes: [u8]) -> bool {
    match std.io.create_file(path) {
        Ok(file) => {
            let progress = file.write_all(bytes)
            let closed = file.close()
            return progress.status.is_ok() && closed.is_ok()
        }
        Err(problem) => { return false }
    }
}

// One NUL per argv entry, never shell quoting. Join short switches to
// their operands and protect file names from option and response-file parsing.
func append_native_argument(var inputs: [u8], policy: [u8], operand: [u8]) {
    if len(policy) == 2u64 {
        inputs.push(policy[0])
        inputs.push(policy[1])
    } else if operand[0] == 45u8 || operand[0] == 64u8 {
        inputs.push(46u8)
        inputs.push(47u8)
    }
    for byte in operand {
        inputs.push(byte)
    }
    inputs.push(0u8)
}

// Remove only the final suffix of the basename, never a dotted directory.
func default_executable(path: [u8], directory_input: bool) -> [u8] {
    if directory_input {
        return "a.out"
    }
    var end = len(path)
    while end > 0u64 && path[end - 1u64] != 47u8 {
        end -= 1u64
        if path[end] == 46u8 {
            var name = copy path
            name.truncate(end)
            return name
        }
    }
    // A suffixless source must not become its own executable.
    return "a.out"
}

// Check the whole loaded closure, not just the spelling of the entry path.
ffi func publish_executable(compilation: Compilation, destination: [u8], document: [u8], header: [u8], library: [u8], inputs: [u8]) -> i32 {
    destination.push(0u8)
    var file = compilation.source_files.first
    while file != null {
        var terminated = copy file!.path
        terminated.push(0u8)
        if host_distinct_output(destination, terminated) == 0 {
            return -1
        }
        file = file!.sources.next
    }
    var arguments: [u8] = []
    if !source_adapters(library, arguments) {
        return -1
    }
    for byte in inputs {
        arguments.push(byte)
    }
    return host_build_executable(destination, document, header, arguments)
}

// A complete identifier excludes keywords, comments and even surrounding space.
func valid_root_name(probe: Compilation, binding: [u8]) -> bool {
    let argument = SourceFile(probe, "--bind")
    argument.bytes = copy binding
    let scan = argument.scan(false)
    if scan.code != 0u32 {
        return false
    }
    let lex = tokenize(argument)
    if lex.code != 0u32 {
        return false
    }
    for token in argument.tokens() {
        if !(token.kind is TokenKind.Identifier) {
            return false
        }
        return token.span.start.offset == 0u64 && token.span.byte_length == len(binding)
    }
    return false
}
