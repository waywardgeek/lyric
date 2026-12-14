# Chapter 16 — One loop, one continuation test

## Read once, then decide

How do we read up to a newline without performing an assignment in the
condition, writing the read twice, or hiding the stopping rule in the body?
Bill Cox used `utDo` and `utWhile` in DataDraw to express this pattern through
the C preprocessor. In Lyric we can give the source structure a direct meaning.

```lyric
do {
    let c = read_character()
} while c >= 0 && c != 10 {
    use_character(c)
}
```

Here `read_character` is an application operation returning an `i32`; a negative
result ends input. Each trip reads once. A false test ends the loop without
entering the second block. Reading `A`, `B`, newline therefore makes three
calls to the reader and two calls to the consumer. Nothing reads past newline.

## Three spellings, one rule

```text
while test { body }
do { first } while test
do { first } while test { body }
```

Start a fresh iteration. Execute `first` if present, evaluate `test` exactly
once, and execute `body` only on true. On true, finish the iteration and repeat;
on false, finish it and leave. The test must be Boolean. An omitted block does
nothing. A leading `while` still requires a body. `return` exits the function.
There is no source `break` or `continue` in the completed language.

Keep the test positive: it answers *should execution continue?* The backend
may branch on its negation. An internal jump is not a general source-language
transfer. Do not promise the false path is rare; a loop can stop on its very
first read. Leave prediction to the C compiler unless measurements justify a hint.

## Construct the checked loop

Keep the written order in the syntax tree. Distinguish a leading `do` from a
leading `while` even when each has exactly two children. Reuse the ordinary
block and condition readers. Check a missing `while`, missing test and incomplete
block at the source location, rather than accepting a separate block statement.

The iteration scope starts before `first`. Its immediate declarations are
visible in the test and the second block, but not after the loop. Nested blocks
retain normal lexical scope. Check `body` in a child scope. Do not permit a
binding to see its own initializer or to shadow another name. The original
`while` introduces no new visible bindings before its condition.

Begin loop-flow tracking before checking `first`. Otherwise a write there to
an outer immutable binding can escape repeated-write detection. A continuing
path to the test has executed `first`, even when the test is false. Capture the
normal exit assignment state **after** the test, not at loop entry. A write
only in `body` cannot establish definite assignment after the loop. A local
introduced inside `first` is fresh each time, not an outer repeated assignment.

## Keep owners alive through the test

Lower the first block, test and optional body as a single loop with an
iteration lifetime. Do not simply paste `first` in front of an ordinary loop:
that would miss later acquisitions. Do not close the first block's cleanup
frame at its closing brace: the test and body can still read its bindings.

Secure the Boolean before dropping condition temporaries. On false, release
iteration owners in reverse order before leaving. On true, run the body, clean
its locals, then clean the iteration before taking the backedge. A return from
either block secures its result before ordinary outward cleanup. Include these
edges in lifetime analysis: a final release on the last failed test can invalidate
an object used after the loop. C emission follows checked IR; it does not decide
which source bindings to release.

Follow one counted ticket through three attempts. Let the body print `B` and the ticket’s finalizer print `D`. Two successes followed by failure must print `BDBDD`. The last `D` has no `B` in front of it. The prefix made a ticket even on the attempt that found no work.

In `src/ir/lowering.ly`, schedule the prefix statements in the loop’s `Condition` region, not as a nested block that releases its locals at the closing brace. Save the cleanup depth before the prefix. When cleanup must depend on the result, branch on the computed boolean. On failure emit the releases down to the saved depth **without popping the compiler’s record of those owners**. We still need that record to lower the successful path. On success carry the owners into the body and clean them on normal completion, even if there was no written body. A return already performs its own cleanup.

Now consider a finalizer that can destroy another object. If we merge the failed attempt’s effects into the successful body, a valid read in that body can look stale. If we forget them altogether, a stale read after the loop can pass. In `src/ir/effects.ly`, `ir_condition_gate` recognizes the narrow case we can prove: the final `If` feeds the adjacent condition `Yield`, and both arms yield the very definition tested by the `If`. Equal-looking expressions are not enough. Join the false state directly into the loop exit and take the true state into the body. Keep ordinary joins for branches without that proof.

## Migrate algorithms, not keywords

A search that has found its answer can return it from a named search function.
A dispatcher can process one work item in a helper and return to its driver.
When the remaining work is a short conditional, use an ordinary `if`. Do not
replace every exit with a mutable flag or create a helper without a meaningful
responsibility. Make the next maintainer's question easy: what runs on every
trip, and what runs only when the test succeeds?

Stage the transition. First teach the bootstrap the new form while it can
still compile the predecessor. Migrate its library and the compiler sources
before removing support for old source transfers. Keep the old executable and
its matching library intact for reproducing earlier steps. Remove only machinery
whose remaining consumers no longer need it. Internal branches, short-circuit
conditions and function returns still need their own cleanup paths.

## Take it for a spin

```lyric
func main() {
    var reads = 0
    do {
        reads += 1
        let current = reads
    } while current < 3 {
        print("B")
    }
    assert(reads == 3)
    do {
        print("F")
    } while false
    while false {
        print("wrong")
    }
}
```

Expect `BBF` with no newline. Also distinguish immediate failure, nesting,
return from each block, short-circuit effects and cleanup on the last failed
test. Use a counted local whose finalizer prints a marker to expose premature
or missing cleanup. Check out-of-scope names, non-Boolean tests, repeated
immutable writes and invalidated borrows without running invalid programs.
Retain the purpose of earlier lifetime and ownership controls when migrating
fixtures. Reject source `break` and `continue` at the final boundary; a parse
failure cannot stand in for a former lifetime check.
