package compiler
import "common"

pub func GenericSpecialization.get_hash(self) -> u64 {
    return self.hash_value
}

pub func GenericSpecialization.key_equals(self, key: TypeKey) -> bool {
    if len(self.arguments) != len(key.parts) {
        return false
    }
    var index = 0u64
    for part in key.parts {
        if self.arguments[index] != part {
            return false
        }
        index += 1u64
    }
    return true
}

// Copy only parser data. Walk both parent chains in lockstep; neither
// recursion nor a stack of pending siblings is necessary. Omit only the
// template's own binders, not generic calls inside the copied body.
value class SyntaxNode {
    func copy_template(self) -> SyntaxNode {
        let result = SyntaxNode(self.kind, copy self.span, self.text_offset, self.text_length, self.has_text)
        var source = self
        var target = result
        while true {
            var next = source.children.first
            while next == null || (source == self && next!.kind is SyntaxKind.TypeParameters) {
                if next == null {
                    if source == self {
                        return result
                    }
                    next = source.parent.next
                    source = source.parent.parent!
                    target = target.parent.parent!
                } else {
                    let binders: SyntaxNode = next!
                    next = binders.parent.next
                }
            }
            source = next!
            let child = SyntaxNode(source.kind, copy source.span, source.text_offset, source.text_length, source.has_text)
            target.children.append(child)
            target = child
        }
        return result
    }
}

func semantic_expand_producer(analysis: SemanticAnalysis, producer: SemanticSymbol,
    site: SyntaxNode) -> GeneratorExpansion? {
    // A published analysis is frozen. Retire it as a whole before rechecking.
    if (analysis.ir.child != null || analysis.global_scope.child == null ||
        !(site.kind is SyntaxKind.For) || site.expansion.child != null ||
        !(producer.kind is SymbolKind.Function) || producer.expansion.parent != null ||
        producer.scope.parent == null || producer.scope.parent!.analysis.parent != analysis ||
        producer.declaration.first == null || producer.declaring_source.parent == null) {
        return null
    }
    // The enclosing function can itself be a clone. Check its actual owner,
    // not the file named in the copied source span.
    let caller = semantic_statement_function(site)
    if (caller == null || caller!.scope.parent == null ||
        caller!.scope.parent!.analysis.parent != analysis) {
        return null
    }
    return GeneratorExpansion(analysis, producer, site)
}

func GeneratorExpansion.GeneratorExpansion(self, analysis: SemanticAnalysis, producer: SemanticSymbol, site: SyntaxNode) {
    analysis.expansions.prepend(self)
    producer.expansions.prepend(self)
    site.expansion.insert(self)
    let hidden = SemanticScope(analysis, null, null, null)
    self.owned_scopes.append(hidden)
    var definition = producer.implementation.child
    if definition == null {
        definition = producer.declaration.first
    }
    let root = definition!.copy_template()
    let function = SemanticSymbol(hidden, root, producer.name, SymbolKind.Function, producer.semantic_type, false)
    self.declaration.insert(function)
    let source = semantic_body_source(producer)
    source.body_owners.prepend(function)

    // Top-level producers resolve names in their own package, never in
    // the consuming block or in the private scope that hides this clone.
    var outer = semantic_package_scope(source)
    let application = producer.application.parent
    if application != null {
        // Share only type aliases. Each site has independent cursor storage.
        outer = application!.aliases.child!
    }
    let inputs = SemanticScope(analysis, outer, function, null)
    self.owned_scopes.append(inputs)
    let instance = producer.specialization.parent
    if instance != null {
        semantic_bind_arguments(instance!, producer.declaring_source.parent!, inputs)
    }
}

