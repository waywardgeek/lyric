# Chapter 39 — Independent source trees

![Discovery owns trees. The importing and target trees both own each binding. Module membership is nonowning.](figures/ch39-trees.png)

**ModuleDiscovery** owns the **SourceTree** objects for one pass. A tree
knows its normalized root directory and whether it is bundled. Its `work`
link leads back to discovery. A **SourceModule** still belongs to the
compilation. During discovery its `tree` link answers one question: where
does an import in this module start?

Read the two arrows to **SourceBinding** as two *different* trees.
The origin lists its `dependencies`; the target lists its
`clients`. Both own the binding. Follow `origin` or `target` back. The binding
holds the name used at the origin. Neither endpoint owns the other.

**RootInput** is a value, not a link. It saves three byte strings for the
driver: origin, local name and target. The graph can disappear while these
instructions for constructing another graph survive.

## Introduction

Our first JSON application and its library both wanted to write `import common`.
Which directory should we put first on the search path?

Neither. Put the application's directory first and the library may compile
against the customer's declarations. Reverse them and the customer gets the
library's. The same two words have different meanings because different
projects wrote them. A search order throws away the fact we need.

Then we moved the UTF-8 codec out of JSON. JSON calls it `utf8`. An application
can call the very same library `unicode`. Where would you store its name?
Not on the codec. A new customer shouldn't have to ask the first customer
what to call a dependency.

## TL;DR

Give each module a tree. Give each dependency a name local to its origin.
Resolve only the first import component through that tree's outgoing bindings.
Continue beneath the selected root. Admit the resulting directory once and
remember its tree **before** visiting its files. Keep the rules for packages,
privacy, direct imports and entry selection intact.

## What the compiler is told

From the application, a build tool might issue this command, with `J` and
`U` set to absolute source directories:

```text
lyric main.ly --bind "$J" utf8 "$U" \
    --bind . json "$J" --bind . unicode "$U" -o summary
```

`--bind FROM NAME TO` describes one edge: when code in the source tree
rooted at FROM imports NAME, start at TO. The application is just another
importer. Resolve both directories relative to the command's working directory;
`.` works here because we are standing in the application root. The paths name source roots,
not manifests. The caller selects versions, obtains sources and resolves
physical paths. The compiler uses normalized path spellings, not filesystem
identity. Don't count on it to collapse symlink aliases.

| Written in | Import | Directory |
|---|---|---|
| Application | `common` | application root / common |
| Application | `json` | J itself |
| Application | `json.common` | J / common |
| JSON reader | `common` | J / common |
| JSON reader | `utf8` | U itself |
| Application | `unicode` | U itself |

If U declares `package utf8`, the application still writes `utf8.validate`.
The binding doesn't rename a package. Nor does the existence of a binding
import anything. JSON can load implementation modules through its assembly
file while the customer imports `json.common` directly for the declarations.
The customer doesn't inherit the assembly file's imports.

## Build the graph before walking the files

Start with the supplied compiler immediately before this increment
(`a50786b` for the canonical source). Use its language to implement the new
options; don't require them to compile the compiler itself. Read the complete
Lyric cheat sheet and the public grader first. Keep the hub-and-spoke split.

In `src/common/model.ly` declare the types and the four maintained links in
the [relationship inventory](figures/ch39-relationships.md). Declare
`load_bound_program` with the same compilation, input and library directory
as `load_with_library`, followed by `roots: [RootInput]`, returning `Diagnostic`.
Preserve the old entry points for callers with no bindings. Put the bodies
in `src/source/source.ly`, not Common.

In `src/main.ly` collect repeated options into an owned array. Check operand
counts before accessing arguments. Use fresh storage for each description.
Require an explicit origin for every binding, including the application's.
Reject an empty origin. Validate names before using them as paths.
Reuse the scanner and tokenizer on a short-lived compilation, not a synthetic
file attached to the user's program. Require an identifier starting at offset
zero whose byte length equals the entire argument. A keyword, `_`, `a.b`,
`../a` or a name surrounded by spaces isn't such a token. Destroy the scratch
compilation on failure as well as success. Don't duplicate Unicode rules.

In the loader distinguish the directory where a walk starts from its import
root. An application file uses its containing directory as root but does not
load every sibling. A directory entry starts with its immediate sources.
The bundled library has its own tree. Starting another walk in its `float`
subdirectory must reuse that tree so `import ryu` starts at the library root.

Create trees through constructors that attach them to discovery. Compare
normalized directories, not argument positions. Configure in two passes:

1. Require an existing target directory. Reject the application directory
   as a target, even when the origin is a library. The application can use
   libraries; they cannot bind back to it. Find or create one tree per target. Two edges to U
   must end at the same object. Find the bundled tree too, then reject it as
   an external endpoint. Hiding it from lookup could create a second identity
   for the same directory. Never infer bundled status from list order.
2. Resolve each origin against the application and known trees. Reject unknown
   origins, bundled endpoints, duplicate names at one origin and names that
   compete with a local directory at that origin. Check the local path even
   for an unused binding. Don't treat an I/O failure as proof of absence.
   Reject a binding whose origin and target are the same tree. Compare the
   resolved trees, not the spelling of their paths. Sharing a target across
   different origins is fine. Validate before linking. The binding constructor takes both endpoints and
   attaches through their two list operations. The same name at another origin
   is independent.

Try these steps in the opposite order on the command above. The first `--bind`
mentions J before the application binds `json` to J. Rejecting it at that point
would make argument order part of the language.

## Resolve an import once

