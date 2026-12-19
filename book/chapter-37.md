# Chapter 37 — Calls and construction

## Introduction

Suppose `mark` prints its argument and returns it. The function `pair` puts
`x` in the tens column and `y` in the ones column. Predict all three lines:

```lyric
println(pair(y: mark(2), x: mark(1)))
```

The first two lines are `2` and `1`. The third is `12`. Sort the expressions
before you evaluate them and the first two lines come out backwards. Deliver
the two answers in the order you got them and the last line says `21`.

## TL;DR

A label tells you **where the answer goes**, not when to compute it. Bind
names, evaluate written inputs once from left to right, fill holes in
declaration order, then deliver the completed inputs in parameter order.
Use the same rule for struct fields. Keep the difference in ownership:
a function can borrow a caller's array; a struct must own its field.

## Two names, two scopes

In `f(y: x)`, whose names are `y` and `x`? The author of `f` chose `y`.
The caller chose `x`. If you attach the parameter binding to `x`, you lose
what the caller asked you to read. Give the label its own syntax node.

In the postfix parser, look ahead for an identifier followed by a colon
without consuming either token on a miss. Do this in the call list, not in
the expression parser. Otherwise `[x: 3]` might acquire a label too, and a
colon in a formatting expression already has a job. Anchor `NamedArgument`
at the identifier, give it the ordinary argument as its one child, and end
its span after that child. Keep positional children unwrapped. Once this
list has a label, reject a positional input at its first token. A nested
list starts over: `f(y: g(1, z: 2), x: 3)` is legal syntax.

Resolve the callable before binding its inputs. A method call supplies its
receiver before any written argument. A class call gets its result type from
the class but its parameters from the explicit constructor. Reserve the
receiver slot for the allocation. Never let a label fill it. Use the same
receiver test as the positional path: spelling a free parameter `self`
doesn't turn it into an implicit receiver.

Look up each label in the function's scope. Check that the symbol belongs to
this function's parameter list and is an explicit input. A local or a type
variable can have a perfectly good name and still be the wrong destination.
Bind the label, not the child. A symbol's newest use tells you whether this
call has already named it. Check the enclosing call by identity, not spelling.
Walk the positional prefix against the formals to catch `f(1, x: 2)` when
`x` is first. Every remaining required formal needs a label from this call.

Finish that work **before** checking any child expressions. In
`pair(y: pair(y: 4, x: 3), x: 5)` both calls use the very same formal
symbols. The inner call can put its own labels at the heads of their use
lists. Each outer label still knows its destination, but the reverse walk
no longer tells you which call you were checking.

## A default belongs to the declaration

Suppose Common declares `show(self, const title: [u8] = "from Common")`.
The display module supplies the body. Its parameter is `const title: [u8]`,
without the initializer. Even an identical initializer would give us two
places to maintain the same promise. Reject a second one before replacing
any parameter symbols. Check the complete signature, including names, modes
and receiver status. A caller should never have to read the body to find
out how to call the method.

Keep the annotation as the first child of the parameter. For `const`, wrap
the type, not the initializer. The optional second child is the expression.
Reject `=` on a `var` parameter: an omitted expression cannot supply a
writable slot in the caller. Check the expression in declaration scope,
not among sibling parameters, caller locals or a partially initialized
`self`. Do this even if every caller supplies an override.

Omitting a parameter must not hide a call to user code. Use the constant
data rules from [Chapter 24](chapter-24.md), allowing `null` as the entire
default of a nullable class handle. Check nested data too. A call that
returns a struct is still a call. A struct construction can supply data,
but it must specify **every** field: even one omitted field could invoke
an initializer. Follow a named constant's existing binding; let the constant
dependency walk check cycles. Constant eligibility does not give a fresh
literal permanent storage.

The active parameter tells you the destination and access mode. Walk the
original declaration alongside the active parameters to find the defaults.
This distinction matters after `semantic_bind_body` installs the body's
parameter symbols. It matters again for a generator, where each loop has
its own copy of those symbols.

## Infer types from what was written