// Only a selected producer has a complete signature. Reuse its canonical
// types, but associate each parameter with this clone's syntax and scope.
func semantic_expansion_parameters(expansion: GeneratorExpansion) {
    let function = expansion.declaration.child!
    let scope = function.function_scope.child!
    let producer = expansion.producer.parent!
    var formal = producer.parameters.first
    if formal == null {
        return
    }
    let root: SyntaxNode = function.declaration.first!
    var part: SyntaxNode = root.children.first!
    while !(part.kind is SyntaxKind.Parameters) {
        part = part.parent.next!
    }
    for node in part.children() {
        let original = formal!
        let parameter = SemanticSymbol(scope, node, original.name, SymbolKind.Parameter,
            original.semantic_type, false)
        parameter.acquisition = original.acquisition
        parameter.read_only_storage = original.read_only_storage
        semantic_declare_view(parameter, original.participant_view.parent)
        function.parameters.append(parameter)
        formal = original.parameter_function.next
    }
}

func GenericSpecialization.GenericSpecialization(self, analysis: SemanticAnalysis, template: SemanticSymbol,
    key: TypeKey, depth: u64) {
    self.arguments = copy key.parts
    self.hash_value = key.get_hash()
    self.depth = depth
    let inserted = template.instances.try_insert(self, key)
    assert(inserted)
    analysis.instances.append(self)
    let scope = SemanticScope(analysis, null, null, null)
    self.owned_scopes.append(scope)
    let primary = template.declaration.first!
    let root = primary.copy_template()
    let source = template.declaring_source.parent!
    if semantic_nominal_template(template.kind) {
        // Only split classes need scratch storage. Each declaration membership
        // retains its counted root after this constructor releases its copies.
        var contributions: [SyntaxNode] = []
        if template.kind is SymbolKind.ClassTemplate {
            // The primary is already copied. Keep a counted cursor while
            // cloning each remaining header, in declaration order.
            var next = primary.declared_symbol.next
            while next != null {
                let original: SyntaxNode = next!
                contributions.push(original.copy_template())
                next = original.declared_symbol.next
            }
        }
        // Publish identity before resolving fields. A recursive application
        // with this same key must reach layout checking, not clone again.
        let table = analysis.compilation.parent!.types.parent!
        let nominal = canonical_nominal(table, root, template.name)
        let kind = if template.kind is SymbolKind.StructTemplate {
            SymbolKind.Struct
        } else if template.kind is SymbolKind.ClassTemplate {
            SymbolKind.Class
        } else {
            SymbolKind.Enum
        }
        let concrete = SemanticSymbol(scope, root, template.name, kind, nominal, false)
        concrete.counted_class = template.counted_class
        concrete.permanent_class = template.permanent_class
        for contribution in contributions {
            concrete.declaration.append(contribution)
        }
        nominal.class_symbol.insert(concrete)
        self.declaration.insert(concrete)
        let members = SemanticScope(analysis, template.scope.parent!, concrete, null)
        self.owned_scopes.append(members)
        semantic_bind_arguments(self, source, members)
    } else {
        let function = SemanticSymbol(scope, root, template.name, SymbolKind.Function, template.semantic_type, false)
        self.declaration.insert(function)
    }
    source.body_owners.prepend(self.declaration.child!)
}

// A template need not be instantiated. Compare the two ordered headers now,
// leaving actual type equality to the concrete signature checker.
func semantic_same_header(source: SourceFile, contract: SyntaxNode,
    file: SourceFile, body: SyntaxNode) -> bool {
    // Callable kind is known before any element type is substituted.
    if semantic_generator(source, contract) != semantic_generator(file, body) {
        return false
    }
    let contract_name: SyntaxNode = contract.children.first!
    let body_name: SyntaxNode = body.children.first!
    var expected = contract_name.parent.next
    var supplied = body_name.parent.next
    while expected != null {
        let group: SyntaxNode = expected!
        let types = group.kind is SyntaxKind.TypeParameters
        if !types && !(group.kind is SyntaxKind.Parameters) {
            return false
        }
        if supplied == null {
            return false
        }
        let other: SyntaxNode = supplied!
        if ((types && !(other.kind is SyntaxKind.TypeParameters)) ||
            (!types && !(other.kind is SyntaxKind.Parameters))) {
            return false
        }
        var left = group.children.first
        var right = other.children.first
        while left != null && right != null {
            let first: SyntaxNode = left!
            let second: SyntaxNode = right!
            if semantic_name(source, first) != semantic_name(file, second) {
                return false
            }
            if !types {
                if first.children.get_count() != 1 || second.children.get_count() != 1 {
                    return false
                }
                let a: SyntaxNode = first.children.first!
                let b: SyntaxNode = second.children.first!
                let x = semantic_acquisition(source, a)
                let y = semantic_acquisition(file, b)
                if (!semantic_matching_mode(x, y) || semantic_read_only_parameter(source, a, x) !=
                    semantic_read_only_parameter(file, b, y)) {
                    return false
                }
            }
            left = first.parent.next
            right = second.parent.next
        }
        if left != null || right != null {
            return false
        }
        if !types {
            return true
        }
        expected = group.parent.next
        supplied = other.parent.next
    }
    return false
}

