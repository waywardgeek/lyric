# Chapter 18 — Modules and Packages

![Loading relationships](figures/ch17-modules.svg)

![Package relationships](figures/ch17-packages.svg)

**SourceModule** represents one directory/import unit. Compilation owns it, but it
does not own the source files it groups. A source belongs to one module and may
import several others; modules retain the reverse importer links.

**SemanticPackage** represents one logical naming and privacy identity. Analysis
owns it. Its source memberships and declaration-scope link are non-owning and
reciprocal. Rechecking a program replaces package identities without replacing the
loaded module graph.

**Compilation, SourceFile, SemanticAnalysis, and SemanticScope** keep their earlier
ownership roles. Compilation remains the one owner of source files. The new module
and package memberships do not create another source manager. The relationship
companion is [Chapter 18 relationships](figures/ch17-relationships.md).

**Historical Edition 1 evidence.** The reference has passed cumulative Debug/Release checks and the focused checks
recorded in the development notes; this is not a full eight-mode campaign.
The single code and chapter reviews are complete and their corrections are
incorporated. A fresh isolated student passed the applicable checks with documented
setup and contract clarifications. Bill ran and accepted the walkthrough. The
reference also passes the amended executable-output naming checks in both
configurations. These results do not imply installation or publication. These receipts do not certify the Edition 2 Lyric implementation or its human acceptance.

## TL;DR

A module tells the compiler **which files to load**. A package tells it **which
names belong together and who may use private declarations**. These are different
questions. A package may span modules, and a module may contain several packages.

Directory input loads immediate `.ly` files plus explicit module imports.
Imports are file-local and nontransitive. Loading an implementation into the
program does not make its declarations visible in every file. Package aliases
shorten names; they do not import anything or grant permission.

Same-package class declarations contribute to one class identity and layout.
Every contribution must consistently say `class` or `value class`; discovery order
cannot choose the class's ownership semantics. Each member retains the source of
its own declaration. Separate callable
bodies implement the declaration's contract; they do not create another callable.
Parameter names, types, modes, and results must agree.

The native `lyric` command compiles to an executable without running it. Directory
programs enter through `main.main`; single-file programs enter through `main` in
that file's package. Inspection modes remain available.

## Load files without inventing visibility

Start with the existing Compilation and its ordered source list. Add a
compilation-owned module object with resident-file and importer collections. A
source retains its module and direct imports. Every relationship operation updates
both ends before returning and validates both endpoints before changing either.
A resident is a borrowed file, not a child to destroy. A direct import, in
contrast, depends on **both** its source file and its target module. Give each
endpoint an owning doubly linked list of these edges. Destroy either endpoint
and the edge disappears from the other in constant time. Neither endpoint
owns the other. Detaching a resident does not erase its imports. Refuse to
remove a still-linked module from compilation ownership. Fold repeated imports
in discovery; the underlying operation still refuses duplicate attachment.

Changing the graph can invalidate a checked program even when no handle
is dangling. Removing a direct import, for example, can make a previously
legal call inaccessible. Validate the operation first: a refused duplicate
must leave the **same** analysis attached. Before an accepted change, retire
the compilation's analysis. For destruction, use the source, module or import
edge's final hook while its parent links still exist. The first hook clears
the analysis link; later hooks in the cascade find nothing to retire. Leave
unlinking to generated cleanup. Observe the surviving compilation, never a
saved handle to a retired analysis.

Start `load_program` with an empty compilation. Normalize the root directory
and index it **before** reading imports, even for a single-file root. Otherwise
a cycle back to that directory can accidentally load the file's neighbors.
Use a temporary `HashIndex` borrowing modules by normalized directory bytes:
a normalized directory path is a genuine lookup key. Compare full keys on collisions.
The compilation's append-ordered module list already supplies a queue. Read
the successor **after** processing each module: processing the old tail may
have appended the next module. Sort immediate `.ly` names in ordinal order
before appending sources. Do not recurse through arbitrary subdirectories.

