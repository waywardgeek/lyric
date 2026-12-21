# Chapter 36 — Upgrading Lyric

The first compiler that understands a new Lyric feature has to be written
without it. Otherwise, what will compile that compiler?

Start with the [self-hosted compiler](chapter-35.md) and its library. Use
that version of Lyric to implement the feature. Build the new compiler and
try the feature in a small client. Show both a use that works and a mistake
that the compiler should catch. Only then use the feature in the compiler
itself. Keep the intermediate compiler: it is the one that can read the
revised source. Rebuild and compare successive native emissions again.

## Follow one value through an upgrade

Suppose `a` is a nonempty array of byte arrays. You want to simplify the
code that appends an element. Start with a case that makes the order of
operations matter: `a.push(a[0])`. What if the array is full?

1. **Recognize the operation.** In `semantic_array_method`, compare the
   written name with the constant spelling of `push`. Knowing the operation
   tells us which rules to apply. It does not make the receiver writable.
2. **Secure the input.** The old element lives in a slot that growth may
   invalidate. In `ir_component_input`, follow the conversion and then
   `ir_capture_input`. For this borrowed byte array we need an independent
   value. Copying just the address would preserve the very dependency we
   need to break.
3. **Transfer it.** Follow the move into the last operand of `ArrayPush`.
   The first operand identifies the destination. Swapping the two would
   give the operation the right number of inputs and the wrong ownership.

Now try to use the same rule for `(a[0], read()?)` in a function that can
propagate failure. Who releases the first value if `read()` fails? There
may never be a tuple to release it. Keep that value under temporary cleanup
until every input succeeds. **Securing a value and handing it over are two
different decisions.**

## How to check your change

Build the revised compiler, then use it to build its successor. Give both
revised executables the same source and library at the same absolute paths.
Compare the emitted C files byte for byte, and compare the headers separately.
If a comparison fails, read the first difference. A path in a diagnostic
can change thousands of sites without changing a single instruction in the
lowering algorithm. If you changed what the compiler emits, the old compiler
is a useful comparison, but it need not agree with the two revised ones.

Two generations can reproduce the same mistake. Run clients with the rebuilt
compiler. For a rejection, check the diagnostic and where it points. For a
performance change, distinguish a shorter walk in the source, fewer allocation
sites in the C, and less elapsed time on a particular input. Each needs its
own evidence.

## Find the decision you need

