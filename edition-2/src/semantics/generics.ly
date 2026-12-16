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
func semantic_copy_template(root: SyntaxNode) -> SyntaxNode {
    let result = SyntaxNode(root.kind, copy root.span, root.text_offset, root.text_length, root.has_text)
    var source = root
    var target = result
    while true {
        var next = source.children.get_first()
        while next == null || (source == root && next!.kind is SyntaxKind.TypeParameters) {
            if next == null {
                if source == root {
                    return result
                }
                next = source.parent.get_next()
                source = source.parent.get_parent()!
                target = target.parent.get_parent()!
            } else {
                let binders: SyntaxNode = next!
                next = binders.parent.get_next()
            }
        }
        source = next!
        let child = SyntaxNode(source.kind, copy source.span, source.text_offset, source.text_length, source.has_text)
        target.children.append(child)
        target = child
    }
    return result
}

func semantic_expand_producer(analysis: SemanticAnalysis, producer: SemanticSymbol,
    site: SyntaxNode) -> GeneratorExpansion? {
    // A published analysis is frozen. Retire it as a whole before rechecking.
    if (analysis.ir.get_child() != null || analysis.global_scope.get_child() == null ||
        !(site.kind is SyntaxKind.For) || site.expansion.get_child() != null ||
        !(producer.kind is SymbolKind.Function) || producer.expansion.get_parent() != null ||
        producer.scope.get_parent() == null || producer.scope.get_parent()!.analysis.get_parent() != analysis ||
        producer.declaration.get_first() == null || producer.declaring_source.get_parent() == null) {
        return null
    }
    // The enclosing function can itself be a clone. Check its actual owner,
    // not the file named in the copied source span.
    let caller = semantic_statement_function(site)
    if (caller == null || caller!.scope.get_parent() == null ||
        caller!.scope.get_parent()!.analysis.get_parent() != analysis) {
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
    var definition = producer.implementation.get_child()
    if definition == null {
        definition = producer.declaration.get_first()
    }
    let root = semantic_copy_template(definition!)
    let function = SemanticSymbol(hidden, root, producer.name, SymbolKind.Function, producer.semantic_type, false)
    self.declaration.insert(function)
    let source = semantic_body_source(producer)
    source.body_owners.prepend(function)

    // Top-level producers resolve names in their own package, never in
    // the consuming block or in the private scope that hides this clone.
    var outer = semantic_package_scope(source)
    let application = producer.application.get_parent()
    if application != null {
        // Share only type aliases. Each site has independent cursor storage.
        outer = application!.aliases.get_child()!
    }
    let inputs = SemanticScope(analysis, outer, function, null)
    self.owned_scopes.append(inputs)
    let instance = producer.specialization.get_parent()
    if instance != null {
        semantic_bind_arguments(instance!, producer.declaring_source.get_parent()!, inputs)
    }
}

// Only a selected producer has a complete signature. Reuse its canonical
// types, but associate each parameter with this clone's syntax and scope.
func semantic_expansion_parameters(expansion: GeneratorExpansion) {
    let function = expansion.declaration.get_child()!
    let scope = function.function_scope.get_child()!
    let producer = expansion.producer.get_parent()!
    var formal = producer.parameters.get_first()
    if formal == null {
        return
    }
    let root: SyntaxNode = function.declaration.get_first()!
    var part: SyntaxNode = root.children.get_first()!
    while !(part.kind is SyntaxKind.Parameters) {
        part = part.parent.get_next()!
    }
    for node in part.children() {
        let original = formal!
        let parameter = SemanticSymbol(scope, node, original.name, SymbolKind.Parameter,
            original.semantic_type, false)
        parameter.acquisition = original.acquisition
        parameter.read_only_storage = original.read_only_storage
        semantic_declare_view(parameter, original.participant_view.get_parent())
        function.parameters.append(parameter)
        formal = original.parameter_function.get_next()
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
    let root = semantic_copy_template(template.declaration.get_first()!)
    let source = template.declaring_source.get_parent()!
    if semantic_nominal_template(template.kind) {
        // Only split classes need scratch storage. Each declaration membership
        // retains its counted root after this constructor releases its copies.
        var contributions: [SyntaxNode] = []
        if template.kind is SymbolKind.ClassTemplate {
            for original in template.declaration() {
                if original != template.declaration.get_first()! {
                    contributions.push(semantic_copy_template(original))
                }
            }
        }
        // Publish identity before resolving fields. A recursive application
        // with this same key must reach layout checking, not clone again.
        let table = analysis.compilation.get_parent()!.types.get_parent()!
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
        let members = SemanticScope(analysis, template.scope.get_parent()!, concrete, null)
        self.owned_scopes.append(members)
        semantic_bind_arguments(self, source, members)
    } else {
        let function = SemanticSymbol(scope, root, template.name, SymbolKind.Function, template.semantic_type, false)
        self.declaration.insert(function)
    }
    source.body_owners.prepend(self.declaration.get_child()!)
}

// A template need not be instantiated. Compare the two ordered headers now,
// leaving actual type equality to the concrete signature checker.
func semantic_same_header(source: SourceFile, contract: SyntaxNode,
    file: SourceFile, body: SyntaxNode) -> bool {
    // Callable kind is known before any element type is substituted.
    if semantic_generator(source, contract) != semantic_generator(file, body) {
        return false
    }
    let contract_name: SyntaxNode = contract.children.get_first()!
    let body_name: SyntaxNode = body.children.get_first()!
    var expected = contract_name.parent.get_next()
    var supplied = body_name.parent.get_next()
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
        var left = group.children.get_first()
        var right = other.children.get_first()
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
                let a: SyntaxNode = first.children.get_first()!
                let b: SyntaxNode = second.children.get_first()!
                let x = semantic_acquisition(source, a)
                let y = semantic_acquisition(file, b)
                if (!semantic_matching_mode(x, y) || semantic_read_only_parameter(source, a, x) !=
                    semantic_read_only_parameter(file, b, y)) {
                    return false
                }
            }
            left = first.parent.get_next()
            right = second.parent.get_next()
        }
        if left != null || right != null {
            return false
        }
        if !types {
            return true
        }
        expected = group.parent.get_next()
        supplied = other.parent.get_next()
    }
    return false
}