Resolve every dotted import relative to the selected program root, even when the
import occurs in a nested module. Single-file input loads only that file and its
explicit imports; it must not sweep in adjacent experiments. Its parent directory
is the import root. Lexical path normalization is not proof that symlink aliases
identify the same physical directory.

Retire the temporary index on every exit. On failure, save the diagnostic
with an independent copy of the offending path, then empty the compilation
of sources and modules. Retry on that same compilation. An imported parse
error must not acquire the entry file's name during rollback.

## Parse package identities, not a directory convention

A file can start with one package header:

```lyric
package example.counter
import common
alias example.counter as counter
```

Comments and separators may precede the header. Omitting it means package `main`.
A later package header is an error. Dotted package names have no implicit
parent/child privileges. Lowercase directory names are a convention, not a rule
that identifies packages with directories.

Represent package and alias names as ordered syntax name components. An alias
stores its target components followed by its local name as flat children:
`alias library.model as m` contains `library`, `model`, then `m`. Validation and
lookup must consume every target component before the final alias child; treating
the first child as a nested package path loses `model`. An import
has one `Name` child per identifier, in order. Join their source spans with
`/` under the import root: `import nested.leaf` selects `nested/leaf`.
Do not copy the dots, comments or whitespace between components. Keep package and alias recognition
contextual at declaration boundaries; do not turn useful ordinary identifiers
into global keywords unnecessarily. Update the handwritten parser and PEG together
and retain syntax-tree fixtures, not recognition results alone.

## Collect identities before checking bodies

Attach every source to its package first. Create one declaration scope per package
under the shared builtin scope. Then collect declarations before signatures and
bodies. This lets declaration cycles work without copying imported symbols into
local scopes.

A canonical symbol remains authoritative. Raw lexical/member lookup still serves
collision checks, no-shadowing rules, and structural body binding. Source-name
resolution is a different operation: it uses the referring syntax's source and
skips declarations whose modules are unavailable to that source while continuing
the lexical search. If raw lookup finds a declaration but no accessible candidate
exists, preserve the visibility diagnostic rather than reporting an unknown name.
Never hide duplicates by filtering before duplicate detection. This distinction
also prevents an unrelated loaded package member from shadowing a usable package
name; Chapter 29's library integration exposed that case.

For a declaration to be available, its source must be the referring source, belong
to the same module, or belong to a directly imported module. Same-package access
may then use private declarations. Cross-package use requires `pub` and an
explicit package-qualified name, possibly shortened by a file-local alias.
Aliases confer neither loading nor permission.

Before treating a name as a package qualifier, check whether any source module
in that package is available to the referring file: its own module, a direct
import, or an automatically available standard-library module. Loading a package
elsewhere in the program does not make it a qualifier here. For example, an
application's `package state` must not break `state.lower` inside a library that
uses a local variable named `state` and does not import that application module.
Use the package's existing source memberships and each file's module/import
relationships for this check; no second visibility registry is needed.

A visible package and lexical declaration with the same qualifier are still
ambiguous. For `library.model.answer()`, resolve the **whole** package
path `library.model`, but look up **only the first name** `library` as a
possible lexical receiver. A visible parameter named `library` competes
with that visible package even though the path has two components. Report
LYC302 at the qualifier before resolving `answer`. A chain rooted in a call
or index is a receiver expression, not a package path.

Once a visible package qualifier is selected, check the requested
member's module availability and privacy as before: rejection must not fall back
to an unrelated receiver expression. Package visibility does not expose all its
contributing modules, and an alias does not widen visibility.

Apply that same resolution rule to enum constructors, `is` tests, and match
patterns. Resolve the enum's package or alias before looking up its variant;
then compare the canonical enum identity (or specialize the named template).
Obtaining an enum value through a bridge does not authorize naming its hidden
declaration in a test or pattern. A qualified name is not an object receiver,
and must not bypass the source file's direct-import and privacy checks.

A function can return a type without granting access to all that type's members.
The bridge tests demonstrate this: importing a bridge that returns a record does
not import the record's declaring module. Field and method access still consult
their own canonical declarations. Provisional type hints must follow the same
policy, while leaving diagnostics to normal expression checking.

