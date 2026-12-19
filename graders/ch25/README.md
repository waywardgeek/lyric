# Chapter 25: local ownership transfers

All checks here are **retained**. They accept an independently supplied compiler
command and use that compiler's adjacent standard library. Public harness code
remains outside the candidate. No reference implementation fallback is provided.

## Contracts

- `returns.py`: nested arrays, owning structs/tuples, and inline structs returned
  from whole local owners.
- `../ch18/transfers.py`: global replacement, explicit-copy preservation, reinitialization,
  branches, loops, aggregate shapes, qualification, and counted-leaf cleanup.
- `return_rejections.py`: borrowed/partial/global sources and contained-reference
  result restrictions. A stored reference is now illegal at its field
  declaration (`LYC343`), before the return is checked. A local alias of a
  `const` parameter exercises the read-only return refusal.
- `../ch18/global_rejections.py`: consumed reads, writes, calls and references; branch and
  backedge hazards; stale aliases; ineligible borrowed sources.
- `cleanup_rejections.py`: compile-only finalizer lifetime hazards. Never execute
  these programs.
- `return_allocations.py` and `../ch18/global_allocations.py`: instrument real allocator
  calls in emitted C at `-O0` and `-O2`. Named/grouped transfer must match the fresh
  control, explicit copy must add independent storage, and cleanup must balance.
  Global cases explicitly clear their global; there is no shutdown sweep.

Execution graders use Chapter 5's harness: successful compilation and execution,
exit zero, and exact expected stdout bytes at both C optimization levels. Read
that public harness for its complete stream and timeout checks. Rejection graders
require exit 1, empty stdout, and the designated located diagnostic; a crash,
timeout, parser error, or unrelated rejection is not success. The allocation
observers check generated-translation-unit allocator calls, not process RSS,
performance, or universal leak freedom.

## Run the focused matrix

Run from `edition-2` with Python 3, Bash, a C11 compiler and two built
native compilers with their adjacent libraries. Supply absolute executable
paths. The directory number predates the insertion of Chapter 16.

```bash
set -euo pipefail
PUBLIC="$PWD"
export PYTHONDONTWRITEBYTECODE=1
for compiler in /absolute/path/O0/lyric /absolute/path/O2/lyric; do
    python3 "$PUBLIC/graders/ch18/global_rejections.py" "$compiler"
    for grader in return_rejections cleanup_rejections; do
        python3 "$PUBLIC/graders/ch25/$grader.py" "$compiler"
    done
    for layout in aos soa aos-debug soa-debug; do
        case "$layout" in
            aos) set -- --aos ;;
            soa) set -- --soa ;;
            aos-debug) set -- --aos --debug ;;
            soa-debug) set -- --soa --debug ;;
        esac
        for grader in transfers global_allocations; do
            python3 "$PUBLIC/graders/ch18/$grader.py" "$compiler" "$@"
        done
        for grader in returns return_allocations; do
            python3 "$PUBLIC/graders/ch25/$grader.py" \
                "$compiler" "$@"
        done
    done
    python3 "$PUBLIC/graders/fixit-copy/owned_boundaries.py" "$compiler"
done
```

Every command must exit zero. `--debug` enables runtime checks for either layout;
it is distinct from the optimization level used to build the compiler. The original block, before relocation of the global cases and borrow spelling changes, passed against
the Chapter 25 reference in both compiler configurations and all four runtime
layouts. The allocation checks ran at C `-O0` and `-O2`; campaign source hashes
were unchanged. The initial macOS Bash empty-array setup failure and corrected
passing campaign are recorded in [book/notes/ch25-development.md](https://github.com/waywardgeek/lyric-next/blob/6205fa92d7bf4ff41c538a6b7290fdb8afd81ccd/book/notes/ch25-development.md). This evidence
does not replace running the commands against an independently supplied candidate.

## Retained earlier checks

From the public root, run `make test DOTNET="$DOTNET"` for Chapters 1–15 when the
candidate is that checkout. For a separate candidate, use the documented external
grader entry in `graders/fixit-copy/README.md`. Also run that README's four public
retained suites against the candidate: `focused`, `later`, `layouts`, and `model-syntax`.
They cover different obligations and are not interchangeable.

Chapter 25 intentionally changes two older `owned_boundaries.py` expectations:
whole local-owner return and whole local-owner global replacement now succeed.
Borrowed parameters, local aliases, and partial sources still require explicit
copy. This is a published contract change, not removal of lifetime checks.