In `source_visit`, start with the importing module's `tree.parent`. Examine
`declaration.children.first`, using its span in the source bytes. Compare the
whole identifier with names in that tree's dependencies. On a match switch
to the binding's target and advance past that child. On a miss keep **both**
the tree and the first child. Append remaining identifiers separated by
slashes, not the punctuation or whitespace between them. An empty suffix
selects the target itself. Never restart binding lookup halfway down a path.
There is no fallback to the application when a library-local path is missing.

Pass the chosen tree as well as the resulting directory to `source_admit`.
A hit in `work.directories` must agree on tree identity. On a miss insert the
module, establish its nonowning tree membership and queue it before descending
into its imports. Reuse the compilation's existing module order. Publishing
before descent lets a cycle find the first module again. Changing only the
path would find JSON correctly but resolve its *next* import in the app.
Keep the existing file-to-module `ModuleImport` links: a tree binding selects
a directory, whereas an import records which file actually used it.

The directory index answers a genuine keyed question. Once you have a module,
follow its tree link instead of hashing the module to recover its owner.
Scanning outgoing names costs at most that project's dependency count per
import, not the number of imports in the program.

## Tear it down, then try again

Preserve atomic discovery. On rejection copy diagnostic data out before
retiring temporary state and leave the failed load empty. Use path diagnostics
for binding errors, not a fictitious source line. A competing local directory
must identify that local path (`LYC008`); a missing imported module in an
external tree must identify the missing path there (`LYC009`). Preserve the
ordinary unbound input diagnostic `LYC004`.

Suppose the application root is the bundled library directory. You can
reject that collision before admitting a module, but the caller still needs
`LYC004` **and the normalized directory path** after rollback. Save the path
before returning. Chapter 19's library probe reads the diagnostic directly;
matching the driver's printed message alone wouldn't catch a lost path.

Generated teardown removes a binding from both lists when either owning tree
dies. Destroying discovery detaches the module links without destroying the
compilation's modules. Don't write a second cleanup walk. When float formatting
requires a fresh compilation, pass the original descriptions to both attempts.
Rebuild links, never save handles into the discarded graph. Use the same
resolution policy for checking, C emission, header emission and native builds.

## Exercises and completion

1. Implement the model, driver and loader above. Trace `json.common` from the
   application and `common` from JSON. Explain which steps differ and which
   module they share. Why can't a library use its caller's bindings?
2. Draw the two incoming edges to U. Remove one origin. Explain what retires,
   what remains, and why the next float retry needs no surviving tree handle.
3. Unpack `previous.tar` in an empty project directory. It supplies the
   predecessor sources and build inputs. The handout supplies this chapter
   and its figure, `docs/lyric-cheat-sheet.md` and `graders/ch39/roots.py`
   separately. Place them at their project-relative paths. Keep the supplied
   `bin/lyric` and `bin/stdlib/` together outside the project directory.
   Use GNU Make, Python 3 and a C11 toolchain for the focused check.
   For the retained suites, provide Python 3.10 or newer (`zip` with
   `strict=True`), Node with the pinned Peggy installation, and a local Git
   index listing `src` and `build.sh` for the native probes. A fresh index
   suffices; the student doesn't need the publisher's repository history.
   Check that the student can run both interpreters inside the test environment.
   Set `PREVIOUS` to the absolute path of the supplied predecessor executable
   with its adjacent `stdlib/`. It must compile an ordinary program but reject
   `--bind`. Do not include the distribution bootstrap pair in the exercise:
   even the earlier checkout contains generated C with the new binding model.
   A release seed can build the right sources and still reveal the answer.

From the project root, after implementing the new behavior:

```sh
make release LYRIC_BOOTSTRAP="${PREVIOUS:?set PREVIOUS to the predecessor compiler}"
python3 -B graders/ch39/roots.py "$PWD/build/O2/lyric"
```

**CH39-ROOTS** is retained. There are no new chapter-only checks. Keep all
previous retained obligations; this focused command alone is not cumulative
qualification. Read the public Python grader unchanged. Neither Lyric nor C#
implements grading logic. The Lyric inputs exercise the real compiler.

Each subprocess has 120 seconds. A positive build must exit zero with empty
stderr and produce the executable; compiler stdout is not compared. Its program
must exit zero with empty stderr and exactly `42` and `1.25` on separate lines
with final LF. The two local modules contribute 10 and 30. Two callers each
add one through different names for a single third tree. The float exercises
the retry. Move just the library's edge to the application, then separately
create a local directory competing with the original binding. Each refusal
must exit 1 with empty stdout, the code and path described above on stderr,
and no output executable. The grader prints `PASS CH39-ROOTS` on success.
Report the compiler used, commands, results, limitations and any assistance.

## Take it for a Spin

From the repository root after the build above, try letting a customer name
a library whose package is called `measure`. This local experiment needs no
network or account. It compiles in a disposable directory and removes it on exit.

```sh
(
set -eu
compiler="$PWD/build/O2/lyric"
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
cd "$d"
mkdir app library
printf '%s\n' 'package measure' 'pub func width() -> i32 { return 42 }' > library/rule.ly
printf '%s\n' 'import ruler' 'func main() {' '    println(measure.width())' '}' > app/main.ly
"$compiler" app/main.ly --bind app ruler library -o demo
./demo
)
```

Expect `42`. Change `ruler` to `stick` in both the import and the option.
Leave `measure.width()` alone. The result is still `42`: you changed the
customer's vocabulary for finding the source, not the author's package.

Here the shell is in the parent of `app`. From inside `app` the equivalent
arguments are `main.ly --bind . ruler ../library -o demo`. Changing the
working directory changes the relative paths, not the dependency graph.