## Combine classes without making the first file special

A class contribution joins the existing same-package class symbol and member
scope. Every contributing header must agree on countedness: all say `class`, or
all say `value class`. Compare the incoming header's `value` modifier with the
canonical class before attaching the new declaration or collecting its members.
Reject a mismatch in either discovery order. The first declaration can remain a
diagnostic anchor only because all accepted declarations agree on this policy. Do not clone the symbol, concatenate generated source, or invent a
primary declaration category. Duplicate fields and conflicting members remain
errors in the shared scope.

The symbol retains all contributing syntax declarations, and every declaration
points back to that symbol. Destruction clears every endpoint. Extending this
relationship from one declaration to several must preserve its existing live
source, same-analysis, and same-compilation validation; passing a build cannot
prove those preconditions survived an edit.

An available public contribution can expose the class identity, independently of
which file was encountered first. Each field and method still has its own source
and privacy check. Whole-object initialization, storage, and cleanup enumerate the
complete member scope, including members invisible to the caller.

This distinction matters during construction. Reject an explicit initializer for
an inaccessible field before checking its value, but do not remove the field from
the object's completeness check. An omitted private field with a valid declared
default can initialize internally; an omitted required field is still missing.
Likewise, an accessible class does not automatically expose a private constructor.

Lower and emit each canonical class once. Otherwise accepting duplicate syntax
would create duplicate destruction functions or layouts. Find final hooks in the
complete member scope, not only the first declaration's syntax. The runtime split
class test initializes fields from two contributions, calls the combined method,
and observes its final hook during explicit destruction.

Use the canonical member scope's `fields` for IR field labels and C layout
preparation. Walk every physical slot once, not just the first header's children
or the fields mentioned by instructions. An unused `(i32, i32)` field in a
second header still needs a tuple definition before C can declare the slot.
An array can mask the mistake: generated cleanup touches it, incidentally
registering its type. A plain integer pair needs no cleanup.
Do not use the IR inspection type list as a layout inventory. It starts at
node types and follows their elements and components, not the fields behind
a class handle. An unused pair can be absent there and still be required in C.

Counted contributions use the same complete layout and cleanup rules. In the
runtime check, a `value class` owns two counted leaf fields declared in different
files. A copied alias keeps the parent alive; leaving the helper runs its final
hook once and releases both leaves once. Header consistency lets existing counted
copy/drop behavior operate on the complete canonical class without a new runtime
mechanism.

## Attach bodies to contracts

A semicolon declares a body elsewhere; an empty block supplies a real no-op body.
Register bodyless top-level contracts before binding definitions, so file order
cannot make a body become the authority for the signature. A direct definition
with no separate contract still declares its own callable normally.

A separate body must have the declaration module available in the same package.
Attach it through the existing reciprocal Implementation relationship. The caller
uses Declaration for access and does not need to import the body module. Require
exactly one body, including for unused ordinary declarations. Reject undeclared,
duplicate, missing, or conflicting bodies with the documented contract diagnostic.

Ordinary top-level functions and struct/class methods share this mechanism. Class
constructors and final hooks also use it; their normal initialization and cleanup
rules still apply. Distinct body-local parameter symbols remain useful, but their
spellings must match the declaration, just as types and reference modes must.
The two sides must also agree on whether `self` has a type annotation.
For example, `get(self)` cannot implement `get(self: Point)` or vice versa,
even when both resolve to the same type and permission. Follow the contract
parameter's declaration link and compare annotation presence before resolving
an explicit body type. No extra receiver flag is needed.

Earlier retained tests permitting renamed parameters have been migrated rather
than silently tolerated.

For a generic top-level callable, validate header obligations before removing the
unused template from the concrete checking queue. The body must repeat the same
generic parameter names and arity, value-parameter names and arity, and reference
modes. These are syntax-level obligations even when nobody calls the template.
Concrete parameter and result types are compared when the template is specialized;
we do not invent source-text type equality or a second symbolic type system.

