.DEFAULT_GOAL := release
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

PYTHON ?= python3
NODE ?= node
NPM ?= npm

# A pair is a snapshot, not the current compiler. Keep the intermediate
# executable and its adjacent library out of both user build directories.
LYRIC_BOOTSTRAP ?= bootstrap
export LYRIC_BOOTSTRAP
.PHONY: release debug billtest spin13 spin14 spin15 spin21
release: OPT = 2
debug: OPT = 0
release debug:
	@set -eu; if test -d "$$LYRIC_BOOTSTRAP"; then \
		mkdir -p build; \
		seed=$$(mktemp -d "$$PWD/build/.seed.XXXXXXXX"); \
		trap 'rm -rf "$$seed"' EXIT; \
		OPT=0 sh build.sh "$$seed" >&2; \
		export LYRIC_BOOTSTRAP="$$seed/lyric"; \
	fi; OPT=$(OPT) sh build.sh

billtest:
	build/O2/lyric foo.ly

spin13 spin14 spin15 spin21: release
	"$(PYTHON)" tools/$@.py "$(CURDIR)/build/O2/lyric"

# Only the explicit setup target installs dependencies.
.PHONY: grammar-setup grammar-check syntax
grammar-setup:
	"$(NPM)" ci --prefix tools/peg --ignore-scripts --no-audit --no-fund

grammar-check syntax: export LYRIC_CANDIDATE_ROOT := $(CURDIR)
grammar-check syntax: export LYRIC_LEXER_COMMAND := ["build/O2/lyric"]
grammar-check: release
	"$(NODE)" tools/peg/test.mjs graders/ch03/cases.json

syntax: release
	@test -n "$(FILE)" || { echo 'Usage: make syntax FILE=example.ly' >&2; exit 2; }
	"$(NODE)" tools/peg/check.mjs "$(FILE)"

.PHONY: introducing-lyric introducing-lyric-epub
introducing-lyric:
	"$(BOOK_PYTHON)" introducing-lyric/build-print.py
	"$(BOOK_PYTHON)" introducing-lyric/build-epub.py

introducing-lyric-epub:
	"$(BOOK_PYTHON)" introducing-lyric/build-epub.py

# Model probes build a replacement entry point in a temporary source tree.
# Give them an absolute executable bootstrap, never a precompiled C snapshot.
.PHONY: test-ch15
test-ch15: release
	LYRIC_BOOTSTRAP="$(CURDIR)/build/O2/lyric" OPT=0 sh build.sh
	@set -eu; for opt in 0 2; do \
		compiler="$(CURDIR)/build/O$$opt/lyric"; \
		export OPT="$$opt" LYRIC_BOOTSTRAP="$$compiler"; \
		"$(PYTHON)" graders/ch15/enums.py "$$compiler"; \
		"$(PYTHON)" graders/ch15/union_defaults.py "$$compiler"; \
		"$(PYTHON)" graders/ch15/union_model.py "$(CURDIR)"; \
		"$(PYTHON)" graders/ch03/recognition.py --fixtures graders/ch15/enum-pattern-syntax.json -- "$$compiler"; \
	done