func semantic_template_body(analysis: SemanticAnalysis, file: SourceFile,
    template: SemanticSymbol, body: SyntaxNode) -> Result<unit> {
    if !semantic_available(file, template) {
        return Result<unit>.Err(semantic_error(analysis, file, body.span.start,
            301u32, "The implementation must import its declaration."))
    }
    let source = template.declaring_source.parent!
    if (template.implementation.child != null ||
        !semantic_same_header(source, template.declaration.first!, file, body)) {
        return Result<unit>.Err(semantic_error(analysis, file, body.span.start,
            342u32, "Expected one matching generic implementation."))
    }
    template.implementation.insert(body)
    file.implementations.prepend(template)
    return Result<unit>.Ok(())
}

// Check names even when no call ever requests a concrete body. The template
// scope has no runtime parameters and is not on the concrete lookup path.
func semantic_template(analysis: SemanticAnalysis, source: SourceFile, declaration: SyntaxNode) -> Result<unit> {
    let template = declaration.declared_symbol.parent!
    let scope = SemanticScope(analysis, template.scope.parent!, template, null)
    let template_name: SyntaxNode = declaration.children.first!
    var current = template_name.parent.next
    while current != null {
        let group: SyntaxNode = current!
        if group.kind is SyntaxKind.TypeParameters || group.kind is SyntaxKind.Parameters {
            for node in group.children() {
                let name = semantic_name(source, node)
                semantic_unique(analysis, source, scope, node, name)?
                if group.kind is SyntaxKind.TypeParameters {
                    let binder = SemanticSymbol(scope, node, name, SymbolKind.Type, null, false)
                } else {
                    let annotation = node.children.first
                    if annotation == null {
                        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
                    }
                    let parameter = SemanticSymbol(scope, node, name, SymbolKind.Parameter, null, false)
                    parameter.acquisition = semantic_acquisition(source, annotation!)
                    template.parameters.append(parameter)
                }
            }
        } else if (!(group.kind is SyntaxKind.ResultType) && !(group.kind is SyntaxKind.Block) &&
            !(group.kind is SyntaxKind.Visibility) && !(group.kind is SyntaxKind.Where)) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, group))
        }
        current = group.parent.next
    }
    if semantic_body(template) == null {
        return Result<unit>.Err(semantic_error(analysis, source, declaration.span.start,
            342u32, "Missing generic implementation."))
    }
    return Result<unit>.Ok(())
}

func semantic_nominal_template(kind: SymbolKind) -> bool {
    return (kind is SymbolKind.ClassTemplate || kind is SymbolKind.StructTemplate ||
        kind is SymbolKind.EnumTemplate)
}

// A counted class carries its policy before the parameter list.
value class SyntaxNode {
    func nominal_parameters(self) -> SyntaxNode? {
        var first = self.children.first
        if first != null && first!.kind is SyntaxKind.Modifier {
            let modifier: SyntaxNode = first!
            first = modifier.parent.next
        }
        if first != null && first!.kind is SyntaxKind.TypeParameters {
            return first
        }
        return null
    }
}

