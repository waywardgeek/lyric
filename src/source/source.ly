package compiler
import common

// Permanent formatting bytes; no per-record literal allocation.
const scalar_prefix: [u8] = "{\"kind\":\"scalar\""
const length_key: [u8] = ",\"byteLength\":"
const scalar_key: [u8] = ",\"scalar\":\"U+"
const scalar_suffix: [u8] = "\"}\n"
const end_prefix: [u8] = "{\"kind\":\"end\""
const record_suffix: [u8] = "}\n"

func Compilation.Compilation(self, types: CanonicalTypes, unsafe_mode: bool, debug_mode: bool, class_layout: ClassLayout) {
    self.unsafe_mode = unsafe_mode
    self.debug_mode = debug_mode
    self.optimization = 0
    self.float_library = FloatLibrary.Deferred
    self.class_layout = class_layout
    self.directory_input = false
    types.compilations.prepend(self)
}

func SourceFile.SourceFile(self, parent: Compilation, path: string) {
    self.path = copy path
    self.site_path = []
    self.bytes = []
    source_retire_analysis(parent)
    parent.source_files.append(self)
}

func SourceModule.SourceModule(self, parent: Compilation, directory: string) {
    self.directory = copy directory
    self.library = false
    source_retire_analysis(parent)
    parent.modules.append(self)
}

func Compilation.remove_source(self, source: SourceFile) -> bool {
    if (source.sources.parent != self || source.resident.parent != null ||
        source.imports.first != null) {
        return false
    }
    source_retire_analysis(self)
    self.source_files.remove(source)
    return true
}

func Compilation.remove_module(self, unit_module: SourceModule) -> bool {
    if (unit_module.program.parent != self || unit_module.residents.first != null ||
        unit_module.importers.first != null) {
        return false
    }
    source_retire_analysis(self)
    self.modules.remove(unit_module)
    return true
}

func SourceModule.add_source(self, source: SourceFile) -> bool {
    let owner = self.program.parent
    if owner == null || source.sources.parent != owner || source.resident.parent != null {
        return false
    }
    source_retire_analysis(self.program.parent)
    self.residents.append(source)
    return true
}

func SourceModule.remove_source(self, source: SourceFile) -> bool {
    if source.resident.parent != self {
        return false
    }
    source_retire_analysis(self.program.parent)
    self.residents.remove(source)
    return true
}

func source_imports(source: SourceFile, destination: SourceModule) -> bool {
    for edge in source.imports() {
        if edge.destination.parent == destination {
            return true
        }
    }
    return false
}

func SourceModule.add_importer(self, source: SourceFile) -> bool {
    let owner = self.program.parent
    if owner == null || source.sources.parent != owner || source_imports(source, self) {
        return false
    }
    let _ = ModuleImport(source, self)
    return true
}

func ModuleImport.ModuleImport(self, source: SourceFile, destination: SourceModule) {
    self.first_name_offset = 0u64
    source_retire_analysis(destination.program.parent)
    source.imports.append(self)
    destination.importers.append(self)
}

func SourceFile.load(self) -> bool {
    match std.io.open_file(self.path) {
        Ok(file) => {
            var buffer: [u8] = []
            buffer.resize(65536u64)
            var finished = false
            var success = true
            while !finished {
                match file.read(buffer) {
                    Ok(count) => {
                        if count == 0u64 {
                            finished = true
                        } else {
                            var index = 0u64
                            while index < count {
                                self.bytes.push(buffer[index])
                                index = index + 1u64
                            }
                        }
                    }
                    Err(error) => {
                        success = false
                        finished = true
                    }
                }
            }
            let closed = file.close()
            return success && closed.is_ok()
        }
        Err(error) => {
            return false
        }
    }
}

