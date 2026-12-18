package compiler
import "common"

const ROLE_PARENT: [u8] = "parent"
const POLICY_OWNS: [u8] = "owns"
const OP_ADD: [u8] = "add"
const OP_REMOVE: [u8] = "remove"

// Check the operation even when no concrete application requests its body.
// Follow the tree links back up instead of pushing every nested statement.
func semantic_operation_shape(analysis: SemanticAnalysis, source: SourceFile,
    modifier: SyntaxNode) -> Result<unit> {
    var body: SyntaxNode? = modifier.parent.next
    while body != null && !(body!.kind is SyntaxKind.Block) {
        body = body!.parent.next
    }
    var initial: SyntaxNode? = null
    if body != null {
        initial = body!.children.first
    }
    if initial == null || !(initial!.kind is SyntaxKind.Prepare) {
        return Result<unit>.Err(semantic_error(analysis, source, modifier.span.start,
            303u32, "A relationship operation must begin with prepare."))
    }
    let preparation: SyntaxNode = initial!
    var node = preparation
    var structural = false
    while node != body {
        if node.kind is SyntaxKind.Prepare && node != preparation {
            return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
                303u32, "Only the initial prepare block is permitted."))
        }
        if structural && node.kind is SyntaxKind.Return {
            return Result<unit>.Err(semantic_error(analysis, source, node.span.start,
                303u32, "A structural relationship body cannot return early."))
        }
        let first = node.children.first
        if first != null {
            node = first!
        } else {
            while node != body && node.parent.next == null {
                node = node.parent.parent!
            }
            if node == preparation {
                structural = true
            }
            if node != body {
                node = node.parent.next!
            }
        }
    }
    return Result<unit>.Ok(())
}

// An interface declares roles, not nominal classes. Check the names once,
// even without a binding. Only the copies will have executable signatures.
func semantic_interface(analysis: SemanticAnalysis, source: SourceFile,
    declaration: SyntaxNode) -> Result<unit> {
    let template = declaration.declared_symbol.parent!
    let roles = SemanticScope(analysis, null, template, null)
    let first = declaration.children.first
    if first == null || !(first!.kind is SyntaxKind.TypeParameters) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, declaration))
    }
    let parameters: SyntaxNode = first!
    var parents = 0u64
    var children = 0u64
    var cursor = parameters.children.first
    while cursor != null {
        let node: SyntaxNode = cursor!
        let marker = node.children.first
        if marker != null {
            if semantic_text(source, marker!, ROLE_PARENT) {
                parents += 1u64
            } else {
                children += 1u64
            }
        }
        let name = semantic_name(source, node)
        semantic_unique(analysis, source, roles, node, name)?
        let role = SemanticSymbol(roles, node, name, SymbolKind.Participant, null, false)
        template.parameters.append(role)
        cursor = node.parent.next
    }
    let maintained = parents != 0u64 || children != 0u64
    if maintained && (parents != 1u64 || children != 1u64) {
        return Result<unit>.Err(semantic_error(analysis, source, parameters.span.start,
            303u32, "A relationship requires exactly one parent and one child."))
    }
    cursor = parameters.parent.next
    let structural = !maintained && parameters.children.get_count() == 1u64
    var direct = false
    // Check blocks first: a scope created by a direct requirement must
    // not make the first participant block look like a duplicate.
    while cursor != null && !(cursor!.kind is SyntaxKind.Visibility) {
        let item: SyntaxNode = cursor!
        if item.kind is SyntaxKind.Function || item.kind is SyntaxKind.Extends {
            if !structural {
                return Result<unit>.Err(semantic_error(analysis, source, item.span.start,
                    303u32, "A capability requires one participant."))
            }
            direct = direct || item.kind is SyntaxKind.Function
        } else {
            semantic_participant_block(analysis, source, roles, item, maintained)?
        }
        cursor = item.parent.next
    }
    if direct {
        let participant: SemanticSymbol = template.parameters.first!
        var scope = participant.member_scope.child
        if scope == null {
            scope = SemanticScope(analysis, null, participant, null)
        }
        for method in declaration.children() {
            if method.kind is SyntaxKind.Function {
                let identifier: SyntaxNode = method.children.first!
                let owner = identifier.children.first
                if (!(identifier.kind is SyntaxKind.Member) || owner == null ||
                    !(owner!.kind is SyntaxKind.Name) ||
                    roles.symbols.get(semantic_name(source, owner!)) != participant) {
                    return Result<unit>.Err(semantic_error(analysis, source, identifier.span.start,
                        303u32, "Expected a requirement on the declared participant."))
                }
                let name = semantic_name(source, identifier)
                semantic_unique(analysis, source, scope!, identifier, name)?
                let requirement = SemanticSymbol(scope!, method, name, SymbolKind.Function, null, false)
                if semantic_body(requirement) != null {
                    return Result<unit>.Err(semantic_error(analysis, source, method.span.start,
                        303u32, "A requirement cannot supply a body."))
                }
            }
        }
    }
    return Result<unit>.Ok(())
}

