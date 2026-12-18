# Lyric

**Lyric is a systems programming language designed for humans and AI agents to write together.** It compiles to C, checks lifetimes without a tracing garbage collector, and lets you declare how objects fit together and who owns them.

The [compiler](src) is written in Lyric. The [book](book/README.md) teaches you how to build it. We used the compiler to build its successor, then did it again. Both generations produced **byte-for-byte identical C and headers**.

[Try Lyric](#try-lyric) · [Language guide](docs/lyric-cheat-sheet.md) · [How Lyric became self-hosting](book/chapter-35.md)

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
- **Experiment with memory layout.** Compile the same program with the default array of structures or use `--soa` for a structure of arrays. Measure which layout suits your workload without rewriting your classes.

We build the [codebook](book/README.md) alongside the compiler. The [specification](lyric-language-spec.md) describes what the language means. The book teaches the algorithms, the alternatives we tried, and how to check the result with [public graders](graders). For the larger experiment, start with [Bill’s preface](book/preface.md).

## Try Lyric

From the repository root, with the .NET 10 SDK, a C11 compiler, Python 3 and a POSIX shell, use the [Edition 1 C# compiler](edition-1/compiler) to build the current **Edition 2** compiler:

```sh
dotnet build edition-1/compiler/Lyric.csproj -c Release
LYRIC_BOOTSTRAP="$PWD/edition-1/compiler/bin/Release/net10.0/Lyric.dll" OPT=2 sh build.sh
```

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

On an Apple M5 Pro, the self-hosted compiler took **18.8% less time** to emit C for its own source than the Release C# bootstrap: 6.897 seconds versus 8.492 seconds at the median across six pairs. The bootstrap used `--fast` to skip final lifetime checking. The two compilers produced different amounts of C. The [measurement](book/chapter-35.md#time-the-complete-emission) includes startup and output, not C compilation or linking.

Lyric is under active development. Its [memory-safety design](book/chapter-00.md) assumes single-threaded execution and trusted relationship implementations. [Chapter 36](book/chapter-36.md) opens the next question: how should workers share data safely?

[Examples](examples) · [Standard library](stdlib) · [Vim support](editors/vim/README.md) · [Apache 2.0 license](LICENSE)