func decode(bytes: [u8], offset: u64) -> DecodedScalar {
    let first = bytes[offset] as u32
    if first < 128u32 {
        return DecodedScalar { value: first, width: 1u64 }
    }
    var width = 0u64
    var value = 0u32
    var minimum = 0u32
    if first >= 194u32 && first <= 223u32 {
        width = 2u64
        value = first - 192u32
        minimum = 128u32
    } else if first >= 224u32 && first <= 239u32 {
        width = 3u64
        value = first - 224u32
        minimum = 2048u32
    } else if first >= 240u32 && first <= 244u32 {
        width = 4u64
        value = first - 240u32
        minimum = 65536u32
    } else {
        return DecodedScalar { value: 0u32, width: 0u64 }
    }
    if len(bytes) - offset < width {
        return DecodedScalar { value: 0u32, width: 0u64 }
    }
    var index = 1u64
    while index < width {
        let next = bytes[offset + index] as u32
        if next < 128u32 || next > 191u32 {
            return DecodedScalar { value: 0u32, width: 0u64 }
        }
        value = value * 64u32 + next - 128u32
        index = index + 1u64
    }
    if value < minimum || value > 1114111u32 || (value >= 55296u32 && value <= 57343u32) {
        return DecodedScalar { value: 0u32, width: 0u64 }
    }
    return DecodedScalar { value: value, width: width }
}

func forbidden(value: u32) -> bool {
    var index = 0u64
    while index < len(forbidden_ranges) {
        if value < forbidden_ranges[index] {
            return false
        }
        if value <= forbidden_ranges[index + 1u64] {
            return true
        }
        index = index + 2u64
    }
    return false
}

func SourceFile.scan(self, emit: bool) -> Diagnostic {
    var offset = 0u64
    var line = 1u64
    var column = 1u64
    var output: [u8] = []
    while offset < len(self.bytes) {
        let decoded = decode(self.bytes, offset)
        if decoded.width == 0u64 {
            return Diagnostic {
                path: copy self.path,
                code: 1u32,
                offset: offset,
                line: line,
                column: column,
                scalar: 0u32,
            }
        }
        let scalar = decoded.value
        var width = decoded.width
        var newline = false
        if scalar == 13u32 {
            if offset + 1u64 >= len(self.bytes) || self.bytes[offset + 1u64] != 10u8 {
                return Diagnostic {
                    path: copy self.path,
                    code: 3u32,
                    offset: offset,
                    line: line,
                    column: column,
                    scalar: scalar,
                }
            }
            width = 2u64
            newline = true
        } else if scalar == 10u32 {
            newline = true
        } else if forbidden(scalar) {
            return Diagnostic {
                path: copy self.path,
                code: 2u32,
                offset: offset,
                line: line,
                column: column,
                scalar: scalar,
            }
        }
        if emit {
            output.truncate(0u64)
            append_text(output, scalar_prefix)
            append_position(output, offset, line, column)
            append_text(output, length_key)
            append_number(output, width)
            append_text(output, scalar_key)
            if newline {
                append_scalar(output, 10u32)
            } else {
                append_scalar(output, scalar)
            }
            append_text(output, scalar_suffix)
            if !write_bytes(1u32, output) {
                return Diagnostic {
                    path: copy self.path,
                    code: 4u32,
                    offset: offset,
                    line: line,
                    column: column,
                    scalar: 0u32,
                }
            }
        }
        offset = offset + width
        if newline {
            line = line + 1u64
            column = 1u64
        } else {
            column = column + 1u64
        }
    }
    if emit {
        output.truncate(0u64)
        append_text(output, end_prefix)
        append_position(output, offset, line, column)
        append_text(output, record_suffix)
        if !write_bytes(1u32, output) {
            return Diagnostic {
                path: copy self.path,
                code: 4u32,
                offset: offset,
                line: line,
                column: column,
                scalar: 0u32,
            }
        }
    }
    return Diagnostic {
        code: 0u32,
        offset: offset,
        line: line,
        column: column,
        scalar: 0u32,
    }
}

func ModuleDiscovery.ModuleDiscovery(self) {}

func SourceTree.SourceTree(self, work: ModuleDiscovery, directory: [u8], bundled: bool) {
    self.bundled = bundled
    self.directory = copy directory
    work.trees.prepend(self)
}