func semantic_participant_block(analysis: SemanticAnalysis, source: SourceFile,
    roles: SemanticScope, block: SyntaxNode, maintained: bool) -> Result<unit> {
    if !(block.kind is SyntaxKind.Class) {
        return Result<unit>.Err(semantic_unsupported(analysis, source, block))
    }
    let role = roles.symbols.get(semantic_name(source, block))
    if role == null || (maintained && semantic_participant_role(role!) is ParticipantRole.Plain) {
        return Result<unit>.Err(semantic_error(analysis, source, block.span.start,
            301u32, "Unknown interface participant."))
    }
    if role!.member_scope.child != null {
        return Result<unit>.Err(semantic_error(analysis, source, block.span.start,
            302u32, "Duplicate participant block."))
    }
    let members = SemanticScope(analysis, null, role!, null)
    var has_owns = false
    var has_refs = false
    for member in block.children() {
        var identifier = member
        var kind = SymbolKind.Field
        var fragment = false
        if member.kind is SyntaxKind.Function {
            identifier = member.children.first!
            kind = SymbolKind.Function
            let part: SyntaxNode = identifier.parent.next!
            if part.kind is SyntaxKind.RelationKind {
                if !maintained {
                    return Result<unit>.Err(semantic_error(analysis, source, part.span.start,
                        303u32, "Destructor fragments require parent and child roles."))
                }
                // Fragments compete by policy, never by the name destroy.
                let owning = semantic_text(source, part, POLICY_OWNS)
                if (owning && has_owns) || (!owning && has_refs) {
                    return Result<unit>.Err(semantic_error(analysis, source, part.span.start,
                        302u32, "Duplicate destructor fragment for this policy."))
                }
                has_owns = has_owns || owning
                has_refs = has_refs || !owning
                fragment = true
            }
            if part.kind is SyntaxKind.Modifier {
                if (semantic_text(source, part, OP_ADD) ||
                    semantic_text(source, part, OP_REMOVE)) {
                    if !maintained {
                        return Result<unit>.Err(semantic_error(analysis, source, part.span.start,
                            303u32, "Relationship operations require parent and child roles."))
                    }
                    semantic_operation_shape(analysis, source, part)?
                }
            }
        } else if !(member.kind is SyntaxKind.Field) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, member))
        }
        if !fragment {
            let name = semantic_name(source, identifier)
            semantic_unique(analysis, source, members, identifier, name)?
            let symbol = SemanticSymbol(members, member, name, kind, null, false)
        }
    }
    return Result<unit>.Ok(())
}

func semantic_managed_link(field: SemanticSymbol) -> bool {
    if !(field.kind is SymbolKind.Field) {
        return false
    }
    let application = field.application.parent
    if application == null || application!.policy is RelationshipPolicy.None {
        return false
    }
    let t = field.semantic_type!
    if t.kind is Class || t.kind is Nullable {
        return true
    }
    return semantic_ordinary_handle(t, null) || semantic_has_counted(t)
}

func semantic_operation(function: SemanticSymbol) -> RelationshipOperation {
    if function.contributor.parent == null || !(function.kind is SymbolKind.Function) {
        return RelationshipOperation.None
    }
    let declaration: SyntaxNode = function.declaration.first!
    let name: SyntaxNode = declaration.children.first!
    let part: SyntaxNode = name.parent.next!
    if part.kind is SyntaxKind.Modifier {
        let source = function.declaring_source.parent!
        if semantic_text(source, part, OP_ADD) {
            return RelationshipOperation.Add
        }
        if semantic_text(source, part, OP_REMOVE) {
            return RelationshipOperation.Remove
        }
    }
    return RelationshipOperation.None
}

