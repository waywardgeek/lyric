"""Build all reader formats from manuscript.md. Run in this directory."""
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET
from zipfile import ZipFile

import pymupdf as pdf
from navigation import navigate


def label(match):
    kind, _, *files = match[1].split()
    if kind in ('lyric', 'c', 'text'):
        name, = files
        caption = f'`{name}`'
    else:
        caption = {'output': '**Output**', 'reject': '**Expected diagnostic**'}[kind]
    return f'{caption}\n\n```{kind}'


def printed_pages(physical):
    # Contents and index point only into the Arabic-numbered body.
    front_count = physical['chapter-1'] - 1
    return {key: page - front_count for key, page in physical.items() if page > front_count}


def label_pages(book, front_count, cover=False):
    offset = int(cover)
    rules = [dict(startpage=0, prefix='Cover')] if cover else []
    rules.extend([dict(startpage=offset, style='r', firstpagenum=1),
                  dict(startpage=offset + front_count, style='D', firstpagenum=1)])
    book.set_page_labels(rules)


def render(tmp):
    source = Path('manuscript.md').read_text()
    text, count = re.subn(r'^```(.+)$', label, source, flags=re.M)
    text = re.sub(r'^Files for [a-z0-9-]+: ', '**Files:** ', text, flags=re.M)
    if count != 199:
        raise ValueError(f'Check listing inventory: {count}')
    command = ['pandoc', '-f', 'gfm+bracketed_spans', '--syntax-highlighting=none', '--wrap=none']
    epub = tmp / 'the-lyric-book.epub'
    # Pandoc supplies its own title page for EPUB.
    linked = navigate(text)
    body = linked[:linked.index('\n# ') + 1] + linked[linked.index('First Edition,') :]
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
    # The print document lives below build/, not beside the manuscript.
    (tmp / "figures").symlink_to(Path("figures").resolve(), target_is_directory=True)
    interior = tmp / 'the-lyric-book-interior.pdf'
    chrome = os.environ.get('BOOK_CHROME', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
    def print_pass(text):
        fragment = subprocess.check_output(command + ['-t', 'html5'], input=text, text=True)
        html.write_text('<!doctype html><meta charset="utf-8"><title>The Lyric Book</title>'
                        '<style>' + Path('book.css').read_text() + '</style>' + fragment)
        subprocess.run(['node', '../scripts/print-book.cjs', os.environ['BOOK_PLAYWRIGHT'],
                        chrome, html, interior], check=True)
        with pdf.open(interior) as proof:
            return {key: d['page'] + 1 for key, d in proof.resolve_names().items()}

    pages = print_pass(linked)
    numbered = navigate(text, printed_pages(pages))
    final = print_pass(numbered)
    if final.keys() != pages.keys():
        raise ValueError('PDF destinations changed during pagination')
    # Index entries may move. Only page numbers printed on paper must agree.
    if navigate(text, printed_pages(final)) != numbered:
        raise ValueError('Printed page references moved during pagination')
    titles = re.findall(r'^# (.+)$', source, re.M)
    starts = {final[f'chapter-{i}']: title for i, title in enumerate(titles) if i}
    if len(starts) != len(titles) - 1:
        raise ValueError('Chapter openers must have separate pages')
    with pdf.open(interior) as book:
        front_count = final['chapter-1'] - 1
        if front_count < 1 or front_count % 2:
            raise ValueError('Chapter 1 must start on a right-hand interior page')
        label_pages(book, front_count)
        title = None
        for page in book:
            if page.rect != pdf.Rect(0, 0, 432, 648) or not page.get_text('words')[1:]:
                raise ValueError(f'Check page {page.number + 1}: {page.rect}')
            if page.number == 0:  # Dedication counts as i but carries no folio.
                continue
            number = page.get_label()
            width = pdf.get_text_length(number, fontname='tiro', fontsize=10)
            page.insert_text(((432 - width) / 2, 624), number, fontsize=10, fontname='tiro')
            if page.number + 1 in starts:
                title = starts[page.number + 1].replace('—', '-')
            elif title:
                width = pdf.get_text_length(title, fontname='helv', fontsize=9)
                if width > 351 or min(w[1] for w in page.get_text('words')) < 40:
                    raise ValueError(f'Header collision on page {page.number + 1}')
                page.insert_text(((432 - width) / 2, 30), title, fontsize=9, fontname='helv')
        interior = tmp / 'headed.pdf'
        book.save(interior, deflate=True)
        print('Interior:', len(book), 'pages')
        # Insert rather than reprint: page numbers belong to the interior.
        front = book.new_page(pno=0, width=432, height=648)
        front.insert_image(front.rect, filename='cover.png')
        label_pages(book, front_count, cover=True)
        reading = tmp / 'the-lyric-book.pdf'
        book.save(reading, deflate=True)
    with pdf.open(reading) as book:
        images = book[0].get_image_info()
        if len(images) != 1 or pdf.Rect(images[0]['bbox']) != book[0].rect:
            raise ValueError('Cover must fill the 6 × 9 page without letterboxing')
        print('Reading PDF:', len(book), 'pages')
    interior = interior.replace(tmp / 'the-lyric-book-interior.pdf')
    for path in [epub, interior, reading]:
        path.replace(Path('build') / path.name)


if __name__ == '__main__':
    Path('build').mkdir(exist_ok=True)
    with TemporaryDirectory(dir='build') as temp:
        render(Path(temp).resolve())