pub func SourceModule.get_hash(self) -> u64 {
    return self.directory.get_hash()
}

pub func SourceModule.key_equals(self, key: [u8]) -> bool {
    return self.directory.equals(key)
}

// Strip a final component, stopping at the filesystem root.
func source_parent(var path: [u8]) {
    var end = len(path)
    while end > 1u64 && path[end - 1u64] != 47u8 {
        end -= 1u64
    }
    if end > 1u64 {
        end -= 1u64
    }
    path.truncate(end)
}

// Base is absolute and normalized. Resolve components lexically, not through
// symlinks. Empty output signals an invalid path; root itself is always '/'.
func source_path(const base: [u8], const name: [u8]) -> [u8] {
    var path = copy base
    if len(name) != 0u64 && name[0] == 47u8 {
        path = "/"
    }
    var i = 0u64
    while i < len(name) {
        let start = i
        while i < len(name) && name[i] != 47u8 {
            if name[i] == 0u8 {
                return []
            }
            i += 1u64
        }
        let size = i - start
        if size == 2u64 && name[start] == 46u8 && name[start + 1u64] == 46u8 {
            source_parent(path)
        } else if size != 0u64 && !(size == 1u64 && name[start] == 46u8) {
            if len(path) > 1u64 {
                path.push(47u8)
            }
            var j = start
            while j < i {
                path.push(name[j])
                j += 1u64
            }
        }
        i += 1u64
    }
    return path
}

ffi func source_absolute(const input: [u8]) -> [u8] {
    if len(input) == 0u64 {
        return []
    }
    var base: [u8] = []
    if input[0] != 47u8 {
        var capacity_hint = 256u64
        do {
            base.resize(capacity_hint)
            let count = host_working_directory(ref base)
            if count < 0i64 {
                return []
            }
            base.truncate(count as u64)
            capacity_hint *= 2u64
        } while count == 0i64
    }
    return source_path(base, input)
}

func source_result(code: u32) -> Diagnostic {
    return Diagnostic { code: code, offset: 0u64, line: 1u64, column: 1u64, scalar: 0u32 }
}

func source_error(source: SourceFile, code: u32, position: Position, message: [u8]) -> Diagnostic {
    return Diagnostic {
        path: copy source.path, message: copy message, code: code,
        offset: position.offset, line: position.line, column: position.column, scalar: 0u32
    }
}

ffi func source_kind(path: [u8]) -> i32 {
    var terminated = copy path
    terminated.push(0u8)
    return host_path_kind(terminated)
}

// Publish before visiting: even a cycle back to a single-file root finds
// the original module, never a request to enumerate its neighbors.
func source_admit(program: Compilation, work: ModuleDiscovery, tree: SourceTree, directory: [u8], library: bool) -> SourceModule? {
    if len(directory) == 0u64 {
        return null
    }
    let existing = work.directories.get(directory)
    if existing != null {
        if existing!.library != library || existing!.tree.parent != tree {
            return null
        }
        return existing
    }
    let admitted = SourceModule(program, directory)
    admitted.library = library
    if !work.directories.try_insert(admitted, directory) {
        return null
    }
    tree.modules.prepend(admitted)
    return admitted
}