// Contributions may be in different files. Compare names, not source offsets.
func semantic_same_parameters(previous: SemanticSymbol, file: SourceFile, root: SyntaxNode) -> bool {
    let earlier = previous.declaration.first!.nominal_parameters()
    let later = root.nominal_parameters()
    if earlier == null || later == null {
        return earlier == null && later == null
    }
    let original = previous.declaring_source.parent!
    var left = earlier!.children.first
    var right = later!.children.first
    while left != null && right != null {
        if semantic_name(original, left!) != semantic_name(file, right!) {
            return false
        }
        let prior: SyntaxNode = left!
        left = prior.parent.next
        let current: SyntaxNode = right!
        right = current.parent.next
    }
    return left == null && right == null
}

class SemanticSymbol {
    func binder_list(self) -> SyntaxNode {
        let root = self.declaration.first!
        if self.kind is SymbolKind.Template {
            let name: SyntaxNode = root.children.first!
            return name.parent.next!
        }
        return root.nominal_parameters()!
    }
}

func semantic_bind_arguments(concrete: GenericSpecialization, source: SourceFile, inputs: SemanticScope) {
    var binder = concrete.template.parent!.binder_list().children.first
    for argument in concrete.arguments {
        let name = semantic_name(source, binder!)
        let bound = SemanticSymbol(inputs, null, name, SymbolKind.Type, argument, false)
        let position: SyntaxNode = binder!
        binder = position.parent.next
    }
}

// A typeof expression may demand a pending enum before discovery reaches it.
// Headers are nonempty. Publishing the first variant precedes all field reads,
// so its link also prevents re-entering an in-progress declaration.
func semantic_demand_enum(analysis: SemanticAnalysis, instance: GenericSpecialization) -> Result<unit> {
    let root: SyntaxNode = instance.declaration.child!.declaration.first!
    for node in root.children() {
        if node.kind is SyntaxKind.Variant {
            if node.declared_symbol.parent == null {
                let template = instance.template.parent!
                semantic_enum_members(analysis, template.declaring_source.parent!, root)?
            }
            return Result<unit>.Ok(())
        }
    }
    return Result<unit>.Ok(())
}

// A field type needs its nominal identity, not the completed fields.
// Walk the growing discovery suffix rather than recurse once per new key.
func semantic_expand_nominals(analysis: SemanticAnalysis, first: GenericSpecialization) -> Result<unit> {
    var pending: GenericSpecialization? = first
    while pending != null {
        let instance: GenericSpecialization = pending!
        // Checking the current tail can append its successor. Read next afterward.
        preserve instance
        let template = instance.template.parent!
        if template.kind is SymbolKind.EnumTemplate {
            semantic_demand_enum(analysis, instance)?
        } else if template.kind is SymbolKind.ClassTemplate || template.kind is SymbolKind.StructTemplate {
            let concrete = instance.declaration.child!
            var next = concrete.declaration.first
            var borrowed_source: SourceFile? = null
            var borrowed_position = Position { offset: 0u64, line: 1u64, column: 1u64 }
            // Copied spans refer to the corresponding contribution, not always
            // the file that supplied the first declaration of the class.
            for original in template.declaration() {
                let file_root = original.parent.parent!
                let source = file_root.root_source.parent!
                let root: SyntaxNode = next!
                semantic_members(analysis, source, root, borrowed_source, borrowed_position)?
                next = root.declared_symbol.next
            }
            if borrowed_source != null {
                return Result<unit>.Err(semantic_stored_reference(analysis, borrowed_source!, borrowed_position))
            }
        }
        pending = instance.discovery.next
    }
    return Result<unit>.Ok(())
}

// Reuse before charging discovery depth. A requesting scope may belong to
// a function or a concrete nominal type, even outside member discovery.
func semantic_specialize(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol, key: TypeKey,
    variant_name: Sym?) -> Result<unit> {
    let declaration = semantic_instance_declaration(analysis, source, scope, callee, template, key)?
    let concrete = declaration.declared_symbol.parent!
    if variant_name == null {
        IdentifierBinding(analysis, callee, concrete)
    } else {
        let selected = concrete.member_scope.child!.symbols.get(variant_name!)!
        IdentifierBinding(analysis, callee, selected)
    }
    return Result<unit>.Ok(())
}