func semantic_operation_child(function: SemanticSymbol) -> SemanticSymbol? {
    let parent = function.contributor.parent
    if parent == null || !(parent!.role is ParticipantRole.Parent) {
        return null
    }
    let receiver = function.parameters.first
    // Accounting names the original participants, never replaceable caller slots.
    if (receiver == null || !(receiver!.acquisition is Acquisition.Value) ||
        receiver!.participant_view.parent != parent) {
        return null
    }
    let child = receiver!.parameter_function.next
    if child == null || !(child!.acquisition is Acquisition.Value) {
        return null
    }
    // A placement argument can also name C. Never search past this position.
    let view = child!.participant_view.parent
    if (view == null || !(view!.role is ParticipantRole.Child) ||
        view!.application.parent != parent!.application.parent ||
        child!.semantic_type != view!.concrete.parent!.semantic_type) {
        return null
    }
    return child
}

// A clone owns its parameters and locals, but never a second contribution.
func semantic_authority(function: SemanticSymbol) -> SemanticSymbol {
    let expansion = function.expansion.parent
    if expansion != null {
        return expansion!.producer.parent!
    }
    return function
}

// A named alias has no policy of its own. IR follows its selected slot.
func semantic_participant_slot(symbol: SemanticSymbol, function: SemanticSymbol) -> bool {
    let application = semantic_authority(function).application.parent
    if application == null || application!.policy is RelationshipPolicy.None {
        return false
    }
    if symbol.kind is Field {
        return symbol.application.parent == application && semantic_managed_handle(symbol)
    }
    let view = symbol.participant_view.parent
    if (view == null || view!.application.parent != application ||
        !semantic_role_type(view!, symbol.semantic_type!)) {
        return false
    }
    if symbol.kind is Parameter {
        return (symbol.parameter_function.parent == function &&
            symbol.scope.parent == function.function_scope.child)
    }
    return (symbol.kind is Local && symbol.acquisition is Value &&
        semantic_enclosing_function(symbol.scope.parent!) == function)
}

// A relationship owns the allocation, but not a reference per slot.
// Compare only the direct element: a nested array is not a participant.
func semantic_managed_buffer(field: SemanticSymbol) -> bool {
    if !(field.kind is SymbolKind.Field) || !(field.semantic_type!.kind is Array) {
        return false
    }
    let application = field.application.parent
    if application == null || application!.policy is RelationshipPolicy.None {
        return false
    }
    let element = field.semantic_type!.element.parent!
    let binding = application!
    return (semantic_role_type(binding.endpoints.first!, element) ||
        semantic_role_type(binding.endpoints.last!, element))
}

func semantic_managed_handle(field: SemanticSymbol) -> bool {
    if !(field.kind is SymbolKind.Field) {
        return false
    }
    let view = field.participant_view.parent
    if view == null || !semantic_role_type(view!, field.semantic_type!) {
        return false
    }
    let application = view!.application.parent!
    return field.application.parent == application && !(application.policy is RelationshipPolicy.None)
}

// Only a scalar handle carries a role. Never descend into array or tuple
// components when checking the declaration's outermost type.
func semantic_role_type(endpoint: ParticipantBinding, t: SemanticType) -> bool {
    let concrete = endpoint.concrete.parent!.semantic_type!
    return t == concrete || (t.kind is ScalarKind.Nullable && t.element.parent == concrete)
}

func semantic_declare_view(symbol: SemanticSymbol, endpoint: ParticipantBinding?) {
    if endpoint != null && semantic_role_type(endpoint!, symbol.semantic_type!) {
        endpoint!.declarations.prepend(symbol)
    }
}

func semantic_observe_view(fact: SemanticFact, endpoint: ParticipantBinding?) {
    if endpoint != null && semantic_role_type(endpoint!, fact.semantic_type) {
        endpoint!.observations.prepend(fact)
    }
}

func semantic_annotation_view(annotation: SyntaxNode) -> ParticipantBinding? {
    var node = annotation
    while node.kind is SyntaxKind.OptionalType || (node.kind is SyntaxKind.TypeGroup &&
        !node.has_text && node.children.get_count() == 1) {
        node = node.children.first!
    }
    let binding = node.binding.child
    if binding == null {
        return null
    }
    return binding!.symbol.parent!.bound_role.parent
}