Consider `pick<T>(count: i32 = 3, value: T)`. The old inference code rejected
`pick(value: true)` for having one argument instead of two. Yet the one
written argument tells us exactly what `T` is. Reject excess inputs up
front, but leave omissions to the concrete signature.

Acquire the written values in order. Look up a label in the template scope
without installing a permanent use there. Advance along the written list,
not from the formal the label selected. Only after nested calls have finished
may you use the template's type variables to match the argument shapes.
Collect the inferred types in binder order and clear the temporary bindings,
even on a conflict. Install the lasting label bindings on the specialization.

Now try `choose<T>(value: T = 0)`. `choose(42)` infers `i32`, and
`choose<i64>()` checks the zero against `i64`. Reject `choose()` because
nothing determines `T`. Changing a default must not change the inferred type
of a call. The grader checks for an inference explanation: the old argument
count error had the same diagnostic number.

## Deliver the answers, not the expressions

Give `total` two parameters, `n: i32 = -1` and `p: Point = Point(1, y: 2)`.
It returns `n + p.x + p.y`. Trace `total(p: Point(3, 4))`:

| Step | Operands, from the front |
| --- | --- |
| Evaluate the written argument | `Point(3, 4)` |
| Evaluate the missing default | `Point(3, 4)`, `-1` |
| Deliver to `n`, `p` | `-1`, `Point(3, 4)` |

The answer is `6`. The last **written** operand isn't the last **evaluated**
operand. Remember how many defaults you appended. Step back over them before
matching the labels from the end. Leave the receiver and positional prefix
alone. Walk the remaining formals forward, taking the next appended default
for each hole. With no written arguments, `total()` reaches the same path
and returns `2`. Don't finish the call just because it has no first argument.

In `src/ir/lowering.ly`, `schedule_input` keeps the wrapper for navigation
but evaluates its child. Select the destination before deciding whether to
evaluate a value or take an address. In `store(slot: items[mark(1)], value:
mark(9))`, select the slot once, then evaluate the value. If that second
expression grows `items`, reject the stale selection before producing C.
Recomputing the index would repeat a side effect and select different storage.

`ir_finish_inputs` compares the operand and parameter counts. A receiver
contributes one to each. For omissions, `schedule_defaults` briefly marks
named destinations, walks the declaration backwards and pushes tasks for the
holes. Clear the marks before any task runs. The stack evaluates defaults
forwards. Save the actual caller source, read the defaults in the declaring
file, then restore the saved source. The caller might be inside a generator.

Each operand slot belongs to its call. Removing it would destroy it. Instead,
`ir_arrange_arguments` saves every displaced definition before redirecting
any slot. Otherwise a swap could overwrite the only path to the second answer.
Save the address occurrence as well: two inputs can share a definition but
select it at different sites. Link the definition to its destination through
`supplied_fields` and keep the occurrence in `saved_argument_origin`. Clear
both on every path. A failed redirect stops further writes, not the cleanup
walk. The lifetime checker and the C emitter now see the same formal order.

An argument can be optional in the source. No operand is optional in the
completed call. In `src/ir/operations.ly`, walk the operands and formals
side by side. Check each type and require a fixed `Address` for a borrow,
not a `Place` that would select storage at use time. Require a `Value` for
a value input. Both lists must end together. If `total()` reaches this
check with no operands, the compiler forgot two defaults.

The paired walk makes one visit per formal. For ten formals, restarting at
the first formal to find each successive one takes 55 visits. Neither walk
can detect a swap of two `i32` values in `pair`. That's why the opening
example checks the answer as well as the order of the prints.

Keep computed inputs alive in the caller. Secure a borrowed result that needs
an owner before unwinding those temporaries in reverse order. A generator
uses the same default scheduler but initializes a fresh local in the loop's
expansion instead of appending an operand. Advance the written cursor before
choosing the named destination. Stop at the last written argument, even when
more formals remain. `digits()` has no first written input at all.

## A struct takes the values

