"""Deploy the retained Lyric Ryu in Edition 2 borrowing syntax."""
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
        if sha256(path.read_bytes()).hexdigest() != '122d16e051c12006227c22e5e4395fd42bdc5db9779bfec4ed23350821206853':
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


def deploy(target):
    base = Path(__file__).resolve().parents[2] / 'third_party/ryu'
    target.mkdir(exist_ok=True)
    sources = sorted((base / 'src').glob('*.ly'))
    if not sources or any(not (base / 'src' / path.name).is_file()
                          for path in target.glob('*.ly')):
        raise ValueError('Missing Ryu sources or stale deployment')
    for source in sources:
        path = target / source.name
        shutil.copyfile(source, path)
        migrate(path)


if __name__ == '__main__':
    target = Path(sys.argv[1])
    deploy(target)
    license_file = Path(__file__).resolve().parents[2] / 'third_party/ryu/LICENSE-APACHE'
    shutil.copyfile(license_file, target / license_file.name)
