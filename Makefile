EMACS ?= emacs
BATCH = $(EMACS) -Q --batch -L lisp -L test

LISP = $(wildcard lisp/*.el)
TESTS = $(wildcard test/*-test.el)

.PHONY: all compile test clean

all: compile test

# Byte-compile with warnings as errors, then remove the .elc files so
# Emacs never loads a stale one.
compile:
	$(BATCH) --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile $(LISP)
	rm -f lisp/*.elc

test:
	$(BATCH) $(addprefix -l ,$(TESTS)) -f ert-run-tests-batch-and-exit

clean:
	rm -f lisp/*.elc test/*.elc