- [Scanning and parsing](#scanning-and-parsing)
- [Names and declarations](#names-and-declarations)
- [Calls and inference](#calls-and-inference)
- [Values and assignments](#values-and-assignments)
- [Pattern coverage](#pattern-coverage)
- [Control flow and lifetimes](#control-flow-and-lifetimes)
- [Inputs and ownership](#inputs-and-ownership)
- [Formatting and returns](#formatting-and-returns)
- [Validating and simplifying IR](#validating-and-simplifying-ir)
- [C emission and layout](#c-emission-and-layout)
- [A question for multithreading](#a-question-for-multithreading)

## Scanning and parsing

What must survive the next token? A scanner can reuse scratch bytes, but a
token published to the source must keep its value. The parser has a different
problem: it can ask about the next token without committing to consume it.
Try tracing the two closing brackets in a nested generic type through both
stages. Count physical tokens and logical advances separately.

### Prove a word is already normalized

In `src/lexer/words.ly`, `lex_word` knows both the byte length and the
number of decoded scalars. Every scalar in validated UTF-8 costs at least
one byte. Equality proves every scalar costs exactly one byte: the whole
identifier is ASCII, hence already NFC. Skip normalization and comparison,
not identifier validation or keyword classification.

The archived lexer at `718762a` requests normalization for every word.
When the counts differ, keep checking the **whole** spelling: an ASCII `e`
followed by U+0301 can compose into `é`. Report `LYC101` at the start with
the normalized suggestion rather than changing the spelling. The reusable
scalar buffer is still filled; this change saves work, not necessarily an
allocation per word.

Native C and headers matched across generations. The O2 rebuild passed 58
token and 246 syntax cases. The separate Unicode driver passed 99,826 NFC
vectors, classification of 1,112,064 scalars and seven malformed requests.
These are correctness checks, not timings.

### Share the byte comparison, not the token boundary

`if` and `iffy` both start with `if`. In `src/lexer/scanning.ly`, give
`SourceFile` a lexer-local `starts_with_at` method. Given a byte offset
from zero through the end of the file, reject a spelling longer than the
remaining input. Compare the borrowed bytes in place. No cursor is needed.

`lex_word` already scanned the whole identifier, so reject unequal lengths
before comparing bytes. Punctuation tries longer spellings first. As in the
archived lexer at `cfc9341`, `!as` also needs an identifier boundary: in
`!ask`, leave `ask` intact. The source knows which bytes match; the lexer
knows when to stop. The O2 rebuild passed the token, Unicode and syntax
drivers, and successive native emissions matched in both C and headers.

### Give scratch buffers the lifetime of one scan

At `4c402de`, `tokenize` kept three arrays in separate locals so NFC could
read one while growing the others. `lex_next` forwarded all three on every
token. The arrays need independent storage, not independent local names.
Initialize them once as fields of the local `LexState` in `tokenize.ly`.
Now `lex_word` calls `normalize_nfc(state.scalars, state.decomposed,
state.normalized)` directly. No scratch storage belongs to the source file.

Trace `café plain été`. Each word starts by truncating `scalars`. The ASCII
word never reads the previous outputs. Before processing `été`, the normalizer
truncates both outputs, keeping capacity. Generated cleanup releases the
arrays when the scan ends, including on failure.

A small sibling-field probe emitted C. The real O2 rebuild passed 58 token
cases, the Unicode driver and 246 syntax cases. Successive native C and
headers matched. Fewer arguments do not establish a speedup.

### Borrow the scanner, copy the token value

Scan `"A", ""`. Decoding the next string reuses the scanner's buffer.
The first token must still hold `A`. The comma and the empty string both
need zero decoded bytes, but only the string has a value. Keep `has_value`
separate from length.

In `src/lexer/scanning.ly`, give `position` and `current_mode` read-only
receivers and `lex_publish` a read-only `LexState`. Publishing changes the
source's token list, not the scanner. Declare `const value: [u8]` in both
`src/common/tokens.ly` and `src/lexer/tokens.ly`. That prevents writes
through the parameter. Keep `self.value = copy value` before attachment:
read-only access does not preserve the bytes across buffer reuse.

Three native generations agreed on C and headers. The O2 rebuild passed
58 token cases and the previous 20 drivers. The example is a walkthrough,
not a separate test. The change narrows permissions without removing a copy.

### Ask a question without moving the cursor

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
func followed_by(const self: ParseState, source: SourceFile, const word: [u8]) -> bool {
    return !self.half_close && source.token_matches(self.index + 1u64, word)
}
```

Keep `ParseState` local to the attempt. Give `current`, `position`, `at`
and `followed_by` read-only receivers. A small cursor client compiled to C;
assigning `self.index` through `const self` instead produced `LYC308` at the
write. This protects the cursor through that receiver, not the source file.
Pass the file explicitly rather than allocate a parser object and maintain
a link just to save an argument. `current` returns the physical token;
`position` accounts for a consumed first `>` without modifying that token.

The caller has matched a word, so a successor exists, even if it is the
end marker. Ordinary matching uses the current index. Both tests reject a
partial token before lookup. Compare newline tokens by kind so LF and CRLF
agree; otherwise check length and compare bytes in place. Neither query
allocates a spelling or writes the cursor. Save checkpoints for alternatives
that actually consume input.

Which part of `A.B.0` repeats in a qualified name? The archived C# parser
at `24d9338` looks ahead for the whole pair: dot and identifier. In
`src/parser/postfix.ly`, `parse_take_member` first rules out a pending
error and requires a whole dot. Only then inspect its successor. Leave
`.0` or a trailing dot untouched for the caller. On an identifier, advance
by two and return that source-owned token. Both callers bind it in `do`
and build the member from it without another lookup. No checkpoint is
needed, and returning null never clears a diagnostic.

In `src/parser/functions.ly`, `parse_function` asks whether the current
word is `safe`. Use the same `safe_function` answer in the modifier test
and later, after the parameters, to reject `-> gen` for that form. Before
advancing, a second lookup repeats work. After advancing, it answers a
different question.

Starting at `985fdfd`, the native predecessor and rebuilt O2 compiler emitted
identical C and headers for the revised source. The rebuilt compiler passed
the Chapter 3 recognition, tree and boundary drivers. This checks behavior,
not a speed improvement.

### Finish the span without advancing the cursor

Trace `Outer<Inner<T>>` after consuming the first closing angle. The
cursor still points at `>>` with `half_close` set. In `src/parser/cursor.ly`,
`parse_finish_span` ends the inner span one byte into that token. The outer
parser still needs the second angle, so `parse_is_end` must return false.

Give both functions `const state: ParseState`. Finishing a span writes the
syntax node, not the cursor. Recording a diagnostic can leave the index
unchanged but still needs writable state. Neither signature change adds a
copy or a new object.

Three native generations agreed on C and headers. The O2 rebuild passed
165 recognition, 74 tree and seven boundary cases plus the previous 17
drivers. Tree JSON omits spans; the byte offset above is a source trace.

### Read the operator once

In `src/parser/expressions.ly`, try tracing `a - b - c * d`. Fetch one
whole token at the left edge of each decision. Ask `operation.binary_precedence()`
and keep that same token for the binary node. Stop before consuming a weaker
operator. Parse the right operand at one level higher: the second minus waits
for the outer loop, but multiplication binds inside the right operand.
The cursor still excludes the remaining half of a generic `>>`.

The Edition 1 C# parser at `6792f6c` switches on text. Our old Lyric loop
looked up the current token up to 21 times and kept levels in a separate
array. Now each constant tuple pairs spelling with level. Follow the token's
source link once. Reject lengths outside one or two bytes, compare lengths
and first bytes, then read a second byte only for a two-byte match candidate.
Adding a longer operator requires revisiting that bound. Index the table to
borrow each tuple: a plain array `for` copies the element, including its string.

A direct character dispatch hit `LYC306` on a byte literal despite the tour's
example. A newline after `&&` hit `LYC201`; nesting the second test makes the
bounds argument visible. All 21 spelling/level pairs matched the old tables.
Native C and headers matched across generations and the O2 rebuild passed
165 recognition, 74 tree and seven boundary cases. We removed repeated token
lookups, not the small linear search. We haven't measured a speedup.

### Share a spelling rule, not a failure path

The lexer calls both ordinary and triple-quoted strings `String`. Literal
patterns allow only the ordinary form. The Edition 1 parser at
`da9ca7b` checks a text prefix in the pattern rule. In `src/parser/cursor.ly`,
contribute `is_ordinary_string` to `Token`. Reject other kinds first. The
empty spelling `""` has just two bytes, so accept a short string before
looking for three opening quotes. For longer strings borrow the bytes through
`self.source.parent!` and read at the token's start, without copying text.

Use `is_ordinary_string` in `parse_pattern_inner` to decide whether to take
the literal alternative. Imports use `parse_dotted_declaration` instead:
expect identifiers separated by dots, never a string of either kind.
Both native generations emitted identical C and headers for this
source; the O2 compiler passed the same 246 Chapter 3 cases.

### Choose the diagnostic before copying it

A failed alternative can cost work even in a successful parse. In
`src/parser/cursor.ly`, asking for “Expected an expression.” used to copy
“Unexpected syntax.” into the state first, then replace it. Reverse the
calls. Let `parse_fail` supply the default to `parse_fail_message`. Like
`Failure` in the archived parser at `0b0900c`, the latter receives the
chosen wording and accounts for a split `>>` when locating the error.

Lyric records the error instead of throwing. Check for a clear state before
looking up the position or copying the borrowed message. Keep the first
error until rollback; the nesting limit still survives rollback. The O2
rebuild passed the 246 Chapter 3 cases, including diagnostic and depth
checks. Native C and headers matched across generations.

### Roll back a choice, not a copy of the parser

The archived C# parser at `2677e28` saves a cursor, the split-token flag
and a node count before trying a generic alternative. Lyric's counted locals
already release rejected drafts. What about diagnostics? In `src/parser/cursor.ly`,
`ParseState` owns the message. Neither error writer replaces an existing error.
So `ParseCheckpoint` needs only the index, `half_close` and `had_error`.

Undo alternatives in nesting order. Never restore across `LYC203`. Otherwise
restore the cursor and leave any preexisting error alone. If a clear state
acquired a syntax error, clear the code and message and reset the position to
byte zero, line and column one: even success returns that field. A checkpoint
cannot replay a discarded diagnostic after an outer rollback. Revisit this
rule if error writers start replacing earlier messages.

The O2 rebuild passed 165 recognition, 74 tree and seven boundary cases.
Native C and headers matched across generations. The checkpoint no longer
copies a message; this is not a timing measurement.

### Keep the opening position

In `src/parser/postfix.ly`, `parse_type_arguments` saves the position of
`<` before consuming it. Pass that position to `parse_wrapper_at` instead
of fetching the next token for a temporary start. `parse_finish_span` still
computes the end, including the first byte of a split `>>`. Eight sites
already know the start that will be used on success.

Why not every site? Trace `a[:]`. Like the archived C# parser at `21fc59a`,
we create both bound nodes. A present bound takes its child's span. An
absent one keeps the zero-length span at the cursor, not the start of `a`.
Use `parse_wrapper` there. The O2 rebuild passed the 246 Chapter 3 cases
and the native generations agreed on C and headers. Tree JSON omits spans;
the distinction above comes from reviewing the assignments.

### Choose the grammar once, publish only at the end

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

Use `parse_is_end` here just as in the file grammar. Like `Kind("end")`
in the archived parser at `7416d34`, it asks about the logical cursor:
a pending second `>` rules out end before we inspect the physical token.
Keep that rule in `cursor.ly`, not in a second match at publication.

The rebuilt O2 compiler passed 165 recognition, 74 tree and seven boundary
cases. Native C and header emissions matched the predecessor on this source.

## Names and declarations

A signature, its implementation and a call can live in three files.
Before following a symbol to its declaration, ask which of those files
should get the diagnostic. Then ask which module needs the operation that
found the symbol. Those two questions explain much of the interface between
Common and semantics.

### Which module needs the name?

`src/semantics/expressions.ly` calls `semantic_name` in
`src/semantics/scopes.ly`. Different files, same module. Check the callers
before declaring a shared operation: none outside semantics needs this
helper. Remove its declaration from `src/common/scopes.ly` and move the
spelling guidance beside the implementation.

The lexer already checked NFC. Copy the identifier's source span into a
local byte array, intern it with `std.sym` and pass the permanent key to
lookup. Narrowing Common does not save that temporary copy. Three native
generations agreed on C and headers. The O2 rebuild passed 21 drivers.

A grader can be a client too. Keep `scope_lookup` in Common for
`graders/ch16/expansion_probe.ly`. Only semantics calls `scope_lookup_at`
and `semantic_prepare_block`, so keep their contracts with their bodies.

In `src/semantics/blocks.ly`, prepare the identities of all immediate locals
before a branch frame enumerates them. Push and pop must see the same members.
That does not make a local visible in its own initializer. In
`src/semantics/scopes.ly`, check the use offset before accepting a local.
Once visible, even a symbol whose type is not yet known stops the search.

Three native generations again agreed on C and headers and the O2 rebuild
passed 21 drivers. The probe's dependency was checked by source inspection.

### When is a package name ambiguous?

Import a module whose package is `state`, write `alias state as s`, then
bind a local `s`. Try `print(s.total)`, `s.add()` and `s.Item.make()`
with a public struct `Item`. Which name should the compiler underline?

In `src/semantics/expressions.ly`, give `SemanticScope` one check. Find the
first name of the package prefix and look it up at its byte offset in the
use file. A local is not visible in its own initializer. On collision,
report `LYC302` at the prefix start. Return `Result<unit>` so callers with
different result types can both propagate failure with `?`.

Keep the decision to call that check in each branch. For a global or a
package call, check a visible package before looking up its member. For
static selection, wait until lookup finds a struct. A dotted expression
can still be a receiver. Do not move the check into prefix recognition.

Both native generations rejected the three examples at `s` without emitting
C. Their compiler C and headers matched. The O2 rebuild passed the global
module grader, including private access and qualified borrow checks.

### Which name supplies the methods?

Compare `T.zero()` with `value.zero()`. Both bases can resolve to symbols.
Only the first names a type. In `src/semantics/expressions.ly`, after ruling
out a variant call, pass the base and an initially null symbol slot to
`semantic_call_base`. Look up a name at its use offset or a qualified name
through a visible package. Ask the resulting symbol for `static_members()`.
A value has no static namespace even if its type has one.

Without a namespace, try a receiver. With one, a missing member, a nonfunction
or a method requiring `self` means `LYC304`, not a receiver retry. Look up
methods on the concrete struct or primitive, but bind the written `T`.
Check a nonbuiltin signature in the declaring file and report a bad selection
in the caller's file. No synthetic receiver is needed.

Our first extraction wrote the selected method through a `var` parameter
*after* checking the signature. The predecessor at `54a830c` reported
`LYC330` at that write. A possible destruction path is not an observed
teardown. End the borrow earlier: return from base lookup before checking
signatures, and keep the final assignment local to `semantic_call`.

Successive native C and headers matched. The O2 rebuild passed six static
error checks, four Status execution cases and 79 static capability cases.

### Which file owns a signature error?

A call in one file can demand a signature declared in another, even when
its body lives in a third. In `src/semantics/declarations.ly`, pass
`semantic_signature` the analysis and the exact declaration. Follow
`declaration.declared_symbol.parent!` to the function. If its signature is
complete, return immediately. Otherwise read `function.declaring_source.parent!`.
Pair that file with the declaration's start for a cycle (`LYC345`). Keep
argument errors in the caller's file.

The archived `CheckSignature` at `a654aee` tracks active and completed
functions in two sets. Lyric already has one state on the function. Mark
it active while resolving the signature, reset it to pending **before**
propagating failure with `?`, and mark it complete only on success. A failed
attempt must not look like an active dependency on retry.

Thirteen callers no longer choose a file for this check. Some still need
one for other work, so an incomplete signature can repeat a link read.
Native C and headers matched. The O2 rebuild passed five global module,
31 nominal generic, 79 static capability and 13 formatting checks. The
cycle location above was checked by inspection, not a three-file test.

### Which file contains the body?

In `src/semantics/bodies.ly`, give `semantic_function_body` the same two
inputs as `semantic_signature`. First exclude foreign imports. Like the
archived checker at `f5c97b2`, we require no Lyric body for those functions.
Now we can skip looking for one. For other functions, follow the symbol's
`declaring_source` link. Report a missing body (`LYC342`) at the declaration.
Check for a generator only **after** requiring its body: checking `yield`
waits for a consumer, but the body must exist now.

For a separate implementation, the declaration's file is wrong for the
block. Pass `semantic_body_source(function)` to `semantic_block`. Keep the
analysis explicit: the function tells us where its code lives, while the
analysis collects diagnostics for this run. Four callers no longer supply
a file, and a member walk need not look up a symbol just to pass its file.

Native C and headers matched. The O2 rebuild passed the same 128 checks as
for signatures and the nested foreign record round trip in four layouts.
These runs did not isolate a missing generator body or measure speed.

### Share the lookup, not the answer

A separate function body implements the original symbol. It does not
introduce a second one. In `src/semantics/declarations.ly`, ask a function
node for `function_symbol()`. Prefer `declared_symbol.parent`, otherwise
follow `implemented_symbol.parent`. The lexical walk still stops at the
first enclosing function, even when its symbol is absent.

In `semantic_declarations`, a missing symbol means we must try matching
the implementation. A successful match can attach the body through
`function.implementation.insert(syntax)`. Ask again before checking a
generator body for one syntactic yield. Reusing the first answer here
would reuse null. Keep the diagnostic on the original declaration, even
when the body is in a different file.

This shares the rule without adding a field or shortening the ancestor
walk. Native C and headers matched across generations. The O2 rebuild
passed 45 generator executions, 20 rejections and eight Chapter 17 CLI
checks. These runs did not isolate a separately implemented generator.

### Was the receiver type written?

Declare `func f(self)` in `struct P` and implement `func P.f(self:P) {}`.
Both receivers denote `P`. As in the archived `Check.cs` at `f36c8ff`,
the two signatures must also agree on whether the receiver was annotated.
In `semantic_bind_body`, compare the absence of a first child on the two
`self` parameters before reading the implementation type. Report `LYC342`
at the implementation parameter if the answers differ.

In `semantic_complete_signature`, a bare receiver needs both the name
`self` and an absent first child. Keep the first-member and required-instance
rules. On the typed path require a present first child equal to the last:
two null endpoints would otherwise pass. The syntax list already maintains
these links. Neither check needs to count children.

The Chapter 10 receiver fixture also changes the parameter mode. Holding
that mode fixed, both native generations emitted identical C for each
matching pair and rejected both mismatches at line 2, column 10 with
`LYC342` and no C. These probes stopped at emission. Compiler C and headers
matched. The O2 rebuild passed 76 struct cases, 65 generator cases and
eight Chapter 17 CLI checks. No speedup was measured.

### Stop at the last original parameter

Trace a separate implementation of `sum(self, amount:i32)`. Only after
matching the signature may `semantic_bind_body` replace the declaration's
parameters with the symbols in the body scope. Remove the first parameter
and append its replacement. The list now holds the old `amount` followed
by the new `self`. One more rotation puts both new symbols in order.

The list never gets shorter across an iteration. Save `parameters.last`
before the first rotation instead of walking the list to count it. A null
tail means no work. Compare each head with the saved tail before removal:
equality means finish this replacement, then stop. Never use the changing
tail or follow the removed head's cleared next link. The scope owns the
symbols; the parameter relationship records order.

This removes one linear walk, not the matching or replacement pass. Native
C and headers matched across generations. The O2 rebuild passed 76 struct
cases, 65 generator cases and eight Chapter 17 CLI checks. No speedup was
measured.

## Calls and inference

Start with `g.items()`. The caller wrote `items`, but the selected method
may be `each`. Save the spelling when that is what you need. If you need
the method, follow the binding. If you need permission to call it, check
the receiver. Substituting one answer for another is a surprisingly easy
way to make a call check shorter and wrong.

### Keep the name the caller wrote

In `for x in g.items()`, the caller wrote `items`, but the selected method
can be `each`. In `src/semantics/expressions.ly`, keep a local `written: Sym?`
in `semantic_call`. Save the spelling where package, static, primitive or
instance lookup first needs it. A primitive miss can leave a spelling but
no method. Reuse the spelling on fallback. For a simple name, still call
`semantic_name` at ordinary scope lookup. Constructor selection and arity
diagnostics need the written name, not a guess from the selected symbol.

The spelling is permanent. A `SemanticSymbol` belongs to a scope. Our first
edit left `selected_method` untouched when the receiver had no primitive
namespace. Although it had tested null before receiver checking, the
predecessor reported `LYC330` at its next read, line 1471. The trace showed
possible invalidation through `semantic_expression`, not an observed death.
Assign the result of the conditional after checking the receiver, including
an explicit null when there is no namespace.

Eight extra lines avoid copying and interning the same member spelling again
at the common lookup. Three native generations agreed on C and headers. The
O2 rebuild passed its client checks, including 45 generator executions and 20
rejections. We did not measure speed.

### Is the receiver a role?

Compare `(g).destroy()` with `g.items.destroy()` where `items` names a
list role. Parentheses leave the object unchanged. A role selects a
namespace, not an object to destroy. A field can designate another object
even when its class matches the owner's. Inspect the member's binding,
not the spelling or the type.

In `src/semantics/members.ly`, let `semantic_receiver` follow role labels
as long as `semantic_role_label` succeeds. In `semantic_call`, unwrap the
parentheses once and ask only about the outer label. Following even one
label moves to a child, so walking to the bottom just to compare node
identity was unnecessary. Leave role calls to normal member lookup.

For direct class destruction, `semantic_destroy` checks argument count
before permanent and counted restrictions. Bind an existing finalizer as
a call dependency, never invent one. Return a unit fact marked `Destroy`;
generated teardown is still needed without a finalizer.

Both native generations emitted identical C for the grouped receiver and
rejected the list-role example with `LYC329`. An earlier probe stopped at
`LYC004` before selection; the working probe used the bundled relations
alias and absolute compiler paths. Compiler C and headers matched and the
O2 rebuild passed 10 execution and 19 rejection cases for object fields.

### When can a role stand for `each`?

Try `for x in g.items() {}` and `for x in (g.items()) {}`. Unlike grouping
an object before selecting a method, grouping the call puts another node
between it and `Iterable`. In `src/semantics/expressions.ly`, ask the call's
`is_iterable_root()` query about its immediate parent. Do not climb the tree
looking for an enclosing loop.

In `semantic_instance_method`, exclude class constructors by the written
name. Return ordinary functions without inspecting the parent. Only a
namespace at the iterable root can abbreviate `each`. Look inside that
scope and require a generator function, checking its declaration in its
own file. The caller still checks access before the signature. Reuse the
same parent rule before inference to reject ordinary calls to generators.

The archived resolver at `6a109f4` receives an iterable flag and reports
`LYC306` for a role lacking a generator there. Keep Lyric's missing-method
path (`LYC329`). Both native generations emitted C for direct and explicit
`g.items.each()` traversal and rejected standalone and grouped shorthand
with `LYC329`. These probes stopped at emission. Compiler C and headers
matched; the O2 rebuild passed 65 generator and 23 relationship cases.

### Can this method take this receiver?

Give `Graph` a required field `number` through the role `data`, and an
empty `touch(self)` method. In the constructor, try `self.touch()` before
`self.data.number = 1`, then move the call after the write. Why should an
empty method have to wait? A field write can initialize one slot. A method
receives the whole instance, regardless of which fields its body reads.

In `src/semantics/expressions.ly`, keep lookup and signature resolution in
`semantic_call`. Reacquire the method through its declaration, then call
`SemanticSymbol.check_instance_receiver` with the receiver's existing fact.
For a struct, reject a static method selected through a value. A reference
receiver needs an existing place and the required access. A plain writable
receiver needs writable storage. Keep the constructor check outside that
struct branch so it covers classes too. Pass the callee as the error site.

The first probe used the historical `impl` spelling and stopped at `LYC201`.
Use `relation` as the Chapter 12 driver does. Both native generations then
reported `LYC328` at `touch` before the write and emitted identical C after
it. Neither probe was executed. Compiler C and headers matched, and the O2
rebuild passed 76 struct-value, eight struct-storage and 34 multi-class cases.
The nine extra source lines separate lookup from permission to pass the
receiver. They do not establish a speedup.

### A symbol literal still makes a call

Compare `` `x` `` and `sym("x")` inside `prepare`. Both intern a spelling.
Both must expose the call to effect checking. A local named `sym` must
not redirect the literal. Like the archived `Check.cs` at `5fc2af6`, look
in the root `std` package rather than the caller's scope.

In `src/semantics/expressions.ly`, let `semantic_symbol_literal` also
verify the library binding. Preserve the caller's scope through signature
checking and propagate a signature error before testing the function's
shape. Reacquire the function through its declaration. Require one
parameter, no foreign import and no generator. Bind the literal to that
function and check its sole child, the raw spelling, with the ordinary
argument checker in the caller's scope. The function supplies the result
type. The helper needs neither an expected type nor the type table.

The five extra source lines separate a library contract from leaf dispatch.
Native C and headers matched across generations. The O2 rebuild passed
four Chapter 33 symbol executions and four rejections, including `LYC308`
for both spellings in `prepare`, plus eight Chapter 17 CLI checks. The
shared driver labels the symbol totals “tuple”. No timing was measured.

### Borrow the array method names

In `semantic_array_method`, compare the callee’s source span with four
named byte constants in the semantics module. Keep the original order:
`reserve`, `resize`, `truncate`, `push`. A match on `reserve` stops at the
first comparison. A match on `push` reaches all four.

Why not just pass `"push"` to `semantic_text`? Its read-only parameter
limits what the callee can do, not what the caller must build. An ordinary
literal produces a fresh mutable array. A named constant supplies permanent
backing that the comparison can borrow. Inspect the generated C: four
allocation sites disappear, not four allocations on every call. Keep the
caller’s spelling for diagnostics and the selected operation for lowering.

### Select the instance before binding the name

Compare a type annotation `Box<i32>` with a constructor call `Box<i32>(7)`.
Both need the same concrete class. Only the call needs its constructor.
In `src/semantics/generics.ly`, let `semantic_explicit_instance` read the
written type arguments in order, using the caller's file and scope. Append
each resolved type to a local `TypeKey`. Pass that key to
`semantic_instance_declaration` and return the counted declaration syntax.
Do not install a binding for the site in this helper.

A type application can bind the concrete symbol immediately and reuse that
binding on a later visit. In `semantic_call`, keep the class as the source
of the result type, but look up its constructor before binding the call.
Binding the class itself would point a call dependency at a nonfunction.
Inference already builds its own key and needs no written argument list.

This removes a second implementation of the loop, not a traversal per use.
Native C and headers matched. The O2 rebuild passed five global module,
31 nominal generic, 79 static capability and 13 formatting checks plus the
nested foreign record round trip in four layouts.

### What can inference check before it knows the type?

In `src/semantics/generics.ly`, inference knows how the template takes an
argument, but not yet the concrete parameter type. Pass `null` for the
expected type to `semantic_acquire_input`. After specialization, reuse the
checked expression's fact in `semantic_call_input`. A value may convert to
the destination type. A reference must designate storage of exactly that
type: converting a value would give us a different slot.

Keep the inference comment on acquisition, not on `semantic_foreign_marker`.
For a foreign writable buffer, distinguish a missing marker (`LYC325`) from
an explicit request to write immutable storage (`LYC308`). Diagnose the
latter at the storage expression before the general reference check.

Only comments changed in `src/semantics/expressions.ly`. Three native
generations agreed on C and headers. The O2 rebuild passed
444 checks and the Chapter 20 borrowed-buffer and const-reference drivers.

### Finish cleanup before choosing the inference error

Try `enum Duo<T,U> { Pair(first:U, second:U); Other(value:T) }`.
Without an expected type, `Duo.Pair(1, 2)` binds `U` but leaves `T`
unknown. The archived checker at `afd00d8` can fail as soon as it reads
an absent type from its local bindings. Lyric borrows the template's own
symbols. Finish checking nested arguments before writing those symbols,
and never return at the first empty binder: `U` still needs clearing.

In `src/semantics/generics.ly`, let `semantic_finish_inference` remember
any missing type while collecting the key in declaration order. Clear each
bound symbol as you go. Report a shape conflict first: in `Duo.Pair(1, true)`
point to `true`, even though `T` is also missing. Otherwise report incomplete
enum inference at the callee. This saves one linked-list count for enums.
Keep the shared specialization arity check for explicit applications and
inferred functions.

Both native generations rejected the two examples with `LYC304` at the
respective callee and argument, emitting no C. Their compiler C and headers
matched. The O2 rebuild passed 27 generic, 365 enum and 31 nominal generic
cases. Cleanup of the later symbol was checked by inspection.

### Keep the current comparison off the stack

Match `T` against `i32`. At `9a80850`, `semantic_match_shape` in
`src/semantics/generics.ly` put that pair into a one-element array and
immediately popped it. Start `node` and `value` with the two inputs instead.
Use an empty array of `TypeComparison` for work that has to wait.

The first block of `do` compares the current pair. A mismatch returns
false. A leaf adds no work. For a tuple, check arity before pushing the
component pairs in written order. The `while` test asks whether any work
remains. Only then does the second block read the last pair into `node`
and `value`. Save both before truncating: the slot disappears and releases
its counted syntax handle. The next comparison still visits the last
component first. An empty stack after a successful comparison means done.

Native C and headers matched across generations. The O2 rebuild passed
27 generic, 31 `matchtype`, 365 enum and 31 nominal generic cases, plus
the IR selection check and three corruption controls. Skipping the root
push and pop is not a timing measurement.

### Share the result category, not the argument rule

Compare `println(7)` with `len(7)`. Check arity before either branch
reads its argument. Display accepts the integer. The archived checker at
`cb7b2d4` tests `AcceptsArray` on a parameter. In `semantic_call` in
`src/semantics/expressions.ly`, check `len` and `capacity` by builtin kind.
Require an array and report `LYC323` at the offending argument.

After either successful check, construct one value fact with the selected
function's result type and no integer constant. The category is shared,
not the type: `len` returns `u64`, `println` returns unit. Keep ordinary
calls on the `semantic_call_arguments` path. They may also need to record
a participant view on the result.

Native C and headers matched across generations. The O2 rebuild passed
112 array, 37 formatting admission, 13 formatting execution and 27 generic
cases. This removes duplicate code, not a second allocation per call.

### Infer the value before choosing its display

Compare `println([65, 66])` with `println([65u8, 66u8])`. The first prints
`[65, 66]`; the second prints `AB`. Supplying the output parameter's byte
array type as context would change the first answer.

In `src/semantics/expressions.ly`, pass `semantic_display_value` both the
expression and its display site. Reject reference acquisition at the start
of the expression, keeping the distinct field and call messages. Check the
expression once with no expected type. Only then compare its type with the
sink type supplied by `print` or `println`. An exact match needs no conversion.

Pass no sink for `to_string`, which needs independent storage even for bytes,
or for an interpolation field, which can have its own options. Read options
and bind the conversion at the site. Joining the finished pieces remains a
separate operation on the whole interpolated string.

The O2 rebuild passed 37 semantic and 13 formatting execution cases. Native
C and headers matched across generations. This shares a rule, not a claim
of faster execution.

### When does a variant hint need a spelling?

Compare `point.x` with `Choice.Number`. In `src/semantics/expressions.ly`,
`semantic_variant_hint` first asks whether the base is a simple name that
resolves to an enum. If `point` is a local variable, stop there. Only for
an enum like `Choice` do we need the member spelling to search its scope.
Evaluation still has to check `x`. Discovery looks up names without
installing bindings.

For a bare `Number`, read the spelling immediately. A visible lexical
declaration wins over a variant with the same name. One extra source line
avoids copying and interning the member spelling for this search when the
base rules out an enum. Three native generations agreed on C and headers.
The O2 rebuild passed its client checks, including 365 enum cases.
We did not measure speed.

Now compare `Choice.Number(7)` and `Number(7)` in `semantic_called_variant`.
For a member, establish the enum owner first. Leave other members to ordinary
call resolution. For either surviving form read the spelling once. Only a
bare name reaches this point without an owner. Check lexical declarations
before consulting the expected enum, then reuse the spelling for variant
lookup. This saves a second spelling lookup on a lexical miss, not a second
check of the payload. Three native generations agreed on C and headers and
the O2 rebuild passed the same drivers, including 365 enum cases.

Share the successful selection, not the failure rule. With a known enum,
a missing variant is an error. Without an owner, check ambiguity before
returning on a miss: two candidates are an error, while zero leaves ordinary
call resolution available. For a unique match follow the variant's scope
back to its enum. Both paths now have the owner and the variant.

If the owner is a template, mark the call inferred and let inference select
the concrete variant. Otherwise bind the variant directly. This removes a
duplicate decision, not a second lookup. Three native generations agreed on
C and headers and the O2 rebuild passed the same drivers.

## Values and assignments

For a comparison that passed semantic checking but failed IR validation, see
[structural equality after crossover](chapter-35.md#after-crossover-structural-equality).

Consider `x = x` when `x` has no value yet. Finding writable storage on
the left cannot make the read on the right legal. Watch for the same issue
when constructing a record: knowing which field an input supplies is only
the beginning of checking its value.

### Count bindings, not syntax children

In `src/semantics/expressions.ly`, start `supplied` at zero after the
record's type name. Increment it after each `IdentifierBinding`. Every
successful binding names a distinct accessible field. If `supplied` equals
the declared field count, none can be missing. Otherwise check omitted
fields for defaults. This saves a linked-list walk, not a change in the
asymptotic cost of checking a record.

Keep the value checks separate. `IdentifierBinding` prepends a use to the
field. Until we descend into expressions, the newest use tells us whether
this construction already supplied that field. A nested construction of
the same type could put its own use first and hide an outer duplicate.

Native C and headers matched. The O2 rebuild passed 76 struct-value and
31 nominal generic cases. I initially ran `graders/ch10/array_defaults.py`
without `--chapter-28`. That ran two invalid unsafe growth cases and expected
runtime rejections. Both failed that expectation. Use the Chapter 28 option:
the same compiler passed eight safe cases and six valid unsafe executions;
the driver inspected the other two unsafe cases at O0 and O2 without running
them. No grader change was needed.

Where does the expected type come from? In `Point { x: 3, y: 4 }`,
resolve `Point` in the caller's scope. Its fields supply the context for
`3` and `4`. Give `semantic_record` the analysis, source, scope and syntax
node. Keep the scope protected through nested checks. The helper needs
neither an expected type from `semantic_leaf` nor its type table argument.
A tuple has no written type name, so keep its component context in the
tuple branch. The split adds seven lines without changing the two passes.

Native C and headers matched again. The O2 rebuild passed 76 struct-value,
48 tuple and 31 nominal generic cases and the Chapter 28 array-default run.

### When is the expected tuple the answer?

Expect `(i32, bool, i32)` and try `(1, true)`. Every supplied component
checks against its context, yet the result is a pair. The archived C#
checker at `a70fed4` tests equal lengths before choosing contextual
components in its final tuple check. In Lyric's `semantic_leaf`, keep
using available context even for a prefix. With `(true, true)` the first
error must still say that `bool` was supplied instead of `i32`.

Build the key while checking each expression once. After a successful
conversion append the destination type. If any position lacks context,
append its actual type and clear `contextual`. Reuse the expected tuple
only when the flag survives, the tuple belongs to the current canonical
table and the lengths agree. Otherwise call `canonical_tuple` as before.
This keeps the temporary array but skips a validation walk and keyed
lookup on a full match without counting syntax children first.

Both native generations rejected both pairs and `(1, true, 3, 4)` with
identical `LYC304` diagnostics and no C. The messages distinguished the
component mismatch from the two shape errors, not the byte offsets.
Compiler C and headers matched. The O2 rebuild passed 48 tuple, 76
struct-value and 31 nominal generic cases plus the Chapter 28 array-default
checks. We did not measure a speedup.

### Admit one element type, check every value

Try `[1, true]`. The first expression gives us `i32`, a legal array element
but the wrong type for `true`. In `semantic_leaf`, walk `node.children()`
once. Check each expression with the current element context. When `child`
is `node.children.first`, take the checked type if context supplied none.
Only now ask `can_be_array_element()`. It depends solely on the kind of
that fixed type. Keep `semantic_require_type` outside the first-child test:
every value, including the first, must convert to the destination.

The archived C# checker at `5ccc821` tests element restrictions even for
empty literals. Keep Lyric's literal check inside the loop. An empty `[]`
uses its array context or reports `LYC320`. Both native generations gave
that error without context, `LYC306` at the call in `[println(1)]` and
`LYC304` at `true` above, with identical diagnostics and no C.

Compiler C and headers matched. The O2 rebuild passed 112 Chapter 7 cases
and the Chapter 28 array-default checks. We traded repeated classification
for a first-link comparison on each visit, not a measured speedup.

### Who supplies the spelling's storage?

Trace `+=` through `ir_operator` in `src/ir/scalars.ly`. The comparison
needs only the bytes of `+`. The pooled C literal already held those bytes,
but evaluating a Lyric string literal made a fresh writable array. A later
match paid that cost for every earlier spelling it tried too.

Declare `const text: [u8]` on `semantic_operator` in both Common and
`src/semantics/arithmetic.ly`. That permits a read-only argument. Supply
named byte constants from the IR module so the comparisons borrow permanent
storage. Keep the assignment suffix check in `semantic_operator`: require
and exclude the final `=` before comparing the remaining span.

We tried pairing spellings with `IrOperator` in a constant tuple array.
Unlike the parser's integer precedence table, this initializer failed with
`LYC306` at line 4. Keep the original branches and their order. The 24
extra source lines remove 22 `ly_array_new` sites from the generated C
compared with `0724393`. The first comparison now passes the address of a
static descriptor. These are allocation sites, not runtime counts or timings.

Three native generations agreed on C and headers. The O2 rebuild passed
all 16 client drivers, including 18 constant checks and 365 enum cases.

### Which spellings belong in Common?

For `+=`, the checker decides whether the assignment is legal. IR lowering
selects the operation. Both compare against `+`. Move the 21 byte constants
used by both modules to `src/common/semantics.ly`, beside the declaration of
`semantic_operator`. Keep `!` in `src/ir/scalars.ly`: only lowering passes
that spelling to this helper. Neither module needs to import the other.

Check names in the importers too. Our first attempt called `+` `OP_ADD`.
The predecessor reported `LYC302` in `src/semantics/interfaces.ly` at line
6. That file already uses `OP_ADD` for the relationship modifier `add`.
Name the shared constant `SCALAR_OP_ADD` and leave the modifier alone.

Compared with `5e5eae1`, the generated C has 35 fewer `ly_array_new` sites
in `arithmetic.ly` and seven fewer in `bodies.ly`. The comparison order
has not changed. Three native generations agreed on C and headers, and the
O2 rebuild passed the same 16 client drivers. We did not measure speed.

### Which assignment fact stays fixed?

Declare `var x: i32`. A plain `x = 1` can initialize it. `x += 1` must
read the old value first. In `semantic_assignment` in `src/semantics/bodies.ly`,
check for a qualified global before comparing the operator once against
`ASSIGNMENT_EQUALS`. Borrow the constant bytes. Keep `compound` for the
field and index restrictions and for checking whether a named destination
must already be initialized.

Do not save the answer to `possibly_assigned` across the right-hand side.
A value-producing `if` can initialize the same immutable binding. Check
again before publishing the outer assignment. Resolving the destination
alone must not make `x` readable in `x = x`.

Three native generations agreed on C and headers. The O2 rebuild passed
the Chapter 6 driver, including `compound-uninitialized`, and the previous
16 drivers. This removes a repeated spelling test on the named path, not
a check of assignment state.

### Select the destination before sharing the write check

Compare `self.item = value` with `items[i] = value`. In `semantic_assignment`,
exclude a qualified global before treating a member as a field selection.
Reject compound assignment for either projected destination. For a member,
check the receiver, then call `semantic_field` with `read_value` false.
The first write in a constructor cannot require an earlier write. For an
index, check the whole selection. Writing an element does not rebind the array.

Both paths now yield a fact. Check writability before checking the right
side against the selected type. Require conversion to succeed. Only then,
for a member of the constructor's own receiver, follow the binding and mark
the field initialized. Otherwise `self.item = self.item` could make its own
right side legal. Lifetime checking still has to keep an indexed selection
valid across effects on the right.

This saves six source lines but reads the receiver link again on the member
path. Three native generations agreed on C and headers. The O2 rebuild passed
17 drivers, including 29 object-field and 34 array iteration cases. The
self-assignment above is a walkthrough, not a separate execution test.

## Pattern coverage

Would `(true, true)` and `(false, false)` cover a pair of Booleans?
Both columns contain both values. Yet neither row accepts `(true, false)`.
Keep that missing pair in mind as you follow the smaller tables built by
the coverage checker. Each split must preserve which values occurred together.

### Did the pattern include parentheses?

Compare `x` and `x()` when the subject is an enum with no variant named
`x`. Only the first can bind a local. In `src/parser/patterns.ly`, the
parser appends the name first and an argument list only for parentheses.
Even an empty list has a node. In `semantic_match_pattern` in
`src/semantics/bodies.ly`, read `name.parent.next` once. A simple name
with no sibling is bare. A qualified name cannot bind a local either.

For a known variant, count the children of the argument list, or use zero
if the list is absent. Check arity before checking any payload patterns so
a wrong count still wins over a bad nested pattern. The archived `Check.cs`
at `08bfb1c` uses the outer child count to recognize explicit variants.
Three extra lines replace a walk of at most two children on the selected
path, not three walks per pattern.

Three native generations agreed on C and headers. The O2 rebuild passed
21 drivers, including 197 enum executions and 168 expected rejections.
The `x()` comparison above is a walkthrough, not a separate test.

### Is an empty row the same as no rows?

Try covering a Boolean pair with `(true, true)` and `(false, false)`.
Both columns contain both values, but neither crossed pair matches. After
selecting `true` in the first column, keep only the matching row's tail.
It still requires `true` in the second column.

In `src/semantics/bodies.ly`, let `semantic_product_rows` compute the new
width before scanning: payload fields plus columns to the right. Only after
a row matches, return true immediately if that width is zero. Unlike the
list of rows in the archived `Check.cs` at `04d7b75`, a flat array cannot
record an empty row. For positive width, append each matching row's payload
and tail together. Even a wildcard occupies a slot. Both callers start with
an empty split, so if nothing matches, `semantic_covered` sees an empty
array and returns false before inspecting any column. No match flag is needed.

This can skip later rows on a terminal match. Three native generations agreed
on C and headers. The O2 rebuild passed 21 drivers, including 197 enum
executions and 168 expected rejections, including the incomplete diagonal.

### When do we need the integer width?

Trace `(0, _)`, `(_, true)` and `(_, false)` for an integer and a Boolean.
The last two rows together cover both tails for every integer. Remove the
last row and `(1, false)` is missing. A wildcard in the first column alone
is not enough.

In `src/semantics/bodies.ly`, read the literal's scalar kind once in
`semantic_covered`. Split Booleans directly. For other literals, pass the
kind to `semantic_literal_rows`. Test the wildcard tails first. Only if
they fail to cover the remaining columns do we need `semantic_integer_width`.
Reject zero and 64 before shifting `1u64`: zero means no integer width,
and the size of a 64-bit domain cannot fit in a `u64`. Enough rows to
cover the domain is necessary but not sufficient; literals may repeat.

Three native generations agreed on C and headers. The O2 rebuild passed
21 drivers. The example is a walkthrough, not a separate test or a timing.

### Check both halves before descending

Start with every `u8` literal once. Replace 255 with another zero. The
row count is still 256, but the high bit splits the rows into 129 and 127.
The second half cannot cover 128 values. We can reject it before searching
the first half.

In `semantic_literal_rows`, keep the cheap row bound before building offsets.
Once wildcard tails alone fall short, every integer needs a literal row for
the uncovered tail. Check the actual number of literal offsets at the root.
In `semantic_integer_split`, partition those offsets in place. The bit mask
is also the number of values required in each half. Check both lengths
before recursing. Now every leaf has at least one row. Equal literals still
reach the same leaf, where their different tails can matter.

Three native generations agreed on C and headers. The O2 rebuild passed
21 drivers, including 197 enum executions and 168 expected rejections.
The uneven split is a walkthrough, not a separate test or a timing result.

## Control flow and lifetimes

Read the work stack backwards to predict what the generated program will
do forwards. Then draw both exits from a condition. Emitting releases for
one path need not mean the compiler can forget those owners: it may still
have to generate the other path.

### Schedule the exit before the statements

In `src/ir/lowering.ly`, copy the top `LowerTask` before truncating the
work stack. Borrow that independent copy in `schedule_block_exit`. A push
can move the array, so a borrow into the old top slot would not do. Push
the exit first and statements in reverse order: the exit runs last.

Ask first whether the arm runs inline. Finish a result for a continuing
value tail, otherwise finish a statement. Next compare the region with the
function body itself. A continuing function body needs fallthrough; a loop
body also has role `Body` but repeats instead. Other branch regions yield a
value or fall through when execution continues, and restore bookkeeping
when it doesn't.

Pass the owner depth, not the mutable owner stack. If a guard already
established slots for a branch, use the saved depth from before those slots
instead. Restoring just to the depth at body entry would leave them behind.

Native C and headers matched across generations. The O2 rebuild passed 53
relationship and 65 generator cases. These checks do not cover every exit.

### Which braces end a lifetime?

In `schedule_block_work`, handle the value tail once. The caller has
already found a final expression statement or `if` in a block with a fact.
Push its expression before walking the preceding siblings backwards. It
runs after those siblings but before the exit, so cleanup cannot discard
its result. An empty block has no tail and schedules no statements.

Trace a counted `refs` addition. Push the link writes, then the membership
retain, then the statements inside `prepare`. Execution reverses that order.
The archived C# `Statement` at `e7dff3d` handles preparation directly. In
Lyric, bypass the ordinary statement cleanup for the wrapper. A local made
inside `prepare` can still be needed for a link write. Use the plain
`schedule_statements` walk for its contents, without a nested block exit.
For removal, the function block alone schedules release after unlinking
and before cleanup.

Successive native C and headers matched. The O2 rebuild passed 53 relationship,
65 generator and 365 enum cases, including guard fallthrough. This remains
one reverse walk, not a measured speed improvement.

### Use the index that passed the test

In `src/ir/lowering.ly`, `ArrayLoop` captures the initial length outside
the loop. Load the private counter inside the condition on every attempt.
Name the load `current` and use it both for the comparison and for
`SelectIndex`, as in the archived `ArrayFor` at `ec34be4`. Every visit
follows a successful test. Nothing writes the counter between that test and
selection. An empty array never selects a slot.

Reuse the index, not the element. A later visit must see any writes to its
slot. Bind a `ref` directly to that slot or make the independent value for
plain iteration. On a continuing path, `AdvanceArray` cleans up the visit
before incrementing the counter. The computed iterable outlives the visits.

Expect the predecessor's C to differ here. In one loop the old body loaded
`t19 = t10` after the test had loaded `t15 = t10`. The new body indexes with
`t15` and still checks bounds. Build again from the revised compiler's C.
Compare two generations that both know the new rule, keeping the absolute
library path fixed: moving it changed 4,688 embedded path occurrences in
our run. With paths fixed, both C and headers matched byte for byte. The
O2 rebuild passed 18 array executions, 16 rejections and both nested-loop
code generation fixtures. One fewer IR load is not a timing result.

Can we also avoid reloading the counter after the body? At `65c04cb`,
`AdvanceArray` carried the counter address. Carry `current` instead. Its
single load operand leads back to that same address through the operand's
`definition.parent!`. No extra field belongs on every lowering task.

Initialize with `ir_counter_store(region, node, counter, null)`. After a
continuing visit's cleanup, pass the load instead of null to store
`current + 1`. Unlike an array element, the private counter cannot be
written by the body or its cleanup. A return bypasses the increment.
The revised native generations again agreed on C and headers and passed
the same array checks with the final O2 compiler. This removes a second
IR load, not necessarily a machine instruction.

### What does the array loop yield?

In `ArrayLoop` in `src/ir/lowering.ly`, the condition computes both the
current index and `less`, the result of comparing that index with the saved
length. End the condition with `ir_end(test, node, IrKind.Yield, less, boolean)?`.
The loop needs the Boolean to decide whether to visit the next element. The
visit still needs `current` for selection and the increment.

The comparison already has the required type, so `ir_value_input` attaches
it directly. Keep the loop node as the origin. There are no temporary owners
to release in this test. Leave visit cleanup before the increment. Sharing
terminator construction saves two source lines, not an IR operation.

Three native generations agreed on C and headers. The O2 rebuild passed
18 array iteration executions and 16 rejections. The copy and reference
fixtures each passed both a structural check and execution.

### Which file supplies a generator argument?

Trace `for n in pairs(left(), right()) { ... }` when `pairs` comes from
another file. In `src/ir/lowering.ly`, let `schedule_generation` open a
one-shot scope. Push its exit with the current owner depth, the producer
statements, the source switch to their file, then the first parameter task.
Look up the body once. Without parameters, skip the argument walk altogether.

Why push only the first? `InitializeParameter` puts its successor on the
stack **before** scheduling the current initialization. So `left()` runs
once and its binding is ready before `right()` runs, both in the caller's
file. For a relationship receiver, start at the callee and evaluate the
object beneath its role selectors. Only after the last initialization does
the source switch run. The exit restores the caller's source.

This adds a named scheduling step without changing the parameter protocol.
Native C and headers matched across generations. The O2 rebuild passed 45
generator executions, 20 rejections and the numeric inline fixture.

### Which producer does `return` end?

Suppose `outer` is a generator. Inside it, write `for n in inner() { return }`.
When `inner` yields, both producers are open. The return is written in
`outer`, so leaving only the nearest generation would be wrong. Follow
`ir_generation_site` from the statement's lexical function through its
expansion to the loop consuming `outer`. A return in an ordinary caller
has no such site and still follows the function return path.

The archived C# implementation at `cca46d5` indexes scopes by expansion.
In `src/ir/lowering.ly`, `ir_leave_generation` searches the pending work
backwards for a `Generation` task with that exact site. Borrow the task:
neither stack changes during the search. Emit cleanup to its saved owner
depth, then target `Leave` at its enclosing scope. A missing boundary is
an internal error, never an excuse to return from the caller.

This keeps a linear search rather than maintaining another index. Native C
and headers matched across generations. The O2 rebuild passed 45 generator
executions, 20 rejections and the numeric inline fixture.

### Attach the branch while it is a leaf

In `src/ir/lowering.ly`, construct a fresh `If` with its result type and
origin. Call `IrNode.attach_branch` with the enclosing region, condition
and source of the accepted arm. Connect the condition first. An operand
is not a child: the branch is still a leaf, so `ir_append` need not walk
ancestors to rule out a cycle. Attach the branch, then create and append
`Then` and `Else` in order. Only after success may callers use the first
and last child links as the two regions.

As in the archived `FunctionLowering.cs` at `851a433`, a match can give
its accepted region the body’s location. Keep the branch origin for `Else`.
The twelve callers still decide what each path evaluates and cleans up.
This saves 22 source lines, not twelve walks: the old code already used
that attachment order. Three native generations agreed on C and headers.
The O2 rebuild passed 365 enum cases, 50 formatting checks and 11 Chapter
19 executions. We did not measure speed.

### Which match subject stays in the block?

In `src/ir/lowering.ly`, `MatchStart` borrows the pending task when the
subject owns its value and work remains. Give `LowerTask.keep_match_subject`
the match node, subject and owner stack. Only a `FinishStatement` for an
expression statement whose direct child is this match may advance its
cleanup boundary. A nested match cannot claim the enclosing statement.

Require a new owner above the saved depth and assert that the subject is
on top. Rotate `[a, b, subject]` to `[subject, a, b]` by shifting backwards.
Advance the depth by one. Statement cleanup now releases `b` before `a`
and leaves the subject for the block. Swapping the endpoints would release
`a` first. Change the pending task in place, not a copy. The method never
needs the work array, and the borrow ends before pushing the first arm.

Nine extra lines keep the rotation and boundary change together. The
revised native generations agreed on C and headers. The O2 rebuild passed
365 enum cases, 50 formatting checks and 11 Chapter 19 executions. The
two-temporary example is a stack trace on paper, not a finalizer test.

### What follows the patterns?

Compare `Number(n) if n > 0 => ...` with `Number(n) => ...`. In
`src/parser/patterns.ly`, the pattern list has a successor in both arms:
the guard in the first, the body in the second. In `MatchArm` in
`src/ir/lowering.ly`, keep the list when taking its first pattern for the
test. Follow `patterns.parent.next!` and ask whether its kind is `Guard`,
just as the checker does in `src/semantics/bodies.ly`.

Only a matching pattern may supply bindings and evaluate the guard. Keep
the empty holders available on both paths, and leave the final arm's
inline path alone. This replaces a count of two or three children without
changing the source line count. The revised native generations agreed on
C and headers. The O2 rebuild passed 365 enum cases, 50 formatting checks
and 11 Chapter 19 executions. We did not measure speed.

### Can a unit yield need cleanup?

In `src/ir/lowering.ly`, both branches of `ir_match_select` yield unit.
Neither sends a value to the join, but copying bindings or trying the next
alternative can create temporary owners. Save the depth before either arm.
Call `ir_yield` with a null input and the unit type. It skips the ownership
transfer, emits releases above the saved depth, restores the stack and
terminates the region. The second arm starts with the same owners as the first.

In `ir_match_children` and `ir_match_test`, save the Boolean result before
cleanup appends more nodes. Pass that result to `ir_yield`. Keep `ir_end`
for the short circuit: it reuses a previous test without evaluating another
payload or creating temporaries. Four calls replace four cleanup sequences
at the cost of checking the result type for owned contents.

Three native generations agreed on C and headers. The O2 rebuild passed
365 enum cases, 50 formatting checks and 11 Chapter 19 executions.

## Inputs and ownership

Return to `a.push(a[0])` and the fallible tuple. For each input, point to
its storage, the operation that could invalidate it, and the holder that
would release it on failure. Now try a named record with fields supplied
out of order. The order of evaluation and the order of the final operand
slots can differ.

### Carry the component position through nested expressions

Trace `(a, (b, c), d)`. The inner tuple starts at zero while the outer
one waits at position one. At `85eb3c0`, the archived C# tuple loop in
`FunctionLowering.cs` indexes an array of evaluated arguments. Lyric's
`Input` step in `src/ir/lowering.ly` needs the component type as each value
arrives. Counting the linked operands already attached visits zero slots,
then one, then two: `n * (n - 1) / 2` visits for `n` inputs.

Start `schedule_input` at zero. Save the position in `LowerTask.depth`:
`Input` needs no cleanup depth. Each successful tuple or enum payload input
adds one operand to its consumer. Widening can add a conversion, but that
node has its own operands. Schedule the next sibling at position plus one.
A nested construction gets separate tasks. For a named struct field, use
the bound field itself instead of its position in written order.

The shared scheduler now passes a position even where it isn't needed.
No task grew and no node needs a count field. Native C and headers matched
across generations. The O2 rebuild passed 48 tuple, 76 struct-value and 365
enum cases plus four union-default runs. Removing this quadratic walk does
not establish the timing or complexity of the whole lowering pass.

### When does a field need an index?

Declare `count: i32` before `label: [u8]`, but supply `label` first.
Position zero tells us which expression runs first, not which type to use.
In `src/semantics/expressions.ly`, the checker finds the field in the
resolved record's member scope and binds the input to that symbol. For a
generic record, the important part is **which scope**: the field belongs
to the concrete record, not the unspecialized template.

At `9140607`, the archived C# `FunctionLowering.cs` uses field identity to
arrange evaluated inputs. In Lyric we can use it earlier. In the `Input`
step of `src/ir/lowering.ly`, read `field.semantic_type!` directly. Getting
the field's index and asking `semantic_part` to fetch that same field was
an unnecessary constant-time lookup. Keep the task position for tuples
and for fields of the selected enum variant. Arrangement still happens
only after all explicit expressions have run.

Native C and headers matched. The O2 rebuild passed 48 tuple, 76 struct-value,
365 enum and 31 nominal generic cases. We did not measure elapsed time.

### Redirect in declaration order, clean up even on failure

Declare `x` before `y`, then construct `Point { y: f(), x: g() }`.
Evaluate `f()` first. Redirecting the first operand to the result of `g()`
leaves both slots pointing at that result. Where can we still find `f()`?
In `src/ir/lowering.ly`, `ir_arrange_fields` saved each definition on its
field through the nonowning `supplied_fields` relationship before changing
any slots. Follow `y.saved_input.parent` for the second redirect.

Let `ir_fill_defaults` supply missing inputs in declaration order before
any redirect. It can propagate failure with `?`. Its caller cannot: even
if the first default fails, a later explicit field can have a saved input.
Walk all declared fields. While the result is `Ok`, redirect the next slot
from the field's saved definition. On failure keep that error and stop
redirecting. In either case remove each existing temporary link. That
clears both ends without destroying the definition or needing a separate
cleanup pass. The field symbols must not serve overlapping constructions.

Native C and headers matched. The O2 rebuild passed 76 struct-value, 48
tuple and 365 enum cases plus four union-default runs. These clients did
not inject an internal redirect failure. No speedup was measured.

### Who owns the first input if the second fails?

Compare `(make_bytes(), read_number()?)` with `show(make_bytes(), read_number()?)`.
If the second expression propagates an error, neither the tuple nor the call
has completed. The caller must still be able to release the first result.
On success the tuple takes the bytes. The call only borrows them.

In `src/ir/lowering.ly`, let `ir_finish_operation` decide when to transfer.
Arrange struct fields and supply defaults first. For structs, tuples, enum
and union values, walk the inputs and move only holders with owned contents.
For a new array, skip the walk if the element type owns nothing. Redirect
each transferred operand to its move before completing the operation.

Remove the earlier transfers from the last `Input`, union and enum injection,
and construction of the record formatter's array of strings. Otherwise a
holder could move twice. Keep explicit transfers on paths that bypass this
function. The O2 rebuild passed 48 tuple, 76 struct-value, 365 enum and 13
formatting cases plus four union-default runs. Native C and headers matched
across generations. This centralizes a rule, not a measured speedup.

### Prepare a payload without choosing its tag

Consider `Result<Status>`. Both variants carry a `Status`, but propagation
already knows it needs `Err`. In `src/ir/lowering.ly`, keep the exact
variant in `ir_inject_variant`. Ordinary implicit enum injection must first
find a unique variant. Union injection instead selects a component by index.

Share only what happens after selection. In `ir_prepare_payload`, apply
nullable conversion, then protect the value. Either step can replace the
input node. Only now ask whether the result is still an address and the
payload type owns contents. If so, stage an independent copy before another
argument can change the storage. Use the original site for that copy. Keep
the existing origins for construction: the original site for the enum and
the prepared value's origin for the union. Completion handles the transfer.

The O2 rebuild passed 48 tuple, 76 struct-value, 365 enum and 13 formatting
cases plus four union-default runs. Native C and headers matched across
generations. The source-site distinction was checked by inspection.

### Capture before growing the parent

Trace `var a = [[1]]; a.push(a[0]); a[0][0] = 9`. The appended child
must still contain `1`. An address into the parent may not survive growth,
and sharing the original child's storage would expose the later write.

In `src/ir/lowering.ly`, share `ir_capture_input` after conversion. A
selected payload needs `ir_wrap_nullable`; an aggregate component or array
element can need the full `ir_wrap`. Protect the converted value. If it
still denotes an address and the type owns contents, stage a copy and use
that new node. Keep transfer separate: `ArrayPush` moves the captured owned
element before growth, while a new aggregate waits for all its inputs.

The O2 rebuild passed 112 Chapter 7 checks including `push-self-value`,
48 tuple, 76 struct-value, 365 enum and 13 formatting cases plus four
union-default runs. Native C and headers matched across generations. The
push test shows independent contents, not whether the allocator moved the
parent buffer.

Where does the element type come from? `NewArray` produces the array, so
read its result type. `ArrayPush` changes an existing array. The `Receiver`
step has already attached its address as the first operand. Follow that
operand to its definition and read the receiver's type, without first
reading and discarding the push result type. Save `pushing` once and reuse
it after capture to decide whether owned contents must move now.

The two extra lines separate the sources of the type. Native C and headers
matched again. The O2 rebuild passed 112 Chapter 7, 76 struct-value and
31 nominal generic checks, including the nested push above.

### What must survive the next argument?

Suppose a later argument changes a record passed to C by value. C must
see the earlier snapshot. Load the record now unless it is already a value.
For a foreign array, capture a lease on the backing storage instead. A later
argument must not invalidate that storage. Neither case is an ordinary
Lyric aggregate borrow.

In `src/ir/lowering.ly`, let `ir_call_input` attach one evaluated argument.
Handle foreign arrays before ordinary reference parameters and native record
inputs before aggregate borrowing. For a scalar value, convert and protect
it without transferring ownership. Record the argument site on the final
operand if its definition is an address. Only after this succeeds does the
`Input` step advance to the next formal. The helper needs no work stack.

Native C and headers matched. The O2 rebuild passed the foreign record and
buffer drivers in four configurations, including five separate buffer
rejections, plus 112 Chapter 7, 76 struct-value and 65 generator checks.

### Capture one component, transfer at the right time

Compare `a.push(a[0])` for an array of byte arrays with `(a[0], read()?)`.
Both need independent bytes. Growth can invalidate the selected slot, but
if `read()` fails, there is no tuple to take responsibility for the copy.

In `src/ir/lowering.ly`, give `ir_component_input` one evaluated input.
Use the bound field for a record, the position within the selected variant
for an enum, and the tuple position for a tuple. A new array supplies its
own element type. A push gets it from the first operand's receiver.

Call `ir_wrap`, then `ir_capture_input`. Only a push moves managed contents
now, before growth. Attach with `ir_value_input` so scalar widening still
works. Leave sibling scheduling in `Input`. New aggregates transfer only
when all inputs and defaults succeed. Calls still borrow their arguments.

The source line count stayed the same. Three native generations agreed on
C and headers. The O2 rebuild passed 24 drivers, including 112 Chapter 7,
48 tuple, 76 struct-value and 365 enum cases. We did not measure speed.

### Finish an ordered aggregate once

Compare a written record with the success record built by `ir_empty_success`.
The first may need defaults and field reordering. The second already has
its inputs in physical order. Even its null counted handle occupies an
owning slot. Both need the same ownership transition.

In `src/ir/lowering.ly`, call `ir_complete_aggregate` only after all inputs
are ready and ordered. Walk the operand slots. For each definition with
owned contents, emit a move and redirect that slot to the move. Then call
`ir_complete` once to append the aggregate and register any cleanup. Six
specialized paths now use that same sequence, including the array of pieces
that `join_fields` borrows. An ordinary call must not consume its arguments.
A constructor still returns the allocation rather than the call result.

The change removes five source lines, not a traversal. The O2 rebuild and
its predecessor emitted identical C and headers for the revised compiler.
The rebuild passed 48 tuple, 76 struct, 365 enum and 50 formatting checks,
plus four union-default runs over three fixtures. We did not measure speed.

### When can we release the old value?

In `graders/ch18/transfers.py`, `publish()` assigns its local array of
counted tokens to the global `saved`. Returning from `publish()` must not
finalize the token. Replacing `saved` must. Now consider self-assignment:
releasing the destination first could destroy the very input we need.

In `src/ir/lowering.ly`, give `ir_finish_store` the unfinished store. Its
first operand leads to the destination address and hence the expected type.
Convert the input. For owned contents outside participant slots, protect
it. If it still denotes an address, stage a copy unless a whole local with
`owns_aggregate` supplies a global. Those holders are distinct, so we can
move directly from the local, emptying it. Ordinary aggregate capture would
copy that address input too.

Attach the move to the store. Only for assignment, append the release of
the old contents using the destination operand's origin. Append the store
last. For participant slots and types without owned contents, use
`ir_value_input` instead of the transfer and release sequence.

Seven extra lines separate replacement from scheduling. `FinishStore` needs
no cleanup depth, even for a copied array element. `AdvanceArray` keeps the
depth from before the visit binding. Three native generations agreed on C
and headers. The O2 rebuild passed 12 transfer executions, 29 object-field
cases and 34 array iteration cases. Finalizer order does not measure copies.

### Which owner survives expression cleanup?

Enter an expression with `[outer]` on the owner stack. Finish with
`[outer, temporary, result]`. In `src/ir/lowering.ly`, `FinishResult`
sets the result aside, emits cleanup for the temporary and restores the
result above `outer`. Swap the last two entries and the same pop would
spare the temporary and release the result.

`is_owner()` tells us that the result needs cleanup, not where it is.
Before popping, require the current depth to exceed `task.depth`. Only
then subtract one and check the top entry against the result itself.
Report an internal error on either mismatch, before changing the stack.
This adds a constant-time check for owning results, not a stack search.

Compute the end of the cleanup range before changing the stack. Start at
`len(owners)` and subtract one only for a validated owning result. If that
end equals `task.depth`, there are no temporaries to release. Leave
`[outer, result]` alone: the result is already in the right slot for later
cleanup. For a nonowning result, `[outer]` is already right too. Otherwise
keep the reverse cleanup described above. This saves work in the compiler;
it does not omit a release from the generated program.

The revised native generations agreed on C and headers. The O2 rebuild
passed 365 enum cases, 50 formatting checks and 11 Chapter 19 executions.
These clients did not inject a misordered owner stack.

## Formatting and returns

An interpolation can outlive the expression that supplied its first field.
A return value must survive cleanup of the function that produced it.
In both cases, look for the last point at which the original storage is
reliable. That is where the compiler must have secured what it needs.

### Schedule one field, keep every snapshot

Trace `f"{x} then {change(x)}"`. The first field must capture the old
value before the second can change it. Neither field should be formatted
until both captures succeed. The archived `CaptureNext` in `FunctionLowering.cs`
at `8b73934` schedules the continuation after saving a value. Lyric already
has the continuation's starting point: the field's next sibling.

In `src/ir/lowering.ly`, push `FinishResult`, then `Assemble` with the
current capture depth. Start `schedule_next_field` at the first child.
Skip literal text. At the first field push `Capture`, then `Expression`
so evaluation runs first. Return immediately. In `Capture`, copy an address
result into independent storage, save the value and capture its display
inputs. Only after success resume at `node.parent.next`. An ordinary display
call also uses `Capture` but must never schedule a sibling.

When no field remains, assembly runs. A nested string consumes only the
suffix above its own saved depth. The eight extra source lines reduce the
pending field tasks for a hundred fields from 200 to at most two for that
string. They save neither total pushes on success nor snapshot storage.
Native C and headers matched. The O2 rebuild passed 37 formatting semantic
checks and 13 execution cases, including mutation and later propagation.
We did not measure time or peak memory.

### What does the link formatter ask?

Give `Pair` two fields, `required: Leaf` and `optional: Leaf?`, where
`Leaf` is a counted class. With the second field empty, display should
produce `Pair { required: Leaf, optional: null }`. The first argument of
`format_link` in `stdlib/format.ly` is `absent`. For the required link,
`ir_required_link` emits `false` without even selecting the field.

For the optional field, load the value first. In `src/ir/lowering.ly`,
`ir_absence` reads the value's type, appends a null of that type,
then appends equality with the value as the first operand. As in the archived
literal branch of `FunctionLowering.cs` at `de466cb`, use `NullPointer` for
a native pointer and `NullHandle` for a nullable class. After success the
region's last child is the Boolean. For a whole nullable `Pair`, branch on
that same test before unwrapping: an absent object has no fields to read.

The four extra lines share IR construction, not runtime work. Native C and
headers matched. The O2 rebuild passed 37 semantic and 13 execution checks.
A focused client printed the example above, `null` for an absent receiver,
then the pair with both links present. Putting `--debug` after the source
exited 2. Use `--emit-c --debug links.ly`. Both generations agreed on C in
each mode, and plain and debug executions agreed on output. This client did
not exercise native pointers.

### When is formatting finished?

Trace `f"{x} then {to_string(y)}"`. The outer string has already saved
`x` when the inner call starts. In `src/ir/lowering.ly`, `Capture` sends
that call to `ir_display_call`. Start its cursor at the current capture
depth. Capture the display inputs for `y`, format immediately and truncate
only the suffix added by this call. The outer assembly still needs `x`.

The capture stack tells us which snapshots to consume. The owner stack
keeps the resulting bytes alive. For `to_string`, leave those bytes in
the result slot and return. For a converted `print` or `println` argument,
select the sink, attach the argument address and finish the output call
while the bytes still have an owner. An interpolation field alone schedules
the next field; a display call never does.

The six extra lines separate immediate formatting from deferred assembly.
Native C and headers matched. The O2 rebuild passed 37 semantic and 13
formatting execution checks. The nested example is a trace, not a timing
measurement or a separate execution test.

### When a default starts with borrowed bytes

Try `const message: [u8] = "ABC"` and `struct Row { bytes: [u8] = message }`.
Construct `var first = Row {}` and `let second = Row {}`. Set
`first.bytes[0] = 90u8`. Print `first.bytes`, `message` and `second.bytes`.
The O2 client printed `ZBC`, `ABC`, `ABC` on separate lines. A default
that calls a factory returning fresh bytes would not test this distinction.

In `src/semantics/declarations.ly`, `semantic_body` finds the expression
after the field type. This is an initializer, not a getter. In
`src/ir/lowering.ly`, `ir_return_value` converts the result and protects
owned contents. If a field initializer still denotes an address, stage a
copy before moving the result. Move the copy, not the borrowed storage,
then clean up and return. Both native generations emitted identical C for
this client, with a copy in the initializer called for each record. This
probe explains an existing rule; it required no compiler change.

### What stays fixed through a return?

In `src/ir/lowering.ly`, let `ir_return_value` read `expected` once from
`declaration.semantic_type!`. Use it for conversion, the ownership test
and the return terminator. The destination stays fixed, but the value can
change during conversion, protection, the field copy above and the move.
Secure the outgoing value before cleaning up the function's owners.

The destination alone cannot choose a variant. Both arms of `Result<Status>`
carry a `Status`, so propagation still selects `Err` before entering the
shared return path. One extra local replaces two repeated type reads.
Native C and headers matched across generations. The O2 rebuild passed
11 Chapter 19 executions, 76 struct cases and 365 enum cases. These checks
did not isolate `Result<Status>` or measure speed.

### Extract the variant we tested

Put the same non-OK `Status` in `Result<Status>.Ok(detail)` and then in
`Result<Status>.Err(detail)`. Apply `?` in a forwarding function. Only the
first call should continue. The tag decides, not the contents of `detail`.

In `src/ir/lowering.ly`, save the condition before `ir_propagate` appends
its `If`. For a `Result`, `ir_select` already connected the `EnumIs` test
to the input's `Ok` symbol. Follow `condition.symbol.parent!` on success
instead of looking up `Ok` again. The archived `FunctionLowering.cs` at
`383bbd0` keeps `okVariant` in a local. For a plain `Status` the condition
is an equality test with no variant. Success produces unit there.

Keep the two `Err` selections. When forwarding from `Result<i32>` to
`Result<bool>`, extract from the input's variant but construct the output's.
Both carry `Status`; they belong to different concrete enums.

Both compilers emitted identical C for the focused example. The O2 client
printed `continued` once and `missing` twice. Native compiler C and headers
matched across generations. The rebuild passed 11 Chapter 19 executions,
76 struct cases and 365 enum cases. We did not measure speed.

### Does a comparison need cleanup?

In `ir_propagate`, select the first field of a plain `Status` and load
its handle. Pass the value to `ir_absence`, the same comparison used for
display. Append the typed null and equality directly. The null has exactly
one reader and can never acquire a reference. Calling `ir_complete` on it
put an empty holder on the cleanup stack. Keep the actual status protected:
its field may own the error details. A writable slot initialized to null
could also acquire a reference later.

Compare the C emitted by `bcde8b0` and the revised compiler on the same
source. In one comparison both wrote `t792 = 0` and `t793 = t791 == t792`.
Only the predecessor emitted two release sites for `t792`. These are sites,
not two executions. Build again from the revised C. Both revised generations
agreed on C and headers. The O2 rebuild passed 11 Chapter 19 executions and
50 formatting checks. We did not measure speed.

### Whose error can we move?

Compare `attempt()?` with `detail?` for a `const detail: Status` parameter.
Failure ends this function, not the caller's use of `detail`. In
`ir_propagate`, use a plain `Status` call's fresh result directly on the
failure edge. Only success rejoins. For other plain statuses keep staging
an independent copy. For `Result`, extract the selected `Err` payload as
before. Only these last two paths append the error to the failure region;
the call result already exists outside it.

When returning a `Result`, pass the propagation node to `ir_inject_variant`
for the constructor's origin, as in the archived `FunctionLowering.cs` at
`1f0979a`. The safe `LYR015` check uses that site. Ordinary injection still
passes the input's origin. Three extra source lines avoid staging a copy
on the direct call's failure path without changing who owns borrowed data.

The revised native generations agreed on C and headers. The O2 rebuild
passed 11 Chapter 19 executions and 50 formatting checks. Both old and new
compilers emitted identical C for the borrowed parameter example. The O2
client printed `missing` from the returned status and again from the original
after the returned value went out of scope. We inspected the diagnostic site
rule rather than triggering `LYR015`. No speedup was measured.

## Validating and simplifying IR

Draw two arrows from `x` to the two inputs of `x + x`. There is one
consumer but two uses. When checking the intermediate representation
(IR), decide whether you need a count, a particular operand position or
just proof that a second use exists. A rewrite can depend on that choice.

### What stays fixed during a call check?

Share the receiver rule, not the argument cursor. Both semantics and IR
need `semantic_has_receiver`: the first parameter must be named `self`
and the function must be in a class or type scope. Only the argument walk
needs to locate the first parameter supplied by the caller in parentheses.

In `semantic_call_arguments`, start at `function.parameters.first`. Skip
one link only if the shared predicate succeeds. In `p.shift(3)`, `p` supplies
`self`, so `3` pairs with the next formal. A constructor gets `self` from
fresh storage. A receiver-only method leaves no formal to pair. The arity
check uses the same rule before binding the call. Keeping cursor setup here
removes a Common declaration, not a traversal of the parameter list.

In `src/ir/operations.ly`, `ir_valid_call` checks the target before walking
arguments and parameters together. Save `semantic_foreign(target)` at the
body check. It was already evaluated on the left of `&&`, even for a call
with no arguments. An import needs no Lyric body. Reuse that answer for
array arguments, but check each actual's buffer lease separately.

After matching types and rejecting `Move`, ask `ir_borrowed_storage` once
per formal. A native record input can pass by value despite its aggregate
type. Use the same answer when checking protection of a counted value and
when deciding whether the argument must already be an address. This can
classify storage before rejecting a bad buffer lease. It avoids classifying
a valid counted parameter twice without saving anything on the symbol.

Native C and headers matched. The O2 rebuild passed the nested record and
borrowed buffer runs in four configurations, five buffer rejections and
65 generator cases. These checks did not measure speed.

### What does a valid selector prove?

In `src/ir/operations.ly`, give `IrNode` one query for tuple and union
selectors. Like the archived validator at `ffff066`, require an integer,
reject a negative index and compare with the component count before indexing.
The array position exists now. Does it lead to a type? `indexed_component`
returns the nullable target link. A missing target means failure too.

For `SelectTuple`, require a result type before comparing it with the
lookup. Two absent types must never count as a match. For `UnionValue`,
look in the result union and check the input against the alternative,
including the move rule for owned contents. For `UnionPayload` and `UnionIs`,
look in the input union. Even `UnionIs` needs a real alternative, although
its result type is Boolean rather than the alternative itself.

The O2 rebuild passed the tuple, union-default and enum drivers. Compiler C
and headers matched across native generations. These client runs did not
inject a disconnected component into the IR; that check is by inspection.

### Check the shape without counting the list

Trace `x + x`. Even if both operands refer to one definition, the binary
operation has two distinct slots. In `src/ir/operations.ly`, `ir_valid_operation`
used to walk the whole doubly linked list with `get_count()` before asking
what the operation needed. Use the maintained endpoints instead. No first
slot means empty. A present first slot equal to the last means one. For a
pair, reject both cases and require the first slot's successor to be the last.

For a tuple, struct or enum payload, check the position **before** looking
up each component. This rejects extra operands without indexing past the end.
After the walk, compare the final position with the required length to catch
missing operands. Calls already walk arguments and parameters together and
require both to end. None of these checks needs a count field on every node.

The O2 rebuild passed 48 tuple, 76 struct-value and 365 enum cases plus four
union-default runs. Native C and headers matched across generations. These
clients did not inject malformed IR. Removing a walk is not a timing result.

### Bound a path without measuring the function

In `src/ir/operations.ly`, `is_writable` can answer immediately for a local.
Counting every node in its function first can turn a sequence of simple
questions into quadratic work. But following a malformed cycle of anonymous
borrows forever is not an option either.

Keep two cursors. Start `current` at the address being tested and `budget`
at the first node of its function. Whenever the query follows an operand,
advance `budget` through `function.next`. Only `current` supplies evidence
about the address. The maintained function list supplies one iteration per
node, exactly the former limit. Return false on exhaustion. Use the same
bound in `is_participant_slot`. Neither query mutates the list. A short path
now costs only a short walk; a long one still pays for both sets of links.

Native C and headers matched. The O2 rebuild passed 53 relationship and 34
array iteration cases. The participant aggregate driver passed 19 executions
and one of two rejections. Its Chapter 13 field case expects `LYC306`. Both
generations rejected `self.held=[self.first!]` with `LYC308` at byte 114
before lowering. Chapter 31 permits a managed buffer field, not replacement
by an owning array. Keep the historical check distinct from this later rule.
These clients did not inject operand cycles or measure elapsed time.

For the later rule, run `python3 graders/ch14/aggregate_participants.py
--managed-buffers "$compiler"`. Put the option before the compiler path.
We missed this mode in the earlier run. It checks the same source for
`LYC308` on the owning replacement instead of `LYC306` on the field.
The O2 compiler built from `1ff8589` passed all 19 executions and both
rejections without changing the grader.

### Where does a borrow get its address?

In `src/ir/operations.ly`, `ir_valid_storage` first checks that the node
kind agrees with the symbol's borrowing mode. An external parameter gets
its storage from the caller. Require no operand and check that the parameter
belongs to this function. A parameter inside a generator expansion cannot
claim that exception merely because it is called a parameter.

For other local or parameter storage, require no operand unless borrowed.
For a borrow, require a present first slot equal to the last. Two null links
would otherwise pass. Follow that slot to the definition and check its
address category, type and required write permission.

This replaces a count walk with endpoint checks. Valid storage already had
at most one operand. Three native generations agreed on C and headers. The
O2 rebuild passed 24 drivers, including 45 generator executions and 20
expected rejections. These clients did not inject malformed storage nodes.

### Which operand leads back to the buffer?

In `src/ir/operations.ly`, let `is_participant_slot` read the first slot
once per step. A `Borrow` without an input can name a parameter, so check
its symbol before rejecting an absent base. To continue through `Borrow`
or `AddressOf`, require the first slot to be present and also the last.

For `SelectIndex`, require two distinct slots: the first slot's successor
must be the last. Reject a second index on the path. Follow the first
slot's definition, not the index. Keep the same-function check and the
walk budget: correct operand counts alone cannot rule out a cycle.

Eight extra lines replace three count sites with endpoint checks. Three
native generations agreed on C and headers. The O2 rebuild passed 25
drivers, including 19 managed-buffer mode executions and two expected
rejections. These runs did not inject malformed IR or measure speed.

### One consumer or one use?

Use the same definition on both sides of a comparison. There is one
comparison but two operand slots. In `src/ir/operations.ly`, the result of
`Move` must have exactly one use. A buffer lease must also have one use,
and its consumer must be a foreign call. Check the slots before following
`consumer.parent`.

The archived `UseCount()` in `IR/Model.cs` at `93ae894` reads `Uses.Count`.
Lyric's `uses` is a doubly linked list. In `IrNode.has_single_use`, require
a present first slot equal to the last. Two null links mean no uses. Six
extra lines bound both queries without adding a count to every node.
Keep the count in the reference simplifier: with two comparison inputs and
one release, it subtracts twice from three to prove only the release remains.

Three native generations agreed on C and headers. The O2 rebuild passed
17 drivers, including borrowed buffers in four configurations. These runs
did not inject malformed moves or measure speed.

### Which slot can take the move?

A store needs both a destination address and a replacement. Knowing that
`Store` is the sole consumer of a `Move` doesn't tell us which one it got.
In `src/ir/operations.ly`, keep the type, ownership and single-use checks
in `ir_valid_operation`. Ask the sole operand for `matches_move_shape(source)`.
Follow `consumer.parent` and, for `Store` or `ArrayPush`, require the slot
itself to be the last operand. For nullable wrapping or unwrapping, check
that the source type is counted.

Why does `Call` pass this local check? Keep the existing validation order.
The call must pass `ir_valid_call` too, and that check rejects a moved
argument. The caller protects the argument rather than transferring it.

Twelve extra lines separate the slot rule from the producer checks. Three
native generations agreed on C and headers. The O2 rebuild passed 17 drivers,
including 12 transfer executions. These clients didn't inject malformed IR.

### Which count must stay?

In `src/ir/validation.ly`, give `IrNode.has_valid_shape` a scope with no
children. Its first and last links agree, but both are null. Require a
present first child equal to the last. For `If` and `While`, require two
present, distinct endpoints. Three children also pass that test. Follow
`first.parent.next` and require the last child there. Now check the region
roles in order: `Then`, `Else` or `Condition`, `Body`. A scope needs `Body`.

These checks assume maintained sibling links. The predecessor reported
`LYC304` at `next` in the combined guard using `head!.parent.next`. Check
for missing endpoints first, then unwrap into nonnullable `IrNode` locals
before following the sibling link.

Keep `visited != function.nodes.get_count()` in `ir_validate_structure`.
A function can own a draft outside its body tree. Every reachable node can
have the right shape while the traversal misses that draft entirely.

Native C and headers matched across generations. The O2 rebuild passed 65
generator cases, 34 array iteration cases and both array code generation
fixtures. These clients did not inject malformed trees or measure speed.

Compare two parameter checks. In `src/semantics/bodies.ly`, an executable's
`main` must have no parameters and return unit. Test `entry.parameters.first`
for a nonnull link. One parameter is enough to report `LYC305` at the
declaration. Counting the rest would only do extra work on invalid input.
In `semantic_call`, keep the counts: the arity diagnostic tells the caller
both how many arguments were expected and how many were supplied.

Native C and headers matched. The O2 rebuild passed 82 semantic cases and
the Chapter 17 CLI driver (nine checks, six emitted-C executions).

In `src/semantics/expressions.ly`, `semantic_known_ok` can reject
`Result<i32>.Err(Status.ok())` by inspecting the zero-argument factory.
Require a body with a present first statement equal to its last. That
rules out both empty and longer bodies without walking the statement list.
The sole statement must still return a checked, explicitly null-backed
`Status` record. Never follow a second call. Failure to prove OK leaves
the dynamic check in place; it does not prove a non-OK status.

Native C and headers matched. The O2 rebuild passed six Chapter 19 static
checks and four status execution cases. No timing was measured.

### Which nodes need a place in the queue?

In `src/ir/operations.ly`, give `ir_simplify` a function with no `Ref`
nodes. We still scan the function once, but now nothing enters `in_flight`.
Test the kind before appending, not after removing. Keep the references in
function order and remove each pending link before calling `simplify_ref`.
Fetch the next candidate from the function, never from a saved successor
across a deletion.

A successful rewrite changes the current `Ref` to a `Load` and destroys
its matching `Unref`. It cannot turn a skipped node into a candidate. It
can make an earlier reference eligible, so repeat the scan after a success.
Every successful pass reduces the number of references still to consider.

This saves queue updates, not scans. Three native generations agreed on C
and headers. The O2 rebuild passed 17 drivers, including 12 transfer
executions. These runs did not count retries or measure speed.

### Does the first entry cost a search?

A linked list stores its first link. In `stdlib/relations-hash-index.ly`,
`HashIndex.get_first()` searches from slot zero. After the last removal it
can scan the whole empty table. Insertion and removal already maintain the
live length. In `src/ir/lowering.ly`, let `ir_match_bind` return immediately
when the arm scope's `symbols.get_length()` is zero. We need no symbol to
answer that question. With bindings, a successful Boolean pattern test alone
may not tell us which alternative supplies their values.

In `src/emission/prepare.ly`, `emission_prepare` needs an actual constant:

```lyric
while compilation.constants.get_length() != 0u64 {
    compilation.constants.get_first()!.destroy()
}
```

Destruction detaches the entry. Ask the surviving compilation for a fresh
one each time rather than resuming a traversal across deletion. This removes
one search per deletion and the final empty search. The remaining searches
still start at zero, so clearing the table can still take quadratic work.

Three native generations agreed on C and headers. The O2 rebuild passed
365 enum, 50 formatting, 11 Chapter 19 and 18 constant checks. These runs
did not establish repeated preparation of one compilation or measure speed.

## C emission and layout

At the C boundary, inspect what the generated program will do and what the
compiler did to write it. Avoiding a temporary string in the emitter helps
the compiler. Changing how the generated program stores its objects affects
the client. When the client is the next compiler, label the generations
before comparing them.

### When does a field need a C expression?

Copy `(7, [1, 2])`. The C helper receives the tuple by value. The integer
is already in place. The array descriptor still points into the original
storage, so copy its backing even though the elements are integers. On
drop, detach the holder first and release only the array.

At `14b46aa`, the archived C# enum copier in `Compilation.cs` writes each
field into a separate result. Lyric's by-value helper needs a field path
only for extra ownership work. Testing inside the callee came too late:
the caller had already formatted `value.item0`. In `src/emission/prepare.ly`,
ask `needs_managed_copy()` before building the path for either managed
helper. Still advance every position and emit every tagged case and break.
In `program.ly`, keep the safe tag check and payload assignment outside
the guard. Even an integer has to reach its destination temporary.

This adds caller checks and makes managed input a precondition of both
helpers. Native C and headers matched across generations. The O2 rebuild
passed 48 tuple, 76 struct-value and 365 enum cases plus four union-default
runs. Skipping unused formatting is not a measured speedup.

### Who needs the payload site?

Extract an integer and then an array from a tagged value. In safe mode,
check the tag before reading either payload. In unsafe mode, skip the tag
check, but copying the array can still fail to allocate. Only the unchecked
integer needs no source location. In `src/emission/program.ly`, build the
site once when `check_tag || managed`, using the extraction's origin.

Let `emission_instruction` resolve the tag and index. IR validation ties the
result type to the selected field or union component, so `emission_payload`
can ask that type about ownership. Keep each `LYR014` diagnostic beside its
corresponding C field spelling. Read the payload into the temporary, then
copy or retain managed contents. A tag test alone never reads the payload.

The first version selected a separate message string for interpolation.
The generated C allocated and copied that string. Putting the wording in
the literal suffix removes the separate message, but the suffix itself
still uses `ly_array_new` and `memcpy`. Inspect uses, not just static byte
declarations. Native C and headers matched across generations. The revised
O2 build passed 48 tuple, 76 struct-value and 365 enum cases plus four
union-default runs. These checks did not measure speed.

### Escape the path once per source file

Two checks on different lines of the same file need different positions,
but the same path. In `src/emission/expressions.ly`, let `emission_site`
resolve the origin first. Use that file, not necessarily the caller's file,
for both the path and the position. As in the archived C# `Location` at
`5afdf50`, encode the path as JSON, then quote that text for C.

Initialize `SourceFile.site_path` to an empty array in the constructor.
Even an empty path produces quotes, so zero length means the first site
still has to do both escapes. Append the saved bytes at every site and
format its line and column separately. This trades one array descriptor
per file and retained bytes for files used in sites for fewer escaping
passes. The original path must stay fixed. Generated teardown releases
the array with its file. The first use writes shared state: parallel
emitters could not safely race to fill it.

Native C and headers matched across generations. The O2 rebuild passed
48 tuple, 76 struct-value and 365 enum cases, four union-default runs and
eight Chapter 17 CLI checks including five executed programs. These checks
did not measure speed or memory use.

### Write the position into the destination

The archived C# `Location` at `2c36b5e` returns an interpolated string.
Lyric's `emission_site` already has a writable destination. Borrow four
named byte constants for the C punctuation, append the origin's encoded
path and call `append_number` for each `UINT64_C` argument. The closing
brace is now a single literal byte, not a doubled interpolation escape.

In `src/output/output.ly`, the divisor starts at one. Multiply by ten only
while the quotient is at least ten: the next divisor cannot exceed the
input. Descend through the powers of ten, pushing one digit at a time.
Even zero writes one digit. No reversed digit buffer or interpolated
suffix is needed, though the destination itself can still grow.

The extra ten lines trade brevity for direct writes. The interpolating
predecessor and the O2 rebuild emitted identical compiler C and headers.
The rebuild passed 48 tuple, 76 struct-value and 365 enum cases, four
union-default runs and eight Chapter 17 CLI checks. No timing was measured.

### Which array needs a C type name?

Compare `"A"` and `[65u8]`. Both have type `[u8]`. The archived C# emitter
in `Compilation.cs` at `f91e3e1` writes individual typed stores even for a
byte string. In `src/emission/arrays.ly`, `emission_array` instead matches
on the IR literal. For `Bytes`, allocate one byte per pooled byte, excluding
the C terminator. Copy into fresh storage before publishing the length.
Sharing the spelling does not mean sharing the mutable array.

Only the operand path needs the element's C name for `sizeof` and typed
stores. Move the element lookup and `emission_storage_type` into that arm.
Keep the allocation site check before both arms. This skips formatting a
name for byte strings without changing the source line count or the emitted
allocation. Three native generations agreed on C and headers. The O2 rebuild
passed 365 enum, 50 formatting, 11 Chapter 19 and 18 constant checks. We did
not measure speed.

### Can we follow the next written field?

Declare `count` before `bytes`, then write a static `Row` with `bytes`
first. C needs `count` first. The archived `StaticInitializer` in
`Compilation.cs` at `246171d` starts at the first written field for every
declaration. In `src/emission/program.ly`, let `emission_static_value`
start just after the type name and keep a candidate between declarations.

Check the candidate's bound symbol against the field being emitted. If
the candidate is absent or wrong, search from the first written field.
Static checking requires every field exactly once. Emit its value, then
try its next sibling for the next declaration. In the example we find
`count` last, so the candidate is absent and we restart to find `bytes`.
An empty record still emits `0` without reading a field.

Five additional source lines reduce binding comparisons for a hundred
fields in declaration order from 5,050 to 100. Reordered fields can still
take quadratic work. Three native generations agreed on C and headers.
The O2 rebuild passed 365 enum, 50 formatting, 11 Chapter 19 and 18 constant
checks. The comparison count is a calculation, not a timing result.

### When can we quote directly into the declaration?

Trace a static array containing `"A"` and `""`. In `src/emission/program.ly`,
`emission_static_value` must declare the bytes for `"A"` before declaring
an array of descriptors that refers to them. Build the outer initializer
in `data` while recursive calls append declarations to `backing`. The empty
string contributes `{NULL, 0, 0}` and no declaration.

A string has no child declarations. Keep its source token and use the
length of its decoded bytes for the array bound, not the length of the
escaped C spelling. For a nonempty string write the declaration prefix,
then call `emission_quote` directly on `backing`. Five extra lines avoid
building the quoted text in `data` and copying it into the declaration.

Three native generations agreed on C and headers. The O2 rebuild passed
365 enum, 50 formatting, 11 Chapter 19 and 18 constant checks. The array
above is a walkthrough, not a separate test or a timing measurement.

Compare `[]` with `[[]]` in a static initializer. After handling strings,
check `node.children.first` before writing braces into `data`. With no
children, leave the count at zero and emit the empty descriptor directly.
The outer array in `[[]]` has one child, so it still needs backing for one
descriptor. Testing for children before handling strings would mistake
`"A"` for an empty array. This saves building and discarding `{}` at the
cost of a first-link check for nonstring arrays. The three native generations
again agreed on C and headers and the same 444 checks passed.

### Change the default without losing the choice

In `src/main.ly`, start `class_layout` at `ClassLayout.Soa` and
`layout_seen` at false. The first answers “what should we generate?”
The second answers “did the caller already choose?” An explicit `--soa`
changes only the second answer. Reject a second flag, even the same one.
Use the same choice for the generated C and its header.

Try a program that actually allocates a class. For a native build put
`--aos` or `--soa` after the input. For `--emit-c` and `--emit-c-header`,
put the flag between the operation and the input. Compare the omitted
case with explicit SoA, then check that explicit AoS changes the storage
but not the program’s answer. A test that calls omission “AoS” and runs
`--soa` for its second case now exercises the same layout twice.

Distinguish the layout a compiler runs with from the layout it emits.
The old compiler still builds the first revised compiler as AoS by
default. That executable already emits SoA by default. Compare successive
revised emissions on identical inputs; compare the predecessor’s default
with explicit AoS, not with the changed default.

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

See [Multithreading in Lyric](../docs/multithreading.md) for a proposal to
separate shared storage from each worker’s private data.
