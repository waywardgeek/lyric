#!/usr/bin/env python3
"""Public Ch13 borrowed participant parameter IR contract.

Run from repository root with COMPILER [ARG ...]. Inspection only; no invalid
program is executed. Uses the public relationship fixture, never target source.
"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from relationships import CASES


def check_method(function, membership):
    """Check this fixture's straight-line transfers within each region."""
    nodes = function['nodes']
    by_id = {n['id']: n for n in nodes}
    child, = [n['id'] for n in nodes if n['kind'] == 'Local' and n['symbol'] == 'child']
    events = [(n['kind'], n['operands']) for n in nodes
              if n['kind'] in ('MembershipRetain', 'MembershipRelease')]
    assert events == ([(membership, [child])] if membership else [])
    saved = None
    if not membership:
        saved, = [n['id'] for n in nodes if n['kind'] == 'Local' and n['symbol'] == 'saved']
        slot, = [n['id'] for n in nodes if n['kind'] == 'Borrow' and n['symbol'] == 'slot']
        # A missing or detached replacement must not pass vacuously.
        regions = [n for n in nodes if n['kind'] == 'Region']
        assert sorted(n['role'] for n in regions) == ['Body', 'Else', 'Then'], 'missing or duplicate helper region'
        body = by_id[function['body']]
        assert body['role'] == 'Body'
        branch, = [by_id[i] for i in body['children'] if by_id[i]['kind'] == 'If']
        assert branch['children'] == [n['id'] for role in ('Then', 'Else')
                                      for n in regions if n['role'] == role], 'detached branch'
    unwraps = []
    for region in nodes:
        if region['kind'] != 'Region':
            continue
        # A temporary count follows its handle through a move. Cleanup of
        # the emptied source is harmless but cannot discharge the destination.
        owners = {}
        emptied = set()
        actions = []
        live_at_drop = set()
        for index in region['children']:
            node = by_id[index]
            kind = node['kind']
            args = node['operands']
            if kind == 'Ref':
                owners[index] = index
            elif kind == 'Move':
                source, = args
                owners[index] = owners.pop(source)
                emptied.add(source)
            elif kind in ('WrapNullable', 'UnwrapNullable'):
                source, = args
                if source in owners:
                    owners[index] = owners.pop(source)
                if kind == 'UnwrapNullable':
                    origin = owners.get(index, source)
                    assert by_id[origin]['kind'] in ('Ref', 'Load')
                    unwraps.append(by_id[origin]['operands'][0])
            elif kind == 'Store':
                target, value = args
                if target == saved:
                    acquisition = owners.pop(value)
                    assert by_id[acquisition]['operands'] == [child]
                    if region['role'] == 'Then':
                        assert acquisition in live_at_drop, 'replacement acquired too late'
                    actions.append('store')
                else:
                    assert by_id[target]['kind'] == 'SelectField'
            elif kind == 'Unref':
                source, = args
                if source == saved:
                    live_at_drop = set(owners.values())
                    actions.append('drop')
                elif source in owners:
                    del owners[source]
                elif source not in emptied:
                    assert by_id[source]['kind'] == 'NullHandle'
        assert not owners, (function['name'], 'unreleased temporaries', owners)
        if not membership:
            expected = {'Body': ['store', 'drop'], 'Then': ['drop', 'store'], 'Else': []}
            assert actions == expected[region['role']]
    if not membership:
        assert sorted(unwraps) == sorted([saved, slot])


def main():
    compiler = sys.argv[1:]
    if not compiler:
        raise SystemExit("supply compiler command")
    cases = [case for case in CASES if case[0] == "refs-counted-membership-lifetime"]
    assert len(cases) == 1
    with tempfile.TemporaryDirectory(prefix="lyric-participant-ir-") as directory:
        source = Path(directory) / "case.ly"
        source.write_text(cases[0][1].replace(
            "        first: C?",
            "        private func same_child(self, child: C?, var slot: C?)->bool { var saved: C? = child; if true { saved = child }; return slot! == saved! }\n        first: C?",
            1))
        result = subprocess.run(compiler + ["--inspect-ir", str(source)],
                                capture_output=True, timeout=30)
        if result.returncode != 0 or result.stderr:
            print("FAIL inspection", result.stderr.decode())
            return 1
        functions = json.loads(result.stdout)["functions"]
        helpers = [function for function in functions if function["name"] == "same_child"]
        assert len(helpers) == 1
        # Library relationships may contribute identically named methods.
        # The injected helper identifies this fixture's parent independently.
        owner = helpers[0]["ownerClass"]
        assert type(owner) is int
        methods = [function for function in functions if function["ownerClass"] == owner]
        removes = [function for function in methods if function["name"] == "remove"]
        assert len(removes) == 1
        append, = [f for f in methods if f['name'] == 'append']
        check_method(append, 'MembershipRetain')
        check_method(removes[0], 'MembershipRelease')
        check_method(helpers[0], None)
        print('PASS membership and counted participant storage (2/2)')
        return 0


if __name__ == "__main__":
    sys.exit(main())
