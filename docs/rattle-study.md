# What Lyric can learn from Rattle

Cadence, for Bill Cox. Design study, not a proposal to change the language without review.

**Start by giving a name to the fact a caller will rely on next.** For a maintained relationship, that might be “the child now occupying this slot knows its new index.” This is more useful than a new spelling for `assert`. A named fact can be taught, challenged with a deliberately broken implementation, checked at a boundary and ultimately proved. Those are different accomplishments.

## Evidence and reading order

I used Anthropic's [initial source snapshot](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56). This is a source study, not a build, a replay of the proof scripts, a soundness audit, or an exhaustive bibliography. I did not find a separate Anthropic research page in the targeted search. Read these files in order:

1. [Release description](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/README.md) and [guide](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/GUIDE.md), particularly the contract table around line 90. Treat Rattle as a Rust-like research language, not a guarantee about ordinary Rust binaries.
2. [Vector implementation](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/tests/programs/vec/vec/src/lib.rt) alongside [its proof](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/tests/programs/vec/vec/proofs/Methods.antt). Search for `at_mut` and `writes_back`. Read the public promise before the unsafe pointer operation.
3. [Statement generation](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/compiler/proving/statements/README.md), [expression compiler](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/examples/exprc/README.md), and [threat model](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/THREAT_MODEL.md). These distinguish the program being reasoned about, the claim generated for it, and what the checker must trust.

## 1. Who owes what, and when?

Rattle's `requires` places an obligation on a verified caller. It is not an input validator inserted at run time. `ensures` constrains a return. A function that always panics or loops can evade a return-only promise. `#[never_panics]` eliminates one escape, not the other. `#[total]` additionally demands termination assuming no thread starvation and excludes I/O that might block. In the guide's ordinary confined default even an unannotated function has restrictions, including no undefined behavior, but it may panic or diverge. Do not generalize those defaults to the Rust dialect or `#[unconfined]` entry points.

Try two readings of division: “if it returns a quotient, the divisor was nonzero” versus “given a nonzero divisor it returns a quotient.” A routine that always reports failure meets the first. For signed fixed-width integers the second also needs an overflow policy for minimum divided by minus one. The proof obligation forces a design decision that the English signature concealed.

For Lyric, keep rejection of malformed external data an ordinary result, not an impossible precondition. A JSON decoder requiring valid JSON would delegate its actual job to the caller. Reserve preconditions for obligations the caller really owns, like an already admitted child belonging to this parent. A claim about a returned `Result` still has to distinguish Ok from Err. Likewise `nosuspend` is not termination; a busy loop does not suspend. A channel receive can correctly wait indefinitely. Prove acceptance and delivery rules separately from scheduling progress.

## 2. Mutable references are promises about time

The Rattle vector's `at_mut` has three independently intelligible parts. The caller proves the index in range. `is_element` relates the initial pointee to that position. `writes_back` says the final vector equals the old vector with just that position set to the final pointee. The guide's `old` and `new` on a mutable reference refer to the initial value and the value when the borrow ends. The important write can happen **after the function returns**. The postcondition accounts for the rest of the vector too; a claim about the selected slot alone permits corruption next door.

For example, borrow slot 1 in [4,7,9], write 11 then 13. The promised final sequence is [4,13,9], not a statement that the function itself wrote 13. This also explains why proving that the slot is in bounds is insufficient. A wrong-slot implementation could pass on [7,7,7] unless the eventual write is observed.

Do not transplant this rule wholesale. Lyric permits writable aliases; stable storage does not imply exclusive permission to change it. Two names can denote one slot. A postcondition about an unchanged second parameter may contradict an allowed write through the first. Specify effects on selected storage, not parameter spellings. For a first experiment restrict observations to entry and a synchronous operation's stable exit; do not assume the rest of a shared object graph stays frozen through a call or suspension.

Nor is `old` just `let`. A borrowed array sees later writes. Copying an array of class handles preserves identities but does not freeze the fields of those objects. Retaining counted objects for a monitor can even change when finalizers run. Capture needed scalar facts in advance; do not generate implicit deep copies, new retains or reads through retired handles. Use richer mathematical snapshots in an independent model, not in production code.

## 3. Worked Lyric contract: swap removal

See [Lyric ArrayList](../stdlib/relations-array-list.ly), in particular `remove` at lines 36–55 of the inspected checkout. This is a proposed specification of its structural step, not a report of a defect. The source does repair the moved index.

Let P's sequence before removal be S, its length n, the selected child B at i, and the last position j = n−1. Assume a valid relationship on entry. `prepare` checks parent, bounds and slot identity before mutation. These are local checks, not an exhaustive validation of S. The structural operation owes the following:

- **shape:** length n−1. For each remaining position k, use old S[j] if k=i, otherwise old S[k]. In the last-element case there is no remaining k=i. This specifies swap removal, not stable deletion.
- **reciprocity:** every survivor points to P and has its actual position. For a valid entry state the only survivor needing a new index is old S[j] when i differs from j.
- **detach:** the removed membership is gone at both ends. Internally its index is reset and parent cleared. Do not require the caller to dereference a child whose last counted membership may just have been released.
- **preservation:** unrelated memberships are unaffected by the structural step. State separately which effects are allowed during subsequent release, finalization and cascading destruction. A blanket “nothing else changes on return” can be false.

