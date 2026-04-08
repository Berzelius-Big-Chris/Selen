.PHONY: all build build-opt release server client test spec clean install uninstall deps check-deps help

CRYSTAL   ?= crystal
SHARDS    ?= shards
PREFIX    ?= /usr/local
BIN_DIR   ?= $(PREFIX)/bin
NPROC     ?= $(shell nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)

all: build

# ── Dependencies ──────────────────────────────────────────────

deps:
	$(SHARDS) install --ignore-crystal-version

check-deps:
	@command -v $(CRYSTAL) >/dev/null 2>&1 || { echo "Error: crystal not found. Install from https://crystal-lang.org/install/"; exit 1; }
	@command -v $(SHARDS) >/dev/null 2>&1  || { echo "Error: shards not found. It ships with Crystal."; exit 1; }
	@command -v gpg >/dev/null 2>&1        || { echo "Error: gpg not found. Install gnupg."; exit 1; }
	@pkg-config --exists unibilium 2>/dev/null || ldconfig -p 2>/dev/null | grep -q libunibilium || { echo "Error: libunibilium not found. Install libunibilium-dev (Debian/Ubuntu) or unibilium (Arch/Homebrew)."; exit 1; }
	@echo "All dependencies found."

# ── Build ─────────────────────────────────────────────────────

# Fast compile, no optimizations, parallel codegen — for development
build: deps
	$(SHARDS) build selen-server --no-debug --threads=$(NPROC)
	$(SHARDS) build selen-client --no-debug --threads=$(NPROC)

# Moderate optimization, parallel codegen — good balance
build-opt: deps
	mkdir -p bin
	$(CRYSTAL) build src/server_main.cr -o bin/selen-server -O1 --threads=$(NPROC)
	$(CRYSTAL) build src/client_main.cr -o bin/selen-client -O1 --threads=$(NPROC)

# Full optimization, single module — for distribution
release: deps
	$(SHARDS) build selen-server --release --no-debug
	$(SHARDS) build selen-client --release --no-debug

server:
	$(SHARDS) build selen-server --no-debug --threads=$(NPROC)

client:
	$(SHARDS) build selen-client --no-debug --threads=$(NPROC)

# ── Test ──────────────────────────────────────────────────────

test: deps
	$(CRYSTAL) spec

spec: test

# ── Install / Uninstall ──────────────────────────────────────

install: release
	install -d $(BIN_DIR)
	install -m 755 bin/selen-server $(BIN_DIR)/selen-server
	install -m 755 bin/selen-client $(BIN_DIR)/selen-client

uninstall:
	rm -f $(BIN_DIR)/selen-server $(BIN_DIR)/selen-client
	@echo "Binaries removed. User data is in ~/.config/selen/ — remove manually if desired."

# ── Clean ─────────────────────────────────────────────────────

clean:
	rm -rf bin/ lib/ .shards/

# ── Help ──────────────────────────────────────────────────────

help:
	@echo "Selen — E2E Encrypted Chat"
	@echo ""
	@echo "  make              Fast build, no optimizations ($(NPROC) threads)"
	@echo "  make build-opt    Moderate optimization (-O1, $(NPROC) threads)"
	@echo "  make release      Full optimization (--release, slow compile)"
	@echo "  make server       Build server only (fast)"
	@echo "  make client       Build client only (fast)"
	@echo "  make test         Run all tests"
	@echo "  make deps         Install Crystal dependencies"
	@echo "  make check-deps   Verify system dependencies"
	@echo "  make install      Install binaries to $(BIN_DIR)"
	@echo "  make uninstall    Remove installed binaries"
	@echo "  make clean        Remove build artifacts"
