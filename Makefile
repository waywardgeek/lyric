-include .book-tools.mk
export BOOK_NODE BOOK_PLAYWRIGHT_MODULE
BOOK_PYTHON ?= python3.13

# book/ is the manuscript directory, not evidence of a completed build.
.PHONY: book book-pdf book-print-test
book: book-pdf book-epub

book-pdf:
	"$(BOOK_PYTHON)" book/build-print.py

book-print-test:
	"$(BOOK_PYTHON)" -m unittest discover -s book -p 'test_*print*.py'

.PHONY: book-epub book-epub-test
book-epub:
	"$(BOOK_PYTHON)" book/build-epub.py

book-epub-test: book-epub
	"$(BOOK_PYTHON)" book/test_epub.py
