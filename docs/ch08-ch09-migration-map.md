# Chapter 8/9 migration map

Status: Python grader split verified; teaching, diagrams and index migrated. IR migration through classes verified locally; see the [Chapter 9 review](ch09-implementation-review.md) for the checked campaign.
Recovery commits: `c13dd4260371891f615b424c8f73eb6ab69958ab` preserves the tested
pre-IR compiler; `6a9aa696f0945799bb906fe61b17cab2b4bbec2a` preserves the approved
IR-first plan and core operand/deletion contract. No automatic rollback/reset.
Historical receipt paths and historical Edition 1 chapter numbers remain historical.

## Teaching responsibilities

| Old location | New responsibility/location |
| --- | --- |
| Chapter 9 scalar/structured IR and array ownership | Chapter 8: Make Execution Explicit, through Chapter 7 language |
| Chapter 8 nominal/member/class storage/runtime | Chapter 9: Classes, Ownership, and Finalization on IR |
| Chapter 9 class operations/generated destruction/counting | Integrate into new Chapter 9, not a prerequisite for new Chapter 8 |
| Syntax-based lifetime analysis and emitter reconstruction | Migration baseline only; replace with analysis/emission of explicit IR |

New Chapter 8 must include IR-based lifetime analysis, not merely the old chapter's
structural validator after AST lifetime checking. Source name/type checking remains
frontend work. No --check success, inspection publication or C output may bypass
required lifetime checks during migration. The foundation finishes on language
through Chapter 7; class extension is a distinct later verified boundary.

Retain the book's useful historical story, labeled as original Edition 1 history
where its old order/results are mentioned. Update current prerequisite and cross-link
text by meaning, not a global substitution of numbers. Move diagram names/links
with their responsibilities. Permanent types do not own/reclaim IR. Field cleanup
is reverse declaration order after the user finalizer, as resolved with Bill.

## Fixture inventory and routing

The first source-only inventory counted 137 entries. It matched the original file
hashes but missed `CASES.extend` and the independent negative list in `ir.py`.
The corrected inventory includes eight additional execution cases (including the
1,500-addition expression) and the `semantic-first` diagnostic. Count the cases
actually iterated, not only the first assignment. The ignored local directory
`build/ch08-ch09-migration/` retains both `original-cases.json` and the corrected
`complete-original.json`. The original tracked graders remain in `6a9aa69`.

| Original `graders/ch09` corpus | Total | Foundation | Classes |
| --- | ---: | ---: | ---: |
| `ir.py` | 21 | 21 | 0 |
| `ownership.py` | 92 | 57 | 35 |
| `c_emission.py` | 33 | 30 | 3 |
| Combined | 146 | 108 | 38 |

`discarded_result.py` is a separate emitted-C regression, not an IR evaluator
client. It and the scalar runner moved unchanged to `graders/ch08/`.

The two shared runners live in `graders/ir/`. Stable `class-` and `counted-`
fixture prefixes identify exactly the class sources in both corpora. Chapter 8
uses `ownership.py` and `c_emission.py`; Chapter 9 uses `ir_ownership.py` and
`ir_c_emission.py`. Each wrapper supplies the selected tuples to the same loop,
including its named mutation self-checks. Original evaluator code was compared
before correcting the misleading copy assertion message: both checked fixtures
explicitly request `copy`. No implicit copy requirement was added.

The old class check, run, layout, allocation and ownership scripts now live in
`graders/ch09/`. Chapter 4 class acceptance and Chapter 6 unsafe dual layouts
start with `--chapter=9`. Default and earlier selections are unchanged.

## Migration verification, not IR conformance

Wrapper calls were intercepted at the shared runner entry and their complete
ordered tuples compared with the corrected inventory. The two unchanged scripts
were byte-compared, and class scripts compared modulo chapter labels and paths.
This verifies selection and preservation, not execution of IR or mutation checks.

`routing01` in the local directory above records nine successful stages with empty
stderr and unchanged `build/O0/lyric` hash: semantic selector 9 (82), class checking
(154), discarded result at both native optimizations, unsafe selectors 8 and 9
(56 and 100), basic execution (6), allocation (4 reuse and 4 growth), ownership
(12 balance comparisons) and layout (212). This is the class-capable pre-IR
compiler, not a new Chapter 8 candidate. It cannot certify the Chapter 8 class
rejection boundary. No O2 compiler run or new IR implementation is implied.

## Agreed lowering and analysis details

- Four ordinary IR object types: program/function/node/operand occurrence; immutable
  literal payloads are values. Definition deletion preserves ordered operand slots
  and consumer shape, leaving invalid drafts. Consumers own their operand objects.
- Owning-holder creation records its cleanup obligation atomically. Use an array
  stack of actual IrNode handles in the lowering context, not process-global state
  or wrapper objects. Regions remember stack depths; emitting an exit scans its
  suffix backward without popping obligations needed by sibling paths. Truncate
  when the region finishes lowering; retain capacity for reuse as appropriate.
- Emit actual cleanup nodes at each exit. Capture and transfer/retain return values
  before cleanup. No shared goto epilogue/initialization flags in the first version.
- Lifetime analysis walks fixed IR: no IrNode creation or destruction during the
  analysis traversal. Scratch state resets on all exits; summary facts can grow.
  Clear transient handle stacks before retiring their nodes/program.
- Bill's foo.ly experiment supports creation of same-class objects while retaining
  handles in a temporary array. It is not production lowering verification; leave
  his scratch source untouched. Array-slot borrows must not span buffer relocation.
- Temporary-array backing-store cache is queued for later benchmark work, not part
  of this refactoring or a reason to change the bootstrap/runtime allocator now.

### Class declaration recovery

See `53d330d:edition-2/src/semantics/declarations.ly` for the draft member, receiver and finalizer checks. Chapter 8 rejects classes during name collection, so its signature pass needs no member traversal. For Chapter 9, establish all nominal identities first, then install members in their class scopes before checking signatures. Review the draft field restrictions against Chapter 9 rather than restoring them unchanged. The draft alone does not enable classes.

### Class C helper recovery

Chapter 8 has no class operations to emit. The uncalled layout, field, destruction and class-array helper drafts are recoverable at `238dfca` in `edition-2/src/emission/classes.ly`, with the leaf selector in `src/emission/arrays.ly` and declarations in `src/common/emission.ly`. For Chapter 9, review them against the IR contracts before adapting them. In particular, verify zero-count guards before decrement, reacquisition after hooks and explicit cleanup ordering. Their presence in that tree is not evidence of integrated class support.
