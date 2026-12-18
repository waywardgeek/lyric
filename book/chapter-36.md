# Chapter 36 — Upgrading Lyric

The first compiler that understands a new Lyric feature has to be written
without it. Otherwise, what will compile that compiler?

Start with the [self-hosted compiler](chapter-35.md) and its library. Use
that version of Lyric to implement the feature. Build the new compiler and
try the feature in a small client. Show both a use that works and a mistake
that the compiler should catch. Only then use the feature in the compiler
itself. Keep the intermediate compiler: it is the one that can read the
revised source. Rebuild and compare successive native emissions again.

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