// Only type arguments can determine a variable. A nominal head with the
// same spelling is not an occurrence of that variable.
func semantic_exposes(source: SourceFile, pattern: SyntaxNode, variable: Sym) -> bool {
    var work = [pattern]
    while len(work) != 0u64 {
        let last = len(work) - 1u64
        let part: SyntaxNode = work[last]
        work.truncate(last)
        if part.kind is SyntaxKind.TypeName {
            if semantic_name(source, part) == variable {
                return true
            }
        } else if part.kind is SyntaxKind.TypeApplication {
            work.push(part.children.last!)
        } else {
            for nested in part.children() {
                work.push(nested)
            }
        }
    }
    return false
}

func semantic_relation(analysis: SemanticAnalysis, source: SourceFile,
    root: SyntaxNode) -> Result<unit> {
    let global = semantic_package_scope(source)
    let variables: SyntaxNode = root.children.first!
    if !(variables.kind is SyntaxKind.TypeParameters) {
        return semantic_bind_interface(analysis, source, root, root, global)
    }
    let inputs = SemanticScope(analysis, global, null, null)
    let checked: Result<unit>
    {
        preserve inputs
        checked = semantic_relation_patterns(analysis, source, inputs, variables)
    }
    inputs.destroy()
    return checked
}

// Resolve fixed leaves once. A name like bool is a constraint, not another
// variable. Never resolve the entire application with its variables open.
func semantic_fixed_parts(analysis: SemanticAnalysis, source: SourceFile,
    inputs: SemanticScope, pattern: SyntaxNode) -> Result<unit> {
    let global = semantic_package_scope(source)
    preserve global
    preserve inputs
    var work = [pattern]
    while len(work) != 0u64 {
        let last = len(work) - 1u64
        let part: SyntaxNode = work[last]
        work.truncate(last)
        if part.kind is SyntaxKind.TypeApplication {
            for nested in part.children.last!.children() {
                work.push(nested)
            }
        } else if part.kind is SyntaxKind.ArrayType || part.kind is SyntaxKind.TypeGroup {
            for nested in part.children() {
                work.push(nested)
            }
        } else {
            semantic_pattern_types(analysis, source, global, inputs, part)?
        }
    }
    return Result<unit>.Ok(())
}

func semantic_relation_patterns(analysis: SemanticAnalysis, source: SourceFile,
    inputs: SemanticScope, variables: SyntaxNode) -> Result<unit> {
    let global = semantic_package_scope(source)
    for variable in variables.children() {
        let key = semantic_name(source, variable)
        semantic_unique(analysis, source, inputs, variable, key)?
        let binder = SemanticSymbol(inputs, null, key, SymbolKind.Type, null, false)
    }
    let name: SyntaxNode = variables.parent.next!
    let target = semantic_type_symbol(analysis, source, global, name)
    if target == null || !(target!.kind is SymbolKind.Interface) {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            301u32, "Expected a multi-class interface."))
    }
    let arguments: SyntaxNode = name.parent.next!
    if arguments.children.get_count() != target!.parameters.get_count() {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            303u32, "Wrong number of interface arguments."))
    }
    var marked = false
    for formal in target!.parameters() {
        if formal.declaration.first!.children.first != null {
            marked = true
        }
    }
    if marked == (arguments.parent.next == null) {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            304u32, "A relationship policy requires parent and child roles and vice versa."))
    }
    preserve global
    preserve inputs
    var cursor = target!.parameters.first
    for argument in arguments.children() {
        let parameter = cursor!
        preserve parameter
        if marked && semantic_participant_role(parameter) is ParticipantRole.Plain {
            if argument.kind is SyntaxKind.RoleBinding {
                return Result<unit>.Err(semantic_error(analysis, source, argument.span.start,
                    303u32, "An ordinary type argument cannot have a role label."))
            }
        } else {
            var pattern = argument
            if argument.kind is SyntaxKind.RoleBinding {
                pattern = argument.children.first!
            }
            for variable in variables.children() {
                if !semantic_exposes(source, pattern, semantic_name(source, variable)) {
                    return Result<unit>.Err(semantic_error(analysis, source, pattern.span.start,
                        303u32, "Each endpoint must determine every relationship variable."))
                }
            }
            if !(pattern.kind is SyntaxKind.TypeApplication) {
                return Result<unit>.Err(semantic_error(analysis, source, pattern.span.start,
                    303u32, "Expected a generic class endpoint."))
            }
            let owner = semantic_type_symbol(analysis, source, global, pattern.children.first!)
            if owner == null || !(owner!.kind is SymbolKind.ClassTemplate) {
                return Result<unit>.Err(semantic_error(analysis, source, pattern.span.start,
                    303u32, "Expected a generic class endpoint."))
            }
            let count = semantic_binders(owner!).children.get_count()
            if count != pattern.children.last!.children.get_count() {
                return Result<unit>.Err(semantic_error(analysis, source, pattern.span.start,
                    303u32, "Wrong number of endpoint arguments."))
            }
            let template = owner!
            preserve template
            semantic_fixed_parts(analysis, source, inputs, pattern)?
            template.patterns.append(pattern)
        }
        cursor = parameter.parameter_function.next
    }
    return Result<unit>.Ok(())
}

