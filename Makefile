SHELL := /bin/bash
.PHONY: setup run test check clean

MDL_RACKET_DIR ?= ../mdl-racket
MDL_RACKET_ABS := $(abspath $(MDL_RACKET_DIR))
export PLTCOLLECTS := $(MDL_RACKET_ABS):$(PLTCOLLECTS)
export TMPDIR ?= /tmp

HOST ?= 127.0.0.1
PORT ?= 9890
RACKET ?= racket
RACO ?= raco

setup:
	@command -v $(RACKET) >/dev/null 2>&1 || { echo "Missing racket"; exit 1; }
	@command -v curl >/dev/null 2>&1 || { echo "Missing curl"; exit 1; }
	@test -f "$(MDL_RACKET_ABS)/mdl/lang/main.rkt" || { echo "Missing mdl-racket at $(MDL_RACKET_ABS)"; exit 1; }
	@$(RACO) make src/*.rkt

run:
	@$(RACKET) src/main.rkt --host $(HOST) --port $(PORT)

test:
	@$(RACO) test tests/tcp_bridge_test.rkt tests/http_unit_test.rkt tests/file_feasibility_test.rkt tests/integration_test.rkt

check: setup
	@$(RACKET) src/hello_check.mdl | grep -qx "hello from MDL"
	@$(MAKE) test

clean:
	@find . -name compiled -type d -prune -exec rm -rf {} +