func semantic_template_body(analysis: SemanticAnalysis, file: SourceFile,
    template: SemanticSymbol, body: SyntaxNode) -> Result<unit> {
    if !semantic_available(file, template) {
        return Result<unit>.Err(semantic_error(analysis, file, body.span.start,
            301u32, "The implementation must import its declaration."))
    }
    let source = template.declaring_source.get_parent()!
    if (template.implementation.get_child() != null ||
        !semantic_same_header(source, template.declaration.get_first()!, file, body)) {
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
    let template = declaration.declared_symbol.get_parent()!
    let scope = SemanticScope(analysis, template.scope.get_parent()!, template, null)
    let template_name: SyntaxNode = declaration.children.get_first()!
    var current = template_name.parent.get_next()
    while current != null {
        let group: SyntaxNode = current!
        if group.kind is SyntaxKind.TypeParameters || group.kind is SyntaxKind.Parameters {
            for node in group.children() {
                let name = semantic_name(source, node)
                semantic_unique(analysis, source, scope, node, name)?
                if group.kind is SyntaxKind.TypeParameters {
                    let binder = SemanticSymbol(scope, node, name, SymbolKind.Type, null, false)
                } else {
                    let annotation = node.children.get_first()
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
        current = group.parent.get_next()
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
func semantic_nominal_parameters(root: SyntaxNode) -> SyntaxNode? {
    var first = root.children.get_first()
    if first != null && first!.kind is SyntaxKind.Modifier {
        let modifier: SyntaxNode = first!
        first = modifier.parent.get_next()
    }
    if first != null && first!.kind is SyntaxKind.TypeParameters {
        return first
    }
    return null
}

// Contributions may be in different files. Compare names, not source offsets.
func semantic_same_parameters(previous: SemanticSymbol, file: SourceFile, root: SyntaxNode) -> bool {
    let earlier = semantic_nominal_parameters(previous.declaration.get_first()!)
    let later = semantic_nominal_parameters(root)
    if earlier == null || later == null {
        return earlier == null && later == null
    }
    let original = previous.declaring_source.get_parent()!
    var left = earlier!.children.get_first()
    var right = later!.children.get_first()
    while left != null && right != null {
        if semantic_name(original, left!) != semantic_name(file, right!) {
            return false
        }
        let prior: SyntaxNode = left!
        left = prior.parent.get_next()
        let current: SyntaxNode = right!
        right = current.parent.get_next()
    }
    return left == null && right == null
}

func semantic_binders(template: SemanticSymbol) -> SyntaxNode {
    let root = template.declaration.get_first()!
    if template.kind is SymbolKind.Template {
        let name: SyntaxNode = root.children.get_first()!
        return name.parent.get_next()!
    }
    return semantic_nominal_parameters(root)!
}

func semantic_bind_arguments(concrete: GenericSpecialization, source: SourceFile, inputs: SemanticScope) {
    var binder = semantic_binders(concrete.template.get_parent()!).children.get_first()
    for argument in concrete.arguments {
        let name = semantic_name(source, binder!)
        let bound = SemanticSymbol(inputs, null, name, SymbolKind.Type, argument, false)
        let position: SyntaxNode = binder!
        binder = position.parent.get_next()
    }
}

// A typeof expression may demand a pending enum before discovery reaches it.
// Headers are nonempty. Publishing the first variant precedes all field reads,
// so its link also prevents re-entering an in-progress declaration.
func semantic_demand_enum(analysis: SemanticAnalysis, instance: GenericSpecialization) -> Result<unit> {
    let root: SyntaxNode = instance.declaration.get_child()!.declaration.get_first()!
    for node in root.children() {
        if node.kind is SyntaxKind.Variant {
            if node.declared_symbol.get_parent() == null {
                let template = instance.template.get_parent()!
                semantic_enum_members(analysis, template.declaring_source.get_parent()!, root)?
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
        let template = instance.template.get_parent()!
        if template.kind is SymbolKind.EnumTemplate {
            semantic_demand_enum(analysis, instance)?
        } else if template.kind is SymbolKind.ClassTemplate || template.kind is SymbolKind.StructTemplate {
            let concrete = instance.declaration.get_child()!
            var next = concrete.declaration.get_first()
            var borrowed_field: SemanticSymbol? = null
            // Copied spans refer to the corresponding contribution, not always
            // the file that supplied the first declaration of the class.
            for original in template.declaration() {
                let file_root = original.parent.get_parent()!
                let source = file_root.root_source.get_parent()!
                let root: SyntaxNode = next!
                semantic_members(analysis, source, root, borrowed_field)?
                next = root.declared_symbol.get_next()
            }
            if borrowed_field != null {
                let field = borrowed_field!
                let declaration: SyntaxNode = field.declaration.get_first()!
                return Result<unit>.Err(semantic_stored_reference(analysis,
                    field.declaring_source.get_parent()!, declaration.children.get_first()!))
            }
        }
        pending = instance.discovery.get_next()
    }
    return Result<unit>.Ok(())
}

// Reuse before charging discovery depth. A requesting scope may belong to
// a function or a concrete nominal type, even outside member discovery.
func semantic_specialize(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol, key: TypeKey,
    variant: SemanticSymbol?) -> Result<unit> {
    var concrete = template
    semantic_instance_symbol(analysis, source, scope, callee, template, key, concrete)?
    if variant == null {
        IdentifierBinding(analysis, callee, concrete)
    } else {
        let selected = concrete.member_scope.get_child()!.symbols.get(variant!.name)!
        IdentifierBinding(analysis, callee, selected)
    }
    return Result<unit>.Ok(())
}

// A source call binds its identifier. An implicit formatter instead records
// the selected instance on its FormattingFact. Both share discovery and depth.
func semantic_instance_symbol(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol, key: TypeKey,
    var selected: SemanticSymbol) -> Status {
    // Only the checking phase may attach new call bindings. Published IR
    // describes a frozen analysis, even if the requested key already exists.
    let nominal = semantic_nominal_template(template.kind)
    if ((!nominal && (!(template.kind is SymbolKind.Template) || template.function_scope.get_child() == null)) ||
        analysis.ir.get_child() != null || scope.analysis.get_parent() != analysis) {
        return semantic_unsupported(analysis, source, callee)
    }
    if (template.scope.get_parent()!.logical_package.get_parent() == null ||
        template.scope.get_parent()!.analysis.get_parent() != analysis ||
        len(key.parts) != semantic_binders(template).children.get_count()) {
        return semantic_error(analysis, source, callee.span.start,
            303u32, "Incorrect generic argument count.")
    }
    let table = analysis.compilation.get_parent()!.types.get_parent()!
    for part in key.parts {
        if part.table.get_parent() != table {
            return semantic_unsupported(analysis, source, callee)
        }
    }
    var found = template.instances.get(key)
    if found == null {
        var depth = 0u64
        var requester = scope.instance.get_parent()
        // A fresh execution scope must not reset generic discovery depth.
        let expansion = scope.expansion.get_parent()
        if requester == null && expansion != null {
            requester = expansion!.producer.get_parent()!.specialization.get_parent()
        }
        if requester != null {
            depth = requester!.depth + 1u64
        }
        if depth > 1024u64 {
            return semantic_error(analysis, source, callee.span.start,
                344u32, "Generic discovery depth exceeds 1024.")
        }
        let instance = GenericSpecialization(analysis, template, key, depth)
        found = instance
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
    } else if template.kind is SymbolKind.EnumTemplate && !(callee.kind is SyntaxKind.TypeApplication) {
        semantic_demand_enum(analysis, found!)?
    }
    let concrete = found!.declaration.get_child()!
    if !nominal {
        semantic_signature(analysis, template.declaring_source.get_parent()!, concrete.declaration.get_first()!)?
    }
    selected = concrete
}

func semantic_enum_application(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    site: SyntaxNode, template: SemanticSymbol, arguments: SyntaxNode) -> Result<SemanticType> {
    if site.binding.get_child() == null {
        var key = TypeKey { tag: 0u64, element: null, nominal: null, parts: [] }
        for argument in arguments.children() {
            let actual = semantic_read_type(analysis, source, scope, argument)?
            key.parts.push(actual)
        }
        semantic_specialize(analysis, source, scope, site, template, key, null)?
    }
    let selected = site.binding.get_child()!.symbol.get_parent()!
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
    var work = [TypeComparison { pattern: pattern, actual: actual }]
    while len(work) != 0u64 {
        let top = len(work) - 1u64
        let node: SyntaxNode = work[top].pattern
        let value = work[top].actual
        work.truncate(top)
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
            if value.class_symbol.get_child() == null {
                return false
            }
            let instance = value.class_symbol.get_child()!.specialization.get_parent()
            let base: SyntaxNode = node.children.get_first()!
            let arguments: SyntaxNode = node.children.get_last()!
            let global = semantic_package_scope(source)
            if (instance == null ||
                semantic_type_symbol(global.analysis.get_parent()!, source, global, base) !=
                    instance!.template.get_parent() ||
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
            work.push(TypeComparison { pattern: node.children.get_first()!, actual: value.element.get_parent()! })
        } else if node.kind is SyntaxKind.TypeGroup {
            let first: SyntaxNode = node.children.get_first()!
            if first.parent.get_next() == null && !node.has_text {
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
                    work.push(TypeComparison { pattern: part, actual: component.target.get_parent()! })
                    index += 1u64
                    child = part.parent.get_next()
                }
            }
        }
    }
    return true
}

func semantic_infer(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol) -> Result<unit> {
    let call = callee.parent.get_parent()!
    if call.children.get_count() - 1u64 != template.parameters.get_count() {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            303u32, "Incorrect argument count."))
    }
    // Nested calls can use this very template. Finish all acquisitions before
    // borrowing its type symbols for a non-reentrant structural comparison.
    var argument = callee.parent.get_next()
    var parameter = template.parameters.get_first()
    while argument != null {
        let value: SyntaxNode = argument!
        let acquired = semantic_acquire_input(analysis, source, scope, value, parameter!, null)?
        argument = value.parent.get_next()
        parameter = parameter!.parameter_function.get_next()
    }
    let origin = template.declaring_source.get_parent()!
    let variables = template.function_scope.get_child()!
    argument = callee.parent.get_next()
    parameter = template.parameters.get_first()
    while argument != null {
        let value: SyntaxNode = argument!
        let annotation = parameter!.declaration.get_first()!.children.get_first()!
        let pattern = semantic_parameter_type(origin, annotation)
        let actual = semantic_unwrap(value).fact!.semantic_type
        if !semantic_match_shape(origin, variables, pattern, actual, false) {
            return semantic_finish_inference(analysis, source, scope, callee, template, null, argument)
        }
        argument = value.parent.get_next()
        parameter = parameter!.parameter_function.get_next()
    }
    return semantic_finish_inference(analysis, source, scope, callee, template, null, argument)
}

// The variant header supplies the acquisition modes and unresolved annotations.
// Do not touch the template binders until nested calls have finished checking.
func semantic_infer_variant(analysis: SemanticAnalysis, source: SourceFile, scope: SemanticScope,
    callee: SyntaxNode, template: SemanticSymbol, variant: SemanticSymbol) -> Result<unit> {
    let fields = variant.member_scope.get_child()!
    let parent = callee.parent.get_parent()
    if (parent == null || !(parent!.kind is SyntaxKind.Call) ||
        parent!.children.get_first() != callee || fields.fields.get_length() == 0u64) {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            304u32, "Cannot infer enum type arguments without payloads."))
    }
    if parent!.children.get_count() - 1u64 != fields.fields.get_length() {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            303u32, "Incorrect variant argument count."))
    }
    var argument = callee.parent.get_next()
    var index = 0u64
    while argument != null {
        let value: SyntaxNode = argument!
        let field = fields.fields.get_at(index)
        let acquired = semantic_acquire_input(analysis, source, scope, value, field, null)?
        argument = value.parent.get_next()
        index += 1u64
    }
    let origin = template.declaring_source.get_parent()!
    let variables = template.member_scope.get_child()!
    argument = callee.parent.get_next()
    index = 0u64
    while argument != null {
        let value: SyntaxNode = argument!
        let field = fields.fields.get_at(index)
        let pattern: SyntaxNode = field.declaration.get_first()!.children.get_first()!
        let actual = semantic_unwrap(value).fact!.semantic_type
        if !semantic_match_shape(origin, variables, pattern, actual, false) {
            return semantic_finish_inference(analysis, source, scope, callee, template, variant, argument)
        }
        argument = value.parent.get_next()
        index += 1u64
    }
    return semantic_finish_inference(analysis, source, scope, callee, template, variant, argument)
}

func semantic_finish_inference(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, callee: SyntaxNode, template: SemanticSymbol,
    variant: SemanticSymbol?, argument: SyntaxNode?) -> Result<unit> {
    // Collect in declaration order and clear even a partially matched shape.
    var key = TypeKey { tag: 0u64, element: null, nominal: null, parts: [] }
    for node in semantic_binders(template).children() {
        let binder = node.declared_symbol.get_parent()!
        if binder.semantic_type != null {
            key.parts.push(binder.semantic_type!)
            binder.semantic_type = null
        }
    }
    if argument != null {
        return Result<unit>.Err(semantic_error(analysis, source, argument!.span.start,
            304u32, "Argument conflicts with generic parameter shape."))
    }
    if variant != null && len(key.parts) != semantic_binders(template).children.get_count() {
        return Result<unit>.Err(semantic_error(analysis, source, callee.span.start,
            304u32, "Cannot infer all enum type arguments."))
    }
    return semantic_specialize(analysis, source, scope, callee, template, key, variant)
}

// Pattern syntax has parser-bounded depth. Resolve every concrete leaf,
// including those in shapes that cannot match and arms after a wildcard.
func semantic_pattern_types(analysis: SemanticAnalysis, source: SourceFile,
    scope: SemanticScope, variables: SemanticScope, node: SyntaxNode) -> Result<unit> {
    if node.kind is SyntaxKind.ArrayType || node.kind is SyntaxKind.TypeGroup {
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
    scope: SemanticScope, function: SemanticSymbol?, node: SyntaxNode,
    expected: SemanticType?, value_mode: bool) -> Result<bool> {
    let first: SyntaxNode = node.children.get_first()!
    var subject: SyntaxNode = first
    var position = 1u32
    let variables = SemanticScope(analysis, scope, null, null)
    if first.kind is SyntaxKind.TypeParameters {
        for declaration in first.children() {
            let name = semantic_name(source, declaration)
            semantic_unique(analysis, source, variables, declaration, name)?
            let variable = SemanticSymbol(variables, declaration, name, SymbolKind.Type, null, false)
        }
        subject = first.parent.get_next()!
        position += 1u32
    }
    let queried = semantic_query(analysis, source, scope, subject)?
    var current = subject.parent.get_next()
    while current != null {
        let arm: SyntaxNode = current!
        if !(arm.kind is SyntaxKind.MatchArm) || arm.children.get_count() != 2u32 {
            return Result<bool>.Err(semantic_unsupported(analysis, source, arm))
        }
        semantic_pattern_types(analysis, source, scope, variables, arm.children.get_first()!)?
        current = arm.parent.get_next()
    }
    current = subject.parent.get_next()
    while current != null {
        let arm: SyntaxNode = current!
        let pattern = arm.children.get_first()!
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
            let block = arm.children.get_last()!
            if !(block.kind is SyntaxKind.Block) {
                return Result<bool>.Err(semantic_unsupported(analysis, source, arm))
            }
            let continues = semantic_block(analysis, source, parent, function, block, expected, value_mode)?
            let table = analysis.compilation.get_parent()!.types.get_parent()!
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
        current = arm.parent.get_next()
        position += 1u32
    }
    return Result<bool>.Err(semantic_error(analysis, source, semantic_position(source, node),
        346u32, "No matching type arm."))
}

// Classify even unused templates before resolving the yielded type.
func semantic_generator(source: SourceFile, declaration: SyntaxNode) -> bool {
    for part in declaration.children() {
        if part.kind is SyntaxKind.ResultType {
            let result: SyntaxNode = part.children.get_first()!
            return result.kind is SyntaxKind.TypePrefix && semantic_text(source, result, "gen")
        }
    }
    return false
}