func source_visit(work: ModuleDiscovery, owner: SourceModule, path: [u8]) -> Diagnostic {
    let program = owner.program.parent!
    let source = SourceFile(program, path)
    if !owner.add_source(source) || !source.load() {
        return source_result(4u32)
    }
    let scan = source.scan(false)
    if scan.code != 0u32 {
        return scan
    }
    let lex = tokenize(source)
    if lex.code != 0u32 {
        return source_error(source, lex.code, lex.position, lex.message)
    }
    let parsed = parse_input(source, false, true)
    if parsed.code != 0u32 {
        return source_error(source, parsed.code, parsed.position, parsed.message)
    }

    var cursor = source.syntax_root.child!.children.first
    while cursor != null {
        let declaration: SyntaxNode = cursor!
        if declaration.kind is SyntaxKind.Import {
            // Only identifier spans contribute bytes; dots separate directories.
            var tree = owner.tree.parent!
            var part = declaration.children.first
            let prefix: SyntaxNode = part!
            let destination = source_dependency(tree, source, prefix)
            if destination != null {
                tree = destination!
                part = prefix.parent.next
            }
            var directory = copy tree.directory
            while part != null {
                let name: SyntaxNode = part!
                if len(directory) > 1u64 { directory.push(47u8) }
                var i = name.text_offset
                let end = i + name.text_length
                while i < end {
                    directory.push(source.bytes[i])
                    i += 1u64
                }
                part = name.parent.next
            }
            let target = source_admit(program, work, tree, directory, owner.library)
            if target == null {
                return source_result(4u32)
            }
            // The checked attachment already searches for duplicates. Only
            // classify a refusal: repeated imports fold, other failures stop.
            let attached = target!.add_importer(source)
            if attached {
                source.imports.last!.first_name_offset = prefix.text_offset
            } else if !source_imports(source, target!) {
                return source_result(4u32)
            }
        }
        cursor = declaration.parent.next
    }
    return source_result(0u32)
}

func source_names(directory: [u8], suffix: [u8], var names: [[u8]]) -> Status {
    let stream = std.io.open_directory(directory)?
    do {
        let more = match stream.next()? {
            Entry(entry) => {
                let n = len(entry.name)
                var matches = !entry.is_directory && n >= len(suffix)
                var i = 0u64
                while matches && i < len(suffix) {
                    matches = entry.name[n - len(suffix) + i] == suffix[i]
                    i += 1u64
                }
                if matches {
                    names.push(copy entry.name)
                }
                true
            }
            End => { false }
        }
    } while more
    return stream.close()
}

// Sort positions, not owned strings. The max heap occupies the unsorted prefix.
func source_sift(names: [[u8]], order: [u64], start: u64, limit: u64) {
    var parent_index = start
    let saved = order[start]
    while parent_index < limit / 2u64 {
        var child = parent_index * 2u64 + 1u64
        let right = child + 1u64
        if right < limit && names[order[child]].less(names[order[right]]) {
            child = right
        }
        if !names[saved].less(names[order[child]]) {
            order[parent_index] = saved
            return
        }
        order[parent_index] = order[child]
        parent_index = child
    }
    order[parent_index] = saved
}

func source_order(names: [[u8]]) -> [u64] {
    var order: [u64] = []
    while len(order) < len(names) {
        order.push(len(order))
    }
    var start = len(order) / 2u64
    while start != 0u64 {
        start -= 1u64
        source_sift(names, order, start, len(order))
    }
    var limit = len(order)
    while limit > 1u64 {
        limit -= 1u64
        let largest = order[0]
        order[0] = order[limit]
        order[limit] = largest
        source_sift(names, order, 0u64, limit)
    }
    return order
}

// Append absolute, NUL-delimited cc arguments. An alternate installation
// without a native directory needs no adapters. Other failures stop linking.
func source_adapters(library: [u8], var arguments: [u8]) -> bool {
    let directory = source_path(library, "native")
    let kind = source_kind(directory)
    if kind == -2 {
        return true
    }
    if kind != 1 {
        return false
    }
    var names: [[u8]] = []
    // Fiber programs include the private runtime from the installed library.
    for byte in "-I" {
        arguments.push(byte)
    }
    for byte in directory {
        arguments.push(byte)
    }
    arguments.push(0u8)
    let status = source_names(directory, ".c", names)
    if !status.is_ok() {
        return false
    }
    for index in source_order(names) {
        let path = source_path(directory, names[index])
        if source_kind(path) != 0 {
            return false
        }
        for byte in path {
            arguments.push(byte)
        }
        arguments.push(0u8)
    }
    return true
}