func semantic_match_relation(analysis: SemanticAnalysis, source: SourceFile, inputs: SemanticScope,
    root: SyntaxNode, pattern: SyntaxNode, actual: SemanticType) -> Result<unit> {
    for variable in root.children.first!.children() {
        let name = semantic_name(source, variable)
        let binder = SemanticSymbol(inputs, null, name, SymbolKind.Type, null, false)
    }
    if semantic_match_shape(source, inputs, pattern, actual, true) {
        preserve inputs
        semantic_constraints(analysis, source, inputs, root)?
        // Concrete type resolution records bindings on syntax. Never share
        // those bindings with another specialization of the same pattern.
        let copy_root = semantic_copy_template(root)
        semantic_bind_interface(analysis, source, copy_root, root, inputs)?
    }
    return Result<unit>.Ok(())
}

// A partner requested during binding has its ordinary members expanded
// immediately. Its patterns wait for this same growing-list walk.
func semantic_drain_relations(analysis: SemanticAnalysis, first: GenericSpecialization?) -> Result<unit> {
    var pending = first
    while pending != null {
        let instance = pending!
        preserve instance
        let template = instance.template.parent!
        for pattern in template.patterns() {
            var arguments = pattern.parent.parent!
            if arguments.kind is SyntaxKind.RoleBinding {
                arguments = arguments.parent.parent!
            }
            let root = arguments.parent.parent!
            let source = root.parent.parent!.root_source.parent!
            let inputs = SemanticScope(analysis, semantic_package_scope(source), null, null)
            // The partner request inherits depth, not lexical names.
            instance.owned_scopes.append(inputs)
            let actual = instance.declaration.child!.semantic_type!
            let result: Result<unit>
            {
                preserve inputs
                result = semantic_match_relation(analysis, source, inputs, root, pattern, actual)
            }
            inputs.destroy()
            result?
        }
        pending = instance.discovery.next
    }
    return Result<unit>.Ok(())
}

func semantic_discover_relations(analysis: SemanticAnalysis, first: GenericSpecialization?) -> Result<unit> {
    if !(analysis.relation_discovery is RelationDiscovery.Ready) {
        return Result<unit>.Ok(())
    }
    analysis.relation_discovery = RelationDiscovery.Draining
    let result = semantic_drain_relations(analysis, first)
    analysis.relation_discovery = RelationDiscovery.Ready
    return result
}

