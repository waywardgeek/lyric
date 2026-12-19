-include .book-tools.mk
BOOK_PYTHON ?= python3.13

# book/ is the manuscript directory, not evidence of a completed build.
.PHONY: book book-pdf book-print-test
book: book-pdf

book-pdf:
	"$(BOOK_PYTHON)" book/build-print.py

book-print-test:
	"$(BOOK_PYTHON)" -m unittest discover -s book -p 'test_*print*.py'