Clone the contract for the specialization. For a separate body, clone its
implementation too. The concrete symbol retains counted syntax through its
`declaration` and `implementation` relationships. There is no additional
collection of owned nodes. Keep a local counted root during checking; publish
the implementation link only on successful binding. A rejected signature may
therefore leave no such link. Verify retirement through retained syntax whose
backlinks must clear, never by dereferencing a destroyed symbol.

Give contract and body separate parameter scopes under the same concrete type
bindings. Each `typeof(value)` must resolve its own parameter, not one from
the other tree. Use `semantic_bind_body` while completing the signature, before
the caller can use its result. Otherwise a bad result can surface as an unrelated
caller error. Generic methods remain outside this increment.

Generic argument inference also resolves names in the declaration file. For
`func extract<T>(item: local.Box<T>) -> T`, resolve `local.Box` through that
file's package alias and direct imports before comparing the argument's canonical
generic template and inferring `T`. Do not flatten the member chain into a bare
name, or use the caller's aliases and imports. The caller supplies the argument
type, not permission for the declaration to name another module's types.

## Keep each offset with its file

Use `declaring_source` for the contract and `semantic_body_source` for the
executable body, including during C emission. The hub-and-spoke walkthrough
exposed a failure that successful binding did not: a checked arithmetic site
in Worker indexed Common's shorter source. A longer file could instead have
silently supplied the wrong operator.

Lifetime diagnostics follow the same rule. In `ir_object_error` resolve
`semantic_body_source` from the callable, then `semantic_site_source` from
the offending instruction’s origin. Use that file for both the position and
the reported path. Put a one-line declaration in one file and a use after
`destroy` on line five in another: LYC330 must identify the use in the second
file. Check the program without executing it.

`gen T` and `T` describe different callable kinds even on an unused template.
Compare that fact early. Count syntactic yields on the bound definition, not
the empty header. Diagnose a bad count at the contract; a missing implementation
is a contract error, not a zero-yield definition. Clone the actual definition
for each expansion. Read generic binder names from the contract file.

One expanded function may use both files repeatedly. Schedule `LowerStep.Source`
with the existing lowering work. Evaluate arguments in the caller, switch to
the producer for its statements and yielded expression, enter the consumer's
file for its inline block, then restore the producer. Restore the caller when
generation ends. Push work in reverse execution order. For later reads outside
that walk, including emitted check locations, `semantic_site_source` follows
the enclosing function, with a fallback for defaults. To expose accidental
success, pad the producer beyond the length of the caller and check the sum
**after** iteration; an assertion inside an unvisited loop proves nothing.

## Select one entry point, then use it everywhere

The selected package is an explicit analysis policy. Directory input selects
package `main`; single-file input selects its declared package. Checking and C
emission must use the same policy. The old emitter independently selected a
function named `main`, which could execute a different package's function from the
one the checker approved. Competing-entry execution tests now prevent that.

An empty library can be checked. An empty executable has no entry and is rejected
with `LYC305`; its diagnostic identifies the absence of a source rather than
indexing an empty source list. Token and syntax inspection remain single-file
operations; semantic checking, IR inspection, and C emission load the module
closure. Loading the closure is separate from requiring an entry point:
`--inspect-ir` accepts library code without `main`, while executable checking and
emission validate the selected entry package. Preserve that distinction when
sharing the driver's loading path.

## Produce an executable without running it

Keep compilation orchestration in the driver. Build a real compiler executable named `lyric`, not a shell wrapper that rebuilds the compiler on every invocation. The original C# edition used a framework-dependent .NET apphost and kept `Lyric.dll` for inspection and grader entry points; that packaging is historical, not a required mechanism for the Lyric implementation. Preserve the inspection interfaces and migrate their invocation at chapter entry.

`lyric INPUT [-o OUTPUT]` defaults to the input file path with its final suffix removed: `lyric foo.ly` produces `foo`, and `lyric src/foo.part.ly` produces `src/foo.part`. Directory input defaults to `a.out`. Edition 2 also uses `a.out` for a file
without a suffix: stripping nothing would name the source itself. Explicit
`-o OUTPUT` overrides the default, but must not identify any loaded source.
Check filesystem identity, not just path spelling: a hard link has a second
name for the same file. Emit temporary C through the real
backend, invoke `cc` directly with an argument list, drain its output streams, and
wait for completion. Only a successful toolchain result may replace the requested
output. Preserve an existing output on compiler or toolchain failure. Clean up
temporary artifacts and report cleanup failures explicitly. Toolchain failure uses
`LYC006`, not the existing Unicode-inspection diagnostic code.