// A source call binds its identifier. An implicit formatter instead records
// the selected instance on its FormattingFact. Both share discovery and depth.
// Return counted syntax, not an ordinary symbol in a caller's writable slot.
// Selection does not bind a class name before its constructor is known.
func semantic_instance_declaration(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol, key: TypeKey) -> Result<SyntaxNode> {
    // Only the checking phase may attach new call bindings. Published IR
    // describes a frozen analysis, even if the requested key already exists.
    let origin = template.declaring_source.parent
    let nominal = semantic_nominal_template(template.kind)
    if ((!nominal && (!(template.kind is SymbolKind.Template) || template.function_scope.child == null)) ||
        analysis.ir.child != null || scope.analysis.parent != analysis) {
        return Result<SyntaxNode>.Err(semantic_unsupported(analysis, source, callee))
    }
    if (template.scope.parent!.logical_package.parent == null ||
        template.scope.parent!.analysis.parent != analysis ||
        len(key.parts) != template.binder_list().children.get_count()) {
        return Result<SyntaxNode>.Err(semantic_error(analysis, source, callee.span.start,
            303u32, "Incorrect generic argument count."))
    }
    let table = analysis.compilation.parent!.types.parent!
    for part in key.parts {
        if part.table.parent != table {
            return Result<SyntaxNode>.Err(semantic_unsupported(analysis, source, callee))
        }
    }
    let found = template.instances.get(key)
    var declaration: SyntaxNode
    if found == null {
        var depth = 0u64
        var requester = scope.instance.parent
        // A fresh execution scope must not reset generic discovery depth.
        let expansion = scope.expansion.parent
        if requester == null && expansion != null {
            requester = expansion!.producer.parent!.specialization.parent
        }
        if requester != null {
            depth = requester!.depth + 1u64
        }
        if depth > 1024u64 {
            return Result<SyntaxNode>.Err(semantic_error(analysis, source, callee.span.start,
                344u32, "Generic discovery depth exceeds 1024."))
        }
        let instance = GenericSpecialization(analysis, template, key, depth)
        preserve instance
        declaration = instance.declaration.child!.declaration.first!
        if nominal {
            // A method body inherits type bindings, not a running discovery walk.
            if !analysis.expanding_nominals {
                analysis.expanding_nominals = true
                let expanded = semantic_expand_nominals(analysis, instance)
                analysis.expanding_nominals = false
                expanded?
                semantic_discover_relations(analysis, instance)?
            }
        }
    } else {
        declaration = found!.declaration.child!.declaration.first!
        if template.kind is SymbolKind.EnumTemplate && !(callee.kind is SyntaxKind.TypeApplication) {
            semantic_demand_enum(analysis, found!)?
        }
    }
    if !nominal {
        semantic_signature(analysis, declaration)?
    }
    return Result<SyntaxNode>.Ok(declaration)
}

// Resolve written types in the caller's scope. Selection does not bind the site.
func semantic_explicit_instance(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    site: SyntaxNode, template: SemanticSymbol, arguments: SyntaxNode) -> Result<SyntaxNode> {
    preserve scope
    preserve template
    var key = TypeKey { tag: 0u64, element: null, nominal: null, parts: [] }
    for argument in arguments.children() {
        let actual = semantic_read_type(analysis, source, scope, argument)?
        key.parts.push(actual)
    }
    return semantic_instance_declaration(analysis, source, scope, site, template, key)
}

func semantic_enum_application(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    site: SyntaxNode, template: SemanticSymbol, arguments: SyntaxNode) -> Result<SemanticType> {
    if site.binding.child == null {
        let declaration = semantic_explicit_instance(analysis, source, scope, site, template, arguments)?
        IdentifierBinding(analysis, site, declaration.declared_symbol.parent!)
    }
    let selected = site.binding.child!.symbol.parent!
    return Result<SemanticType>.Ok(selected.semantic_type!)
}

