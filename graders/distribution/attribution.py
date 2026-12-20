"""Compare a local archive's notices with the corresponding source revision."""
from pathlib import Path
import sys
import tarfile

if len(sys.argv) != 3:
    sys.exit('usage: attribution.py ARCHIVE SOURCE_ROOT')
root = Path(sys.argv[2])
# Independent contract: a missing copy command must not also remove a check.
notices = (
    'LICENSE',
    'third_party/minicoro/LICENSE',
    'third_party/minicoro/README.md',
    'third_party/ryu/LICENSE',
    'third_party/ryu/LICENSE-APACHE',
    'third_party/ryu/PROVENANCE.md',
    'unicode/LICENSE.txt',
)
with tarfile.open(sys.argv[1], 'r:gz') as archive:
    members = archive.getmembers()
    for notice in notices:
        name = 'lyric/' + notice
        matches = [member for member in members if member.name == name]
        if len(matches) != 1 or not matches[0].isfile():
            sys.exit(f'Expected one regular file: {name}')
        with archive.extractfile(matches[0]) as stream:
            if stream.read() != (root / notice).read_bytes():
                sys.exit(f'Notice differs from source: {name}')
print(f'Attribution: {len(notices)} notices match the source')
