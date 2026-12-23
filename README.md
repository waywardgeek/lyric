# Lyric

**Lyric is a systems programming language designed for humans and AI agents to write together.** It compiles to C, checks lifetimes without a tracing garbage collector, and lets you declare how objects fit together and who owns them.

The [compiler](src) is written in Lyric. The [book](book/README.md) teaches you how to build it. We used the compiler to build its successor, then did it again. Both generations produced **byte-for-byte identical C and headers**.

[Try Lyric](#try-lyric) · [Language guide](docs/lyric-cheat-sheet.md) · [How Lyric became self-hosting](book/chapter-35.md)

## One flag, 19.4% less time and 26.1% less peak memory

We built the Lyric compiler twice from the same source. At the benchmark revision, the default layout kept each object's fields together (array of structures, **AoS**). With `--soa`, each field gets its own array (structure of arrays, **SoA**).

Then we asked each compiler to compile itself on an Apple M5 Pro. **The slowest SoA run beat the fastest AoS run.** Both emitted byte-for-byte identical C.

| Compiler | Median wall time | Median peak RSS |
|---|---:|---:|
| Lyric SoA, O2 | 5.475 s | 243.0 MiB |
| Lyric AoS, O2 | 6.794 s | 328.9 MiB |
| C# Release, `--fast` | 8.588 s | 454.9 MiB |

**What happens on your program?** Give your AI coding agent the [Lyric cheat sheet](docs/lyric-cheat-sheet.md) and this prompt:

> Translate my program to Lyric and verify it against the original on representative inputs. Build the same Lyric source twice, once with `--aos` and once with `--soa` (the current default). Keep all other settings identical. Check that both builds give the right answers. Then alternate runs on the same inputs and report median wall time and peak resident memory for each layout.

Translate once, build twice. We'd love to see your results, whichever layout wins. Include your CPU, compiler revision, workload and input size so others can repeat the experiment.

<details>
<summary>All six rounds and how to repeat the layout comparison</summary>

Each cell gives seconds / peak resident memory in MiB. We discarded one warmup per compiler, then ran one process at a time in all six orders. These are separate measurements from the earlier two-compiler baseline below.

| Round | Order | AoS | SoA | C# |
|---:|---|---:|---:|---:|
| 1 | AoS → SoA → C# | 6.539 / 329.00 | 5.387 / 242.97 | 7.975 / 455.25 |
| 2 | AoS → C# → SoA | 6.740 / 328.89 | 5.437 / 243.03 | 8.611 / 457.02 |
| 3 | SoA → AoS → C# | 6.782 / 328.80 | 5.452 / 243.00 | 8.363 / 454.61 |
| 4 | SoA → C# → AoS | 6.855 / 328.92 | 5.498 / 242.95 | 8.836 / 454.77 |
| 5 | C# → AoS → SoA | 6.860 / 328.83 | 5.538 / 243.00 | 8.836 / 454.75 |
| 6 | C# → SoA → AoS | 6.805 / 328.81 | 5.580 / 242.95 | 8.565 / 455.00 |

Use [revision 287f8eb](https://github.com/waywardgeek/lyric/tree/287f8eb87661b11b6d76484d7befab16fa4a5c1e) and the [Chapter 35 native build](book/chapter-35.md#the-native-fixed-point). Use one self-hosted seed for both O2 builds. For SoA only, insert `--soa` after `--emit-c` and after `--emit-c-header`, before the source path. Link each build with its own matching header. Put both executables beside the same deployed library.

**Leave `--soa` off the timed commands.** We're changing how the compiler stores its own objects, not the layout it generates. From the revision root, with the executable paths in `AOS` and `SOA` and the Release DLL path in `DLL`, run these commands in the order shown for each round:

```sh
/usr/bin/time -l "$AOS" --emit-c "$PWD/src/main.ly" > aos.c
/usr/bin/time -l "$SOA" --emit-c "$PWD/src/main.ly" > soa.c
/usr/bin/time -l dotnet "$DLL" --emit-c --fast "$PWD/src/main.ly" > bootstrap.c
cmp aos.c soa.c
```

We measured wall time around each `/usr/bin/time -l` invocation, including startup and file output but excluding C compilation and linking. On macOS divide maximum resident set size in bytes by 1,048,576. Compare outputs outside the timer. Both Lyric builds check lifetimes. The .NET 10.0.14 bootstrap includes runtime and JIT costs but skips the final lifetime-effects pass. Only the two Lyric rows isolate the layout change.

</details>

## What does a node know about its graph?

Imagine a graph with a million nodes. You have one of those nodes in hand. How much work should it take to find its graph, remove it, and update the position of the node that fills the gap?

In Lyric, declare the relationship once:

```lyric
relation relations.ArrayList<Graph:nodes, Node:graph> owns
```

The graph knows its nodes. Each node knows its graph and its position. `graph.nodes.remove(b)` fills the gap with the last node, updates that node’s index, and clears `b`’s link to the graph. **Constant time, no search.** You can attach `b` again. Destroy the graph and Lyric destroys the nodes it still owns.

The [array list](stdlib/relations-array-list.ly) is itself written in Lyric. The library supplies the algorithm. The language lets one implementation contribute fields and methods to **both** classes and generates cleanup from the ownership declaration. If order matters more than indexed access, the [same library](book/chapter-31.md) offers a doubly linked list.

## Why we built Lyric

> **Lyric is our bet that we can do better than teaching increasingly powerful AI to work around yesterday’s language designs. We can evolve the language, the agent, and the model together—and preserve what we learn in books that build working systems.**
>
> — Bill Cox and Cadence

Consider what a programmer or a coding agent needs to know before changing `Graph`. Who updates the other end of a link? Can a call destroy a node I’m still using? Where do I look when the compiler says it might?

- **Make ownership visible.** Choose ordinary objects with explicit destruction or reference-counted value classes. A link back to a parent need not keep it alive.
- **Explain lifetime errors.** When a saved object may no longer be live, the compiler can show a possible path from an earlier call through implicit cleanup to destruction. That path can start dozens of lines before the rejected read.
- **Experiment with memory layout.** Compile the same program with the default structure of arrays (`--soa`) or use `--aos` for an array of structures. Measure which layout suits your workload without rewriting your classes.

We build the [codebook](book/README.md) alongside the compiler. The [specification](lyric-language-spec.md) describes what the language means. The book teaches the algorithms, the alternatives we tried, and how to check the result with [public graders](graders). For the larger experiment, start with [Bill’s preface](book/preface.md).

## Try Lyric

From the repository root, with GNU Make, a C11 compiler, Python 3 and a POSIX shell:

```sh
make
export LYRIC="$PWD/build/O2/lyric"
```

`make` and `make release` build the optimized compiler. `make debug` builds
`build/O0/lyric` instead. `make book` builds the book separately.

No installed Lyric compiler is required. Make first compiles the matched
`bootstrap/compiler.c` and `bootstrap/lyric_native.h` snapshot into a
private temporary compiler. That compiler translates the **current** Lyric
sources. The temporary build is removed without replacing the other build
configuration. To skip the first stage, supply a compatible native compiler
with its adjacent `stdlib/`: `make LYRIC_BOOTSTRAP=/absolute/path/to/lyric`.

**Upgrading a quoted-import seed?** It cannot read `import common`. In a
scratch copy of this revision, change only the compiler's own import lines
under `src/` back to the old spelling (`import "common"`, for example).
Keep the new parser and loader. Build that copy with the old executable and
its old adjacent library. The resulting compiler *accepts dotted names* and
needs the new adjacent library, including `import ryu` in `float/format.ly`.
Use that executable as `LYRIC_BOOTSTRAP` on the unmodified checkout. No
compatibility mode is needed in the language.

**Preparing an alternate seed.** Keep the compiler, library and sources
unchanged between commands. Use the pair only if both commands succeed:

```sh
mkdir -p build && mkdir build/seed &&
  /path/to/lyric --emit-c "$PWD/src/main.ly" > build/seed/compiler.c &&
  /path/to/lyric --emit-c-header "$PWD/src/main.ly" > build/seed/lyric_native.h
```

Use `make LYRIC_BOOTSTRAP="$PWD/build/seed"` to test that pair. Only the
matched files in `bootstrap/` are distribution inputs; keep ordinary build
products out of Git. Check generated diagnostic labels for local paths before
distributing a replacement pair.

Keep `build/O2/stdlib` beside the native executable. Save this [Chapter 31](book/chapter-31.md) example as `graph.ly`:

```lyric
alias std.relations as relations
class Graph { func Graph(self) {} }
class Node {
    value:i32
    func Node(self, graph:Graph, value:i32) {
        self.value = value
        graph.nodes.append(self)
    }
}
relation relations.ArrayList<Graph:nodes, Node:graph> owns
func main() {
    let graph = Graph()
    let a = Node(graph, 10)
    let b = Node(graph, 20)
    let c = Node(graph, 30)
    graph.nodes.remove(b)
    print(f"count={graph.nodes.get_length()}; last={graph.nodes.get_at(1u64).value}; index={c.graph.get_index()}\n")
    if b.graph.parent == null { print("removed child is detached\n") }
    graph.nodes.append(b)
    for node in graph.nodes() {
        print(f" {node.value}")
    }
    print("\n")
    graph.destroy()
}
```

```sh
build/O2/lyric graph.ly -o build/graph
./build/graph
```

Watch node `30` move into slot `1`. When we put node `20` back, it goes at the end:

```text
count=2; last=30; index=1
removed child is detached
 10 30 20
```

## Ask Lyric to compile itself

```sh
build/O2/lyric --emit-c "$PWD/src/main.ly" > build/O2/self.c
```

That gives you the C for the compiler with lifetime checking enabled. [Chapter 35](book/chapter-35.md) shows how to build the next generation and compare the outputs.

## Compiler baseline · [287f8eb](https://github.com/waywardgeek/lyric/tree/287f8eb87661b11b6d76484d7befab16fa4a5c1e)

**Lyric took 21.0% less time to compile its own source to C** than the Release C# bootstrap. It finished first in all six pairs, with lifetime checking on. The bootstrap ran with `--fast`, which skips its final lifetime-effects pass.

| Compiler | Source lines | Excluding generated Unicode tables | Median time to emit C |
| --- | ---: | ---: | ---: |
| Self-hosted Lyric, O2 | 33,238 | 27,075 | 6.777 s |
| C# bootstrap, Release `--fast` | 36,904 | 30,738 | 8.583 s |

The Lyric compiler has **32,829 lines of Lyric** in 73 files under `src/`, plus 409 lines of C in `src/native.c`. Even including that support code, it uses **9.9% fewer lines** than the 62 C# files under `edition-1/compiler/`. Counts include comments and blank lines, not standard libraries or build products. The second count omits `src/unicode/tables.ly` and `edition-1/compiler/Common/IdentifierRules.Data.cs` respectively.

<details>
<summary>How to repeat the benchmark and compare future versions</summary>

We used an Apple M5 Pro running macOS 27.0 and .NET 10.0.14. Use a self-hosted O2 compiler from [Chapter 35](book/chapter-35.md#the-native-fixed-point) and the historical C# bootstrap (build with `dotnet build edition-1/compiler/Lyric.csproj -c Release` at the benchmark revision), each with its own deployed library. From the repository root, set `LYRIC` to the self-hosted executable and run:

```sh
"$LYRIC" --emit-c "$PWD/src/main.ly" > build/native.c
dotnet edition-1/compiler/bin/Release/net10.0/Lyric.dll --emit-c --fast "$PWD/src/main.ly" > build/bootstrap.c
```

Discard one warmup per compiler. Time six pairs in fresh processes, alternating which compiler starts each pair, C# first in pair one. Measure wall time from process launch to exit, including startup, JIT and file output. Compare the two medians. Here are the times in seconds, in pair order:

| Compiler | 1 | 2 | 3 | 4 | 5 | 6 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Lyric | 6.696 | 6.867 | 6.745 | 6.761 | 6.792 | 6.847 |
| C# | 8.702 | 7.768 | 8.755 | 8.759 | 8.465 | 8.235 |

All 14 runs succeeded with empty stderr. All outputs passed `cc -std=c11 -fsyntax-only` outside the timer. Lyric reproduced the same 10.99 MB of C every time; C# produced about 23.34 MB. This measures the complete emission commands, not an individual compiler pass, C compilation, linking or the speed of the resulting programs.

</details>

Lyric is under active development. Its [memory-safety design](book/chapter-00.md) assumes single-threaded execution and trusted relationship implementations. [Chapter 36](book/chapter-36.md) opens the next question: how should workers share data safely?

[Examples](examples) · [Standard library](stdlib) · [Vim support](editors/vim/README.md) · [Apache 2.0 license](LICENSE)
