"""Stage the supplied Ryu sources and graders for a native Edition 2 compiler."""
from hashlib import sha256
from pathlib import Path
import re
import shutil
import sys


def migrate(path):
    text = path.read_text()
    text = re.sub(r'(output|used): ref ', r'var \1: ', text)
    text = text.replace('= const ref ', '= ')
    text = re.sub(r'([(,] *)ref ', r'\1', text)
    if path.name == 'fixed_text.ly':
        # These stores rely on the cursor staying fixed between selection and
        # assignment. Review that property again if the supplied writer changes.
        if sha256(path.read_bytes()).hexdigest() != 'e80c2a1fae479d0f54ba2db0612dca575db9f3b3fad5594ea434acae1bde798c':
            raise ValueError('Review the new fixed_text.ly byte stores')
        text = text.replace('let byte = ref output[cursor]', 'let byte = output[cursor]')
        text = text.replace('byte += 1', 'output[cursor] = byte + 1')
        text = text.replace('byte = ascii_zero', 'output[cursor] = ascii_zero')
        aliases = re.findall(r'(?m)^( +let (\w+) = ref (output\[.*?\])\n)', text)
        for line, name, target in aliases:
            before, _, after = text.partition(line)
            after, count = re.subn(r'(?m)^( +)' + name + ' = ', r'\1' + target + ' = ', after, count=1)
            if not count:
                raise ValueError(line)
            text = before + after
    if re.search(r'\bref\b', text):
        raise ValueError(f'Unreviewed reference in {path}')
    path.write_text(text)


def main(root):
    base = Path(__file__).resolve().parents[3] / 'third_party/ryu'
    root.mkdir()
    for name in ('src', 'graders'):
        shutil.copytree(base / name, root / name, ignore=shutil.ignore_patterns('__pycache__'))
    for path in (root / 'src').glob('*.ly'):
        migrate(path)
    client = root / 'graders/precision_vectors.py'
    text = client.read_text()
    old = '= const ref inputs[cursor]'
    if text.count(old) != 1:
        raise ValueError(client)
    client.write_text(text.replace(old, '= inputs[cursor]'))
    shutil.copyfile(Path(__file__).with_name('native_environment.py'),
                    root / 'graders/candidate_environment.py')


if __name__ == '__main__':
    main(Path(sys.argv[1]))