// A pending comparison owns no binding. Syntax and canonical type trees
// stay fixed while we descend; no expression is checked during this walk.
struct TypeComparison {
    pattern: SyntaxNode
    actual: SemanticType
}

func semantic_match_shape(source: SourceFile, scope: SemanticScope,
    pattern: SyntaxNode, actual: SemanticType, exact: bool) -> bool {
    var node: SyntaxNode = pattern
    var value = actual
    var work: [TypeComparison] = []
    do {
        if exact && node.fact != null {
            if node.fact!.semantic_type != value {
                return false
            }
        } else if node.kind is SyntaxKind.TypeName {
            let binder = scope.symbols.get(semantic_name(source, node))
            if binder != null && binder!.kind is SymbolKind.Type {
                if binder!.semantic_type != null && binder!.semantic_type != value {
                    return false
                }
                binder!.semantic_type = value
            }
        } else if node.kind is SyntaxKind.TypeApplication {
            if value.class_symbol.child == null {
                return false
            }
            let instance = value.class_symbol.child!.specialization.parent
            let base: SyntaxNode = node.children.first!
            let arguments: SyntaxNode = node.children.last!
            let global = semantic_package_scope(source)
            if (instance == null ||
                semantic_type_symbol(global.analysis.parent!, source, global, base) !=
                    instance!.template.parent ||
                arguments.children.get_count() != len(instance!.arguments)) {
                return false
            }
            var index = 0u64
            for part in arguments.children() {
                work.push(TypeComparison { pattern: part, actual: instance!.arguments[index] })
                index += 1u64
            }
        } else if node.kind is SyntaxKind.ArrayType {
            if !(value.kind is ScalarKind.Array) {
                return false
            }
            work.push(TypeComparison { pattern: node.children.first!, actual: value.element.parent! })
        } else if node.kind is SyntaxKind.TypeGroup {
            let first: SyntaxNode = node.children.first!
            if first.parent.next == null && !node.has_text {
                work.push(TypeComparison { pattern: first, actual: value })
            } else {
                if (!(value.kind is ScalarKind.Tuple) ||
                    value.components.get_length() != node.children.get_count()) {
                    return false
                }
                var child: SyntaxNode? = first
                var index = 0u64
                while child != null {
                    let part: SyntaxNode = child!
                    let component = value.components.get_at(index)
                    work.push(TypeComparison { pattern: part, actual: component.target.parent! })
                    index += 1u64
                    child = part.parent.next
                }
            }
        }
    } while len(work) != 0u64 {
        let top = len(work) - 1u64
        node = work[top].pattern
        value = work[top].actual
        work.truncate(top)
    }
    return true
}

func semantic_infer(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol) -> Result<unit> {
    let call = callee.parent.parent!
    // Infer only from written values. The concrete signature decides
    // which remaining parameters may be omitted.
    if call.children.get_count() - 1u64 > template.parameters.get_count() {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            303u32, "Incorrect argument count."))
    }
    // Nested calls can use this very template. Finish all acquisitions before
    // borrowing its type symbols for a non-reentrant structural comparison.
    preserve scope
    preserve template
    var argument = callee.parent.next
    var parameter = template.parameters.first
    while argument != null {
        let input: SyntaxNode = argument!
        var value = input
        let cursor = parameter!
        var formal = cursor
        // Only the concrete function will own the label's binding.
        if input.kind is NamedArgument {
            let inputs = template.function_scope.child!
            let target = inputs.symbols.get(semantic_name(source, input))
            if target == null || target!.parameter_function.parent != template {
                return Result<unit>.Err(semantic_error(analysis, source,
                    input.span.start, 303u32, "Unknown argument name."))
            }
            formal = target!
            value = input.children.first!
        }
        preserve cursor
        let acquired = semantic_acquire_input(analysis, source, scope, value, formal, null)?
        argument = input.parent.next
        parameter = cursor.parameter_function.next
    }
    let origin = template.declaring_source.parent!
    let variables = template.function_scope.child!
    argument = callee.parent.next
    parameter = template.parameters.first
    while argument != null {
        let input: SyntaxNode = argument!
        var value = input
        var formal = parameter!
        if input.kind is NamedArgument {
            formal = variables.symbols.get(semantic_name(source, input))!
            value = input.children.first!
        }
        let annotation = formal.declaration.first!.children.first!
        let pattern = semantic_parameter_type(origin, annotation)
        let actual = semantic_unwrap(value).fact!.semantic_type
        if !semantic_match_shape(origin, variables, pattern, actual, false) {
            return semantic_finish_inference(analysis, source, scope, callee, template, null, argument)
        }
        argument = input.parent.next
        parameter = parameter!.parameter_function.next
    }
    return semantic_finish_inference(analysis, source, scope, callee, template, null, argument)
}

