# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Enrique Pérez Herrero
# Managed by the project template - do not edit. Project settings and
# extra targets go in project.mk; update with `copier update --trust`.

KIND := r
SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help
.PHONY: help setup format lint test check docs pdf build clean release
.PHONY: version

# project.mk may set any *_CMD below (empty = "not applicable") and add targets
-include project.mk

# Common checks of every kind (lint_repo.sh: Makefile, shell, YAML, JSON,
# HTML, Markdown). Its path comes from ~/.config/lint-repo.mk on this
# computer (LINT_REPO := …); without it they do not apply. In project.mk:
# LINT_COMMON_CMD := (empty) to skip them, LINT_STRICT := 0 to report
# without failing.
# The same file may set AUDIT_CMD: a repository audit that `make lint`
# runs last and that only warns.
-include $(HOME)/.config/lint-repo.mk
LINT_STRICT ?= 1
export LINT_STRICT
LINT_COMMON_CMD ?= $(if $(wildcard $(LINT_REPO)),bash "$(LINT_REPO)")

# Prettier for JSON, JavaScript and CSS, with the 79 columns of
# CON-COD-001 (FMT-JSO-001); a repo with its own pinned Prettier sets
# PRETTIER = npx --no-install prettier --print-width 79 in project.mk.
PRETTIER    ?= prettier --print-width 79

ifeq ($(KIND),python)
SETUP_CMD   ?= uv sync
FORMAT_CMD  ?= uv run ruff format . && uv run ruff check --fix .
LINT_CMD    ?= uv run ruff format --check . && uv run ruff check .
TEST_CMD    ?= uv run pytest -q
BUILD_CMD   ?= uv build
CLEAN_CMD   ?= rm -rf dist build .pytest_cache .ruff_cache && \
               find . -name __pycache__ -prune -not -path './.venv/*' \
               -exec rm -rf {} +
VERSION_CMD ?= uv version $(VERSION)
SHOW_VERSION_CMD ?= sed -n '/^version *= */{s///;s/"//g;p;q}' pyproject.toml
endif
ifeq ($(KIND),r)
R := Rscript -e
SETUP_CMD   ?= $(R) 'if (file.exists("renv.lock")) renv::restore() else \
               remotes::install_deps(dependencies = TRUE)'
FORMAT_CMD  ?= $(R) 'styler::style_pkg()'
LINT_CMD    ?= $(R) 'l <- lintr::lint_package(); print(l); \
               quit(status = length(l) > 0)'
TEST_CMD    ?= $(R) 'devtools::test(stop_on_failure = TRUE)'
CHECK_CMD   ?= $(R) 'devtools::check(args = "--as-cran", \
               error_on = "warning")'
# docs/references.bib is the only bibliography (CON-RLG-001-R006): the
# vignettes and Rdpack read generated copies, which are not edited by hand.
DOCS_CMD    ?= bib=docs/references.bib; \
               if [ -f $$bib ] && [ -d vignettes ]; then \
                 cp $$bib vignettes/references.bib; fi; \
               if [ -f $$bib ] && grep -q Rdpack DESCRIPTION; then \
                 cp $$bib inst/REFERENCES.bib; fi; \
               $(R) 'devtools::document()'
BUILD_CMD   ?= $(R) 'devtools::build()'
# The vignettes and articles as PDF, in pdf/: local copies, out of git
# and of the package. Installs the package first, so
# the PDFs show the current code.
PDF_CMD     ?= $(R) 'devtools::install(quick = TRUE, quiet = TRUE, \
               upgrade = FALSE)' && \
               $(R) 'for (f in Sys.glob(c("vignettes/*.Rmd", \
               "vignettes/articles/*.Rmd"))) rmarkdown::render(f, \
               rmarkdown::pdf_document(latex_engine = "xelatex"), \
               output_dir = "pdf", envir = new.env(), quiet = TRUE)' && \
               rm -f vignettes/*.tex vignettes/articles/*.tex && ls pdf
CLEAN_CMD   ?= rm -rf *.Rcheck ..Rcheck *.tar.gz
VERSION_CMD ?= $(R) 'desc::desc_set_version("$(VERSION)")'
SHOW_VERSION_CMD ?= sed -n 's/^Version: *//p' DESCRIPTION
endif
ifeq ($(KIND),quarto)
# cabecera de los .qmd (QUARTO)
LINT_CMD    ?= python3 scripts/cabecera_qmd.py
DOCS_CMD    ?= quarto render
BUILD_CMD   ?= quarto render
CLEAN_CMD   ?= rm -rf _book _site .quarto
endif
ifeq ($(KIND),latex)
MAIN        ?= main.tex
LINT_CMD    ?= chktex -q $(MAIN)
BUILD_CMD   ?= latexmk -pdf -interaction=nonstopmode $(MAIN)
CLEAN_CMD   ?= latexmk -C $(MAIN)
endif

