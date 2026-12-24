# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Enrique Pérez Herrero
# Project-specific make settings and targets (the repo owns this file).
# The Makefile (managed by the template) includes it first, so any
# *_CMD set here replaces the default for KIND=r.

# The author's common checks (YAML, Markdown…) only report: CI does
# not run them.
LINT_STRICT := 0
# lintr, as in CI, and REUSE 3.3: every file with its licence
# (R is defined later, in the Makefile, hence the = and not :=)
# The package is loaded first, so that lintr knows its functions.
LINT_CMD = $(R) 'library(testthat); pkgload::load_all(quiet = TRUE); \
           l <- lintr::lint_package(); print(l); \
           quit(status = length(l) > 0)' && uvx reuse lint -q
