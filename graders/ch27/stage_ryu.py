"""Stage the supplied Ryu sources and graders for a native Edition 2 compiler."""
from pathlib import Path
import ast
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
from deploy_ryu import deploy


def main(root):
    base = Path(__file__).resolve().parents[2] / 'third_party/ryu'
    root.mkdir()
    deploy(root / 'src')
    shutil.copytree(base / 'graders', root / 'graders', ignore=shutil.ignore_patterns('__pycache__'))
    # The port's runner uses absence of --soa to request AoS. Lyric now
    # defaults to SoA, so make that choice explicit in each staged client.
    graders = root / 'graders'
    runner = ast.parse((graders / 'run_all.py').read_text())
    suites, = [ast.literal_eval(node.value) for node in runner.body
               if isinstance(node, ast.Assign) and any(
                   isinstance(target, ast.Name) and target.id == 'SUITES'
                   for target in node.targets)]
    patterns = (
        ("if args.soa:\n            command.append('--soa')",
         "command.append('--soa' if args.soa else '--aos')"),
        ("(['--soa'] if args.soa else [])", "['--soa' if args.soa else '--aos']"),
    )
    for suite in suites:
        client = graders / (suite + '.py')
        text = client.read_text()
        if sum(text.count(old) for old, _ in patterns) != 1:
            raise ValueError(f'Expected one layout choice in {client}')
        for old, new in patterns:
            text = text.replace(old, new)
        client.write_text(text)
    # These input rows are aggregate borrows, not copies. Stage timing clients
    # before the numerical campaign: its receipt pins the entire grader tree.
    for name in ('precision_vectors.py', 'benchmark_core.py', 'benchmark_text.py'):
        client = root / 'graders' / name
        text = client.read_text()
        old = '= const ref inputs['
        if text.count(old) != 1:
            raise ValueError(client)
        client.write_text(text.replace(old, '= inputs['))
    # Keep the replacement and hash fixture intact. A malformed candidate
    # must be invisible without demand and diagnosed by name with demand.
    probe = root / 'graders/environment.py'
    text = probe.read_text()
    first = text.index('        client.write_text(')
    last = text.index("    print('PASS candidate", first)
    probe.write_text(text[:first] + r'''        def check(program):
            client.write_text('package main\n' + program + '\n')
            return subprocess.run(
                [args.dotnet, str(staged), '--check', str(client)],
                capture_output=True, text=True, timeout=120)

        for program in ('func main() {}',
                        'func main() { let x = 1.5f32 + 2.0f32; println(42); println("std.ryu"); }'):
            result = check(program)
            assert result.returncode == 0 and not result.stdout and not result.stderr, result
        for program in ('func main() { println(0.1f32); }',
                        'func main() { println([(1, 0.1f64)]); }',
                        'alias std.ryu as ryu\nfunc main() { println(ryu.shortest_f32(0.1f32)); }',
                        'func main() { println(std.ryu.shortest_f32(0.1f32)); }'):
            result = check(program)
            assert result.returncode == 1 and not result.stdout, result
            assert 'candidate_marker.ly' in result.stderr and 'LYC' in result.stderr, result
''' + text[last:])
    shutil.copyfile(Path(__file__).with_name('native_environment.py'),
                    root / 'graders/candidate_environment.py')


if __name__ == '__main__':
    main(Path(sys.argv[1]))