Give `Point` two fields, `x` and `y`, each initialized to zero. Now
`Point()`, `Point(3, 4)`, `Point(3, y: 4)`, `Point(y: 4, x: 3)` and
`Point(y: 4)` need no handwritten constructor. The fields already supply
names, types, order and defaults. Resolve the callee, not merely the result
type: a function returning a `Point` still takes its own parameters.

Route a struct call and a brace literal through `semantic_construct_record`.
A positional expression keeps its caller binding. Its destination is the field
at that position in the member scope's dense field list. A label selects a
field by name. Reject a field whose index falls inside the supplied positional
prefix. Check duplicates and omissions before checking nested expressions.
Use `ir_struct_field` for both conversion and final placement so they cannot
disagree about the destination.

Unlike parameter defaults, field initializers can do work. Give three fields
initializers `mark(1)`, `mark(2)` and `mark(3)`. Override just the middle
one with `mark(8)`. Listen for `8`, `1`, `3`. The missing `2` is as important
as the order: we never ran the initializer for a supplied field.

What if a later input propagates an error? The caller must still be able to
clean up the earlier inputs. `ir_arrange_fields` saves definitions and
`ir_fill_defaults` emits a `CallInitializer` for each hole in field order.
Redirect the slots into physical order before moving anything. Only then does
`ir_complete_aggregate` transfer owned contents from the holders and register
the completed aggregate for cleanup. Moving the first input when you see it
would leave a failed construction with neither that holder nor a complete
struct to clean up.

A class is different. Its constructor can attach a new object to an owning
parent. An implicit field constructor would let the caller bypass that work.
Require an explicit constructor even for an empty class. The reserved first
operand refers to a detached `NewObject` operation. `ir_finish_operation`
completes the allocation after the inputs succeed, appends the constructor
call and returns the allocated object, not the constructor's unit result.

## Exercises

1. Keep the compiler buildable by its predecessor. Implement the syntax first,
   including the parameter annotation and the optional initializer as siblings.
   Compare the nested call tree before implementing binding.
2. Implement explicit labels, including writable arguments. Trace a nested call
   to the same function. Which occurrence supplies the address after a swap?
3. Route struct calls through record construction. Check the middle-field override
   twice. Explain why the initializer for the overridden field never runs.
4. Add declaration-owned constant defaults. Exercise a separate implementation,
   a generator with no written inputs and a generic call with a named hole.
   Explain why the default cannot determine an unknown type.

From the repository root, with Python 3, a supported C toolchain and the
rebuilt native compiler beside its `stdlib/`, run both retained checks:

```sh
python3 graders/ch37/arguments.py "$PWD/build/O2/lyric"
python3 graders/ch37/binding.py "$PWD/build/O2/lyric"
```

Substitute the absolute path to your compiler if built elsewhere. Both scripts
must exit zero. The first compares three parsed JSON trees and four syntax
rejections. The second requires silent successful compilation and exact client
stdout bytes with empty stderr and exit zero. Its 14 negative cases require
exit 1, no C on stdout and one stderr diagnostic with the expected file, line,
column, code and byte offset. Syntax rejections likewise require empty stdout
and a located diagnostic. See the scripts for the permitted message text.
Keep earlier retained checks and repeat the [self-hosting comparison](chapter-35.md)
for both C and headers. Matching generations alone cannot detect a consistently
reversed pair of arguments.

## Take it for a Spin

From the same directory, run this in a POSIX shell. It compiles a local example
and removes the temporary source and executable when the subshell exits.

```sh
(
    set -eu
    d=$(mktemp -d)
    trap 'rm -rf "$d"' EXIT
    cat >"$d/spin.ly" <<'LY'
func mark(n: i32) -> i32 {
    println(n)
    return n
}
func pair(x: i32, y: i32) -> i32 {
    return 10 * x + y
}
func main() {
    println(pair(y: mark(2), x: mark(1)))
}
LY
    "$PWD/build/O2/lyric" "$d/spin.ly" -o "$d/spin"
    "$d/spin"
)
```

Expect three lines:

```text
2
1
12
```

The first two tell you when the expressions ran. The last tells you where
their answers went.