// The variant header supplies the acquisition modes and unresolved annotations.
// Do not touch the template binders until nested calls have finished checking.
func semantic_infer_variant(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol, variant: SemanticSymbol) -> Result<unit> {
    let variant_name = variant.name
    let fields = variant.member_scope.child!
    let parent = callee.parent.parent
    if (parent == null || !(parent!.kind is SyntaxKind.Call) ||
        parent!.children.first != callee || fields.fields.get_length() == 0u64) {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            304u32, "Cannot infer enum type arguments without payloads."))
    }
    if parent!.children.get_count() - 1u64 != fields.fields.get_length() {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            303u32, "Incorrect variant argument count."))
    }
    preserve scope
    preserve template
    preserve fields
    var argument = callee.parent.next
    var index = 0u64
    while argument != null {
        let value: SyntaxNode = argument!
        let field = fields.fields.get_at(index)
        let acquired = semantic_acquire_input(analysis, source, scope, value, field, null)?
        argument = value.parent.next
        index += 1u64
    }
    let origin = template.declaring_source.parent!
    let variables = template.member_scope.child!
    argument = callee.parent.next
    index = 0u64
    while argument != null {
        let value: SyntaxNode = argument!
        let field = fields.fields.get_at(index)
        let pattern: SyntaxNode = field.declaration.first!.children.first!
        let actual = semantic_unwrap(value).fact!.semantic_type
        if !semantic_match_shape(origin, variables, pattern, actual, false) {
            return semantic_finish_inference(analysis, source, scope, callee, template, variant_name, argument)
        }
        argument = value.parent.next
        index += 1u64
    }
    return semantic_finish_inference(analysis, source, scope, callee, template, variant_name, argument)
}

func semantic_finish_inference(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, callee: SyntaxNode, template: SemanticSymbol,
    variant_name: Sym?, argument: SyntaxNode?) -> Result<unit> {
    // Collect in declaration order and clear even a partially matched shape.
    var key = TypeKey { tag: 0u64, element: null, nominal: null, parts: [] }
    var missing = false
    for node in template.binder_list().children() {
        let binder = node.declared_symbol.parent!
        if binder.semantic_type == null {
            missing = true
        } else {
            key.parts.push(binder.semantic_type!)
            binder.semantic_type = null
        }
    }
    if argument != null {
        return Result<unit>.Err(semantic_error(analysis, source, argument!.span.start,
            304u32, "Argument conflicts with generic parameter shape."))
    }
    if variant_name != null && missing {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            304u32, "Cannot infer all enum type arguments."))
    }
    if missing {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            303u32, "Cannot infer all function type arguments. Supply explicit type arguments."))
    }
    return semantic_specialize(analysis, source, scope, callee, template, key, variant_name)
}