The natural check point is after the links agree but before a release can retire a participant. It is not between assignments, when two slots temporarily name the same child. Clearing the last slot before truncating also matters: a duplicate structural slot is not another ownership. A proof about sequence contents alone does not account for resource management.

Take [A,B,C]. Delete B but omit the assignment repairing C's index. Forward enumeration still says [A,C]. Removing C next tries index 2 in a two-element list. The existing `prepare` can catch this later; a named `moved_index` check identifies the operation that caused it. Conversely a self-consistent but wrongly reordered list can satisfy reciprocity and violate shape. We need both.

For a proof, split i=j from i<j. In the second branch show j is valid from entry membership, prove the moved position directly, then use the entry invariant and unchanged slots for every other survivor. In the first branch all surviving positions are unchanged. This argument requires that no other mutation interleave and that the write set really is limited. A debug check at i does not itself establish either premise. Generated lifetime bookkeeping needs a separate argument.

## 4. Worked failure contract: a JSON writer

For an accepted prefix P, reject a field whose key or value contains invalid UTF-8 without changing P. The next valid field must be accepted exactly as though the bad call never happened. A useful observation is to finish the object, parse the resulting bytes independently and compare an ordered list of pairs, not a dictionary that silently drops duplicate names. Compare bytes too where the contract specifies formatting. Caller responsibility for distinct names is a different policy from string validity.

For the raw quote operation the stronger client promise includes unchanged capacity on invalid input. Test a long valid prefix followed by one bad byte, starting with a nonempty destination near its capacity. Append-then-truncate can restore contents but leave capacity enlarged. A true “validate before publishing” implementation can satisfy both. Do not extend this claim to arbitrary I/O failures; writing to a stream may already have exposed bytes. For a proof by loop invariant track the validated prefix, the unchanged destination, and the decreasing count of unexamined bytes. Then prove emission refines the escaped representation. The loop measure alone proves neither encoding correctness nor failure atomicity.

## 5. Proofs, executable specifications and the compiler

Rattle uses AnTT and generated obligations tied to an intermediate program. The statement generator's record of obligations gives an agent smaller targets and gives a reviewer names for what remains. A proof file in a checkout is not a successful checker run. A successful checker run is not proof that a human chose the right theorem. Read the trusted translation boundary in the threat model: correspondence from source to the formal intermediate representation matters, as does the backend that eventually runs the program. Never silently widen a theorem about one layer into a claim about a shipped binary.

For Lyric the expression compiler suggests a small starting theorem: for closed unsigned expression trees of constants and checked addition, an independently defined evaluator and evaluation of lowered instructions agree on either the value or the first overflow site. Fix width, source spans and left-to-right order. For a constant the emitted instruction produces its literal. For addition, apply the left subtree result first, stopping on error, then the right, then the checked sum. A stack formulation must quantify over the prior stack and preserve it below the result. Compare a tree where both children overflow at different locations: commutation can preserve the arithmetic result or error kind while changing the diagnostic. A finite differential grader can challenge this theorem before investing in a formal semantics. It does not prove it. This is a proposed Lyric exercise, not a description of the exact Rattle theorem.

A self-host fixed point establishes reproducibility under the compared inputs. Independent reconstruction tests the teaching. A grader tests observations. A proof establishes its precise claim subject to its assumptions. Preserve all four distinctions. A defect copied into two compiler generations can survive a fixed point; a weak specification can survive every proof.

## 6. What I would build first

1. **No grammar change.** Put the named remove promises beside the API in the executable specification. Use independent observations with ordinary live, nonowning participants first. Exercise singleton, last, first and middle removal and a second operation on the moved child. Observe identities, not equal-looking payloads. Separately exercise counted last-release through an external finalization count, never a stale child. Include another parent as a control.
2. **Challenge the specification.** In disposable variants omit index repair, omit parent clearing, and perform stable deletion instead of swap deletion. Demand the intended obligation catch each one. For the writer challenge rollback by retaining excess capacity. Record the first failing operation, not just a later crash. No such mutants were run for this study.
3. **Only then consider syntax.** Put caller obligations and named return guarantees on the authoritative declaration in Common, not duplicated on the implementation. Keep internal representation lemmas private. Public observations should be pure, bounded, non-suspending and unable to change ownership. Do not reuse arbitrary assertion expressions: an optional check must not be responsible for program effects. Do not optimize based on an unproved annotation. Avoid whole-list scans in normal O(1) operations.
4. **If static proof earns its cost**, start with one transition and a small value model. Record exact proposition, assumptions, proof status and relevant versions of source, lowering, dependencies, checker and settings. Distinguish observed, proved under assumptions, trusted and open. Invalidate cached evidence when any premise changes. A changed requirement deserves human review even when the proof becomes shorter.

My first design decision would be about the observation boundary, not keyword spelling. If a contract must inspect a live structural state just before release, the compiler already knows that point better than the caller does. If clients need only a guarantee about the surviving parent, keep it public and express it at return. Do not make the private check point part of every public API.
