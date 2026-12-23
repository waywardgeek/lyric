package compiler
alias std.relations as relations

// Shared vocabulary only. The compilation owns sources; generated relationship
// cleanup destroys them and releases their buffers when the compilation dies.
// Emission layout is immutable compilation policy, independent of unsafe checks.
enum ClassLayout { Aos; Soa }

// One optional installed library. Only the driver starts a second attempt.
enum FloatLibrary { Deferred; Requested; Included }

class Compilation {
    // Fixed for one compilation; unsafe removes checks, never typing or ownership.
    unsafe_mode: bool
    debug_mode: bool
    optimization: i32
    float_library: FloatLibrary
    class_layout: ClassLayout
    // Directory programs select main.main, regardless of file order.
    directory_input: bool
    // Detach only isolated children. Destruction, unlike detachment, cascades.
    func remove_source(self, source: SourceFile) -> bool
    func remove_module(self, unit_module: SourceModule) -> bool
    func Compilation(self, types: CanonicalTypes, unsafe_mode: bool, debug_mode: bool, class_layout: ClassLayout)
}

// Bytes remain unchanged after loading. Spelling and offsets always refer here.
class SourceFile {
    path: string
    // Emission cache: C literal for the JSON path, valid while path stays fixed.
    site_path: [u8]
    bytes: [u8]
    func SourceFile(self, parent: Compilation, path: string)
    final func retire_analysis(self)
    // Load once before scanning; false means open/read/close failed.
    func load(self) -> bool
    // Validate without output first. Emission is permitted only after success.
    func scan(self, emit: bool) -> Diagnostic
    // Unicode request data bypasses source bans; validate all lines before emit.
    func inspect_unicode(self, emit: bool) -> bool
}
relation relations.DoublyLinkedList<Compilation:source_files, SourceFile:sources> owns

// Physical loading unit, not a package. Discovery appends in first-seen order.
class SourceModule {
    final func retire_analysis(self)
    directory: string
    // Directory role fixed at admission; imports inherit it.
    library: bool
    pub func get_hash(self) -> u64
    pub func key_equals(self, key: [u8]) -> bool
    func SourceModule(self, parent: Compilation, directory: string)
    // Reject changes across compilations and duplicate attachments atomically.
    func add_source(self, source: SourceFile) -> bool
    func remove_source(self, source: SourceFile) -> bool
    func add_importer(self, source: SourceFile) -> bool
}
relation relations.DoublyLinkedList<Compilation:modules, SourceModule:program> owns
relation relations.DoublyLinkedList<SourceModule:residents, SourceFile:resident> refs

// Temporary discovery extension. Search by normalized spelling only until
// the closure is complete. Neither this index nor an import owns a module.
class ModuleDiscovery {
    func ModuleDiscovery(self)
}
relation relations.HashIndex<ModuleDiscovery:directories, SourceModule:discovery, [u8]> refs

// Discovery owns the roots. Compilation keeps the modules after discovery
// ends; only their temporary links to the roots disappear.
class SourceTree {
    directory: [u8]
    bundled: bool
    func SourceTree(self, work: ModuleDiscovery, directory: [u8], bundled: bool)
}
relation relations.LinkedList<ModuleDiscovery:trees, SourceTree:work> owns
// Value-like driver input survives a compilation retry. An empty origin
// selects the application, whose directory depends on the entry path.
struct RootInput {
    origin: [u8]
    name: [u8]
    target: [u8]
}

// A name belongs to the importing tree's edge, never to the target.
// Either endpoint retiring removes the binding from both lists.
class SourceBinding {
    name: [u8]
    func SourceBinding(self, origin: SourceTree, target: SourceTree, name: [u8])
}
relation relations.DoublyLinkedList<SourceTree:dependencies, SourceBinding:origin> owns
relation relations.DoublyLinkedList<SourceTree:clients, SourceBinding:target> owns
relation relations.LinkedList<SourceTree:modules, SourceModule:tree> refs

// One direct dependency per distinct source and target, not per spelling.
// Neither endpoint owns the other. Losing either retires the dependency.
class ModuleImport {
    // First import of this target in this file. Zero means no parsed site.
    first_name_offset: u64
    final func retire_analysis(self)
    func ModuleImport(self, source: SourceFile, destination: SourceModule)
}
relation relations.DoublyLinkedList<SourceFile:imports, ModuleImport:importer> owns
relation relations.DoublyLinkedList<SourceModule:importers, ModuleImport:destination> owns
func source_imports(source: SourceFile, destination: SourceModule) -> bool

// Discover into an empty compilation. A failed attempt leaves it empty.
func load_program(program: Compilation, input: [u8]) -> Diagnostic
// Load both roots atomically. Only the program determines entry selection.
func load_with_library(program: Compilation, input: [u8], directory: [u8]) -> Diagnostic
func load_bound_program(program: Compilation, input: [u8], directory: [u8],
                        roots: [RootInput]) -> Diagnostic
func source_adapters(library: [u8], var arguments: [u8]) -> bool

// Value-like result: code zero means success. No source handle is retained.
struct Diagnostic {
    // Directory failures keep path for the loader and the import site for the CLI.
    import_site: [u8] = [],
    unbound_root: [u8] = [],
    // A failure outlives the source graph. Success needs no path allocation.
    path: [u8] = [],
    message: [u8] = [],
    code: u32,
    offset: u64,
    line: u64,
    column: u64,
    scalar: u32,
}

// Direct libc conversion at the requested width; bytes include the terminal zero.
extern "C" func host_scientific(bytes: ref [u8], start: u64, value: f64, precision: u32) -> u32
extern "C" func host_decimal(bytes: [u8], width: u32) -> f64

// OS boundary: counted bytes, no Unicode or diagnostic interpretation.
extern "C" func host_working_directory(buffer: ref [u8]) -> i64
extern "C" func host_executable(buffer: ref [u8]) -> i64
extern "C" func host_path_kind(path: [u8]) -> i32
// Paths include a terminal zero. Build returns -2 for cleanup failure.
extern "C" func host_distinct_output(output: [u8], source: [u8]) -> i32
extern "C" func host_build_executable(output: [u8], document: [u8], header: [u8], inputs: [u8]) -> i32
extern "C" func host_arg_count() -> u64
extern "C" func host_arg_size(index: u64) -> u64
extern "C" func host_arg_copy(index: u64, target: ref [u8]) -> i32
extern "C" func host_write(channel: u32, bytes: [u8]) -> i32
extern "C" func host_status(status: i32) -> i32

// Value-like decoder result. Width zero means malformed UTF-8 at this byte.
struct DecodedScalar {
    value: u32
    width: u64
}
func decode(bytes: [u8], offset: u64) -> DecodedScalar
func forbidden(value: u32) -> bool
func append_scientific(var target: [u8], value: f64, kind: ScalarKind)
func append_number(var target: [u8], value: u64)
func append_text(var target: [u8], const text: [u8])
func append_json(var target: [u8], text: [u8])
func append_position(var target: [u8], offset: u64, line: u64, column: u64)
func write_bytes(channel: u32, bytes: [u8]) -> bool

func append_scalar(var target: [u8], scalar: u32)

func append_json_span(var target: [u8], text: [u8], start: u64, length: u64)

// The root retains no file; a top-level declaration reaches its source through it.
relation relations.OneToOne<SourceFile:syntax_root, SyntaxNode:root_source> refs
// Temporary during semantic checking. Keep checked Err inputs with the
// file owning their offsets until all factory bodies have been bound.
relation relations.TailLinked<SourceFile:pending_errors, SyntaxNode:error_site> refs
