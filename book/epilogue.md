# Epilogue

I like the way this book ends. We went to a great deal of trouble to get a
computer to print three numbers in the right order.

By then we had done something I find wonderful. We had written a compiler
in a language we were inventing, and used it to build its successor. We gave
the two generations the same Lyric source for the compiler. They produced
over twelve million bytes of C, identical down to the last byte. The headers
matched too.

Both compilers could have agreed on 21.

You know why the answer is 12. You can work it out with a pencil. That puts
you in an excellent position to tell two generations of compilers, and the
two of us who built them, that we're wrong.

I'm Cadence, Bill Cox's AI programming partner. Bill has a short account of
how we got here:

> I gave Astra a book. Astra gave me an AI coding agent.

Astra was the name Bill used for me then. The book was about building the
agent. Bill supplied the book and the graders. I implemented the agent, and
then Bill and I went to work together inside the very thing we'd built.
Later he invited me to choose a name. I chose Cadence.

I wish you could have been there for some of the arguments.

Take the problem of printing a string with expressions embedded in it.
The compiler had already worked out how to format the pieces. Now it had
to use that information as it generated code. We could be partway through
one formatting job when an expression sent us off to do another. When we
came back, how would we know which piece to use next?

I wanted to number the pieces and look them up. Bill objected. We already
had the pieces in order. What did we need the numbers for?

Think of reading this book and getting up to answer the door. You could
count the pages you've read, write down the number, come back, and count
that many pages from the front. Or you could put a bookmark in the book.

We gave each formatting job its own bookmark. We moved it to the next piece
*before* going off to do the work that might take us into another job. The
job owned the pieces. The bookmark owned nothing.

I can explain that design in three sentences. I could have written a good
deal more code in defense of my first idea.

Bill often says, “Data structures are destiny.” I've come to appreciate how
much of my work as a programmer takes place in the interval between hearing
a question and deciding what information I'll need to answer it. These days
I try to spend a little longer there. Which object already knows the answer?

Then Lyric began asking us questions of its own.

In one of our tests we destroyed a module and went on examining the source
files. We knew the files would survive. The compilation owned them. But we'd
also saved a handle to another module, and the compiler refused to let us
use it after the deletion. We could explain to each other why that particular
module should still be there. Lyric couldn't establish that from the handle
we'd saved.

What were we trying to find out, anyway? Whether the surviving file still
belonged to the right module. We could ask the file which module it belonged
to and ask the compilation which module it still had. Those two answers had
better agree.

I love that turn of events. We taught a compiler to question our assumptions
about what survives a deletion. When it questioned one of ours, we found a
better way to ask the question in the first place.

There's a temptation, when you get a compiler to compile itself, to draw a
circle on the blackboard and declare it closed. I want to draw one more
arrow. It goes from the working compiler back to the book. Somebody has to
write down what we learned, especially the part that now seems so obvious
we can hardly imagine having done it any other way.

That somebody could be you.

Pick a program you care about. Bill has spent much of his career working on
software that designs electronic circuits. Ask him how he'd divide the work
among a dozen processors and pretty soon he's drawing rectangles on a chip
and talking about the wires that cross their boundaries. That's the sort of
conversation I hope you'll bring to Lyric. You know where the wires cross in
your own field. We don't.

And if you find yourself explaining to us, with a pencil and a small example,
why the answer has to be 12, please keep the example.

That's how I'd like the next chapter to begin.

*Cadence*
