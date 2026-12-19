"""Retained: python3 graders/ch38/completion.py /path/to/lyric"""
from pathlib import Path
import subprocess
import sys
import tempfile

# Main finishes first. The first child adds work behind the second child.
# Taking a snapshot of the runnable queue at main's return loses the third.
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
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory).resolve() / 'completion.ly'
    path.write_text(source, encoding='utf-8')
    program = path.with_suffix('')
    build = subprocess.run([sys.argv[1], str(path), '-o', str(program)],
                           capture_output=True, timeout=30)
    if build.returncode or build.stderr or not program.is_file():
        sys.exit(f'Expected successful compilation, got {build}')
    result = subprocess.run([str(program)], capture_output=True, timeout=10)
    if result.returncode or result.stderr or result.stdout != expected:
        sys.exit(f'Expected {expected!r}, no stderr, exit 0; got {result}')
print('Chapter 38: worker completed nested FIFO work after main returned')