func semantic_bind_interface(analysis: SemanticAnalysis, source: SourceFile,
    binding: SyntaxNode, origin: SyntaxNode, inputs: SemanticScope) -> Result<unit> {
    let name: SyntaxNode = binding.children.first!
    if binding.children.get_count() > 3 {
        return Result<unit>.Err(semantic_unsupported(analysis, source, binding))
    }
    let global = semantic_package_scope(source)
    let target = semantic_type_symbol(analysis, source, global, name)
    if target == null || !(target!.kind is SymbolKind.Interface) {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            301u32, "Expected a multi-class interface."))
    }
    let template = target!
    // Contribution copies participant blocks. Direct requirements and bases
    // describe existing methods; neither names a block to install.
    let declaration: SyntaxNode = template.declaration.first!
    for part in declaration.children() {
        if part.kind is SyntaxKind.Function || part.kind is SyntaxKind.Extends {
            return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
                303u32, "A structural requirement cannot contribute relationship members."))
        }
    }
    let arguments: SyntaxNode = name.parent.next!
    let selection = arguments.parent.next
    var policy = RelationshipPolicy.None
    if selection != null {
        if !(selection!.kind is SyntaxKind.RelationKind) {
            return Result<unit>.Err(semantic_unsupported(analysis, source, binding))
        }
        policy = RelationshipPolicy.Refs
        if semantic_text(source, selection!, POLICY_OWNS) {
            policy = RelationshipPolicy.Owns
        }
    }
    var marked = false
    for parameter in template.parameters() {
        if parameter.declaration.first!.children.first != null {
            marked = true
        }
    }
    if marked == (policy is RelationshipPolicy.None) {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            304u32, "A relationship policy requires parent and child roles and vice versa."))
    }
    if arguments.children.get_count() != template.parameters.get_count() {
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            303u32, "Wrong number of interface arguments."))
    }
    preserve inputs
    preserve template
    var key = ApplicationKey { policy: policy, parts: [] }
    var parameter_cursor = template.parameters.first
    for argument in arguments.children() {
        var annotation = argument
        var label: Sym? = null
        if argument.kind is SyntaxKind.RoleBinding {
            label = semantic_name(source, argument)
            annotation = argument.children.first!
        }
        let parameter = parameter_cursor!
        preserve parameter
        let concrete = semantic_read_type(analysis, source, inputs, annotation)?
        parameter_cursor = parameter.parameter_function.next
        if marked && semantic_participant_role(parameter) is ParticipantRole.Plain {
            if label != null {
                return Result<unit>.Err(semantic_error(analysis, source, argument.span.start,
                    303u32, "An ordinary type argument cannot have a role label."))
            }
        } else if !(concrete.kind is ScalarKind.Class) || concrete.class_symbol.child == null {
            return Result<unit>.Err(semantic_error(analysis, source, annotation.span.start,
                304u32, "A participant requires a concrete class."))
        }
        key.parts.push(EndpointKey { concrete: concrete, label: label })
    }
    let existing = template.applications.get(key)
    if existing != null {
        if existing!.origin.parent == origin {
            return Result<unit>.Ok(())
        }
        return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
            302u32, "Duplicate interface binding."))
    }
    var role = template.parameters.first
    var position = 0u64
    for part in key.parts {
        if (policy is RelationshipPolicy.Owns && semantic_participant_role(role!) is ParticipantRole.Child &&
            (part.concrete.class_symbol.child!.counted_class ||
                part.concrete.class_symbol.child!.permanent_class)) {
            return Result<unit>.Err(semantic_error(analysis, source, name.span.start,
                304u32, "An owning relationship requires an ordinary child."))
        }
        let members = role!.member_scope.child
        if part.label != null {
            semantic_claim(analysis, source, name, template, key, position, part.label!)?
        }
        if members != null && members!.symbols.get_length() != 0u64 {
            if part.label == null {
                var item = members!.symbols.get_first()
                while item != null {
                    let member = item!
                    semantic_claim(analysis, source, name, template, key, position, member.name)?
                    item = member.scope.get_next()
                }
            }
        }
        role = role!.parameter_function.next
        position += 1u64
    }
    let application = MultiClassInstantiation(analysis, template, key, origin)
    let result: Result<unit>
    {
        preserve application
        result = semantic_contribute(analysis, template.declaring_source.parent!, application)
    }
    match result {
        Ok(_) => { return Result<unit>.Ok(()) }
        Err(status) => {
            application.destroy()
            return Result<unit>.Err(status)
        }
    }
}

func semantic_participant_role(parameter: SemanticSymbol) -> ParticipantRole {
    let node = parameter.declaration.first!
    let marker = node.children.first
    if marker == null {
        return ParticipantRole.Plain
    }
    if semantic_text(parameter.parameter_function.parent!.declaring_source.parent!, marker!, ROLE_PARENT) {
        return ParticipantRole.Parent
    }
    return ParticipantRole.Child
}

