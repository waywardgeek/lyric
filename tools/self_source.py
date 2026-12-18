"""Run from edition-2 with a candidate path and a new JSON-lines receipt path."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys


def inventory():
    # Use the working bytes, including staged new sources, not the last commit.
    paths = subprocess.check_output(['git', 'ls-files', '-z', '--', 'src/*.ly'])
    return [Path(p.decode()) for p in paths.split(b'\0') if p]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(mode, source, log):
    command = [candidate, mode, str(source)]
    result = subprocess.run(command, capture_output=True, text=True)
    print(json.dumps(dict(command=command, status=result.returncode,
                          stdout=result.stdout, stderr=result.stderr)), file=log, flush=True)
    if result.returncode or result.stdout or result.stderr:
        print(mode, source, 'exit', result.returncode, result.stdout, result.stderr)
        return False
    return True


candidate, receipt = sys.argv[1:]
entry = Path('src/main.ly')
sources = inventory()
if entry not in sources:
    sys.exit('Missing compiler entry in tracked sources')
inputs = [Path(candidate), *sources]
hashes = [(str(path), digest(path)) for path in inputs]
with open(receipt, 'x') as log:
    print(json.dumps(dict(sha256=hashes)), file=log, flush=True)
    parsed = sum(run('--parse', source, log) for source in sources)
    print(f'{parsed}/{len(sources)} sources parsed')
    checked = run('--check', entry, log)
    print('Entry check:', 'passed' if checked else 'failed')
    if sources != inventory() or hashes != [(str(path), digest(path)) for path in inputs]:
        sys.exit('Inputs changed during the run')
sys.exit(0 if parsed == len(sources) and checked else 1)