// Only a failed directory listing needs the spelling. Use the first edge's
// recorded site, not another resolution that might select a different import.
func source_import_failure(owner: SourceModule) -> Diagnostic {
    var failure = source_result(4u32)
    let first_edge = owner.importers.first
    if first_edge == null || owner.library {
        return failure
    }
    let edge = first_edge!
    let source = edge.importer.parent!
    let origin = source.resident.parent!.tree.parent!
    for declaration in source.syntax_root.child!.children() {
        if declaration.kind is SyntaxKind.Import {
            let prefix = declaration.children.first!
            if prefix.text_offset == edge.first_name_offset {
                failure.import_site = copy source.path
                failure.offset = prefix.text_offset
                failure.line = prefix.span.start.line
                failure.column = prefix.span.start.column
                for component in declaration.children() {
                    if len(failure.message) != 0u64 {
                        failure.message.push(46u8)
                    }
                    var index = component.text_offset
                    while index < component.text_offset + component.text_length {
                        failure.message.push(source.bytes[index])
                        index += 1u64
                    }
                }
                if origin == owner.tree.parent {
                    failure.unbound_root = copy origin.directory
                }
                return failure
            }
        }
    }
    return failure
}

func source_directory(work: ModuleDiscovery, owner: SourceModule) -> Diagnostic {
    var names: [[u8]] = []
    let status = source_names(owner.directory, ".ly", names)
    if !status.is_ok() {
        return source_import_failure(owner)
    }
    for index in source_order(names) {
        let path = source_path(owner.directory, names[index])
        let kind = source_kind(path)
        if kind < 0 {
            return source_result(4u32)
        }
        if kind == 0 {
            let result = source_visit(work, owner, path)
            if result.code != 0u32 {
                return result
            }
        }
    }
    return source_result(0u32)
}

func source_discover(program: Compilation, work: ModuleDiscovery, input: [u8], library: bool, initial: [u8], bundled: SourceTree?,
                     roots: [RootInput]) -> Diagnostic {
    let path = source_absolute(input)
    let kind = source_kind(path)
    if kind < 0 || (library && kind == 0) {
        // Report the caller's spelling, not the absolute path used for lookup.
        var failure = source_result(4u32)
        failure.path = copy input
        if kind == -2 {
            failure.message = "Cannot find source file or module directory"
        }
        return failure
    }
    var root = copy path
    if kind == 0 {
        source_parent(root)
    }
    // A deferred library module starts below its import root.
    let first = source_path(root, initial)
    // The deferred float pass shares the existing bundled tree.
    let tree = if bundled != null {
        bundled!
    } else {
        SourceTree(work, root, false)
    }
    if len(roots) != 0u64 {
        let configured = source_configure(work, tree, roots)
        if configured.code != 0u32 {
            return configured
        }
    }
    var cursor = source_admit(program, work, tree, first, library)
    if cursor == null {
        var conflict = source_result(4u32)
        conflict.path = copy first
        return conflict
    }
    if kind == 0 {
        let result = source_visit(work, cursor!, path)
        if result.code != 0u32 {
            return result
        }
        cursor = cursor!.program.next
    }
    // The owning list doubles as a FIFO. Visit before reading the successor:
    // an import in the last file can extend the list.
    while cursor != null {
        var result = source_directory(work, cursor!)
        if result.code != 0u32 {
            if result.code == 4u32 && cursor!.tree.parent != tree {
                result.code = 9u32
            }
            if len(result.path) == 0 {
                result.path = copy cursor!.directory
            }
            return result
        }
        cursor = cursor!.program.next
    }
    if !library {
        program.directory_input = kind != 0
    }
    return source_result(0u32)
}

func load_program(program: Compilation, input: [u8]) -> Diagnostic {
    return source_load_roots(program, input, false, "", [])
}

func load_with_library(program: Compilation, input: [u8], directory: [u8]) -> Diagnostic {
    return source_load_roots(program, input, true, directory, [])
}

func load_bound_program(program: Compilation, input: [u8], directory: [u8],
                        roots: [RootInput]) -> Diagnostic {
    return source_load_roots(program, input, true, directory, roots)
}

