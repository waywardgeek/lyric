# Chapter 36 — Upgrading Lyric

The first compiler that understands a new Lyric feature has to be written
without it. Otherwise, what will compile that compiler?

Start with the [self-hosted compiler](chapter-35.md) and its library. Use
that version of Lyric to implement the feature. Build the new compiler and
try the feature in a small client. Show both a use that works and a mistake
that the compiler should catch. Only then use the feature in the compiler
itself. Keep the intermediate compiler: it is the one that can read the
revised source. Rebuild and compare successive native emissions again.

## Ask a question without moving the cursor

Before changing the language, use the compiler itself to test our idioms.
Consider `prepare {`. The parser has seen `prepare` and wants to know if a
block follows. If the word is an ordinary name, the next alternative must
still see that name. We used to save the token index, increment it, call
`parse_at`, and put the index back. A future early return could skip that
last assignment.

Separate the two questions. The parser knows whether it is between the two
closing angles of a `>>` token. The source file knows the physical tokens
and their byte spans. Contribute `token_matches` to `SourceFile` in
`src/parser/cursor.ly`, without changing Common. Now lookahead reads:

```lyric
return !state.half_close && source.token_matches(state.index + 1u64, word)
```

The caller has matched a word, so a successor exists, even if it is the
end marker. Ordinary matching uses the current index. Both tests reject a
partial token before lookup. Compare newline tokens by kind so LF and CRLF
agree; otherwise check length and compare bytes in place. Neither query
allocates a spelling or writes the cursor. Save checkpoints for alternatives
that actually consume input.

Starting at `985fdfd`, the native predecessor and rebuilt O2 compiler emitted
identical C and headers for the revised source. The rebuilt compiler passed
the Chapter 3 recognition, tree and boundary drivers. This checks behavior,
not a speed improvement.

## Choose the grammar once, publish only at the end

In `src/parser/parse.ly`, `parse_input` can read a file or an expression.
The two grammars differ, but handling their results does not. Let the `if`
expression select one call and `match` its result once. On `Ok`, save the
counted draft locally. On `Err`, leave the root absent: the parser state
already holds the detailed diagnostic. The status is not a replacement for
that message and source position.

Try a valid expression followed by an unexpected token. The grammar can
succeed on the prefix. Only after trailing newlines, a real end marker,
no remaining half of `>>` and no diagnostic may the source acquire its
root. That is also where the expression wrapper belongs. Failure leaves
no published tree, and normal cleanup releases the local draft.

The rebuilt O2 compiler passed 165 recognition, 74 tree and seven boundary
cases. Native C and header emissions matched the predecessor on this source.

## A question for multithreading

Suppose two workers lower the same expression for different outputs.
Can they run at the same time? Start with the last change in Chapter 35. Each formatting
selection has one bookmark, `pending_piece`. Two walks of the same selection
would advance each other’s bookmark even if neither worker could destroy a
single object. If one worker takes the first piece, the other could start
with the second.

Keeping an object alive does not give a worker exclusive access to it.
Which state belongs to one worker, which state can both read, and who waits
for the workers to finish before reclaiming their inputs? Those are design
questions for the upgrade, not guarantees of the current compiler.