// Pattern syntax has parser-bounded depth. Resolve every concrete leaf,
// including those in shapes that cannot match and arms after a wildcard.
func semantic_pattern_types(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, variables: SemanticScope, node: SyntaxNode) -> Result<unit> {
    if node.kind is SyntaxKind.ArrayType || node.kind is SyntaxKind.TypeGroup {
        preserve scope
        preserve variables
        for part in node.children() {
            semantic_pattern_types(analysis, source, scope, variables, part)?
        }
    } else if !(node.kind is SyntaxKind.Wildcard) {
        if node.kind is SyntaxKind.TypeName && variables.symbols.get(semantic_name(source, node)) != null {
            return Result<unit>.Ok(())
        }
        let concrete = semantic_read_type(analysis, source, scope, node)?
        let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
        node.fact = SemanticFact(concrete, ValueCategory.Value, absent)
    }
    return Result<unit>.Ok(())
}

func semantic_match_type(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, node: SyntaxNode,
    expected: SemanticType?, value_mode: bool) -> Result<bool> {
    let first: SyntaxNode = node.children.first!
    var subject: SyntaxNode = first
    var position = 1u32
    let variables = SemanticScope(analysis, scope, null, null)
    if first.kind is SyntaxKind.TypeParameters {
        for declaration in first.children() {
            let name = semantic_name(source, declaration)
            semantic_unique(analysis, source, variables, declaration, name)?
            let variable = SemanticSymbol(variables, declaration, name, SymbolKind.Type, null, false)
        }
        subject = first.parent.next!
        position += 1u32
    }
    preserve scope
    preserve variables
    let queried = semantic_query(analysis, source, scope, subject)?
    var current = subject.parent.next
    while current != null {
        let arm: SyntaxNode = current!
        if !(arm.kind is SyntaxKind.MatchArm) || arm.children.get_count() != 2u32 {
            return Result<bool>.Err(semantic_unsupported(analysis, source, arm))
        }
        semantic_pattern_types(analysis, source, scope, variables, arm.children.first!)?
        current = arm.parent.next
    }
    current = subject.parent.next
    while current != null {
        let arm: SyntaxNode = current!
        let pattern = arm.children.first!
        let matched = pattern.kind is SyntaxKind.Wildcard || semantic_match_shape(source,
            variables, pattern, queried.semantic_type, true)
        // The header is not a lexical parent. Publish just this arm's bindings
        // and clear scratch before any selected expression can be checked.
        var parent = scope
        if matched && first.kind is SyntaxKind.TypeParameters {
            parent = SemanticScope(analysis, scope, null, null)
        }
        var entry = variables.symbols.get_first()
        while entry != null {
            let binder = entry!
            if matched && binder.semantic_type != null {
                let local = SemanticSymbol(parent, null, binder.name, SymbolKind.Type, binder.semantic_type, false)
            }
            binder.semantic_type = null
            entry = binder.scope.get_next()
        }
        if matched {
            let block = arm.children.last!
            if !(block.kind is SyntaxKind.Block) {
                return Result<bool>.Err(semantic_unsupported(analysis, source, arm))
            }
            let function = scope.enclosing_function()
            let continues = semantic_block(analysis, source, parent, function, block, expected, value_mode)?
            let table = analysis.compilation.parent!.types.parent!
            var result = canonical_type(table, ScalarKind.Unit)
            if value_mode && continues {
                result = block.fact!.semantic_type
            }
            let absent = IntegerConstant { present: false, negative: false, magnitude: 0u64 }
            let fact = SemanticFact(result, ValueCategory.Value, absent)
            fact.selected_arm = position
            node.fact = fact
            node.semantic_continues = continues
            return Result<bool>.Ok(continues)
        }
        current = arm.parent.next
        position += 1u32
    }
    return Result<bool>.Err(semantic_error(analysis, source, semantic_position(source, node),
        346u32, "No matching type arm."))
}

// Classify even unused templates before resolving the yielded type.
func semantic_generator(source: SourceFile, declaration: SyntaxNode) -> bool {
    for part in declaration.children() {
        if part.kind is SyntaxKind.ResultType {
            let result: SyntaxNode = part.children.first!
            return result.kind is SyntaxKind.TypePrefix && semantic_text(source, result, "gen")
        }
    }
    return false
}
