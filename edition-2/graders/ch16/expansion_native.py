"""Judge native generator declaration and rollback observations."""
from scope_model import build_probe


def judge(output, work):
    pair = b'generator\nreference\nfresh\ndistinct-declarations\nlexical-producer\nscope-owners\nsite-links\natomic\nunchanged\n'
    expected = pair + b'rollback\nsibling\nretired\n' + pair + b'producer-scope\ncascade\nempty\n'
    expected += b'held-site\nsite-detached\ndraft-retired\nfrozen\nfrozen\nrechecked\n'
    if output != expected:
        raise RuntimeError(f'expected {expected!r}, got {output!r}')
    print(f'{len(expected.splitlines())} native expansion observations')


if __name__ == '__main__':
    build_probe('expansion_probe.ly', judge)
