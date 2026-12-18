"""Read the native loading graph; share discovery.py's four comparisons."""
from pathlib import Path
import sys
from discovery import scenarios

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe, run


def judge(command, work):
    root = work.resolve() / 'program'

    def relative(path):
        return str(Path(path).relative_to(root))

    def observe(path):
        lines = iter(run(command + [str(path)], work, 180).decode().splitlines())
        status = next(lines)
        location = next(lines)
        diagnostic = None
        error = None
        if status == 'R4':
            error = 'LYC004'
        elif status != 'R0':
            diagnostic = dict(path=relative(location), code=f'LYC{int(status[1:]):03d}')
        sources, modules = [], []
        for line in lines:
            value = relative(line[1:])
            if line.startswith('M'):
                modules.append(value)
            elif line.startswith('S'):
                sources.append(dict(path=value, module=relative(next(lines)), imports=[]))
            elif line.startswith('I'):
                sources[-1]['imports'].append(value)
            else:
                raise AssertionError(line)
        for source in sources:
            source['imports'].sort()
        sources.sort(key=lambda source: source['path'])
        return dict(diagnostic=diagnostic, error=error,
                    graph=dict(modules=sorted(modules), sources=sources))

    scenarios(root, observe, 'LYC004')


if __name__ == '__main__':
    opt = build_probe('../ch17/discovery_probe.ly', judge, interactive=True)
    print(f'O{opt}: native discovery passed')