Compilation never executes the output. Bootstrap/build prerequisites, C-toolchain availability, source compilation, output production, and running that output are separate facts. No installation or PATH modification is needed for the chapter's demonstration.

## Exercises and verification

Run from `edition-2` with the approved matching bootstrap and library.
Set `LYRIC_BOOTSTRAP` to the absolute DLL path and `DOTNET` to the approved
fast launcher (inserts `--fast` after the operation). Use the existing offline
PEG setup, Python 3 and `cc`. Probe builds copy tracked compiler sources;
check that no required source is missing. Use fresh build outputs.

```sh
set -e
export LYRIC_CANDIDATE_ROOT="$(cd .. && pwd)"
export NODE_PATH="$LYRIC_CANDIDATE_ROOT/tools/peg/node_modules"
for OPT in 0 2; do
    export OPT
    bash build.sh
    compiler="$PWD/build/O$OPT/lyric"
    LYRIC_LEXER_COMMAND=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$compiler")
    export LYRIC_LEXER_COMMAND
    node tools/peg/test.mjs graders/ch17/syntax.json
    python3 graders/ch03/recognition.py --fixtures graders/ch17/syntax.json -- "$compiler"
    python3 graders/ch03/trees.py -- "$compiler"
    for probe in diagnostics module discovery package package_check; do
        python3 "graders/ch17/${probe}_native.py" .
    done
    python3 graders/ch17/cli_check.py "$compiler"
    python3 graders/ch17/native_cli.py --compiler "$compiler"
    python3 graders/ch16/generators.py "$compiler"
    python3 graders/ch16/array_iteration.py "$compiler"
done
```

Try `lyric fool.ly` in an empty directory. No source file exists yet, so
there is no source location to report. Keep the input as written alongside
the absolute lookup path. If the initial probe fails, copy the original
spelling into the diagnostic before returning. Reserve “Cannot find” for
an absent path; do not report an unreadable input as missing. Quote the
path as JSON in the driver. For a missing import, point instead to the
import declaration and show the attempted directory.

Read the [grader contract](../graders/ch17/README.md). Python compares actual
observations; the Lyric probes do not supply expected answers. Check discovery
and rollback before visibility, then class and contract links before execution.
The package program must print `777EFMDSXBVCLL` without a newline at both C
optimization levels. Those levels are separate from the compiler build above.
Run the retained cumulative checks too. Retry `--check src/main.ly` and record
the first unsupported construct. A successful parse or fast bootstrap build
is not a successful lifetime check of the compiler.

## Take it for a Spin

The working [hub-and-spoke example](../../examples/ch17/README.md) places all Counter
state and declarations in Common. The worker imports Common and implements the
bodies. A separate composition file loads the worker, while the caller imports
only Common. Both module files use the same package; directory and package
identity are visibly different.

From `edition-2`, after the build:

```sh
work=$(mktemp -d) || exit 1
./build/O0/lyric ../examples/ch17/hub-spoke -o "$work/counter" || exit 1
"$work/counter" || exit 1
rm -rf "$work"
```

The compiler produces the executable without running it. Invoking it
prints `seven` and a newline. The program explicitly destroys its Counter. The
last command removes only this walkthrough's temporary output directory. There
are no network requests, credentials, services, or paid external effects.

**Historical Edition 1 walkthrough receipt.** This exact Debug apphost walkthrough passed in the authoring session, including
exit zero and empty stderr. Bill subsequently ran and accepted it. The fresh
student also reported its own walkthrough; agent-run evidence remains distinct
from Bill's human-use acceptance.

The Edition 2 O0 walkthrough also printed exactly `seven` and a newline in a
separate execution. This was an agent run, not new human acceptance.
