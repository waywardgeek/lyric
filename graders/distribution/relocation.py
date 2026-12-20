"""Check a trusted local tarball; this executes its compiler."""
from pathlib import Path
import subprocess
import sys
import tempfile

archive = Path(sys.argv[1]).resolve(strict=True)
# Unchanged input and expected output from graders/ch38/completion.py.
source = '''func third() {
    println("third")
}

func first() {
    println("first")
    spawn third()
}

func second() {
    println("second")
}

func main() {
    spawn first()
    spawn second()
    println("main")
}
'''
expected = b'main\nfirst\nsecond\nthird\n'
with tempfile.TemporaryDirectory(dir='/private/tmp', prefix='Lyric test ') as tmp:
    root = Path(tmp)
    client = root / 'client'
    client.mkdir()
    home = root / 'home'
    home.mkdir()
    env = dict(PATH='/usr/bin:/bin:/usr/sbin:/sbin', HOME=str(home), TMPDIR=str(client))
    subprocess.run(['/usr/bin/tar', '-xzf', archive, '-C', root], check=True, timeout=30)
    compiler = root / 'lyric' / 'lyric'
    path = client / 'completion.ly'
    path.write_text(source, encoding='utf-8')
    program = client / 'completion'
    command = [compiler, path, '-o', program]
    build = subprocess.run(command, cwd=client, env=env, capture_output=True, timeout=30)
    if build.returncode or build.stderr or not program.is_file():
        sys.exit(f'Expected successful compilation, got {build}')
    run = subprocess.run([program], cwd=client, env=env, capture_output=True, timeout=10)
    if run.returncode or run.stderr or run.stdout != expected:
        sys.exit(f'Expected {expected!r}, got {run}')
    print('Relocated: nested FIFO completion passed')
    # Remove the prior output so a stale binary cannot mask failure.
    program.unlink()
    (compiler.parent / 'stdlib').rename(root / 'withheld')
    result = subprocess.run(command, cwd=client, env=env, capture_output=True, timeout=30)
    expected = b'error LYC007: Standard library directory is missing beside the compiler.\n'
    if result.returncode != 1 or result.stdout or result.stderr != expected or program.exists():
        sys.exit(f'Expected LYC007 and no executable, got {result}')
    print('Missing library: exact LYC007, exit 1, no executable')