func source_load_roots(program: Compilation, input: [u8],
                       include_library: bool, directory: [u8], roots: [RootInput]) -> Diagnostic {
    if program.source_files.first != null || program.modules.first != null {
        return source_result(4u32)
    }
    let work = ModuleDiscovery()
    // Share directory identity, not the import root or the queue cursor.
    var result = source_result(0u32)
    if include_library {
        let bundled = SourceTree(work, source_absolute(directory), true)
        result = source_discover(program, work, directory, true, "", bundled, [])
        if result.code == 0u32 && program.float_library is FloatLibrary.Included {
            result = source_discover(program, work, directory, true, "float", bundled, [])
        }
    }
    if result.code == 0u32 {
        result = source_discover(program, work, input, false, "", null, roots)
    }
    work.destroy()
    if result.code != 0u32 {
        while program.source_files.first != null {
            program.source_files.first!.destroy()
        }
        while program.modules.first != null {
            program.modules.first!.destroy()
        }
    }
    return result
}

// Even a file with no current package may have contributed checked facts.
// Retire the whole run before generated cleanup detaches the source.
func SourceFile.retire_analysis(self) {
    source_retire_analysis(self.sources.parent)
}

func SourceModule.retire_analysis(self) {
    source_retire_analysis(self.program.parent)
}

func ModuleImport.retire_analysis(self) {
    let target = self.destination.parent
    if target != null {
        source_retire_analysis(target!.program.parent)
    }
}

// Visibility depends on the entire graph. After validation but before a
// mutation, retire the old answer. Final hooks run before generated unlinking;
// a cascade can reach this helper again after the first hook cleared the link.
func source_retire_analysis(program: Compilation?) {
    if program != null {
        let analysis = program!.analysis.child
        if analysis != null {
            analysis!.destroy()
        }
    }
}

func SourceBinding.SourceBinding(self, origin: SourceTree, target: SourceTree, name: [u8]) {
    self.name = copy name
    origin.dependencies.append(self)
    target.clients.append(self)
}

func source_dependency(tree: SourceTree, source: SourceFile, prefix: SyntaxNode) -> SourceTree? {
    for edge in tree.dependencies() {
        if len(edge.name) == prefix.text_length {
            var i = 0u64
            while i < prefix.text_length && source.bytes[prefix.text_offset + i] == edge.name[i] {
                i += 1u64
            }
            if i == prefix.text_length {
                return edge.target.parent
            }
        }
    }
    return null
}

// Normalized paths identify trees. Binding policy is checked separately.
func source_tree(work: ModuleDiscovery, path: [u8]) -> SourceTree? {
    for candidate in work.trees() {
        if candidate.directory == path {
            return candidate
        }
    }
    return null
}

func source_refusal(path: [u8]) -> Diagnostic {
    var refused = source_result(9u32)
    refused.path = copy path
    return refused
}

func source_configure(work: ModuleDiscovery, app: SourceTree, roots: [RootInput]) -> Diagnostic {
    // Establish target identity before resolving origins, regardless of option order.
    for ref spec in roots {
        let path = source_absolute(spec.target)
        if source_kind(path) != 1 || path == app.directory {
            return source_refusal(path)
        }
        let existing = source_tree(work, path)
        if existing == null {
            let added = SourceTree(work, path, false)
        } else if existing!.bundled {
            return source_refusal(path)
        }
    }
    for ref spec in roots {
        let origin_path = source_absolute(spec.origin)
        let found = source_tree(work, origin_path)
        if found == null || found!.bundled {
            return source_refusal(origin_path)
        }
        let origin = found!
        let target = source_tree(work, source_absolute(spec.target))!
        let local_path = source_path(origin.directory, spec.name)
        let local_kind = source_kind(local_path)
        if local_kind == 1 {
            var collision = source_result(8u32)
            collision.path = copy local_path
            return collision
        }
        if local_kind == -1 || origin == target {
            return source_refusal(local_path)
        }
        for edge in origin.dependencies() {
            if edge.name == spec.name {
                return source_refusal(local_path)
            }
        }
        let attached = SourceBinding(origin, target, spec.name)
    }
    return source_result(0u32)
}