func semantic_fragment(endpoint: ParticipantBinding) -> SemanticSymbol? {
    let scope = endpoint.alias_symbol.child!.member_scope.child
    if scope == null {
        return null
    }
    return scope!.symbols.get_first()
}

func semantic_fragment_owner(function: SemanticSymbol) -> SemanticSymbol? {
    let endpoint = function.contributor.parent
    if endpoint != null && semantic_fragment(endpoint!) == function {
        return endpoint!.concrete.parent
    }
    return null
}

// Install every type alias before resolving any member. Block order need
// not match parameter order, and a method can mention a later role.
func semantic_contribute(analysis: SemanticAnalysis, source: SourceFile,
    application: MultiClassInstantiation) -> Result<unit> {
    let template = application.template.parent!
    let aliases = SemanticScope(analysis, template.scope.parent!, null, null)
    application.aliases.insert(aliases)
    var role = template.parameters.first
    for argument in application.arguments() {
        let bound = SemanticSymbol(aliases, null, role!.name, SymbolKind.Type,
            argument.argument_type.parent, false)
        let participant = argument.endpoint.child
        if participant != null {
            participant!.alias_symbol.insert(bound)
        }
        role = role!.parameter_function.next
    }
    for endpoint in application.endpoints() {
        if endpoint.label != null {
            let owner = endpoint.concrete.parent!
            let members = owner.member_scope.child!
            let symbol = SemanticSymbol(members, null, endpoint.label!, SymbolKind.Namespace,
                owner.semantic_type, false)
            application.contributions.append(symbol)
            endpoint.contributed.prepend(symbol)
            let placement = SemanticScope(analysis, null, symbol, null)
        }
    }
    // As in function specialization the private aliases replace the binders.
    let root = semantic_copy_template(template.declaration.first!)
    application.syntax.insert(root)
    let table = analysis.compilation.parent!.types.parent!
    preserve application
    preserve aliases
    var cursor = root.children.first
    // Export visibility follows the participant blocks.
    while cursor != null && !(cursor!.kind is SyntaxKind.Visibility) {
        let block: SyntaxNode = cursor!
        let bound = aliases.symbols.get(semantic_name(source, block))!
        let endpoint = bound.bound_role.parent!
        let owner = endpoint.concrete.parent!
        let layout = owner.member_scope.child!
        let members = if endpoint.label == null {
            layout
        } else {
            layout.symbols.get(endpoint.label!)!.member_scope.child!
        }
        let owner_name = owner.name
        preserve bound
        preserve endpoint
        preserve layout
        preserve members
        var item = block.children.first
        while item != null {
            let node: SyntaxNode = item!
            if node.kind is SyntaxKind.Field {
                // Annotations see the private aliases. Lookup follows the label,
                // but layout and definite initialization belong to the class.
                let annotation: SyntaxNode = node.children.first!
                let field_type = semantic_read_type(analysis, source, aliases, annotation)?
                let field = SemanticSymbol(members, node, semantic_name(source, node),
                    SymbolKind.Field, field_type, true)
                application.contributions.append(field)
                source.body_owners.prepend(field)
                endpoint.contributed.prepend(field)
                if semantic_body(field) != null {
                    return Result<unit>.Err(semantic_unsupported(analysis, source, node))
                }
                semantic_declare_view(field, semantic_annotation_view(annotation))
                layout.fields.append(field)
            } else if node.kind is SyntaxKind.Function {
                let identifier: SyntaxNode = node.children.first!
                let name = semantic_name(source, identifier)
                let part: SyntaxNode = identifier.parent.next!
                var placement: SemanticScope? = members
                if part.kind is SyntaxKind.RelationKind {
                    let owning = semantic_text(source, part, POLICY_OWNS)
                    if owning == (application.policy is RelationshipPolicy.Owns) {
                        // Only the private role alias sees this executable. Neither the
                        // class nor its label exports a method named destroy.
                        placement = SemanticScope(analysis, null, null, null)
                        bound.member_scope.insert(placement!)
                    } else {
                        placement = null
                    }
                }
                if placement != null {
                    let method = SemanticSymbol(placement!, node, name, SymbolKind.Function,
                        canonical_type(table, ScalarKind.Unit), false)
                    application.contributions.append(method)
                    endpoint.contributed.prepend(method)
                    source.body_owners.prepend(method)
                    if semantic_body(method) == null || name == owner_name {
                        return Result<unit>.Err(semantic_unsupported(analysis, source, node))
                    }
                }
            } else {
                return Result<unit>.Err(semantic_unsupported(analysis, source, node))
            }
            item = node.parent.next
        }
        cursor = block.parent.next
    }
    return Result<unit>.Ok(())
}