ifeq ($(KIND),extension)
# Chromium extension (Manifest V3): third-party libraries come from
# project.mk (VENDOR_CMD, e.g. curl + sha256sum into assets/vendor),
# tests with node --test, the package is a zip in dist/
WEB_FILES   ?= $(wildcard src/*.js tests/*.mjs assets/css/*.css)
SETUP_CMD   ?= $(VENDOR_CMD)
# without files, Prettier would wait for standard input: skip it
FORMAT_CMD  ?= $(if $(WEB_FILES),$(PRETTIER) --write $(WEB_FILES))
LINT_CMD    ?= for f in $(filter %.js %.mjs,$(WEB_FILES)); do \
               node --check "$$f"; done && \
               $(if $(WEB_FILES),$(PRETTIER) --check $(WEB_FILES) &&) \
               python3 -c "import json; json.load(open('manifest.json'))"
TEST_CMD    ?= $(VENDOR_CMD) && node --test 'tests/**/*.test.?(c|m)js'
ZIP         ?= dist/$(notdir $(CURDIR)).zip
BUILD_CMD   ?= $(VENDOR_CMD) && mkdir -p dist && rm -f $(ZIP) && \
               zip -qr $(ZIP) manifest.json src assets LICENSE && \
               echo "$(ZIP)"
CLEAN_CMD   ?= rm -rf dist
# then Prettier, whose format is the norm for JSON (FMT-JSO-001)
VERSION_CMD ?= python3 -c "import json; p = 'manifest.json'; \
               d = json.load(open(p)); d['version'] = '$(VERSION)'; \
               open(p, 'w').write(json.dumps(d, indent=2, \
               ensure_ascii=False) + chr(10))" && \
               $(PRETTIER) --write manifest.json
SHOW_VERSION_CMD ?= python3 -c "import json; \
               print(json.load(open('manifest.json'))['version'])"
endif

ifeq ($(KIND),vscode)
# VS Code extension (a language: TextMate grammar, language
# configuration, snippets). The tools are pinned devDependencies of
# package.json: vscode-tmgrammar-test for the grammar, @vscode/vsce for
# the package (a .vsix in dist/).
JSON_FILES  ?= $(wildcard *.json syntaxes/*.json snippets/*.json)
SETUP_CMD   ?= $(if $(wildcard package-lock.json),npm ci,npm install)
FORMAT_CMD  ?= $(if $(JSON_FILES),$(PRETTIER) --write $(JSON_FILES))
LINT_CMD    ?= for f in $(JSON_FILES); do \
               python3 -c "import json, sys; json.load(open(sys.argv[1]))" \
               "$$f"; done && \
               $(if $(JSON_FILES),$(PRETTIER) --check $(JSON_FILES))
TEST_CMD    ?= npx --no-install vscode-tmgrammar-test 'tests/**/*.er2'
BUILD_CMD   ?= mkdir -p dist && npx --no-install vsce package --out dist/
CLEAN_CMD   ?= rm -rf dist
VERSION_CMD ?= npm version $(VERSION) --no-git-tag-version
SHOW_VERSION_CMD ?= python3 -c "import json; \
               print(json.load(open('package.json'))['version'])"
endif

# $(call step,NAME,VAR): run the command in VAR, or say it does not apply
# (the variable name is passed, not the command: commands contain commas)
define step
	@$(if $(strip $($(2))),echo "→ $(1)" && $($(2)),\
		echo "$(1): not applicable in this project")
endef

help: ## List the targets
	@echo "$(notdir $(CURDIR)) ($(KIND))"
	@grep -hE '^[a-zA-Z0-9_-]+:.*## ' $(MAKEFILE_LIST) | \
		awk -F ':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

setup: ## Create the environment (and pre-commit, if configured)
	$(call step,setup,SETUP_CMD)
	@if [ -f .pre-commit-config.yaml ]; then uvx pre-commit install; fi

format: ## Format the code
	$(call step,format,FORMAT_CMD)

lint: ## Static checks (language + common); changes nothing
	$(call step,lint,LINT_CMD)
	$(call step,lint-common,LINT_COMMON_CMD)
	$(call step,audit,AUDIT_CMD)

test: ## Run the tests
	$(call step,test,TEST_CMD)

check: lint test ## lint + test (+ R CMD check --as-cran in R)
	@$(if $(strip $(CHECK_CMD)),echo "→ check" && $(CHECK_CMD),:)

docs: ## Build the documentation
	$(call step,docs,DOCS_CMD)

pdf: ## The documentation as PDF, kept out of git (R: the vignettes)
	$(call step,pdf,PDF_CMD)

build: ## Build the package, book or PDF
	$(call step,build,BUILD_CMD)

clean: ## Remove what can be regenerated
	$(call step,clean,CLEAN_CMD)

# Prints only the version, for scripts to use: the one in the package's
# own file (SHOW_VERSION_CMD) or, without one, the last vX.Y.Z tag.
SHOW_VERSION_CMD ?= :
version: ## Print the version of the package
	@v=$$($(SHOW_VERSION_CMD) 2>/dev/null || :); \
	[ -n "$$v" ] || v=$$(git describe --tags --abbrev=0 \
		--match 'v[0-9]*' 2>/dev/null || :); \
	[ -n "$$v" ] || { echo "version: none yet" >&2; exit 1; }; \
	echo "$${v#v}"

release: ## make release VERSION=x.y.z: check, version, commit and tag
	@[ -n "$(VERSION)" ] || \
		{ echo "Usage: make release VERSION=x.y.z"; exit 1; }
	@git diff --quiet && git diff --cached --quiet || \
		{ echo "There are uncommitted changes"; exit 1; }
	@grep -qs "$(VERSION)" CHANGELOG.md NEWS.md || { echo \
		"Add $(VERSION) to CHANGELOG.md (or NEWS.md), commit" \
		"and run it again"; \
		exit 1; }
	@$(MAKE) --no-print-directory check
	$(call step,version,VERSION_CMD)
	git add -A && git commit -m "Release $(VERSION)" && \
		git tag -a "v$(VERSION)" -m "v$(VERSION)"
	@echo "Tag v$(VERSION) created; push it with: git push --follow-tags"
