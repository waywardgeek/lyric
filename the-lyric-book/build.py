"""Build all reader formats from manuscript.md. Run in this directory."""
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET
from zipfile import ZipFile

import pymupdf as pdf


def label(match):
    kind, _, *files = match[1].split()
    if kind in ('lyric', 'c'):
        name, = files
        caption = f'`{name}`'
    else:
        caption = {'output': '**Output**', 'reject': '**Expected diagnostic**'}[kind]
    return f'{caption}\n\n```{kind}'


def render(tmp):
    source = Path('manuscript.md').read_text()
    text, count = re.subn(r'^```(.+)$', label, source, flags=re.M)
    if count != 262:
        raise ValueError(f'Check listing inventory: {count}')
    command = ['pandoc', '-f', 'gfm', '--syntax-highlighting=none', '--wrap=none']
    epub = tmp / 'the-lyric-book.epub'
    # Pandoc supplies its own title page for EPUB.
    body = text[text.index('## Preface'):]
    subprocess.run(command + ['-t', 'epub3', '--css=book.css', '--epub-cover-image=cover.png',
                   '-M', 'title=The Lyric Book', '-M', 'author=Bill Cox with Cadence',
                   '-M', 'lang=en', '-o', epub], input=body, text=True, check=True)
    with ZipFile(epub) as z:
        if z.testzip() or not any(z.read(p) == Path('cover.png').read_bytes()
                                  for p in z.namelist() if p.endswith('.png')):
            raise ValueError('Damaged EPUB or missing original cover')
        pages = [ET.fromstring(z.read(p)) for p in z.namelist() if p.endswith('.xhtml')]
        listings = sum(len(page.findall('.//{*}pre')) for page in pages)
        if listings != count:
            raise ValueError(f'EPUB has {listings} blocks')
    print('EPUB blocks:', listings, flush=True)

    html = tmp / 'print.html'
    fragment = subprocess.check_output(command + ['-t', 'html5'], input=text, text=True)
    html.write_text('<!doctype html><meta charset="utf-8"><title>The Lyric Book</title>'
                    '<style>' + Path('book.css').read_text() + '</style>' + fragment)
    interior = tmp / 'the-lyric-book-interior.pdf'
    chrome = os.environ.get('BOOK_CHROME', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
    subprocess.run(['node', '../scripts/print-book.cjs', os.environ['BOOK_PLAYWRIGHT'],
                    chrome, html, interior], check=True)
    with pdf.open(interior) as book:
        for page in book:
            if page.rect != pdf.Rect(0, 0, 504, 720) or not page.get_text('words')[1:]:
                raise ValueError(f'Check page {page.number + 1}: {page.rect}')
        print('Interior:', len(book), 'pages')
        # Insert rather than reprint: page numbers belong to the interior.
        front = book.new_page(pno=0, width=504, height=720)
        front.insert_image(front.rect, filename='cover.png')
        reading = tmp / 'the-lyric-book.pdf'
        book.save(reading, deflate=True)
    with pdf.open(reading) as book:
        if not book[0].get_images():
            raise ValueError('Missing cover')
        print('Reading PDF:', len(book), 'pages')
    for path in [epub, interior, reading]:
        path.replace(Path('build') / path.name)


if __name__ == '__main__':
    Path('build').mkdir(exist_ok=True)
    with TemporaryDirectory(dir='build') as temp:
        render(Path(temp).resolve())
