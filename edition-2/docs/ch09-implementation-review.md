# Chapter 9 implementation review

## Compiler performance at 3351a35

Compare the production path in the O2 development build (fast bootstrap,
**no bypass in the candidate**) with the original Release C# compiler
at 91de0ec using `--fast` to skip lifetime analysis. Neither uses `--unsafe`.
These are fresh CLI processes on Darwin 27 arm64, .NET SDK 10.0.403.
Measure wall time through exit with separate output files, not generated
program speed. For each size and operation, discard one pair, then take the
median of five pairs alternating which compiler goes first.

| Classes | Source bytes | Edition 2 check ms | C# check ms | Edition 2 emit C ms | C# emit C ms |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 34 | 2.46 | 432.84 | 2.72 | 548.35 |
| 128 | 62,734 | 12.56 | 526.74 | 25.08 | 892.84 |
| 256 | 126,094 | 24.72 | 628.55 | 48.67 | 1,523.18 |

Each group defines its own counted class, constructor, method, final hook
and exercise function. Store 7 in an array field. Put the object in an
array and copy that array. Add 5 through the copy and check 12 through the
original. Resize the original to zero and check 12 through the survivor.
The hook checks 12 and prints a dot. Main calls every exercise, then prints
`ok` and a newline. For each compiler and size, compile the first emission
with Apple Clang 21 at O0 and require exactly one dot per group followed by
`ok` and LF. Native work is outside the timing. The five measured emissions
were not separately executed. Edition 2 reproduced the first C byte for byte;
C# output varied, including declaration order.

At 256 classes Edition 2 checked 25.4 times and emitted C 31.3 times as fast.
The small program exaggerates the difference: startup, JIT and library work
matter. Even without classes C# wrote 1,192,744 bytes against 17,600. At 256
the first outputs were 5,666,385 and 2,667,181 bytes respectively. Adding
the second 128 groups cost 12.16 versus 101.81 ms checking and 23.59 versus
630.34 ms emitting, by differences of medians. This is a substantial win
beyond startup on many small classes, not a claim about peak memory, large
individual methods, other targets or inherent language performance.

Local evidence: `build/ch09-ir/perf01/` contains `smoke.ly`, `bench.py`,
compiler and source hashes in `bench.stdout`, and `series/raw.jsonl` with
commands and samples. All 88 subprocess statuses were zero with empty stderr.
The benchmark is separate from the fully checked bootstrap campaign.