// No reservation table: existing names are in the concrete scope. Earlier
// roles in this same request have not been published, so consult their
// declared names only when they share this concrete class.
func semantic_claim(analysis: SemanticAnalysis, source: SourceFile, binding: SyntaxNode,
    template: SemanticSymbol, key: ApplicationKey, position: u64, name: Sym) -> Result<unit> {
    let concrete = key.parts[position].concrete
    let members = concrete.class_symbol.child!.member_scope.child!
    semantic_unique(analysis, source, members, binding, name)?
    var role = template.parameters.first
    var index = 0u64
    while index < position {
        let prior = key.parts[index]
        if prior.concrete == concrete {
            let inventory = role!.member_scope.child
            if (prior.label == name || (prior.label == null && inventory != null &&
                inventory!.symbols.get(name) != null)) {
                return Result<unit>.Err(semantic_error(analysis, source, binding.span.start,
                    302u32, "Conflicting participant contributions."))
            }
        }
        role = role!.parameter_function.next
        index += 1u64
    }
    return Result<unit>.Ok(())
}

pub func ApplicationKey.get_hash(self) -> u64 {
    var hash = 0u64
    if self.policy is RelationshipPolicy.Owns {
        hash = 1u64
    } else if self.policy is RelationshipPolicy.Refs {
        hash = 2u64
    }
    for part in self.parts {
        hash = hash !* 31u64 !+ part.concrete.get_hash()
        hash = hash !* 31u64
        if part.label != null {
            hash = hash !+ part.label!.get_hash()
        }
    }
    return hash
}

pub func MultiClassInstantiation.get_hash(self) -> u64 {
    return self.hash_value
}

pub func MultiClassInstantiation.key_equals(self, key: ApplicationKey) -> bool {
    if ((self.policy is RelationshipPolicy.Owns) != (key.policy is RelationshipPolicy.Owns) ||
        (self.policy is RelationshipPolicy.Refs) != (key.policy is RelationshipPolicy.Refs)) {
        return false
    }
    var current = self.arguments.first
    for part in key.parts {
        if current == null {
            return false
        }
        let argument = current!
        if argument.argument_type.parent != part.concrete {
            return false
        }
        let endpoint = argument.endpoint.child
        if endpoint != null {
            if endpoint!.label != part.label {
                return false
            }
        } else if part.label != null {
            return false
        }
        current = argument.instance.next
    }
    return current == null
}

func MultiClassInstantiation.MultiClassInstantiation(self, analysis: SemanticAnalysis,
    template: SemanticSymbol, key: ApplicationKey, origin: SyntaxNode) {
    self.policy = key.policy
    self.hash_value = key.get_hash()
    origin.admissions.prepend(self)
    var role = template.parameters.first
    for part in key.parts {
        let argument = MultiClassArgument(self, part.concrete)
        let kind = semantic_participant_role(role!)
        if key.policy is RelationshipPolicy.None || !(kind is ParticipantRole.Plain) {
            let participant: SemanticSymbol = part.concrete.class_symbol.child!
            if key.policy is RelationshipPolicy.Owns && kind is ParticipantRole.Child {
                assert(!participant.counted_class && !participant.permanent_class)
            }
            let endpoint = ParticipantBinding(self, participant,
                part.label, kind)
            argument.endpoint.insert(endpoint)
        }
        role = role!.parameter_function.next
    }
    let inserted = template.applications.try_insert(self, key)
    assert(inserted)
    analysis.applications.append(self)
}

func MultiClassArgument.MultiClassArgument(self, instance: MultiClassInstantiation,
    concrete: SemanticType) {
    concrete.dependencies.prepend(self)
    instance.arguments.append(self)
}

func ParticipantBinding.ParticipantBinding(self, application: MultiClassInstantiation,
    concrete: SemanticSymbol, label: Sym?, role: ParticipantRole) {
    self.role = role
    self.label = label
    application.endpoints.append(self)
    concrete.roles.prepend(self)
}
