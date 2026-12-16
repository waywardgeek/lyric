"""Stage an independently supplied std.ryu without changing an installation.

Only invocation setup lives here. Numerical oracles stay in their graders.
The compiler and other standard-library sources come from the selected build;
the replacement Ryu package comes exclusively from the candidate supplied by the caller.
"""
from pathlib import Path
import shutil
import hashlib


def stage_candidate(root: Path, compiler: Path, candidate: Path) -> Path:
    compiler = Path(compiler).resolve(strict=True)
    candidate = Path(candidate).resolve(strict=True)
    installed = compiler.parent / 'stdlib'
    if not installed.is_dir():
        raise ValueError(f'compiler standard library is missing: {installed}')
    destination = root / 'compiler-runtime'
    destination.mkdir()
    shutil.copy2(compiler, destination / compiler.name)
    if (installed / 'ryu').is_dir():
        def exclude_bundle(directory, names):
            return ['ryu'] if Path(directory) == installed else []
        shutil.copytree(installed, destination / 'stdlib', ignore=exclude_bundle)
        shutil.copytree(candidate, destination / 'stdlib/ryu')
        return destination / compiler.name
    # Chapter 28 has no bundled directory or import yet.
    shutil.copytree(installed, destination / 'stdlib')
    for source in sorted(candidate.glob('*.ly')):
        path = destination / 'stdlib' / ('ryu-' + source.name)
        if path.exists():
            raise ValueError(path)
        shutil.copy2(source, path)
    return destination / compiler.name


def compiler_environment_hashes(compiler: Path) -> dict[str, str]:
    """Fingerprint staging inputs, excluding the separately hashed candidate.

    Copy and hash the non-replaced library, including native companions.
    """
    compiler = Path(compiler).resolve(strict=True)
    root = compiler.parent
    installed = root / 'stdlib'
    if not installed.is_dir():
        raise ValueError(f'compiler standard library is missing: {installed}')
    files = [compiler]
    files.extend(path for path in installed.rglob('*')
                 if path.is_file() and installed / 'ryu' not in path.parents)
    return {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in sorted(files)}
