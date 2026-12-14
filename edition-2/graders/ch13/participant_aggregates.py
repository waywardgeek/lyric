#!/usr/bin/env python3
"""An ordinary container owns each counted participant occurrence."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from relationships import CASES as RELATIONSHIP_CASES
from tuples import main

BASE = next(source for name, source, expected in RELATIONSHIP_CASES
            if name == 'refs-counted-membership-lifetime')


def helper(body):
    source = BASE.replace('        first: C?',
                          '        pub func remove_saved(self) {\n' + body +
                          '\n        }\n        first: C?', 1)
    return source.replace('graph.nodes.remove(graph.nodes.first!)',
                          'graph.nodes.remove_saved()')


# Dropping the role view explicitly creates an ordinary owner. An aggregate of
# those owners must retain its contents; removal must not invalidate that owner.
OWNER_CONTROLS = [
    ('concrete-owning-tuple-in-relationship', helper('''
        let owned:Node=self.first!
        let saved=(owned, owned)
        self.remove(saved.0)
        print("after")'''), b'liveafterNdone'),
    ('concrete-owning-array-in-relationship', helper('''
        let owned:Node=self.first!
        var saved:[Node]=[]
        saved.push(owned)
        self.remove(saved[0])
        print("after")'''), b'liveafterNdone'),
]

# Application reads acquire ordinary ownership even when a field carries a role
# view for lookup. Removing membership must not destroy an independently held child.
for name, literal, selection in (
        ('application-owning-tuple', '(graph.nodes.first!,)', 'saved.0'),
        ('application-owning-array', '[graph.nodes.first!]', 'saved[0]')):
    source = BASE.replace('graph.nodes.remove(graph.nodes.first!)',
                          'if true { let saved=' + literal +
                          '; graph.nodes.remove(' + selection + '); print("held") }')
    OWNER_CONTROLS.append((name, source, b'liveheldNdone'))


# Ordinary containers retain each counted element, even when its source was a
# borrowed relationship link. Removal cannot finalize the retained child early.
CASES = [
    ("owning-tuple-removal-timing", helper('''
        let saved=(self.first!, self.first!)
        self.remove(saved.0)
        print("after")'''), b"liveafterNdone"),
    ("owning-array-removal-timing", helper('''
        let saved=[self.first!, self.first!]
        self.remove(saved[0])
        print("after")'''), b"liveafterNdone"),
    ("owning-annotated-tuple-removal-timing", helper('''
        let saved:(C,C)=(self.first!, self.first!)
        self.remove(saved.0)
        print("after")'''), b"liveafterNdone"),
    ("owning-nested-tuple-removal-timing", helper('''
        let saved=((self.first!, 1), true)
        self.remove(saved.0.0)
        print("after")'''), b"liveafterNdone"),
    ("owning-array-push", helper('''
        var saved:[C]=[]
        saved.push(self.first!)
        self.remove(saved[0])
        print("after")'''), b"liveafterNdone"),
    ("owning-array-element-store", helper('''
        var saved:[C?]=[null]
        saved[0]=self.first
        self.remove(saved[0]!)
        print("after")'''), b"liveafterNdone"),
    ("owning-tuple-element-store", helper('''
        var saved:(C?,i32)=(null,1)
        saved.0=self.first
        self.remove(saved.0!)
        print("after")'''), b"liveafterNdone"),
    ("owning-mixed-source-array", helper('''
        let owned:Node=self.first!
        let saved=[self.first!, owned]
        self.remove(saved[0])
        print("after")'''), b"liveafterNdone"),
    ("owning-array-copy", helper('''
        var original=[self.first!]
        let copied=copy original
        original=[]
        self.remove(copied[0])
        print("after")'''), b"liveafterNdone"),
    ("owning-tuple-copy", helper('''
        var original:(C?,i32)=(self.first,1)
        let copied=copy original
        original=(null,2)
        self.remove(copied.0!)
        print("after")'''), b"liveafterNdone"),
    # Explicit concrete destinations still have to acquire the borrowed source.
    ("participant-array-push", helper('''
        var saved:[Node]=[]
        saved.push(self.first!)
        self.remove(saved[0])
        print("after")'''), b"liveafterNdone"),
    ("participant-array-element-store", helper('''
        var saved:[Node?]=[null]
        saved[0]=self.first
        self.remove(saved[0]!)
        print("after")'''), b"liveafterNdone"),
    ("participant-tuple-element-store", helper('''
        var saved:(Node?,i32)=(null,1)
        saved.0=self.first
        self.remove(saved.0!)
        print("after")'''), b"liveafterNdone"),
    *OWNER_CONTROLS,
]

# Aggregate helper signatures use ordinary ownership, unlike scalar participant
# helper parameters. Returning the value transfers its owned elements normally.
for name, annotation, literal, selection in (
        ("owning-array-helper-roundtrip", "[C]", "[self.first!]", "saved[0]"),
        ("owning-tuple-helper-roundtrip", "(C,C)",
         "(self.first!,self.first!)", "saved.0")):
    source = helper(f'''
        let saved=self.roundtrip({literal})
        self.remove({selection})
        print("after")''')
    source = source.replace("        first: C?",
        f"        func roundtrip(self, values:{annotation})->{annotation} {{ return copy values }}\n"
        + "        first: C?", 1)
    CASES.append((name, source, b"liveafterNdone"))

# Class fields containing class-handle arrays remain an older unsupported storage
# form (ordinary and contributed alike). Preserve its explicit compile rejection;
# local/container ownership support is not evidence of field-storage support.
field_source = helper('''
        self.held=[self.first!]
        self.remove(self.held[0])
        print("after")''')
field_source = field_source.replace("        first: C?",
                                   "        held:[C]\n        first: C?", 1)

# The temporary aggregate restriction must not be the diagnostic hiding an
# unrelated element-type error. This is compile-only, not a lifetime experiment.
NEGATIVE_CASES = [
    ("class-handle-array-field-still-unsupported", field_source, "LYC306"),
    ("participant-tuple-wrong-element-type", helper('''
        let saved:(C,i32)=(self.first!, true)
        self.remove(saved.0)'''), "LYC304"),
]

if __name__ == "__main__":
    options = []
    while len(sys.argv) > 1 and sys.argv[1] in ("--soa", "--runtime-debug"):
        option = sys.argv.pop(1)
        options.append("--debug" if option == "--runtime-debug" else option)
    sys.exit(main(CASES, NEGATIVE_CASES, "participant-aggregates",
                  emission_options=tuple(options)))
