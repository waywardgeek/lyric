# Lyric

Lyric is a self-hosting programming language. Edition 2 is the current
edition. The [book](book/README.md) walks through building the compiler in
Lyric, from the first source file to [self-hosting](book/chapter-35.md).

The compiler lives in [src](src), with its [standard library](stdlib),
[examples](examples) and [public graders](graders) alongside it.
[Edition 1](edition-1/README.md) contains the original book and the C#
compiler used to bootstrap a fresh checkout.

## Build from source

From the repository root, with the .NET 10 SDK, a C11 compiler, Python 3
and a POSIX shell available, run:

```sh
dotnet build edition-1/compiler/Lyric.csproj -c Release
LYRIC_BOOTSTRAP="$PWD/edition-1/compiler/bin/Release/net10.0/Lyric.dll" OPT=2 sh build.sh
build/O2/lyric --emit-c "$PWD/src/main.ly" > build/O2/self.c
```

The first command builds the seed. The second uses that seed to build the
native compiler and deploy its library. Keep `build/O2/stdlib` beside the
executable. The third asks the native compiler to check its own source and
emit C with lifetime checking enabled. That is one self-compilation step;
Chapter 35 explains how to compare successive generations.

See the [language guide](docs/lyric-cheat-sheet.md) for a quick reference.
The [Edition 2 restart notes](docs/edition-2-restart.md) describe the
historical layout, not the current build.
