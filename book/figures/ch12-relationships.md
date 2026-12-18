# Chapter 12 relationship guide

Read each arrow from the collection or slot to its member. Solid lines mean `owns`, dashed lines mean nonowning navigation, and the dotted line retains one counted syntax root. These are relationships **in the compiler**. Their generated teardown does not maintain links in the Chapter 12 programs it compiles.

## One application, two ways to reach it

[Application ownership](ch12-instances.svg) · [Participants](ch12-endpoints.svg)

- `SemanticAnalysis.applications` owns applications in registration order (`TailLinked`, reverse `analysis`). The interface symbol's `applications` also owns them, indexed by `ApplicationKey` (`HashIndex`, reverse `template`).
- `MultiClassInstantiation.endpoints` owns a `TailLinked` sequence of `ParticipantBinding` objects (reverse `application`). Position **is** list order. Each occurrence has an optional label. `SemanticSymbol.roles` links the concrete class to its occurrences (`LinkedList`, reverse `concrete`); it does not own them.
- The application caches a hash. For equality, compare the proposed class identity and label with each corresponding endpoint and require both sequences to end together. The lookup key is temporary. There is no second permanent argument array.

## Where a contributed field lives

[Material](ch12-material.svg) · [Contributor and alias](ch12-contributor.svg) · [Views](ch12-views.svg)

The application’s `syntax` retains the copied root (`OneToOne`, reverse `application`). Its children retain their own children. Original byte spans still identify the source. The application’s `aliases` owns the private annotation scope (`OneToOne`, reverse `application`). An endpoint’s `alias_symbol` navigates to its private name (reverse `bound_role`).

The application's `contributions` owns introduced symbols (`DoublyLinkedList`, reverse `application`). Each lookup scope also owns its symbols by name. A namespace symbol owns its member scope. The physical class scope lists its actual fields in `fields` (`ArrayList`, reverse `field_scope`), even when lookup goes through a label. This list does not own the symbols.

Three nonowning `LinkedList` relationships answer different questions:

- `contributed / contributor`: which role introduced this declaration?
- `declarations / participant_view`: which role describes the value or return type?
- `observations / participant_view`: which role does this checked expression carry?

For `P.first:C?`, the first answer is P. The stored value and the expression `self.first!` have view C, even if both names denote Graph.

## Retirement

[Type wrappers](ch12-nullable.svg) · [Earlier chapter](../chapter-11.md)

The permanent type's `wrappers / element` link serves arrays and nullable handles. Check the kind before following it. A permanent type identity is not a live class declaration.

During registration, destroy a failed candidate and inspect the surviving class, not the destroyed application. Its earlier namespace and physical fields must still be reachable; the failed candidate's entries must be gone. Once published, keep the analysis frozen. Retire the entire analysis after its last reader. Generated detachment removes the reciprocal links; no class finalizer needs to walk applications.
