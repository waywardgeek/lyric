"""Incremental Make builds. Direct build.sh probes always run uncached."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

BUILD = Path('build')
RELEASE = BUILD / 'O2'


def fingerprint(*paths):
    # Include names: adding or deleting a module can change discovery.
    digest = hashlib.sha256()
    for name in paths:
        root = Path(name)
        for path in sorted(root.rglob('*')) if root.is_dir() else [root]:
            if path.is_dir():
                continue
            digest.update(os.fsencode(path) + b'\0')
            digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def inputs():
    cc = os.environ.get('CC') or 'cc'
    return dict(root=str(Path.cwd()), cc=[cc, shutil.which(cc)],
                sdk=os.getenv('SDKROOT'), target=os.getenv('MACOSX_DEPLOYMENT_TARGET'),
                recipe=fingerprint('Makefile', 'build.sh', 'tools/build_compiler.py',
                                   'tools/deploy_ryu.py', 'bootstrap', 'stdlib', 'third_party'),
                source=fingerprint('src'))


def products(out):
    if not os.access(out / 'lyric', os.X_OK):
        raise FileNotFoundError(out / 'lyric')
    return fingerprint(out / 'lyric', out / 'compiler.c', out / 'lyric_native.h', out / 'stdlib')


def verified_inputs(out):
    try:
        record = json.loads((out / '.inputs.json').read_text())
        if record['products'] == products(out):
            return record['inputs']
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return None


def run(opt, boot, out):
    env = dict(os.environ, OPT=opt, LYRIC_BOOTSTRAP=str(boot), LYRIC_PROGRESS='1')
    subprocess.run(['sh', 'build.sh', str(out.absolute())], env=env, check=True,
                   stdout=sys.stderr if out.name.startswith('.seed.') else sys.stdout)


def build(opt):
    out = BUILD / ('O' + opt)
    explicit = os.getenv('LYRIC_BOOTSTRAP')
    if explicit == '':
        sys.exit('LYRIC_BOOTSTRAP must not be empty')
    current = inputs() if not explicit else None
    previous = verified_inputs(out) if not explicit else None
    if current and current == previous:
        print(f'{out}/lyric is up to date', file=sys.stderr)
        print((out / 'lyric').absolute())
        return

    # Only compiler sources may differ. A new library needs a fresh translator
    # deployed beside that library, not a compiler using yesterday's library.
    boot = Path(explicit or 'bootstrap')
    if not explicit:
        release = previous if out == RELEASE else verified_inputs(RELEASE)
        if release and dict(release, source=current['source']) == current:
            boot = RELEASE / 'lyric'
    start = time.monotonic()
    if boot.is_dir():
        print(f'Building optimized seed from {boot}', file=sys.stderr)
        with tempfile.TemporaryDirectory(dir=BUILD, prefix='.seed.') as directory:
            seed = Path(directory)
            run('2', boot, seed)
            run(opt, seed / 'lyric', out)
    else:
        print(f'Using bootstrap {boot}', file=sys.stderr)
        run(opt, boot, out)

    stamp = out / '.inputs.json'
    if explicit:
        stamp.unlink(missing_ok=True)
    else:
        if inputs() != current:
            sys.exit('Inputs changed during build; run make again')
        temp = stamp.with_suffix('.tmp')
        temp.write_text(json.dumps(dict(inputs=current, products=products(out))))
        temp.replace(stamp)
    print(f'Built {out}/lyric in {time.monotonic() - start:.1f}s', file=sys.stderr)


if __name__ == '__main__':
    BUILD.mkdir(exist_ok=True)
    with (BUILD / '.compiler.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            build(sys.argv[1])
        except subprocess.CalledProcessError as error:
            sys.exit(error.returncode)
