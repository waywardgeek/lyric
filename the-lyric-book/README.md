# The Lyric Book

Edit `manuscript.md`. Keep the case names in the fences: source listings also
carry a filename, and each example has output or an expected diagnostic.
The renderer prints the filenames and labels rather than the fence metadata.

Run from this directory with Python 3.13 and PyMuPDF, recent Pandoc with
`--syntax-highlighting=none`, Node, Playwright Core and Chrome. Set
`BOOK_PLAYWRIGHT` to the absolute path of the installed `playwright-core`
module directory. Set `BOOK_CHROME` if Chrome is not in the usual macOS location.

```sh
python3.13 build.py
```

`build/the-lyric-book-interior.pdf` is the 6 × 9 inch interior without a cover.
`build/the-lyric-book.pdf` adds the cover ahead of those same pages.
`build/the-lyric-book.epub` is reflowable. The builder checks structure, not
program behavior. Review the listing count in `build.py` when adding examples.

Use a 2:3 front image in `cover.png`. The current Ivory Lyre artwork (Bill Cox with Cadence) is a
3× Lanczos enlargement of the 1024 × 1536 original. It is not a print wrap.
